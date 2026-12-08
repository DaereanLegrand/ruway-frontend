import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../models/model_downloader.dart';
import '../models/model_manifest.dart';
import 'tts_worker.dart';
import 'wav_writer.dart';

/// A rendered line of speech.
class RenderedSpeech {
  const RenderedSpeech({
    required this.samples,
    required this.sampleRate,
    required this.elapsed,
  });

  final Float32List samples;
  final int sampleRate;
  final Duration elapsed;

  double get seconds => samples.length / sampleRate;
}

/// Whether the on-device TTS engine can run here.
class TtsSupport {
  const TtsSupport({required this.available, required this.reason});

  final bool available;
  final String? reason;

  static const TtsSupport ok = TtsSupport(available: true, reason: null);

  static TtsSupport unavailable(String reason) =>
      TtsSupport(available: false, reason: reason);
}

/// A voice, resolved for the engine.
///
/// Pocket TTS clones from a short reference recording ([referenceAudio]); an
/// index-based engine would use [sid]. Exactly one is meaningful, decided by
/// the pack's engine. Building a voice from a [VoiceOption] loads its bundled
/// reference clip once and caches the decoded PCM.
class TtsVoice {
  const TtsVoice({
    required this.id,
    this.referenceAudio,
    this.referenceSampleRate = 0,
    this.sid = 0,
  });

  final String id;

  /// Mono, normalized to [-1, 1]. Present for a cloning engine.
  final Float32List? referenceAudio;
  final int referenceSampleRate;

  /// Speaker id for an index-based engine.
  final int sid;

  bool get isReady => referenceAudio != null || sid != 0;

  /// The zero voice used when a character has none assigned.
  static const TtsVoice none = TtsVoice(id: 'v0');

  /// Resolves [option] for [pack]: for a pocket engine, its bundled reference
  /// clip is loaded from the pack directory; otherwise the sid is used as-is.
  static Future<TtsVoice> resolve(
    ModelPack pack,
    VoiceOption? option,
  ) async {
    if (option == null) return none;
    if (pack.engine != 'pocket' || option.reference == null) {
      return TtsVoice(id: option.id, sid: option.sid);
    }
    final String path;
    if (option.absolute) {
      // A user voice lives outside the pack; its reference is a full path.
      path = option.reference!;
    } else {
      final store = ModelPackStore();
      await store.materialize(pack);
      path = '${(await store.packDirectory(pack.id)).path}/${option.reference}';
    }
    final file = File(path);
    if (!await file.exists()) {
      return TtsVoice(id: option.id);
    }
    final decoded = WavWriter.decode(await file.readAsBytes());
    return TtsVoice(
      id: option.id,
      referenceAudio: decoded.samples,
      referenceSampleRate: decoded.sampleRate,
    );
  }
}

/// The playback TTS surface. The concrete implementation decides where the
/// native engine lives; callers only ever [speak] and get samples back.
///
/// Everything that touches sherpa-onnx must be behind this interface so the
/// production build can run it in a worker isolate while tests inject a fake.
abstract interface class TtsEngine {
  /// The pack this engine speaks with.
  ModelPack get pack;

  /// Synthesises [text] with [voice] at [speed].
  Future<RenderedSpeech> speak({
    required String text,
    required TtsVoice voice,
    double speed,
    String language,
    int numSteps,
  });

  /// Releases the engine (and its isolate, if any).
  Future<void> dispose();
}

/// Platform/filesystem support check, independent of where the engine runs.
abstract final class TtsProbe {
  static Future<TtsSupport> check(ModelPack pack) async {
    if (kIsWeb) {
      return TtsSupport.unavailable(
        'El motor de voz no está disponible en la web.',
      );
    }
    if (!(Platform.isIOS || Platform.isAndroid)) {
      return TtsSupport.unavailable(
        'El motor de voz solo está disponible en iOS y Android.',
      );
    }
    final downloader = ModelPackStore();
    // A bundled pack lives in the app assets; sherpa needs real files, so make
    // sure it is materialized before checking (idempotent, cheap when present).
    await downloader.materialize(pack);
    final dir = await downloader.packDirectory(pack.id);
    for (final file in pack.files) {
      if (!await File('${dir.path}/${file.name}').exists()) {
        return TtsSupport.unavailable(
          'Faltan los archivos de voz. Descárgalos en Ajustes.',
        );
      }
    }
    return TtsSupport.ok;
  }
}

/// The execution provider to request for [pack].
///
/// `provider` in the manifest is authoritative:
///  * `cpu`   — the shipped, proven path (RTF ~0.2 on CPU, 4–5× realtime).
///  * `coreml`/`nnapi` — a device execution provider, opt-in per pack.
///  * `auto`  — CoreML on iOS, NNAPI on Android, else CPU.
///
/// The worker still retries on CPU if the requested provider refuses an
/// operator. Note: CoreML **hangs on the iOS simulator** (there is no Neural
/// Engine there), so `auto` must not be used for simulator/CI packs — the
/// shipped pack pins `cpu`.
String providerFor(ModelPack pack) {
  switch (pack.provider) {
    case 'auto':
      if (Platform.isIOS) return 'coreml';
      if (Platform.isAndroid) return 'nnapi';
      return 'cpu';
    default:
      return pack.provider;
  }
}

