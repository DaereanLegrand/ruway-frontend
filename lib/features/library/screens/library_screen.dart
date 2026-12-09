import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../../core/debug/log.dart';
import '../../../core/router/route_paths.dart';
import '../../../shared/ornaments/theatre_ornaments.dart';
import '../../../shared/widgets/app_header.dart';
import '../../../shared/widgets/app_spinner.dart';
import '../../../shared/widgets/display_text.dart';
import '../../script/domain/script_model.dart';
import '../../script/providers/library_provider.dart';
import '../../speech/voice_previewer.dart';

/// The library: the wordmark, "Tus obras:", then every play.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  @override
  void initState() {
    super.initState();
    // The voice pack is bundled: warm the audition samples in the background so
    // the first play tap in the Personajes sheet is instant. Off the UI isolate.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref.read(voicePreviewerProvider.future).then((p) => p?.warm()),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);

    return Scaffold(
      body: Stack(
        children: [
          const TopCurtain(),
          AppHeaderBar(
            floating: true,
            actions: [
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
              padding: EdgeInsets.fromLTRB(
                AppSpacing.screenHorizontal,
                AppHeaderMetrics.heightOf(context) + 8,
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
                      crossAxisAlignment: CrossAxisAlignment.stretch,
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
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.screenHorizontal,
      ),
      backgroundColor: AppColors.stageInkRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: const BorderSide(color: AppColors.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Nueva obra',
              style: const TextStyle(
                fontFamily: AppTypography.playfairDisplay,
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: AppColors.parchment,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            TextField(
              autofocus: true,
              controller: _controller,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'Nombre de la obra',
                hintText: 'p. ej. Mucho Ruido y Pocas Nueces',
              ),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: tlog('newPlay.create', _submit),
              child: const Text('Crear'),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextButton(
              onPressed: tlog(
                'newPlay.cancel',
                () => Navigator.of(context).pop(),
              ),
              child: const Text('Cancelar'),
            ),
          ],
        ),
      ),
    );
  }

  void _submit() {
    final title = _controller.text.trim();
    dlog('newPlay.submit', 'title="$title"');
    if (title.isEmpty) return;
    Navigator.of(context).pop(title);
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
                    _CastPill(name: cast[i].name),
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
  const _CastPill({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Text(
        name,
        style: AppTypography.labelMedium.copyWith(
          color: AppColors.parchmentMuted,
          fontSize: 11,
        ),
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
