import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../play_warmer.dart';

/// A bottom-of-page bar reporting background voice processing.
///
/// Used OUTSIDE the script screen (library, playbill). The script screen keeps
/// its own inline bar; this one appears wherever the app is while a play is
/// being pre-rendered, so the work never happens invisibly.
class WarmProgressBar extends StatelessWidget {
  const WarmProgressBar({super.key, required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final percent = (progress * 100).round().clamp(0, 100);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: AppColors.stageInk.withValues(alpha: 0.92),
        border: Border(
          top: BorderSide(color: AppColors.gilt.withValues(alpha: 0.25)),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Preparando la voz',
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.muted,
                  decoration: TextDecoration.none,
                ),
              ),
              const Spacer(),
              Text(
                '$percent %',
                style: AppTypography.metric.copyWith(
                  fontSize: 11,
                  color: AppColors.gilt,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress.clamp(0, 1),
              minHeight: 3,
              backgroundColor: AppColors.border.withValues(alpha: 0.4),
              valueColor: const AlwaysStoppedAnimation(AppColors.gilt),
            ),
          ),
        ],
      ),
    );
  }
}

/// The bottom overlay used by every non-script screen while the app renders a
/// play's audio in the background. Place it as a direct child of a [Stack].
class WarmBottomOverlay extends ConsumerWidget {
  const WarmBottomOverlay({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final warmer = ref.watch(playWarmerProvider);
    if (!warmer.running) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: SafeArea(
        top: false,
        child: WarmProgressBar(progress: warmer.progress),
      ),
    );
  }
}
