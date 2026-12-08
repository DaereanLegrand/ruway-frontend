import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/debug/log.dart';
import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../../core/router/route_paths.dart';
import '../../../shared/widgets/app_spinner.dart';
import '../../models/providers/models_provider.dart';

/// The bundled voice pack's attribution. CC BY 4.0 requires crediting the
/// author, linking the license, and stating changes — this screen is that
/// surface, fed by the shipped `assets/licenses/` files.
class LicensesScreen extends ConsumerWidget {
  const LicensesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(licenseTextProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Licencias'),
        leading: BackButton(
          onPressed: tlog('licenses.back', () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(RoutePaths.settings);
            }
          }),
        ),
      ),
      body: text.when(
        loading: () => const Center(child: AppLoading()),
        error: (error, _) => Padding(
          padding: const EdgeInsets.all(AppSpacing.screenHorizontal),
          child: Text(
            'No se pudo leer la licencia: $error',
            style: AppTypography.bodyMedium.copyWith(color: AppColors.error),
          ),
        ),
        data: (content) => SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.screenHorizontal),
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
    );
  }
}
