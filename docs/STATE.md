# Current state

Version **0.2.0+2** (installed on the attached iPhone 14, `com.qallariy.ruway`).

This document is the honest snapshot of what Ruway is and does today: features,
flows, constraints, and what is deliberately not there. Pair it with
`ARCHITECTURE.md` (how it is built) and `SCRIPTS.md` (the script format).

## What it is

On-device rehearsal for plays. Create a play, add its scenes as scripts, cast a
voice per character, then read or rehearse it as a conversation where every line
is a message, the playing line is lit, and the actor's own lines glow. Speech
synthesis runs entirely on the phone — no backend, no account, no upload.

## Speech

- **Voice only.** Supertonic 3 int8 via sherpa-onnx `OfflineTts` (≈99 M,
  145 MB), downloaded once on consent into ApplicationSupport, SHA-256 verified.
- **Speech-to-text is not a feature and must not be reintroduced** (see
  `AGENTS.md`). The manifest ships exactly one pack (`supertonic3-es`, TTS); the
  old ASR pack, mic session, recogniser and scorer are gone.
- Everything is CPU, 2 threads. No CoreML/NNAPI claim (the published binaries do
  not implement those ops).

## Screens and flows

### Home (library) — `/`
- Wordmark "Ruway" (Playfair Display), "Tus obras:", and the list of plays.
- Full-width play cards: title, act/line/character counts, and neutral
  character-name pills (no per-character colour here).
- Header (floating, transparent): the model download ring (only while the voice
  model is missing, disappears once installed) and the settings gear.
- Header "+" creates a new play (name dialog). Empty library says
  "Añade una obra para comenzar, toca el '+'."
- Floating, dismissible "Faltan las voces" banner while the model is missing; a
  transient "Voces listas" banner for 5 s after a download completes.

### Playbill (play screen) — `/play/:id`
- The play title (tap-to-rename in edit mode), then counts, then the gold
  proscenium with the one play control (or a download control when the voice is
  missing) in the centre of the arch.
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
  expression tags and per-line speed.
- The cog opens "Cómo ensayar": your role, presets (Leer / Tu turno / Memorizar),
  what the app does on your lines (speak / hold), text visibility, speakers,
  directions, speed.

### Settings / Diagnostics — `/settings`, `/settings/diagnostics`
- Model status and "Descargar o reparar modelos"; a Diagnostics report of files,
  sizes, hashes and platform. Settings' back arrow returns to whichever screen
  opened it.

## Playback engine — the one invariant

`PlaybackController._runLoop` is the only playback loop and stops only for: the
line finished, the user paused, or the user jumped. A tap on a bubble is a
resume/pause in that same loop (`toggleAt`) — there is no second audio path.
Voice auditions are the only other audio, played through a separate worker
isolate so they never touch the loop. Pinned by `test/playback_controller_test.dart`.

## Performance findings (this cycle)

- The post-download freeze and slow relaunch were caused by the voice-preview
  warm (145 MB engine + 10 samples) running synchronously on the UI isolate at
  startup/after download. It now runs in a persistent worker isolate, warmed only
  after a download and when the cast sheet opens.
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
  `ApplicationSupport/lines/<playId>/`, keyed by line id + voice + speed +
  expression tags so a changed input can never play stale audio.

## Debugging

`lib/core/debug/log.dart` (`dlog`/`dtimer`/`tlog*`) is always on in debug and
wired through every control, the engine, the download and startup. A debug-only
`[heartbeat]` detects UI-isolate stalls. See `ARCHITECTURE.md` §debug.

## Tests

43 Dart tests under `test/` (parser incl. fragments/consecutive lines/scene
without act, playback loop/console, cache, fill, voice profiles, scene edit
model) plus the Makefile static gate. Run `make analyze` and `flutter test`.

## Not present (by design / TODO)

- No backend, no account, no sync (vocabulary in `ENVIRONMENTS.md` ready for one).
- No speech recognition / mic (removed).
- Only Spanish voices ship today (`supertonic3-es`); English voices exist in the
  model but are not offered in the manifest.
- No CI; deploy is `make -C Admin/infra deploy …` (see enterprise `AGENTS.md`).

## Build / install

- Simulator: `make build-install ENV=testing-local TARGET=simulator`.
- Physical iPhone: `make build-install ENV=testing-local TARGET=ios` (ad-hoc
  signed IPA; installs and launches on the attached device).
- Version is `pubspec.yaml` `version:` (name+build); bump both before an install
  so iOS replaces the app rather than keeping the old binary.
