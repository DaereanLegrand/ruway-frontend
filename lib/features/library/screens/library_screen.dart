import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../../core/router/route_paths.dart';
import '../../../shared/ornaments/download_rings.dart';
import '../../../shared/ornaments/theatre_ornaments.dart';
import '../../../shared/widgets/display_text.dart';
import '../../models/first_launch.dart';
import '../../models/model_manifest.dart';
import '../../models/providers/models_provider.dart';
import '../../script/domain/script_model.dart';
import '../../script/providers/library_provider.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    // Ask once per install, on the first frame that has a Navigator.
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAsk());
  }

  Future<void> _maybeAsk() async {
    if (_asked) return;
    _asked = true;
    if (await hasBeenAskedToDownload()) return;
    final manifest = await ref.read(modelManifestProvider.future);
    if (!mounted) return;
    await showFirstLaunchDialog(context, manifest);
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    return Scaffold(
      body: Stack(
        children: [
          // The same curtain as every other screen, at the true top edge.
          const TopCurtain(),
          SafeArea(
            bottom: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenHorizontal,
                56,
                AppSpacing.screenHorizontal,
                AppSpacing.xxl,
              ),
              children: [
                Text(
                  'RUWAY',
                  style: AppTypography.overline.copyWith(
                    color: AppColors.gilt,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 6),
                PlayTitle(
                  'Tu escenario\nportátil',
                  style: AppTypography.displayLarge.copyWith(fontSize: 36),
                  maxLines: 4,
                ),
                const SizedBox(height: 10),
                Text(
                  'Lee y ensaya obras completas con voces en tu dispositivo. Sin conexión, sin subir tus guiones.',
                  style: AppTypography.bodyLarge.copyWith(
                    color: AppColors.parchmentMuted,
                  ),
                ),
                const SizedBox(height: 22),
                const ProsceniumArch(),
                const SizedBox(height: 18),
                const _ModelsCard(),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 56),
                        ),
                        onPressed: () => _importFromClipboard(context, ref),
                        icon: const Icon(Icons.content_paste_rounded, size: 18),
                        label: const Text(
                          'Pegar guion',
                          maxLines: 2,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 56),
                        ),
                        onPressed: () => _addSample(context, ref),
                        icon: const Icon(Icons.auto_stories_rounded, size: 18),
                        label: const Text(
                          'Obra de ejemplo',
                          maxLines: 2,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                Text(
                  'TUS OBRAS',
                  style: AppTypography.overline.copyWith(
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 10),
                library.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(child: CircularProgressIndicator()),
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
                const SizedBox(height: 16),
                Center(
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                    onPressed: () => context.push(RoutePaths.settings),
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('Ajustes y diagnóstico'),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: 8,
            right: 16 + kDownloadRingsGutter,
            child: IconButton(
              tooltip: 'Modelos',
              onPressed: () => showDownloadSheet(context),
              icon: const Icon(
                Icons.graphic_eq_rounded,
                color: AppColors.parchmentMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _addSample(BuildContext context, WidgetRef ref) async {
    final play = await ref.read(libraryProvider.notifier).addSample();
    if (context.mounted) context.push(RoutePaths.play(play.id));
  }

  Future<void> _importFromClipboard(BuildContext context, WidgetRef ref) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      if (context.mounted) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('El portapapeles está vacío'),
            content: const Text(
              'Copia un guion y vuelve a intentarlo. El formato es:\n\n'
              'TÍTULO EN MAYÚSCULAS\n\n'
              'ACTO I\n\n'
              'ESCENA 1. TÍTULO\n\n'
              'Personajes: A, B y C.\n\n'
              '1. NOMBRE: la línea.\n\n'
              'Cualquier párrafo sin «NOMBRE:» es una acotación.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Entendido'),
              ),
            ],
          ),
        );
      }
      return;
    }
    final id = 'play-${DateTime.now().millisecondsSinceEpoch}';
    final play = await ref
        .read(libraryProvider.notifier)
        .addFromSource(source: text, playId: id, sourceName: 'pegado');
    if (context.mounted) context.push(RoutePaths.play(play.id));
  }
}

class _ModelsCard extends ConsumerWidget {
  const _ModelsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final installed = ref.watch(installedPacksProvider).value ?? const {};
    final manifest = ref.watch(modelManifestProvider).value;
    final ready = manifest != null && installed.length >= manifest.packs.length;

    if (ready) {
      return TicketStubCard(
        accent: AppColors.success,
        child: Row(
          children: [
            const Icon(
              Icons.verified_rounded,
              color: AppColors.success,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Voces y reconocimiento listos, en tu dispositivo.',
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.parchmentMuted,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return TicketStubCard(
      accent: AppColors.warning,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Faltan las voces',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 4),
          Text(
            'Descarga ${formatBytes(manifest?.requiredBytes ?? 0)} para escuchar tus obras. '
            'Todo se ejecuta en tu dispositivo por privacidad.',
            style: AppTypography.bodyMedium.copyWith(
              color: AppColors.parchmentMuted,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton(
                onPressed: () => showDownloadSheet(context),
                child: const Text('Descargar'),
              ),
            ],
          ),
        ],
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
      onTap: () => context.push(RoutePaths.play(play.id)),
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
            'Aún no hay obras. Pega un guion o abre la de ejemplo.',
            textAlign: TextAlign.center,
            style: AppTypography.bodyMedium.copyWith(color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}
