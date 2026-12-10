import 'dart:io';
import 'dart:typed_data';

/// Peak-normalizes [samples] to [target] (e.g. 0.95 ≈ −0.4 dBFS).
///
/// The pocket engine returns audio at a low peak (~0.3), so playback is quiet
/// unless it is raised. Normalizing to a fixed peak makes every line audible
/// and consistent; a silent or already-loud clip is returned unchanged.
Float32List normalizePeak(Float32List samples, {double target = 0.95}) {
  var peak = 0.0;
  for (final s in samples) {
    final a = s.abs();
    if (a > peak) peak = a;
  }
  if (peak < 1e-6 || peak >= target) return samples;
  final gain = target / peak;
  final out = Float32List(samples.length);
  for (var i = 0; i < samples.length; i++) {
    out[i] = samples[i] * gain;
  }
  return out;
}

/// Writes 16-bit PCM mono WAV files in pure Dart.
///
/// sherpa-onnx's `writeWave` needs the native bindings initialised on the
/// calling isolate; doing it on the UI isolate to encode a WAV is wasteful and
/// error-prone ("Please initialize sherpa-onnx first"). Encoding a WAV is a
/// 44-byte header plus the samples, so we do it here with no native
/// dependency. Samples are normalized Float32 in [-1, 1].
class WavWriter {
  const WavWriter();

  static int _seq = 0;

  /// Encodes [samples] at [sampleRate] into a WAV file at [path].
  ///
  /// Written to a unique temp file and then renamed into place. The rename is
  /// atomic on iOS/Android/macOS, so a reader that already has the old file
  /// open keeps its complete inode even if another controller re-renders the
  /// same cue concurrently. An in-place truncate+write used to cut the line
  /// being played the moment a background warm-up reached the same cue.
  Future<File> write({
    required String path,
    required Float32List samples,
    required int sampleRate,
  }) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final bytes = encode(samples: samples, sampleRate: sampleRate);
    final tmp = File(
      '$path.${DateTime.now().microsecondsSinceEpoch}.${_seq++}.tmp',
    );
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      try {
        await tmp.rename(path);
      } on FileSystemException {
        // rename over an existing file is refused on some filesystems.
        await tmp.copy(path);
        await tmp.delete();
      }
    } finally {
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } on FileSystemException {
          // best effort
        }
      }
    }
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

  /// Decodes a mono 16-bit PCM WAV from [bytes] into normalized Float32 samples
  /// plus the sample rate.
  ///
  /// Used to load a voice reference recording for the pocket engine. Only the
  /// canonical RIFF/PCM layout is handled — which is exactly what [encode]
  /// produces and what the bundled reference clips ship as. A non-PCM or
  /// malformed file throws a [FormatException] rather than playing silence.
  static ({Float32List samples, int sampleRate}) decode(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    if (bytes.length < 44) {
      throw const FormatException('WAV demasiado corto.');
    }
    String tag(int offset) =>
        String.fromCharCodes(bytes.sublist(offset, offset + 4));
    if (tag(0) != 'RIFF' || tag(8) != 'WAVE') {
      throw const FormatException('No es un archivo WAV.');
    }

    // Walk the chunks: `fmt ` tells us the layout, `data` holds the samples.
    var offset = 12;
    int? sampleRate;
    int channels = 1;
    int bits = 16;
    int? dataOffset;
    var dataLength = 0;
    while (offset + 8 <= bytes.length) {
      final id = tag(offset);
      final size = data.getUint32(offset + 4, Endian.little);
      final body = offset + 8;
      if (id == 'fmt ') {
        final audioFormat = data.getUint16(body, Endian.little);
        channels = data.getUint16(body + 2, Endian.little);
        sampleRate = data.getUint32(body + 4, Endian.little);
        bits = data.getUint16(body + 14, Endian.little);
        if (audioFormat != 1) {
          throw const FormatException('WAV no PCM (comprimido).');
        }
      } else if (id == 'data') {
        dataOffset = body;
        dataLength = size;
        // A truncated file may claim more than it holds; clamp.
        if (dataOffset + dataLength > bytes.length) {
          dataLength = bytes.length - dataOffset;
        }
      }
      offset = body + size + (size.isOdd ? 1 : 0);
    }

    if (sampleRate == null || dataOffset == null) {
      throw const FormatException('WAV sin cabecera fmt o data.');
    }
    if (bits != 16) {
      throw FormatException('Solo se admite WAV de 16 bits (no $bits).');
    }

    final frames = dataLength ~/ (2 * channels);
    final samples = Float32List(frames);
    for (var i = 0; i < frames; i++) {
      var sum = 0.0;
      for (var c = 0; c < channels; c++) {
        final at = dataOffset + (i * channels + c) * 2;
        sum += data.getInt16(at, Endian.little) / 32768.0;
      }
      samples[i] = sum / channels;
    }
    return (samples: samples, sampleRate: sampleRate);
  }
}
