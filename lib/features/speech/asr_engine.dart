import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../models/model_downloader.dart';
import '../models/model_manifest.dart';

/// Whether on-device recognition can run here.
class AsrSupport {
  const AsrSupport({required this.available, required this.reason});

  final bool available;
  final String? reason;

  static const AsrSupport ok = AsrSupport(available: true, reason: null);

  static AsrSupport unavailable(String reason) =>
      AsrSupport(available: false, reason: reason);
}

/// Wraps sherpa-onnx's offline recognizer for Spanish.
///
/// The chosen pack is NeMo FastConformer CTC (int8): on the iPhone simulator it
/// scored 100 % on the rehearsal test lines at ~250 ms per utterance, against
/// 93–100 % at ~850 ms for Moonshine base. Either engine can be configured
/// through the manifest's `engine` key.
class SpanishAsr {
  SpanishAsr._(this._recognizer, this.pack);

  final sherpa.OfflineRecognizer _recognizer;
  final ModelPack pack;

  static Future<AsrSupport> probe(
    ModelPack pack, {
    Directory? directory,
  }) async {
    if (kIsWeb) {
      return AsrSupport.unavailable(
        'El reconocimiento no está disponible en la web.',
      );
    }
    if (!(Platform.isIOS || Platform.isAndroid)) {
      return AsrSupport.unavailable(
        'El reconocimiento solo está disponible en iOS y Android.',
      );
    }
    final dir = directory ?? await ModelDownloader().packDirectory(pack.id);
    for (final file in pack.files) {
      if (!await File('${dir.path}/${file.name}').exists()) {
        return AsrSupport.unavailable(
          'Faltan los archivos de reconocimiento. Descárgalos en Ajustes.',
        );
      }
    }
    return AsrSupport.ok;
  }

  static Future<SpanishAsr> load(ModelPack pack, {Directory? directory}) async {
    final dir = directory ?? await ModelDownloader().packDirectory(pack.id);
    await sherpa.initBindingsAsync();

    String file(String prefix) {
      for (final f in pack.files) {
        if (f.name.startsWith(prefix)) return '${dir.path}/${f.name}';
      }
      throw StateError('Missing $prefix in ${pack.id}');
    }

    final sherpa.OfflineModelConfig model;
    switch (pack.engine) {
      case 'nemo-ctc':
        model = sherpa.OfflineModelConfig(
          nemoCtc: sherpa.OfflineNemoEncDecCtcModelConfig(model: file('model')),
          tokens: file('tokens.txt'),
          numThreads: pack.numThreads,
          // The shipped binaries do not implement CoreML/NNAPI for these ops;
          // CPU int8 is the honest default (see tools/bench).
          provider: 'cpu',
          debug: false,
        );
      case 'moonshine':
        model = sherpa.OfflineModelConfig(
          moonshine: sherpa.OfflineMoonshineModelConfig(
            encoder: file('encoder'),
            mergedDecoder: file('decoder'),
          ),
          tokens: file('tokens.txt'),
          numThreads: pack.numThreads,
          provider: 'cpu',
          debug: false,
        );
      default:
        throw StateError(
          'Motor de reconocimiento no soportado: ${pack.engine}',
        );
    }

    final config = sherpa.OfflineRecognizerConfig(model: model);
    return SpanishAsr._(sherpa.OfflineRecognizer(config), pack);
  }

  /// Recognizes one complete utterance from 16-bit PCM.
  ///
  /// Offline (whole-utterance) decoding is both more accurate and simpler than
  /// streaming for a rehearsal line: the actor delivers the line, then the app
  /// compares it. sherpa-onnx resamples internally when [sampleRate] differs
  /// from the model's 16 kHz.
  String recognizePcm16(Uint8List pcm16, {int sampleRate = 16000}) {
    if (pcm16.isEmpty) return '';
    final stream = _recognizer.createStream();
    try {
      final samples = _pcm16ToFloat32(pcm16);
      stream.acceptWaveform(samples: samples, sampleRate: sampleRate);
      _recognizer.decode(stream);
      return _recognizer.getResult(stream).text.trim();
    } finally {
      stream.free();
    }
  }

  /// Recognizes normalized float samples, for the benchmark's TTS→ASR path.
  String recognizeSamples(Float32List samples, {required int sampleRate}) {
    if (samples.isEmpty) return '';
    final stream = _recognizer.createStream();
    try {
      stream.acceptWaveform(samples: samples, sampleRate: sampleRate);
      _recognizer.decode(stream);
      return _recognizer.getResult(stream).text.trim();
    } finally {
      stream.free();
    }
  }

  /// Resamples captured PCM when the recorder could not honour the model rate.
  /// Linear interpolation is adequate for speech at these rates.
  static Float32List resample(Float32List input, int from, int to) {
    if (from == to || input.isEmpty) return input;
    final ratio = to / from;
    final length = (input.length * ratio).floor();
    final output = Float32List(length);
    for (var i = 0; i < length; i++) {
      final source = i / ratio;
      final lower = source.floor();
      final upper = math.min(lower + 1, input.length - 1);
      final t = source - lower;
      output[i] = input[lower] * (1 - t) + input[upper] * t;
    }
    return output;
  }

  static Float32List _pcm16ToFloat32(Uint8List pcm16) {
    final count = pcm16.length ~/ 2;
    final result = Float32List(count);
    final view = ByteData.sublistView(pcm16);
    for (var i = 0; i < count; i++) {
      result[i] = view.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return result;
  }

  void dispose() => _recognizer.free();
}
