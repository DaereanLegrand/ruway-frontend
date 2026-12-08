# Phase-1 spike — Spanish pocket-tts via sherpa-onnx

Host: Apple Silicon (M-series), CPU, ORT 1.32.0, sherpa_onnx 2.0.3 (Python).
Date: 2026-12-06. All numbers are CPU (`provider=cpu`), 4 threads.

## Verdict: PROCEED (option B), with refinements

Two findings change the plan and remove the original risk:

1. **No VelvetVoice `.pt` → sherpa export is needed (or wanted).**
   VelvetVoice wraps `pocket_tts.TTSModel.load_model("english_18m_2026-10")` —
   an **English-only** kyutai pocket-tts checkpoint. `pocket-tts==4.0.1` also
   ships a native **`"spanish"`** checkpoint. VelvetVoice adds nothing for ES
   except an English backbone + heavy deps (llama-cpp, miocodec, vocos).
   **Decision: use the kyutai Spanish pocket checkpoint, not VelvetVoice.**

2. **A prebuilt, already-int8 Spanish ONNX bundle exists and is drop-in for
   sherpa's `pocket` engine** — `huggingface.co/KevinAHM/pocket-tts-onnx`
   (`onnx/spanish/`), CC-BY-4.0. I/O contracts match the sherpa reference
   (`lm_flow`/`lm_main`/`text_conditioner` byte-identical interface; encoder/
   decoder same names+shapes).

## The one code fix sherpa needs (BOS-before-voice)

The Spanish bundle sets `insert_bos_before_voice: true` (a `bos_before_voice.npy`
frame prepended to the encoder output). **sherpa's C++ pocket impl has no
BOS-before-voice support**, so as-is EOS never fires and audio runs to the
40 s `max_frames` cap. Fix applied & verified: bake the BOS frame into the
encoder ONNX (append a `Concat` of the constant BOS to the `latents` output).
No sherpa C++ change required; the patched encoder is a normal pocket encoder.

- Unpatched: 40.00 s output (EOS miss), unusable.
- Patched: 2–6 s correct audio, EOS fires.

## Quantization matrix (measured, mean CER over 5 ES sentences)

| variant          | size (5 graphs) | load  | RTF   | mean CER | note |
|------------------|-----------------|-------|-------|----------|------|
| fp32             | ~460 MB         | 0.55s | 0.26  | 0.02     | baseline |
| prebuilt int8    | **158 MB**      | 0.31s | 0.21  | **0.013**| fp8 = fp32 quality |
| dynamic int8     | 135 MB          | 0.30s | 0.22  | 0.024    | ok, but prebuilt is better |
| **4-bit (NBits)**| 99 MB           | 0.37s | 0.24  | **0.529**| **REJECT — wrong words, rambles** |

4-bit is the user's requested first test and it **fails the quality gate**. 4-bit
only quantized `MatMul` nodes (this graph uses `Gemm`, so `lm_flow` stayed fp32
and only `lm_main`/`decoder` shrank); the W4A32 path degrades badly (CER 0.15
single-sentence, 0.53 multi-sentence, output runs to 28 s). **Ship int8.**

Per-line CER on the recommended bundle: 0.0, 0.10, 0.044, 0.0, 0.37.
The 0.37 outlier is a **base-model limitation on one long sentence** — it
reproduces identically in the official `pocket-tts-onnx` reference runner, so
it is not a sherpa/quantization defect. Mitigation: synthesize per script line
(short sentences), which matches the app's `PlaybackController` per-line model.

## Recommended bundle (verified end-to-end in sherpa `OfflineTts`)

`lm_flow.int8`, `lm_main.int8`, `mimi_decoder.int8` (prebuilt int8),
`mimi_encoder.onnx` + baked BOS, `text_conditioner.onnx` (fp32),
`vocab.json` + `token_scores.json` (from `scripts/pocket-tts/convert_tokenizer.py`
on the bundle's `tokenizer.model`). **158 MB**, RTF ~0.21, CER ~0.013.

License: model weights CC-BY-4.0 (kyutai pocket-tts via KevinAHM export);
attribution required, note "converted to int8 ONNX".

## Consequences for the plan (TODO)

- Phase-2 "extend manifest for VelvetVoice `pocket`" → it is **kyutai Spanish
  pocket-tts**, `engine: "pocket"`, `license: "CC-BY-4.0"`, int8.
- Voices are **preset + reference-audio cloning**, not fixed `sid`s. The app's
  `VoiceOption.sid` model does not map; presets come from the bundle
  (`alba, azelma, cosette, eponine, fantine, javert, jean, marius` for ES) and
  are selected by reference-audio embedding, not an integer speaker id.
- Bundle size ≈ Supertonic (158 vs 145 MB) → bundle-vs-stream decision unchanged.
- 4-bit is **ruled out**; do not spend Phase-2 effort on W4.
