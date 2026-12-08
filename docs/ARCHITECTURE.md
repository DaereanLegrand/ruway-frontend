# Architecture

```
lib/
  core/
    debug/           the one logger: dlog / dtimer / tlog interaction wrappers
    design_tokens/   colors, typography, spacing, durations
    theme/           the single dark "stage" theme
    router/          go_router routes (library → playbill → script, settings)
    repositories/    play_repository (one JSON file per play, atomic writes)
  features/
    library/         library screen (home), playbill (play screen), voice profiles
    script/domain/   parser, language detector, rehearsal settings, play model
    models/          voice manifest, bundled-pack store (materialize), providers
    speech/          TTS, voice preview (worker isolate), playback controller,
                     cue model, cast sheet, rehearsal sheet, script screen
    settings/        settings, diagnostics, licenses (attribution)
  shared/ornaments/  painted theatre chrome
  shared/widgets/    app_header (floating), app_spinner, display_text, vignette
```

## The one important invariant

Playback has **one loop** (`PlaybackController._runLoop`) and it only stops for
three reasons: the line finished, the user paused, or the user jumped. Every
other event — rebuild, settings change, next-line synthesis — is
explicitly *not* a reason to stop. The old implementation subscribed to the
player's completion state after starting it, so a line that completed early was
missed and the loop skipped ahead, truncating lines 2, 3 and 4. Both fixes are
pinned by `test/playback_controller_test.dart`.

## Speech

- Voice: Pocket TTS `spanish` (kyutai fp32 ONNX) via sherpa-onnx `OfflineTts`'s
  `pocket` engine. Bundled in the app (`assets/models/pocket-es/`), materialized
  into ApplicationSupport (`ModelDownloader.materialize`). The `.onnx` weights
  and reference `.wav`s are **not** in git — the repo keeps the manifest,
  `checksums.sha256` and the recipe; the pack ships in the build artifact.
- **A voice is a reference clip.** `VoiceOption.reference` points at a bundled
  WAV; `TtsVoice` decodes it (pure Dart, `WavWriter.decode`) into the
  `referenceAudio` sherpa clones from. There is no speaker index.
- Execution provider prefers CoreML (iOS) / NNAPI (Android); the worker retries
  on CPU if the device EP refuses an operator, and reports the provider it
  actually loaded.
- **All native speech work runs in a worker isolate.** Loading the engine and
  every `generateWithConfig` call happen in one long-lived isolate
  (`lib/features/speech/tts_worker.dart`, `TtsWorkerHandle`); the UI isolate only
  awaits replies. Both playback (`WorkerTtsEngine`) and voice audition
  (`VoicePreviewer`) share this design — the engine is not re-entrant, so each
  handle serialises jobs. This is what keeps the UI from freezing while the
  script warms up (the "Preparando la voz" bar advances smoothly and spinners
  animate). A debug `[heartbeat]` proves the UI isolate keeps ticking.
- WAVs are encoded in **pure Dart** (`lib/features/speech/wav_writer.dart`), not
  via sherpa's `writeWave` — the latter needs the native bindings initialised on
  the calling (UI) isolate. The writer needs no native init.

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
  (Poltawski Nowy), `maxLines: 2`, ellipsised rather than shrunk mid-word. It is
  wrapped by `_Title`, which in edit mode adds a pencil affordance and makes the
  title tap-to-rename.
- Under it, one meta line in `playMeta` (Barlow Condensed, caps, `gilt`):
  `N ACTO(S) · N ESCENA(S) · N LÍNEA(S)`.

The script repeats that address, per act and per scene, and **every** header is a
visible anchor (so tapping a scene in the playbill lands on its own heading):

- An act heading is a centred `gilt` label between two thin gilt rules
  (`_Rule`), with the act title beneath it when present.
- A scene heading is a smaller, left-aligned `gilt` label ("ESCENA 8") with the
  scene title beneath it in `giltMuted`. Scene headings are never collapsed
  away — an empty scene still shows its heading.
- A heading is structure, not speech: it is never spoken, never veiled, and
  never a bubble.

## §edit — editing the play (playbill)

The playbill header carries a **pen** that toggles edit mode (pen ⇄ check):
- The title becomes tappable → "Renombrar obra" (`showTextInputDialog`).
- Each scene row swaps its chevron for **edit** (pencil) and **delete** (trash)
  buttons. Edit opens a sheet to change act number/title and scene
  number/title. Delete asks "¿Eliminar la escena?" first.
- Long-pressing any scene row (in either mode) opens an Editar/Eliminar menu.

Scene rows list the characters present in the scene (`Scene.speakerIds`,
first-appearance order) in a small muted line; an empty scene reads
"Sin personajes". The "Tu personaje: X" line sits under the Personajes button.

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
- **The cast is fixed first**: voices are chosen in the Personajes sheet
  (`showCastSheet`) and saved with the play, so the pre-render uses final
  voices. If an actor tapped play without casting, `assignVoices` hands out
  distinct timbres deterministically.
