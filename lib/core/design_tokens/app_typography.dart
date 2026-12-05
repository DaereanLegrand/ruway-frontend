import 'package:flutter/material.dart';

/// Ruway typography — the cast list, the playbill, the scene.
///
/// Poltawski Nowy is the theatre voice: play titles, act and scene headers.
/// Barlow Condensed sets the small caps eyebrows (play meta, section labels),
/// Chivo the character names, Kumbh Sans the buttons and chips. Inter carries
/// running copy and speech. Quicksand renders stage directions and asides, so a
/// direction reads as a different kind of text on the page.
abstract final class AppTypography {
  static const String poltawski = 'Poltawski Nowy';
  static const String barlow = 'Barlow Condensed';
  static const String chivo = 'Chivo';
  static const String kumbh = 'Kumbh Sans';
  static const String inter = 'Inter';
  static const String quicksand = 'Quicksand';

  /// Playfair Display, used only for the home wordmark.
  static const String playfairDisplay = 'Playfair Display';

  /// Retained name for the display serif; now Poltawski Nowy.
  static const String playfair = poltawski;

  /// Play title on the library card and the playbill.
  static const TextStyle displayLarge = TextStyle(
    fontFamily: poltawski,
    fontSize: 40,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    height: 1.08,
  );

  /// Act headers.
  static const TextStyle displayMedium = TextStyle(
    fontFamily: poltawski,
    fontSize: 30,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    height: 1.12,
  );

  /// Scene headers, library section titles.
  static const TextStyle displaySmall = TextStyle(
    fontFamily: poltawski,
    fontSize: 24,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
    height: 1.18,
  );

  /// Screen headers that are not acts.
  static const TextStyle headlineMedium = TextStyle(
    fontFamily: inter,
    fontSize: 22,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    height: 1.22,
  );

  static const TextStyle headlineSmall = TextStyle(
    fontFamily: inter,
    fontSize: 18,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.1,
    height: 1.3,
  );

  /// Character names in the script and cast chips.
  static const TextStyle characterName = TextStyle(
    fontFamily: chivo,
    fontSize: 17,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.2,
    height: 1.25,
  );

  /// Speech text on the rehearsal page.
  static const TextStyle speech = TextStyle(
    fontFamily: inter,
    fontSize: 17,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.55,
  );

  /// Stage direction / aside.
  static const TextStyle direction = TextStyle(
    fontFamily: quicksand,
    fontSize: 15,
    fontWeight: FontWeight.w500,
    fontStyle: FontStyle.italic,
    letterSpacing: 0.1,
    height: 1.5,
  );

  static const TextStyle bodyLarge = TextStyle(
    fontFamily: inter,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    height: 1.5,
  );

  static const TextStyle bodyMedium = TextStyle(
    fontFamily: inter,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.5,
  );

  static const TextStyle bodySmall = TextStyle(
    fontFamily: inter,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    height: 1.45,
  );

  /// Buttons and chips.
  static const TextStyle labelLarge = TextStyle(
    fontFamily: kumbh,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.2,
    height: 1.25,
  );

  static const TextStyle labelMedium = TextStyle(
    fontFamily: kumbh,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.3,
    height: 1.3,
  );

  /// Eyebrow above a section ("REPARTO", "ACTO I").
  static const TextStyle overline = TextStyle(
    fontFamily: barlow,
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 1.6,
    height: 1.3,
  );

  /// The play's act/scene/line count under the title: condensed caps.
  static const TextStyle playMeta = TextStyle(
    fontFamily: barlow,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    letterSpacing: 1.8,
    height: 1.3,
  );

  /// Tabular numerals for timers, percentages and ETAs.
  static const TextStyle metric = TextStyle(
    fontFamily: inter,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.2,
    height: 1.3,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}
