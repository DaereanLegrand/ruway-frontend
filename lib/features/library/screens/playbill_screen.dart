import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../../script/domain/language_detector.dart';
import '../../script/domain/script_model.dart';
import '../../script/domain/script_parser.dart';
import '../../script/providers/library_provider.dart';
import '../../speech/play_warmer.dart';
import '../../speech/widgets/cast_sheet.dart';
import '../../speech/widgets/warm_progress_bar.dart';
import '../widgets/export_sheet.dart';

/// The play screen: the title, the one play control, the cast button, and the
/// play's structure — every act and scene in order.
///
/// A pen in the header toggles edit mode: the title becomes tappable (rename),
/// and every scene gains edit/delete buttons (also available on long-press).
class PlaybillScreen extends ConsumerStatefulWidget {
  const PlaybillScreen({super.key, required this.playId});

  final String playId;

  @override
  ConsumerState<PlaybillScreen> createState() => _PlaybillScreenState();
}

class _PlaybillScreenState extends ConsumerState<PlaybillScreen> {
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    // Start pre-rendering the play as soon as its playbill is opened, so the
    // work happens lazily in the background while the actor moves around the
    // app. The global bottom bar reports progress outside the script screen.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final play = await ref.read(playProvider(widget.playId).future);
      if (play == null || !mounted) return;
      unawaited(ref.read(playWarmerProvider).warm(play));
    });
  }

  void _toggleEdit() {
    dlog('playbill', 'edit mode → ${!_editing}');
    setState(() => _editing = !_editing);
  }

  @override
  Widget build(BuildContext context) {
    final asyncPlay = ref.watch(playProvider(widget.playId));

    return Scaffold(
      body: Stack(
        children: [
          const TopCurtain(),
          AppHeaderBar(
            floating: true,
            showBack: true,
            onBack: tlog('playbill.back', () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go(RoutePaths.library);
              }
            }),
            actions: [
              AppHeaderIconButton(
                icon: Icons.ios_share_rounded,
                tooltip: 'Compartir obra',
                onPressed: asyncPlay.hasValue && asyncPlay.value != null
                    ? tlog(
                        'playbill.share',
                        () => showExportSheet(
                          context: context,
                          play: asyncPlay.value!,
                        ),
                      )
                    : null,
              ),
              AppHeaderIconButton(
                icon: _editing ? Icons.check_rounded : Icons.edit_rounded,
                tooltip: _editing ? 'Terminar de editar' : 'Editar obra',
                onPressed: tlog('playbill.toggleEdit', _toggleEdit),
              ),
              AppHeaderIconButton(
                icon: Icons.add_rounded,
                tooltip: 'Añadir escena',
                onPressed: asyncPlay.hasValue && asyncPlay.value != null
                    ? tlog(
                        'playbill.addScene',
                        () => _addScene(context, asyncPlay.value!),
                      )!
                    : null,
              ),
            ],
            child: asyncPlay.when(
              loading: () => const AppLoading(),
              error: (error, _) => Center(child: Text('$error')),
              data: (play) {
                if (play == null) {
                  return const Center(child: Text('Esta obra ya no existe.'));
                }
                return _PlayBody(play: play, editing: _editing);
              },
            ),
          ),
          const WarmBottomOverlay(),
        ],
      ),
    );
  }

  Future<void> _addScene(BuildContext context, Play play) async {
    final result = await showAddSceneSheet(context: context, play: play);
    dlog(
      'playbill.addScene',
      'sheet returned act=${result?.act} scene=${result?.scene} '
          'chars=${result?.source.length} mounted=${context.mounted}',
    );
    if (result == null || !context.mounted) return;
    final updated = await ref
        .read(libraryProvider.notifier)
        .addScene(
          playId: play.id,
          source: result.source,
          actNumber: result.act,
          sceneNumber: result.scene,
          sceneTitle: result.title,
        );
    dlog('playbill.addScene', 'saved scene ${result.act}.${result.scene}');
    // Start rendering the new scene's audio now, so it is ready by the time the
    // actor opens the script. The progress bar sits at the bottom of the page.
    unawaited(ref.read(playWarmerProvider).warm(updated));
  }
}

