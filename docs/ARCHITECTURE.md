# Architecture

```
lib/
  core/
    design_tokens/   colors, typography, spacing, durations
    theme/           the single dark "stage" theme
    router/          go_router routes (flat: library → playbill → script)
    repositories/    play_repository (one JSON file per play, atomic writes)
  features/
    library/         library screen, playbill, voice assignment
    script/domain/   parser, scorer, language detector, rehearsal settings
    models/          manifest, downloader, first-launch dialog, notifications
    speech/          TTS, ASR, playback controller, mic session, cue model
    settings/        settings + diagnostics
  shared/ornaments/  painted theatre chrome and the download rings
  shared/widgets/    display text, the bottom vignette
```

## The one important invariant

Playback has **one loop** (`PlaybackController._runLoop`) and it only stops for
three reasons: the line finished, the user paused, or the user jumped. Every
other event — rebuild, settings change, next-line synthesis, mic result — is
explicitly *not* a reason to stop. The old implementation subscribed to the
player's completion state after starting it, so a line that completed early was
missed and the loop skipped ahead, truncating lines 2, 3 and 4. Both fixes are
pinned by `test/playback_controller_test.dart`.

## Speech

- Voice: Supertonic 3 int8 via sherpa-onnx `OfflineTts`.
- Ears: NeMo FastConformer CTC ES int8 via sherpa-onnx `OfflineRecognizer`.
- Both CPU, 2 threads. No CoreML/NNAPI claim: the published binaries do not
  implement those operators (sherpa-onnx issue #2443).

Numbers and the rejected candidates are in `BENCHMARK.md`.

## §type — the type scale and its faces

Every family is registered in `pubspec.yaml` and exposed as a token in
`AppTypography`; no screen names a font string.

| Token | Family | Where |
|---|---|---|
| `poltawski` | Poltawski Nowy | play titles, act/scene headings — the theatre voice |
| `barlow` | Barlow Condensed | `overline` eyebrows and `playMeta` (`3 ACTOS · 1 ESCENA · 66 LÍNEAS`) |
| `chivo` | Chivo | `characterName` in bubbles and cast chips |
| `kumbh` | Kumbh Sans | `labelLarge` / `labelMedium` — buttons and chips |
| `inter` | Inter | running copy and speech |
| `quicksand` | Quicksand | stage directions and asides |

`AppTypography.playfair` is retained as an alias for `poltawski`, so call sites
written against the old name keep working. Each family ships its OFL text in
`assets/fonts/OFL-*.txt`.

## §fill — the per-line progress wash

There is no per-line play symbol. A line's bubble is the control, and its
background reports progress: it fills left→right.

- Another character's bubble has a **dark** fill and its pastel as the outline.
  Before the line plays the fill is `AppColors.castBubbleUnplayed[n]`; the part
  the sweep has reached is `AppColors.castBubblePlayed[n]`. Both lists live in
  `app_colors.dart`, indexed like `castPastels`; change them there, never
  inline. The pair is measured so the speech stays legible on both ends and the
  sweep boundary is ≥2:1 in every cast colour.
- The pastel is never the fill: it is the outline (0.9 pt on the lit line,
  0.6 pt otherwise). That is why the palette keeps the pastels at all. The
  played fill is deliberately between the unplayed one and black: darker than
  the unplayed state, lighter than the page — that is the sweep's whole point.
- My own bubble is inverted: transparent background (the page shows through),
  a white 1.6 pt outline, and the character name in white. Its progress wash is
  white at α0.18 (`AppColors.ownBubblePlayedTint`), never a cast colour — that
  is how "mine" is distinguishable from every cast colour.
- A finished line keeps the played tint (`PlaybackController.fillFor` returns
  1); a line ahead of the cursor stays at the unplayed tint; the current line
  animates between them as its audio position moves.
- Seeking backwards un-fills the lines that are ahead again.
- A bubble whose audio does not exist yet is covered by
  `AppColors.bubblePendingVeil`. Headers and any line the mode leaves to the
  actor are never veiled: there is nothing to render for them.

## §headers — the play's title and its headings

The playbill is the play's own name, nothing else: no eyebrow above it.

- Title: `play.title.toUpperCase()`, centred, 40 pt `displayLarge`
  (Poltawski Nowy), `maxLines: 2`, ellipsised rather than shrunk mid-word.
- Under it, one meta line in `playMeta` (Barlow Condensed, caps, `gilt`):
  `N ACTO(S) · N ESCENA(S) · N LÍNEA(S)`.

The script repeats that address, but per act/scene and without a bubble:

- The act and its first scene share one centred `gilt` line
  (`ACTO I · ESCENA 1`), and the scene's name sits on a second line directly
  below it — larger (15 pt vs 12 pt) and darker (`AppColors.giltMuted`) so the
  subject reads before its numbers.
- The scene header that follows renders `SizedBox.shrink()`: the act already
  printed it, so a script never shows the pair twice.
- A heading is structure, not speech: it is never spoken, never veiled, and
  never a bubble.

## §chrome — the curtain and the bottom vignette

Two ornaments frame every screen; neither is a bar.

- **`TopCurtain`** (`shared/ornaments/theatre_ornaments.dart`) is the scalloped
  valance pinned to the true top edge — `Positioned(top: 0)` with its own
  `SafeArea`, so it reaches above the header and under the dynamic island. It is
  decoration: `IgnorePointer`, and every screen stacks it *behind* a transparent
  header. Library, playbill and script all use this one widget; never place a
  `ScallopedValance` in a column.
- **`BottomVignette`** (`shared/widgets/glass_surface.dart`) puts the transport
  controls on a plain ink gradient — transparent where it meets the conversation
  and dark at the screen edge. Because it has no bar of its own, the last lines
  fade into the controls instead of being cut by a black strip. The list keeps
  bottom padding equal to the vignette plus the controls, so every line can
  still be scrolled fully into view.

## §tts — when the audio is produced

Speech is synthesised on demand and cached; nothing is pre-generated by the
model download.

- **On open** the screen calls `PlaybackController.restore()`: one directory
  listing of `ApplicationSupport/lines/<playId>/` repopulates the in-memory
  cache from the WAVs a previous session left, so a resumed script is warm.
- **Immediately after**, `warmUp()` renders every cue the run will speak, in
  order, reporting `warmUpProgress` (ready / total). The header shows it as a
  percentage and a bar; bubbles that still lack audio get the veil.
- **Playback** never waits for a line it can already read: `play()` uses the
  cache, `prime()` tops up ±ahead as a safety net.
- **Persistence**: the WAVs live in ApplicationSupport and survive relaunch.
  The cache key (`_cueId`) includes the line id, the voice id, the speed and
  the expression tags, so changing any input yields a different file and no
  stale audio can ever be played — invalidation is by key, not by deleting.
- **The cast is fixed first**: `showVoiceSetupSheet` asks once (randomise or
  set by hand) before the script opens, so the pre-render uses final voices.
- Synthesising one line is the sherpa-onnx `OfflineTts` call; it is serialized
  inside `SupertonicTts` because the native engine is not re-entrant.
