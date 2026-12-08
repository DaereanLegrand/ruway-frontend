import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ruway/features/models/model_downloader.dart';
import 'package:ruway/features/models/model_manifest.dart';
import 'package:ruway/features/speech/domain/custom_voice.dart';
import 'package:ruway/features/speech/tts_engine.dart';

/// End-to-end of the new voice pipeline: take a real reference clip, store it
/// as a user voice, resolve it back to engine PCM, and speak with it — proving
/// a cloned voice is interchangeable with a bundled preset.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('creates a voice from a clip and speaks with it', (tester) async {
    await tester.runAsync(() async {
      final raw = await rootBundle.loadString('assets/models/manifest.json');
      final manifest = ModelManifest.fromJson(
        jsonDecode(raw) as Map<String, Object?>,
      );
      final pack = manifest.byKind(ModelKind.tts)!;

      // 1. A "recording": the bundled alba clip stands in for a mic capture.
      final store = ModelPackStore();
      await store.materialize(pack);
      final dir = await store.packDirectory(pack.id);
      final alba = await File('${dir.path}/voices/alba.wav').readAsBytes();

      // 2. Store it as a user voice.
      final root = await getApplicationSupportDirectory();
      final customDir = Directory('${root.path}/custom_voices_test')
        ..createSync(recursive: true);
      final repo = CustomVoiceRepository(root: () async => customDir);
      final voice = await repo.add(
        name: 'Voz de prueba',
        gender: 'f',
        wavBytes: alba,
        durationMs: 3000,
      );
      expect(File(voice.file).existsSync(), isTrue);

      // 3. Resolve it like any cast option and speak.
      final option = voice.toOption();
      final engine = await WorkerTtsEngine.load(pack);
      final resolved = await TtsVoice.resolve(pack, option);
      expect(resolved.referenceAudio, isNotNull);
      expect(resolved.referenceSampleRate, greaterThan(0));

      final speech = await engine.speak(
        text: 'Esta es mi propia voz clonada.',
        voice: resolved,
        speed: 1.0,
        language: 'es',
        numSteps: pack.numSteps,
      );
      expect(speech.samples.length, greaterThan(0));
      // A real line, not the 40s runaway: a few seconds of audio.
      expect(speech.seconds, greaterThan(0.5));
      expect(speech.seconds, lessThan(12));

      await engine.dispose();
      customDir.deleteSync(recursive: true);
    });
  }, timeout: const Timeout(Duration(minutes: 5)));
}
