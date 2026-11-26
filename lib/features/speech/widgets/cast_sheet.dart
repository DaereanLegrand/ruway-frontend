import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../../shared/ornaments/theatre_ornaments.dart';
import '../../library/widgets/voice_profiles.dart';
import '../../models/model_manifest.dart';
import '../../models/providers/models_provider.dart';
import '../../script/domain/script_model.dart';
import '../../script/providers/library_provider.dart';
import '../voice_previewer.dart';

/// One sheet, one screen: the cast editor is a modal, not a route.
///
/// Only two things are configurable per character, as asked: gender and voice.
class CastSheet extends ConsumerStatefulWidget {
  const CastSheet({super.key, required this.play});

  final Play play;

  @override
  ConsumerState<CastSheet> createState() => _CastSheetState();
}

class _CastSheetState extends ConsumerState<CastSheet> {
  String _gender = 'f';
  String? _playing;

  @override
  Widget build(BuildContext context) {
    final manifest = ref.watch(modelManifestProvider).value;
    final pack = manifest?.byKind(ModelKind.tts);
    final installed =
        ref.watch(installedPacksProvider).value ?? const <String>{};
    final voicesInstalled = pack != null && installed.contains(pack.id);
    final allVoices = pack?.voices ?? const <VoiceOption>[];
    final voices = allVoices.where((v) => v.gender == _gender).toList();
    final play = widget.play;
    final assignments = assignVoices(play, pack);
    final genderInUse = <String, int>{};
    for (final v in allVoices) {
      for (final c in play.speakingCast) {
        final assigned = assignments[c.id];
        if (assigned?.voiceId == v.id) {
          genderInUse[v.gender] = (genderInUse[v.gender] ?? 0) + 1;
        }
      }
    }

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
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: [
                Text('Reparto', style: AppTypography.displaySmall),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Listo'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (!voicesInstalled)
              TicketStubCard(
                accent: AppColors.warning,
                child: Text(
                  'Descarga las voces para elegir quién suena como quién. Los '
                  'colores del reparto se conservan.',
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.warning,
                  ),
                ),
              )
            else ...[
              // Gender is a filter over the voice pool, not a character property:
              // the model has no notion of gender, only named timbres.
              Text(
                'VOCES',
                style: AppTypography.overline.copyWith(color: AppColors.muted),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (value, label) in const [
                    ('f', 'Femeninas'),
                    ('m', 'Masculinas'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _gender == value,
                      selectedColor: AppColors.gilt,
                      labelStyle: TextStyle(
                        fontFamily: AppTypography.inter,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _gender == value
                            ? AppColors.stageInk
                            : AppColors.parchment,
                      ),
                      onSelected: (_) => setState(() => _gender = value),
                    ),
                ],
              ),
              if (genderInUse[_gender] != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${genderInUse[_gender]} en uso',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.muted,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              for (final voice in voices)
                _VoiceRow(
                  voice: voice,
                  busy: _playing == voice.id,
                  onPreview: () => _preview(voice),
                ),
              const SizedBox(height: 18),
              const Center(child: PlaybillDivider()),
              const SizedBox(height: 14),
            ],
            const SizedBox(height: 8),
            Text(
              'ASIGNACIÓN',
              style: AppTypography.overline.copyWith(color: AppColors.muted),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < play.speakingCast.length; i++)
              _CharacterRow(
                index: i,
                character: play.speakingCast[i],
                assignment: assignments[play.speakingCast[i].id],
                voices: allVoices,
                enabled: voicesInstalled,
                onPick: (voice) => _assign(play, play.speakingCast[i], voice),
                onGender: (gender) =>
                    _assignGender(play, play.speakingCast[i], gender),
              ),
          ],
        );
      },
    );
  }

  Future<void> _preview(VoiceOption voice) async {
    setState(() => _playing = voice.id);
    try {
      final previewer = await ref.read(voicePreviewerProvider.future);
      if (previewer == null) return;
      if (!await previewer.ensureLoaded()) return;
      await previewer.preview(sid: voice.sid, speed: voiceSpeedFor('preview'));
    } finally {
      if (mounted) setState(() => _playing = null);
    }
  }

  Future<void> _assignGender(
    Play play,
    Character character,
    String? gender,
  ) async {
    final updatedCast = [
      for (final c in play.cast)
        if (c.id == character.id)
          Character(
            id: c.id,
            name: c.name,
            voiceId: c.voiceId,
            isNarrator: c.isNarrator,
            gender: gender,
          )
        else
          c,
    ];
    await ref
        .read(libraryProvider.notifier)
        .save(play.copyWith(cast: updatedCast));
    if (mounted) setState(() {});
  }

  Future<void> _assign(
    Play play,
    Character character,
    VoiceOption voice,
  ) async {
    // Clear the voice from any other character that already had it, so the cast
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
    if (mounted) setState(() {});
  }
}

