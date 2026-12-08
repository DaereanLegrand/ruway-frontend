import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/debug/log.dart';
import '../../../core/design_tokens/app_colors.dart';
import '../../../core/design_tokens/app_sizes.dart';
import '../../../core/design_tokens/app_typography.dart';
import '../../../core/router/route_paths.dart';
import '../../../shared/ornaments/theatre_ornaments.dart';
import '../../../shared/widgets/app_header.dart';
import '../../../shared/widgets/app_spinner.dart';
import '../../../shared/widgets/glass_surface.dart';
import '../../models/model_manifest.dart';
import '../../models/providers/models_provider.dart';
import '../../script/domain/rehearsal_settings.dart';
import '../../script/domain/script_model.dart';
import '../../script/providers/library_provider.dart';
import '../cue_model.dart';
import '../playback_controller.dart';
import '../providers/voice_providers.dart';
import '../tts_engine.dart';
import '../widgets/rehearsal_sheet.dart';

/// The single reading/rehearsal screen.
///
/// It is a conversation: every line is a chat bubble, the line being played is
/// lit, and my own lines glow because it is my turn. There is no separate
/// "Leer" screen and "Ensayar" screen — the cog changes what is shown.
class ScriptScreen extends ConsumerStatefulWidget {
  const ScriptScreen({super.key, required this.playId, this.startCueId});

  final String playId;

  /// When set, the screen opens parked on this act/scene header's cue.
  final String? startCueId;

  @override
  ConsumerState<ScriptScreen> createState() => _ScriptScreenState();
}

class _ScriptScreenState extends ConsumerState<ScriptScreen> {
  PlaybackController? _controller;
  TtsEngine? _tts;

  /// Resolved once while the widget is mounted, so [dispose] can persist the
  /// session without touching `ref` after unmount.
  LibraryNotifier? _library;
  bool _loading = true;
  String? _error;
  String? _myRoleId;
  RehearsalSettings _settings = const RehearsalSettings();
  final _scroll = ScrollController();
  final _bubbleKeys = <String, GlobalKey>{};
  String? _litCueId;

