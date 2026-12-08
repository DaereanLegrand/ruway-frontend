import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ruway/features/models/model_manifest.dart';
import 'package:ruway/features/script/domain/rehearsal_settings.dart';
import 'package:ruway/features/script/domain/script_parser.dart';
import 'package:ruway/features/speech/playback_controller.dart';

import 'playback_controller_test.dart' show FakeTts, FakePlayer, FakeWriter;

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
  voices: [
    VoiceOption(id: 'F1', sid: 0, label: 'Alba', gender: 'f', hint: 'x'),
    VoiceOption(id: 'F2', sid: 1, label: 'Coral', gender: 'f', hint: 'x'),
    VoiceOption(id: 'M1', sid: 5, label: 'Bruno', gender: 'm', hint: 'x'),
    VoiceOption(id: 'M2', sid: 6, label: 'Néstor', gender: 'm', hint: 'x'),
  ],
);

const _source =
    'OBRA\n\nACTO I\n\nESCENA 1. X\n\nANA: Uno.\n\nLUIS: Dos dos dos.\n';

PlaybackController _controller(FakeTts tts, Directory root) {
  final play = const ScriptParser().parse(_source, playId: 'p');
  return PlaybackController(
    play: play,
    settings: const RehearsalSettings(myTurn: MyTurn.spoken),
    myRoleId: 'beatriz',
    pack: _pack,
    voices: _pack.voices,
    tts: tts,
    player: FakePlayer(),
    writer: FakeWriter(),
  )..cacheRoot = root;
}

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('ruway_cache_'));
  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('warmUp renders the whole script and reports full progress', () async {
    final tts = FakeTts();
    final controller = _controller(tts, root);

    expect(controller.speakableCount, 2, reason: 'two spoken lines');
    expect(controller.warmUpProgress, 0);

    await controller.warmUp();

    expect(controller.warmUpProgress, 1);
    expect(controller.readyCount, controller.speakableCount);
    expect(tts.spoken, hasLength(2));
    controller.dispose();
  });

  test('a fresh controller restores the WAVs from disk, no re-synthesis',
      () async {
    final first = _controller(FakeTts(), root);
    await first.warmUp();
    expect(first.warmUpProgress, 1);
    first.dispose();

    // A second session: nothing in memory, but every line is already on disk.
    final tts = FakeTts();
    final second = _controller(tts, root);
    await second.restore();

    expect(second.warmUpProgress, 1, reason: 'restore repopulated the cache');
    await second.warmUp();
    expect(tts.spoken, isEmpty, reason: 'nothing had to be re-rendered');
    second.dispose();
  });

  test('changing the voice changes the cache key, so audio is re-rendered',
      () async {
    final first = _controller(FakeTts(), root);
    await first.warmUp();
    first.dispose();

    // Same play text, different cast: the ids differ, so the old WAVs do not
    // match and the lines are rendered again.
    final play = const ScriptParser().parse(_source, playId: 'p');
    final recast = play.withVoices({'ana': 'M2', 'luis': 'F1'});
    final tts = FakeTts();
    final controller = PlaybackController(
      play: recast,
      settings: const RehearsalSettings(myTurn: MyTurn.spoken),
      myRoleId: 'beatriz',
      pack: _pack,
      voices: _pack.voices,
      tts: tts,
      player: FakePlayer(),
      writer: FakeWriter(),
    )..cacheRoot = root;
    await controller.restore();
    await controller.warmUp();

    expect(tts.spoken, hasLength(2), reason: 'new voices => new files');
    controller.dispose();
  });
}
