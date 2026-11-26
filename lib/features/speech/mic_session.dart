import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

import '../models/model_manifest.dart';
import '../script/domain/script_scorer.dart';
import 'asr_engine.dart';

/// Listens to the actor's microphone and scores what they say.
///
/// This runs *alongside* playback — there is no separate "rehearse" mode. The
/// script plays; when the line being played is mine and recognition is on, the
/// mic opens, and when the line ends it is transcribed and compared.
class MicSession extends ChangeNotifier {
  MicSession({required this.asr, required this.pack});

  final SpanishAsr asr;
  final ModelPack pack;

  final _recorder = AudioRecorder();
  StreamSubscription<Amplitude>? _amplitude;
  String? _path;
  bool _recording = false;
  bool _disposed = false;

  /// 0…1, for the soundwave.
  double _level = 0;
  double get level => _level;

  bool get recording => _recording;

  /// Why the mic is not recording, when it asked and could not.
  String? get error => _error;
  String? _error;

  /// True once permission has been denied, so the UI can say so once rather
  /// than failing silently on every line.
  bool get permissionDenied => _permissionDenied;
  bool _permissionDenied = false;

  /// The last score produced, keyed by the line's cue id.
  final Map<String, RehearsalScore> scores = {};

  Future<bool> start() async {
    if (_disposed || _recording) return false;
    if (!await _recorder.hasPermission()) {
      _permissionDenied = true;
      _error = 'Sin permiso de micrófono. Actívalo en Ajustes del sistema.';
      notifyListeners();
      return false;
    }
    final dir = Directory.systemTemp;
    _path =
        '${dir.path}/ruway_take_${DateTime.now().microsecondsSinceEpoch}.wav';
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
        autoGain: true,
        echoCancel: true,
        noiseSuppress: true,
      ),
      path: _path!,
    );
    _recording = true;
    _error = null;
    _amplitude?.cancel();
    _amplitude = _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 90))
        .listen((amp) {
          if (_disposed) return;
          // dBFS (-60…0) → 0…1, with a gentle curve so quiet speech shows.
          final normalized = ((amp.current + 60) / 60).clamp(0.0, 1.0);
          final next = normalized * normalized;
          if ((next - _level).abs() < 0.02) return;
          _level = next;
          notifyListeners();
        });
    notifyListeners();
    return true;
  }

  /// Stops recording and returns the recognized text (or null when nothing).
  Future<RehearsalScore?> stopAndScore({
    required String cueId,
    required String expected,
  }) async {
    if (!_recording) return null;
    _recording = false;
    _level = 0;
    await _amplitude?.cancel();
    _amplitude = null;
    notifyListeners();

    final path = await _recorder.stop();
    if (path == null) return null;
    try {
      final bytes = await File(path).readAsBytes();
      final pcm = _dataChunk(bytes);
      if (pcm.isEmpty) return null;
      final heard = asr.recognizePcm16(pcm);
      final score = ScriptScorer.score(expected, heard);
      scores[cueId] = score;
      notifyListeners();
      return score;
    } on Object {
      return null;
    } finally {
      try {
        await File(path).delete();
      } on Object {
        // Best effort.
      }
    }
  }

  /// Cancels without scoring (seek, pause, dispose).
  Future<void> cancel() async {
    if (!_recording) return;
    _recording = false;
    _level = 0;
    await _amplitude?.cancel();
    _amplitude = null;
    try {
      final path = await _recorder.stop();
      if (path != null) await File(path).delete();
    } on Object {
      // Best effort.
    }
    if (!_disposed) notifyListeners();
  }

  static Uint8List _dataChunk(Uint8List wav) {
    for (var i = 12; i + 8 < wav.length; i++) {
      if (wav[i] == 0x64 &&
          wav[i + 1] == 0x61 &&
          wav[i + 2] == 0x74 &&
          wav[i + 3] == 0x61) {
        final size = ByteData.sublistView(wav).getUint32(i + 4, Endian.little);
        final start = i + 8;
        final end = (start + size).clamp(0, wav.length);
        if (end <= start) return Uint8List(0);
        return Uint8List.sublistView(wav, start, end);
      }
    }
    return Uint8List(0);
  }

  @override
  void dispose() {
    _disposed = true;
    _amplitude?.cancel();
    _recorder.dispose();
    super.dispose();
  }
}
