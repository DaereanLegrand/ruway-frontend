import 'package:flutter_test/flutter_test.dart';
import 'package:ruway/features/speech/pocket_text.dart';

void main() {
  group('preparePocketTtsText', () {
    test('capitalizes the first letter and appends a period', () {
      expect(
        preparePocketTtsText('thank you for calling'),
        'Thank you for calling.',
      );
      expect(preparePocketTtsText('  it costs 10 '), 'It costs 10.');
    });

    test('leaves existing terminal punctuation and capitalization', () {
      expect(preparePocketTtsText('Ya está.'), 'Ya está.');
      expect(preparePocketTtsText('¿Estás seguro?'), '¿Estás seguro?');
      expect(preparePocketTtsText('¡Alto!'), '¡Alto!');
    });

    test('adds a period after an accented Spanish letter or digit', () {
      expect(preparePocketTtsText('él volvió'), 'Él volvió.');
      expect(preparePocketTtsText('capítulo 2'), 'Capítulo 2.');
    });

    test('empty text stays empty', () {
      expect(preparePocketTtsText('   '), '');
      expect(preparePocketTtsText(''), '');
    });
  });
}