  /// The cue the actor is currently delivering (the loop is parked on it).
  ScriptCue? _performingCue;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final t = dtimer('script.bootstrap');
    try {
      final manifest = await ref.read(modelManifestProvider.future);
      t('manifest loaded');
      final pack = manifest.byKind(ModelKind.tts);
      if (pack == null) throw StateError('Falta el modelo de voz.');
      final support = await TtsProbe.check(pack);
      if (!support.available) {
        throw StateError(
          support.reason ?? 'El motor de voz no está disponible.',
        );
      }
      t('probe ok');
      _library = ref.read(libraryProvider.notifier);
      final play = await ref.read(playProvider(widget.playId).future);
      if (play == null) throw StateError('Obra no encontrada.');
      t('play loaded');

      // Resume the last rehearsal: role, settings and line.
      _myRoleId = play.myRoleId;
      if (play.settingsJson != null) {
        _settings = RehearsalSettings.fromJson(play.settingsJson!);
      } else {
        _settings = const RehearsalSettings();
      }

      dlog('script.bootstrap', 'loading TTS engine in worker isolate');
      final tts = await WorkerTtsEngine.load(pack);
      t('TTS engine loaded (worker)');
      if (!mounted) {
        await tts.dispose();
        return;
      }

      final controller = PlaybackController(
        play: play,
        settings: _settings,
        myRoleId: _myRoleId,
        pack: pack,
        voices: ref.read(voiceLibraryProvider),
        tts: tts,
        player: JustAudioLinePlayer(),
        startCueId: widget.startCueId ?? play.lastCueId,
      );
      controller.addListener(_onPlayback);
      controller.onMyTurnStarted = _onMyTurnStarted;
      // Pick up anything rendered in a previous session before the first
      // frame, so a resumed script starts warm. Then render whatever is still
      // missing in the background and report the total progress.
      await controller.restore();
      t('restored cache');
      if (!mounted) return;
      setState(() {
        _tts = tts;
        _controller = controller;
        _loading = false;
      });
      t('screen ready');
      // Land on the starting cue (a resumed line or the chosen scene) once the
      // list has built.
      final startCue = controller.index < controller.cues.length
          ? controller.cues[controller.index]
          : null;
      _litCueId = startCue == null ? null : cueIdOf(startCue);
      _scrollToLit();
      unawaited(controller.warmUp());
    } on Object catch (error, stack) {
      dlog('script.bootstrap', 'FAILED: $error\n$stack');
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _loading = false;
      });
    }
  }

  /// The loop parked on my line: remember which cue is being performed so a
  /// tap can finish it.
  void _onMyTurnStarted(ScriptCue cue) {
    _performingCue = cue;
    if (mounted) setState(() {});
  }

  /// The actor finished their line: hand the turn back to the loop.
  void _finishMyTurn() {
    dlog('script.finishTurn', 'releasing hold (controller=${_controller != null})');
    final controller = _controller;
    if (controller == null) return;
    _performingCue = null;
    if (mounted) setState(() {});
    controller.releaseHold();
  }

  void _onPlayback() {
    if (!mounted) return;
    // currentOrNull: the listener also fires for the final notify, when the run
    // is past the last line and `current` would index out of range (which threw
    // a RangeError and painted Flutter's grey ErrorWidget).
    final cue = _controller?.currentOrNull;
    final id = cue == null ? null : cueIdOf(cue);
    if (id != _litCueId) {
      _litCueId = id;
      _scrollToLit();
    }
    setState(() {});
  }

  void _scrollToLit() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final key = _litCueId == null ? null : _bubbleKeys[_litCueId];
      final context = key?.currentContext;
      if (context == null) return;
      Scrollable.ensureVisible(
        context,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : AppDurations.normal,
        alignment: 0.35,
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    // Persist quietly. Capture the notifier synchronously here: `ref` must
    // never be used after the widget is unmounted, but the notifier object is
    // still safe to call.
    final controller = _controller;
    final notifier = _library;
    if (controller != null && notifier != null) {
      _persistSetupWith(notifier, controller, _myRoleId, _settings);
    }
    _controller?.releaseHold();
    _controller?.removeListener(_onPlayback);
    _controller?.dispose();
    // Disposal frees the worker isolate; fire-and-forget is fine here because
    // nothing else will use it after this screen is gone.
    unawaited(_tts?.dispose() ?? Future.value());
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _openSettings() async {
    final controller = _controller;
    final play = controller?.script;
    dlog('script.settings', 'opening (controller=${controller != null})');
    if (controller == null || play == null) return;
    final result = await showRehearsalSheet(
      context: context,
      play: play,
      settings: _settings,
      myRoleId: _myRoleId,
    );
    dlog(
      'script.settings',
      'sheet returned myRole=${result?.myRoleId} '
          'myTurn=${result?.settings.myTurn}',
    );
    if (result == null || !mounted) return;
    setState(() {
      _settings = result.settings;
      _myRoleId = result.myRoleId;
    });
    controller.applySettings(result.settings, myRole: result.myRoleId);
    await controller.clearCache();
    await _persistSetup(result.myRoleId, result.settings);
    unawaited(controller.restore());
    unawaited(controller.warmUp());
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: AppLoading(label: 'Preparando la obra…'));
    }
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Obra')),
        body: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _error!,
                style: AppTypography.bodyLarge.copyWith(color: AppColors.error),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: tlog('script.back', () => context.pop()),
                child: const Text('Volver'),
              ),
            ],
          ),
        ),
      );
    }

    final controller = _controller!;
    final play = controller.script;
    final myRoleId = _myRoleId;
    final index = controller.index;
    final litId = index < controller.cues.length
        ? cueIdOf(controller.cues[index])
        : null;

    return Scaffold(
      body: Stack(
        children: [
          // One curtain widget, shared with every other screen, pinned to the
          // true top edge and drawn behind the transparent header.
          const TopCurtain(),
          AppHeaderBar(
            showBack: true,
            onBack: tlog('script.back', () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go(RoutePaths.play(play.id));
              }
            }),
            title: play.title,
            maxLines: 1,
            actions: [
              AppHeaderIconButton(
                icon: Icons.tune_rounded,
                tooltip: 'Cómo ensayar',
                onPressed: tlog('script.settings', _openSettings),
              ),
            ],
            child: Column(
              children: [
                // Whole-script readiness: how much of the play already has
                // audio. It disappears once everything is rendered.
                _WarmUpBar(controller: controller),
                // The conversation fills the rest; the transport and its
                // footlights float over the last lines as frosted glass, so the
                // text visibly continues underneath instead of ending at a
                // black bar.
                Expanded(
                  child: Stack(
                    children: [
                      ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 170),
                        itemCount: controller.cues.length,
                        itemBuilder: (context, i) {
                          final cue = controller.cues[i];
                          final id = cueIdOf(cue);
                          final key = _bubbleKeys.putIfAbsent(
                            id,
                            () => GlobalKey(),
                          );
                          // Act and scene headers are always visible anchors,
                          // so tapping any scene in the playbill lands on its
                          // own heading — even a scene that has no lines yet.
                          if (cue.block is ScriptHeader) {
                            final header = cue.block as ScriptHeader;
                            return _HeaderLine(
                              key: key,
                              header: header,
                              isFirstOfAct: cue.isFirstOfAct,
                              onTap: tlog(
                                'script.tapHeader.$i',
                                () => controller.seekTo(i),
                              )!,
                            );
                          }
                          return _ChatBubble(
                            key: key,
                            cue: cue,
                            play: play,
                            settings: _settings,
                            myRoleId: myRoleId,
                            isLit: id == litId,
                            isMe:
                                myRoleId != null &&
                                cue.speakerId == myRoleId,
                            phase: controller.phaseOf(id),
                            ready: controller.isCueReady(i),
                            fill: controller.fillFor(id),
                            performing:
                                _performingCue != null &&
                                cueIdOf(_performingCue!) == id,
                            onTap: tlog(
                              'script.tapBubble.$i',
                              () => controller.toggleAt(i),
                            )!,
                            onPrepare: tlog(
                              'script.prepare.$i',
                              () => controller.prepare(i),
                            )!,
                            onFinishTurn: tlog(
                              'script.finishTurn',
                              _finishMyTurn,
                            )!,
                            onHold: cue.block is ScriptLine
                                ? tlog(
                                    'script.holdLine.$i',
                                    () => _openExpressionMenu(
                                      play,
                                      cue.block as ScriptLine,
                                    ),
                                  )
                                : null,
                          );
                        },
                      ),
                      // A plain vignette: transparent where it meets the
                      // conversation, darker toward the edge. The controls sit
                      // on it with no bar of their own.
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: BottomVignette(
                          height: 56,
                          strength: 0.9,
                          child: _Transport(
                            controller: controller,
                            performing: _performingCue != null,
                            onFinishTurn: _finishMyTurn,
                            footlights: controller.level,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Writes role + settings (and the current line) back to the play so leaving
  /// the screen no longer loses "who am I, what mode".
  Future<void> _persistSetup(String? roleId, RehearsalSettings settings) async {
    final controller = _controller;
    if (controller == null) return;
    await _persistSetupWith(
      ref.read(libraryProvider.notifier),
      controller,
      roleId,
      settings,
    );
  }

  /// Persists via an already-resolved [notifier] so it is safe in `dispose`
  /// (no `ref` access after unmount).
  Future<void> _persistSetupWith(
    LibraryNotifier notifier,
    PlaybackController controller,
    String? roleId,
    RehearsalSettings settings,
  ) async {
    final play = controller.script;
    final cue = controller.index < controller.cues.length
        ? controller.cues[controller.index]
        : null;
    final updated = play.withRehearsal(
      myRoleId: roleId,
      settingsJson: settings.toJson(),
      lastCueId: cue == null ? null : cueIdOf(cue),
    );
    await notifier.save(updated);
  }

  /// Long-press a message: its delivery tags and, when it needs to differ from
  /// the script, its own speed.
  Future<void> _openExpressionMenu(Play play, ScriptLine line) async {
    final controller = _controller;
    final result = await showModalBottomSheet<_LineEdit>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _LineSheet(
        line: line,
        scriptSpeed: play.speed,
        effectiveSpeed: line.speed ?? play.speed,
      ),
    );
    if (result == null || !mounted) return;

    var updated = play.withExpression(
      line.id,
      result.tags.toList(growable: false),
    );
    updated = updated.withLineSpeed(line.id, result.speed);
    await ref.read(libraryProvider.notifier).save(updated);

    if (controller == null) return;
    await controller.clearCache();
    await controller.restore();
    if (mounted) setState(() {});
    unawaited(controller.warmUp());
  }
}

/// What the long-press sheet returns for one message.
class _LineEdit {
  const _LineEdit({required this.tags, required this.speed});

  final Set<String> tags;

  /// Null = inherit the script's speed.
  final double? speed;
}

/// A slim bar under the header reporting how much of the script is rendered.
///
/// The pre-render starts the moment the cast and the model are known, so this
/// is the only place the user sees it happen. When the whole play is cached it
/// renders nothing.
class _WarmUpBar extends StatelessWidget {
  const _WarmUpBar({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final progress = controller.warmUpProgress;
    if (progress >= 1) return const SizedBox.shrink();
    final percent = (progress * 100).round();
    return Semantics(
      label: 'Preparando la voz: $percent por ciento',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  controller.warming ? 'Preparando la voz' : 'Voz preparada',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.muted,
                  ),
                ),
                const Spacer(),
                Text(
                  '$percent %',
                  style: AppTypography.metric.copyWith(
                    fontSize: 11,
                    color: AppColors.gilt,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 2,
                backgroundColor: AppColors.hairline,
                color: AppColors.gilt,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// An act/scene heading, two centred lines:
///
/// ```
///         ACTO I · ESCENA 1
///       EL REGRESO A MESINA
/// ```
///
/// The labels (`ACTO`/`ESCENA`) share a line; the scene's own name drops to a
/// second line, larger and a shade darker than the labels so the title reads
/// as the subject and the numbers as its address. No bubble: a heading is
/// structure, not speech.
class _HeaderLine extends StatelessWidget {
  const _HeaderLine({
    super.key,
    required this.header,
    required this.isFirstOfAct,
    required this.onTap,
  });

  final ScriptHeader header;

  /// The act heading gets a little more air above it than a scene heading.
  final bool isFirstOfAct;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = header.title.trim();
    final isAct = header.isAct;
    // A scene heading is indented and one size down from the act heading, so
    // the structure reads: ACTO I, then each ESCENA beneath it.
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, isAct && isFirstOfAct ? 22 : 16, 20, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isAct)
              Row(
                children: [
                  const Expanded(child: _Rule()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      header.label,
                      style: AppTypography.playMeta.copyWith(
                        fontFamily: AppTypography.poltawski,
                        fontSize: 14,
                        letterSpacing: 1.4,
                        fontWeight: FontWeight.w700,
                        color: AppColors.gilt,
                      ),
                    ),
                  ),
                  const Expanded(child: _Rule()),
                ],
              )
            else
              Text(
                header.label,
                style: AppTypography.playMeta.copyWith(
                  fontFamily: AppTypography.poltawski,
                  fontSize: 12,
                  letterSpacing: 1.0,
                  fontWeight: FontWeight.w600,
                  color: AppColors.gilt,
                ),
              ),
            if (title.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                title,
                textAlign: isAct ? TextAlign.center : TextAlign.start,
                style: AppTypography.playMeta.copyWith(
                  fontFamily: AppTypography.poltawski,
                  fontSize: isAct ? 17 : 15,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w700,
                  color: AppColors.giltMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A thin gilt rule used beside the act label.
class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) {
    return Container(height: 1, color: AppColors.gilt.withValues(alpha: 0.4));
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({
    super.key,
    required this.cue,
    required this.play,
    required this.settings,
    required this.myRoleId,
    required this.isLit,
    required this.isMe,
    required this.onTap,
    required this.onPrepare,
    this.onHold,
    this.phase = CuePhase.missing,
    this.ready = false,
    this.fill = 0,
    this.performing = false,
    this.onFinishTurn,
  });

  final ScriptCue cue;
  final Play play;
  final RehearsalSettings settings;
  final String? myRoleId;
  final bool isLit;
  final bool isMe;

  final VoidCallback onTap;
  final VoidCallback onPrepare;
  final VoidCallback? onHold;

  /// Whether this line's audio is cached, being rendered, or failed.
  final CuePhase phase;

  /// Whether this line's audio already exists. When false, a dark veil covers
  /// the bubble so it is obvious which lines are still being rendered.
  final bool ready;

  /// 0…1 how much of this line has been heard. Painted as a left-to-right wash
  /// in the character's colour; it replaces the per-line play symbol.
  final double fill;

  /// The loop is parked on this line: it is the actor's turn right now.
  final bool performing;
  final VoidCallback? onFinishTurn;

  bool get _isDirection => cue.block is StageDirection;

  @override
  Widget build(BuildContext context) {
    if (_isDirection && !settings.showDirections) {
      return const SizedBox.shrink();
    }

    final swatch = AppColors.castSwatchFor(
      _isDirection ? 0 : _colorIndex(cue.speakerId, play),
    );
    final castColor = _isDirection ? AppColors.parchmentMuted : swatch.outline;

    // My own bubble is inverted: there is no cast colour on it. White outline,
    // white name, transparent background, white progress wash. Everyone else
    // keeps their character: a dark fill and that character's pastel outline.
    final color = isMe ? AppColors.ownBubbleInk : castColor;
    final unplayedFill = isMe ? Colors.transparent : swatch.unplayed;
    final playedFill = isMe
        ? AppColors.ownBubbleInk.withValues(alpha: AppColors.ownBubblePlayedTint)
        : swatch.played;

    final name = _isDirection
        ? null
        : (play.characterById(cue.speakerId ?? '')?.name ?? cue.speakerId);

    final reveals =
        _isDirection ||
        settings.revealsTextOf(lineId: cue.speakerId ?? '', myRoleId: myRoleId);
    // While it is my turn the line must be readable even in hidden-text modes:
    // I cannot say a line I am not allowed to see.
    final text = reveals || performing ? cue.text : '';

    if (_isDirection) {
      return GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: AnimatedContainer(
            duration: AppDurations.fast,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: isLit
                  ? AppColors.parchmentMuted.withValues(alpha: 0.10)
                  : Colors.transparent,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Text(
              settings.revealsTextOf(lineId: 'direction', myRoleId: myRoleId)
                  ? cue.text
                  : '· · ·',
              textAlign: TextAlign.center,
              style: AppTypography.direction.copyWith(
                color: isLit ? AppColors.parchment : AppColors.muted,
              ),
            ),
          ),
        ),
      );
    }

    final radii = BorderRadius.only(
      topLeft: const Radius.circular(14),
      topRight: const Radius.circular(14),
      bottomLeft: Radius.circular(isMe ? 14 : 4),
      bottomRight: Radius.circular(isMe ? 4 : 14),
    );

    // The bubble itself carries the wash; the chat gutter stays outside it, so
    // the colour block is exactly the bubble on both sides (a left bubble used
    // to paint its wash across the 44 pt gutter and the right one did not).
    Widget bubble = GestureDetector(
      onTap: onTap,
      onLongPress: onHold,
      child: Stack(
        children: [
          Positioned.fill(
            child: _FillWash(
              fill: fill,
              unplayed: unplayedFill,
              played: playedFill,
              isMe: isMe,
              animate: !MediaQuery.disableAnimationsOf(context),
            ),
          ),
          AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : AppDurations.fast,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            decoration: BoxDecoration(
              // Always transparent: the wash behind owns the bubble's fill, in
              // every state. An opaque fill here used to cover a finished or
              // unplayed line's colour, so the wash only showed on the lit one.
              color: Colors.transparent,
              borderRadius: radii,
              border: Border.all(
                // The character's pastel is the outline of that bubble; mine is
                // always white. The lit line's outline is full strength.
                color: isMe
                    ? AppColors.ownBubbleInk
                    : isLit
                    ? castColor
                    : castColor.withValues(alpha: 0.55),
                width: isMe ? 1 : (isLit ? 0.9 : 0.6),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (settings.showSpeakers) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name ?? '',
                          style: AppTypography.characterName.copyWith(
                            color: color,
                            fontSize: 14,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ),
                      if (isMe && isLit)
                        Text(
                          'TU TURNO',
                          style: AppTypography.overline.copyWith(
                            color: color,
                            fontSize: 9,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                ],
                Text(
                  text.isEmpty ? '' : text,
                  style: AppTypography.speech.copyWith(
                    fontSize: 16,
                    color: reveals || performing
                        ? AppColors.parchment
                        : AppColors.parchmentMuted,
                  ),
                ),
                // Hidden text is still useful text: a prompter cue (the last few
                // words) rather than a row of dots, which tells an actor nothing.
                if (!reveals && !performing)
                  Text(
                    settings.text == TextVisibility.none
                        ? _promptCue(cue.text)
                        : '…',
                    style: AppTypography.direction.copyWith(
                      color: AppColors.parchmentMuted,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                const SizedBox(height: 6),
                // The bubble's own affordance. While the voice for this line is
                // being generated it IS the spinner — no dead play button. The
                // actor's turn is released from the transport, never from here.
                if (!performing &&
                    (phase == CuePhase.rendering ||
                        phase == CuePhase.queued ||
                        phase == CuePhase.failed))
                  Row(
                    children: [
                      // No per-line play symbol: the bubble IS the control, and its
                      // fill shows progress. Only a genuine wait (or a failure) gets
                      // an affordance here.
                      if (phase == CuePhase.rendering ||
                          phase == CuePhase.queued)
                        _BubbleAction(
                          phase: phase,
                          color: color,
                          isLit: isLit,
                          onTap: onTap,
                          onPrepare: onPrepare,
                        )
                      else if (phase == CuePhase.failed)
                        _BubbleAction(
                          phase: phase,
                          color: color,
                          isLit: isLit,
                          onTap: onTap,
                          onPrepare: onPrepare,
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    // A line whose audio does not exist yet is veiled: a dark scrim over the
    // whole bubble (text excluded from nothing — it is a plain overlay), so the
    // list itself shows what the warm-up still has to render.
    if (!ready) {
      bubble = Stack(
        children: [
          bubble,
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.bubblePendingVeil,
                  borderRadius: radii,
                  border: Border.all(
                    color: AppColors.border.withValues(alpha: 0.6),
                    width: 0.6,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    // The actor's turn is acknowledged by a small fixed check in a reserved
    // gutter slot, never by a button inside the text: the slot exists for every
    // one of my bubbles, so the check appearing never reflows the line. Gone
    // entirely when the mode has nothing to acknowledge (plain listening),
    // green once the line is done, grey until then.
    final needsFinish = settings.myTurn != MyTurn.spoken;

    final Widget body = !isMe
        ? bubble
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: _checkSlotWidth,
                child: needsFinish
                    ? Padding(
                        padding: const EdgeInsets.only(top: _checkTop),
                        child: Center(
                          child: Semantics(
                            container: true,
                            button: true,
                            label: fill >= 1
                                ? 'Línea terminada'
                                : 'Terminar mi línea',
                            child: InkWell(
                              onTap: fill >= 1 ? null : onFinishTurn,
                              customBorder: const CircleBorder(),
                              child: SizedBox.square(
                                dimension: 24,
                                child: Icon(
                                  Icons.check_rounded,
                                  size: 16,
                                  color: fill >= 1
                                      ? AppColors.success
                                      : AppColors.muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    : null,
              ),
              Expanded(child: bubble),
            ],
          );

    // The halo: only the line being played glows, and my own line glows twice
    // as hard because that is the cue the actor has to react to. It hugs the
    // bubble itself, so the glow (like the wash) never spills into the gutter.
    final lit = isLit
        ? TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.0, end: 1.0),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : AppDurations.normal,
            builder: (context, t, child) => DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: 0.10 * t),
                    blurRadius: 26 * t,
                    spreadRadius: 6 * t,
                  ),
                ],
              ),
              child: child,
            ),
            child: body,
          )
        : body;

    return Padding(
      padding: EdgeInsets.only(
        left: isMe ? _chatGutter - _checkSlotWidth : 0,
        right: isMe ? 0 : _chatGutter,
        bottom: 8,
      ),
      child: lit,
    );
  }

  /// Width the turn check owns. Reserved on every one of my bubbles so the
  /// bubble width (and therefore the text) never moves when it appears.
  static const double _checkSlotWidth = 28;

  /// How far down the slot the check sits, so it lines up with the first line.
  static const double _checkTop = 2;

  static const double _chatGutter = 44;

  /// A character's position in the speaking cast; -1 (unknown speaker) folds
  /// into the first swatch. Bounds are enforced by [AppColors.castSwatchFor],
  /// which wraps, so this can safely return the raw position for any cast size.
  static int _colorIndex(String? speakerId, Play play) {
    if (speakerId == null) return 0;
    return play.speakingCast.indexWhere((c) => c.id == speakerId);
  }
}

/// The last few words of a line, as a prompter feed instead of a row of dots.
String _promptCue(String text, {int words = 4}) {
  final tokens = text
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .split(' ')
      .where((w) => w.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return text;
  if (tokens.length <= words) return tokens.join(' ');
  return '… ${tokens.sublist(tokens.length - words).join(' ')}';
}

/// The line's progress, painted as a background that fills from left to right.
///
/// It replaces the per-line play symbol entirely. Another character's bubble is
/// a dark fill before it plays and a stronger dark fill once it has; my own
/// bubble is inverted — transparent, with a white sweep — so it reads as "me"
/// without borrowing a cast colour. The two fills come from the character's
/// [AppColors.castSwatchFor] swatch (`unplayed` / `played`), never computed here.
class _FillWash extends StatelessWidget {
  const _FillWash({
    required this.fill,
    required this.unplayed,
    required this.played,
    required this.isMe,
    required this.animate,
  });

  /// 0…1 how much of the line has been heard.
  final double fill;

  /// The bubble before the sweep reaches it.
  final Color unplayed;

  /// The part of the bubble the sweep has reached.
  final Color played;
  final bool isMe;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final fraction = fill.clamp(0.0, 1.0);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: fraction),
      // Live position already arrives throttled (~25 Hz) from the controller,
      // so the sweep is drawn on that cadence and only the jump to a settled
      // state (0 or 1) animates.
      duration: !animate || fraction > 0 && fraction < 1
          ? Duration.zero
          : AppDurations.fast,
      builder: (context, value, _) {
        return ClipRRect(
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(14),
            topRight: const Radius.circular(14),
            bottomLeft: Radius.circular(isMe ? 14 : 4),
            bottomRight: Radius.circular(isMe ? 4 : 14),
          ),
          child: Stack(
            children: [
              Positioned.fill(child: ColoredBox(color: unplayed)),
              // Left-to-right sweep: the leading edge is where playback is.
              Positioned.fill(
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: value,
                  child: ColoredBox(color: played),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The per-message affordance: synthesising → spinner, ready → play, failed →
/// retry. Also shows a per-message speed badge when it differs from the script.
class _BubbleAction extends StatelessWidget {
  const _BubbleAction({
    required this.phase,
    required this.color,
    required this.isLit,
    required this.onTap,
    required this.onPrepare,
  });

  final CuePhase phase;
  final Color color;
  final bool isLit;
  final VoidCallback onTap;
  final VoidCallback onPrepare;

  @override
  Widget build(BuildContext context) {
    if (phase == CuePhase.rendering || phase == CuePhase.queued) {
      return Semantics(
        label: 'Generando la voz',
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppSpinner(
              size: 14,
              strokeWidth: 1.8,
              color: color.withValues(alpha: 0.9),
            ),
            const SizedBox(width: 8),
            Text(
              'Generando voz…',
              style: AppTypography.bodySmall.copyWith(
                color: color.withValues(alpha: 0.9),
                fontSize: 11,
              ),
            ),
          ],
        ),
      );
    }
    if (phase == CuePhase.failed) {
      return Semantics(
        button: true,
        label: 'Reintentar la voz',
        child: InkWell(
          onTap: onPrepare,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.refresh_rounded,
                size: 15,
                color: AppColors.error,
              ),
              const SizedBox(width: 6),
              Text(
                'Reintentar',
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.error,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      );
    }
    // Ready (or not yet generated but cached plan exists): a quiet play glyph.
    return Semantics(
      button: true,
      label: isLit ? 'Reproduciendo' : 'Escuchar esta línea',
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        // 44pt target around a 16pt glyph.
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(
            isLit ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded,
            size: 18,
            color: isLit ? color : AppColors.parchmentMuted,
          ),
        ),
      ),
    );
  }
}

class _Transport extends StatelessWidget {
  const _Transport({
    required this.controller,
    required this.performing,
    required this.onFinishTurn,
    required this.footlights,
  });

  final PlaybackController controller;

  /// The loop is parked on the actor's line.
  final bool performing;
  final VoidCallback onFinishTurn;

  /// 0…1 audio level for the footlights under the controls.
  final double footlights;

  @override
  Widget build(BuildContext context) {
    final canPlay = !controller.atEnd;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        child: Column(
          children: [
            if (controller.synthesizing)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'Preparando la voz…',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.muted,
                  ),
                ),
              ),
            // Symmetric: the two outer utilities hug the edges, and the three
            // playback controls sit as one group in the exact centre.
            Row(
              children: [
                _CircleButton(
                  icon: Icons.replay_rounded,
                  semanticLabel: 'Repetir esta línea',
                  onTap: tlog('transport.replay', () => controller.replayCurrent()),
                ),
                const Spacer(),
                _CircleButton(
                  icon: Icons.skip_previous_rounded,
                  semanticLabel: 'Línea anterior',
                  onTap: controller.index > 0
                      ? tlog(
                          'transport.prev',
                          () => controller.seekTo(controller.index - 1),
                        )
                      : null,
                ),
                const SizedBox(width: 12),
                // The one big control. While the loop waits on my line it is
                // "Terminé": the only thing I need mid-scene.
                if (performing)
                  _CircleButton(
                    icon: Icons.check_rounded,
                    size: 62,
                    filled: true,
                    semanticLabel: 'Terminé mi línea',
                    onTap: tlog('transport.finishTurn', onFinishTurn),
                  )
                else
                  _CircleButton(
                    icon: controller.playing
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 62,
                    filled: true,
                    semanticLabel: controller.playing ? 'Pausa' : 'Reproducir',
                    onTap: !canPlay
                        ? null
                        : tlog(
                            controller.playing
                                ? 'transport.pause'
                                : 'transport.play',
                            () => controller.playing
                                ? controller.pause()
                                : controller.play(),
                          ),
                  ),
                const SizedBox(width: 12),
                _CircleButton(
                  icon: Icons.skip_next_rounded,
                  semanticLabel: 'Línea siguiente',
                  onTap: controller.index < controller.cues.length - 1
                      ? tlog(
                          'transport.next',
                          () => controller.seekTo(controller.index + 1),
                        )
                      : null,
                ),
                const Spacer(),
                // The right slot mirrors the replay button, keeping the group
                // centred. The settings cog lives in the header.
                const SizedBox(width: 46),
              ],
            ),
            // The footlights sit directly under the controls, inside the same
            // safe area, so there is no dead gap between them and the buttons.
            const SizedBox(height: 4),
            Footlights(level: footlights),
          ],
        ),
      ),
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    required this.onTap,
    required this.semanticLabel,
    this.size = 46,
    this.filled = false,
  });

  final IconData icon;
  final VoidCallback? onTap;

  /// What VoiceOver says; an icon-only control with no label is unusable.
  final String semanticLabel;

  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      child: Material(
        color: filled
            ? (enabled ? AppColors.gilt : AppColors.stageInkAlt)
            : Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              icon,
              size: size * 0.5,
              color: filled
                  ? (enabled ? AppColors.stageInk : AppColors.muted)
                  : (enabled ? AppColors.parchment : AppColors.muted),
            ),
          ),
        ),
      ),
    );
  }
}

class _LineSheet extends StatefulWidget {
  const _LineSheet({
    required this.line,
    required this.scriptSpeed,
    required this.effectiveSpeed,
  });

  final ScriptLine line;
  final double scriptSpeed;
  final double effectiveSpeed;

  @override
  State<_LineSheet> createState() => _LineSheetState();
}

class _LineSheetState extends State<_LineSheet> {
  late final Set<String> _tags = {...widget.line.expression};
  late double _speed = widget.effectiveSpeed;
  late bool _overridden = widget.line.speed != null;

  static const _options = [
    ('laugh', 'Risa', Icons.sentiment_very_satisfied_rounded),
    ('breath', 'Respiración', Icons.air_rounded),
    ('sigh', 'Suspiro', Icons.sentiment_dissatisfied_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ajustar el mensaje',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text(
              '«${widget.line.text}»',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodyMedium.copyWith(
                color: AppColors.muted,
                fontStyle: FontStyle.italic,
              ),
            ),
            const SizedBox(height: 16),

            Text(
              'EXPRESIÓN',
              style: AppTypography.overline.copyWith(color: AppColors.muted),
            ),
            for (final (tag, label, icon) in _options)
              CheckboxListTile(
                value: _tags.contains(tag),
                onChanged: (on) {
                  dlog('tap', 'lineSheet.expression.$tag($on)');
                  setState(() {
                    if (on == true) {
                      _tags.add(tag);
                    } else {
                      _tags.remove(tag);
                    }
                  });
                },
                contentPadding: EdgeInsets.zero,
                activeColor: AppColors.gilt,
                secondary: Icon(icon, color: AppColors.gilt),
                title: Text(label, style: AppTypography.bodyLarge),
                subtitle: Text(
                  '<$tag>',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.muted,
                    fontFamily: 'monospace',
                  ),
                ),
              ),

            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  'VELOCIDAD DE ESTE MENSAJE',
                  style: AppTypography.overline.copyWith(
                    color: AppColors.muted,
                  ),
                ),
                const Spacer(),
                Text(
                  _overridden
                      ? '${_speed.toStringAsFixed(2)}×'
                      : '${widget.scriptSpeed.toStringAsFixed(2)}× (guion)',
                  style: AppTypography.metric.copyWith(
                    color: _overridden ? AppColors.gilt : AppColors.muted,
                  ),
                ),
              ],
            ),
            Slider(
              value: _speed,
              min: 0.6,
              max: 1.6,
              divisions: 20,
              onChanged: tlogValue<double>(
                'lineSheet.speed',
                (v) => setState(() {
                  _speed = v;
                  _overridden = true;
                }),
              ),
            ),
            if (_overridden)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: tlog('lineSheet.resetSpeed', () {
                    setState(() {
                      _overridden = false;
                      _speed = widget.scriptSpeed;
                    });
                  }),
                  icon: const Icon(Icons.undo_rounded, size: 16),
                  label: const Text('Usar la velocidad del guion'),
                ),
              ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: tlog('lineSheet.save', () {
                  dlog(
                    'lineSheet.save',
                    'tags=$_tags speed=${_overridden ? _speed : null}',
                  );
                  Navigator.of(context).pop(
                    _LineEdit(tags: _tags, speed: _overridden ? _speed : null),
                  );
                }),
                child: const Text('Guardar'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
