import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'wav_writer.dart';
import 'pocket_text.dart';
import 'tts_engine.dart';

import '../../core/debug/log.dart';
import '../library/widgets/voice_profiles.dart';
import '../models/model_manifest.dart';
import '../script/domain/rehearsal_settings.dart';
import '../script/domain/script_model.dart';
import 'cue_model.dart';

/// Writes rendered samples to a file. Injected so the playback loop can be
/// tested without the native sherpa bindings (and so a future engine could
/// cache in another format).
abstract interface class LineWriter {
  Future<File> write({
    required String path,
    required Float32List samples,
    required int sampleRate,
  });
}

/// The shipped writer: a pure-Dart WAV encoder (no native binding needed on
/// the calling isolate, so it is safe to use from the UI isolate).
class SherpaLineWriter implements LineWriter {
  const SherpaLineWriter();

  @override
  Future<File> write({
    required String path,
    required Float32List samples,
    required int sampleRate,
  }) => const WavWriter().write(
    path: path,
    samples: samples,
    sampleRate: sampleRate,
  );
}

/// One cached line of audio.
class LineAudio {
  LineAudio({required this.file, required this.duration});

  final File file;
  final Duration duration;
}

/// The slice of an audio player the playback loop needs.
///
/// Narrowed to an interface so the loop can be driven by a fake in tests: the
/// truncation bug lived in this loop, and it is only provable by running it.
abstract interface class LinePlayer {
  Future<Duration?> setFilePath(String path);
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Duration get position;
  Duration? get duration;
  Stream<ProcessingState> get processingStateStream;
  Future<void> dispose();
}

/// [LinePlayer] backed by `just_audio`.
class JustAudioLinePlayer implements LinePlayer {
  JustAudioLinePlayer([AudioPlayer? player])
    : _player = player ?? AudioPlayer();

  final AudioPlayer _player;

  @override
  Future<Duration?> setFilePath(String path) => _player.setFilePath(path);

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Duration get position => _player.position;

  @override
  Duration? get duration => _player.duration;

  @override
  Stream<ProcessingState> get processingStateStream =>
      _player.processingStateStream;

  @override
  Future<void> dispose() => _player.dispose();
}

/// Per-cue synthesis state, so a bubble can replace its play button with a
/// spinner while its audio does not exist yet.
enum CuePhase { missing, queued, rendering, ready, failed }

/// The single playback engine for a play.
///
/// There is exactly one loop, and it only ever returns for three reasons:
///
///  * the line finished (its own duration elapsed),
///  * the user pressed pause,
///  * the user jumped somewhere else.
///
/// Anything else — a screen rebuild, a settings change, the next line's
/// synthesis completing, the microphone result arriving — is not a reason to
/// stop, which is what used to cut lines 2, 3 and 4 short.
class PlaybackController extends ChangeNotifier {
  PlaybackController({
    required Play play,
    required this.settings,
    required this.myRoleId,
    required this.pack,
    required List<VoiceOption> voices,
    required this.tts,
    required this.player,
    this.writer = const SherpaLineWriter(),
    String? startCueId,
  }) : script = play,
       _voices = assignVoices(play, voices) {
    if (startCueId != null) {
      final at = cues.indexWhere((c) => cueIdOf(c) == startCueId);
      if (at >= 0) _index = at;
    }
  }

  Play script;
  final ModelPack pack;
  final TtsEngine tts;
  final LinePlayer player;
  final LineWriter writer;
  final Map<String, VoiceAssignment> _voices;

  /// Resolved engine voices (reference audio or sid), one per voice id, built
  /// once from the pack so a line never re-reads a reference clip.
  final Map<String, TtsVoice> _resolved = {};
  Future<void>? _resolving;

  /// Cues in order: lines and directions.
  late List<ScriptCue> cues = flattenPlay(script);

  RehearsalSettings settings;
  String? myRoleId;

