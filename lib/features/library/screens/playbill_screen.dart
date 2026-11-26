import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../../core/router/route_paths.dart';
import '../../../shared/ornaments/download_rings.dart';
import '../../../shared/ornaments/theatre_ornaments.dart';
import '../../models/model_manifest.dart';
import '../../models/providers/models_provider.dart';
import '../../script/domain/language_detector.dart';
import '../../script/domain/script_model.dart';
import '../../script/providers/library_provider.dart';
import '../../speech/widgets/cast_sheet.dart';
import '../../speech/widgets/voice_setup_sheet.dart';
import '../widgets/voice_profiles.dart';

/// The playbill: title, cast, and one circular button. Nothing else.
class PlaybillScreen extends ConsumerWidget {
  const PlaybillScreen({super.key, required this.playId});

  final String playId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncPlay = ref.watch(playProvider(playId));
    final installed =
        ref.watch(installedPacksProvider).value ?? const <String>{};
    final manifest = ref.watch(modelManifestProvider).value;
    final ttsPack = manifest?.byKind(ModelKind.tts);
    final asrPack = manifest?.byKind(ModelKind.asr);
    final ttsReady = ttsPack != null && installed.contains(ttsPack.id);
    final asrReady = asrPack != null && installed.contains(asrPack.id);

    return Scaffold(
      body: Stack(
        children: [
          const TopCurtain(),
          SafeArea(
            bottom: false,
            child: asyncPlay.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(child: Text('$error')),
          data: (play) {
            if (play == null) {
              return const Center(child: Text('Esta obra ya no existe.'));
            }
            final cast = play.speakingCast;
            final language = LanguageDetector.detect(
              play.allLines.map((l) => l.text).join(' '),
            );
            final canPlay = ttsReady && language.supported;

            return ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenHorizontal,
                8,
                AppSpacing.screenHorizontal,
                AppSpacing.xxl,
              ),
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Volver',
                      onPressed: () => context.pop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Ajustes',
                      onPressed: () => context.push(RoutePaths.settings),
                      icon: const Icon(Icons.tune_rounded),
                    ),
                    // Keep clear of the floating download rings.
                    const SizedBox(width: kDownloadRingsGutter),
                  ],
                ),
                const SizedBox(height: 16),
                // The play's own name is the page: centred, caps, and never
                // more than two lines. It scales down instead of ellipsizing,
                // so a long title is never cut mid-word.
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 348),
                    child: Text(
                      play.title.toUpperCase(),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.displayLarge.copyWith(
                        fontSize: 40,
                        height: 1.02,
                        letterSpacing: -0.4,
                        color: AppColors.parchment,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // Act / scene / line count, condensed caps in dark gold, right
                // under the title and before the arch.
                Center(
                  child: Text(
                    '${_plural(play.acts.length, 'ACTO', 'ACTOS')}   ·   '
                    '${_plural(play.scenes, 'ESCENA', 'ESCENAS')}   ·   '
                    '${_plural(play.lineCount, 'LÍNEA', 'LÍNEAS')}',
                    style: AppTypography.playMeta.copyWith(
                      color: AppColors.gilt,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                const Center(child: ProsceniumArch(height: 84)),
                const SizedBox(height: 6),

                // ── The one control ─────────────────────────────────────────
                const SizedBox(height: 26),
                Center(
                  child: _PlayOrDownload(
                    canPlay: canPlay,
                    ttsReady: ttsReady,
                    asrReady: asrReady,
                    languageReason: language.reason,
                    onPlay: () => _start(context, ref, play, ttsPack),
                    onDownload: () => showDownloadSheet(context),
                  ),
                ),
                const SizedBox(height: 8),
                Center(
                  child: Text(
                    _subtitle(ttsReady: ttsReady, asrReady: asrReady),
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.muted,
                    ),
                  ),
                ),

                const SizedBox(height: 28),
                Row(
                  children: [
                    Text(
                      'REPARTO',
                      style: AppTypography.overline.copyWith(
                        color: AppColors.muted,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => _openCast(context, play),
                      child: const Text('Editar'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                for (var i = 0; i < cast.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.card),
                      onTap: () => _openCast(context, play),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.stageInkRaised,
                          borderRadius: BorderRadius.circular(AppRadius.card),
                          border: Border.all(color: AppColors.hairline),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color:
                                    AppColors.castPastels[i %
                                        AppColors.castPastels.length],
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    cast[i].name,
                                    style: AppTypography.characterName.copyWith(
                                      color:
                                          AppColors.castPastels[i %
                                              AppColors.castPastels.length],
                                    ),
                                  ),
                                  Text(
                                    voiceLabelFor(
                                      cast[i],
                                      manifest,
                                      assignVoices(play, ttsPack)[cast[i].id],
                                    ),
                                    style: AppTypography.bodySmall.copyWith(
                                      color: AppColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: AppColors.muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 24),
                const Center(child: Footlights(height: 16)),
              ],
            );
          },
            ),
          ),
        ],
      ),
    );
  }

