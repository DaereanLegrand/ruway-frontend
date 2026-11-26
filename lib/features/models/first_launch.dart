import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../../shared/ornaments/theatre_ornaments.dart';
import 'model_manifest.dart';
import 'providers/models_provider.dart';

const String _kAskedKey = 'ruway.models.asked';

/// True once the first-launch dialog has been shown, whatever the answer was.
Future<bool> hasBeenAskedToDownload() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getBool(_kAskedKey) ?? false;
}

Future<void> markAskedToDownload() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(_kAskedKey, true);
}

/// The first-launch dialog. Non-dismissible on purpose: the app cannot speak
/// without its two models, so the only ways out are "download now" or "not
/// now" (which leaves the app usable for importing scripts only).
///
/// Returns true when the user asked to download.
Future<bool> showFirstLaunchDialog(
  BuildContext context,
  ModelManifest manifest,
) async {
  await markAskedToDownload();
  if (!context.mounted) return false;
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _FirstLaunchDialog(manifest: manifest),
  );
  return result ?? false;
}

class _FirstLaunchDialog extends ConsumerWidget {
  const _FirstLaunchDialog({required this.manifest});

  final ModelManifest manifest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: AppColors.stageInkRaised,
        titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 0),
        contentPadding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const MaskGlyph(size: 30),
            const SizedBox(height: 12),
            Text(
              'Descargar los modelos de IA',
              style: AppTypography.displaySmall,
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ruway necesita dos modelos para hablar y escuchar. Todo se '
              'ejecuta en tu dispositivo por privacidad: tus guiones, tu voz '
              'y tus grabaciones nunca salen del teléfono.',
              style: AppTypography.bodyMedium.copyWith(
                color: AppColors.parchmentMuted,
              ),
            ),
            const SizedBox(height: 16),
            for (final pack in manifest.packs) ...[
              _ModelLine(pack: pack),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 4),
            Text(
              'Total ${formatBytes(manifest.totalBytes)}, una sola vez. Sin '
              'cuenta y sin conexión después.',
              style: AppTypography.bodySmall.copyWith(color: AppColors.muted),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop(false);
            },
            child: const Text('Ahora no'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(context).pop(true);
              ref.read(downloadControllerProvider.notifier).downloadAll();
            },
            child: const Text('Descargar'),
          ),
        ],
      ),
    );
  }
}

class _ModelLine extends StatelessWidget {
  const _ModelLine({required this.pack});

  final ModelPack pack;

  @override
  Widget build(BuildContext context) {
    final isVoice = pack.kind == ModelKind.tts;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          isVoice ? Icons.record_voice_over_rounded : Icons.hearing_rounded,
          size: 18,
          color: AppColors.gilt,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${pack.title} · ${formatBytes(pack.bytes)}',
                style: AppTypography.labelLarge.copyWith(
                  color: AppColors.parchment,
                ),
              ),
              Text(
                pack.subtitle,
                style: AppTypography.bodySmall.copyWith(color: AppColors.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
