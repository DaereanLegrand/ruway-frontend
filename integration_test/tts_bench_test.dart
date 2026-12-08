import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ruway/features/models/model_manifest.dart';
import 'package:ruway/tools/bench/tts_bench.dart';

/// On-device benchmark of the bundled voice pack.
///
/// ```
/// flutter test integration_test/tts_bench_test.dart -d <device>
/// ```
///
/// The pocket-es pack ships in the app assets, so this materializes it into the
/// app support dir and benchmarks it there. Prints one markdown table to the
/// test log. (`BENCH_DIR`, when set, overrides the pack directory.)
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('benchmark the voice engine', (tester) async {
    final manifest = ModelManifest.fromJson(
      jsonDecode(await rootBundle.loadString('assets/models/manifest.json'))
          as Map<String, Object?>,
    );
    final ttsPack = manifest.byKind(ModelKind.tts)!;

    // Materialize the bundled pack (assets → real files) into a temp dir.
    final root = await getApplicationSupportDirectory();
    final ttsDir = Directory('${root.path}/bench/${ttsPack.id}');
    if (!ttsDir.existsSync()) ttsDir.createSync(recursive: true);
    for (final file in ttsPack.files) {
      final target = File('${ttsDir.path}/${file.name}');
      if (target.existsSync() && target.lengthSync() == file.bytes) continue;
      final data = await rootBundle.load('${ttsPack.assetDir}/${file.name}');
      target.parent.createSync(recursive: true);
      target.writeAsBytesSync(data.buffer.asUint8List(), flush: true);
    }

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
