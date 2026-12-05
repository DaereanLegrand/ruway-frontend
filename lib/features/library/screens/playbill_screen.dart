import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/debug/log.dart';
import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../../core/router/route_paths.dart';
import '../../../shared/ornaments/download_rings.dart';
import '../../../shared/ornaments/theatre_ornaments.dart';
import '../../../shared/widgets/app_header.dart';
import '../../../shared/widgets/app_spinner.dart';
import '../../models/model_manifest.dart';
import '../../models/providers/models_provider.dart';
import '../../script/domain/language_detector.dart';
import '../../script/domain/script_model.dart';
import '../../script/domain/script_parser.dart';
import '../../script/providers/library_provider.dart';
import '../../speech/widgets/cast_sheet.dart';

/// The play screen: the title, the one play control, the cast button, and the
/// play's structure — every act and scene in order.
class PlaybillScreen extends ConsumerWidget {
  const PlaybillScreen({super.key, required this.playId});

  final String playId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncPlay = ref.watch(playProvider(playId));
    final installed =
        ref.watch(installedPacksProvider).value ?? const <String>{};
    final manifest = ref.watch(modelManifestProvider).value;
    final ttsPack = manifest?.byKind(ModelKind.tts);
    final ttsReady = ttsPack != null && installed.contains(ttsPack.id);

