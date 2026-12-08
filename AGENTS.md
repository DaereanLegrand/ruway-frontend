# Ruway frontend — agent rules

The Flutter app **Ruway** (`com.qallariy.ruway`). No backend today; the Makefile
and env vocabulary already match Samay/Hakuy so `../backend` drops in.

## Commands
- Run: `make dev` (booted simulator) or `make dev DEVICE=<id>`.
- Build/install: `make build TARGET=simulator|ios|android`, then `make install`.
- Gates: `make analyze`, `make test`, `make check`.
- Run: `make dev ENV=testing-local`. Install: `make build-install ENV=testing-local TARGET=…`.
- Benchmark: `BENCH_DIR=<dir> bash scripts/bench.sh`.
- **The Makefile is Samay's, verbatim.** Do not add targets; extras go in `scripts/`.
- iOS artifacts are named by kind and never ambiguously: `-adhoc` (signed,
  installable), `-release` (store), `-unsigned` (inspection only, never
  installed). `install TARGET=ios[ -adhoc]` forces `MODE=adhoc`, propagates
  `MODE` through `build-install`, and refuses an IPA older than `lib/`,
  `assets/`, `pubspec.yaml`, `ios/Runner` or `ios/Flutter`. Never write a bare
  `$(APP_NAME).ipa`.

## Rules
- Simulator pickers use `tools/pick_simulator.sh` (labels `Name (UDID)`, UDID
  passed to flutter/simctl). Standard: `Admin/infra/FRONTEND-STANDARD.md`.
- Everything runs on device. The shipped voice pack is **bundled** (no network);
  a streamed pack described by `assets/models/manifest.json` would be the only
  runtime network call — never add another.
- Speech is voice only (TTS); speech-to-text/recognition is not a feature and
  must not be reintroduced.
- The voice pack is **bundled** under `assets/models/pocket-es/` (the pocket
  ONNX graphs, tokenizer files and the eight voice reference clips all ship in
  the app). Keep the pack in sync with `assets/models/manifest.json` and
  `checksums.sha256`. **Binary blobs are never committed** — no `.onnx`, no
  `.wav`, no LFS: the repo keeps the manifest, the checksums and the recipe
  (`TODO.md` §RECIPE); the pack is materialized locally and ships only in the
  build artifact (GitHub's 100 MB cap, `lm_main.onnx` is 302 MB).
- Speech is sherpa-onnx (`OfflineTts`, `pocket` engine); do not add a second
  inference stack.
- **Playback has exactly one loop** (`PlaybackController._runLoop`) and it stops
  only for: line finished, user pause, user seek. Never add a fourth reason;
  `test/playback_controller_test.dart` pins this.
- The script parser and settings are pure Dart with tests in `test/`;
  keep them free of Flutter imports.
- Colors come from `lib/core/design_tokens/app_colors.dart`; ornament drawing is
  `CustomPainter` under `lib/shared/ornaments/`. No image assets for chrome.
- Fonts are tokens in `AppTypography` (`poltawski`, `barlow`, `chivo`, `kumbh`,
  `inter`, `quicksand`); never name a family string in a screen.
- Cast colours are one typed palette: `AppColors.castPalette` (a
  `List<CastSwatch>`, each holding `outline`/`unplayed`/`played`). Reach them
  only through `AppColors.castSwatchFor(index)`, which wraps the index so any
  cast size is safe (the old three parallel `List<Color>`s drifted and threw a
  `RangeError` → grey `ErrorWidget` for casts > 8). Never index the lists
  directly; never inline a cast colour.
- The top curtain is `TopCurtain` and the bottom fade is `BottomVignette`.
  Use those; never place a `ScallopedValance` in a column or paint a bar.
- Release material is vault-only (`tools/release-secrets.sh`); nothing signed is
  ever committed. Run `make secrets` (or `make check`) before proposing a
  commit. There is no `make secrets-check` target.
- Never kill the user's `make dev`; ask them to press `r`/`R`.

## Layout
`lib/core/*` · `lib/features/*` · `lib/shared/ornaments/*` · `docs/` ·
`tools/` (init, doctor, secrets, hooks, release) · `test/` (Dart + static gates).

Store compliance (Apple PrivacyInfo, mic, document types; Google permissions,
Data safety) is documented in `docs/COMPLIANCE.md`. Keep it in sync when a
platform API or a network call changes.

## Debug logging
- `lib/core/debug/log.dart` is the one logger: `dlog(tag, msg)`, `dtimer(tag)`,
  and the interaction wrappers `tlog` / `tlogAsync` / `tlogValue`.
- Every interactive control is wrapped: `onPressed: tlog('screen.action', fn)`.
  A tap prints `[tap] screen.action`; engine actions print `[engine.*]`; pack
  materialization prints `[materialize]`; startup/loading print `[app.startup]`,
  `[library.load]`, `[script.bootstrap]`, etc. Keep new controls wrapped so a
  misbehaving tap can be traced from the console.
- The UI-isolate heartbeat (`[heartbeat]` ticks) is debug-only (`kDebugMode`); a
  gap > ~400 ms in the log means the main isolate blocked.
- Loading indicators must use `AppSpinner` / `AppLoading`
  (`lib/shared/widgets/app_spinner.dart`), never a bare
  `CircularProgressIndicator` (it renders a dot under reduced motion).
