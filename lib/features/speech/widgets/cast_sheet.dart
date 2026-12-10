import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/debug/log.dart';
import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../../shared/widgets/app_spinner.dart';
import '../../library/widgets/voice_profiles.dart';
import '../../models/model_manifest.dart';
import '../../script/domain/script_model.dart';
import '../../script/providers/library_provider.dart';
import '../domain/custom_voice.dart';
import '../play_warmer.dart';
import '../providers/voice_providers.dart';
import '../voice_previewer.dart';
import 'create_voice_sheet.dart';

/// The play's cast, as one list and one list only.
///
/// Every speaking character of the whole play appears once. Tapping a character
/// expands its voices, split into feminine and masculine; tapping a voice picks
/// it for that character and saves it with the play. The play button auditions
/// the voice, the check marks the chosen one.
Future<void> showCastSheet({
  required BuildContext context,
  required Play play,
}) {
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
  static const _narratorKey = '__narrator__';
  String? _expanded;

  @override
  Widget build(BuildContext context) {
    final play = ref.watch(playProvider(widget.playId)).value;
    final voices = ref.watch(voiceLibraryProvider);
    final custom =
        ref.watch(customVoicesProvider).value ?? const <CustomVoice>[];
    final assigned = play == null ? null : assignVoices(play, voices);
    final orderedCast = play == null
        ? const <Character>[]
        : [
            if (play.myRoleId != null)
              ...play.speakingCast.where((c) => c.id == play.myRoleId),
            ...play.speakingCast.where((c) => c.id != play.myRoleId),
          ];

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
                onTap: tlog(
                  'cast.createVoice',
                  () => _openCreateVoice(context),
                ),
              ),
              const SizedBox(height: 12),
              _NarratorTile(
                voices: voices,
                currentVoiceId: assigned?['narrator']?.voiceId,
                expanded: _expanded == _narratorKey,
                onToggle: tlog('cast.toggle.narrator', () {
                  setState(() {
                    _expanded = _expanded == _narratorKey ? null : _narratorKey;
                  });
                })!,
                onPick: (voice) {
                  dlog('cast.onPick', 'narrator → ${voice.id}');
                  _assignNarrator(play, voice);
                },
              ),
              const SizedBox(height: 8),
              for (final character in orderedCast)
                _CharacterTile(
                  index: play.speakingCast.indexOf(character),
                  character: character,
                  voices: voices,
                  currentVoiceId: assigned?[character.id]?.voiceId,
                  isMe: play.myRoleId == character.id,
                  expanded: _expanded == character.id,
                  onToggle: tlog('cast.toggle.${character.id}', () {
                    setState(() {
                      _expanded = _expanded == character.id
                          ? null
                          : character.id;
                    });
                  })!,
                  onSetMe: () {
                    dlog('cast.setMe', character.id);
                    _setMe(play, character.id);
                  },
                  onClearMe: () {
                    dlog('cast.clearMe', character.id);
                    _clearMe(play);
                  },
                  onPick: (voice) {
                    dlog('cast.onPick', '${character.id} → ${voice.id}');
                    _assign(play, character, voice);
                  },
                ),
            ],
          ],
        );
      },
    );
  }

  Future<void> _assignNarrator(Play play, VoiceOption voice) async {
    final updated = play.withNarratorVoice(voice.id);
    await ref.read(libraryProvider.notifier).save(updated);
    dlog('cast.assign', 'narrator → ${voice.id} saved');
    unawaited(ref.read(playWarmerProvider).warm(updated));
  }

  Future<void> _setMe(Play play, String characterId) async {
    await ref.read(libraryProvider.notifier).setMyRole(play.id, characterId);
    dlog('cast.setMe', 'saved $characterId');
    // My line is no longer spoken; re-render the set with the new mode.
    unawaited(ref.read(playWarmerProvider).warm(play.withMyRole(characterId)));
  }

  Future<void> _clearMe(Play play) async {
    await ref.read(libraryProvider.notifier).setMyRole(play.id, null);
    dlog('cast.clearMe', 'cleared');
    unawaited(ref.read(playWarmerProvider).warm(play.withMyRole(null)));
  }

  Future<void> _assign(
    Play play,
    Character character,
    VoiceOption voice,
  ) async {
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
    final updated = play.copyWith(cast: updatedCast);
    await ref.read(libraryProvider.notifier).save(updated);
    dlog('cast.assign', '${character.id} → ${voice.id} saved');
    // A voice change invalidates that character's cached lines; re-render the
    // play in the background so the new timbre is ready before rehearsal.
    unawaited(ref.read(playWarmerProvider).warm(updated));
  }

  Future<void> _openCreateVoice(BuildContext context) async {
    final created = await showCreateVoiceSheet(context: context);
    if (created != null && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Voz «${created.name}» creada.')));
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
    required this.currentVoiceId,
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

  /// The effective voice id (stored choice, or the deterministic auto
  /// assignment). Never null for a speaking character with a non-empty pool.
  final String? currentVoiceId;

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
    final current = voices.where((v) => v.id == currentVoiceId).firstOrNull;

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
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 12),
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
                    const SizedBox(height: 6),
                    _VoicePicker(
                      voices: voices,
                      current: current,
                      color: color,
                      onPick: onPick,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The narrator's voice. Stage directions are read by this voice, so it is
/// edited here alongside the characters.
class _NarratorTile extends StatelessWidget {
  const _NarratorTile({
    required this.voices,
    required this.currentVoiceId,
    required this.expanded,
    required this.onToggle,
    required this.onPick,
  });

  final List<VoiceOption> voices;
  final String? currentVoiceId;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<VoiceOption> onPick;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.gilt;
    final current = voices.where((v) => v.id == currentVoiceId).firstOrNull;
    return Container(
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
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                    child: Icon(
                      Icons.record_voice_over_rounded,
                      color: color,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Narrador',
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
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: _VoicePicker(
                voices: voices,
                current: current,
                color: color,
                onPick: onPick,
              ),
            ),
        ],
      ),
    );
  }
}

