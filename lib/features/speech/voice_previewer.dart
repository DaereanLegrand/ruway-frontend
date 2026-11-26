import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../models/model_manifest.dart';
import '../models/providers/models_provider.dart';
import 'tts_engine.dart';

/// A short, speakable line used to audition a voice.
const String kVoiceSampleText =
    'Buenas noches. Soy tu voz para esta obra, y así suena mi papel.';

/// Loads one TTS engine and plays voice samples through it.
///
/// Kept as a service (one engine, one player) so auditioning ten voices does
/// not load ten models; the engine is reused for every preview.
class VoicePreviewer {
  VoicePreviewer(this.manifest);

  final ModelManifest manifest;
  SupertonicTts? _tts;
  final _player = AudioPlayer();
  bool _loading = false;

  bool get isReady => _tts != null;
  bool get isLoading => _loading;

  /// Loads the engine from the installed TTS pack. Returns false when the pack
  /// is not installed or the platform cannot run it.
  Future<bool> ensureLoaded() async {
    if (_tts != null) return true;
    if (_loading) return false;
    _loading = true;
    try {
      final pack = manifest.byKind(ModelKind.tts);
      if (pack == null) return false;
      final support = await SupertonicTts.probe(pack);
      if (!support.available) return false;
      _tts = await SupertonicTts.load(pack);
      return true;
    } on Object {
      return false;
    } finally {
      _loading = false;
    }
  }

  /// Speaks [text] in [sid] at [speed]; replaces any preview already playing.
  Future<void> preview({
    required int sid,
    double speed = 1.0,
    String text = kVoiceSampleText,
  }) async {
    final tts = _tts;
    if (tts == null) return;
    final rendered = await tts.speak(
      text: text,
      sid: sid,
      speed: speed,
      language: 'es',
      numSteps: 8,
    );
    if (rendered.samples.isEmpty) return;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/ruway_preview.wav');
    sherpa.writeWave(
      filename: file.path,
      samples: rendered.samples,
      sampleRate: rendered.sampleRate,
    );
    await _player.setFilePath(file.path);
    await _player.play();
  }

  Future<void> stop() => _player.stop();

  void dispose() {
    _player.dispose();
    _tts?.dispose();
  }
}

/// One previewer per loaded manifest; disposes with the provider scope.
final voicePreviewerProvider = FutureProvider<VoicePreviewer?>((ref) async {
  final manifest = await ref.watch(modelManifestProvider.future);
  final previewer = VoicePreviewer(manifest);
  ref.onDispose(previewer.dispose);
  return previewer;
});
