import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/debug/log.dart';
import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../../shared/ornaments/theatre_ornaments.dart';
import '../../../shared/widgets/app_header.dart';
import '../../models/model_downloader.dart';
import '../../models/model_manifest.dart';
import '../../models/providers/models_provider.dart';
import '../../speech/widgets/warm_progress_bar.dart';

class DiagnosticsScreen extends ConsumerStatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  ConsumerState<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends ConsumerState<DiagnosticsScreen> {
  String _report = 'Leyendo…';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final buffer = StringBuffer();
    buffer.writeln('Ruway · diagnóstico');
    buffer.writeln(
      'plataforma: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
    );
    buffer.writeln(
      'motores disponibles: ${speechPlatformSupported ? 'sí' : 'no'}',
    );
    buffer.writeln();
    final manifest = await ref.read(modelManifestProvider.future);
    final store = ref.read(modelPackStoreProvider);
    for (final pack in manifest.packs) {
      buffer.writeln('${pack.title} (${pack.id})');
      buffer.writeln('  motor: ${pack.engine} · proveedor: ${pack.provider}');
      buffer.writeln(
        '  ${pack.params} · ${formatBytes(pack.bytes)} · ${pack.license}',
      );
      buffer.writeln(
        '  ${pack.voices.length} voces · ${pack.sampleRate} Hz · '
        '${pack.numThreads} hilos · ${pack.numSteps} pasos',
      );
      final dir = await store.packDirectory(pack.id);
      buffer.writeln('  carpeta: ${dir.path}');
      var present = 0;
      for (final file in pack.files) {
        final handle = File('${dir.path}/${file.name}');
        final exists = await handle.exists();
        final size = exists ? await handle.length() : 0;
        if (exists && size == file.bytes) present++;
        buffer.writeln(
          '   ${exists ? '✓' : '·'} ${file.name} '
          '${formatBytes(size)}/${formatBytes(file.bytes)}',
        );
      }
      buffer.writeln('  archivos completos: $present/${pack.files.length}');
      buffer.writeln();
    }
    if (mounted) setState(() => _report = buffer.toString());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const TopCurtain(),
          AppHeaderBar(
            floating: true,
            showBack: true,
            title: 'Diagnóstico',
            actions: [
              AppHeaderIconButton(
                icon: Icons.refresh_rounded,
                tooltip: 'Actualizar',
                onPressed: tlog('diagnostics.refresh', _load),
              ),
            ],
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.screenHorizontal,
                AppHeaderMetrics.heightOf(context) + AppSpacing.sm,
                AppSpacing.screenHorizontal,
                AppSpacing.xxl,
              ),
              child: SelectableText(
                _report,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.parchmentMuted,
                  height: 1.6,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ),
          const WarmBottomOverlay(),
        ],
      ),
    );
  }
}
