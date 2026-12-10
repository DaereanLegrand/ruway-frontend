import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../../core/debug/log.dart';
import '../models/model_manifest.dart';
import 'wav_writer.dart';

// ── Background TTS worker ───────────────────────────────────────────────────
//
// All native speech work (loading the engine and every synthesis call) runs in
// ONE long-lived isolate, never on the UI isolate. The engine is not re-entrant,
// so the worker serves jobs strictly one at a time. The UI isolate only sends a
// request and awaits the reply; it stays free to render (spinners animate,
// scrolling is smooth) while a line is generated.
//
// A failure (bad model dir, native throw) completes the matching request with
// an error and leaves the worker alive for the next job.

/// Host → worker: initialise the engine from an installed pack directory.
class _InitJob {
  const _InitJob({
    required this.packDir,
    required this.engine,
    required this.provider,
    required this.numThreads,
    this.pocket,
  });

  final String packDir;

  /// Engine key ("pocket", "supertonic"). Selects the config branch.
  final String engine;

  /// Requested execution provider ("cpu", "coreml", "nnapi").
  final String provider;

  final int numThreads;

  /// Pocket file names, present when [engine] is "pocket".
  final PocketModelFiles? pocket;
}

/// Host → worker: synthesise one line.
class _RenderJob {
  const _RenderJob({
    required this.id,
    required this.text,
    required this.speed,
    required this.numSteps,
    required this.language,
    this.referenceAudio,
    this.referenceSampleRate = 0,
    this.sid = 0,
    this.seed = -1,
    this.framesAfterEos = 40,
  });

  final int id;
  final String text;
  final double speed;
  final int numSteps;
  final String language;

  /// Voice reference for a cloning engine (pocket). Normalized to [-1, 1].
  final Float32List? referenceAudio;
  final int referenceSampleRate;

  /// Speaker id for index-based engines. Unused by pocket.
  final int sid;

  /// Pocket generation seed (-1 = random) and how many frames to keep after the
  /// heuristic EOS. Pocket's EOS fires early on this pack; a small tail cuts
  /// the last word (see the audio research report).
  final int seed;
  final int framesAfterEos;
}

/// Worker → host: the command port to send jobs on (sent once at startup).
class _Ready {
  const _Ready(this.commands);
  final SendPort commands;
}

/// Worker → host: result of [_InitJob].
class _InitReply {
  const _InitReply({required this.error, this.provider});
  final String? error;

  /// The provider actually loaded (e.g. fell back from coreml to cpu).
  final String? provider;
}

/// Host → worker: stop after the job currently running finishes, free the
/// engine, and exit. Never kill the isolate mid-render — terminating a thread
/// inside sherpa's native generate aborts the whole process.
class _ShutdownJob {
  const _ShutdownJob();
}

