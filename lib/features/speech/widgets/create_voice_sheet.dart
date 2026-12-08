import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/debug/log.dart';
import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../../shared/widgets/app_spinner.dart';
import '../domain/custom_voice.dart';
import '../providers/voice_providers.dart';
import '../voice_cloner.dart';
import '../wav_writer.dart';

/// Create a named voice by recording a clip or importing an audio file.
///
/// The engine clones from a short reference, so "creating a voice" is capturing
/// that reference: the clip is normalised to 24 kHz mono WAV and stored under
/// ApplicationSupport/voices, then offered in the Personajes list like any
/// bundled preset. Returns the created voice, or null if cancelled.
Future<CustomVoice?> showCreateVoiceSheet({
  required BuildContext context,
}) {
  return showModalBottomSheet<CustomVoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _CreateVoiceSheet(),
  );
}

class _CreateVoiceSheet extends ConsumerStatefulWidget {
  const _CreateVoiceSheet();

  @override
  ConsumerState<_CreateVoiceSheet> createState() => _CreateVoiceSheetState();
}

class _CreateVoiceSheetState extends ConsumerState<_CreateVoiceSheet> {
  final _name = TextEditingController();
  final _player = AudioPlayer();
  String _gender = 'f';
  Uint8List? _clip;
  String? _previewPath;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _run(Future<Uint8List?> Function(VoiceCloner) action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final cloner = ref.read(voiceClonerProvider);
      final bytes = await action(cloner);
      if (bytes == null) return;
      // Persist the clip so the preview can play it before saving.
      final path = '${(await getTemporaryDirectory()).path}/ruway_clip.wav';
      await File(path).writeAsBytes(bytes, flush: true);
      _clip = bytes;
      _previewPath = path;
    } on VoiceClipException catch (e) {
      setState(() => _error = e.message);
    } on Object catch (e, stack) {
      dlog('voice.create', 'failed: $e\n$stack');
      setState(() => _error = 'No se pudo preparar el audio.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _preview() async {
    final path = _previewPath;
    if (path == null) return;
    try {
      await _player.stop();
      await _player.setFilePath(path);
      await _player.play();
    } on Object {
      // Preview is best-effort.
    }
  }

  Future<void> _save() async {
    final bytes = _clip;
    final name = _name.text.trim();
    if (bytes == null) {
      setState(() => _error = 'Graba o importa un clip primero.');
      return;
    }
    if (name.isEmpty) {
      setState(() => _error = 'Ponle un nombre a la voz.');
      return;
    }
    setState(() => _busy = true);
    try {
      final durationMs = _durationMs(bytes);
      final voice = await ref
          .read(customVoicesProvider.notifier)
          .add(
            name: name,
            gender: _gender,
            wavBytes: bytes,
            durationMs: durationMs,
          );
      if (mounted) Navigator.of(context).pop(voice);
    } on Object catch (e, stack) {
      dlog('voice.create', 'save failed: $e\n$stack');
      setState(() {
        _error = 'No se pudo guardar la voz.';
        _busy = false;
      });
    }
  }

  int _durationMs(Uint8List wav) {
    final decoded = WavWriter.decode(wav);
    return (decoded.samples.length / decoded.sampleRate * 1000).round();
  }

  @override
  Widget build(BuildContext context) {
    final seconds = _clip == null ? 0.0 : _durationMs(_clip!) / 1000.0;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          18 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Crear una voz', style: AppTypography.displaySmall),
            const SizedBox(height: 4),
            Text(
              'Graba o importa unos segundos de una voz. Ruway la clonará en '
              'tu dispositivo; el audio nunca sale del teléfono.',
              style: AppTypography.bodyMedium.copyWith(color: AppColors.muted),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'Nombre de la voz'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Text(
                  'GÉNERO',
                  style: AppTypography.overline.copyWith(color: AppColors.muted),
                ),
                const SizedBox(width: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'f', label: Text('Femenina')),
                    ButtonSegment(value: 'm', label: Text('Masculina')),
                  ],
                  selected: {_gender},
                  onSelectionChanged: (sel) {
                    dlog('voice.create.gender', sel.join());
                    setState(() => _gender = sel.first);
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : tlog('voice.create.import', () {
                            _run((c) => c.importFromFile());
                          }),
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                    label: const Text('Importar'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : tlog('voice.create.record', () {
                            _run((c) => c.record());
                          }),
                    icon: const Icon(Icons.mic_rounded, size: 18),
                    label: const Text('Grabar'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_busy)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: AppLoading(label: 'Preparando el clip…')),
              )
            else if (_clip != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.stageInkRaised,
                  borderRadius: BorderRadius.circular(AppRadius.card),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      color: AppColors.success,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Clip listo · ${seconds.toStringAsFixed(1)} s',
                        style: AppTypography.bodyMedium.copyWith(
                          color: AppColors.parchment,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Escuchar',
                      onPressed: tlog('voice.create.preview', _preview),
                      icon: const Icon(Icons.play_arrow_rounded),
                      color: AppColors.gilt,
                    ),
                  ],
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: AppTypography.bodySmall.copyWith(color: AppColors.error),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : tlog('voice.create.save', _save),
                child: const Text('Guardar voz'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
