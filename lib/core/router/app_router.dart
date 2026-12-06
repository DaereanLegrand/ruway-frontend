import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/library/screens/library_screen.dart';
import '../../features/library/screens/playbill_screen.dart';
import '../../features/settings/screens/diagnostics_screen.dart';
import '../../features/settings/screens/settings_screen.dart';
import '../../features/speech/screens/script_screen.dart';
import 'route_paths.dart';

final routerProvider = GoRouter(
  initialLocation: RoutePaths.library,
  routes: [
    GoRoute(path: RoutePaths.library, builder: (_, _) => const LibraryScreen()),
    GoRoute(
      path: RoutePaths.settings,
      builder: (_, state) => SettingsScreen(
        returnTo: state.uri.queryParameters['from'],
      ),
    ),
    GoRoute(
      path: RoutePaths.diagnostics,
      builder: (_, _) => const DiagnosticsScreen(),
    ),
    GoRoute(
      path: '/play/:id',
      builder: (_, state) =>
          PlaybillScreen(playId: state.pathParameters['id']!),
      routes: [
        GoRoute(
          path: 'script',
          builder: (_, state) => ScriptScreen(
            playId: state.pathParameters['id']!,
            startCueId: state.uri.queryParameters['cue'],
          ),
        ),
      ],
    ),
  ],
  errorBuilder: (context, state) => Scaffold(
    body: Center(
      child: Text(
        'No encontrado: ${state.uri}',
        style: Theme.of(context).textTheme.bodyLarge,
      ),
    ),
  ),
);
