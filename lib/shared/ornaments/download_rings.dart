import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/debug/log.dart';
import '../../core/design_tokens/app_colors.dart';
import '../../core/design_tokens/app_typography.dart';
import '../../features/models/model_downloader.dart';
import '../../features/models/model_manifest.dart';
import '../../features/models/providers/models_provider.dart';
import '../widgets/app_spinner.dart';

/// The model download button: one ring that fills as the voice model downloads
/// and then disappears for good once it is installed.
///
/// There is exactly one pack, so there is exactly one ring. Before a download
/// starts the ring is empty; while it runs it fills; when the pack is installed
/// the whole widget renders nothing.
class ModelDownloadButton extends ConsumerWidget {
  const ModelDownloadButton({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manifest = ref.watch(modelManifestProvider).value;
    final installed =
        ref.watch(installedPacksProvider).value ?? const <String>{};
    final download = ref.watch(downloadControllerProvider);

    final pack = manifest?.byKind(ModelKind.tts);
    if (pack == null) return const SizedBox.shrink();
    if (installed.contains(pack.id)) return const SizedBox.shrink();

    final live = download.packs[pack.id];
    final progress = live == null
        ? 0.0
        : (live.finished ? 1.0 : live.fraction.clamp(0.0, 1.0));

    dlog('ring', 'build progress=${(progress * 100).round()}% active=${download.isRunning}');
    return Semantics(
      button: true,
      label: 'Descargar las voces: ${(progress * 100).round()} por ciento',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          dlog('ring', 'TAP (download running=${download.isRunning})');
          showDownloadSheet(context);
        },
        child: SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: _RingPainter(progress: progress, active: download.isRunning),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.progress, required this.active});

  final double progress;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - 3;

    // A clearly visible track, so the control always reads as a ring and not a
    // lone dot even at 0 % progress on the dark stage.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = AppColors.border.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi * 2 * progress.clamp(0.0, 1.0),
      false,
      Paint()
        ..color = AppColors.gilt
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    // The download glyph sits in the middle in every state, so the button is
    // recognisable as "download" whether idle or running.
    final icon = Icons.download_rounded;
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: 16,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: active ? AppColors.gilt : AppColors.parchmentMuted,
        ),
      ),
    )..layout();
    painter.paint(
      canvas,
      center - Offset(painter.width / 2, painter.height / 2),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.active != active;
}

/// The sheet behind the ring: the voice model, one bar, one action.
Future<void> showDownloadSheet(BuildContext context) {
  dlog('sheet', 'showDownloadSheet requested');
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const DownloadSheet(),
  );
}

class DownloadSheet extends ConsumerStatefulWidget {
  const DownloadSheet({super.key});

  @override
  ConsumerState<DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends ConsumerState<DownloadSheet> {
  @override
  Widget build(BuildContext context) {
    final manifest = ref.watch(modelManifestProvider).value;
    final installed =
        ref.watch(installedPacksProvider).value ?? const <String>{};
    final download = ref.watch(downloadControllerProvider);
    dlog('sheet', 'build phase=${download.phase} installed=$installed');

    if (manifest == null) {
      return const SizedBox(
        height: 120,
        child: AppLoading(),
      );
    }

    final packs = manifest.packs;
    final allDone = packs.every((p) => installed.contains(p.id));

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Modelos de voz',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text(
              'Todo se ejecuta en tu dispositivo. Nada de tu voz ni de tus '
              'guiones sale de aquí.',
              style: AppTypography.bodyMedium.copyWith(color: AppColors.muted),
            ),
            const SizedBox(height: 18),
            for (var i = 0; i < packs.length; i++) ...[
              _ModelBar(
                pack: packs[i],
                progress: _progressOf(packs[i], installed, download),
                live: download.packs[packs[i].id],
                installed: installed.contains(packs[i].id),
              ),
              if (i != packs.length - 1) const SizedBox(height: 16),
            ],
            const SizedBox(height: 18),
            if (download.isRunning)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: tlog('downloadSheet.cancel', () {
                        ref
                            .read(downloadControllerProvider.notifier)
                            .cancel();
                      }),
                      child: const Text('Cancelar'),
                    ),
                  ),
                ],
              )
            else if (!allDone)
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: tlog('downloadSheet.download', () async {
                    final ok = await ref
                        .read(downloadControllerProvider.notifier)
                        .downloadAll();
                    if (context.mounted && ok) Navigator.of(context).pop();
                  }),
                  child: const Text('Descargar'),
                ),
              )
            else
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: tlog(
                    'downloadSheet.done',
                    () => Navigator.of(context).pop(),
                  ),
                  child: const Text('Listo'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static double _progressOf(
    ModelPack pack,
    Set<String> installed,
    DownloadState download,
  ) {
    if (installed.contains(pack.id)) return 1;
    final live = download.packs[pack.id];
    if (live == null) return 0;
    if (live.finished) return 1;
    return live.fraction.clamp(0.0, 1.0);
  }
}

class _ModelBar extends StatelessWidget {
  const _ModelBar({
    required this.pack,
    required this.progress,
    required this.live,
    required this.installed,
  });

  final ModelPack pack;

  /// 0…1 for this model only.
  final double progress;

  final PackProgress? live;
  final bool installed;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.record_voice_over_rounded,
              size: 18,
              color: installed ? AppColors.success : AppColors.gilt,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                pack.title,
                style: AppTypography.labelLarge.copyWith(
                  color: AppColors.parchment,
                ),
              ),
            ),
            Text(
              installed ? 'Listo' : '${(progress * 100).round()} %',
              style: AppTypography.metric.copyWith(
                color: installed ? AppColors.success : AppColors.parchmentMuted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            color: installed ? AppColors.success : AppColors.gilt,
            backgroundColor: AppColors.stageInkAlt,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          installed ? '${formatBytes(pack.bytes)} · ${pack.subtitle}' : _status(),
          style: AppTypography.bodySmall.copyWith(color: AppColors.muted),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  String _status() {
    if (live == null) {
      return '${formatBytes(pack.bytes)} · ${pack.subtitle}';
    }
    final received = formatBytes(live!.receivedBytes);
    final total = formatBytes(pack.bytes);
    final speed = live!.bytesPerSecond > 0
        ? ' · ${formatBytes(live!.bytesPerSecond.round())}/s'
        : '';
    final eta = live!.eta != null ? ' · faltan ${formatEta(live!.eta)}' : '';
    return '$received de $total$speed$eta';
  }
}
