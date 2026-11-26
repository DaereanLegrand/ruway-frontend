import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../models/model_downloader.dart';
import '../models/model_manifest.dart';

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

/// Thin, testable wrapper over sherpa-onnx's `OfflineTts` for Supertonic.
///
/// One instance holds one loaded engine. Callers must [dispose] it; synthesis
/// is serialized internally because the native engine is not re-entrant and
/// keeps a single voice table.
class SupertonicTts {
  SupertonicTts._(this._tts, this.pack);

  final sherpa.OfflineTts _tts;
  final ModelPack pack;
  bool _disposed = false;
  Future<void> _queue = Future.value();

  /// Loads the engine from an installed pack directory.
  ///
  /// Returns a [TtsSupport] failure rather than throwing when the platform or
  /// files cannot support the engine, so the UI can explain itself.
  static Future<TtsSupport> probe(ModelPack pack) async {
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

  static Future<SupertonicTts> load(ModelPack pack) async {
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
    return SupertonicTts._(sherpa.OfflineTts(config), pack);
  }

  /// Synthesizes [text] with the voice [sid] at [speed].
  ///
  /// Calls are serialized; a second request waits for the first to finish.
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

  void dispose() {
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
