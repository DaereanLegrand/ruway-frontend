# Prompting Pocket TTS (how Ruway steers the voice)

The shipped engine is kyutai Pocket TTS (`pocket`) via sherpa-onnx `OfflineTts`.
It has **no text-prompt / instruction interface** (that is VelvetVoice's
text-described-voice feature, which we did not ship). Everything you can control
is one of: **text**, **reference clip**, or a **generation config knob**. All of
the below was measured on the shipped fp32 bundle (CPU, 4 threads); numbers are
from `tools/bench/velvet-spike/probe_text.py` / `probe_prompt.py`.

## 1. The text itself (the strongest lever)

The model reads punctuation and casing as prosody. Same words, different marks,
measurably different audio:

| Input | Audio | Effect |
|---|---|---|
| `El velo cae y la funcion comienza.` | 1.83 s | baseline |
| `¡El velo cae...!` | 1.76 s | urgency/lift (small) |
| `¿El velo cae...?` | 1.72 s | question contour |
| `El velo cae... y la funcion comienza.` | **3.10 s** | ellipsis → long pause (~+70%) |
| `El velo cae, el publico calla, y la funcion, por fin, comienza.` | **4.15 s** | commas → pauses |
| `EL VELO CAE Y LA FUNCION COMIENZA.` | **3.03 s** | caps → slower/emphatic |
| `El velo cae. El publico calla. La funcion comienza.` | 2.21 s | sentences split + pauses |
| `Silencio.` | 0.32 s | single short word |

Practical rules, straight from sherpa's own prep (`PreparePocketTtsText`): each
chunk is capitalized and given a terminal period before synthesis — the model
drops the first word / garbles the last without them. So:

- **Pace/emphasis**: use commas and ellipses (`...`), not a `speed` argument.
- **Pauses**: sentence breaks. The app synthesizes **per script line**, so each
  line is naturally one chunk; long lines are split at sentence punctuation.
- **Emphasis**: sparing CAPS and `¡!`/`¿?` change delivery.
- **A single short word** produces very short audio (good for interjections).

Ruway's expression tags (`<laugh>`, `<breath>`, `<sigh>`) are passed in the text
by `applyExpressionTags`; they are ordinary tokens to the model, so they mostly
lengthen/perturb delivery rather than acting as control codes.

## 2. The reference clip = the voice

The "voice" is a short WAV the engine clones from (`referenceAudio`). Changing
the clip changes the timbre; it is the only way to pick a voice.

- 8 bundled presets (`alba, azelma, cosette, eponine, fantine, javert, jean,
  marius`) + any user-cloned clip (Personajes → Crear una voz).
- `max_reference_audio_len` (extra, seconds, default **10**) caps the reference;
  longer is trimmed. Ruway trims user clips to 10 s at creation.
- Reference quality drives output quality: clean, single-speaker, ~3–10 s.

## 3. Generation config knobs (`GenerationConfig` / `extra`)

| Knob | Type | Default | Measured effect | Use |
|---|---|---|---|---|
| `num_steps` | int (field) | 1 | 1/2/4 all ~same duration; higher = slightly cleaner, marginally slower. | Keep **1** (1-step flow). |
| `temperature` | extra float | 0.7 | 0.1 more monotone, 1.2 more variable; small effect on duration. | Leave 0.7; lower for consistency. |
| `seed` | extra int | -1 (random) | Same seed → byte-identical audio (reproducible). | Set a seed for deterministic renders/caching. |
| `frames_after_eos` | extra int | 3 | Trailing frames after end-of-speech. | Higher = a touch more tail/silence. |
| `max_frames` | extra int | 500 | Hard cap on generated frames (safety). Measured: 40 ≈ 1.57 s cap. | Safety valve against runaway lines. |
| `chunk_size` | extra int | 15 | Decoder chunk size (perf, not prosody). | Leave default. |
| `max_char_in_sentence` | extra int | 200 | Long sentences are split at this length. | Lower to force shorter chunks. |
| `min_char_in_sentence` | extra int | 30 | Short sentences merged up to this. | Raise to merge; lower for choppy. |
| `silence_scale` | float (field) | 0.2 | Scales silence in the output. | Tune pause length. |
| `speed` | float (field) | 1.0 | **IGNORED by pocket** (no output resample; only resamples the reference). | Do not rely on it. |
| `sid` | int (field) | 0 | **Unused** — pocket voices are clips, not ids. | Do not use. |
| `lang` extra | string | — | **Ignored by pocket** (the manifest still passes it; harmless). | No-op. |

Reference: sherpa-onnx `offline-tts-pocket-impl.h` documents exactly
`max_frames, frames_after_eos, temperature, chunk_size, max_reference_audio_len,
max_char_in_sentence, min_char_in_sentence, seed`.

## 4. What does NOT exist (do not claim it)

- No text-instruction voice ("a scary zombie voice") — that needs the English
  text-prompt stack we rejected.
- No speaker id / multi-speaker index — one voice per clip.
- No SSML, no phoneme input for pocket (phoneme/token paths exist for other
  engines only).
- `speed` and `lang` are inert for this engine.

## How Ruway uses this today

- One `speak()` per script line; the line's text (with expression tags) is the
  prompt; the cast voice is the reference clip; `num_steps = pack.numSteps` (1);
  `extra` currently only carries the inert `lang`.
- To expose more control to users later: per-line `temperature`/`seed` in the
  line sheet, and a per-voice `max_reference_audio_len`. Both are plumbed
  through `OfflineTtsGenerationConfig.extra` with no engine change.
