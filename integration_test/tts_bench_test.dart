import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ruway/features/models/model_manifest.dart';
import 'package:ruway/tools/bench/tts_bench.dart';

/// On-device benchmark. Needs the model files on the host; run with:
///
/// ```
/// flutter test integration_test/tts_bench_test.dart -d <device> \
///   --dart-define=BENCH_DIR=$HOME/Downloads/ruway-models
/// ```
///
/// Prints one markdown table per pack to the test log. This is the data the
/// model decision is based on — no claims without a number.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('benchmark the voice engine', (tester) async {
    const benchDir = String.fromEnvironment('BENCH_DIR');
    if (benchDir.isEmpty) {
      // ignore: avoid_print
      print('SKIP: pass --dart-define=BENCH_DIR=<dir with model folders>');
      return;
    }

    final manifest = ModelManifest.fromJson(
      jsonDecode(await rootBundle.loadString('assets/models/manifest.json'))
          as Map<String, Object?>,
    );
    final ttsPack = manifest.byKind(ModelKind.tts)!;

    final ttsDir = Directory('$benchDir/supertonic3');
    expect(ttsDir.existsSync(), isTrue);

    final out = StringBuffer()
      ..writeln()
      ..writeln('## Ruway speech benchmark')
      ..writeln(
        'device: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      )
      ..writeln()
      ..writeln(benchHeader(ttsPack))
      ..writeln()
      ..writeln(
        '| línea | carga (ms) | síntesis (ms) | audio (ms) | RTF | audio (s) |',
      )
      ..writeln('|---|---|---|---|---|---|');

    final results = await runTtsBench(ttsPack, ttsDir);
    for (final result in results) {
      out.writeln(result.toMarkdown());
    }

    // ignore: avoid_print
    print(out.toString());
  });
}
