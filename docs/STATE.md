# Current state

Version **0.4.0+5** (`com.qallariy.ruway`).

This document is the honest snapshot of what Ruway is and does today: features,
flows, constraints, and what is deliberately not there. Pair it with
`ARCHITECTURE.md` (how it is built) and `SCRIPTS.md` (the script format).

## What it is

On-device rehearsal for plays. Create a play, add its scenes as scripts, cast a
voice per character, then read or rehearse it as a conversation where every line
is a message, the playing line is lit, and the actor's own lines glow. Speech
synthesis runs entirely on the phone — no backend, no account, no upload.

## Speech

- **Voice only.** Pocket TTS `spanish` (kyutai, fp32 ONNX) via sherpa-onnx
  `OfflineTts`'s `pocket` engine (≈446 MB). It **ships bundled** in the app
  (`assets/models/pocket-es/`), materialized into ApplicationSupport on first
  run — no download, no network. The binary weights are **not** in git (GitHub
  100 MB cap, no LFS): the repo keeps the manifest + `checksums.sha256` + the
  recipe, and the pack ships only in the build artifact.
- **Voices are reference clips, not ids.** The 20 shipped voices are modern
  Hispanic first names — `camila`, `valentina`, `luciana`, `isabella`, `sofia`,
  `ximena`, `renata`, `daniela`, `valeria`, `fernanda` (F) and `mateo`,
  `sebastian`, `santiago`, `thiago`, `matias`, `lucas`, `diego`, `alejandro`,
  `daniel`, `gabriel` (M). Each is a short human WAV the engine clones from via
  `referenceAudio`; a cast voice is a `TtsVoice` carrying that clip. All 20 are
  **distinct** CC0 Mozilla Common Voice 17.0 Spanish (Andino-Pacífico)
  volunteers, picked from TTS auditions (3 duplicate pairs replaced with
  `valeria`, `fernanda`, `gabriel`); per-voice provenance is in
  `assets/licenses/voices-provenance.txt`. No fabricated character hints ship.
- **Users create voices.** In Personajes → **Crear una voz**: name it, pick a
  gender, then **record** (mic) or **import** an audio file. The clip is
  normalised to 24 kHz mono WAV (`VoiceCloner`, decoded by the OS through
  `flutter_soloud`, no FFmpeg) and stored under `ApplicationSupport/voices/`
  (`CustomVoiceRepository`). A user voice is a `VoiceOption` with an absolute
  `reference` path, merged with the bundled presets in `voiceLibraryProvider`,
  so it is selectable and assignable exactly like a preset.
- **Export:** long-press a scene or use the header share button → the OS share
  sheet (`share_plus`). Whole play as `.ruway.json` (re-importable) or `.txt`
  (readable/re-parsable); one scene as `.txt`; user voices as a `.zip` of their
  reference WAVs + manifest.
- **Speech-to-text is not a feature and must not be reintroduced** (see
  `AGENTS.md`). The manifest ships exactly one pack (`pocket-es`, TTS); the old
  ASR pack, mic session, recogniser and scorer are gone.
- Execution provider prefers CoreML (iOS) / NNAPI (Android), with a logged
  fall-back to CPU if the device EP refuses an operator.

## Screens and flows

### Home (library) — `/`
- Wordmark "Ruway" (Playfair Display), "Tus obras:", and the list of plays.
- Full-width play cards: title, act/line/character counts, and neutral
  character-name pills (no per-character colour here).
- Header (floating, transparent): the settings gear. The voice ships bundled, so
  there is no download control or "voice missing" state.
- Header "+" creates a new play (name dialog). Empty library says
  "Añade una obra para comenzar, toca el '+'."

### Playbill (play screen) — `/play/:id`
- The play title (tap-to-rename in edit mode), then counts, then the gold
  proscenium with the one play control in the centre of the arch.
- **Personajes** button → the cast sheet. Under it: **"Tu personaje: X"**.
- **Header** (floating, transparent): back, **pen** (toggle edit mode), **"+"**
  (add scene). No "ESTRUCTURA" label in the body.
- **Edit mode** (pen): title tap-to-rename; each scene row shows edit + delete
  buttons. Edit changes act number/title and scene number/title; delete asks
  "¿Eliminar la escena?" first. Long-pressing any scene row opens Editar/Eliminar
  regardless of mode.
- Scene rows list the play's structure, each with a small line naming the
  characters present (or "Sin personajes").
- **"+"** opens "Añadir escena": Acto/Escena/Título auto-fill from the pasted
  text (never overwritten once edited; missing fields asked for), plus a
  clipboard "Copiar un ejemplo". Consecutive `NAME: text` lines are all kept.