/// Worker → host: the engine has been freed and the worker is about to exit.
class _ShutdownAck {
  const _ShutdownAck();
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

/// Builds a sherpa config for [job], selecting the engine family.
sherpa.OfflineTtsConfig _configFor(_InitJob job, String provider) {
  final dir = job.packDir;
  final model = switch (job.engine) {
    'pocket' => sherpa.OfflineTtsModelConfig(
      pocket: sherpa.OfflineTtsPocketModelConfig(
        lmFlow: '$dir/${job.pocket!.lmFlow}',
        lmMain: '$dir/${job.pocket!.lmMain}',
        encoder: '$dir/${job.pocket!.encoder}',
        decoder: '$dir/${job.pocket!.decoder}',
        textConditioner: '$dir/${job.pocket!.textConditioner}',
        vocabJson: '$dir/${job.pocket!.vocabJson}',
        tokenScoresJson: '$dir/${job.pocket!.tokenScoresJson}',
      ),
      numThreads: job.numThreads,
      debug: false,
      provider: provider,
    ),
    'supertonic' => sherpa.OfflineTtsModelConfig(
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
      provider: provider,
    ),
    final other => throw StateError('Motor de voz desconocido: $other'),
  };
  return sherpa.OfflineTtsConfig(model: model, maxNumSentences: 2);
}

/// The isolate entry point.
Future<void> _ttsWorkerMain(({SendPort ready, SendPort replies}) ports) async {
  final t = dtimer('tts.worker');
  dlog('tts.worker', 'spawned');
  final inbox = ReceivePort();
  ports.ready.send(_Ready(inbox.sendPort));

  sherpa.OfflineTts? engine;
  String? loadedKey;

  // A device execution provider (CoreML/NNAPI) can refuse an operator at load
  // time; loading is cheap enough to retry once on CPU rather than leave the
  // app with no voice. `loadedProvider` is reported back so the log is honest.
  (sherpa.OfflineTts, String) loadEngine(_InitJob job) {
    final requested = job.provider;
    try {
      return (sherpa.OfflineTts(_configFor(job, requested)), requested);
    } on Object catch (error) {
      if (requested == 'cpu') rethrow;
      dlog(
        'tts.worker',
        'provider $requested failed ($error); falling back to cpu',
      );
      return (sherpa.OfflineTts(_configFor(job, 'cpu')), 'cpu');
    }
  }

  Future<void> handleInit(_InitJob job) async {
    try {
      final key =
          '${job.packDir}|${job.engine}|${job.provider}|${job.numThreads}';
      if (engine != null && loadedKey == key) {
        ports.replies.send(const _InitReply(error: null));
        return;
      }
      engine?.free();
      engine = null;
      await sherpa.initBindingsAsync();
      final (next, provider) = loadEngine(job);
      engine = next;
      loadedKey = key;
      t(
        'engine loaded (${job.engine}, provider=$provider, threads=${job.numThreads})',
      );
      ports.replies.send(_InitReply(error: null, provider: provider));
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
      // sherpa's generateWithConfig raises a C++ exception on empty input, and
      // that exception crosses the FFI boundary as an abort (SIGABRT) instead
      // of a catchable Dart error. Never hand it an empty line, and treat an
      // empty reference clip as absent.
      if (job.text.trim().isEmpty) {
        ports.replies.send(
          _RenderReply(
            id: job.id,
            samples: Float32List(0),
            sampleRate: 24000,
            error: null,
          ),
        );
        return;
      }
      final ref = job.referenceAudio;
      final referenceAudio = (ref != null && ref.isNotEmpty) ? ref : null;
      final audio = tts.generateWithConfig(
        text: job.text,
        config: sherpa.OfflineTtsGenerationConfig(
          sid: job.sid,
          speed: job.speed,
          referenceAudio: referenceAudio,
          referenceSampleRate: referenceAudio == null
              ? 0
              : job.referenceSampleRate,
          numSteps: job.numSteps,
          // Pocket's EOS gate can trip a few frames early and clip the last
          // word; keep generating a little longer after EOS. Other engines
          // ignore this extra key.
          extra: {
            'lang': job.language,
            'frames_after_eos': job.framesAfterEos,
            'seed': job.seed,
          },
        ),
      );
      // The pocket engine outputs a quiet peak (~0.3); normalize so playback is
      // audible and consistent across lines and voices.
      ports.replies.send(
        _RenderReply(
          id: job.id,
          samples: normalizePeak(audio.samples),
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
    } else if (message is _ShutdownJob) {
      // Only ever handled between jobs, so no native call is in flight.
      ports.replies.send(const _ShutdownAck());
      break;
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
  final _pendingInit = <Completer<String?>>[];
  final _pendingRender = <int, Completer<TtsSamples>>{};
  Completer<void>? _pendingShutdown;
  SendPort? _commands;
  int _nextId = 0;
  bool _disposed = false;

  bool get disposed => _disposed;
  bool get ready => _commands != null;

  /// Spawns the isolate and loads the engine described by [pack]. Returns the
  /// provider that actually loaded (which may be a CPU fallback).
  static Future<TtsWorkerHandle> spawn({
    required String packDir,
    required String engine,
    required String provider,
    required int numThreads,
    PocketModelFiles? pocket,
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
      await handle._bootstrap(
        packDir: packDir,
        engine: engine,
        provider: provider,
        numThreads: numThreads,
        pocket: pocket,
      );
    } on Object {
      await handle.dispose();
      rethrow;
    }
    return handle;
  }

  Future<void> _bootstrap({
    required String packDir,
    required String engine,
    required String provider,
    required int numThreads,
    PocketModelFiles? pocket,
  }) async {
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

    final init = Completer<String?>();
    _pendingInit.add(init);
    commands.send(
      _InitJob(
        packDir: packDir,
        engine: engine,
        provider: provider,
        numThreads: numThreads,
        pocket: pocket,
      ),
    );
    final loadedProvider = await init.future;
    dlog('tts.worker', 'ready (provider=${loadedProvider ?? provider})');
  }

  void _onReply(dynamic message) {
    if (message is _ShutdownAck) {
      final ack = _pendingShutdown;
      if (ack != null && !ack.isCompleted) ack.complete();
      return;
    }
    if (message is _InitReply) {
      final init = _pendingInit.isEmpty ? null : _pendingInit.removeAt(0);
      if (message.error != null) {
        init?.completeError(StateError(message.error!));
      } else {
        init?.complete(message.provider);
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

  /// Synthesises [text] and returns the raw samples.
  ///
  /// A cloning engine uses [referenceAudio] (mono, [-1,1]); an index engine
  /// uses [sid]. Only the relevant one is read by the worker.
  Future<TtsSamples> render({
    required String text,
    required double speed,
    required int numSteps,
    required String language,
    Float32List? referenceAudio,
    int referenceSampleRate = 0,
    int sid = 0,
    int seed = -1,
    int framesAfterEos = 40,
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
        speed: speed,
        numSteps: numSteps,
        language: language,
        referenceAudio: referenceAudio,
        referenceSampleRate: referenceSampleRate,
        sid: sid,
        seed: seed,
        framesAfterEos: framesAfterEos,
      ),
    );
    return completer.future;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    // Ask the worker to free the engine and exit between jobs. Killing the
    // isolate while sherpa is inside generateWithConfig used to abort the
    // process; the handshake lets the native call finish first. The timeout is
    // a backstop: after it we still tear the isolate down.
    final commands = _commands;
    if (commands != null) {
      final ack = Completer<void>();
      _pendingShutdown = ack;
      commands.send(const _ShutdownJob());
      try {
        await ack.future.timeout(const Duration(seconds: 3));
      } on Object {
        // Worker already gone or stuck; fall through and kill it.
      }
      _pendingShutdown = null;
    }
    _failAll(StateError('TTS worker disposed'));
    _readyPort.close();
    _replyPort.close();
    _errorPort.close();
    _isolate.kill(priority: Isolate.immediate);
  }
}
