import 'package:flutter/material.dart';

import '../../core/design_tokens/app_colors.dart';

/// A loading spinner that always reads as a circle.
///
/// The bare [CircularProgressIndicator] shows only a short arc at its initial
/// animation phase and, under OS reduced-motion, freezes at that phase — which
/// looks like a tiny dot. This widget fixes the size and draws a visible track
/// behind the arc, so it is unmistakably a circular loading animation at any
/// moment.
///
/// Under reduced motion it renders a static ring (no indeterminate spin), as
/// the platform contract requires.
class AppSpinner extends StatelessWidget {
  const AppSpinner({
    super.key,
    this.size = 28,
    this.strokeWidth = 2.6,
    this.color = AppColors.gilt,
    this.trackColor,
  });

  final double size;
  final double strokeWidth;
  final Color color;

  /// The unfilled ring behind the arc. Defaults to a faint tint of [color].
  final Color? trackColor;

  @override
  Widget build(BuildContext context) {
    final track = trackColor ?? color.withValues(alpha: 0.18);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    if (reduceMotion) {
      return SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: color, width: strokeWidth),
          ),
        ),
      );
    }

    return SizedBox.square(
      dimension: size,
      child: CircularProgressIndicator(
        strokeWidth: strokeWidth,
        strokeCap: StrokeCap.round,
        color: color,
        backgroundColor: track,
      ),
    );
  }
}

/// A centered [AppSpinner] with optional label, for a whole screen or panel
/// that is loading.
class AppLoading extends StatelessWidget {
  const AppLoading({super.key, this.label, this.size = 30});

  final String? label;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSpinner(size: size),
          if (label != null) ...[
            const SizedBox(height: 14),
            Text(
              label!,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.parchmentMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
