import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../../core/debug/log.dart';
import '../models/model_downloader.dart';
import '../models/model_manifest.dart';
import '../models/providers/models_provider.dart';

/// A short, speakable line used to audition a voice.
const String kVoiceSampleText =
    'Buenas noches. Soy tu voz para esta obra, y así suena mi papel.';

// ── Worker isolate ─────────────────────────────────────────────────────────
//
// One persistent isolate owns the only TTS engine. It loads the model once and
// then serves render requests one at a time, so a `warm()` that is still going
// and a `play()` from the cast sheet never load a second engine or write the
// same WAV concurrently.

class _RenderJob {
  const _RenderJob({
    required this.id,
    required this.packDir,
    required this.outDir,
    required this.sids,
    required this.numThreads,
    required this.text,
  });

  final int id;
  final String packDir;
  final String outDir;
  final List<int> sids;
  final int numThreads;
  final String text;
}

class _RenderResult {
  const _RenderResult(this.id, this.paths, this.error);

  final int id;
  final Map<int, String> paths;
  final String? error;
}

/// Worker entry point: loads the engine once, then serves jobs from [commands]
/// and replies on [replies] with a `_RenderResult` per job.
Future<void> _workerMain(({SendPort commands, SendPort replies}) ports) async {
  final t = dtimer('preview.worker');
  dlog('preview.worker', 'spawned');
  await sherpa.initBindingsAsync();
  t('bindings ready');
  sherpa.OfflineTts? tts;
  String? loadedPackDir;
  final inbox = ReceivePort();
  // Hand the host our command port (via the host's ready port).
  ports.commands.send(inbox.sendPort);

  Future<void> handle(_RenderJob message) async {
    final stop = Stopwatch()..start();
    try {
      if (tts == null || loadedPackDir != message.packDir) {
        tts?.free();
        final packDir = Directory(message.packDir);
        tts = sherpa.OfflineTts(
          sherpa.OfflineTtsConfig(
            model: sherpa.OfflineTtsModelConfig(
              supertonic: sherpa.OfflineTtsSupertonicModelConfig(
                durationPredictor:
                    '${packDir.path}/duration_predictor.int8.onnx',
                textEncoder: '${packDir.path}/text_encoder.int8.onnx',
                vectorEstimator: '${packDir.path}/vector_estimator.int8.onnx',
                vocoder: '${packDir.path}/vocoder.int8.onnx',
                ttsJson: '${packDir.path}/tts.json',
                unicodeIndexer: '${packDir.path}/unicode_indexer.bin',
                voiceStyle: '${packDir.path}/voice.bin',
              ),
              numThreads: message.numThreads,
              debug: false,
              provider: 'cpu',
            ),
            maxNumSentences: 2,
          ),
        );
        loadedPackDir = message.packDir;
        t('engine loaded');
      }
      final paths = <int, String>{};
      for (final sid in message.sids) {
        final audio = tts!.generateWithConfig(
          text: message.text,
          config: sherpa.OfflineTtsGenerationConfig(
            sid: sid,
            speed: 1.0,
            extra: {'lang': 'es', 'num_steps': 8},
          ),
        );
        if (audio.samples.isEmpty) continue;
        final file = File('${message.outDir}/ruway_voice_$sid.wav');
        sherpa.writeWave(
          filename: file.path,
          samples: audio.samples,
          sampleRate: audio.sampleRate,
        );
        paths[sid] = file.path;
      }
      ports.replies.send(_RenderResult(message.id, paths, null));
      dlog(
        'preview.worker',
        'job ${message.id} (${message.sids.length} sid) in '
            '${stop.elapsedMilliseconds}ms',
      );
    } on Object catch (error, stack) {
      dlog('preview.worker', 'job ${message.id} failed: $error\n$stack');
      ports.replies.send(_RenderResult(message.id, const {}, '$error'));
    }
  }

  // One job at a time: `handle` is awaited before the next message is read.
  await for (final message in inbox) {
    if (message is _RenderJob) await handle(message);
  }
  tts?.free();
}

/// A handle on the worker isolate: spawn-once, serialized jobs.
class _PreviewWorker {
  SendPort? _commands;
  final _replyPort = ReceivePort();
  final _pending = <int, Completer<Map<int, String>>>{};
  int _nextId = 0;
  bool _starting = false;

  Future<void> _ensureStarted() async {
    if (_commands != null || _starting) return;
    _starting = true;
    dlog('preview.worker', 'starting');
    final ready = ReceivePort();
    await Isolate.spawn<({SendPort commands, SendPort replies})>(
      _workerMain,
      (commands: ready.sendPort, replies: _replyPort.sendPort),
      debugName: 'tts-worker',
    );
    _replyPort.listen(_onReply);
    _commands = await ready.first as SendPort;
    _starting = false;
    dlog('preview.worker', 'ready');
  }

  void _onReply(dynamic message) {
    if (message is! _RenderResult) return;
    final completer = _pending.remove(message.id);
    if (completer == null) return;
    if (message.error != null) {
      completer.completeError(StateError(message.error!));
    } else {
      completer.complete(message.paths);
    }
  }