    return Scaffold(
      body: Stack(
        children: [
          const TopCurtain(),
          AppHeaderBar(
            showBack: true,
            actions: [
              AppHeaderIconButton(
                icon: Icons.tune_rounded,
                tooltip: 'Ajustes y diagnóstico',
                onPressed: tlog(
                  'playbill.settings',
                  () => context.push(RoutePaths.settings),
                ),
              ),
            ],
            child: asyncPlay.when(
              loading: () => const AppLoading(),
              error: (error, _) => Center(child: Text('$error')),
              data: (play) {
                if (play == null) {
                  return const Center(child: Text('Esta obra ya no existe.'));
                }
                return _PlayBody(
                  play: play,
                  ttsReady: ttsReady,
                  onDownload: () => showDownloadSheet(context),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayBody extends ConsumerWidget {
  const _PlayBody({
    required this.play,
    required this.ttsReady,
    required this.onDownload,
  });

  final Play play;
  final bool ttsReady;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = LanguageDetector.detect(
      play.allLines.map((l) => l.text).join(' '),
    );
    final hasLines = play.allLines.isNotEmpty;
    final canPlay = ttsReady && language.supported && hasLines;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenHorizontal,
        8,
        AppSpacing.screenHorizontal,
        AppSpacing.xxl,
      ),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 348),
            child: Text(
              play.title.toUpperCase(),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.displayLarge.copyWith(
                fontSize: 40,
                height: 1.02,
                letterSpacing: -0.4,
                color: AppColors.parchment,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: Text(
            '${_plural(play.acts.length, 'ACTO', 'ACTOS')}   ·   '
            '${_plural(play.scenes, 'ESCENA', 'ESCENAS')}   ·   '
            '${_plural(play.lineCount, 'LÍNEA', 'LÍNEAS')}',
            style: AppTypography.playMeta.copyWith(color: AppColors.gilt),
          ),
        ),
        const SizedBox(height: 10),
        // The play control sits in the middle of the golden proscenium: the
        // arch is painted behind it, the symbol in front, centred.
        SizedBox(
          height: 150,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Positioned.fill(
                child: ProsceniumArch(height: 150),
              ),
              _PlayControl(
                canPlay: canPlay,
                languageReason: language.reason,
                hasLines: hasLines,
                ttsReady: ttsReady,
                onPlay: tlog(
                  'playbill.play',
                  () => context.push(RoutePaths.script(play.id)),
                )!,
                onDownload: tlog('playbill.download', onDownload)!,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: _PersonajesButton(
            onPressed: tlog(
              'playbill.personajes',
              () => showCastSheet(context: context, play: play),
            )!,
          ),
        ),
        const SizedBox(height: 8),
        if (!canPlay)
          Center(
            child: Text(
              !hasLines
                  ? 'Añade una escena para empezar.'
                  : (language.reason ?? 'Falta la voz'),
              style: AppTypography.bodySmall.copyWith(color: AppColors.muted),
            ),
          ),
        const SizedBox(height: 28),
        Row(
          children: [
            Text(
              'ESTRUCTURA',
              style: AppTypography.overline.copyWith(color: AppColors.muted),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Añadir escena',
              onPressed: tlog(
                'playbill.addScene',
                () => _addScene(context, ref, play),
              ),
              icon: const Icon(Icons.add_rounded),
              color: AppColors.parchment,
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (play.acts.isEmpty)
          Text(
            'Aún no hay actos. Añade la primera escena.',
            style: AppTypography.bodyMedium.copyWith(color: AppColors.muted),
          )
        else
          for (final act in play.acts) ...[
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 6),
              child: Text(
                'ACTO ${_roman(act.number)}',
                style: AppTypography.overline.copyWith(color: AppColors.gilt),
              ),
            ),
            for (final scene in act.scenes)
              _SceneRow(
                act: act,
                scene: scene,
                onTap: tlog(
                  'playbill.openScene.a${act.number}s${scene.number}',
                  () => context.push(
                    RoutePaths.script(
                      play.id,
                      cue: 'a${act.number}s${scene.number}-header',
                    ),
                  ),
                )!,
              ),
          ],
        const SizedBox(height: 24),
        const Center(child: Footlights(height: 16)),
      ],
    );
  }

  Future<void> _addScene(BuildContext context, WidgetRef ref, Play play) async {
    final result = await showAddSceneSheet(context: context, play: play);
    dlog(
      'playbill.addScene',
      'sheet returned act=${result?.act} scene=${result?.scene} '
          'chars=${result?.source.length} mounted=${context.mounted}',
    );
    if (result == null || !context.mounted) return;
    await ref.read(libraryProvider.notifier).addScene(
          playId: play.id,
          source: result.source,
          actNumber: result.act,
          sceneNumber: result.scene,
          sceneTitle: result.title,
        );
    dlog('playbill.addScene', 'saved scene ${result.act}.${result.scene}');
  }

  static String _plural(int n, String one, String many) =>
      '$n ${n == 1 ? one : many}';

  static String _roman(int value) {
    const table = [
      (1000, 'M'),
      (900, 'CM'),
      (500, 'D'),
      (400, 'CD'),
      (100, 'C'),
      (90, 'XC'),
      (50, 'L'),
      (40, 'XL'),
      (10, 'X'),
      (9, 'IX'),
      (5, 'V'),
      (4, 'IV'),
      (1, 'I'),
    ];
    var remaining = value;
    final out = StringBuffer();
    for (final (size, glyph) in table) {
      while (remaining >= size) {
        out.write(glyph);
        remaining -= size;
      }
    }
    return out.toString();
  }
}

class _SceneRow extends StatelessWidget {
  const _SceneRow({
    required this.act,
    required this.scene,
    required this.onTap,
  });

  final Act act;
  final Scene scene;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.card),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.stageInkRaised,
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: AppColors.hairline),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ESCENA ${scene.number}',
                      style: AppTypography.playMeta.copyWith(
                        color: AppColors.gilt,
                        fontSize: 12,
                      ),
                    ),
                    if (scene.title.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        scene.title,
                        style: AppTypography.bodyMedium.copyWith(
                          color: AppColors.parchment,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PersonajesButton extends StatelessWidget {
  const _PersonajesButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56)),
      onPressed: onPressed,
      icon: const Icon(Icons.groups_rounded, size: 20),
      label: const Text('Personajes'),
    );
  }
}

/// One circle: play when the voice is installed and the play has lines,
/// download when the voice is missing.
class _PlayControl extends StatelessWidget {
  const _PlayControl({
    required this.canPlay,
    required this.languageReason,
    required this.hasLines,
    required this.ttsReady,
    required this.onPlay,
    required this.onDownload,
  });

  final bool canPlay;
  final String? languageReason;
  final bool hasLines;
  final bool ttsReady;
  final VoidCallback onPlay;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final blocked = !canPlay;
    final downloadWhenBlocked = !ttsReady;
    return Semantics(
      button: true,
      label: blocked ? (downloadWhenBlocked ? 'Descargar modelos' : 'Empezar') : 'Empezar',
      hint: blocked ? (languageReason ?? 'Falta la voz') : null,
      child: Material(
        color: blocked ? AppColors.stageInkAlt : AppColors.gilt,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: blocked ? (downloadWhenBlocked ? onDownload : null) : onPlay,
          child: SizedBox(
            width: 76,
            height: 76,
            child: Icon(
              downloadWhenBlocked
                  ? Icons.download_rounded
                  : Icons.play_arrow_rounded,
              size: 38,
              color: blocked ? AppColors.gilt : AppColors.stageInk,
            ),
          ),
        ),
      ),
    );
  }
}

