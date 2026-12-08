import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/debug/log.dart';
import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../script/domain/script_model.dart';
import '../../script/providers/export_providers.dart';
import '../../speech/providers/voice_providers.dart';

/// What the sheet was opened for: the whole play, or one act's scene.
class ExportTarget {
  const ExportTarget.play() : act = null, scene = null;
  const ExportTarget.scene({required this.act, required this.scene});

  final Act? act;
  final Scene? scene;

  bool get isScene => scene != null;
  String get label => isScene
      ? 'ACTO ${act!.number} · ESCENA ${scene!.number}'
      : 'toda la obra';
}

/// Opens the export sheet and, on a pick, generates the file and hands it to
/// the OS share sheet (the most automatic hand-off: Files, Mail, AirDrop, chat).
Future<void> showExportSheet({
  required BuildContext context,
  required Play play,
  ExportTarget target = const ExportTarget.play(),
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ExportSheet(play: play, target: target),
  );
}

class _ExportSheet extends ConsumerStatefulWidget {
  const _ExportSheet({required this.play, required this.target});

  final Play play;
  final ExportTarget target;

  @override
  ConsumerState<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends ConsumerState<_ExportSheet> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final voices = ref.watch(customVoicesProvider).value ?? const [];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Compartir ${widget.target.label}',
              style: AppTypography.displaySmall,
            ),
            const SizedBox(height: 4),
            Text(
              'Se abre el menú del sistema para guardar o enviar el archivo.',
              style: AppTypography.bodyMedium.copyWith(color: AppColors.muted),
            ),
            const SizedBox(height: 16),
            if (_busy)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              _ExportTile(
                icon: Icons.description_rounded,
                title: 'Guion legible (.txt)',
                subtitle: 'Para leer o volver a importar en Ruway.',
                onTap: tlog('export.text', () => _run(_exportText)),
              ),
              const SizedBox(height: 10),
              if (!widget.target.isScene)
                _ExportTile(
                  icon: Icons.data_object_rounded,
                  title: 'Proyecto Ruway (.ruway.json)',
                  subtitle: 'La obra completa con su reparto, voz a voz.',
                  onTap: tlog('export.json', () => _run(_exportJson)),
                ),
              if (!widget.target.isScene) const SizedBox(height: 10),
              if (voices.isNotEmpty && !widget.target.isScene)
                _ExportTile(
                  icon: Icons.record_voice_over_rounded,
                  title: 'Mis voces (.zip)',
                  subtitle: '${voices.length} voz(ces) clonada(s) + Clip WAV.',
                  onTap: tlog('export.voices', () => _run(_exportVoices)),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _run(Future<File?> Function() build) async {
    setState(() => _busy = true);
    File? file;
    try {
      file = await build();
      if (file == null || !mounted) return;
      final origin = _origin(context);
      await ref
          .read(shareServiceProvider)
          .shareFile(file, subject: widget.play.title, origin: origin);
    } on Object catch (e, stack) {
      dlog('export', 'failed: $e\n$stack');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo preparar el archivo.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        Navigator.of(context).maybePop();
      }
    }
  }

  Future<File?> _exportText() async {
    final exporter = ref.read(scriptExporterProvider);
    final target = widget.target;
    if (target.isScene) {
      return exporter.exportScene(widget.play, target.act!, target.scene!);
    }
    return exporter.exportText(widget.play);
  }

  Future<File?> _exportJson() async {
    return ref.read(scriptExporterProvider).exportProjectJson(widget.play);
  }

  Future<File?> _exportVoices() async {
    final voices = ref.read(customVoicesProvider).value ?? const [];
    return ref.read(scriptExporterProvider).exportVoices(voices.toList());
  }

  Rect? _origin(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }
}

class _ExportTile extends StatelessWidget {
  const _ExportTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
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
            Icon(icon, color: AppColors.gilt),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppTypography.labelLarge),
                  Text(
                    subtitle,
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.ios_share_rounded, color: AppColors.muted),
          ],
        ),
      ),
    );
  }
}
