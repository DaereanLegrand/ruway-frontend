import 'package:flutter_test/flutter_test.dart';
import 'package:ruway/features/script/domain/script_model.dart';
import 'package:ruway/features/script/domain/language_detector.dart';
import 'package:ruway/features/script/domain/script_parser.dart';

const _sample = '''
MUCHO RUIDO Y POCAS NUECES

ACTO I

ESCENA 1. EL REGRESO A MESINA

Personajes: Leonata, Hero, Beatriz, Don Pedro, Claudio, Benedicto y Don Juan.

Jardines de la residencia de LEONATA, gobernadora de Mesina.

1. LEONATA: Hoy es un día de alegría para Mesina.

2. HERO: Me alegra saber que todos están bien.

3. BEATRIZ: ¿Todos están bien? ¿Incluso el señor Benedicto?

Entran DON PEDRO, CLAUDIO, BENEDICTO y DON JUAN.

9. DON PEDRO: ¡Señora Leonata! Es un placer regresar.

OSCURO.
''';

void main() {
  group('ScriptParser', () {
    test('keeps consecutive speaker lines with no blank line between them', () {
      final play = const ScriptParser().parse(
        'OBRA\n\nACTO I\n\nESCENA 1. X\n\nANA: Uno.\nLUIS: Dos.\nANA: Tres.\n',
        playId: 'p',
      );
      expect(play.allLines.map((l) => l.speakerId), ['ana', 'luis', 'ana']);
      expect(play.allLines.map((l) => l.text), ['Uno.', 'Dos.', 'Tres.']);
    });

    test('reads title, act, scene, cast and lines', () {
      final play = const ScriptParser().parse(_sample, playId: 'p1');
      expect(play.title, 'MUCHO RUIDO Y POCAS NUECES');
      expect(play.acts, hasLength(1));
      final act = play.acts.single;
      expect(act.number, 1);
      expect(act.scenes, hasLength(1));
      final scene = act.scenes.single;
      expect(scene.number, 1);
      expect(scene.title, 'EL REGRESO A MESINA');
      expect(scene.lines, hasLength(4));
      expect(play.speakingCast.map((c) => c.name), [
        'Leonata',
        'Hero',
        'Beatriz',
        'Don Pedro',
        'Claudio',
        'Benedicto',
        'Don Juan',
      ]);
      expect(play.cast.last.id, 'narrator');
      expect(play.cast.last.isNarrator, isTrue);
    });

    test('keeps stage directions as directions, with no speaker', () {
      final play = const ScriptParser().parse(_sample, playId: 'p1');
      final blocks = play.acts.single.scenes.single.blocks;
      final directions = blocks.whereType<StageDirection>().toList();
      expect(directions, hasLength(3));
      expect(directions.first.text, startsWith('Jardines de la residencia'));
      expect(directions.last.text, 'OSCURO.');
    });

    test('keeps the printed ordinal', () {
      final play = const ScriptParser().parse(_sample, playId: 'p1');
      final lines = play.acts.single.scenes.single.lines.toList();
      expect(lines.map((l) => l.number), [1, 2, 3, 9]);
    });

    test('derives a cast when the script has no Personajes line', () {
      const source = '''
OBRA SIN REPARTO

ACTO I

ESCENA 1. SOLOS

ANA: Hola.

LUIS: Adiós.
''';
      final play = const ScriptParser().parse(source, playId: 'p2');
      expect(play.speakingCast.map((c) => c.name), ['Ana', 'Luis']);
    });

    test('joins a speech that wraps across lines in one paragraph', () {
      const source = '''
OBRA

ACTO I

ESCENA 1. ALGO

ANA: Primera parte de la frase,
y sigue aquí abajo.
''';
      final play = const ScriptParser().parse(source, playId: 'p3');
      final line = play.acts.single.scenes.single.lines.single;
      expect(line.text, 'Primera parte de la frase, y sigue aquí abajo.');
    });

    test('treats an unknown mixed-case "Note:" as a direction, not a line', () {
      const source = '''
OBRA

ACTO I

ESCENA 1. ALGO

ANA: Hola.

Nota: esto no habla.
''';
      final play = const ScriptParser().parse(source, playId: 'p4');
      final blocks = play.acts.single.scenes.single.blocks;
      expect(blocks.whereType<ScriptLine>(), hasLength(1));
      expect(blocks.whereType<StageDirection>(), hasLength(1));
    });

    test('round-trips through JSON', () {
      final play = const ScriptParser().parse(_sample, playId: 'p5');
      final restored = Play.fromJson(play.toJson());
      expect(restored.title, play.title);
      expect(restored.lineCount, play.lineCount);
      expect(restored.cast.map((c) => c.id), play.cast.map((c) => c.id));
    });

    test('parses roman and arabic numerals', () {
      expect(ScriptParser.parseNumeral('IV'), 4);
      expect(ScriptParser.parseNumeral('xii'), 12);
      expect(ScriptParser.parseNumeral('3'), 3);
    });

    test('normalizes accented names to stable ids', () {
      expect(ScriptParser.normalizeName('Don Pedro'), 'don_pedro');
      expect(ScriptParser.normalizeName('  ¡Benedicto! '), 'benedicto');
      expect(ScriptParser.normalizeName('Núñez'), 'nunez');
    });
  });

  group('LanguageDetector', () {
    test('recognizes Spanish with a strong margin', () {
      final result = LanguageDetector.detect(
        '¿Todos están bien? ¿Incluso el señor Benedicto? Me sorprende que haya '
        'sobrevivido a una guerra hablando tanto como acostumbra.',
      );
      expect(result.code, 'es');
      expect(result.supported, isTrue);
      expect(result.confidence, greaterThan(0.6));
    });

    test('recognizes English', () {
      final result = LanguageDetector.detect(
        'The course of true love never did run smooth, and you have been '
        'speaking of this with the queen for an hour.',
      );
      expect(result.code, 'en');
      expect(result.supported, isTrue);
    });

    test('flags French as unsupported with a reason', () {
      final result = LanguageDetector.detect(
        "Ce n'est pas à un vieux singe qu'on apprend à faire des grimaces. "
        'Qui court deux lièvres à la fois, n’en prend aucun.',
        voices: const {'es', 'en'},
      );
      expect(result.code, 'fr');
      expect(result.supported, isFalse);
      expect(result.reason, contains('francés'));
    });

    test('says nothing is wrong when the voice set has the language', () {
      final result = LanguageDetector.detect(
        "Ce n'est pas \u00e0 un vieux singe qu'on apprend.",
        voices: const {'es', 'en', 'fr'},
      );
      expect(result.supported, isTrue);
      expect(result.reason, isNull);
    });
  });

  group('fragments', () {
    test('a scene with no act keeps its lines under Act I', () {
      final play = const ScriptParser().parse(
        'ESCENA 8. LA VENTANA\n\nEs de noche.\n\n'
        '1. DON JUAN: Aquí.\n\n2. CLAUDIO: ¿Estás seguro?\n',
        playId: 'p',
      );
      expect(play.acts, hasLength(1));
      expect(play.acts.single.number, 1);
      expect(play.acts.single.scenes.single.number, 8);
      expect(play.acts.single.scenes.single.title, 'LA VENTANA');
      expect(play.allLines, hasLength(2));
      expect(play.speakingCast.map((c) => c.name), ['Don Juan', 'Claudio']);
    });

    test('structureOf reads the act and scene a fragment declares', () {
      final s = ScriptParser.structureOf(
        'ACTO II\n\nESCENA 3. LA PUERTA\n\nANA: Hola.\n',
      );
      expect(s.act, 2);
      expect(s.scene, 3);
      expect(s.title, 'LA PUERTA');
    });

    test('structureOf reports nothing for a headerless fragment', () {
      final s = ScriptParser.structureOf('ANA: Hola.\n\nLUIS: Adiós.\n');
      expect(s.act, isNull);
      expect(s.scene, isNull);
    });

    test('hasStructure is true only when a header is present', () {
      expect(ScriptParser.hasStructure('ACTO I\n\nANA: Hola.\n'), isTrue);
      expect(ScriptParser.hasStructure('ANA: Hola.\nLUIS: Adiós.\n'), isFalse);
    });

    test('a wrapped headerless fragment parses its lines', () {
      final wrapped =
          'ACTO 1\n\nESCENA 1. T\n\nANA: Hola.\n\nLUIS: Adiós.\n';
      final play = const ScriptParser().parse(wrapped, playId: 'p');
      expect(play.acts, hasLength(1));
      expect(play.acts.first.scenes.first.lines, hasLength(2));
      expect(play.speakingCast.map((c) => c.id), containsAll(['ana', 'luis']));
    });
  });

}