  int _index = 0;
  bool _playing = false;
  bool _disposed = false;
  bool _synthBusy = false;
  double _level = 0;
  String? _error;

  /// Cached audio by cue id, so going back is instant and repeatable. Backed
  /// by the WAVs on disk: `restore()` repopulates it on open, so a script that
  /// was read once is instant on every launch.
  final Map<String, LineAudio> _cache = {};

  /// Cues that should be spoken at all (headers and, depending on the mode, my
  /// own lines are excluded). Kept in sync when a line is edited in place.
  late List<ScriptCue> _speakable = [
    for (final cue in cues)
      if (cue.block is ScriptLine || cue.block is StageDirection) cue,
  ];

  /// Whether the cue needs a rendered file at all. Headers never do; stage
  /// directions only when they are shown.
  bool _needsAudio(ScriptCue cue) => switch (cue.block) {
    ScriptHeader() => false,
    StageDirection() => settings.showDirections && shouldSpeak(cue),
    ScriptLine() => shouldSpeak(cue),
  };

  bool _warming = false;

  /// Per-cue synthesis state for the UI.
  final Map<String, CuePhase> _phases = {};

  /// Cues that have finished playing in this run, so their bubble keeps its
  /// fill after the line moves on.
  final Set<String> _played = {};

  final Set<String> _inFlight = {};
  final Map<String, Completer<LineAudio?>> _waiters = {};

  /// Incremented on every seek/stop so a stale await cannot resume playback.
  int _generation = 0;

  /// Drives the bubble wash. A plain timer, not the player's own position
  /// stream: that stream's subject is disposed every time it is cancelled (a
  /// pause or a seek), and re-arming it mid-run was not reliable — the wash
  /// froze for the rest of the line and only jumped when the loop advanced.
  /// The timer reads `player.position` directly, so every line behaves the
  /// same whether or not the run was ever paused.
  Timer? _progressTimer;

  /// Where to resume the current line after a pause.
  Duration? _resumeAt;

  int get index => _index;
  bool get playing => _playing;
  double get level => _level;
  String? get error => _error;
  bool get synthesizing => _synthBusy;

  /// The cue under the playhead. Valid only while not [atEnd]; callers that can
  /// run past the last line (e.g. the screen's listener, which fires on every
  /// notify including the final one) must use [currentOrNull].
  ScriptCue get current => cues[_index];

  /// The cue under the playhead, or null once the run has reached the end.
  ScriptCue? get currentOrNull =>
      _index >= 0 && _index < cues.length ? cues[_index] : null;

  bool get atEnd => _index >= cues.length;

  /// Whether [cue] is a line the actor must deliver themselves.
  bool isMine(ScriptCue cue) =>
      myRoleId != null && cue.block is ScriptLine && cue.speakerId == myRoleId;

  /// Whether the app should speak [cue]. My lines are the actor's when the mode
  /// hands them the turn; that is the whole point of a rehearsal.
  bool shouldSpeak(ScriptCue cue) =>
      !isMine(cue) || settings.myTurn == MyTurn.spoken;

  bool get isMyTurn => isMine(current);

  /// True while the loop is parked on the actor's line, waiting for them.
  bool get waitingForActor => _waitingForActor;
  bool _waitingForActor = false;

  /// Fires when the loop parks on my line, so the screen can arm the mic / show
  /// the "your turn" state.
  void Function(ScriptCue cue)? onMyTurnStarted;

  /// Called by the screen (or the actor's tap) to release a held line.
  /// Advancing always resolves any hold, so the loop can never wedge.
  void releaseHold() {
    dlog('engine.releaseHold', 'hold=${_hold != null}');
    final completer = _hold;
    if (completer == null || completer.isCompleted) return;
    completer.complete();
  }

  Completer<void>? _hold;

