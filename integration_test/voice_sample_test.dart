import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ruway/features/models/model_manifest.dart';
import 'package:ruway/features/speech/tts_engine.dart';
import 'package:ruway/features/speech/wav_writer.dart';

/// End-to-end smoke of the shipped engine: bundled pack → reference clip →
/// synthesis with the REAL `WorkerTtsEngine`, writing a WAV per voice so the
/// audio can be auditioned. Not part of the normal gate; run manually:
///
/// ```
/// flutter test integration_test/voice_sample_test.dart -d <device>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('renders a Spanish sample per voice', (tester) async {
    // Engine load + clip-conditioned renders run off the UI isolate; drive them
    // inside runAsync so the test clock does not time them out.
    await tester.runAsync(() async {
      final raw = await rootBundle.loadString('assets/models/manifest.json');
      final manifest = ModelManifest.fromJson(
        jsonDecode(raw) as Map<String, Object?>,
      );
      final pack = manifest.byKind(ModelKind.tts)!;

      // CPU is the shipped path and the only one that runs under the simulator;
      // CoreML/NNAPI need a real device.
      final engine = await WorkerTtsEngine.load(pack);
      final outDir = await getApplicationDocumentsDirectory();
      final dir = Directory('${outDir.path}/voice_samples');
      if (!dir.existsSync()) dir.createSync(recursive: true);

      const line =
          'Buenas noches. Soy tu voz para esta obra, y así suena mi papel.';
      for (final option in pack.voices) {
        final voice = await TtsVoice.resolve(pack, option);
        final speech = await engine.speak(
          text: line,
          voice: voice,
          speed: 1.0,
          language: 'es',
          numSteps: pack.numSteps,
        );
        final file = File('${dir.path}/${option.id}.wav');
        await file.writeAsBytes(
          WavWriter.encode(
            samples: speech.samples,
            sampleRate: speech.sampleRate,
          ),
          flush: true,
        );
        // ignore: avoid_print
        print(
          'SAMPLE ${option.id} -> ${file.path} '
          '(${speech.seconds.toStringAsFixed(2)}s)',
        );
      }
      await engine.dispose();
    });
  }, timeout: const Timeout(Duration(minutes: 5)));
}
