import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../../core/debug/log.dart';

// ── Background TTS worker ───────────────────────────────────────────────────
//
// All native speech work (loading the ~145 MB engine and every synthesis call)
// runs in ONE long-lived isolate, never on the UI isolate. The engine is not
// re-entrant, so the worker serves jobs strictly one at a time. The UI isolate
// only sends a request and awaits the reply; it stays free to render (spinners
// animate, scrolling is smooth) while a line is generated.
//
// A failure (bad model dir, native throw) completes the matching request with
// an error and leaves the worker alive for the next job.

/// Host → worker: initialise the engine from an installed pack directory.
class _InitJob {
  const _InitJob({required this.packDir, required this.numThreads});
  final String packDir;
  final int numThreads;
}

/// Host → worker: synthesise one line.
class _RenderJob {
  const _RenderJob({
    required this.id,
    required this.text,
    required this.sid,
    required this.speed,
    required this.numSteps,
    required this.language,
  });
  final int id;
  final String text;
  final int sid;
  final double speed;
  final int numSteps;
  final String language;
}

/// Worker → host: the command port to send jobs on (sent once at startup).
class _Ready {
  const _Ready(this.commands);
  final SendPort commands;
}

/// Worker → host: result of [_InitJob].
class _InitReply {
  const _InitReply({required this.error});
  final String? error;
}

/// Worker → host: result of [_RenderJob] — samples or an error string.
class _RenderReply {
  const _RenderReply({
    required this.id,
    required this.samples,
    required this.sampleRate,
    required this.error,
  });
  final int id;
  final Float32List? samples;
  final int sampleRate;
  final String? error;
}

/// The isolate entry point.
Future<void> _ttsWorkerMain(
  ({SendPort ready, SendPort replies}) ports,
) async {
  final t = dtimer('tts.worker');
  dlog('tts.worker', 'spawned');
  final inbox = ReceivePort();
  ports.ready.send(_Ready(inbox.sendPort));

  sherpa.OfflineTts? engine;
  String? loadedDir;

  Future<void> handleInit(_InitJob job) async {
    try {
      if (engine != null && loadedDir == job.packDir) {
        ports.replies.send(const _InitReply(error: null));
        return;
      }
      engine?.free();
      engine = null;
      await sherpa.initBindingsAsync();
      final dir = job.packDir;
      final config = sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          supertonic: sherpa.OfflineTtsSupertonicModelConfig(
            durationPredictor: '$dir/duration_predictor.int8.onnx',
            textEncoder: '$dir/text_encoder.int8.onnx',
            vectorEstimator: '$dir/vector_estimator.int8.onnx',
            vocoder: '$dir/vocoder.int8.onnx',
            ttsJson: '$dir/tts.json',
            unicodeIndexer: '$dir/unicode_indexer.bin',
            voiceStyle: '$dir/voice.bin',
          ),
          numThreads: job.numThreads,
          debug: false,
          provider: 'cpu',
        ),
        maxNumSentences: 2,
      );
      engine = sherpa.OfflineTts(config);
      loadedDir = dir;
      t('engine loaded (threads=${job.numThreads})');
      ports.replies.send(const _InitReply(error: null));
    } on Object catch (error, stack) {
      dlog('tts.worker', 'init failed: $error\n$stack');
      ports.replies.send(_InitReply(error: '$error'));
    }
  }

  void handleRender(_RenderJob job) {
    try {
      final tts = engine;
      if (tts == null) {
        ports.replies.send(
          _RenderReply(
            id: job.id,
            samples: null,
            sampleRate: 24000,
            error: 'engine not initialised',
          ),
        );
        return;
      }
      final audio = tts.generateWithConfig(
        text: job.text,
        config: sherpa.OfflineTtsGenerationConfig(
          sid: job.sid,
          speed: job.speed,
          extra: {'lang': job.language, 'num_steps': job.numSteps},
        ),
      );
      ports.replies.send(
        _RenderReply(
          id: job.id,
          samples: audio.samples,
          sampleRate: audio.sampleRate,
          error: null,
        ),
      );
    } on Object catch (error, stack) {
      dlog('tts.worker', 'render ${job.id} failed: $error\n$stack');
      ports.replies.send(
        _RenderReply(
          id: job.id,
          samples: null,
          sampleRate: 24000,
          error: '$error',
        ),
      );
    }
  }

  // One message at a time; awaiting init guarantees the engine exists before
  // the first render, since jobs arrive on the same stream in order.
  await for (final message in inbox) {
    if (message is _InitJob) {
      await handleInit(message);
    } else if (message is _RenderJob) {
      handleRender(message);
    }
  }
  engine?.free();
  dlog('tts.worker', 'stopped');
}

