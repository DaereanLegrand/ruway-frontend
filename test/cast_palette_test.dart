import 'package:flutter/material.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:ruway/core/design_tokens/app_colors.dart';

/// The cast palette is a single list of [CastSwatch] reached only through
/// [AppColors.castSwatchFor], which wraps the index. This pins the invariants
/// that prevent the "grey rectangle" bug: a cast larger than the palette must
/// always resolve to a real swatch, never an out-of-range index.
void main() {
  test('the palette is non-empty and every swatch is complete', () {
    expect(AppColors.castPalette, isNotEmpty);
    for (final swatch in AppColors.castPalette) {
      expect(swatch.outline, isA<Color>());
      expect(swatch.unplayed, isA<Color>());
      expect(swatch.played, isA<Color>());
    }
  });

  test('castSwatchFor wraps for any cast size, including the 14-person case', () {
    // Simulate positions 0..99 (a cast far past the palette length). None may
    // throw; each must equal the swatch at the wrapped position.
    final n = AppColors.castPalette.length;
    for (var position = 0; position < 100; position++) {
      final swatch = AppColors.castSwatchFor(position);
      expect(identical(swatch, AppColors.castPalette[position % n]), isTrue);
    }
  });

  test('castSwatchFor maps unknown (-1) to the first swatch', () {
    expect(identical(AppColors.castSwatchFor(-1), AppColors.castPalette.first),
        isTrue);
  });

  test('a 14-person cast never indexes out of range', () {
    // The script that surfaced the bug had 14 speaking characters; each one
    // must map to a valid swatch (this is what the screen does per bubble).
    for (var position = 0; position < 14; position++) {
      expect(() => AppColors.castSwatchFor(position), returnsNormally);
    }
  });
}
