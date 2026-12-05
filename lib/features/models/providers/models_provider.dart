import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart' show AppLifecycleListener;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/debug/log.dart';
import '../model_downloader.dart';
import '../model_notifications.dart';
import '../model_manifest.dart';

/// The parsed manifest shipped in assets.
final modelManifestProvider = FutureProvider<ModelManifest>((ref) async {
  final t = dtimer('manifest.load');
  final raw = await rootBundle.loadString('assets/models/manifest.json');
  final parsed = ModelManifest.fromJson(
    jsonDecode(raw) as Map<String, Object?>,
  );
  t('manifest parsed (${parsed.packs.length} pack(s))');
  return parsed;
});

final modelDownloaderProvider = Provider<ModelDownloader>((ref) {
  final downloader = ModelDownloader();
  ref.onDispose(downloader.dispose);
  return downloader;
});

/// Which packs are installed on disk.
final installedPacksProvider =
    AsyncNotifierProvider<InstalledPacksNotifier, Set<String>>(
      InstalledPacksNotifier.new,
    );

class InstalledPacksNotifier extends AsyncNotifier<Set<String>> {
  @override
  Future<Set<String>> build() async {
    // Re-probe whenever the app returns to the foreground: models can be added
    // by a download that finished while the app was backgrounded, and a stale
    // set made the playbill say "Falta la voz" until a relaunch.
    final lifecycle = AppLifecycleListener(
      onResume: () => unawaited(refresh()),
    );
    ref.onDispose(lifecycle.dispose);
    return _probe();
  }

  Future<Set<String>> _probe() async {
    final t = dtimer('installed.probe');
    final manifest = await ref.read(modelManifestProvider.future);
    final downloader = ref.read(modelDownloaderProvider);
    final installed = <String>{};
    for (final pack in manifest.packs) {
      if (await downloader.isInstalled(pack)) installed.add(pack.id);
    }
    t('installed=$installed');
    return installed;
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard(_probe);
  }
}

enum DownloadPhase { idle, running, done, failed, cancelled }

class DownloadState {
  const DownloadState({
    this.phase = DownloadPhase.idle,
    this.packs = const {},
    this.error,
  });

  final DownloadPhase phase;

  /// Live progress per pack id.
  final Map<String, PackProgress> packs;

  final String? error;

  bool get isRunning => phase == DownloadPhase.running;

  /// Combined fraction across every pack in the current run.
  double get fraction {
    if (packs.isEmpty) return 0;
    var total = 0;
    var received = 0;
    for (final pack in packs.values) {
      total += pack.totalBytes;
      received += pack.receivedBytes;
    }
    return total == 0 ? 0 : (received / total).clamp(0.0, 1.0);
  }

  int get totalBytes => packs.values.fold(0, (sum, p) => sum + p.totalBytes);

  int get receivedBytes =>
      packs.values.fold(0, (sum, p) => sum + p.receivedBytes);

  Duration? get eta {
    var bps = 0.0;
    for (final pack in packs.values) {
      bps += pack.bytesPerSecond;
    }
    if (bps <= 0) return null;
    final remaining = totalBytes - receivedBytes;
    if (remaining <= 0) return null;
    return Duration(seconds: (remaining / bps).round());
  }

  DownloadState copyWith({
    DownloadPhase? phase,
    Map<String, PackProgress>? packs,
    String? error,
  }) {
    return DownloadState(
      phase: phase ?? this.phase,
      packs: packs ?? this.packs,
      error: error,
    );
  }
}

final downloadControllerProvider =
    NotifierProvider<DownloadController, DownloadState>(DownloadController.new);

class DownloadController extends Notifier<DownloadState> {
  StreamSubscription<PackProgress>? _subscription;

  @override
  DownloadState build() {
    ref.onDispose(() => _subscription?.cancel());
    return const DownloadState();
  }

  /// Downloads every pack that is not yet installed.
  Future<bool> downloadAll({bool force = false}) async {
    dlog('downloadCtrl', 'downloadAll(force=$force) phase=${state.phase}');
    if (state.isRunning) return false;
    final manifest = await ref.read(modelManifestProvider.future);
    final installed = force
        ? <String>{}
        : (await ref.read(installedPacksProvider.future));
    final pending = manifest.packs
        .where((pack) => !installed.contains(pack.id))
        .toList();
    dlog('downloadCtrl', 'pending=${pending.map((p) => p.id).toList()}');
    if (pending.isEmpty) {
      state = state.copyWith(phase: DownloadPhase.done);
      return true;
    }

    await ModelNotifications.init();
    await ModelNotifications.requestPermission();

    final downloader = ref.read(modelDownloaderProvider);
    state = DownloadState(
      phase: DownloadPhase.running,
      packs: {
        for (final pack in pending)
          pack.id: PackProgress(
            packId: pack.id,
            packTitle: pack.title,
            totalBytes: pack.bytes,
            receivedBytes: 0,
            files: const [],
          ),
      },
    );

    await _subscription?.cancel();
    _subscription = downloader.progress.listen((progress) {
      dlog(
        'downloadCtrl',
        'progress ${progress.packId} '
            '${(progress.fraction * 100).toStringAsFixed(1)}% '
            'rb=${progress.receivedBytes}',
      );
      state = state.copyWith(
        phase: DownloadPhase.running,
        packs: {...state.packs, progress.packId: progress},
      );
    });

    var ok = true;
    for (final pack in pending) {
      dlog('downloadCtrl', 'downloading ${pack.id}');
      final success = await downloader.download(pack);
      dlog('downloadCtrl', 'downloaded ${pack.id} success=$success');
      if (!success) {
        ok = false;
        state = state.copyWith(
          phase: DownloadPhase.failed,
          error: 'No se pudo descargar ${pack.title}.',
        );
        break;
      }
    }

    await _subscription?.cancel();
    _subscription = null;

    if (ok) {
      dlog('downloadCtrl', 'refreshing installed packs');
      await ref.read(installedPacksProvider.notifier).refresh();
      state = state.copyWith(phase: DownloadPhase.done);
      dlog('downloadCtrl', 'state → done');
      await ModelNotifications.modelsReady();
    }
    return ok;
  }

  void cancel() {
    ref.read(modelDownloaderProvider).cancel();
    state = state.copyWith(phase: DownloadPhase.cancelled);
  }

  /// Resets the banner after the user has seen the result.
  void acknowledge() {
    if (state.phase == DownloadPhase.done ||
        state.phase == DownloadPhase.failed ||
        state.phase == DownloadPhase.cancelled) {
      state = const DownloadState();
    }
  }
}