### Cast sheet (Personajes)
- One list of the play's characters. Each row: a radio to set **Tu personaje**, a
  name + current voice, and expand to a Femeninas/Masculinas voice list with a
  per-voice play ▸ / spinner / wave control. The check at the top-right (aligned
  with the title) closes it.

### Script screen — `/play/:id/script?cue=`
- A conversation of cues (lines, stage directions, and act/scene headings). The
  playing line is lit and its bubble fills left→right with progress; the actor's
  own lines glow.
- Every act and scene heading is a visible anchor; opening from a scene's row
  parks on that heading (`?cue=`).
- Transport: replay, previous, play/pause, next; long-press a line to set its
  per-line speed, re-generate only that line, or edit its text.
- The cog opens "Cómo ensayar": your role, presets (Leer / Tu turno / Memorizar),
  what the app does on your lines (speak / hold), text visibility, speakers,
  directions, speed.

### Settings / Diagnostics / Licencias — `/settings`, `/settings/diagnostics`, `/settings/licenses`
- Model status (the bundled pack, its voices and license); a Diagnostics report
  of files, sizes, provider and platform; and **Licencias**, the CC BY 4.0
  attribution for the voice model. Settings' back arrow returns to whichever
  screen opened it.

## Playback engine — the one invariant

`PlaybackController._runLoop` is the only playback loop and stops only for: the
line finished, the user paused, or the user jumped. A tap on a bubble is a
resume/pause in that same loop (`toggleAt`) — there is no second audio path.
Voice auditions are the only other audio, played through a separate worker
isolate so they never touch the loop. Pinned by `test/playback_controller_test.dart`.

## Performance findings (this cycle)

- The startup freeze and slow relaunch were caused by the voice-preview
  warm (the engine + every voice sample) running synchronously on the UI
  isolate at startup. It now runs in a persistent worker isolate, warmed in the
  background on launch and when the cast sheet opens.
- **All native TTS work — engine load and every synthesis call — runs in worker
  isolates** (`tts_worker.dart`), for both playback and voice audition. Opening a
  play no longer loads the engine on the UI isolate; the "Preparando la voz" bar
  advances while the UI stays responsive and spinners animate. Measured with the
  UI heartbeat over a full session: max main-isolate gap ~435 ms (a single
  startup hitch), no per-line stalls.
- WAV encoding is pure Dart (`wav_writer.dart`), so no native init is needed on
  the UI isolate to cache a rendered line.

## Loading, headers, chrome

- Every spinner is `AppSpinner`/`AppLoading` (a sized ring with a visible track,
  reduced-motion safe) — never a bare `CircularProgressIndicator` (that reads as
  a dot).
- Home and playbill use the floating, transparent header: the body fills the
  screen and scrolls behind the header over a soft top scrim, like Samay.
- `TopCurtain` (scalloped valance) and `BottomVignette` frame the screens.

## Data and persistence

- One JSON file per play under `Documents/plays/` (atomic writes). No database,
  no server. The cast is one list per play; `myRoleId` is the actor's character.
- Rendered line audio is cached as WAVs under
  `ApplicationSupport/lines/<playId>/`, keyed by line id + voice + speed so a
  changed input can never play stale audio.

## Debugging

`lib/core/debug/log.dart` (`dlog`/`dtimer`/`tlog*`) is always on in debug and
wired through every control, the engine, pack materialization and startup. A debug-only
`[heartbeat]` detects UI-isolate stalls. See `ARCHITECTURE.md` §debug.

## Tests

43 Dart tests under `test/` (parser incl. fragments/consecutive lines/scene
without act, playback loop/console, cache, fill, voice profiles, scene edit
model) plus the Makefile static gate. Run `make analyze` and `flutter test`.

## Not present (by design / TODO)

- No backend, no account, no sync (vocabulary in `ENVIRONMENTS.md` ready for one).
- No speech recognition / mic recognition (removed). Voice *recording* for
  cloning **is** shipped (Personajes → Crear una voz; see §Speech).
- Only Spanish ships today (`pocket-es`). The base kyutai model has other
  language bundles; adding one is a new manifest pack, not new code.
- No CI; deploy is `make -C Admin/infra deploy …` (see enterprise `AGENTS.md`).

## Build / install

- Simulator: `make build-install ENV=testing-local TARGET=simulator`.
- Physical iPhone: `make build-install ENV=testing-local TARGET=ios` (ad-hoc
  signed IPA; installs and launches on the attached device).
- Version is `pubspec.yaml` `version:` (name+build); bump both before an install
  so iOS replaces the app rather than keeping the old binary.