class _PlayBody extends ConsumerWidget {
  const _PlayBody({required this.play, required this.editing});

  final Play play;
  final bool editing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = LanguageDetector.detect(
      play.allLines.map((l) => l.text).join(' '),
    );
    final hasLines = play.allLines.isNotEmpty;
    final canPlay = language.supported && hasLines;
    final myRole = play.myRoleId == null
        ? null
        : play.characterById(play.myRoleId!);

    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.screenHorizontal,
        AppHeaderMetrics.heightOf(context) + 8,
        AppSpacing.screenHorizontal,
        AppSpacing.xxl,
      ),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 348),
            child: _Title(
              title: play.title,
              editing: editing,
              onRename: () => _renameTitle(context, ref, play),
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
              const Positioned.fill(child: ProsceniumArch(height: 150)),
              _PlayControl(
                canPlay: canPlay,
                languageReason: language.reason,
                hasLines: hasLines,
                onPlay: tlog(
                  'playbill.play',
                  () => context.push(RoutePaths.script(play.id)),
                )!,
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
        Center(
          child: Text(
            'Tu personaje: ${myRole?.name ?? 'ninguno'}',
            style: AppTypography.bodySmall.copyWith(
              color: myRole == null ? AppColors.muted : AppColors.gilt,
            ),
          ),
        ),
        if (!canPlay) ...[
          const SizedBox(height: 8),
          Center(
            child: Text(
              !hasLines
                  ? 'Añade una escena para empezar.'
                  : (language.reason ?? 'Idioma no soportado'),
              style: AppTypography.bodySmall.copyWith(color: AppColors.muted),
            ),
          ),
        ],
        const SizedBox(height: 28),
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
                play: play,
                act: act,
                scene: scene,
                editing: editing,
                onOpen: tlog(
                  'playbill.openScene.${scene.id}',
                  () => context.push(
                    RoutePaths.script(
                      play.id,
                      cue: 'a${act.number}s${scene.number}-header',
                    ),
                  ),
                )!,
                onEdit: () => _editScene(context, ref, play, act, scene),
                onDelete: () => _deleteScene(context, ref, play, scene),
                onExport: () => showExportSheet(
                  context: context,
                  play: play,
                  target: ExportTarget.scene(act: act, scene: scene),
                ),
              ),
          ],
        const SizedBox(height: 24),
        const Center(child: Footlights(height: 16)),
      ],
    );
  }

  Future<void> _renameTitle(
    BuildContext context,
    WidgetRef ref,
    Play play,
  ) async {
    final name = await showTextInputDialog(
      context,
      title: 'Renombrar obra',
      initial: play.title,
      hint: 'Nombre de la obra',
    );
    if (name == null || !context.mounted) return;
    await ref.read(libraryProvider.notifier).rename(play.id, name);
  }

  Future<void> _editScene(
    BuildContext context,
    WidgetRef ref,
    Play play,
    Act act,
    Scene scene,
  ) async {
    final result = await showSceneEditSheet(
      context,
      actNumber: act.number,
      actTitle: act.title,
      sceneNumber: scene.number,
      sceneTitle: scene.title,
    );
    if (result == null || !context.mounted) return;
    await ref
        .read(libraryProvider.notifier)
        .editScene(
          playId: play.id,
          sceneId: scene.id,
          actNumber: result.actNumber,
          actTitle: result.actTitle,
          sceneNumber: result.sceneNumber,
          sceneTitle: result.sceneTitle,
        );
    final updated = ref
        .read(libraryProvider)
        .value
        ?.where((p) => p.id == play.id)
        .firstOrNull;
    if (updated != null) {
      unawaited(ref.read(playWarmerProvider).warm(updated));
    }
  }

  Future<void> _deleteScene(
    BuildContext context,
    WidgetRef ref,
    Play play,
    Scene scene,
  ) async {
    final ok = await showConfirmDialog(
      context,
      title: '¿Eliminar la escena?',
      message:
          'Se eliminará «ESCENA ${scene.number}'
          '${scene.title.isEmpty ? '' : ' · ${scene.title}'}». '
          'Esta acción no se puede deshacer.',
    );
    if (ok != true || !context.mounted) return;
    await ref.read(libraryProvider.notifier).deleteScene(play.id, scene.id);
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

/// The play title, with a subtle edit affordance while editing.
class _Title extends StatelessWidget {
  const _Title({
    required this.title,
    required this.editing,
    required this.onRename,
  });

  final String title;
  final bool editing;
  final VoidCallback onRename;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      title.toUpperCase(),
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: AppTypography.displayLarge.copyWith(
        fontSize: 40,
        height: 1.02,
        letterSpacing: -0.4,
        color: AppColors.parchment,
      ),
    );
    if (!editing) return text;
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: tlog('playbill.renameTitle', onRename),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: AppColors.gilt.withValues(alpha: 0.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: text),
            const SizedBox(width: 8),
            const Icon(Icons.edit_rounded, size: 18, color: AppColors.gilt),
          ],
        ),
      ),
    );
  }
}

