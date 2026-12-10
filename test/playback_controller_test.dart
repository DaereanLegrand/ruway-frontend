import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:ruway/features/models/model_manifest.dart';
import 'package:ruway/features/script/domain/rehearsal_settings.dart';
import 'package:ruway/features/script/domain/script_model.dart';
import 'package:ruway/features/script/domain/script_parser.dart';
import 'package:ruway/features/speech/playback_controller.dart';
import 'package:ruway/features/speech/tts_engine.dart';

/// TTS stand-in: instant, with a duration proportional to the text.
class FakeTts implements TtsEngine {
  final List<String> spoken = [];
  final List<double> speeds = [];

  @override
  ModelPack get pack => throw UnimplementedError();

  @override
  Future<RenderedSpeech> speak({
    required String text,
    required TtsVoice voice,
    double speed = 1.0,
    String language = 'es',
    int numSteps = 8,
  }) async {
    spoken.add(text);
    speeds.add(speed);
    // ~1 char = 2 ms, so a 20-char line is 40 ms.
    final milliseconds = (text.length * 2).clamp(1, 100000);
    return RenderedSpeech(
      samples: Float32List(milliseconds * 24),
      sampleRate: 24000,
      elapsed: Duration.zero,
    );
  }

  @override
  Future<void> dispose() async {}
}

/// Writes plain files; the real writer needs native sherpa bindings.
class FakeWriter implements LineWriter {
  @override
  Future<File> write({
    required String path,
    required Float32List samples,
    required int sampleRate,
  }) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    // 2 bytes per sample + a 44-byte header, so the fake player can derive a
    // duration from the file exactly like the real one does.
    await file.writeAsBytes([0, ...List<int>.filled(samples.length * 2, 0)]);
    return file;
  }
}

/// Player stand-in that completes after the line's duration.
class FakePlayer implements LinePlayer {
  FakePlayer({this.fixedDuration});

  /// When set, every file lasts this long; otherwise the TTS duration is used.
  final Duration? fixedDuration;

  final _states = StreamController<ProcessingState>.broadcast();
  final _positions = StreamController<Duration>.broadcast();
  String? currentPath;
  Duration _position = Duration.zero;
  bool _playing = false;
  bool _disposed = false;

  /// Every play() call, with the path that was sounding.
  final List<String> plays = [];
  final List<Duration> seeks = [];

  @override
  Future<Duration?> setFilePath(String path) async {
    currentPath = path;
    _position = Duration.zero;
    // A real player reports `ready` once the source is loaded; the controller
    // relies on that to overwrite the previous line's terminal state.
    _states.add(ProcessingState.ready);
    return fixedDuration;
  }

  Timer? _advance;

  @override
  Future<void> play() async {
    _playing = true;
    plays.add(currentPath!);
    final total = fixedDuration ?? _durationFromFile(currentPath!);
    // Advance the reported position the way a real player does, so a pause has
    // a non-zero position to resume from.
    final from = _position;
    final watch = Stopwatch()..start();
    _advance?.cancel();
    _advance = Timer.periodic(const Duration(milliseconds: 5), (_) {
      if (!_playing) return;
      _position = from + watch.elapsed;
      _positions.add(_position);
    });
    await Future<void>.delayed(total);
    _advance?.cancel();
    if (_disposed) return;
    if (_playing) _states.add(ProcessingState.completed);
  }

  Duration _durationFromFile(String path) {
    final file = File(path);
    if (!file.existsSync()) return const Duration(milliseconds: 1);
    // FakeWriter: 1 marker byte + 2 bytes per sample; 24 samples per ms.
    final samples = (file.lengthSync() - 1) ~/ 2;
    return Duration(milliseconds: (samples / 24).round().clamp(1, 100000));
  }

  @override
  Future<void> pause() async {
    _playing = false;
  }

  @override
  Future<void> stop() async {
    _playing = false;
    _states.add(ProcessingState.idle);
  }

  @override
  Future<void> seek(Duration position) async {
    _position = position;
    seeks.add(position);
  }

  @override
  Duration get position => _position;

  @override
  Duration? get duration => fixedDuration;

  @override
  Stream<ProcessingState> get processingStateStream => _states.stream;

