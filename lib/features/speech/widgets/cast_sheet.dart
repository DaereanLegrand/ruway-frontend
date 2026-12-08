import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/debug/log.dart';
import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../../shared/widgets/app_spinner.dart';
import '../../models/model_manifest.dart';
import '../../script/domain/script_model.dart';
import '../../script/providers/library_provider.dart';
import '../domain/custom_voice.dart';
import '../providers/voice_providers.dart';
import '../voice_previewer.dart';
import 'create_voice_sheet.dart';

/// The play's cast, as one list and one list only.
///
/// Every speaking character of the whole play appears once. Tapping a character
/// expands its voices, split into feminine and masculine; tapping a voice picks
/// it for that character and saves it with the play. The play button auditions
/// the voice, the check marks the chosen one.
Future<void> showCastSheet({required BuildContext context, required Play play}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _CastSheet(playId: play.id),
  );
}

class _CastSheet extends ConsumerStatefulWidget {
  const _CastSheet({required this.playId});

  final String playId;

  @override
  ConsumerState<_CastSheet> createState() => _CastSheetState();
}

class _CastSheetState extends ConsumerState<_CastSheet> {
  String? _expanded;

  @override
  Widget build(BuildContext context) {
    final play = ref.watch(playProvider(widget.playId)).value;
    final voices = ref.watch(voiceLibraryProvider);
    final custom = ref.watch(customVoicesProvider).value ?? const <CustomVoice>[];

    // Warm the samples in the background isolate the first time the sheet is
    // opened, so the first play tap does not have to render synchronously.
    ref.read(voicePreviewerProvider.future).then((p) {
      p?.warm();
    });

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (context, scroll) {
        return ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Row(
              children: [
                Text('Personajes', style: AppTypography.displaySmall),
                const Spacer(),
                IconButton(
                  tooltip: 'Listo',
                  onPressed: tlog(
                    'cast.close',
                    () => Navigator.of(context).pop(),
                  ),
                  icon: const Icon(Icons.check_rounded, size: 26),
                  color: AppColors.gilt,
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (play == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: AppLoading(),
              )
            else ...[
              // "Tu personaje": the role the actor reads. Tapping a character's
              // radio in the list sets it.
              Text(
                'TU PERSONAJE',
                style: AppTypography.overline.copyWith(color: AppColors.muted),
              ),
              const SizedBox(height: 4),
              Text(
                play.myRoleId == null
                    ? 'Ninguno seleccionado'
                    : (play.characterById(play.myRoleId!)?.name ?? ''),
                style: AppTypography.bodyMedium.copyWith(
                  color: play.myRoleId == null
                      ? AppColors.muted
                      : AppColors.gilt,
                ),
              ),
              const SizedBox(height: 8),
              _CreateVoiceTile(
                count: custom.length,
                onTap: tlog('cast.createVoice', () => _openCreateVoice(context)),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < play.speakingCast.length; i++)
                _CharacterTile(
                  index: i,
                  character: play.speakingCast[i],
                  voices: voices,
                  isMe: play.myRoleId == play.speakingCast[i].id,
                  expanded: _expanded == play.speakingCast[i].id,
                  onToggle: tlog('cast.toggle.${play.speakingCast[i].id}', () {
                    setState(() {
                      final id = play.speakingCast[i].id;
                      _expanded = _expanded == id ? null : id;
                    });
                  })!,
                  onSetMe: () {
                    dlog('cast.setMe', play.speakingCast[i].id);
                    _setMe(play, play.speakingCast[i].id);
                  },
                  onClearMe: () {
                    dlog('cast.clearMe', play.speakingCast[i].id);
                    _clearMe(play);
                  },
                  onPick: (voice) {
                    dlog(
                      'cast.onPick',
                      '${play.speakingCast[i].id} → ${voice.id}',
                    );
                    _assign(play, play.speakingCast[i], voice);
                  },
                ),
            ],
          ],
        );
      },
    );
  }

  Future<void> _setMe(Play play, String characterId) async {
    await ref.read(libraryProvider.notifier).setMyRole(play.id, characterId);
    dlog('cast.setMe', 'saved $characterId');
  }

  Future<void> _clearMe(Play play) async {
    await ref.read(libraryProvider.notifier).setMyRole(play.id, null);
    dlog('cast.clearMe', 'cleared');
  }

  Future<void> _assign(Play play, Character character, VoiceOption voice) async {
    // Clear the voice from any other character that already had it, so the
    // list never has two identical timbres by accident.
    final updatedCast = [
      for (final c in play.cast)
        if (c.id == character.id)
          c.copyWith(voiceId: voice.id)
        else if (c.voiceId == voice.id)
          Character(id: c.id, name: c.name, isNarrator: c.isNarrator)
        else
          c,
    ];
    await ref
        .read(libraryProvider.notifier)
        .save(play.copyWith(cast: updatedCast));
    dlog('cast.assign', '${character.id} → ${voice.id} saved');
  }

  Future<void> _openCreateVoice(BuildContext context) async {
    final created = await showCreateVoiceSheet(context: context);
    if (created != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Voz «${created.name}» creada.')),
      );
    }
  }
}

/// The entry at the top of the Personajes list: clone a new voice.
class _CreateVoiceTile extends StatelessWidget {
  const _CreateVoiceTile({required this.count, required this.onTap});

  final int count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.card),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.gilt.withValues(alpha: 0.5)),
        ),
        child: Row(
          children: [
            const Icon(Icons.record_voice_over_rounded, color: AppColors.gilt),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Crear una voz',
                    style: AppTypography.labelLarge.copyWith(
                      color: AppColors.parchment,
                    ),
                  ),
                  Text(
                    count == 0
                        ? 'Graba o importa un clip y dale un nombre.'
                        : '$count voz(ces) tuya(s) · graba o importa otra.',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
          ],
        ),
      ),
    );
  }
}

