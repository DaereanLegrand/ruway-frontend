import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/debug/log.dart';
import '../models/model_downloader.dart';
import '../models/model_manifest.dart';
import '../models/providers/models_provider.dart';
import 'tts_engine.dart';
import 'tts_worker.dart';
import 'wav_writer.dart';

/// A short, speakable line used to audition a voice.
const String kVoiceSampleText =
    'Buenas noches. Soy tu voz para esta obra, y así suena mi papel.';

/// Plays short voice samples so a character can be auditioned.
///
/// Synthesis runs in the shared TTS worker isolate ([TtsWorkerHandle]) — the
/// same one playback uses — so the UI isolate never loads the engine or blocks
/// on a render. A rendered sample is written to the temp dir once and reused.
class VoicePreviewer extends ChangeNotifier {
  VoicePreviewer(this.manifest);

  final ModelManifest manifest;
  final _player = AudioPlayer();

  /// The worker is created lazily on the first warm/play, off the UI isolate.
  TtsWorkerHandle? _worker;
  Future<TtsWorkerHandle>? _workerFuture;
  Future<bool>? _warming;

  /// Rendered sample path by voice id.
  final Map<String, String> _samples = {};

  /// Resolved engine voice by voice id (reference audio / sid), built once.
  final Map<String, TtsVoice> _voices = {};

  String? get playingVoiceId => _playingVoiceId;
  String? _playingVoiceId;

  /// Increments on every [play]/[stop] so a superseded clip cannot clear the
  /// state of the one that replaced it.
  int _generation = 0;

  bool get playing => _playingVoiceId != null;

  String? get preparingVoiceId => _preparingVoiceId;
  String? _preparingVoiceId;

  bool _dirsResolved = false;
  late String _outDir;
  late String _packDir;
  late ModelPack _pack;

  Future<void> _resolveDirs(ModelPack pack) async {
    if (_dirsResolved) return;
    _outDir = (await getTemporaryDirectory()).path;
    _packDir = (await ModelPackStore().packDirectory(pack.id)).path;
    _pack = pack;
    _dirsResolved = true;
  }

  /// Spawns (once) and returns the synthesis worker.
  Future<TtsWorkerHandle> _ensureWorker(ModelPack pack) {
    return _workerFuture ??= () async {
      await _resolveDirs(pack);
      final worker = await TtsWorkerHandle.spawn(
        packDir: _packDir,
        engine: pack.engine,
        provider: providerFor(pack),
        numThreads: pack.numThreads,
        pocket: pack.pocket,
      );
      _worker = worker;
      return worker;
    }();
  }

  Future<TtsVoice> _voiceOf(VoiceOption option) async {
    final existing = _voices[option.id];
    if (existing != null) return existing;
    final resolved = await TtsVoice.resolve(_pack, option);
    _voices[option.id] = resolved;
    return resolved;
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
    final voices = pack.voices;
    try {
      final worker = await _ensureWorker(pack);
      for (final voice in voices) {
        if (!_samples.containsKey(voice.id)) {
          await _renderVoice(worker, voice);
        }
      }
      t('warmed ${_samples.length} voice(s)');
      return true;
    } on Object catch (error, stack) {
      dlog('preview.warm', 'failed: $error\n$stack');
      return false;
    } finally {
      if (_samples.length < voices.length) _warming = null;
    }
  }

  /// Renders a single voice on the worker if it is not cached yet.
  Future<String?> _ensureSample(VoiceOption option) async {
    final existing = _samples[option.id];
    if (existing != null && await File(existing).exists()) return existing;
    final pack = manifest.byKind(ModelKind.tts);
    if (pack == null) return null;
    _preparingVoiceId = option.id;
    notifyListeners();
    try {
      final worker = await _ensureWorker(pack);
      return await _renderVoice(worker, option);
    } finally {
      _preparingVoiceId = null;
      notifyListeners();
    }
  }

  /// Renders [option]'s sample on [worker] and writes it to the temp dir.
  Future<String?> _renderVoice(TtsWorkerHandle worker, VoiceOption option) async {
    final pack = manifest.byKind(ModelKind.tts)!;
    final voice = await _voiceOf(option);
    final result = await worker.render(
      text: kVoiceSampleText,
      speed: 1.0,
      numSteps: pack.numSteps,
      language: 'es',
      referenceAudio: voice.referenceAudio,
      referenceSampleRate: voice.referenceSampleRate,
      sid: voice.sid,
    );
    if (result.samples.isEmpty) return null;
    final file = await const WavWriter().write(
      path: '$_outDir/ruway_voice_${option.id}.wav',
      samples: result.samples,
      sampleRate: result.sampleRate,
    );
    _samples[option.id] = file.path;
    return file.path;
  }

  /// Speaks [option]; replaces any preview already playing.
  Future<void> play(VoiceOption option) async {
    final generation = ++_generation;
    // Do NOT mark it "playing" yet: `_ensureSample` sets `preparingVoiceId`, and
    // the UI must show a spinner (not a wave) until the audio actually starts.
    try {
      final path = await _ensureSample(option);
      if (path == null || generation != _generation) return;
      _playingVoiceId = option.id;
      notifyListeners();
      await _player.stop();
      if (generation != _generation) return;
      await _player.setFilePath(path);
      if (generation != _generation) return;
      await _player.play();
    } on Object catch (error) {
      dlog('preview.play', 'voice ${option.id} failed: $error');
    } finally {
      if (generation == _generation) {
        _playingVoiceId = null;
        notifyListeners();
      }
    }
  }

  Future<void> stop() async {
    _generation++;
    _playingVoiceId = null;
    notifyListeners();
    await _player.stop();
  }

  @override
  void dispose() {
    _player.dispose();
    unawaited(_worker?.dispose() ?? Future.value());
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