class _SceneRow extends StatelessWidget {
  const _SceneRow({
    required this.play,
    required this.act,
    required this.scene,
    required this.editing,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
    required this.onExport,
  });

  final Play play;
  final Act act;
  final Scene scene;
  final bool editing;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    final present = [
      for (final id in scene.speakerIds) play.characterById(id)?.name ?? id,
    ];

    final row = Container(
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
                if (present.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    present.join(', '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.muted,
                      fontSize: 11,
                    ),
                  ),
                ] else ...[
                  const SizedBox(height: 4),
                  Text(
                    'Sin personajes',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.muted,
                      fontStyle: FontStyle.italic,
                      fontSize: 11,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (editing) ...[
            IconButton(
              tooltip: 'Editar escena',
              visualDensity: VisualDensity.compact,
              onPressed: tlog('playbill.editScene.${scene.id}', onEdit),
              icon: const Icon(Icons.edit_outlined, size: 20),
              color: AppColors.parchment,
            ),
            IconButton(
              tooltip: 'Eliminar escena',
              visualDensity: VisualDensity.compact,
              onPressed: tlog('playbill.deleteScene.${scene.id}', onDelete),
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
              color: AppColors.error,
            ),
          ] else
            const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        onLongPress: () => _showMenu(context),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.card),
          onTap: editing ? null : onOpen,
          child: row,
        ),
      ),
    );
  }

  /// Long-press offers edit and delete regardless of edit mode.
  Future<void> _showMenu(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    final position = box != null && overlay != null
        ? RelativeRect.fromRect(
            box.localToGlobal(Offset.zero) & box.size,
            Offset.zero & overlay.size,
          )
        : null;
    final choice = await showMenu<String>(
      context: context,
      position: position,
      items: const [
        PopupMenuItem(
          value: 'edit',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.edit_outlined),
            title: Text('Editar'),
          ),
        ),
        PopupMenuItem(
          value: 'export',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.ios_share_rounded),
            title: Text('Compartir escena'),
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.delete_outline_rounded),
            title: Text('Eliminar'),
          ),
        ),
      ],
    );
    if (choice == 'edit') {
      dlog('playbill', 'long-press edit ${scene.id}');
      onEdit();
    } else if (choice == 'export') {
      dlog('playbill', 'long-press export ${scene.id}');
      onExport();
    } else if (choice == 'delete') {
      dlog('playbill', 'long-press delete ${scene.id}');
      onDelete();
    }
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

