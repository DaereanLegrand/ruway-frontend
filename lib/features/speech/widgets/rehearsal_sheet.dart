import 'package:flutter/material.dart';

import '../../../core/debug/log.dart';
import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../script/domain/rehearsal_settings.dart';
import '../../script/domain/script_model.dart';

/// What the sheet returns: the effective settings and the actor's role.
class RehearsalSheetResult {
  const RehearsalSheetResult({required this.settings, required this.myRoleId});

  final RehearsalSettings settings;
  final String? myRoleId;
}

/// The cog sheet — the only configuration surface in the app.
///
/// Presets are shortcuts over the *same* settings the switches below edit, so
/// the two can never disagree: choosing a preset rewrites every axis it owns
/// and the radios/switches re-read from the same object.
Future<RehearsalSheetResult?> showRehearsalSheet({
  required BuildContext context,
  required Play play,
  required RehearsalSettings settings,
  required String? myRoleId,
}) {
  return showModalBottomSheet<RehearsalSheetResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) =>
        _RehearsalSheet(play: play, initial: settings, initialRole: myRoleId),
  );
}

class _RehearsalSheet extends StatefulWidget {
  const _RehearsalSheet({
    required this.play,
    required this.initial,
    required this.initialRole,
  });

  final Play play;
  final RehearsalSettings initial;
  final String? initialRole;

  @override
  State<_RehearsalSheet> createState() => _RehearsalSheetState();
}

class _RehearsalSheetState extends State<_RehearsalSheet> {
  late RehearsalSettings _settings = widget.initial;
  late String? _roleId = widget.initialRole;

  void _done() => Navigator.of(
    context,
  ).pop(RehearsalSheetResult(settings: _settings, myRoleId: _roleId));

