import 'package:flutter_test/flutter_test.dart';
import 'package:ruway/features/script/domain/script_model.dart';

Play _play() => Play(
  id: 'p',
  title: 'T',
  cast: const [
    Character(id: 'ana', name: 'Ana'),
    Character(id: 'luis', name: 'Luis'),
  ],
  acts: [
    Act(
      id: 'a1',
      number: 1,
      title: 'ACTO UNO',
      scenes: [
        const Scene(
          id: 'a1s1',
          number: 1,
          title: 'UNO',
          blocks: [ScriptLine(id: 'l1', speakerId: 'ana', text: 'Hola.')],
        ),
        const Scene(
          id: 'a1s2',
          number: 2,
          title: 'DOS',
          blocks: [
            ScriptLine(id: 'l2', speakerId: 'ana', text: 'A.'),
            ScriptLine(id: 'l3', speakerId: 'luis', text: 'B.'),
            ScriptLine(id: 'l4', speakerId: 'ana', text: 'C.'),
          ],
        ),
      ],
    ),
  ],
);

void main() {
  test('scene speakerIds are unique and in first-appearance order', () {
    final play = _play();
    final scene2 = play.acts.single.scenes.firstWhere((s) => s.number == 2);
    expect(scene2.speakerIds, ['ana', 'luis']);
  });

  test('withSceneEdited changes act and scene metadata and keeps order', () {
    final play = _play();
    final edited = play.withSceneEdited(
      'a1s2',
      (s) => s.copyWith(number: 5, title: 'CINCO'),
      (a) => a.copyWith(number: 2, title: 'ACTO DOS'),
    );
    expect(edited.acts.single.number, 2);
    expect(edited.acts.single.title, 'ACTO DOS');
    final numbers = edited.acts.single.scenes.map((s) => s.number).toList();
    expect(numbers, [1, 5]);
    expect(
      edited.acts.single.scenes.firstWhere((s) => s.number == 5).title,
      'CINCO',
    );
  });

  test('withSceneRemoved drops the scene and empty acts', () {
    final play = _play();
    final one = play
        .withSceneRemoved('a1s1')
        .withSceneRemoved('a1s2');
    expect(one.acts, isEmpty);
    final keep = play.withSceneRemoved('a1s2');
    expect(keep.scenes, 1);
  });

  test('withMyRole sets and clears the role', () {
    final play = _play();
    expect(play.withMyRole('ana').myRoleId, 'ana');
    expect(play.withMyRole('ana').withMyRole(null).myRoleId, isNull);
  });

  test('withTitle renames without touching the rest', () {
    final play = _play();
    final renamed = play.withTitle('Nuevo');
    expect(renamed.title, 'Nuevo');
    expect(renamed.lineCount, play.lineCount);
  });
}
