import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ruway/features/script/domain/script_model.dart';
import 'package:ruway/features/script/domain/script_parser.dart';

void main() {
  test('parses the bundled demo play completely', () {
    final source = File('assets/scripts/mucho_ruido.txt').readAsStringSync();
    final play = const ScriptParser().parse(source, playId: 'demo');

    expect(play.title, 'MUCHO RUIDO Y POCAS NUECES');
    expect(play.acts, hasLength(1));
    expect(play.acts.single.number, 1);
    expect(play.acts.single.scenes, hasLength(1));
    expect(play.acts.single.scenes.single.title, 'EL REGRESO A MESINA');

    expect(play.speakingCast.map((c) => c.name), [
      'Leonata',
      'Hero',
      'Beatriz',
      'Don Pedro',
      'Claudio',
      'Benedicto',
      'Don Juan',
    ]);

    // Every printed line 1..66 is a line, in order, none swallowed.
    final lines = play.allLines;
    expect(lines, hasLength(66));
    expect(lines.map((l) => l.number), List.generate(66, (i) => i + 1));

    // Stage directions are directions, not speech.
    final directions = play.acts.single.scenes.single.blocks
        .whereType<StageDirection>()
        .map((d) => d.text)
        .toList();
    expect(directions, hasLength(8));
    expect(directions.first, startsWith('Jardines de la residencia'));
    expect(directions, contains(startsWith('Entran DON PEDRO')));
    expect(directions, contains(startsWith('HERO y CLAUDIO intercambian')));
    expect(directions, contains(startsWith('BEATRIZ se retira')));
    expect(directions.last, 'OSCURO.');

    // No line contains a stage direction glued onto a speech.
    for (final line in lines) {
      expect(line.text.contains('Entran '), isFalse, reason: line.id);
      expect(line.text.contains('OSCURO'), isFalse, reason: line.id);
    }

    // Per-character line counts match the script's printed numbers.
    int count(String id) => lines.where((l) => l.speakerId == id).length;
    expect(count('leonata'), 9);
    expect(count('hero'), 8);
    expect(count('beatriz'), 15);
    expect(count('don_pedro'), 9);
    expect(count('claudio'), 8);
    expect(count('benedicto'), 13);
    expect(count('don_juan'), 4);

    // Round-trip is lossless for what the app persists.
    final restored = Play.fromJson(play.toJson());
    expect(restored.allLines.length, lines.length);
    expect(restored.cast.length, play.cast.length);
  });
}