  @override
  Future<void> dispose() async {
    _disposed = true;
    _advance?.cancel();
    await _states.close();
    await _positions.close();
  }
}

const _pack = ModelPack(
  id: 'x',
  kind: ModelKind.tts,
  title: 't',
  subtitle: 's',
  params: '1',
  languages: ['es'],
  license: 'x',
  bytes: 1,
  engine: 'supertonic',
  files: [],
);

const _source = '''
OBRA DE PRUEBA

ACTO I

ESCENA 1. TRES LÍNEAS

ANA: Uno.

LUIS: Dos dos dos dos dos.

ANA: Tres.
''';

const _pocketPack = ModelPack(
  id: 'pocket',
  kind: ModelKind.tts,
  title: 't',
  subtitle: 's',
  params: '1',
  languages: ['es'],
  license: 'x',
  bytes: 1,
  engine: 'pocket',
  files: [],
);

late Directory _cacheRoot;

PlaybackController _controller(
  FakeTts tts,
  FakePlayer player, {
  RehearsalSettings settings = const RehearsalSettings(myTurn: MyTurn.spoken),
  String myRoleId = 'ana',
}) {
  final play = const ScriptParser().parse(_source, playId: 'p');
  return PlaybackController(
    play: play,
    settings: settings,
    myRoleId: myRoleId,
    pack: _pack,
    voices: _pack.voices,
    tts: tts,
    player: player,
    writer: FakeWriter(),
  )..cacheRoot = _cacheRoot;
}

