import 'package:flutter/material.dart';

import '../../core/design_tokens/app_typography.dart';

/// Display text that respects the user's text size but stops before it breaks
/// the layout.
///
/// Playfair at 40 pt under `accessibility-extra-extra-extra-large` becomes
/// ~120 pt and clips mid-word ("Tu esc…"). Display copy is decorative-scale, so
/// it scales to 1.3× and then wraps; body copy is left untouched because it
/// must scale fully for legibility.
class DisplayText extends StatelessWidget {
  const DisplayText(
    this.text, {
    super.key,
    required this.style,
    this.maxLines,
    this.textAlign,
  });

  final String text;
  final TextStyle style;
  final int? maxLines;
  final TextAlign? textAlign;

  static const double _maxScale = 1.3;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final factor = scaler.scale(style.fontSize ?? 16) / (style.fontSize ?? 16);
    final capped = factor > _maxScale ? _maxScale : factor;
    final child = MediaQuery.withClampedTextScaling(
      maxScaleFactor: capped,
      child: Text(
        text,
        style: style,
        maxLines: maxLines,
        textAlign: textAlign,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
      ),
    );
    // When a line count is imposed, the copy must fit: scale it down instead
    // of ellipsizing a title. Unbounded display copy (maxLines == null) keeps
    // the user's size untouched.
    if (maxLines == null) return child;
    return FittedBox(fit: BoxFit.scaleDown, child: child);
  }
}

/// The play title on a card or the playbill: one place, one behaviour.
class PlayTitle extends StatelessWidget {
  const PlayTitle(this.title, {super.key, this.style, this.maxLines = 3});

  final String title;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return DisplayText(
      title,
      style: style ?? AppTypography.displayLarge,
      maxLines: maxLines,
    );
  }
}
