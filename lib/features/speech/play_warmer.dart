import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/debug/log.dart';
import '../models/model_manifest.dart';
import '../models/providers/models_provider.dart';
import '../script/domain/rehearsal_settings.dart';
import '../script/domain/script_model.dart';
import 'playback_controller.dart';
import 'providers/voice_providers.dart';
import 'tts_engine.dart';

/// A [LinePlayer] that is never used: [PlayWarmer] only pre-renders audio, it
/// never plays it. The controller requires one by construction.
class _NoopLinePlayer implements LinePlayer {
  @override
  Future<Duration?> setFilePath(String path) async => null;
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Duration get position => Duration.zero;
  @override
  Duration? get duration => null;
  @override
  Stream<ProcessingState> get processingStateStream => const Stream.empty();
  @override
  Future<void> dispose() async {}
}

/// Pre-renders a whole play's audio off the script screen.
///
/// Started as soon as a scene is added (and when a scene is edited), so the
/// script is usually warm by the time the actor opens it. Progress is exposed
/// for the bottom bar on the playbill. The synthesis itself goes through the
/// same shared [WorkerTtsEngine] the script screen uses, so there is still only
/// one native engine and one serialized render path.
class PlayWarmer extends ChangeNotifier {
  PlayWarmer(this._ref);

  final Ref _ref;

  PlaybackController? _controller;
  TtsEngine? _engine;
  String? _playId;
  bool _running = false;
  int _run = 0;

  bool get running => _running;
  String? get playId => _playId;
  double get progress => _controller?.warmUpProgress ?? 0;
  bool isWarmingFor(String id) => _running && _playId == id;

  Future<void> warm(Play play) async {
    // Every trigger (scene added/edited, voice or role changed) supersedes the
    // previous run: a voice change must not keep rendering the old timbre.
    final run = ++_run;
    await _release();
    if (run != _run) return;

    _running = true;
    _playId = play.id;
    notifyListeners();
    try {
      final manifest = await _ref.read(modelManifestProvider.future);
      final pack = manifest.byKind(ModelKind.tts);
      if (pack == null || run != _run) return;
      final settings = play.settingsJson != null
          ? RehearsalSettings.fromJson(play.settingsJson!)
          : const RehearsalSettings();
      final engine = await WorkerTtsEngine.load(pack);
      if (run != _run) {
        await engine.dispose();
        return;
      }
      final controller = PlaybackController(
        play: play,
        settings: settings,
        myRoleId: play.myRoleId,
        pack: pack,
        voices: _ref.read(voiceLibraryProvider),
        tts: engine,
        player: _NoopLinePlayer(),
      );
      _engine = engine;
      _controller = controller;
      controller.addListener(_onProgress);
      await controller.restore();
      if (run != _run) return;
      await controller.warmUp();
    } on Object catch (error, stack) {
      dlog('playWarmer', 'failed for ${play.id}: $error\n$stack');
    } finally {
      if (run == _run) {
        await _release();
        _running = false;
        _playId = null;
        notifyListeners();
      }
    }
  }

  void _onProgress() {
    if (_running) notifyListeners();
  }

  Future<void> _release() async {
    final controller = _controller;
    final engine = _engine;
    _controller = null;
    _engine = null;
    controller?.removeListener(_onProgress);
    controller?.dispose();
    await engine?.dispose();
  }

  @override
  void dispose() {
    _run++;
    unawaited(_release());
    super.dispose();
  }
}

final playWarmerProvider = ChangeNotifierProvider<PlayWarmer>((ref) {
  final warmer = PlayWarmer(ref);
  ref.onDispose(warmer.dispose);
  return warmer;
});
