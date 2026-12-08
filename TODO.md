# TODO — ruway-frontend

Read this first. Start a fresh session with **"Check TODO.md"**.
This file is the handoff from the 2026-12-08 session, later completed in build
mode: the grey-rectangle fix and the feature body **were committed**, and the
git strategy was settled as **recipe-only, never binary blobs** (the 421 MB fp32
pack stays out of git; see "Model packaging / git" for the recipe to recreate
it). Only store readiness (item 5) remains open.

## Session outcome (2026-12-08)

Fixed the device-only grey-rectangle bug, prepared the fp32 model pack, and —
after deciding *no binary blobs in git* — committed the fix + feature body, added
`assets/models/pocket-es/checksums.sha256`, and de-staled the docs to the
fp32/bundled/recipe-only reality.

### The grey rectangle — ROOT CAUSE (fixed)
`lib/features/speech/screens/script_screen.dart` `_colorIndex()` returned the
character's **raw position in `play.speakingCast`**, used to index **three
parallel `List<Color>`** in `app_colors.dart` (`castPastels`,
`castBubbleUnplayed`, `castBubblePlayed`) that each held only **8** entries. The
imported play "Mucho Ruido y Pocas Nueces" has **14 speaking characters**, so
character 9+ (Verges, George, Hugh, …) indexed `[8]…[13]` →
`RangeError: index 8 out of range: not less than 8`. In release mode Flutter
paints `RenderErrorBox` = the opaque flat-grey rectangle (RGB ≈ 181,181,181) over
each affected bubble. Simulator was fine because the test play had ≤8 speaking
characters. fp32/int8/gradient/scaffold/Impeller were all red herrings.

### The thorough fix (done, not a hotfix)
1. Collapsed the three parallel arrays into **one typed palette** in
   `lib/core/design_tokens/app_colors.dart`:
   - `class CastSwatch { final Color outline, unplayed, played; }`
   - `static const List<CastSwatch> castPalette`
   - `static CastSwatch castSwatchFor(int index)` — wraps modulo and clamps
     negatives; the **only** accessor the UI may use for cast colors.
   The three colors for a character now live together and cannot drift apart.
2. Migrated every consumer to `castSwatchFor`:
   - `lib/features/speech/screens/script_screen.dart` (`_colorIndex` now returns
     the raw position; `_ChatBubble` reads `swatch.outline/unplayed/played`)
   - `lib/features/speech/widgets/cast_sheet.dart:263`
   - `lib/features/speech/widgets/rehearsal_sheet.dart:112`