  /// Resolves the wait on the current line when it is interrupted (pause,
  /// seek, dispose). Without it the loop would sit inside the audio wait until
  /// its timeout — the previous run never unwound, and the next `play()` found
  /// a player still loading.
  Completer<void>? _lineAbort;

  /// 0…1 fill for a bubble: the live position for the line that is sounding,
  /// 1 for a line already played, 0 for one still ahead. This drives the
  /// left-to-right background wash instead of a play icon.
  double fillFor(String cueId) {
    if (_index < cues.length && cueIdOf(cues[_index]) == cueId) {
      // The actor's held line has no audio of its own: it is not "in progress".
      if (_waitingForActor) return 0;
      final total = player.duration;
      if (total == null || total.inMilliseconds == 0) return 0;
      return progress;
    }
    if (_played.contains(cueId)) return 1;
    return 0;
  }

  /// The synthesis state of [cueId], for the bubble's affordance.
  CuePhase phaseOf(String cueId) =>
      _phases[cueId] ??
      (_cache.containsKey(cueId) ? CuePhase.ready : CuePhase.missing);

  bool isReady(String cueId) => _cache.containsKey(cueId);

  /// Whether the cue at [index] has audio. Cues that are never spoken (headers,
  /// and lines the mode leaves to the actor) count as ready — there is nothing
  /// to render for them, so they must never be shown as pending.
  bool isCueReady(int index) {
    final cue = cues[index];
    if (cue.block is ScriptHeader) return true;
    if (!shouldSpeak(cue)) return true;
    return isReady(_cueId(cue));
  }

  /// The cues this run will actually render, in order. Depends on the mode: my
  /// own lines are excluded unless the mode is a plain listen-through, and
  /// stage directions only when they are shown. `_needsAudio` is the single
  /// source of that rule, so the warm-up and the progress always agree.
  List<ScriptCue> get _targets => [
    for (final cue in _speakable)
      if (_needsAudio(cue)) cue,
  ];

  /// How many of those already have audio (memory or disk) right now.
  int get readyCount => _targets.where((c) => isReady(_cueId(c))).length;

  /// Total cues that will be spoken.
  int get speakableCount => _targets.length;

  /// 0…1 how much of the whole script already has audio. This is what the
  /// screen shows while it pre-renders, and it stays at 1 afterwards.
  double get warmUpProgress {
    final total = speakableCount;
    if (total == 0) return 1;
    return (readyCount / total).clamp(0.0, 1.0);
  }

  /// True while the whole script is being pre-rendered in the background.
  bool get warming => _warming;

  double get progress {
    final total = player.duration;
    if (total == null || total.inMilliseconds == 0) return 0;
    return (player.position.inMilliseconds / total.inMilliseconds).clamp(
      0.0,
      1.0,
    );
  }

  Duration get position => player.position;
  Duration? get duration => player.duration;

  double get levelValue => _level;

  /// The screen feeds the microphone meter here so the halo pulses with the
  /// actor's own voice while it is their turn.
  set level(double value) {
    if ((_level - value).abs() < 0.02) return;
    _level = value;
    notifyListeners();
  }

  /// Called with the current cue every time a line starts sounding.
  void Function(ScriptCue cue)? onLineStarted;

  /// Called with the cue that just finished, for scoring.
  void Function(ScriptCue cue)? onLineFinished;

  /// Repopulates the in-memory cache from the WAVs already on disk, so audio
  /// rendered in a previous session is reused without re-synthesising.
  ///
  /// Cheap — one directory listing — and safe to call before the first frame.
  /// A missing file is simply not cached; nothing is deleted here.
  Future<void> restore() async {
    if (_disposed) return;
    final dir = await _cacheDir();
    if (!await dir.exists()) {
      notifyListeners();
      return;
    }
    await for (final entry in dir.list()) {
      if (entry is! File || !entry.path.endsWith('.wav')) continue;
      final name = entry.uri.pathSegments.last;
      final id = name.substring(0, name.length - 4);
      if (_cache.containsKey(id)) continue;
      final length = await entry.length();
      // 44-byte WAV header, 16-bit PCM mono at the pack's sample rate.
      final millis = ((length - 44) ~/ 2 / pack.sampleRate * 1000).round();
      if (millis <= 0) continue;
      _cache[id] = LineAudio(
        file: entry,
        duration: Duration(milliseconds: millis),
      );
      _phases[id] = CuePhase.ready;
    }
    notifyListeners();
  }