  /// Renders [sids] and resolves with their sid→path map. Jobs are serialized
  /// by the single worker, so callers can fire warm + play without racing.
  Future<Map<int, String>> render({
    required String packDir,
    required String outDir,
    required List<int> sids,
    required int numThreads,
    required String text,
  }) async {
    await _ensureStarted();
    final id = _nextId++;
    final completer = Completer<Map<int, String>>();
    _pending[id] = completer;
    _commands!.send(
      _RenderJob(
        id: id,
        packDir: packDir,
        outDir: outDir,
        sids: sids,
        numThreads: numThreads,
        text: text,
      ),
    );
    return completer.future;
  }
}

/// Plays voice samples through a single background worker isolate and one
/// player. The UI isolate only starts/stops playback; the worker owns the
/// engine and the synthesis.
class VoicePreviewer extends ChangeNotifier {
  VoicePreviewer(this.manifest);

  final ModelManifest manifest;
  final _player = AudioPlayer();
  final _worker = _PreviewWorker();
  Future<bool>? _warming;

  final Map<int, String> _samples = {};

  int? get playingSid => _playingSid;
  int? _playingSid;

  /// Increments on every [play]/[stop] so a superseded clip cannot clear the
  /// state of the one that replaced it.
  int _generation = 0;

  bool get playing => _playingSid != null;

  int? get preparingSid => _preparingSid;
  int? _preparingSid;

  bool _dirsResolved = false;
  late String _outDir;
  late String _packDir;
  late int _numThreads;

  Future<void> _resolveDirs(ModelPack pack) async {
    if (_dirsResolved) return;
    _outDir = (await getTemporaryDirectory()).path;
    _packDir = (await ModelDownloader().packDirectory(pack.id)).path;
    _numThreads = pack.numThreads;
    _dirsResolved = true;
  }

  /// Renders every voice's sample on the worker (idempotent).
  ///
  /// Called after a download completes and when the cast sheet opens — never at
  /// app launch, which is what made launch slow.
  Future<bool> warm() => _warming ??= _warm();

  Future<bool> _warm() async {
    final t = dtimer('preview.warm');
    final pack = manifest.byKind(ModelKind.tts);
    if (pack == null) return false;
    await _resolveDirs(pack);
    final sids = [for (final v in pack.voices) v.sid];
    try {
      final paths = await _worker.render(
        packDir: _packDir,
        outDir: _outDir,
        sids: sids,
        numThreads: _numThreads,
        text: kVoiceSampleText,
      );
      _samples.addAll(paths);
      t('warmed ${paths.length} voice(s)');
      return true;
    } on Object catch (error, stack) {
      dlog('preview.warm', 'failed: $error\n$stack');
      return false;
    } finally {
      if (_samples.length < sids.length) _warming = null;
    }
  }

  /// Renders a single voice on the worker if it has not been warmed yet.
  Future<String?> _ensureSample(int sid) async {
    final existing = _samples[sid];
    if (existing != null && await File(existing).exists()) return existing;
    final pack = manifest.byKind(ModelKind.tts);
    if (pack == null) return null;
    await _resolveDirs(pack);
    _preparingSid = sid;
    notifyListeners();
    try {
      final paths = await _worker.render(
        packDir: _packDir,
        outDir: _outDir,
        sids: [sid],
        numThreads: _numThreads,
        text: kVoiceSampleText,
      );
      _samples.addAll(paths);
      return paths[sid];
    } finally {
      _preparingSid = null;
      notifyListeners();
    }
  }

  /// Speaks [sid]; replaces any preview already playing.
  Future<void> play(int sid) async {
    final generation = ++_generation;
    // Do NOT mark it "playing" yet: `_ensureSample` sets `preparingSid`, and the
    // UI must show a spinner (not a stop button) until the audio actually
    // starts. `_playingSid` is set only once the file is ready.
    try {
      final path = await _ensureSample(sid);
      if (path == null || generation != _generation) return;
      _playingSid = sid;
      notifyListeners();
      await _player.stop();
      if (generation != _generation) return;
      await _player.setFilePath(path);
      if (generation != _generation) return;
      await _player.play();
    } on Object catch (error) {
      dlog('preview.play', 'sid $sid failed: $error');
    } finally {
      if (generation == _generation) {
        _playingSid = null;
        notifyListeners();
      }
    }
  }

  Future<void> stop() async {
    _generation++;
    _playingSid = null;
    notifyListeners();
    await _player.stop();
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }
}

/// One previewer per loaded manifest. It deliberately does NOT warm on build:
/// the heavy load happens only on [VoicePreviewer.warm], which the download
/// completion handler and the cast sheet call.
final voicePreviewerProvider = FutureProvider<VoicePreviewer?>((ref) async {
  dlog('preview', 'provider building');
  final manifest = await ref.watch(modelManifestProvider.future);
  final previewer = VoicePreviewer(manifest);
  ref.onDispose(previewer.dispose);
  dlog('preview', 'provider ready (not warmed)');
  return previewer;
});
