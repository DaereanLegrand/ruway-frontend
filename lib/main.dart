import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/models/providers/models_provider.dart';
import 'shared/ornaments/download_rings.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: RuwayApp()));
}

class RuwayApp extends ConsumerWidget {
  const RuwayApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'Ruway',
      debugShowCheckedModeBanner: false,
      theme: buildRuwayTheme(),
      routerConfig: routerProvider,
      locale: const Locale('es'),
      supportedLocales: const [Locale('es'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        return Stack(
          children: [
            ?child,
            // The download indicator floats over every route, top-right,
            // below the status bar. Screens reserve that corner (see
            // `kDownloadRingsGutter`) so it never covers a control.
            Positioned(
              top: MediaQuery.paddingOf(context).top + 8,
              right: 16,
              child: const DownloadRings(),
            ),
            const _DownloadNotifier(),
          ],
        );
      },
    );
  }
}

/// Turns a finished download run into a single snackbar, then clears the state.
class _DownloadNotifier extends ConsumerStatefulWidget {
  const _DownloadNotifier();

  @override
  ConsumerState<_DownloadNotifier> createState() => _DownloadNotifierState();
}

class _DownloadNotifierState extends ConsumerState<_DownloadNotifier> {
  DownloadPhase? _lastPhase;

  @override
  Widget build(BuildContext context) {
    ref.listen(downloadControllerProvider, (previous, next) {
      if (_lastPhase == next.phase) return;
      _lastPhase = next.phase;
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger == null) return;
      switch (next.phase) {
        case DownloadPhase.done:
          messenger.showSnackBar(
            const SnackBar(
              content: Text('Modelos listos. Ya puedes ensayar sin conexión.'),
            ),
          );
          ref.read(downloadControllerProvider.notifier).acknowledge();
        case DownloadPhase.failed:
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                next.error ?? 'La descarga falló. Inténtalo de nuevo.',
              ),
            ),
          );
        case DownloadPhase.cancelled:
          ref.read(downloadControllerProvider.notifier).acknowledge();
        case DownloadPhase.idle:
        case DownloadPhase.running:
          break;
      }
    });
    return const SizedBox.shrink();
  }
}
