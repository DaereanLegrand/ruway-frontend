import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design_tokens/app_colors.dart';
import '../../core/design_tokens/app_typography.dart';
import '../../features/models/model_downloader.dart';
import '../../features/models/model_manifest.dart';
import '../../features/models/providers/models_provider.dart';

/// Width a screen must keep free at the top-right so [DownloadRings] never
/// sits on top of a control.
const double kDownloadRingsGutter = 56;

/// Two models, two rings. Nothing else.
///
/// The outer ring is the voice pack, the inner ring the recognition pack. Each
/// ring fills once, from 0 to 1, and then stays full — there is no aggregate
/// ring, no per-file ring, and no ring that restarts when the next pack begins.
class DownloadRings extends ConsumerWidget {
  const DownloadRings({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sheetOpen = ref.watch(modalSheetOpenProvider);
    final manifest = ref.watch(modelManifestProvider).value;
    final installed =
        ref.watch(installedPacksProvider).value ?? const <String>{};
    final download = ref.watch(downloadControllerProvider);

    if (manifest == null) return const SizedBox.shrink();

    final tts = manifest.byKind(ModelKind.tts);
    final asr = manifest.byKind(ModelKind.asr);
    if (tts == null || asr == null) return const SizedBox.shrink();

    final ttsProgress = _progressOf(tts, installed, download);
    final asrProgress = _progressOf(asr, installed, download);
    final allDone = ttsProgress >= 1 && asrProgress >= 1;

    return ValueListenableBuilder<bool>(
      valueListenable: sheetOpen,
      builder: (context, open, _) {
        if (open) return const SizedBox.shrink();
        // Nothing to report once both packs are installed: no idle dot.
        if (allDone) return const SizedBox.shrink();
        return Semantics(
          button: true,
          label:
              'Modelos: voz ${(ttsProgress * 100).round()} por ciento, '
              'reconocimiento ${(asrProgress * 100).round()} por ciento',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => showDownloadSheet(context),
            child: SizedBox(
              width: size,
              height: size,
              child: CustomPaint(
                painter: _TwoRingsPainter(
                  outer: ttsProgress,
                  inner: asrProgress,
                  active: download.isRunning,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// One number per model: installed = 1, downloading = its own fraction,
  /// otherwise 0. A pack that is finished stays at 1 while the other one runs.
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

class _TwoRingsPainter extends CustomPainter {
  const _TwoRingsPainter({
    required this.outer,
    required this.inner,
    required this.active,
  });

  /// Voice pack, 0…1.
  final double outer;

  /// Recognition pack, 0…1.
  final double inner;

  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outerRadius = size.width / 2 - 2;
    final innerRadius = outerRadius - 6.5;

    final track = Paint()
      ..color = AppColors.hairline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8;

    canvas.drawCircle(center, outerRadius, track);
    canvas.drawCircle(center, innerRadius, track);

    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round;

    // Outer: voice. Gilt.
    arc.color = outer >= 1 ? AppColors.success : AppColors.gilt;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: outerRadius),
      -math.pi / 2,
      math.pi * 2 * outer,
      false,
      arc,
    );

    // Inner: recognition. Cyan.
    arc.color = inner >= 1 ? AppColors.success : AppColors.pastelCyan;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: innerRadius),
      -math.pi / 2,
      math.pi * 2 * inner,
      false,
      arc,
    );

    if (active && outer < 1) {
      canvas.drawCircle(
        center,
        2.2,
        Paint()..color = AppColors.gilt.withValues(alpha: 0.9),
      );
    }
  }

  @override
  bool shouldRepaint(_TwoRingsPainter old) =>
      old.outer != outer || old.inner != inner || old.active != active;
}

/// The sheet behind the rings: exactly two models, two bars, two actions.
Future<void> showDownloadSheet(BuildContext context) {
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
  void initState() {
    super.initState();
    ref.read(modalSheetOpenProvider).value = true;
  }

  @override
  void dispose() {
    ref.read(modalSheetOpenProvider).value = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final manifest = ref.watch(modelManifestProvider).value;
    final installed =
        ref.watch(installedPacksProvider).value ?? const <String>{};
    final download = ref.watch(downloadControllerProvider);

    if (manifest == null) {
      return const SizedBox(
        height: 120,
        child: Center(child: CircularProgressIndicator()),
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
                      onPressed: () => ref
                          .read(downloadControllerProvider.notifier)
                          .cancel(),
                      child: const Text('Cancelar'),
                    ),
                  ),
                ],
              )
            else if (!allDone)
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    final ok = await ref
                        .read(downloadControllerProvider.notifier)
                        .downloadAll();
                    if (context.mounted && ok) Navigator.of(context).pop();
                  },
                  child: const Text('Descargar'),
                ),
              )
            else
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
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
    final isVoice = pack.kind == ModelKind.tts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              isVoice ? Icons.record_voice_over_rounded : Icons.hearing_rounded,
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
            color: installed
                ? AppColors.success
                : (isVoice ? AppColors.gilt : AppColors.pastelCyan),
            backgroundColor: AppColors.stageInkAlt,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          installed
              ? '${formatBytes(pack.bytes)} · ${pack.subtitle}'
              : _status(pack),
          style: AppTypography.bodySmall.copyWith(color: AppColors.muted),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  String _status(ModelPack pack) {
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
