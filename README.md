# Ruway

Flutter app (`ruway`, `com.qallariy.ruway`) — on-device rehearsal for plays.

Create a play, add each scene's script, cast a voice per character, then read
or rehearse it as a conversation: every line is a message, the line being played
is lit, and your own lines glow because it is your turn. Speech synthesis runs on
the device; nothing is uploaded and there is no backend.

## Make

- `make init` — local identity + toolchain check.
- `make dev ENV=testing-local` — run on the booted simulator.
- `make build-install ENV=testing-local TARGET=simulator` — build and install.
- `make build-install ENV=testing-local TARGET=ios` — signed build on a physical iPhone.
  `TARGET=ios` always means ad-hoc: it can only install a signed IPA. `MODE`
  is implied and does not need to be passed.
- `make build ENV=… TARGET=ios-adhoc` — ad-hoc IPA for on-device install.
- `make analyze` · `make test` · `make check` · `make secrets`.
- `make deploy ENV=staging|prod TARGET=ios|android|all TRACK=<list>` — vault-gated release.

Extras live in `scripts/` (the Makefile is Samay's, unchanged):
`BENCH_DIR=<dir> bash scripts/bench.sh` · `bash scripts/models-clean.sh`.

`ENV` is required by the env-aware verbs: `testing-local | testing | staging | prod`.
Ruway has no backend yet; the vocabulary is in place so one drops in unchanged
(see `docs/ENVIRONMENTS.md`).

## Speech

| Part | Model | Params | Size |
|---|---|---|---|
| Voice | Pocket TTS `es` fp32 (sherpa-onnx) | ≈6 M | ~441 MB |

The pack ships **bundled** in the app (`assets/models/pocket-es/`), materialized
into ApplicationSupport on first run — no download, no network. The binary
weights are **not** in git (GitHub's 100 MB limit, no LFS): the repo keeps the
manifest + `checksums.sha256` + the recipe in `TODO.md` §RECIPE, and the pack is
produced locally and into the build artifact. Numbers: `docs/BENCHMARK.md`.

## Docs

`docs/STATE.md` (current state) · `docs/ARCHITECTURE.md` · `docs/SCRIPTS.md` ·
`docs/ENVIRONMENTS.md` · `docs/BENCHMARK.md`. Agent rules: `AGENTS.md`.

## License

Third-party speech models keep their own licenses
(`assets/models/manifest.json` lists each). Fonts are SIL OFL;
see `assets/fonts/OFL-*.txt`.