/// Result of a single render: raw float samples plus their sample rate.
class TtsSamples {
  const TtsSamples({required this.samples, required this.sampleRate});
  final Float32List samples;
  final int sampleRate;
}

/// A handle on the persistent TTS worker isolate.
///
/// Spawn-once, serialised jobs, fail-fast init. Every method is safe to call
/// from the UI isolate; the native work happens in the worker.
class TtsWorkerHandle {
  TtsWorkerHandle._(
    this._isolate,
    this._readyPort,
    this._replyPort,
    this._errorPort,
  );

  final Isolate _isolate;
  final ReceivePort _readyPort;
  final ReceivePort _replyPort;
  final ReceivePort _errorPort;
  final _pendingInit = <Completer<void>>[];
  final _pendingRender = <int, Completer<TtsSamples>>{};
  SendPort? _commands;
  int _nextId = 0;
  bool _disposed = false;

  bool get disposed => _disposed;
  bool get ready => _commands != null;

  /// Spawns the isolate and loads the engine from [packDir]. Throws if the
  /// worker cannot start or the engine cannot load.
  static Future<TtsWorkerHandle> spawn({
    required String packDir,
    required int numThreads,
  }) async {
    final ready = ReceivePort();
    final replies = ReceivePort();
    final errors = ReceivePort();
    final isolate = await Isolate.spawn<({SendPort ready, SendPort replies})>(
      _ttsWorkerMain,
      (ready: ready.sendPort, replies: replies.sendPort),
      debugName: 'tts-worker',
      onError: errors.sendPort,
      errorsAreFatal: true,
    );
    final handle = TtsWorkerHandle._(isolate, ready, replies, errors);
    try {
      await handle._bootstrap(packDir, numThreads);
    } on Object {
      await handle.dispose();
      rethrow;
    }
    return handle;
  }

  Future<void> _bootstrap(String packDir, int numThreads) async {
    final readySignal = Completer<SendPort>();
    _readyPort.listen((message) {
      if (message is _Ready && !readySignal.isCompleted) {
        readySignal.complete(message.commands);
      }
    });
    _replyPort.listen(_onReply);
    _errorPort.listen((error) {
      dlog('tts.worker', 'isolate error: $error');
      _failAll(StateError('TTS worker crashed: $error'));
    });

    final commands = await readySignal.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () => throw StateError('TTS worker did not become ready'),
    );
    _commands = commands;

    final init = Completer<void>();
    _pendingInit.add(init);
    commands.send(_InitJob(packDir: packDir, numThreads: numThreads));
    await init.future;
    dlog('tts.worker', 'ready');
  }

  void _onReply(dynamic message) {
    if (message is _InitReply) {
      final init = _pendingInit.isEmpty ? null : _pendingInit.removeAt(0);
      if (message.error != null) {
        init?.completeError(StateError(message.error!));
      } else {
        init?.complete();
      }
      return;
    }
    if (message is _RenderReply) {
      final completer = _pendingRender.remove(message.id);
      if (completer == null) return;
      if (message.error != null) {
        completer.completeError(StateError(message.error!));
      } else {
        completer.complete(
          TtsSamples(
            samples: message.samples ?? Float32List(0),
            sampleRate: message.sampleRate,
          ),
        );
      }
    }
  }

  void _failAll(Object error) {
    for (final c in _pendingInit) {
      if (!c.isCompleted) c.completeError(error);
    }
    _pendingInit.clear();
    for (final c in _pendingRender.values) {
      if (!c.isCompleted) c.completeError(error);
    }
    _pendingRender.clear();
  }

  /// Synthesises [text] at [sid]/[speed] and returns the raw samples.
  Future<TtsSamples> render({
    required String text,
    required int sid,
    required double speed,
    required int numSteps,
    required String language,
  }) {
    if (_disposed) {
      return Future.error(StateError('TTS worker disposed'));
    }
    final commands = _commands;
    if (commands == null) {
      return Future.error(StateError('TTS worker not ready'));
    }
    final id = _nextId++;
    final completer = Completer<TtsSamples>();
    _pendingRender[id] = completer;
    commands.send(
      _RenderJob(
        id: id,
        text: text,
        sid: sid,
        speed: speed,
        numSteps: numSteps,
        language: language,
      ),
    );
    return completer.future;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _failAll(StateError('TTS worker disposed'));
    _readyPort.close();
    _replyPort.close();
    _errorPort.close();
    _isolate.kill(priority: Isolate.immediate);
  }
}