/// One circle: play when the play has lines and the language is supported.
class _PlayControl extends StatelessWidget {
  const _PlayControl({
    required this.canPlay,
    required this.languageReason,
    required this.hasLines,
    required this.onPlay,
  });

  final bool canPlay;
  final String? languageReason;
  final bool hasLines;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final blocked = !canPlay;
    return Semantics(
      button: true,
      label: blocked ? 'Empezar' : 'Empezar',
      hint: blocked ? (languageReason ?? 'Idioma no soportado') : null,
      child: Material(
        color: blocked ? AppColors.stageInkAlt : AppColors.gilt,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: blocked ? null : onPlay,
          child: SizedBox(
            width: 76,
            height: 76,
            child: Icon(
              Icons.play_arrow_rounded,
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
  final _act = TextEditingController();
  final _scene = TextEditingController();
  final _title = TextEditingController();
  String? _error;

  /// The last value auto-filled into each field. A field is only overwritten
  /// while it still equals what we last wrote (i.e. the user has not edited
  /// it); once the user types, their text wins.
  String _autoAct = '';
  String _autoScene = '';
  String _autoTitle = '';

  @override
  void initState() {
    super.initState();
    _source.addListener(_inferStructure);
  }

  /// Reads act/scene/title out of the pasted script and fills the fields the
  /// user has not edited. Re-runs on every keystroke so a value that only
  /// becomes complete as the header finishes still lands; a field the user
  /// has typed into is never overwritten. Nothing is guessed.
  void _inferStructure() {
    final structure = ScriptParser.structureOf(_source.text);
    var changed = false;
    void fill(
      TextEditingController c,
      String? value,
      String lastAuto,
      ValueChanged<String> remember,
    ) {
      if (value == null || value.isEmpty) return;
      // Only write when the field is untouched or still holds our own last
      // auto-fill.
      if (c.text.trim().isNotEmpty && c.text != lastAuto) return;
      if (c.text == value) return;
      c.text = value;
      remember(value);
      changed = true;
    }

    fill(
      _act,
      structure.act == null ? null : '${structure.act}',
      _autoAct,
      (v) => _autoAct = v,
    );
    fill(
      _scene,
      structure.scene == null ? null : '${structure.scene}',
      _autoScene,
      (v) => _autoScene = v,
    );
    fill(
      _title,
      structure.title.isEmpty ? null : structure.title,
      _autoTitle,
      (v) => _autoTitle = v,
    );
    if (changed) setState(() {});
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
                padding: const EdgeInsets.fromLTRB(4, 0, 20, 0),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Volver',
                      onPressed: tlog(
                        'addScene.back',
                        () => Navigator.of(context).pop(),
                      ),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    const SizedBox(width: 4),
                    Text('Añadir escena', style: AppTypography.displaySmall),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              // Everything scrolls so a long script plus an open keyboard never
              // overflows; the Añadir button stays pinned below. The top padding
              // gives the first field's floating label room under the header so
              // it is never cropped.
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _act,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Acto',
                              hintText: 'p. ej. 1',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _scene,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Escena',
                              hintText: 'p. ej. 1',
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
                    const SizedBox(height: 6),
                    Text(
                      'Escribe las líneas como NOMBRE: texto. Cualquier párrafo '
                      'sin nombre es una acotación.',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: tlog(
                          'addScene.copySample',
                          () => _copySample(context),
                        ),
                        icon: const Icon(Icons.content_copy_rounded, size: 18),
                        label: const Text('Copiar un ejemplo'),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _error!,
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.error,
                        ),
                      ),
                    ],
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
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Guion de ejemplo copiado.')));
  }

  void _submit() {
    final source = _source.text.trim();
    final act = int.tryParse(_act.text.trim());
    final scene = int.tryParse(_scene.text.trim());
    dlog('addScene.submit', 'sourceLen=${source.length} act=$act scene=$scene');
    if (source.isEmpty) {
      setState(() => _error = 'Añade el texto de la escena.');
      return;
    }
    if (act == null) {
      setState(() => _error = 'Indica a qué acto pertenece la escena.');
      return;
    }
    if (scene == null) {
      setState(() => _error = 'Indica el número de escena.');
      return;
    }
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

/// A single-field text dialog. Returns the trimmed text, or null on cancel.
Future<String?> showTextInputDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  String hint = '',
}) {
  return showDialog<String>(
    context: context,
    builder: (context) =>
        _TextInputDialog(title: title, initial: initial, hint: hint),
  );
}

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.initial,
    required this.hint,
  });

  final String title;
  final String initial;
  final String hint;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        autofocus: true,
        controller: _controller,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: widget.hint),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: tlog('dialog.cancel', () => Navigator.of(context).pop()),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: tlog('dialog.save', _submit),
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

