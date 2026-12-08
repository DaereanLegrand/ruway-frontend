import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:record/record.dart';

import '../../core/debug/log.dart';
import 'wav_writer.dart';

/// The sample rate the pocket engine expects; every reference is normalised to
/// it so the engine never has to resample a clip at synthesis time.
const int _kReferenceSampleRate = 24000;

/// The longest clip we keep: pocket TTS truncates references past ~10 s, and a
/// long clip is wasted work. Anything longer is trimmed.
const int _kMaxReferenceMs = 10000;

/// Imports a picked audio file, or records a fresh one, and normalises it to a
/// mono 16 kHz… no — 24 kHz 16-bit PCM WAV the pocket engine clones from.
///
/// Decoding of mp3/m4a/aac goes through the OS decoders (`flutter_soloud`);
/// the result is written with the pure-Dart [WavWriter], so there is no FFmpeg
/// and no GPL in the build.
class VoiceCloner {
  VoiceCloner();

  final _recorder = AudioRecorder();

  /// Picks an audio file and returns its normalised WAV bytes, or null if the
  /// user cancelled.
  Future<Uint8List?> importFromFile() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['wav', 'm4a', 'mp3', 'aac', 'ogg', 'flac'],
    );
    final path = picked.singleOrNull?.path;
    if (path == null) return null;
    dlog('voice.import', 'picked $path');
    return _normalize(File(path));
  }

  /// Records [seconds] of microphone audio and returns normalised WAV bytes.
  Future<Uint8List?> record({int seconds = 6}) async {
    if (!await _recorder.hasPermission()) {
      throw const VoiceClipException(
        'Ruway necesita permiso del micrófono para grabar tu voz.',
      );
    }
    final dir = Directory.systemTemp.createTempSync('ruway_rec_');
    final path = '${dir.path}/clip.wav';
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: _kReferenceSampleRate,
        numChannels: 1,
      ),
      path: path,
    );
    await Future<void>.delayed(Duration(seconds: seconds));
    final recorded = await _recorder.stop();
    if (recorded == null) return null;
    dlog('voice.record', 'recorded $recorded');
    final bytes = await _normalize(File(recorded));
    // Best-effort cleanup of the temp recording.
    try {
      await dir.delete(recursive: true);
    } on Object {
      // A leftover temp file is harmless.
    }
    return bytes;
  }

  Future<void> dispose() => _recorder.dispose();

  /// Decodes [file] to mono Float32 at 24 kHz and re-encodes as WAV.
  Future<Uint8List> _normalize(File file) async {
    final soloud = SoLoud.instance;
    if (!soloud.isInitialized) {
      await soloud.init(
        sampleRate: _kReferenceSampleRate,
        channels: Channels.mono,
        lowLatency: false,
      );
    }
    // `readSamplesFromFile` resamples equally spaced to the configured rate; we
    // ask for the largest sensible count and then cap the duration.
    final maxSamples = _kReferenceSampleRate * _kMaxReferenceMs ~/ 1000;
    final raw = await soloud.readSamplesFromFile(file.path, maxSamples);
    final samples = Float32List.fromList(
      raw.length > maxSamples ? raw.sublist(0, maxSamples) : raw,
    );
    if (samples.isEmpty) {
      throw const VoiceClipException('No se pudo leer audio del archivo.');
    }
    dlog(
      'voice.normalize',
      '${samples.length} samples '
          '(${(samples.length / _kReferenceSampleRate).toStringAsFixed(1)}s)',
    );
    return WavWriter.encode(
      samples: samples,
      sampleRate: _kReferenceSampleRate,
    );
  }
}

/// A user-facing failure while making a voice clip.
class VoiceClipException implements Exception {
  const VoiceClipException(this.message);
  final String message;
  @override
  String toString() => message;
}