/// Result of the add-scene sheet.
class AddSceneResult {
  const AddSceneResult({
    required this.source,
    required this.act,
    required this.scene,
    required this.title,
  });

  final String source;
  final int act;
  final int scene;
  final String title;
}

/// Asks, always, which act and scene the pasted script belongs to.
Future<AddSceneResult?> showAddSceneSheet({
  required BuildContext context,
  required Play play,
}) {
  return showModalBottomSheet<AddSceneResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _AddSceneSheet(play: play),
  );
}

class _AddSceneSheet extends StatefulWidget {
  const _AddSceneSheet({required this.play});

  final Play play;

  @override
  State<_AddSceneSheet> createState() => _AddSceneSheetState();
}

class _AddSceneSheetState extends State<_AddSceneSheet> {
  final _source = TextEditingController();
  final _act = TextEditingController(text: '1');
  final _scene = TextEditingController(text: '1');
  final _title = TextEditingController();
  bool _notified = false;

  @override
  void initState() {
    super.initState();
    _source.addListener(_inferStructure);
  }

  /// Reads act/scene out of the pasted script when it has them, so the fields
  /// match; the user can still change them.
  void _inferStructure() {
    if (_notified) return;
    final structure = ScriptParser.structureOf(_source.text);
    if (structure.act == null && structure.scene == null) return;
    _notified = true;
    if (structure.act != null) _act.text = '${structure.act}';
    if (structure.scene != null) _scene.text = '${structure.scene}';
    if (structure.title.isNotEmpty) _title.text = structure.title;
    setState(() {});
  }

  @override
  void dispose() {
    _source.dispose();
    _act.dispose();
    _scene.dispose();
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                child: Row(
                  children: [
                    Text('Añadir escena', style: AppTypography.displaySmall),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Copiar un guion de ejemplo',
                      onPressed: tlog(
                        'addScene.copySample',
                        () => _copySample(context),
                      ),
                      icon: const Icon(Icons.content_copy_rounded),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              // Everything scrolls so a long script plus an open keyboard never
              // overflows; the Añadir button stays pinned below.
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _act,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Acto'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _scene,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Escena',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _title,
                      decoration: const InputDecoration(
                        labelText: 'Título de la escena (opcional)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _source,
                      minLines: 6,
                      maxLines: 12,
                      textAlignVertical: TextAlignVertical.top,
                      decoration: const InputDecoration(
                        labelText: 'Guion de la escena',
                        alignLabelWithHint: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Escribe las líneas como NOMBRE: texto. Cualquier párrafo '
                      'sin nombre es una acotación.',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: tlog('addScene.submit', _submit),
                    child: const Text('Añadir'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _copySample(BuildContext context) async {
    await Clipboard.setData(
      const ClipboardData(text: ScriptParser.sampleFragment),
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Guion de ejemplo copiado.')),
    );
  }

  void _submit() {
    final source = _source.text.trim();
    final act = int.tryParse(_act.text.trim());
    final scene = int.tryParse(_scene.text.trim());
    dlog(
      'addScene.submit',
      'sourceLen=${source.length} act=$act scene=$scene',
    );
    if (source.isEmpty || act == null || scene == null) return;
    Navigator.of(context).pop(
      AddSceneResult(
        source: source,
        act: act,
        scene: scene,
        title: _title.text.trim(),
      ),
    );
  }
}
