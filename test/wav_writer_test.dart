import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ruway/features/speech/wav_writer.dart';

void main() {
  test('encodes a valid mono 16-bit PCM WAV header', () {
    final samples = Float32List.fromList([0.0, 0.5, -0.5, 1.0, -1.0]);
    final bytes = WavWriter.encode(samples: samples, sampleRate: 24000);
    final data = ByteData.sublistView(bytes);

    String tag(int o) =>
        String.fromCharCodes(bytes.sublist(o, o + 4));

    expect(tag(0), 'RIFF');
    expect(tag(8), 'WAVE');
    expect(tag(12), 'fmt ');
    expect(tag(36), 'data');
    expect(data.getUint32(24, Endian.little), 24000); // sample rate
    expect(data.getUint16(22, Endian.little), 1); // mono
    expect(data.getUint16(34, Endian.little), 16); // bits
    // Data chunk size = samples * 2 bytes.
    expect(data.getUint32(40, Endian.little), samples.length * 2);
    expect(bytes.length, 44 + samples.length * 2);
  });

  test('clamps out-of-range samples and scales to int16', () {
    final bytes = WavWriter.encode(
      samples: Float32List.fromList([2.0, -2.0, 0.0]),
      sampleRate: 16000,
    );
    final data = ByteData.sublistView(bytes);
    expect(data.getInt16(44, Endian.little), 32767); // +2 clamped to 1.0
    expect(data.getInt16(46, Endian.little), -32767); // -2 clamped to -1.0
    expect(data.getInt16(48, Endian.little), 0);
  });

  test('decodes what encode produced (round-trip)', () {
    final samples = Float32List.fromList([0.0, 0.25, -0.25, 0.75]);
    final bytes = WavWriter.encode(samples: samples, sampleRate: 16000);
    final decoded = WavWriter.decode(bytes);
    expect(decoded.sampleRate, 16000);
    expect(decoded.samples.length, samples.length);
    for (var i = 0; i < samples.length; i++) {
      expect(decoded.samples[i], closeTo(samples[i], 1 / 32768));
    }
  });

  test('rejects a non-WAV byte buffer', () {
    final junk = Uint8List.fromList(List<int>.filled(64, 0x41));
    expect(() => WavWriter.decode(junk), throwsFormatException);
  });

  test('normalizePeak raises a quiet clip to the target peak', () {
    final quiet = Float32List.fromList([0.1, -0.3, 0.05]);
    final out = normalizePeak(quiet);
    var peak = 0.0;
    for (final s in out) {
      if (s.abs() > peak) peak = s.abs();
    }
    expect(peak, closeTo(0.95, 1e-6));
  });

  test('normalizePeak leaves a silent clip unchanged', () {
    final silent = Float32List(4);
    expect(normalizePeak(silent), same(silent));
  });
}
