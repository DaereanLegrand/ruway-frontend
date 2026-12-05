import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../../core/debug/log.dart';
import '../../../core/router/route_paths.dart';
import '../../../shared/ornaments/download_rings.dart';
import '../../../shared/ornaments/theatre_ornaments.dart';
import '../../../shared/widgets/app_header.dart';
import '../../../shared/widgets/app_spinner.dart';
import '../../../shared/widgets/display_text.dart';
import '../../models/first_launch.dart';
import '../../models/model_manifest.dart';
import '../../models/providers/models_provider.dart';
import '../../script/domain/script_model.dart';
import '../../script/providers/library_provider.dart';
import '../../speech/voice_previewer.dart';

/// The library: the wordmark, "Tus obras:", then every play. The header holds
/// the model download ring (only while it is missing) and the settings button.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  bool _asked = false;
  bool _bannerDismissed = false;
  bool _showReady = false;
  Timer? _readyTimer;

  /// True until the one-time "download the model?" question is resolved, so the
  /// floating "Faltan las voces" banner does not duplicate that dialog on the
  /// very first launch.
  bool _awaitingFirstLaunch = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAsk());
  }

  @override
  void dispose() {
    _readyTimer?.cancel();
    super.dispose();
  }

  Future<void> _maybeAsk() async {
    if (_asked) return;
    _asked = true;
    if (await hasBeenAskedToDownload()) {
      if (mounted) setState(() => _awaitingFirstLaunch = false);
      return;
    }
    final manifest = await ref.read(modelManifestProvider.future);
    if (!mounted) return;
    final wantsDownload = await showFirstLaunchDialog(context, manifest);
    if (!mounted) return;
    setState(() => _awaitingFirstLaunch = false);
    if (wantsDownload) {
      // Open the same visible download sheet the banner uses, so the progress
      // is never hidden behind the OS notification prompt.
      showDownloadSheet(context);
    }
  }

  /// Shows the "Voces listas" banner for five seconds after a download
  /// finishes, then forgets it: once the model is present it never returns.
  /// It also warms the voice samples in the background isolate so auditions are
  /// instant — this must never run on the UI isolate.
  void _onDownloadPhase(DownloadPhase phase) {
    dlog('library', 'download phase → $phase');
    if (phase != DownloadPhase.done) return;
    _readyTimer?.cancel();
    setState(() => _showReady = true);
    _readyTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _showReady = false);
    });
    // Clear the run so a later download starts from a clean state.
    ref.read(downloadControllerProvider.notifier).acknowledge();
    // Kick the background warm; fire-and-forget, off the UI isolate.
    unawaited(
      ref.read(voicePreviewerProvider.future).then((p) {
        dlog('library', 'warming previewer after download');
        p?.warm();
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    final installed =
        ref.watch(installedPacksProvider).value ?? const <String>{};
    final manifest = ref.watch(modelManifestProvider).value;
    final pack = manifest?.byKind(ModelKind.tts);
    final voiceReady = pack != null && installed.contains(pack.id);
    dlog(
      'library',
      'build: voiceReady=$voiceReady installed=$installed '
          'manifest=${manifest != null}',
    );

    ref.listen(downloadControllerProvider, (previous, next) {
      if (previous?.phase != next.phase) _onDownloadPhase(next.phase);
    });

    return Scaffold(
      body: Stack(
        children: [
          const TopCurtain(),
          AppHeaderBar(
            actions: [
              // The ring shows only while the voice model is missing, and
              // disappears for good once it is installed.
              const ModelDownloadButton(),
              AppHeaderIconButton(
                icon: Icons.tune_rounded,
                tooltip: 'Ajustes y diagnóstico',
                onPressed: tlog(
                  'library.settings',
                  () => context.push(RoutePaths.settings),
                ),
              ),
            ],
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenHorizontal,
                AppSpacing.sm,
                AppSpacing.screenHorizontal,
                AppSpacing.xxl,
              ),
              children: [
                Text(
                  'Ruway',
                  style: const TextStyle(
                    fontFamily: AppTypography.playfairDisplay,
                    fontSize: 44,
                    fontWeight: FontWeight.w700,
                    height: 1.05,
                    color: AppColors.parchment,
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Text(
                      'Tus obras:',
                      style: AppTypography.displaySmall.copyWith(
                        color: AppColors.parchment,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Nueva obra',
                      onPressed: tlog('library.newPlay', _createPlay),
                      icon: const Icon(Icons.add_rounded),
                      color: AppColors.parchment,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                library.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: AppLoading(),
                  ),
                  error: (error, _) => Text(
                    'No se pudo leer la biblioteca: $error',
                    style: const TextStyle(color: AppColors.error),
                  ),
                  data: (plays) {
                    if (plays.isEmpty) return const _EmptyLibrary();
                    return Column(
                      children: [
                        for (final play in plays) ...[
                          _PlayCard(play: play),
                          const SizedBox(height: 12),
                        ],
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          if (!voiceReady && !_bannerDismissed && !_awaitingFirstLaunch)
            Positioned(
              left: AppSpacing.md,
              right: AppSpacing.md,
              bottom: 0,
              child: _FloatingBanner(
                title: 'Faltan las voces',
                body:
                    'Descarga ${formatBytes(pack?.bytes ?? 0)} para escuchar '
                    'tus obras. Todo se ejecuta en tu dispositivo por '
                    'privacidad.',
                accent: AppColors.warning,
                actionLabel: 'Descargar',
                onAction: () => showDownloadSheet(context),
                onDismiss: () => setState(() => _bannerDismissed = true),
              ),
            )
          else if (_showReady)
            Positioned(
              left: AppSpacing.md,
              right: AppSpacing.md,
              bottom: 0,
              child: _FloatingBanner(
                title: 'Voces listas',
                body: 'Ya puedes escuchar tus obras sin conexión.',
                accent: AppColors.success,
                onDismiss: () => setState(() => _showReady = false),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _createPlay() async {
    final title = await showDialog<String>(
      context: context,
      // A stray tap outside the dialog must not silently discard the typed
      // name (that made "Crear" appear to do nothing when the keyboard shifted
      // the dialog and the tap landed on the barrier).
      barrierDismissible: false,
      builder: (_) => const _NewPlayDialog(),
    );
    dlog('library.newPlay', 'dialog returned title=$title mounted=$mounted');
    if (title == null || !mounted) return;
    final play = await ref.read(libraryProvider.notifier).createEmpty(title);
    dlog('library.newPlay', 'created play id=${play.id} title=${play.title}');
    if (!mounted) return;
    context.push(RoutePaths.play(play.id));
  }
}

class _NewPlayDialog extends StatefulWidget {
  const _NewPlayDialog();

  @override
  State<_NewPlayDialog> createState() => _NewPlayDialogState();
}

class _NewPlayDialogState extends State<_NewPlayDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nueva obra'),
      content: TextField(
        autofocus: true,
        controller: _controller,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'Nombre de la obra'),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: tlog(
            'newPlay.cancel',
            () => Navigator.of(context).pop(),
          ),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: tlog('newPlay.create', _submit),
          child: const Text('Crear'),
        ),
      ],
    );
  }

  void _submit() {
    final title = _controller.text.trim();
    dlog('newPlay.submit', 'title="$title"');
    if (title.isEmpty) return;
    Navigator.of(context).pop(title);
  }
}

/// A floating ticket card at the bottom, dismissible with its X.
class _FloatingBanner extends StatelessWidget {
  const _FloatingBanner({
    required this.title,
    required this.body,
    required this.accent,
    required this.onDismiss,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String body;
  final Color accent;
  final VoidCallback onDismiss;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: TicketStubCard(
          accent: accent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    visualDensity: VisualDensity.compact,
                    onPressed: tlog('banner.dismiss', onDismiss),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                body,
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.parchmentMuted,
                ),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: tlog('banner.action.$actionLabel', onAction),
                  child: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

String _plural(int n, String one, String many) => '$n ${n == 1 ? one : many}';

class _PlayCard extends StatelessWidget {
  const _PlayCard({required this.play});

  final Play play;

  @override
  Widget build(BuildContext context) {
    final cast = play.speakingCast.take(8).toList();
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.card),
      onTap: tlog(
        'library.openPlay.${play.id}',
        () => context.push(RoutePaths.play(play.id)),
      ),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.stageInkRaised,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PlayTitle(
              play.title,
              style: AppTypography.displaySmall,
              maxLines: 2,
            ),
            const SizedBox(height: 4),
            Text(
              '${_plural(play.acts.length, 'acto', 'actos')} · '
              '${_plural(play.lineCount, 'línea', 'líneas')} · '
              '${_plural(play.speakingCast.length, 'personaje', 'personajes')}',
              style: AppTypography.bodySmall.copyWith(color: AppColors.muted),
            ),
            if (cast.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < cast.length; i++)
                    _CastPill(
                      name: cast[i].name,
                      color: AppColors
                          .castPastels[i % AppColors.castPastels.length],
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CastPill extends StatelessWidget {
  const _CastPill({required this.name, required this.color});

  final String name;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        name,
        style: AppTypography.labelMedium.copyWith(color: color, fontSize: 11),
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          const Icon(
            Icons.theater_comedy_rounded,
            size: 40,
            color: AppColors.muted,
          ),
          const SizedBox(height: 10),
          Text(
            "Añade una obra para comenzar, toca el '+'.",
            textAlign: TextAlign.center,
            style: AppTypography.bodyMedium.copyWith(color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}