void main() {
  setUp(() {
    _cacheRoot = Directory.systemTemp.createTempSync('ruway_test_');
  });

  tearDown(() {
    if (_cacheRoot.existsSync()) _cacheRoot.deleteSync(recursive: true);
  });

  test('plays every line to its own end, in order, cutting none', () async {
    final tts = FakeTts();
    final player = FakePlayer();
    final controller = _controller(tts, player);

    final started = <String>[];
    final finished = <String>[];
    controller.onLineStarted = (cue) => started.add(cue.text);
    controller.onLineFinished = (cue) => finished.add(cue.text);

    unawaited(controller.play());
    await Future<void>.delayed(const Duration(milliseconds: 200));

    // Headers take no time and are never spoken.
    expect(tts.spoken, ['Uno.', 'Dos dos dos dos dos.', 'Tres.']);
    expect(started, tts.spoken);
    expect(
      finished,
      tts.spoken,
      reason: 'every line must reach its end; a shorter list means truncation',
    );
    expect(player.plays.length, 3);
    controller.dispose();
  });

  test('headers render but are skipped by playback', () async {
    final tts = FakeTts();
    final controller = _controller(tts, FakePlayer());

    final kinds = controller.cues
        .map((c) => c.block.runtimeType.toString())
        .toList();
    expect(kinds, contains('ScriptHeader'));
    expect(controller.cues.length, 5, reason: 'ACTO + ESCENA + 3 lines');
    controller.dispose();
  });

  test('resuming after pause continues the same line, not a restart', () async {
    final tts = FakeTts();
    // A long line so the pause lands in the middle.
    final player = FakePlayer(fixedDuration: const Duration(milliseconds: 300));
    final controller = _controller(tts, player);

    unawaited(controller.play());
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await controller.pause();
    final indexAtPause = controller.index;

    // `play()` returns when the run starts; it must not block for the act.
    await controller.play();
    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(controller.index, indexAtPause);
    // A seek was issued on resume, proving the line did not start over.
    expect(player.seeks, isNotEmpty);
    controller.dispose();
  });

  test('after a pause, the remaining lines still play in full', () async {
    final tts = FakeTts();
    final player = FakePlayer(fixedDuration: const Duration(milliseconds: 120));
    final controller = _controller(tts, player);
    final finished = <String>[];
    controller.onLineFinished = (cue) => finished.add(cue.text);

    unawaited(controller.play());
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await controller.pause();

    unawaited(controller.play());
    await Future<void>.delayed(const Duration(milliseconds: 500));

    // Every line still reaches its own end after the interruption: the stale
    // `idle` state must never be read as "finished".
    expect(finished, ['Uno.', 'Dos dos dos dos dos.', 'Tres.']);
    controller.dispose();
  });

  test(
    'tapping the sounding bubble pauses it in place and resumes it',
    () async {
      final tts = FakeTts();
      final player = FakePlayer(
        fixedDuration: const Duration(milliseconds: 300),
      );
      final controller = _controller(tts, player, myRoleId: 'nobody');

      unawaited(controller.play());
      await Future<void>.delayed(const Duration(milliseconds: 90));
      final playingIndex = controller.index;
      expect(controller.playing, isTrue);

      // Tapping the line that is sounding pauses it without moving.
      await controller.toggleAt(playingIndex);
      expect(controller.playing, isFalse);
      expect(controller.index, playingIndex);

      // Tapping it again resumes the same line (a seek proves it did not restart
      // from a different cue).
      await controller.toggleAt(playingIndex);
      expect(controller.index, playingIndex);
      expect(controller.playing, isTrue);
      controller.dispose();
    },
  );

  test('the play speed is inherited, and one line can override it', () async {
    final play = const ScriptParser().parse(
      'OBRA\n\nVelocidad: 0.8\n\nACTO I\n\nESCENA 1. X\n\nANA: Hola.\n\nLUIS: Adiós.\n',
      playId: 'p',
    );
    expect(play.speed, 0.8);

    final line = play.allLines.first;
    final fast = play.withLineSpeed(line.id, 1.25);
    expect(fast.allLines.first.speed, 1.25);
    // The other line still inherits the play's speed.
    expect(fast.allLines.last.speed, isNull);
    expect(fast.speed, 0.8);

    final cleared = fast.withLineSpeed(line.id, null);
    expect(cleared.allLines.first.speed, isNull);
  });

  test('synthesis receives the play speed', () async {
    final tts = FakeTts();
    final player = FakePlayer();
    final play = const ScriptParser().parse(
      'OBRA\n\nVelocidad: 0.8\n\nACTO I\n\nESCENA 1. X\n\nANA: Hola.\n',
      playId: 'p',
    );
    final controller = PlaybackController(
      play: play,
      settings: const RehearsalSettings(myTurn: MyTurn.spoken),
      myRoleId: 'ana',
      pack: _pack,
      voices: _pack.voices,
      tts: tts,
      player: player,
      writer: FakeWriter(),
    )..cacheRoot = _cacheRoot;
    unawaited(controller.play());
    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(tts.speeds, isNotEmpty);
    // 0.8 (script) × the character's own tilt, which stays within ±4 %.
    expect(tts.speeds.first, closeTo(0.8, 0.04));
    controller.dispose();
  });

  group('handing the turn to the actor', () {
    late FakeTts tts;
    late FakePlayer player;

    setUp(() {
      tts = FakeTts();
      player = FakePlayer();
    });

    test('does NOT speak my lines when the mode holds them', () async {
      final controller = _controller(
        tts,
        player,
        settings: const RehearsalSettings(myTurn: MyTurn.hold),
      );
      unawaited(controller.play());
      await Future<void>.delayed(const Duration(milliseconds: 150));

      // Ana is "me": the app must have spoken only Luis's line.
      expect(tts.spoken, isNot(contains('Uno.')));
      expect(tts.spoken, isNot(contains('Tres.')));
      expect(tts.spoken, contains('Dos dos dos dos dos.'));

      // And it must be parked on my first line, waiting.
      expect(controller.waitingForActor, isTrue);
      expect(controller.cues[controller.index].text, 'Uno.');
      controller.dispose();
    });

    test('advances only after the actor releases the hold', () async {
      final controller = _controller(
        tts,
        player,
        settings: const RehearsalSettings(myTurn: MyTurn.hold),
      );
      final started = <String>[];
      controller.onMyTurnStarted = (cue) => started.add(cue.text);

      unawaited(controller.play());
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(started, ['Uno.']);

      // Still parked: nothing moves until the actor says so.
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(started, ['Uno.']);
      expect(controller.waitingForActor, isTrue);

      controller.releaseHold();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      // Now the app speaks Luis's line, then parks on my next line.
      expect(tts.spoken, contains('Dos dos dos dos dos.'));
      controller.dispose();
    });

    test('a listen-through speaks my lines too', () async {
      final controller = _controller(
        tts,
        player,
        settings: const RehearsalSettings(myTurn: MyTurn.spoken),
      );
      unawaited(controller.play());
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(tts.spoken, contains('Uno.'));
      expect(tts.spoken, contains('Tres.'));
      controller.dispose();
    });
  });

  test(
    'editing or regenerating one line never re-renders the whole play',
    () async {
      final tts = FakeTts();
      final controller = _controller(tts, FakePlayer());
      await controller.warmUp();
      expect(tts.spoken, contains('Uno.'));

      ScriptLine? line;
      for (final act in controller.script.acts) {
        for (final scene in act.scenes) {
          for (final block in scene.blocks) {
            if (block is ScriptLine && block.text == 'Uno.') line = block;
          }
        }
      }
      expect(line, isNotNull);

      final before = tts.spoken.length;
      final updated = controller.script.withLineText(line!.id, 'Uno editado.');
      await controller.applyPlayEdit(updated, lineId: line.id);
      expect(tts.spoken.length, before + 1);
      expect(tts.spoken.last, 'Uno editado.');
      expect(
        controller.script.acts
            .expand((a) => a.scenes)
            .expand((s) => s.blocks)
            .whereType<ScriptLine>()
            .any((b) => b.text == 'Uno editado.'),
        isTrue,
      );

      final afterEdit = tts.spoken.length;
      await controller.regenerateLine(line.id);
      expect(tts.spoken.length, afterEdit + 1);
      expect(tts.spoken.last, 'Uno editado.');
      controller.dispose();
    },
  );

  test(
    'pocket lines reach the engine capitalized and closed with a period',
    () async {
      final play = const ScriptParser().parse(
        'OBRA\n\nACTO I\n\nESCENA 1. X\n\nANA: hola mundo\n',
        playId: 'pocket',
      );
      final tts = FakeTts();
      final controller = PlaybackController(
        play: play,
        settings: const RehearsalSettings(myTurn: MyTurn.spoken),
        myRoleId: null,
        pack: _pocketPack,
        voices: const [],
        tts: tts,
        player: FakePlayer(),
        writer: FakeWriter(),
      )..cacheRoot = _cacheRoot;

      await controller.warmUp();
      // The shipped 2.0.3 native Pocket engine drops the last word unless the
      // line is capitalized and terminated; the controller must do it.
      expect(tts.spoken, contains('Hola mundo.'));
      controller.dispose();
    },
  );
  test('empty lines/directions never reach the TTS engine', () async {
    const src = '''
OBRA

ACTO I

ESCENA 1. VACÍA

ANA:

LUIS: Hola.
''';
    final play = const ScriptParser().parse(src, playId: 'empty');
    final tts = FakeTts();
    final controller = PlaybackController(
      play: play,
      settings: const RehearsalSettings(myTurn: MyTurn.spoken),
      myRoleId: 'ana',
      pack: _pack,
      voices: _pack.voices,
      tts: tts,
      player: FakePlayer(),
      writer: FakeWriter(),
    )..cacheRoot = _cacheRoot;

    await controller.warmUp();
    unawaited(controller.play());
    await Future<void>.delayed(const Duration(milliseconds: 200));

    // sherpa's native generate aborts on empty text, so the controller must
    // filter it out before calling the engine.
    expect(tts.spoken, isNotEmpty);
    expect(tts.spoken.every((t) => t.trim().isNotEmpty), isTrue);
    controller.dispose();
  });

  test('currentOrNull is null past the last line (never throws)', () async {
    final tts = FakeTts();
    final controller = _controller(tts, FakePlayer());
    unawaited(controller.play());
    await Future<void>.delayed(const Duration(milliseconds: 300));

    // The run finished: the listener still fires one last time. Reading
    // `current` here would index past the end (the grey-ErrorWidget crash);
    // currentOrNull must return null instead.
    expect(controller.atEnd, isTrue);
    expect(() => controller.currentOrNull, returnsNormally);
    expect(controller.currentOrNull, isNull);
    controller.dispose();
  });
}