/// A yes/no confirmation. Returns true only when confirmed.
Future<bool?> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Eliminar',
}) {
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: tlog(
            'confirm.cancel',
            () => Navigator.of(context).pop(false),
          ),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.error),
          onPressed: tlog('confirm.ok', () => Navigator.of(context).pop(true)),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
}

/// Result of editing a scene's address and title.
class SceneEditResult {
  const SceneEditResult({
    required this.actNumber,
    required this.actTitle,
    required this.sceneNumber,
    required this.sceneTitle,
  });

  final int actNumber;
  final String actTitle;
  final int sceneNumber;
  final String sceneTitle;
}

/// Edits a scene's act number/title and its own number/title.
Future<SceneEditResult?> showSceneEditSheet(
  BuildContext context, {
  required int actNumber,
  required String actTitle,
  required int sceneNumber,
  required String sceneTitle,
}) {
  return showModalBottomSheet<SceneEditResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SceneEditSheet(
      actNumber: actNumber,
      actTitle: actTitle,
      sceneNumber: sceneNumber,
      sceneTitle: sceneTitle,
    ),
  );
}

class _SceneEditSheet extends StatefulWidget {
  const _SceneEditSheet({
    required this.actNumber,
    required this.actTitle,
    required this.sceneNumber,
    required this.sceneTitle,
  });

  final int actNumber;
  final String actTitle;
  final int sceneNumber;
  final String sceneTitle;

  @override
  State<_SceneEditSheet> createState() => _SceneEditSheetState();
}

class _SceneEditSheetState extends State<_SceneEditSheet> {
  late final _act = TextEditingController(text: '${widget.actNumber}');
  late final _actTitle = TextEditingController(text: widget.actTitle);
  late final _scene = TextEditingController(text: '${widget.sceneNumber}');
  late final _sceneTitle = TextEditingController(text: widget.sceneTitle);
  String? _error;

  @override
  void dispose() {
    _act.dispose();
    _actTitle.dispose();
    _scene.dispose();
    _sceneTitle.dispose();
    super.dispose();
  }

  void _submit() {
    final act = int.tryParse(_act.text.trim());
    final scene = int.tryParse(_scene.text.trim());
    if (act == null) {
      setState(() => _error = 'Indica el número de acto.');
      return;
    }
    if (scene == null) {
      setState(() => _error = 'Indica el número de escena.');
      return;
    }
    Navigator.of(context).pop(
      SceneEditResult(
        actNumber: act,
        actTitle: _actTitle.text.trim(),
        sceneNumber: scene,
        sceneTitle: _sceneTitle.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Editar escena', style: AppTypography.displaySmall),
              const SizedBox(height: 20),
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
                      decoration: const InputDecoration(labelText: 'Escena'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _actTitle,
                decoration: const InputDecoration(
                  labelText: 'Título del acto (opcional)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _sceneTitle,
                decoration: const InputDecoration(
                  labelText: 'Título de la escena (opcional)',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.error,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: tlog('sceneEdit.save', _submit),
                  child: const Text('Guardar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