  @override
  Widget build(BuildContext context) {
    final play = widget.play;
    final cast = play.speakingCast;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.86,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (context, scroll) {
        return SafeArea(
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: [
              // Wraps instead of overflowing at large text sizes.
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text('Cómo ensayar', style: AppTypography.displaySmall),
                  TextButton(
                    onPressed: tlog('rehearsal.done', _done),
                    child: const Text('Listo'),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              // ── Role ───────────────────────────────────────────────────────
              Text(
                'TU PAPEL',
                style: AppTypography.overline.copyWith(color: AppColors.muted),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < cast.length; i++)
                    // No explicit label: the chip already renders the name, and
                    // a label here would announce it twice.
                    Semantics(
                      button: true,
                      selected: _roleId == cast[i].id,
                      child: ChoiceChip(
                        label: Text(cast[i].name),
                        selected: _roleId == cast[i].id,
                        selectedColor: AppColors
                            .castPastels[i % AppColors.castPastels.length],
                        labelStyle: TextStyle(
                          fontFamily: AppTypography.inter,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _roleId == cast[i].id
                              ? AppColors.stageInk
                              : AppColors.parchment,
                        ),
                        onSelected: tlogValue<bool>(
                          'rehearsal.role.${cast[i].id}',
                          (_) => setState(() => _roleId = cast[i].id),
                        ),
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 22),

              // ── Presets ─────────────────────────────────────────────────────
              Text(
                'MODOS',
                style: AppTypography.overline.copyWith(color: AppColors.muted),
              ),
              const SizedBox(height: 8),
              for (final preset in RehearsalPreset.all) ...[
                _PresetTile(
                  preset: preset,
                  selected: _isPreset(preset),
                  onTap: tlog('rehearsal.preset.${preset.title}', () {
                    dlog('rehearsal.preset', preset.title);
                    setState(() {
                      // The preset owns these three axes; speed and the display
                      // switches are the user's and must survive the tap.
                      _settings = _settings.copyWith(
                        myTurn: preset.settings.myTurn,
                        text: preset.settings.text,
                      );
                    });
                  })!,
                ),
                const SizedBox(height: 8),
              ],

              const SizedBox(height: 14),

              // ── What the app does on my lines ───────────────────────────────
              Text(
                'EN MIS LÍNEAS',
                style: AppTypography.overline.copyWith(color: AppColors.muted),
              ),
              const SizedBox(height: 4),
              RadioGroup<MyTurn>(
                groupValue: _settings.myTurn,
                onChanged: (value) => setState(() {
                  if (value != null) {
                    _settings = _settings.copyWith(myTurn: value);
                  }
                }),
                child: Column(
                  children: [
                    for (final (value, label, hint) in const [
                      (
                        MyTurn.spoken,
                        'El app también las lee',
                        'Solo escuchar: útil para repasar oyendo.',
                      ),
                      (
                        MyTurn.hold,
                        'El app se calla y espero mi turno',
                        'Tú dices la línea. Después pulsas «Terminé».',
                      ),
                    ])
                      RadioListTile<MyTurn>(
                        value: value,
                        contentPadding: EdgeInsets.zero,
                        activeColor: AppColors.gilt,
                        dense: true,
                        title: Text(label, style: AppTypography.bodyMedium),
                        subtitle: Text(
                          hint,
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.muted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(height: 10),

              // ── What the script shows ───────────────────────────────────────
              Text(
                'EN EL TEXTO',
                style: AppTypography.overline.copyWith(color: AppColors.muted),
              ),
              const SizedBox(height: 4),
              RadioGroup<TextVisibility>(
                groupValue: _settings.text,
                onChanged: (value) => setState(() {
                  if (value != null) {
                    _settings = _settings.copyWith(text: value);
                  }
                }),
                child: Column(
                  children: [
                    for (final (value, label) in const [
                      (TextVisibility.all, 'Ver todas las líneas'),
                      (TextVisibility.exceptMine, 'Ver todas menos las mías'),
                      (
                        TextVisibility.none,
                        'Solo la entrada: quién habla y las primeras palabras',
                      ),
                    ])
                      RadioListTile<TextVisibility>(
                        value: value,
                        contentPadding: EdgeInsets.zero,
                        activeColor: AppColors.gilt,
                        dense: true,
                        title: Text(label, style: AppTypography.bodyMedium),
                      ),
                  ],
                ),
              ),

              SwitchListTile(
                value: _settings.showSpeakers,
                onChanged: (on) => setState(
                  () => _settings = _settings.copyWith(showSpeakers: on),
                ),
                contentPadding: EdgeInsets.zero,
                activeThumbColor: AppColors.gilt,
                title: Text(
                  'Mostrar quién habla',
                  style: AppTypography.bodyMedium,
                ),
              ),
              SwitchListTile(
                value: _settings.showDirections,
                onChanged: (on) => setState(
                  () => _settings = _settings.copyWith(showDirections: on),
                ),
                contentPadding: EdgeInsets.zero,
                activeThumbColor: AppColors.gilt,
                title: Text('Acotaciones', style: AppTypography.bodyMedium),
              ),

              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text('Velocidad', style: AppTypography.bodyMedium),
                  ),
                  Text(
                    _settings.speed == null
                        ? '${play.speed.toStringAsFixed(2)}× (guion)'
                        : '${_settings.speed!.toStringAsFixed(2)}×',
                    style: AppTypography.metric.copyWith(color: AppColors.gilt),
                  ),
                ],
              ),
              Slider(
                // The documented range must contain any script speed, or the
                // slider cannot represent the play it is configuring.
                value: (_settings.speed ?? play.speed).clamp(0.6, 1.6),
                min: 0.6,
                max: 1.6,
                divisions: 20,
                onChanged: tlogValue<double>(
                  'rehearsal.speed',
                  (v) => setState(
                    () => _settings = _settings.copyWith(speed: v),
                  ),
                ),
              ),
              if (_settings.speed != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: tlog('rehearsal.clearSpeed', () {
                      setState(
                        () => _settings = _settings.copyWith(clearSpeed: true),
                      );
                    }),
                    child: Text(
                      'Usar la velocidad del guion '
                      '(${play.speed.toStringAsFixed(2)}×)',
                      style: AppTypography.bodySmall,
                    ),
                  ),
                ),

              const SizedBox(height: 16),
              Text(
                'Mantén pulsada una línea para darle risa, respiración o suspiro, '
                'y para cambiar solo esa línea de velocidad.',
                style: AppTypography.bodySmall.copyWith(color: AppColors.muted),
              ),
            ],
          ),
        );
      },
    );
  }

  /// A preset is "selected" when the two axes it owns match. It never claims
  /// to describe the display switches, so it cannot disagree with them.
  bool _isPreset(RehearsalPreset preset) {
    return preset.settings.myTurn == _settings.myTurn &&
        preset.settings.text == _settings.text;
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final RehearsalPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // A real button to VoiceOver/automation, with its selected state exposed.
    // The tile's own Text children are the label; adding one here would say
    // the title twice. Only the role and selected state are added.
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.card),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.card),
            color: selected
                ? AppColors.gilt.withValues(alpha: 0.18)
                : AppColors.stageInkAlt,
            border: Border.all(
              color: selected ? AppColors.gilt : AppColors.border,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 18,
                color: selected ? AppColors.gilt : AppColors.muted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(preset.title, style: AppTypography.labelLarge),
                    const SizedBox(height: 2),
                    Text(
                      preset.description,
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.parchmentMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
