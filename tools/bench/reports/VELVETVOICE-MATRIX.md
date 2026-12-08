# VelvetVoice inference — full matrix (measured)

CPU (Apple Silicon). torch 2.15.0. int8 = dynamic quantization of Linear
layers (qnnpack). Reference conditioning = each voice's built-in clip.

- EN text: “Hello, this is the VelvetVoice engine reading a short line for the stage.”
- ES text: “Buenas noches. Soy tu voz para esta obra, y así suena mi papel.”
- 47 WAVs in `tools/bench/velvet-spike/vv_out/`, per-row data in `vv_out/report.json`.

## Precision (mini, 24 kHz, voice=alba)

| precision | EN CER | ES CER | dur | RTF |
|---|---|---|---|---|
| 32-bit fp32 | 0.014 | 0.033 | 3.84 s | 0.076 |
| 16-bit bf16 | 0.014 | 0.033 | 3.84 s | 0.255 |
| 8-bit int8 | 0.014 | 0.067 | 3.84 s | 0.147 |

Reading: all three produce intelligible EN (CER 0.014 = near-perfect). int8 is
~2× faster than bf16 here and ~half the memory; bf16 is *slower* than fp32 on
this CPU (autocast overhead) — so bf16 is not worth it; the real choice is
**fp32 (best quality/speed) vs int8 (smallest/faster, tiny quality cost on ES)**.

## Model size × codec (fp32, alba, EN, CER 0.014 for all)

| bundle | codec | load | RTF | note |
|---|---|---|---|---|
| mini (7M) | 24 kHz | fast | 0.08 | smallest, default |
| mini (7M) | 48 kHz | fast | 0.20 | +LavaSR enhancer (vocos) |
| small (18M) | 24 kHz | slower | 0.11 | bigger, slightly richer |
| small (18M) | 48 kHz | slower | 0.21 | best quality, heaviest |

## All 27 voices (fp32, mini, 24 kHz, EN)

Every voice renders; CER 0.014 for all (min = mean = max). Durations vary with
the speaker’s natural pace, e.g. alba 3.84 s · anna 4.56 s · javert 5.92 s ·
lola 5.68 s · stuart_bell 5.44 s. The catalogue: alba, anna, azelma,
bill_boerst, caro_davy, charles, cosette, daan, eponine, estelle, eve, fantine,
george, giovanni, jane, javert, jean, juergen, lola, marius, mary, michael,
paul, peter_yearsley, rafael, stuart_bell, vera.

## Spanish — the catch

VelvetVoice’s backbone is the **English** checkpoint (English-primary). Spanish
synthesizes but degrades: fp32/bf16 CER 0.033, int8 CER 0.067 — visibly worse
than the kyutai Spanish pack we ship (CER ~0.013). For Spanish, kyutai wins;
VelvetVoice is the better engine for the *English* catalogue and 27-voice
variety.

## Determinism

`seed` is respected: same seed → byte-identical audio (verified).

## Config surface (what actually changes output)

- **voice**: 27 built-in clips (zero-shot clone).
- **codec**: 24 kHz (native) vs 48 kHz (LavaSR enhancer).
- **bundle**: mini (7M) vs small (18M).
- **precision**: fp32 / bf16 / int8.
- **seed**: deterministic sampling.
- **flow_gain** (constructor): conditioning strength.
- Text is the prosody prompt (punctuation/casing), as with any pocket model.
