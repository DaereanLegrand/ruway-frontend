import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/widgets.dart' show AppLifecycleListener;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../model_downloader.dart';
import '../model_notifications.dart';
import '../model_manifest.dart';

/// The parsed manifest shipped in assets.
final modelManifestProvider = FutureProvider<ModelManifest>((ref) async {
  final raw = await rootBundle.loadString('assets/models/manifest.json');
  return ModelManifest.fromJson(jsonDecode(raw) as Map<String, Object?>);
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
    final manifest = await ref.read(modelManifestProvider.future);
    final downloader = ref.read(modelDownloaderProvider);
    final installed = <String>{};
    for (final pack in manifest.packs) {
      if (await downloader.isInstalled(pack)) installed.add(pack.id);
    }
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
  ///
  /// [requiredOnly] limits the run to the packs a play needs to be read; the
  /// rehearsal model is fetched separately when the actor first wants it.
  Future<bool> downloadAll({
    bool force = false,
    bool requiredOnly = false,
  }) async {
    if (state.isRunning) return false;
    final manifest = await ref.read(modelManifestProvider.future);
    final installed = force
        ? <String>{}
        : (await ref.read(installedPacksProvider.future));
    final candidates = requiredOnly ? manifest.requiredPacks : manifest.packs;
    final pending = candidates
        .where((pack) => !installed.contains(pack.id))
        .toList();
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
      state = state.copyWith(
        phase: DownloadPhase.running,
        packs: {...state.packs, progress.packId: progress},
      );
    });

    var ok = true;
    for (final pack in pending) {
      final success = await downloader.download(pack);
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
      await ref.read(installedPacksProvider.notifier).refresh();
      state = state.copyWith(phase: DownloadPhase.done);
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

/// True while a bottom sheet is on screen. The floating download rings live
/// above the Navigator (so they survive route changes), which means they would
/// otherwise paint on top of every modal; this flag hides them there.
final modalSheetOpenProvider = Provider<ValueNotifier<bool>>((ref) {
  final notifier = ValueNotifier<bool>(false);
  ref.onDispose(notifier.dispose);
  return notifier;
});

/// Whether any pack is installed — the gate for every speech feature.
final speechReadyProvider = Provider<bool>((ref) {
  final installed = ref.watch(installedPacksProvider).value ?? const {};
  return installed.isNotEmpty;
});
