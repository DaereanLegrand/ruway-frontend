import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ruway/features/models/model_manifest.dart';
import 'package:ruway/features/script/domain/rehearsal_settings.dart';
import 'package:ruway/features/script/domain/script_parser.dart';
import 'package:ruway/features/speech/playback_controller.dart';
import 'package:ruway/features/speech/tts_engine.dart';

/// Full read-through on device: a real parsed play, the real bundled engine in
/// its worker isolate, and the real [PlaybackController] loop. Asserts every
/// speakable line is synthesised to a file and played to its end.
///
/// ```
/// flutter test integration_test/playback_e2e_test.dart -d <device>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('renders and plays a whole play end to end', (tester) async {
    await tester.runAsync(() async {
      final raw = await rootBundle.loadString('assets/models/manifest.json');
      final manifest = ModelManifest.fromJson(
        jsonDecode(raw) as Map<String, Object?>,
      );
      final pack = manifest.byKind(ModelKind.tts)!;

      const source = '''
OBRA DE PRUEBA

ACTO I

ESCENA 1. LA NOCHE

ANA: Buenas noches, ¿estáis listos?

(El público calla.)

LUIS: Sí, empecemos ya.

ACTO II

ESCENA 1. EL FINAL

ANA: Se baja el telón.
''';
      final play = const ScriptParser().parse(source, playId: 'e2e');

      final engine = await WorkerTtsEngine.load(pack);
      final player = _RecordingLinePlayer();
      final root = await getApplicationDocumentsDirectory();
      final temp = Directory('${root.path}/e2e_lines_${DateTime.now().microsecondsSinceEpoch}')
        ..createSync(recursive: true);

      final controller = PlaybackController(
        play: play,
        settings: const RehearsalSettings(myTurn: MyTurn.spoken),
        myRoleId: null,
        pack: pack,
        voices: pack.voices,
        tts: engine,
        player: player,
        startCueId: null,
      )..cacheRoot = temp;

      final spoken = <String>[];
      controller.onLineStarted = (cue) => spoken.add(cue.text);

      await controller.play();
      // The loop advances line by line; wait for it to finish the play.
      await controller.done;

      final expected = play.allLines.map((l) => l.text).toList();
      expect(
        spoken,
        expected,
        reason: 'every line must render and play, in order, none truncated',
      );
      // Every rendered line produced a real WAV of non-trivial length.
      final wavs = temp
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.wav'))
          .toList();
      expect(wavs.length, expected.length);
      for (final wav in wavs) {
        expect(wav.lengthSync(), greaterThan(44), reason: 'a real WAV body');
      }

      controller.dispose();
      await engine.dispose();
      temp.deleteSync(recursive: true);
    });
  }, timeout: const Timeout(Duration(minutes: 5)));
}

/// A [LinePlayer] that reports each line as completed almost at once, so the
/// loop advances without real-time playback. It still exercises setFilePath →
/// play → completed, which is the loop's contract.
class _RecordingLinePlayer implements LinePlayer {
  final List<String> loaded = [];
  final _states = StreamController<ProcessingState>.broadcast();
  Duration _position = Duration.zero;

  @override
  Future<Duration?> setFilePath(String path) async {
    loaded.add(path);
    _position = Duration.zero;
    _states.add(ProcessingState.ready);
    return const Duration(milliseconds: 120);
  }

  @override
  Future<void> play() async {
    // Simulate the player reaching the end of the clip after a beat.
    await Future<void>.delayed(const Duration(milliseconds: 40));
    _position = const Duration(milliseconds: 120);
    _states.add(ProcessingState.completed);
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> seek(Duration position) async => _position = position;

  @override
  Duration get position => _position;

  @override
  Duration? get duration => const Duration(milliseconds: 120);

  @override
  Stream<ProcessingState> get processingStateStream => _states.stream;

  @override
  Future<void> dispose() async {}
}