  static String _plural(int n, String one, String many) =>
      '$n ${n == 1 ? one : many}';

  String _subtitle({required bool ttsReady, required bool asrReady}) {
    if (!ttsReady) return 'Falta la voz';
    if (!asrReady) return 'Voz lista · reconocimiento sin descargar';
    return 'Todo listo';
  }

  /// Enters the script. A play that has never been cast asks first: quick
  /// (randomise from the pack) or the full cast sheet. Either way the choice is
  /// stored before the script screen opens, so its pre-render can start at once
  /// with final voices and never re-does work.
  static Future<void> _start(
    BuildContext context,
    WidgetRef ref,
    Play play,
    ModelPack? pack,
  ) async {
    if (!play.hasCompleteCast && pack != null) {
      final choice = await showVoiceSetupSheet(context: context, play: play);
      if (choice == null || !context.mounted) return;

      if (choice == VoiceSetupChoice.randomize) {
        final assigned = assignVoices(play, pack);
        final voices = {
          for (final entry in assigned.entries)
            if (entry.key != 'narrator') entry.key: entry.value.voiceId,
        };
        await ref.read(libraryProvider.notifier).save(play.withVoices(voices));
      } else {
        await _openCast(context, play);
        if (!context.mounted) return;
        // The cast sheet saves on its own; only start once it is complete.
        final updated = await ref.read(playProvider(play.id).future);
        if (updated == null || !updated.hasCompleteCast) return;
      }
    }
    if (!context.mounted) return;
    await context.push(RoutePaths.script(play.id));
  }

  static Future<void> _openCast(BuildContext context, Play play) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => CastSheet(play: play),
    );
  }
}

/// One circle: play when the voice is installed, download when it is not.
class _PlayOrDownload extends StatelessWidget {
  const _PlayOrDownload({
    required this.canPlay,
    required this.ttsReady,
    required this.asrReady,
    required this.languageReason,
    required this.onPlay,
    required this.onDownload,
  });

  final bool canPlay;
  final bool ttsReady;
  final bool asrReady;
  final String? languageReason;
  final VoidCallback onPlay;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final blocked = !canPlay;
    return Semantics(
      button: true,
      label: blocked ? 'Descargar modelos' : 'Empezar',
      hint: blocked ? (languageReason ?? 'Falta la voz') : null,
      enabled: true,
      child: Material(
        color: blocked ? AppColors.stageInkAlt : AppColors.gilt,
        shape: const CircleBorder(),
        elevation: 0,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: blocked ? onDownload : onPlay,
          child: SizedBox(
            width: 76,
            height: 76,
            child: Icon(
              blocked ? Icons.download_rounded : Icons.play_arrow_rounded,
              size: 38,
              color: blocked ? AppColors.gilt : AppColors.stageInk,
            ),
          ),
        ),
      ),
    );
  }
}
