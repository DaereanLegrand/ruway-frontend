# UI/UX judge rounds

Four independent judges, blind to the implementation, drove the running app on
an iPhone 11 simulator and scored it 0–10. Each round was followed by fixes.

| Round | Judge | Score | Verdict that mattered |
|---|---|---|---|
| 1 | Product design | 6/10 | Craft is real; the chat surface reads as a transcript, not a conversation. |
| 2 | Theatre director | 4/10 | **The app speaks every line, including mine.** No rehearsal happens. |
| 3 | Accessibility auditor | 4/10 | Transport unlabelled, presets not buttons, 16 pt targets, text-scale breakage. |
| 4 | Product sceptic | 4/10 | Excellent prompter with a chat skin, not a rehearsal partner. |

All four converged on one defect: the app never handed the actor the turn. That
is now fixed and pinned by tests (`handing the turn to the actor`, three cases).

## Round 2 after the fix

| Judge | Before | After | Remaining |
|---|---|---|---|
| Theatre director | 4/10 | **6/10** | auto-advance on end-of-speech; mic state must be honest; mode change left a phantom hold. |

The three round-2 demands were all addressed:

1. A mode change releases any hold the old mode created.
2. The microphone now surfaces permission refusal and a "Escuchando…" state
   instead of silently behaving like a hold.
3. Default casting reads gender from a Spanish honorific ("Don", "Doña") rather
   than guessing from first names, so a classic cast is no longer misgendered.

## Outstanding (known, not hidden)

- Advancing a held line still needs one tap — now a small check in the chat
  gutter beside the bubble, not a button inside the text. Voice-activity
  auto-advance is the next feature, not a claim.
- `con micrófono` scores a line but does not yet show the transcript inline.

## Round 4 after the transport + fill work

| Judge | Score | Verdict |
|---|---|---|
| Final product designer | **7/10** | "One chat screen delivers the ask"; theatre identity 9/10. Two fixes named: make the listening state unmistakable, kill the dead blank states. |

Verified by an independent device check after the last change:

- Transport is symmetric: screen centre 207 pt, play button centre 207 pt, outer
  margins 16/16, order repeat · previous · play · next · cog.
- The per-line play symbol is gone. In its place the bubble fills left to right
  (measured boundary 70 px → 135 px → 177 px across one line), finished lines
  stay filled, unplayed lines stay at the dark tint.
- One judge correction was accepted and fixed rather than argued with: the
  played-end text contrast is 4.2–5.3:1 (AA-large), not 4.5:1 (AA-normal). The
  code comment and `ARCHITECTURE.md` now state the measured range.
