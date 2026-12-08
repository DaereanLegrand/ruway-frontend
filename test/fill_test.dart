import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ruway/features/models/model_manifest.dart';
import 'package:ruway/features/script/domain/rehearsal_settings.dart';
import 'package:ruway/features/script/domain/script_parser.dart';
import 'package:ruway/features/speech/cue_model.dart';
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
);

void main() {
  test('the fill is 0 ahead, live on the current line, 1 behind', () async {
    final play = const ScriptParser().parse(
      'OBRA\n\nACTO I\n\nESCENA 1. X\n\nANA: Uno.\n\nLUIS: Dos dos dos dos.\n',
      playId: 'p',
    );
    final controller = PlaybackController(
      play: play,
      settings: const RehearsalSettings(myTurn: MyTurn.spoken),
      myRoleId: 'ana',
      pack: _pack,
      voices: _pack.voices,
      tts: FakeTts(),
      player: FakePlayer(fixedDuration: const Duration(milliseconds: 40)),
      writer: FakeWriter(),
    )..cacheRoot = Directory.systemTemp.createTempSync('fill');

    final lineIds = controller.cues
        .where((c) => c.block.toJson()['type'] == 'line')
        .map(cueIdOf)
        .toList();
    expect(lineIds, hasLength(2));

    // Nothing has played: the first line is current, the second is ahead.
    expect(controller.fillFor(lineIds[0]), 0);
    expect(controller.fillFor(lineIds[1]), 0);

    unawaited(controller.play());
    await Future<void>.delayed(const Duration(milliseconds: 150));

    // The first line finished, so it stays filled; the second is now current.
    expect(controller.fillFor(lineIds[0]), 1);
    controller.dispose();
  });

  test('the live fill advances while the line is sounding', () async {
    final play = const ScriptParser().parse(
      'OBRA\n\nACTO I\n\nESCENA 1. X\n\nANA: Uno dos tres cuatro cinco seis.\n',
      playId: 'p',
    );
    final controller = PlaybackController(
      play: play,
      settings: const RehearsalSettings(myTurn: MyTurn.spoken),
      myRoleId: 'beatriz',
      pack: _pack,
      voices: _pack.voices,
      tts: FakeTts(),
      player: FakePlayer(fixedDuration: const Duration(milliseconds: 400)),
      writer: FakeWriter(),
    )..cacheRoot = Directory.systemTemp.createTempSync('fill-live');

    final lineId = cueIdOf(
      controller.cues.firstWhere((c) => c.block.toJson()['type'] == 'line'),
    );

    // A listener must be notified as the position moves; a screen that only
    // repaints on unrelated events is why the wash used to freeze.
    var notifies = 0;
    controller.addListener(() => notifies++);

    unawaited(controller.play());
    await Future<void>.delayed(const Duration(milliseconds: 120));
    final first = controller.fillFor(lineId);
    await Future<void>.delayed(const Duration(milliseconds: 160));
    final second = controller.fillFor(lineId);

    expect(first, greaterThan(0));
    expect(second, greaterThan(first));
    expect(second, lessThanOrEqualTo(1));
    expect(notifies, greaterThan(2), reason: 'the position must drive repaints');

    controller.dispose();
  });
}