/// The voices as compact tags, one selected per character, plus ONE preview
/// button that auditions the selected voice. Replaces the old one-per-row list
/// (which was long and gave every voice its own play symbol).
class _VoicePicker extends ConsumerWidget {
  const _VoicePicker({
    required this.voices,
    required this.current,
    required this.color,
    required this.onPick,
  });

  final List<VoiceOption> voices;
  final VoiceOption? current;
  final Color color;
  final ValueChanged<VoiceOption> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final previewer = ref.watch(voicePreviewerProvider).value;
    if (previewer == null) return _picker(context, null);
    return ListenableBuilder(
      listenable: previewer,
      builder: (context, _) => _picker(context, previewer),
    );
  }

  Widget _picker(BuildContext context, VoicePreviewer? previewer) {
    final voice = current;
    final playing = voice != null && previewer?.playingVoiceId == voice.id;
    final preparing =
        voice != null && previewer?.preparingVoiceId == voice.id && !playing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SizedBox.square(
              dimension: 40,
              child: IconButton(
                tooltip: voice == null ? 'Elige una voz' : 'Escuchar',
                padding: EdgeInsets.zero,
                onPressed: (previewer == null || voice == null)
                    ? null
                    : tlog(
                        playing ? 'cast.preview.stop' : 'cast.preview.play',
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
                        color: voice == null ? AppColors.muted : color,
                      ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                voice == null ? 'Elige una voz' : 'Escuchar ${voice.label}',
                style: AppTypography.bodySmall.copyWith(color: AppColors.muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        for (final (gender, label) in const [
          ('f', 'Femeninas'),
          ('m', 'Masculinas'),
        ])
          if (voices.any((v) => v.gender == gender)) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Text(
                label.toUpperCase(),
                style: AppTypography.overline.copyWith(color: AppColors.muted),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final voice in voices.where((v) => v.gender == gender))
                  _VoiceChip(
                    voice: voice,
                    selected: current?.id == voice.id,
                    color: color,
                    onPick: () => onPick(voice),
                  ),
              ],
            ),
          ],
      ],
    );
  }
}

/// One voice as a tag: tapping it assigns that voice to the character.
class _VoiceChip extends StatelessWidget {
  const _VoiceChip({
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
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: tlog('cast.pick.${voice.id}', onPick),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.18) : AppColors.stageInk,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? color : AppColors.border.withValues(alpha: 0.6),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              Icon(Icons.check_rounded, size: 15, color: color),
              const SizedBox(width: 4),
            ],
            Text(
              voice.label,
              style: AppTypography.labelMedium.copyWith(
                color: selected ? color : AppColors.parchment,
              ),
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