/// The production engine: every native call happens in a background worker
/// isolate ([TtsWorkerHandle]), so the UI isolate is never blocked loading the
/// model or synthesising a line.
class WorkerTtsEngine implements TtsEngine {
  WorkerTtsEngine._(this._worker, this.pack);

  final TtsWorkerHandle _worker;
  @override
  final ModelPack pack;

  /// Spawns the worker and loads the engine there. Does not block the UI
  /// isolate: the model load runs off-thread.
  static Future<WorkerTtsEngine> load(ModelPack pack) async {
    final downloader = ModelPackStore();
    // A bundled pack lives in the app assets; sherpa opens real files, so make
    // sure they are on disk before spawning the worker (idempotent).
    await downloader.materialize(pack);
    final dir = await downloader.packDirectory(pack.id);
    final worker = await TtsWorkerHandle.spawn(
      packDir: dir.path,
      engine: pack.engine,
      provider: providerFor(pack),
      numThreads: pack.numThreads,
      pocket: pack.pocket,
    );
    return WorkerTtsEngine._(worker, pack);
  }

  @override
  Future<RenderedSpeech> speak({
    required String text,
    required TtsVoice voice,
    double speed = 1.0,
    String language = 'es',
    int numSteps = 8,
  }) async {
    final stopwatch = Stopwatch()..start();
    final result = await _worker.render(
      text: text,
      speed: speed,
      numSteps: numSteps,
      language: language,
      referenceAudio: voice.referenceAudio,
      referenceSampleRate: voice.referenceSampleRate,
      sid: voice.sid,
    );
    stopwatch.stop();
    return RenderedSpeech(
      samples: result.samples,
      sampleRate: result.sampleRate,
      elapsed: stopwatch.elapsed,
    );
  }

  @override
  Future<void> dispose() => _worker.dispose();
}

/// The native engine on the CALLING isolate. Used by tests and as a fallback
/// where spawning an isolate is undesirable; production playback uses
/// [WorkerTtsEngine].
class LocalTtsEngine implements TtsEngine {
  LocalTtsEngine._(this._tts, this.pack);

  final sherpa.OfflineTts _tts;
  @override
  final ModelPack pack;
  bool _disposed = false;
  Future<void> _queue = Future.value();

  static Future<LocalTtsEngine> load(ModelPack pack) async {
    final dir = await ModelPackStore().packDirectory(pack.id);
    await sherpa.initBindingsAsync();
    final config = switch (pack.engine) {
      'pocket' => sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          pocket: sherpa.OfflineTtsPocketModelConfig(
            lmFlow: '${dir.path}/${pack.pocket!.lmFlow}',
            lmMain: '${dir.path}/${pack.pocket!.lmMain}',
            encoder: '${dir.path}/${pack.pocket!.encoder}',
            decoder: '${dir.path}/${pack.pocket!.decoder}',
            textConditioner: '${dir.path}/${pack.pocket!.textConditioner}',
            vocabJson: '${dir.path}/${pack.pocket!.vocabJson}',
            tokenScoresJson: '${dir.path}/${pack.pocket!.tokenScoresJson}',
          ),
          numThreads: pack.numThreads,
          debug: false,
          provider: 'cpu',
        ),
        maxNumSentences: 2,
      ),
      _ => throw StateError('Motor de voz no soportado en local: ${pack.engine}'),
    };
    return LocalTtsEngine._(sherpa.OfflineTts(config), pack);
  }

  @override
  Future<RenderedSpeech> speak({
    required String text,
    required TtsVoice voice,
    double speed = 1.0,
    String language = 'es',
    int numSteps = 8,
  }) {
    final completer = _queue.then((_) async {
      if (_disposed) {
        return RenderedSpeech(
          samples: Float32List(0),
          sampleRate: 24000,
          elapsed: Duration.zero,
        );
      }
      final stopwatch = Stopwatch()..start();
      final audio = _tts.generateWithConfig(
        text: text,
        config: sherpa.OfflineTtsGenerationConfig(
          sid: voice.sid,
          speed: speed,
          referenceAudio: voice.referenceAudio,
          referenceSampleRate: voice.referenceSampleRate,
          numSteps: numSteps,
          extra: {'lang': language},
        ),
      );
      stopwatch.stop();
      return RenderedSpeech(
        samples: normalizePeak(audio.samples),
        sampleRate: audio.sampleRate,
        elapsed: stopwatch.elapsed,
      );
    });
    _queue = completer.then((_) {}, onError: (_) {});
    return completer;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _tts.free();
  }
}

/// Peak/RMS helpers used by the footlights and by the benchmark report.
double rms(Float32List samples) {
  if (samples.isEmpty) return 0;
  var sum = 0.0;
  for (final sample in samples) {
    sum += sample * sample;
  }
  return math.sqrt(sum / samples.length);
}
