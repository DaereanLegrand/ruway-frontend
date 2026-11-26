import 'package:flutter/material.dart';

import '../../core/design_tokens/app_colors.dart';

/// A vignette behind bottom chrome: transparent where it meets the content, and
/// gradually darker toward the screen edge.
///
/// That is all. The chrome sits on it with no background of its own, so the
/// conversation shows through and dims into the edge instead of stopping at a
/// bar.
class BottomVignette extends StatelessWidget {
  const BottomVignette({
    super.key,
    required this.child,
    this.height = 56,
    this.strength = 0.9,
  });

  /// The chrome, painted at the very bottom.
  final Widget child;

  /// Height of the fade above [child]. Small: this is the only extra space.
  final double height;

  /// Opacity of the stage ink at the bottom edge.
  final double strength;

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.stageInk;
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    ink.withValues(alpha: 0),
                    ink.withValues(alpha: strength * 0.35),
                    ink.withValues(alpha: strength * 0.8),
                    ink.withValues(alpha: strength),
                  ],
                  stops: const [0.0, 0.32, 0.68, 1.0],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(top: height),
          child: child,
        ),
      ],
    );
  }
}
