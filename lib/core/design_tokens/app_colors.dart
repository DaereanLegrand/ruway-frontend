import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Ruway palette — "stage at night".
///
/// Every color lives here; screens never invent literals. Contrast pairs are
/// stated so a new token cannot slip in unverified (same contract as Samay's
/// `app_colors.dart`).
abstract final class AppColors {
  static const Map<String, Color> all = {
    'stageInk': stageInk,
    'stageInkRaised': stageInkRaised,
    'stageInkAlt': stageInkAlt,
    'hairline': hairline,
    'border': border,
    'track': track,
    'parchment': parchment,
    'parchmentMuted': parchmentMuted,
    'muted': muted,
    'gilt': gilt,
    'giltSoft': giltSoft,
    'giltMuted': giltMuted,
    'giltDeep': giltDeep,
    'velvet': velvet,
    'velvetBright': velvetBright,
    'curtain': curtain,
    'pastelRose': pastelRose,
    'pastelViolet': pastelViolet,
    'pastelCyan': pastelCyan,
    'pastelGold': pastelGold,
    'pastelMint': pastelMint,
    'pastelPeach': pastelPeach,
    'pastelSky': pastelSky,
    'pastelCoral': pastelCoral,
    'success': success,
    'warning': warning,
    'error': error,
  };

  /// House lights down. Page background. 21:1 with [parchment].
  static const Color stageInk = Color(0xFF0B0A14);

  /// Cards, sheets. Depth only (1.06:1).
  static const Color stageInkRaised = Color(0xFF14121F);

  /// Raised surfaces, menus, skeletons. Depth only (1.15:1).
  static const Color stageInkAlt = Color(0xFF1C1930);

  /// Dividers and card borders. Decoration only.
  static const Color hairline = Color(0xFF241F38);

  /// Interactive outlines (unselected chips, rings). 3.5:1 — passes the 3:1
  /// non-text rule, so an outlined control is perceivable without relying on
  /// its fill.
  static const Color border = Color(0xFF6B6389);

  /// Slider/track fills that must be perceivable against the page. 3.5:1.
  static const Color track = Color(0xFF6B6389);

  /// Primary text. 17.6:1 — AAA.
  static const Color parchment = Color(0xFFF6EFE3);

  /// Secondary text and labels. 10.3:1 — AAA.
  static const Color parchmentMuted = Color(0xFFC9C2B6);

  /// Hints, disabled text, timestamps. 5.4:1 — AA.
  static const Color muted = Color(0xFF8C8598);

  /// Gilt ornament, act titles, active accents. 8.6:1 — AAA.
  static const Color gilt = Color(0xFFC9A84C);

  /// Soft gilt for hairlines and glow fills.
  static const Color giltSoft = Color(0xFFE8D5A3);

  /// Gilt that stays legible as a fill under ink text (3.9:1 vs ink text? no:
  /// ink on giltDeep is 7.4:1, so giltDeep is text-only on light surfaces).
  static const Color giltDeep = Color(0xFF7A5A00);

  /// A deeper gilt for the scene title under an act/scene line: darker than
  /// [gilt] so the title sits back while staying legible on the stage ground.
  static const Color giltMuted = Color(0xFFA8853A);

  /// Velvet curtain shadow.
  static const Color velvet = Color(0xFF5C0000);

  /// Velvet highlight / footlight tint.
  static const Color velvetBright = Color(0xFF8B0000);

  /// Curtain body.
  static const Color curtain = Color(0xFF3B0A0F);

  // Cast pastels. Kept only as outlines/marks: a bubble's fill is the dark
  // counterpart below, and the pastel is the outline of that same character.

  static const Color pastelRose = Color(0xFFF2A7C3);
  static const Color pastelViolet = Color(0xFFC4B0F5);
  static const Color pastelCyan = Color(0xFF9FE3EF);
  static const Color pastelGold = Color(0xFFF2D79B);
  static const Color pastelMint = Color(0xFFA9E5C6);
  static const Color pastelPeach = Color(0xFFF7C4A8);
  static const Color pastelSky = Color(0xFFA9C7F5);
  static const Color pastelCoral = Color(0xFFF5A99B);

  // Dark counterparts of the cast pastels — the opposite of pastel: deep, low
  // lightness, same hue family. These are the bubble fills; the pastel above is
  // the outline. `Unplayed` is the bubble before its line sounds, `played` the
  // part the sweep has reached. Edit them here and nowhere else.

