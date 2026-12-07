import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../models/model_downloader.dart';
import '../models/model_manifest.dart';
import 'tts_worker.dart';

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

/// The playback TTS surface. The concrete implementation decides where the
/// native engine lives; callers only ever [speak] and get samples back.
///
/// Everything that touches sherpa-onnx must be behind this interface so the
/// production build can run it in a worker isolate while tests inject a fake.
abstract interface class SupertonicTts {
  /// The pack this engine speaks with.
  ModelPack get pack;

  /// Synthesises [text] with the voice [sid] at [speed].
  Future<RenderedSpeech> speak({
    required String text,
    required int sid,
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
    final dir = await ModelDownloader().packDirectory(pack.id);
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

/// The production engine: every native call happens in a background worker
/// isolate ([TtsWorkerHandle]), so the UI isolate is never blocked loading the
/// model or synthesising a line.
class WorkerSupertonicTts implements SupertonicTts {
  WorkerSupertonicTts._(this._worker, this.pack);

  final TtsWorkerHandle _worker;
  @override
  final ModelPack pack;

  /// Spawns the worker and loads the engine there. Does not block the UI
  /// isolate: the 145 MB load runs off-thread.
  static Future<WorkerSupertonicTts> load(ModelPack pack) async {
    final dir = await ModelDownloader().packDirectory(pack.id);
    final worker = await TtsWorkerHandle.spawn(
      packDir: dir.path,
      numThreads: pack.numThreads,
    );
    return WorkerSupertonicTts._(worker, pack);
  }

  @override
  Future<RenderedSpeech> speak({
    required String text,
    required int sid,
    double speed = 1.0,
    String language = 'es',
    int numSteps = 8,
  }) async {
    final stopwatch = Stopwatch()..start();
    final result = await _worker.render(
      text: text,
      sid: sid,
      speed: speed,
      numSteps: numSteps,
      language: language,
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
/// [WorkerSupertonicTts].
class LocalSupertonicTts implements SupertonicTts {
  LocalSupertonicTts._(this._tts, this.pack);

  final sherpa.OfflineTts _tts;
  @override
  final ModelPack pack;
  bool _disposed = false;
  Future<void> _queue = Future.value();

  static Future<LocalSupertonicTts> load(ModelPack pack) async {
    final dir = await ModelDownloader().packDirectory(pack.id);
    await sherpa.initBindingsAsync();
    final config = sherpa.OfflineTtsConfig(
      model: sherpa.OfflineTtsModelConfig(
        supertonic: sherpa.OfflineTtsSupertonicModelConfig(
          durationPredictor: '${dir.path}/duration_predictor.int8.onnx',
          textEncoder: '${dir.path}/text_encoder.int8.onnx',
          vectorEstimator: '${dir.path}/vector_estimator.int8.onnx',
          vocoder: '${dir.path}/vocoder.int8.onnx',
          ttsJson: '${dir.path}/tts.json',
          unicodeIndexer: '${dir.path}/unicode_indexer.bin',
          voiceStyle: '${dir.path}/voice.bin',
        ),
        numThreads: pack.numThreads,
        debug: false,
        provider: 'cpu',
      ),
      maxNumSentences: 2,
    );
    return LocalSupertonicTts._(sherpa.OfflineTts(config), pack);
  }

  @override
  Future<RenderedSpeech> speak({
    required String text,
    required int sid,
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
          sid: sid,
          speed: speed,
          extra: {'lang': language, 'num_steps': numSteps},
        ),
      );
      stopwatch.stop();
      return RenderedSpeech(
        samples: audio.samples,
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