- **"Tu personaje"** (`Play.myRoleId`) is set from the Personajes sheet: a person
  icon marks it in the list, and each character's expanded menu has an
  "Elegir/Quitar como mi personaje" action. My own lines are held (or read,
  depending on the mode) rather than synthesised, and are excluded from the
  warm-up's render set.
- Synthesising one line is the sherpa-onnx `OfflineTts` call; it is serialized
  inside `PocketTts`/`TtsWorkerHandle` because the native engine is not re-entrant.

## §chrome-header — the floating transparent header

`AppHeaderBar` (`shared/widgets/app_header.dart`) is one header for every screen.
In `floating: true` mode (used by the **home** and **playbill** screens) it does
what Samay's header does: the body fills the whole screen and scrolls, while the
header — a bare back arrow, title and actions, each in its own `GlassPill` (a
blurred stadium capsule) — floats on top over a soft top gradient scrim. There is
no solid bar. Content visibly passes *behind* the title and icons as you scroll.

- `AppHeaderMetrics.heightOf(context)` is the reserved top offset (status inset +
  outer pad + hero pad + row). A floating scroll view adds it to its top padding
  so the first item is visible at rest; as you scroll, content slides under.
- The scrim is only tall enough to keep the bare glyphs legible and fades to
  transparent, so it reads as transparency, not a strip.
- In `floating: false` (settings, diagnostics, and the dense script screen) the
  child sits below the bar in a plain column.

## §voice-preview — auditions off the UI isolate

`VoicePreviewer` (`features/speech/voice_previewer.dart`) plays a short sample of
each voice so a character can be auditioned in the Personajes sheet.

- It shares the same **worker-isolate design** as playback
  (`tts_worker.dart`, one `TtsWorkerHandle` per warm/audition). The UI isolate
  only starts/stops playback; the ~12 s warm of all voices (once per
  install, and lazily when the sheet opens) never freezes a frame.
- Samples come back from the worker and are encoded to the temp dir with the
  pure-Dart `WavWriter`, then reused. The per-voice control shows
  **play ▸ → spinner (preparing) → wave (playing) → play ▸**.

## §debug — the one logger

`lib/core/debug/log.dart` is the single logging facility, always on in debug:

- `dlog(tag, msg)` — timestamped line, tagged with the isolate role.
- `dtimer(tag)` — a stopwatch whose call logs `elapsed · message` (used for
  startup, the library load, pack materialization, the script bootstrap, the worker).
- `tlog` / `tlogAsync` / `tlogValue` — wrappers that log `[tap] <name>` then run
  the callback. **Every interactive control is wrapped** (`onPressed:
  tlog('screen.action', fn)`), so a misbehaving tap can be traced from the
  console. Engine actions log `[engine.*]`; pack materialization logs `[materialize]`.
- A debug-only `[heartbeat]` ticks every 250 ms on the UI isolate; a gap larger
  than ~400 ms in the log means the main isolate blocked (how isolates were
  proven to keep the UI free).

## §data — the play model and its persistence

`features/script/domain/script_model.dart`:

```
Play(id, title, cast[Character], acts[Act], speed, myRoleId, settingsJson,
     lastCueId, sourceName, createdAt)
  Character(id, name, voiceId?, isNarrator, gender?)
  Act(number, title, scenes[Scene])
    Scene(number, title, blocks[ScriptBlock])     // .speakerIds = present cast
      ScriptLine(id, speakerId, text, number?, expression[], speed?)
      StageDirection(id, text)
```

- **The cast is one list per play**; a character is one `Character`. Voices are
  chosen per character and persisted on the character (`voiceId`).
- **`myRoleId`** is the actor's own character, set from the Personajes sheet.
- Edits are expressed as pure transforms on `Play`: `withTitle`, `withMyRole`,
  `withSceneEdited` (act + scene number/title, re-sorted, empty acts dropped),
  `withSceneRemoved`, `withVoices`, `withGender`, `withExpression`,
  `withLineSpeed`, `withRehearsal`.
- Persistence is one JSON file per play under `Documents/plays/`
  (`PlayRepository`, atomic write via temp-then-rename). `LibraryNotifier`
  (a Riverpod `AsyncNotifier`) is the single writer; `playProvider(id)` reads one
  play from the loaded library so every screen watches the same object.

## §routes — navigation

Flat go_router (`core/router`):

| Path | Screen |
|---|---|
| `/` | Library (home) |
| `/play/:id` | Playbill (play screen) |
| `/play/:id/script?cue=` | Script screen; `cue` parks on an act/scene header |
| `/settings?from=` | Settings; `from` is the route its back arrow returns to |
| `/settings/diagnostics` | Diagnostics |
| `/settings/licenses` | Licenses (voice-model attribution) |

Back buttons `pop()` when they can and fall back to a known route, so they are
never dead. Settings remembers where it was opened from (`settingsFrom`).