  /// Pre-renders the whole script, one cue at a time, reporting progress.
  ///
  /// Runs in the background as soon as the screen knows the cast and the
  /// model: by the time a line is reached its audio is usually already on
  /// disk. Idempotent — a second call while running is a no-op, and cues that
  /// are already cached are skipped.
  Future<void> warmUp() async {
    if (_disposed || _warming) return;
    _warming = true;
    notifyListeners();
    try {
      for (final cue in _speakable) {
        if (_disposed) return;
        if (!_needsAudio(cue)) continue;
        if (isReady(_cueId(cue))) continue;
        await _ensureAudio(cue);
      }
    } finally {
      _warming = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> prime({int ahead = 6, int behind = 2}) async {
    final targets = <int>[];
    for (var i = _index - behind; i <= _index + ahead; i++) {
      if (i >= 0 && i < cues.length) targets.add(i);
    }
    for (final i in targets) {
      if (_disposed) return;
      // Never pre-render a line the actor is going to deliver: it is wasted
      // work and, in mic mode, a voice that must not exist at all.
      if (!shouldSpeak(cues[i])) continue;
      unawaited(_ensureAudio(cues[i]));
    }
  }

  /// Synthesizes one cue now (used by the bubble's own play button).
  Future<void> prepare(int cueIndex) async {
    dlog('engine.prepare', 'cue $cueIndex');
    if (_disposed) return;
    if (cueIndex < 0 || cueIndex >= cues.length) return;
    await _ensureAudio(cues[cueIndex]);
  }

  ScriptCue? _cueForLine(String lineId) {
    for (final cue in cues) {
      final block = cue.block;
      if (block is ScriptLine && block.id == lineId) return cue;
    }
    return null;
  }

  void _rebuildCues() {
    cues = flattenPlay(script);
    _speakable = [
      for (final cue in cues)
        if (cue.block is ScriptLine || cue.block is StageDirection) cue,
    ];
  }

  /// Stops the run before the script it is reading changes under it.
  void _pauseForEdit() {
    if (!_playing) return;
    _playing = false;
    _generation++;
    _stopFollowingProgress();
    _lineAbort?.complete();
    releaseHold();
    _waitingForActor = false;
    unawaited(player.stop());
  }

  /// Forgets the rendered audio for [ids] (memory and disk).
  Future<void> _dropCueAudio(Iterable<String?> ids) async {
    final dir = await _cacheDir();
    for (final id in ids) {
      if (id == null) continue;
      _cache.remove(id);
      _phases.remove(id);
      _played.remove(id);
      try {
        final file = File('${dir.path}/$id.wav');
        if (await file.exists()) await file.delete();
      } on FileSystemException {
        // best effort: a missing file is already the goal
      }
    }
  }

  /// Applies an already-saved edit to one line and re-renders ONLY that line.
  ///
  /// The old code cleared the whole play's cache, and never refreshed the
  /// controller's own `script`, so the (re)render used the stale line and the
  /// edit appeared to do nothing. This replaces the script in place, drops the
  /// line's old key and its new key, then renders just that cue.
  Future<void> applyPlayEdit(Play next, {required String lineId}) async {
    if (_disposed) return;
    _pauseForEdit();
    final oldCue = _cueForLine(lineId);
    final oldId = oldCue == null ? null : _cueId(oldCue);
    script = next;
    _rebuildCues();
    final cue = _cueForLine(lineId);
    if (cue == null) {
      await _dropCueAudio([oldId]);
      notifyListeners();
      return;
    }
    final newId = _cueId(cue);
    await _dropCueAudio([oldId, newId]);
    notifyListeners();
    await _ensureAudio(cue);
  }

  /// Seeks inside the current line to [fraction] (0…1) of its duration.
  /// Used by the draggable wash on the playing bubble.
  Future<void> scrubCurrent(double fraction) async {
    if (_disposed) return;
    final total = player.duration;
    if (total == null || total.inMilliseconds == 0) return;
    final target = Duration(
      milliseconds: (total.inMilliseconds * fraction.clamp(0.0, 1.0)).round(),
    );
    await player.seek(target);
    if (!_playing) _resumeAt = target;
    notifyListeners();
  }

  /// Re-renders one line with the current script and settings.
  Future<void> regenerateLine(String lineId) async {
    if (_disposed) return;
    final cue = _cueForLine(lineId);
    if (cue == null) return;
    _pauseForEdit();
    await _dropCueAudio([_cueId(cue)]);
    notifyListeners();
    await _ensureAudio(cue);
  }

  /// Starts playback. Returns once the run has STARTED, not when it ends —
  /// awaiting a play-through would block the caller for the whole act.
  /// Use [done] if a caller genuinely needs to wait for the end.
  Future<void> play() async {
    dlog(
      'engine.play',
      'called (playing=$_playing disposed=$_disposed index=$_index)',
    );
    if (_disposed || _playing) return;
    // Let the previous run unwind before the player is touched again. Two
    // loops loading at once is exactly what makes just_audio abort a load
    // ("Loading interrupted") and what left every line after a pause short.
    final previous = _done;
    if (previous != null) {
      try {
        await previous;
      } on Object {
        // The previous run's own error does not block a fresh start.
      }
    }
    if (_disposed || _playing) return;
    _error = null;
    _playing = true;
    notifyListeners();
    final generation = ++_generation;
    _followProgress();
    unawaited(prime());
    _done = _runLoop(generation).whenComplete(() {
      _stopFollowingProgress();
      if (!_disposed) notifyListeners();
    });
  }

  Future<void>? _done;

  /// Completes when the current run stops (end of script, pause or seek).
  Future<void> get done => _done ?? Future.value();

  Future<void> pause() async {
    dlog('engine.pause', 'called (playing=$_playing index=$_index)');
    if (!_playing) return;
    _playing = false;
    _generation++;
    _stopFollowingProgress();
    _lineAbort?.complete();
    releaseHold();
    await player.pause();
    _resumeAt = player.position;
    dlog('engine.pause', 'paused at $_resumeAt');
    notifyListeners();
  }

  /// Repaints the live line's wash while a line is sounding, at ~25 Hz: fast
  /// enough that the edge tracks the audio, slow enough not to rebuild the
  /// whole conversation every frame.
  void _followProgress() {
    _stopFollowingProgress();
    _progressTimer = Timer.periodic(const Duration(milliseconds: 40), (_) {
      if (_disposed || !_playing) return;
      notifyListeners();
    });
  }

  void _stopFollowingProgress() {
    _progressTimer?.cancel();
    _progressTimer = null;
  }

  /// Jumps to [target] and, when [autoplay] is true, starts from its beginning.
  Future<void> seekTo(int target, {bool autoplay = true}) async {
    dlog('engine.seekTo', 'rank $target autoplay=$autoplay');
    if (_disposed || cues.isEmpty) return;
    final clamped = target.clamp(0, cues.length - 1);
    _generation++;
    _playing = false;
    _stopFollowingProgress();
    _lineAbort?.complete();
    _resumeAt = null;
    releaseHold();
    _waitingForActor = false;
    _index = clamped;
    _played.removeWhere((id) {
      final at = cues.indexWhere((c) => cueIdOf(c) == id);
      return at >= clamped;
    });
    notifyListeners();
    await player.stop();
    unawaited(prime());
    if (autoplay) await play();
  }

  Future<void> replayCurrent() => seekTo(_index);

  /// Tapping a bubble. If it is the line currently sounding, the tap pauses it
  /// in place (the loop keeps the position, so a second tap resumes it); if it
  /// is the paused current line, it resumes; any other line is jumped to and
  /// starts. All three go through this one controller, so there is no second
  /// audio path to race with the loop.
  Future<void> toggleAt(int target) async {
    dlog('engine.toggleAt', 'target=$target index=$_index playing=$_playing');
    if (target == _index) {
      if (_playing) {
        await pause();
      } else {
        await play();
      }
      return;
    }
    await seekTo(target);
  }

  /// Changing the cast or the settings invalidates cached audio but never the
  /// current line: playback keeps going, new settings apply from the next line.
  void applySettings(RehearsalSettings next, {String? myRole}) {
    final wasHolding = _waitingForActor;
    settings = next;
    myRoleId = myRole;
    // A hold belongs to the mode that created it. If the new mode would not
    // have held this line, release it, or the app stays parked (and silent)
    // under a mode that says "read everything".
    if (wasHolding && (_index >= cues.length || shouldSpeak(cues[_index]))) {
      releaseHold();
    }
    notifyListeners();
  }

  Future<void> _runLoop(int generation) async {
    while (_playing && _index < cues.length && _generation == generation) {
      final cue = cues[_index];

      // ── The actor's line ───────────────────────────────────────────────
      // Unless the mode is a plain listen-through, the app does NOT speak my
      // line. It parks here, lights the bubble, and waits for me. This is the
      // difference between a rehearsal and a radio play.
      if (isMine(cue) && settings.myTurn != MyTurn.spoken) {
        _waitingForActor = true;
        _synthBusy = false;
        notifyListeners();
        onMyTurnStarted?.call(cue);
        final hold = Completer<void>();
        _hold = hold;
        await hold.future;
        _hold = null;
        _waitingForActor = false;
        if (_disposed || _generation != generation) return;
        if (!_playing) return;
        onLineFinished?.call(cue);
        _played.add(cueIdOf(cue));
        _index++;
        if (_index >= cues.length) {
          _playing = false;
          notifyListeners();
          return;
        }
        notifyListeners();
        unawaited(prime());
        continue;
      }

      _synthBusy = true;
      notifyListeners();

      final audio = await _ensureAudio(cue);
      _synthBusy = false;
      if (_disposed || _generation != generation) return;

      if (audio == null) {
        _index++;
        notifyListeners();
        continue;
      }

      notifyListeners();
      try {
        await player.setFilePath(audio.file.path);
      } on Object {
        // just_audio throws "Loading interrupted" when a load is superseded
        // (a pause, a seek, a dispose). That is a normal cancellation, not a
        // failure: the generation check below decides whether to carry on.
        if (_disposed || _generation != generation) return;
        _index++;
        continue;
      }
      if (_disposed || _generation != generation) return;

      // Wait only for `completed`. Never `idle`: the state subject replays its
      // last value, and after a pause that value is `idle`, so accepting it
      // made every line after a pause finish in a blink. `setFilePath` emits
      // `ready` first, so the stale value is overwritten before we listen.
      final finished = player.processingStateStream
          .firstWhere(
            (state) => state == ProcessingState.completed,
            orElse: () => ProcessingState.completed,
          )
          .timeout(
            audio.duration + const Duration(seconds: 10),
            onTimeout: () => ProcessingState.completed,
          )
          .catchError((Object _) => ProcessingState.completed);

      final resume = _resumeAt;
      _resumeAt = null;
      if (resume != null && resume > Duration.zero) {
        await player.seek(resume);
        if (_disposed || _generation != generation) return;
      }

      onLineStarted?.call(cue);
      unawaited(player.play());
      final abort = Completer<void>();
      _lineAbort = abort;
      await Future.any<void>([finished, abort.future]);
      _lineAbort = null;
      if (_disposed || _generation != generation) return;
      if (!_playing) return;
      if (abort.isCompleted) return;
      onLineFinished?.call(cue);
      _played.add(cueIdOf(cue));

      _index++;
      if (_index >= cues.length) {
        _playing = false;
        notifyListeners();
        return;
      }
      notifyListeners();
      unawaited(prime());
    }
  }

  Future<LineAudio?> _ensureAudio(ScriptCue cue) async {
    final id = _cueId(cue);
    final cached = _cache[id];
    if (cached != null) {
      _phases[id] = CuePhase.ready;
      return cached;
    }
    final pending = _waiters[id];
    if (pending != null) return pending.future;

    final completer = Completer<LineAudio?>();
    _waiters[id] = completer;
    _inFlight.add(id);
    _phases[id] = CuePhase.rendering;
    notifyListeners();
    try {
      final rendered = await _render(cue);
      if (_disposed) return null;
      if (rendered == null) {
        _phases[id] = CuePhase.ready;
        completer.complete(null);
        return null;
      }
      final audio = await _write(rendered, id);
      _cache[id] = audio;
      _phases[id] = CuePhase.ready;
      completer.complete(audio);
      notifyListeners();
      return audio;
    } on Object catch (error, stack) {
      dlog('engine.render', 'FAILED $id: $error\n$stack');
      _error = 'No se pudo generar la línea: $error';
      _phases[id] = CuePhase.failed;
      completer.complete(null);
      notifyListeners();
      return null;
    } finally {
      _inFlight.remove(id);
      _waiters.remove(id);
    }
  }

  /// Builds the engine [TtsVoice] for every assignment once (idempotent).
  ///
  /// Pocket voices are reference clips on disk, so this reads and decodes each
  /// cast voice a single time before the first line is rendered.
  Future<void> _resolveVoices() async {
    if (_resolving != null) return _resolving;
    _resolving = () async {
      for (final entry in _voices.entries) {
        if (_resolved.containsKey(entry.value.voiceId)) continue;
        _resolved[entry.value.voiceId] = await TtsVoice.resolve(
          pack,
          entry.value.option,
        );
      }
      if (!_resolved.containsKey(TtsVoice.none.id)) {
        _resolved[TtsVoice.none.id] = TtsVoice.none;
      }
    }();
    return _resolving;
  }

  /// The resolved engine voice for a speaker, defaulting to the narrator.
  TtsVoice _voiceFor(String? speakerId) {
    final assignment = _voices[speakerId] ?? _voices['narrator'];
    final id = assignment?.voiceId ?? TtsVoice.none.id;
    return _resolved[id] ?? TtsVoice.none;
  }

  /// Pocket TTS needs each line capitalized and closed with a period, or it
  /// garbles/drops the last word. The shipped 2.0.3 native library lacks that
  /// upstream fix, so it is done here. Other engines are fed the text as-is.
  String _prepareForEngine(String text) =>
      pack.engine == 'pocket' ? preparePocketTtsText(text) : text;

  Future<RenderedSpeech?> _render(ScriptCue cue) async {
    final block = cue.block;
    if (block is ScriptHeader) return null;
    await _resolveVoices();
    if (block is ScriptLine) {
      // Nothing to say: an empty line must never reach the native engine
      // (sherpa throws a C++ exception on empty text, which aborts).
      if (block.text.trim().isEmpty) return null;
      final assignment = _voices[block.speakerId] ?? _voices['narrator'];
      final spoken = _prepareForEngine(block.text);
      return tts.speak(
        text: spoken,
        voice: _voiceFor(block.speakerId),
        // Message override -> cog override -> script speed, then the
        // character's own tilt.
        speed: (speedFor(cue) * (assignment?.speed ?? 1.0)).clamp(0.6, 1.6),
        language: 'es',
        numSteps: pack.numSteps,
      );
    }
    if (block is StageDirection) {
      if (!settings.showDirections) return null;
      if (block.text.trim().isEmpty) return null;
      return tts.speak(
        text: _prepareForEngine(block.text),
        voice: _voiceFor('narrator'),
        speed: (speedFor(cue) * 0.98).clamp(0.6, 1.6),
        language: 'es',
        numSteps: pack.numSteps,
      );
    }
    return null;
  }

  /// One render per file path across every controller in the process. The
  /// script controller and the background warmer pre-render the same play; both
  /// used to write the same WAV at once, which truncated the line being played.
  static final Map<String, Future<LineAudio>> _pendingWrites = {};

  Future<LineAudio> _write(RenderedSpeech speech, String id) async {
    final dir = await _cacheDir();
    final path = '${dir.path}/$id.wav';
    final inFlight = _pendingWrites[path];
    if (inFlight != null) return inFlight;
    final future = _writeOne(speech, path);
    _pendingWrites[path] = future;
    try {
      return await future;
    } finally {
      _pendingWrites.remove(path);
    }
  }

  Future<LineAudio> _writeOne(RenderedSpeech speech, String path) async {
    final file = File(path);
    // Another controller (or a previous session) already produced this exact
    // cue/voice/speed: reuse the complete file instead of rewriting
    // it, so nothing can cut the copy a player may already have open.
    if (await file.exists()) {
      final length = await file.length();
      if (length > 44) {
        return LineAudio(file: file, duration: _durationFromWav(length));
      }
    }
    await writer.write(
      path: path,
      samples: speech.samples,
      sampleRate: speech.sampleRate,
    );
    return LineAudio(
      file: file,
      duration: Duration(
        milliseconds: (speech.samples.length / speech.sampleRate * 1000)
            .round(),
      ),
    );
  }

  Duration _durationFromWav(int byteLength) {
    final samples = (byteLength - 44) ~/ 2;
    return Duration(milliseconds: (samples / pack.sampleRate * 1000).round());
  }

  /// Overridable root for cached lines.
  Directory? cacheRoot;

  Future<Directory> _cacheDir() async {
    final support = cacheRoot ?? await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/lines/${script.id}');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// The speed a cue will actually be spoken at: this message's own override,
  /// then the cog's override, then the speed the script asks for.
  double speedFor(ScriptCue cue) {
    final block = cue.block;
    if (block is ScriptLine) {
      return block.speed ?? settings.speed ?? script.speed;
    }
    return settings.speed ?? script.speed;
  }

  /// Cache key. Everything that changes the produced audio is part of it —
  /// voice and speed — so a stale file can never be played: a changed input
  /// simply has a different key. No blanket invalidation needed.
  /// Bumped whenever the renderer changes in a way that alters the audio
  /// (text preparation, generation params). It is part of the cache key, so
  /// old, truncated files are never reused after such a change.
  static const _renderVersion = 'r4';

  String _cueId(ScriptCue cue) {
    final block = cue.block;
    final rawId = block.toJson()['id'] as String;
    final speed = speedFor(cue).toStringAsFixed(2);
    final voice = _voices[cue.speakerId ?? 'narrator']?.voiceId ?? 'v0';
    final base = '${_renderVersion}_${rawId}_${voice}_$speed';
    if (block is StageDirection) return '${base}_dir';
    return base;
  }

  Future<void> clearCache() async {
    _cache.clear();
    _phases.clear();
    _played.clear();
    final dir = await _cacheDir();
    if (await dir.exists()) await dir.delete(recursive: true);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _stopFollowingProgress();
    _lineAbort?.complete();
    for (final completer in _waiters.values) {
      if (!completer.isCompleted) completer.complete(null);
    }
    player.dispose();
    super.dispose();
  }
}
