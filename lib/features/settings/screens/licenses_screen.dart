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
import '../../models/providers/models_provider.dart';
import '../../speech/widgets/warm_progress_bar.dart';

/// The bundled voice pack's attribution. CC BY 4.0 requires crediting the
/// author, linking the license, and stating changes — this screen is that
/// surface, fed by the shipped `assets/licenses/` files.
class LicensesScreen extends ConsumerWidget {
  const LicensesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(licenseTextProvider);
    return Scaffold(
      body: Stack(
        children: [
          const TopCurtain(),
          AppHeaderBar(
            floating: true,
            showBack: true,
            onBack: tlog('licenses.back', () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go(RoutePaths.settings);
              }
            }),
            title: 'Licencias',
            child: text.when(
              loading: () => const Center(child: AppLoading()),
              error: (error, _) => SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.screenHorizontal,
                  AppHeaderMetrics.heightOf(context) + AppSpacing.sm,
                  AppSpacing.screenHorizontal,
                  AppSpacing.xxl,
                ),
                child: Text(
                  'No se pudo leer la licencia: $error',
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.error,
                  ),
                ),
              ),
              data: (content) => SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.screenHorizontal,
                  AppHeaderMetrics.heightOf(context) + AppSpacing.sm,
                  AppSpacing.screenHorizontal,
                  AppSpacing.xxl,
                ),
                child: SelectableText(
                  content,
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.parchmentMuted,
                    height: 1.6,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ),
          ),
          const WarmBottomOverlay(),
        ],
      ),
    );
  }
}
