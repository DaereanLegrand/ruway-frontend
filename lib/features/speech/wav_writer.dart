import 'dart:io';
import 'dart:typed_data';

/// Writes 16-bit PCM mono WAV files in pure Dart.
///
/// sherpa-onnx's `writeWave` needs the native bindings initialised on the
/// calling isolate; doing it on the UI isolate to encode a WAV is wasteful and
/// error-prone ("Please initialize sherpa-onnx first"). Encoding a WAV is a
/// 44-byte header plus the samples, so we do it here with no native
/// dependency. Samples are normalized Float32 in [-1, 1].
class WavWriter {
  const WavWriter();

  /// Encodes [samples] at [sampleRate] into a WAV file at [path].
  Future<File> write({
    required String path,
    required Float32List samples,
    required int sampleRate,
  }) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(
      encode(samples: samples, sampleRate: sampleRate),
      flush: true,
    );
    return file;
  }

  /// Returns the bytes of a mono, 16-bit PCM WAV.
  static Uint8List encode({
    required Float32List samples,
    required int sampleRate,
  }) {
    final dataBytes = samples.length * 2;
    const headerBytes = 44;
    final bytes = BytesBuilder();
    final header = ByteData(headerBytes);

    void ascii(int offset, String s) {
      for (var i = 0; i < s.length; i++) {
        header.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    ascii(0, 'RIFF');
    header.setUint32(4, 36 + dataBytes, Endian.little); // chunk size
    ascii(8, 'WAVE');
    ascii(12, 'fmt ');
    header.setUint32(16, 16, Endian.little); // fmt chunk size
    header.setUint16(20, 1, Endian.little); // PCM
    header.setUint16(22, 1, Endian.little); // mono
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate * 2, Endian.little); // byte rate
    header.setUint16(32, 2, Endian.little); // block align
    header.setUint16(34, 16, Endian.little); // bits per sample
    ascii(36, 'data');
    header.setUint32(40, dataBytes, Endian.little);
    bytes.add(header.buffer.asUint8List());

    final pcm = ByteData(dataBytes);
    for (var i = 0; i < samples.length; i++) {
      var s = samples[i];
      if (s > 1) s = 1;
      if (s < -1) s = -1;
      pcm.setInt16(i * 2, (s * 32767).round(), Endian.little);
    }
    bytes.add(pcm.buffer.asUint8List());
    return bytes.toBytes();
  }
}