  static const Color darkCastRose = Color(0xFF19030B);
  static const Color playedCastRose = Color(0xFF460618);
  static const Color darkCastViolet = Color(0xFF0E0426);
  static const Color playedCastViolet = Color(0xFF1D094E);
  static const Color darkCastCyan = Color(0xFF020E10);
  static const Color playedCastCyan = Color(0xFF08363D);
  static const Color darkCastGold = Color(0xFF140F02);
  static const Color playedCastGold = Color(0xFF423207);
  static const Color darkCastMint = Color(0xFF02120A);
  static const Color playedCastMint = Color(0xFF053520);
  static const Color darkCastPeach = Color(0xFF1C0C03);
  static const Color playedCastPeach = Color(0xFF4A2008);
  static const Color darkCastSky = Color(0xFF030C1A);
  static const Color playedCastSky = Color(0xFF082148);
  static const Color darkCastCoral = Color(0xFF1A0603);
  static const Color playedCastCoral = Color(0xFF6f1209);

  /// Grey scrim laid over a bubble whose audio is not rendered yet. Opaque
  /// enough to read as "not ready" at a glance, not so dark it hides the line.
  static const Color bubblePendingVeil = Color(0x996B6389);

  /// My own bubble is inverted: no cast colour at all. The background stays
  /// transparent, the outline and the character's name are white, and the
  /// progress wash is white at [ownBubblePlayedTint].
  static const Color ownBubbleInk = Color(0xFFFFFFFF);

  /// Alpha of the white progress wash on my own bubble.
  static const double ownBubblePlayedTint = 0.18;

  /// The cast palette. Deterministic: cast member *n* gets `castPalette[n %
  /// length]`, so the same script always casts the same way.
  ///
  /// Each entry is a [CastSwatch] — the three colours a character's bubble
  /// needs, kept together so they can never drift out of step the way three
  /// parallel `List<Color>` could (that mismatch once threw a `RangeError` and
  /// painted a grey `ErrorWidget` over a bubble for casts larger than 8).
  static const List<CastSwatch> castPalette = [
    CastSwatch(pastelRose, darkCastRose, playedCastRose),
    CastSwatch(pastelViolet, darkCastViolet, playedCastViolet),
    CastSwatch(pastelCyan, darkCastCyan, playedCastCyan),
    CastSwatch(pastelGold, darkCastGold, playedCastGold),
    CastSwatch(pastelMint, darkCastMint, playedCastMint),
    CastSwatch(pastelPeach, darkCastPeach, playedCastPeach),
    CastSwatch(pastelSky, darkCastSky, playedCastSky),
    CastSwatch(pastelCoral, darkCastCoral, playedCastCoral),
  ];

  /// The swatch for a character at [index] (its position in the speaking cast).
  ///
  /// Wraps with a modulo so any cast size — however many speaking characters,
  /// far past the palette length — resolves to a real swatch instead of an
  /// out-of-range index. Negative or missing ids map to the first swatch. This
  /// is the ONLY way the UI should reach the cast colours; it cannot overflow.
  static CastSwatch castSwatchFor(int index) =>
      castPalette[index < 0 ? 0 : index % castPalette.length];

  /// Success (downloaded, line matched). 12.9:1 — AAA.
  static const Color success = Color(0xFF7BE3A1);

  /// Warning (missing model, low accuracy). 12.1:1 — AAA.
  static const Color warning = Color(0xFFF2C94C);

  /// Error text. 7.4:1 — AAA.
  static const Color error = Color(0xFFF58A9B);

  static const Color transparent = Color(0x00000000);

  /// WCAG 2.2 contrast ratio.
  static double contrastRatio(Color foreground, Color background) {
    final l1 = _relativeLuminance(foreground);
    final l2 = _relativeLuminance(background);
    final lighter = l1 > l2 ? l1 : l2;
    final darker = l1 > l2 ? l2 : l1;
    return (lighter + 0.05) / (darker + 0.05);
  }

  static double _relativeLuminance(Color color) {
    return 0.2126 * _linearize(color.r) +
        0.7152 * _linearize(color.g) +
        0.0722 * _linearize(color.b);
  }

  static double _linearize(double channel) {
    if (channel <= 0.03928) return channel / 12.92;
    return math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  }
}

/// One cast member's palette: the pastel outline, the dark unplayed bubble
/// fill, and the dark played bubble fill, kept together as a single value.
///
/// Grouping them defeats the class of bug where three parallel lists drift and
/// an index lands out of range. Reach these only through
/// [AppColors.castSwatchFor], which wraps the index safely.
@immutable
class CastSwatch {
  const CastSwatch(this.outline, this.unplayed, this.played);

  /// Border and character-name colour (the pastel).
  final Color outline;

  /// Bubble fill before the line sounds.
  final Color unplayed;

  /// Bubble fill the progress sweep has reached.
  final Color played;
}
