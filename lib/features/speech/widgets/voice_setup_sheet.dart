import 'package:flutter/material.dart';

import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../script/domain/script_model.dart';

/// What the pre-rehearsal question returns.
enum VoiceSetupChoice {
  /// Hand every character a distinct timbre automatically.
  randomize,

  /// Open the full cast sheet and set each voice by hand.
  editByHand,
}

/// The one question asked before a script is first rehearsed: who sounds like
/// whom?
///
/// It must be answered before the pre-render starts, so the whole script is
/// synthesised once with final voices and never re-done. Returns null when the
/// user backs out.
Future<VoiceSetupChoice?> showVoiceSetupSheet({
  required BuildContext context,
  required Play play,
}) {
  return showModalBottomSheet<VoiceSetupChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _VoiceSetupSheet(play: play),
  );
}

class _VoiceSetupSheet extends StatelessWidget {
  const _VoiceSetupSheet({required this.play});

  final Play play;

  @override
  Widget build(BuildContext context) {
    final cast = play.speakingCast;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Voces del reparto',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 6),
            Text(
              'Antes de preparar el audio, elige cómo suenan los personajes. '
              'Se guarda con la obra y se puede cambiar cuando quieras.',
              style: AppTypography.bodyMedium.copyWith(color: AppColors.muted),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < cast.length; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors
                          .castPastels[i % AppColors.castPastels.length]
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Text(
                      cast[i].name,
                      style: AppTypography.labelMedium.copyWith(
                        color: AppColors
                            .castPastels[i % AppColors.castPastels.length],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () =>
                    Navigator.of(context).pop(VoiceSetupChoice.randomize),
                icon: const Icon(Icons.casino_rounded),
                label: const Text('Asignar al azar'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () =>
                    Navigator.of(context).pop(VoiceSetupChoice.editByHand),
                icon: const Icon(Icons.tune_rounded),
                label: const Text('Elegir voces a mano'),
              ),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Ahora no'),
            ),
          ],
        ),
      ),
    );
  }
}
