import 'package:flutter_test/flutter_test.dart';
import 'package:ruway/features/script/domain/script_model.dart';
import 'package:ruway/features/script/domain/language_detector.dart';
import 'package:ruway/features/script/domain/script_parser.dart';
import 'package:ruway/features/script/domain/script_scorer.dart';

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

  group('ScriptScorer', () {
    test('perfect delivery scores 1', () {
      final score = ScriptScorer.score(
        'Hoy es un día de alegría.',
        'hoy es un día de alegría',
      );
      expect(score.accuracy, 1);
    });

    test('a missing accent is only forgiven by the secondary score', () {
      final score = ScriptScorer.score(
        'Hoy es un día de alegría.',
        'hoy es un dia de alegria',
      );
      expect(score.accuracy, closeTo(4 / 6, 0.001));
      expect(score.accentInsensitiveAccuracy, 1);
    });

    test('a dropped word lowers accuracy and is reported', () {
      final score = ScriptScorer.score(
        'Hoy es un día de alegría para Mesina.',
        'Hoy es un día de alegría Mesina',
      );
      expect(score.accuracy, lessThan(1));
      expect(score.troubleWords, contains('para'));
    });

    test('accents are forgiven by the secondary score', () {
      final score = ScriptScorer.score('Alegría', 'Alegria');
      expect(score.accuracy, lessThan(1));
      expect(score.accentInsensitiveAccuracy, 1);
    });

    test('extra words do not crash and are marked', () {
      final score = ScriptScorer.score('Uno dos', 'Uno dos tres');
      expect(
        score.matches.where((m) => m.verdict == WordVerdict.extra),
        hasLength(1),
      );
    });

    test('an empty expected line scores 0 unless nothing was said', () {
      expect(ScriptScorer.score('', '').accuracy, 1);
      expect(ScriptScorer.score('', 'hola').accuracy, 0);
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

  group('ScriptScorer.cue', () {
    test('returns the last words for a prompter cue', () {
      final cue = ScriptScorer.cue(
        'Y yo celebro encontrarla tan encantadora como siempre. Es decir, '
        'absolutamente insoportable.',
      );
      expect(cue, '… Es decir, absolutamente insoportable.');
    });

    test('never truncates a line shorter than the cue window', () {
      expect(ScriptScorer.cue('Hola.'), 'Hola.');
      expect(
        ScriptScorer.cue('Es decir, insoportable.'),
        'Es decir, insoportable.',
      );
    });
  });
}
