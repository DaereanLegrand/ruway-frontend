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
}