class _CharacterTile extends ConsumerWidget {
  const _CharacterTile({
    required this.index,
    required this.character,
    required this.voices,
    required this.isMe,
    required this.expanded,
    required this.onToggle,
    required this.onSetMe,
    required this.onClearMe,
    required this.onPick,
  });

  final int index;
  final Character character;
  final List<VoiceOption> voices;

  /// Whether this is the actor's own chosen role.
  final bool isMe;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onSetMe;
  final VoidCallback onClearMe;
  final ValueChanged<VoiceOption> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = AppColors.castSwatchFor(index).outline;
    final current = voices.where((v) => v.id == character.voiceId).firstOrNull;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.stageInkRaised,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(AppRadius.card),
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                        border: Border.all(color: color.withValues(alpha: 0.65)),
                      ),
                      child: Text(
                        '${index + 1}',
                        style: AppTypography.metric.copyWith(
                          color: color,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            character.name,
                            style: AppTypography.characterName.copyWith(
                              color: color,
                            ),
                          ),
                          Text(
                            current == null
                                ? 'Sin voz asignada'
                                : voiceSubtitle(current.label, current.hint),
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // A person symbol marks the actor's own role; nothing is
                    // shown on the other characters. Set/clear from the row's
                    // expanded menu (below), not here.
                    if (isMe)
                      Padding(
                        padding: const EdgeInsets.only(right: 2),
                        child: Tooltip(
                          message: 'Tu personaje',
                          child: Icon(
                            Icons.person_rounded,
                            color: color,
                            size: 20,
                          ),
                        ),
                      ),
                    Icon(
                      expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      color: AppColors.muted,
                    ),
                  ],
                ),
              ),
            ),
            if (expanded)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Set this character as "Tu personaje" (or clear it).
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 4),
                      child: SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isMe ? color : AppColors.parchment,
                            side: BorderSide(
                              color: isMe
                                  ? color
                                  : AppColors.border.withValues(alpha: 0.6),
                            ),
                          ),
                          onPressed: tlog(
                            'cast.setMe.${character.id}',
                            isMe ? onClearMe : onSetMe,
                          ),
                          icon: Icon(
                            isMe
                                ? Icons.person_off_rounded
                                : Icons.person_rounded,
                            size: 18,
                          ),
                          label: Text(
                            isMe
                                ? 'Quitar como mi personaje'
                                : 'Elegir como mi personaje',
                          ),
                        ),
                      ),
                    ),
                    for (final (gender, label) in const [
                      ('f', 'Femeninas'),
                      ('m', 'Masculinas'),
                    ])
                      if (voices.any((v) => v.gender == gender)) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 8, bottom: 2),
                          child: Text(
                            label.toUpperCase(),
                            style: AppTypography.overline.copyWith(
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                        for (final voice in voices.where(
                          (v) => v.gender == gender,
                        ))
                          _VoiceRow(
                            voice: voice,
                            selected: current?.id == voice.id,
                            color: color,
                            onPick: () => onPick(voice),
                          ),
                      ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _VoiceRow extends ConsumerWidget {
  const _VoiceRow({
    required this.voice,
    required this.selected,
    required this.color,
    required this.onPick,
  });

  final VoiceOption voice;
  final bool selected;
  final Color color;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final previewer = ref.watch(voicePreviewerProvider).value;
    if (previewer == null) return _row(context, null);
    return ListenableBuilder(
      listenable: previewer,
      builder: (context, _) => _row(context, previewer),
    );
  }

  Widget _row(BuildContext context, VoicePreviewer? previewer) {
    final playing = previewer?.playingVoiceId == voice.id;
    final preparing = previewer?.preparingVoiceId == voice.id && !playing;

    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.sm),
      onTap: tlog('cast.pick.${voice.id}', onPick),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(
            color: selected ? color : Colors.transparent,
            width: 1.2,
          ),
        ),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 40,
              child: IconButton(
                tooltip: 'Escuchar ${voice.label}',
                padding: EdgeInsets.zero,
                onPressed: previewer == null
                    ? null
                    : tlog(
                        playing
                            ? 'cast.preview.stop.${voice.id}'
                            : 'cast.preview.play.${voice.id}',
                        () async {
                          if (playing) {
                            await previewer.stop();
                          } else {
                            await previewer.play(voice);
                          }
                        },
                      ),
                icon: preparing
                    ? AppSpinner(size: 18, strokeWidth: 2, color: color)
                    : playing
                    ? Icon(Icons.graphic_eq_rounded, color: color)
                    : Icon(
                        Icons.play_arrow_rounded,
                        color: selected ? color : AppColors.parchmentMuted,
                      ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                voiceSubtitle(voice.label, voice.hint),
                style: AppTypography.bodyMedium.copyWith(
                  color: selected ? color : AppColors.parchment,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            if (selected)
              Icon(Icons.check_rounded, size: 20, color: color)
            else
              Icon(
                Icons.radio_button_unchecked_rounded,
                size: 20,
                color: AppColors.muted.withValues(alpha: 0.5),
              ),
          ],
        ),
      ),
    );
  }
}

/// A voice's display subtitle: "Label · hint" when the pack has a truthful
/// hint, or just "Label" otherwise (hints are never fabricated).
String voiceSubtitle(String label, String? hint) =>
    hint == null || hint.isEmpty ? label : '$label · $hint';
