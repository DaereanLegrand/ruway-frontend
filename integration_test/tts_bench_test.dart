import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ruway/features/models/model_manifest.dart';
import 'package:ruway/features/script/domain/script_scorer.dart';
import 'package:ruway/tools/bench/tts_bench.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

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

  testWidgets('benchmark speech engines', (tester) async {
    const benchDir = String.fromEnvironment('BENCH_DIR');
    if (benchDir.isEmpty) {
      // ignore: avoid_print
      print('SKIP: pass --dart-define=BENCH_DIR=<dir with model folders>');
      return;
    }

    // The manifest ships as a Flutter asset, so read it through the bundle.
    final manifest = ModelManifest.fromJson(
      jsonDecode(await rootBundle.loadString('assets/models/manifest.json'))
          as Map<String, Object?>,
    );
    final ttsPack = manifest.byKind(ModelKind.tts)!;
    final asrPack = manifest.byKind(ModelKind.asr)!;

    final ttsDir = Directory('$benchDir/supertonic3');
    final asrDir = Directory('$benchDir/nemo-es');
    expect(ttsDir.existsSync(), isTrue);
    expect(asrDir.existsSync(), isTrue);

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

    // ASR leg: speak the medium line with a male voice and read it back.
    final asrVoice = ttsPack.voices.length > 5 ? ttsPack.voices[5].sid : 0;
    final tts = sherpa.OfflineTts(
      sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          supertonic: sherpa.OfflineTtsSupertonicModelConfig(
            durationPredictor: '${ttsDir.path}/duration_predictor.int8.onnx',
            textEncoder: '${ttsDir.path}/text_encoder.int8.onnx',
            vectorEstimator: '${ttsDir.path}/vector_estimator.int8.onnx',
            vocoder: '${ttsDir.path}/vocoder.int8.onnx',
            ttsJson: '${ttsDir.path}/tts.json',
            unicodeIndexer: '${ttsDir.path}/unicode_indexer.bin',
            voiceStyle: '${ttsDir.path}/voice.bin',
          ),
          numThreads: 2,
          debug: false,
        ),
      ),
    );
    final audio = tts.generate(
      text: benchLines[1].text,
      sid: asrVoice,
      speed: 1.0,
    );
    tts.free();

    final asrMs = await runAsrBench(
      asrPack,
      asrDir,
      audio.samples,
      sampleRate: audio.sampleRate,
    );
    final score = ScriptScorer.score(benchLines[1].text, lastHeard);
    out
      ..writeln()
      ..writeln(
        '**ASR ${asrPack.title}** · ${asrPack.params} · '
        '${formatBytes(asrPack.bytes)} · $asrMs ms para '
        '${(audio.samples.length / audio.sampleRate).toStringAsFixed(1)} s de audio '
        '· precisión ${score.percent} %',
      )
      ..writeln()
      ..writeln('escuchado: “$lastHeard”');

    // ignore: avoid_print
    print(out.toString());
  });
}
