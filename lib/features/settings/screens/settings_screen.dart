import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/debug/log.dart';
import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../../core/router/route_paths.dart';
import '../../../shared/ornaments/theatre_ornaments.dart';
import '../../../shared/widgets/app_header.dart';
import '../../../shared/widgets/app_spinner.dart';
import '../../models/model_manifest.dart';
import '../../models/providers/models_provider.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key, this.returnTo});

  /// Where the back arrow returns to when this screen was opened from another
  /// screen (e.g. the play screen). Null means the normal stack pop.
  final String? returnTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manifest = ref.watch(modelManifestProvider).value;
    final installed = ref.watch(installedPacksProvider).value ?? const {};

    return Scaffold(
      body: Stack(
        children: [
          const TopCurtain(),
          AppHeaderBar(
            showBack: true,
            onBack: tlog('settings.back', () {
              // Pop back to where we came from so the stack is preserved; only
              // fall back to navigating when there is nothing to pop.
              if (context.canPop()) {
                context.pop();
              } else if (returnTo != null) {
                context.go(returnTo!);
              } else {
                context.go(RoutePaths.library);
              }
            }),
            title: 'Ajustes',
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenHorizontal,
                AppSpacing.sm,
                AppSpacing.screenHorizontal,
                AppSpacing.xxl,
              ),
              children: [
                Text(
                  'MODELOS',
                  style: AppTypography.overline.copyWith(color: AppColors.muted),
                ),
                const SizedBox(height: 10),
                if (manifest == null)
                  const AppLoading()
                else
                  for (final pack in manifest.packs) ...[
                    _PackRow(pack: pack, installed: installed.contains(pack.id)),
                    const SizedBox(height: 10),
                  ],
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: tlog('settings.downloadModels', () async {
                    final ok = await ref
                        .read(downloadControllerProvider.notifier)
                        .downloadAll();
                    if (ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Modelos verificados e instalados.'),
                        ),
                      );
                    }
                  }),
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Descargar o reparar modelos'),
                ),
                const SizedBox(height: 24),
                const Center(child: PlaybillDivider()),
                const SizedBox(height: 18),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.receipt_long_rounded),
                  title: const Text('Diagnóstico'),
                  subtitle: const Text('Archivos, tamaños, hashes y plataforma'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: tlog(
                    'settings.diagnostics',
                    () => context.push(RoutePaths.diagnostics),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Ruway funciona sin cuenta, sin servidor y sin subir nada. Los guiones y las '
                  'grabaciones se quedan en este dispositivo.',
                  style: AppTypography.bodySmall.copyWith(color: AppColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PackRow extends StatelessWidget {
  const _PackRow({required this.pack, required this.installed});

  final ModelPack pack;
  final bool installed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.stageInkRaised,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        children: [
          Icon(
            installed
                ? Icons.check_circle_rounded
                : Icons.download_for_offline_outlined,
            color: installed ? AppColors.success : AppColors.warning,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(pack.title, style: AppTypography.headlineSmall),
                Text(
                  '${pack.params} · ${formatBytes(pack.bytes)} · ${pack.license}',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          Text(
            installed ? 'Instalado' : 'Pendiente',
            style: AppTypography.labelMedium.copyWith(
              color: installed ? AppColors.success : AppColors.warning,
            ),
          ),
        ],
      ),
    );
  }
}