class _VoiceRow extends StatelessWidget {
  const _VoiceRow({
    required this.voice,
    required this.busy,
    required this.onPreview,
  });

  final VoiceOption voice;
  final bool busy;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Escuchar ${voice.label}',
            onPressed: busy ? null : onPreview,
            icon: Icon(
              busy
                  ? Icons.graphic_eq_rounded
                  : Icons.play_circle_outline_rounded,
              color: AppColors.gilt,
            ),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              '${voice.label} · ${voice.hint}',
              style: AppTypography.bodyMedium.copyWith(
                color: AppColors.parchment,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CharacterRow extends StatelessWidget {
  const _CharacterRow({
    required this.index,
    required this.character,
    required this.assignment,
    required this.voices,
    required this.enabled,
    required this.onPick,
    required this.onGender,
  });

  final int index;
  final Character character;
  final VoiceAssignment? assignment;
  final List<VoiceOption> voices;
  final bool enabled;
  final ValueChanged<VoiceOption> onPick;
  final ValueChanged<String?> onGender;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.castPastels[index % AppColors.castPastels.length];
    final current =
        voices.where((v) => v.id == character.voiceId).firstOrNull ??
        voices.where((v) => v.id == assignment?.voiceId).firstOrNull;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.stageInkRaised,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 2,
            ),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            iconColor: AppColors.muted,
            collapsedIconColor: AppColors.muted,
            leading: Container(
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
            title: Text(
              character.name,
              style: AppTypography.characterName.copyWith(color: color),
            ),
            subtitle: Text(
              current == null
                  ? 'Sin voz asignada'
                  : '${current.label} · ${current.hint}',
              style: AppTypography.bodySmall.copyWith(color: AppColors.muted),
            ),
            children: [
              // Gender is a character property (it drives default casting),
              // so it lives with the character, not only as a filter above.
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 6),
                child: Wrap(
                  spacing: 6,
                  children: [
                    for (final (value, label) in const [
                      ('f', 'Femenina'),
                      ('m', 'Masculina'),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: character.gender == value,
                        visualDensity: VisualDensity.compact,
                        selectedColor: color,
                        labelStyle: TextStyle(
                          fontFamily: AppTypography.inter,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: character.gender == value
                              ? AppColors.stageInk
                              : AppColors.parchment,
                        ),
                        onSelected: enabled ? (_) => onGender(value) : null,
                      ),
                    if (character.gender != null)
                      ActionChip(
                        label: const Text('Quitar'),
                        visualDensity: VisualDensity.compact,
                        labelStyle: TextStyle(
                          fontFamily: AppTypography.inter,
                          fontSize: 11,
                          color: AppColors.muted,
                        ),
                        onPressed: enabled ? () => onGender(null) : null,
                      ),
                  ],
                ),
              ),
              if (!enabled)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    'Sin voces descargadas.',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.warning,
                    ),
                  ),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final voice in voices)
                      ChoiceChip(
                        label: Text(voice.label),
                        selected: current?.id == voice.id,
                        selectedColor: color,
                        labelStyle: TextStyle(
                          fontFamily: AppTypography.inter,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: current?.id == voice.id
                              ? AppColors.stageInk
                              : AppColors.parchment,
                        ),
                        onSelected: (_) => onPick(voice),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
