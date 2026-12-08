import 'dart:io';
import 'dart:typed_data';

import 'package:ruway/features/models/model_manifest.dart';
import 'package:ruway/features/speech/wav_writer.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Headless benchmark for a model pack directory.
///
/// Runs on a simulator or device (it needs the sherpa FFI plugin). Usage:
///
/// ```
/// flutter test integration_test/tts_bench_test.dart -d <device> \
///   --dart-define=BENCH_DIR=/abs/path/to/models
/// ```
///
/// It prints a markdown report to stdout; CI logs are the report store.
class BenchLine {
  const BenchLine({required this.label, required this.text});

  final String label;
  final String text;
}

const benchLines = <BenchLine>[
  BenchLine(
    label: 'short',
    text: '¿Todos están bien? ¿Incluso el señor Benedicto?',
  ),
  BenchLine(
    label: 'medium',
    text:
        'Porque él siempre me da motivos. Es un hombre extraordinario: puede '
        'hablar durante una hora sin decir absolutamente nada.',
  ),
  BenchLine(
    label: 'long',
    text:
        'Beatriz, todavía no ha llegado y ya empiezas a burlarte de él. Pues '
        'tendrás oportunidad de decírselo personalmente. Acaban de anunciar su '
        'llegada y la casa entera se prepara para recibir a los soldados.',
  ),
];

class TtsBenchResult {
  const TtsBenchResult({
    required this.label,
    required this.loadMs,
    required this.wallMs,
    required this.audioMs,
    required this.samples,
    required this.sampleRate,
  });

  final String label;
  final int loadMs;
  final int wallMs;
  final int audioMs;
  final int samples;
  final int sampleRate;

  double get rtf => audioMs == 0 ? 0 : wallMs / audioMs;

  String toMarkdown() {
    return '| $label | $loadMs | $wallMs | $audioMs | '
        '${rtf.toStringAsFixed(3)} | ${(samples / sampleRate).toStringAsFixed(2)} |';
  }
}

/// Loads the first voice's bundled reference clip from [packDir].
Float32List _loadReference(ModelPack pack, Directory packDir) {
  final ref = pack.voices.firstOrNull?.reference;
  if (ref == null) return Float32List(0);
  final file = File('${packDir.path}/$ref');
  if (!file.existsSync()) return Float32List(0);
  return WavWriter.decode(file.readAsBytesSync()).samples;
}

/// Runs the TTS half of the benchmark against an installed pack.
Future<List<TtsBenchResult>> runTtsBench(
  ModelPack pack,
  Directory packDir, {
  int? numThreads,
}) async {
  await sherpa.initBindingsAsync();
  final loadWatch = Stopwatch()..start();
  final config = sherpa.OfflineTtsConfig(
    model: sherpa.OfflineTtsModelConfig(
      pocket: sherpa.OfflineTtsPocketModelConfig(
        lmFlow: '${packDir.path}/${pack.pocket!.lmFlow}',
        lmMain: '${packDir.path}/${pack.pocket!.lmMain}',
        encoder: '${packDir.path}/${pack.pocket!.encoder}',
        decoder: '${packDir.path}/${pack.pocket!.decoder}',
        textConditioner: '${packDir.path}/${pack.pocket!.textConditioner}',
        vocabJson: '${packDir.path}/${pack.pocket!.vocabJson}',
        tokenScoresJson: '${packDir.path}/${pack.pocket!.tokenScoresJson}',
      ),
      numThreads: numThreads ?? pack.numThreads,
      debug: false,
      provider: 'cpu',
    ),
  );
  final tts = sherpa.OfflineTts(config);
  loadWatch.stop();
  final loadMs = loadWatch.elapsedMilliseconds;

  final reference = _loadReference(pack, packDir);

  final results = <TtsBenchResult>[];
  for (final line in benchLines) {
    final watch = Stopwatch()..start();
    final audio = tts.generateWithConfig(
      text: line.text,
      config: sherpa.OfflineTtsGenerationConfig(
        speed: 1.0,
        referenceAudio: reference,
        referenceSampleRate: pack.sampleRate,
        numSteps: pack.numSteps,
        extra: {'lang': 'es'},
      ),
    );
    watch.stop();
    results.add(
      TtsBenchResult(
        label: line.label,
        loadMs: loadMs,
        wallMs: watch.elapsedMilliseconds,
        audioMs: (audio.samples.length / audio.sampleRate * 1000).round(),
        samples: audio.samples.length,
        sampleRate: audio.sampleRate,
      ),
    );
  }
  tts.free();
  return results;
}

String benchHeader(ModelPack pack) {
  return '**${pack.title}** · ${pack.params} · ${formatBytes(pack.bytes)} · '
      '${pack.license} · hilos ${pack.numThreads} · pasos ${pack.numSteps}';
}