3. Found + fixed a **second latent crash of the same class**:
   `PlaybackController.current => cues[_index]` throws at end-of-play (the
   screen's listener fires once more past the last cue). Added
   `PlaybackController.currentOrNull`; `script_screen._onPlayback` now uses it.

### Tests added / updated
- `test/cast_palette_test.dart` (new): palette non-empty; `castSwatchFor` wraps
  for indices 0–99 and clamps −1; **the 14-speaker case never throws**.
- `test/playback_controller_test.dart`: `currentOrNull` is null past the last
  line and never throws (plus existing one-loop invariants).
- Status at end of session: `flutter analyze` clean, **63 unit tests pass**,
  static gate pass. fp32 pack rebuilt + installed on the physical iPhone; the
  library and the 14-character play render with no grey.

## Working tree state

**Committed this session** (see `git log`): the grey-rectangle fix
(`app_colors.dart`, `script_screen.dart`, `playback_controller.dart`,
`cast_sheet.dart`, `rehearsal_sheet.dart`, `test/cast_palette_test.dart`,
`test/playback_controller_test.dart`) and the broader feature body (voice
cloning, export, compliance, worker-TTS, licenses, docs). The pack files stay
untracked/ignored — see the git section.

Never commit:
- `assets/models/pocket-es/*.onnx` (fp32 weights) — ignored.
- `assets/models/pocket-es/voices/*.wav` — ignored.
- `tools/bench/velvet-spike/` spike artifacts (ignored; only `REPORT.md` kept).
- anything signing-related.

## Model packaging / git — READ BEFORE COMMITTING

The shipped pack is `assets/models/pocket-es/` (fp32, 421 MB on disk,
`bytes` = **440,943,253** in `assets/models/manifest.json`). The pack is bundled
into the **app/artifact**, but its binary files are **not** in git. **GitHub
hard-rejects any file > 100 MB and this repo has NO Git LFS.**

- `lm_main.onnx` = **302,742,149 B (302 MB)** → blocks push.
- Others are < 100 MB (encoder 39.8 MB, decoder 41.5 MB, lm_flow 39.1 MB,
  text_conditioner 16.4 MB) and *can* be pushed.

So the fp32 pack physically **cannot** be committed to `github
(DaereanLegrand/ruway-frontend)` as-is.

**DECIDED (2026-12-08):** *never send binary blobs — recipe only.* The user's
rule is absolute: no `.onnx`, no `.wav`, **no LFS**. The repo commits only the
manifest, `assets/models/pocket-es/checksums.sha256`, and the recipe below; the
pack is materialized locally and ships **only in the build artifact**. `.gitignore`
now ignores `assets/models/**/*.onnx`, `assets/models/pocket-es/voices/*.wav`,
and everything under `tools/bench/velvet-spike/` except `REPORT.md`. The int8
and LFS options are off the table (fp32 required; no blobs in git).

Remote: `github https://github.com/DaereanLegrand/ruway-frontend.git`, branch
`main`. `make secrets` (=`tools/check_secrets.sh`) PASSES.
Note: `make secrets-check` does **not** exist; the gate is `make secrets` or
`make check`.

## RECIPE — recreate the fp32 pocket-es pack from scratch

All of this was run under `tools/bench/velvet-spike/` with its `.venv`
(Python 3.13, sherpa_onnx 2.0.3, onnx, onnxconverter-common, soundfile,
huggingface_hub, numpy, torch). Host = Apple Silicon, CPU.

### 0. Environment
```
cd tools/bench/velvet-spike
python3 -m venv .venv
.venv/bin/pip install sherpa-onnx==2.0.3 onnx onnxconverter-common soundfile \
    huggingface_hub numpy torch
```

### 1. Fetch the prebuilt Spanish ONNX bundle (fp32 graphs)
Source: `huggingface.co/KevinAHM/pocket-tts-onnx`, `onnx/spanish/`
(CC-BY-4.0, kyutai pocket-tts export). Produces `ref/pocket-onnx-es/onnx/spanish/`:
`flow_lm_main.onnx`, `flow_lm_flow.onnx`, `mimi_encoder.onnx`,
`mimi_decoder.onnx`, `text_conditioner.onnx`, `bos_before_voice.npy`,
`tokenizer.model`, `bundle.json`.
(The exact fetch used `hf_hub_download`/`snapshot_download` for the
`pocket-tts-onnx` repo `onnx/spanish` subtree; `fetch.py` in that dir shows the
pattern for the VelvetVoice weights, not this one.)

### 2. Bake BOS-before-voice into the encoder (sherpa C++ lacks it)
sherpa's pocket impl has no `insert_bos_before_voice`, so without this EOS never
fires and audio runs to the 40 s cap. Run `patch_encoder.py` (verbatim logic):
```
bos = np.load("ref/pocket-onnx-es/onnx/spanish/bos_before_voice.npy").astype(np.float32)  # (1,1,1024)
m = onnx.load("ref/pocket-onnx-es/onnx/spanish/mimi_encoder.onnx")
g = m.graph; name = g.output[0].name  # "latents"
# rename the node producing "latents" -> "latents_pre_bos"
# add initializer bos_const; append Concat(["bos_const","latents_pre_bos"]) -> "latents", axis=1
# replace graph output with a fresh value_info "latents" [1,T,1024]
onnx.checker.check_model(m); onnx.save(m, "patched/mimi_encoder_bos.onnx")
```
Verified: unpatched = 40.00 s (EOS miss); patched = 2–6 s, EOS fires.
**The shipped `assets/models/pocket-es/encoder.onnx` (39,772,536 B) is this
patched file** — slightly larger than the raw `mimi_encoder.onnx`
(39,768,446 B) by the baked BOS constant + Concat.

### 3. fp32 graphs → final names
Copy, renaming to the manifest's pocket filenames:
- `flow_lm_flow.onnx`      → `assets/models/pocket-es/lm_flow.onnx`  (39,097,095)
- `flow_lm_main.onnx`      → `assets/models/pocket-es/lm_main.onnx`  (302,742,149)
- `mimi_decoder.onnx`      → `assets/models/pocket-es/decoder.onnx`  (41,471,926)
- `patched/mimi_encoder_bos.onnx` → `assets/models/pocket-es/encoder.onnx` (39,772,536)
- `text_conditioner.onnx`  → `assets/models/pocket-es/text_conditioner.onnx` (16,388,344)
`provider = cpu`, `numThreads = 2`, `numSteps = 1`, `sampleRate = 24000`.

### 4. Tokenizer files (vocab + token scores)
`vocab.json` (70,961 B) and `token_scores.json` (125,010 B) come from
`scripts/pocket-tts/convert_tokenizer.py` run on the bundle's
`tokenizer.model` (per `REPORT.md`). **PROVENANCE VERIFIED (2026-12-08):** the
shipped files are byte-identical to `tools/bench/velvet-spike/bundle_es/`
(sha256 `34cce5b2…` / `562bc5a4…`) and **differ** from the sherpa int8 reference
bundle (`6fb64634…` / `5be2f278…`). So they are the converted `tokenizer.model`
output, not reused from the reference bundle.

### 5. Voices (20 reference clips, zero-shot clone) — DONE
Voice = a reference WAV clip, **not** a speaker id. The 20 shipped clips have
modern Hispanic first-name display names — `camila, valentina, luciana,
isabella, sofia, ximena, renata, daniela, valeria, fernanda` (F) and `mateo,
sebastian, santiago, thiago, matias, lucas, diego, alejandro, daniel, gabriel`
(M). (Originally random Quechua names; renamed to modern Hispanic at the user's
request — audio unchanged.) `assets/models/pocket-es/voices/*.wav` (24 kHz mono,
~5–10 s, 240–500 KB each) are the **raw human** Common Voice 17.0 Spanish
(Andino-Pacífico) references (cloned from human audio, not the TTS demo). **User
selection (2026-12-08):** F40,F39,F31,F28,F24,F18,F14,F11,F06,F05 +
M50,M47,M46,M41,M36,M32,M26,M21,M16,M03 (labels = `cv_out/SELECTION.json`;
resolved to raw stems via `cv_out/index.json`). Initial set had 3 duplicate
speaker pairs (F_39/F_09, F_30/F_03, M_48/M_14); the user replaced one member of
each with **valeria (F_08), fernanda (F_47), gabriel (M_15)** from 10-per-group
candidate batches (renders in `cv_new/`, labels in `candidate_names.json`).
Final 20 = **20 distinct speakers, 10F/10M**. Full per-voice provenance (dataset
pool stem + anonymous client id + truthful CV gender) is in
`assets/licenses/voices-provenance.txt`. CC-NC voices (`cosette`, `jean`) are
gone; no fabricated hints ship (`hint` optional, omitted). Rebuild: normalise
each raw `cv_pool/<stem>.mp3` to 24 kHz mono WAV with ffmpeg.

### 6. Manifest
Update `assets/models/manifest.json` pack `pocket-es`: fp32 filenames,
`bytes` total, and one `files[]` entry (name+bytes) per shipped file. Current
manifest reflects fp32 + the 20 distinct voices (`bytes` = 445,939,917, 27 files, 20
voices). Keep in sync if you swap voices or re-patch graphs, and regenerate
`checksums.sha256`.

### 7. Verify
```
cd frontend
make analyze          # 0 issues
make test             # includes cast_palette + playback_controller suites
.venv/bin/python tools/bench/velvet-spike/make_voices_and_render.py fp32 \
    tools/bench/velvet-spike/cv_pool/<clip>.wav   # CER ~0.02, RTF ~0.26
make build-install ENV=testing-local TARGET=ios-adhoc
```
Reference numbers (`REPORT.md`): fp32 ~460 MB/RTF 0.26/CER 0.02; int8
158 MB/RTF 0.21/CER 0.013; fp16 ONNX = **unusable** (fails/slower — do not ship);
4-bit **rejected** (CER 0.53). User still requires fp32.

## Open items for next session
1. ~~Decide the fp32 git strategy~~ — **DONE**: recipe-only, no blobs in git.
2. ~~Verify tokenizer provenance~~ — **DONE**: byte-identical to `bundle_es/`.
3. ~~Spanish voice set~~ — **DONE**: 20 raw Common Voice 17.0 (Andino-Pacífico)
   clips wired in with uncommon Peruvian names, truthful gender, CC-NC dropped;
   provenance in `assets/licenses/voices-provenance.txt`.
4. ~~Commit the grey-rectangle fix + feature body~~ — done this session (see
   `git log`). Keep `make secrets` green before each commit.
5. **Store readiness** (unchanged from prior sessions): prod/Open-Testing push
   still blocked on `qallariy/ruway/*` vault entries, Ruway backend decision
   (Supabase or backend-less release tooling patch), Ruway release-secrets
   profiles, and an App Store distribution provisioning profile (only Ad-Hoc +
   dev exist locally).

## Do NOT
- Do not commit/upload any binary blob — fp32 `.onnx` weights, voice `.wav`s, or
  anything via LFS. Recipe only (GitHub 100 MB limit; `lm_main.onnx` 302 MB).
- Do not add PyTorch/ExecuTorch/MNN/llama.cpp or any second runtime.
- Do not switch to int8/fp16/4-bit — user requires fp32 (fp16 ONNX is broken).
- Do not fabricate gender labels; remove CC-NC voices.
- Do not call `sherpa.writeWave` on the UI isolate.
- Do not edit `project.pbxproj`/`build.gradle` by hand for settings.
- Do not run `make secrets-check` (doesn't exist) — use `make secrets`.

## Reference
- `tools/bench/velvet-spike/REPORT.md` — spike numbers, BOS fix, quant matrix.
- `tools/bench/reports/VELVETVOICE-MATRIX.md` — VelvetVoice comparison.
- `docs/COMPLIANCE.md`, `docs/PROMPTING.md` — store compliance + pocket levers.
- `AGENTS.md` (frontend) — rules; model pack is bundled+committed (conflicts
  with the 100 MB limit — resolve via item 1 above).
