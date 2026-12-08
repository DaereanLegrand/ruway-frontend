# Speech benchmark — Pocket TTS (Spanish)

Two datasets, both honest about where they were measured:

## A. Host (macOS Apple Silicon, CPU) — Phase-1 spike

Source: `tools/bench/velvet-spike/REPORT.md`. sherpa-onnx 2.0.3 (Python),
`provider=cpu`, 4 threads, int8 pack, 5 Spanish sentences, CER via
`faster-whisper small`.

| variant | size (5 graphs) | load | RTF | mean CER |
|---|---|---|---|---|
| **fp32 (shipped)** | **441 MB** | 0.55 s | 0.26 | 0.02 |
| **prebuilt int8** | **158 MB** | 0.31 s | 0.21 | **0.013** |
| dynamic int8 | 135 MB | 0.30 s | 0.22 | 0.024 |
| 4-bit (NBits) | 99 MB | 0.37 s | 0.24 | **0.529 — rejected** |

8-bit holds fp32 quality; fp16 ONNX is unusable (fails/slower); 4-bit corrupts
the output (wrong words, rambles). **Ship fp32** — the user requirement; int8 is
a fallback only if the pack ever must fit a smaller artifact. The baseline ES
model can ramble on very long single sentences
(one 5-sentence test line hit CER 0.37, reproduced in the official reference
runner) — synthesize per script line, which the app already does.

## B. On device — to be re-measured

Re-run the shipped numbers with
`BENCH_DIR=<dir with pocket-es/> bash scripts/bench.sh` (the bench reads the
pack's voices + `pack.numSteps`). Record: load, synthesis, audio, RTF, and the
execution provider actually used (CPU vs CoreML/NNAPI fall-back) — the worker
logs `[tts.worker] engine loaded (pocket, provider=…)`.

## Notes

- Pack ships **bundled** (no download). `provider` prefers CoreML (iOS) / NNAPI
  (Android) with a logged CPU fall-back.
- `numSteps` is 1 for pocket (1-step flow matching); `speed` maps to the engine's
  rate control.
- Base model: kyutai/pocket-tts `spanish` bundle; fp32 ONNX export by
  `KevinAHM/pocket-tts-onnx`; BOS-before-voice baked into `encoder.onnx` so
  stock sherpa fires EOS. License CC-BY-4.0 (attribution required). Pack is not
  in git — recipe in `TODO.md` §RECIPE, integrity in `checksums.sha256`.
