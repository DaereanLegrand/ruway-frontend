# Speech benchmark — iPhone 11 simulator

Device: iPhone 11 simulator (iOS 27.0, arm64).
Command: `BENCH_DIR=$HOME/Downloads/ruway-models bash scripts/bench.sh`.
Re-run: `flutter test integration_test/tts_bench_test.dart -d <device> --dart-define=BENCH_DIR=<dir>`.

All numbers are from the shipped int8 packs, `provider: cpu`, 2 threads.

## Voice — Supertonic 3 int8

≈99 M parameters · 145 MB · OpenRAIL-M · 24 kHz · 8 denoising steps.

| line | words | model load | synthesis | audio | RTF |
|---|---|---|---|---|---|
| short | 7 | 504 ms | 1001 ms | 3.70 s | 0.271 |
| medium | 22 | — | 2191 ms | 9.45 s | 0.232 |
| long | 41 | — | 3229 ms | 14.87 s | 0.217 |

Reading: about a quarter of real time, i.e. a 4× speed-up over playback on the
simulator. Load is once per app session. A full 66-line act is roughly 4–5
minutes of audio ≈ 60–70 s of synthesis, which is why the player synthesizes
line *n+1* while line *n* plays.

## Ears — candidates measured

Scored with the app's own `ScriptScorer` against five real lines from the demo
play, synthesized by Supertonic (female voice for lines 0–4, male for the
benchmark leg).

| model | params | size | engine | accuracy | decode |
|---|---|---|---|---|---|
| **NeMo FastConformer CTC ES int8** | ≈120 M | 132 MB | offline CTC | **100 %** (5/5 lines) | 132–308 ms |
| Moonshine base ES quantized | ≈61 M | 65 MB | offline seq2seq | 93–100 % (missed “extraordinario” → “nombre”, “Mesina” → “Messina”) | 803–952 ms |
| Zipformer streaming robust ES int8 | ≈27 M | 27 MB | streaming RNN-T | unusable | — |

The Zipformer pack was rejected on evidence, not preference: its
`tokens.txt` and output are **IPA phonemes** (`fwepɾeskexubʝonoʝenkonfosa…`), because it
was trained for phoneme recognition, so it cannot be compared with script text.

NeMo wins on both axes that matter here (accuracy, latency) at 2× the size of
Moonshine. It is also the smallest model that scored perfectly, so it ships as
the rehearsal engine.

## Consequences for the app

- Required first download is the voice pack only: **145 MB**.
- Rehearsal additionally downloads **132 MB** on demand, from the playbill.
- `provider: cpu` is deliberate: the sherpa-onnx binaries on pub.dev do not
  implement CoreML/NNAPI for these operators (see sherpa-onnx issue #2443), so
  claiming Neural Engine use would be false. If RTF becomes a problem on older
  hardware, the next step is a custom sherpa-onnx build with the CoreML EP.
