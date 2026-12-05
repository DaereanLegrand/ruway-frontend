import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/debug/log.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/models/providers/models_provider.dart';

void main() {
  final t = dtimer('app.startup');
  WidgetsFlutterBinding.ensureInitialized();
  t('binding initialized');
  // A UI-isolate heartbeat: if the main isolate is blocked (a synchronous
  // native/big-File call), these stop printing. Watching the gap between them
  // proves or disproves a freeze and measures how long it lasted. Debug only.
  if (kDebugMode) {
    var beat = 0;
    Timer.periodic(const Duration(milliseconds: 250), (_) {
      dlog('heartbeat', 'tick ${beat++}');
    });
    t('heartbeat started');
  }
  runApp(const ProviderScope(child: RuwayApp()));
  t('runApp called');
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
          // The home screen owns the "Voces listas" banner and acknowledges the
          // run there, so nothing is shown globally for a success.
          break;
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
