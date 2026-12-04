# Phone voice mode: listening through music and noise

## Why
With music or white noise in the background, the phone's voice mode took the noise for speech: its VAD only
measures loudness, so an utterance opened on the music, never reached 1.5 s of silence, and up to 15 s of it went to
STT, which came back as nonsense ("hai hai hai ...") and an empty reply.

## Goals / non-goals
- Goal: background music and steady noise neither open nor hold open an utterance; the owner's speech over them is
  still heard and ends on their pause.
- Goal: an utterance that is mostly not a human voice never reaches STT (no paid call, no nonsense command).
- Non-goal: telling the owner apart from a singer (voiceprint gating of songs: option 3, not picked).
- Anti-goal: the owner's own voice dimmed or missed (why the audio sent to STT stays raw, option 2 not picked).

## Approaches
1. **Picked.** RNNoise's voice probability (already used on the desktop, `host/src/denoise.rs`) drives the phone's
   VAD alongside loudness, and an utterance under the desktop's 35 % voice share is dropped before STT.
2. Option 1 plus the denoised audio sent to STT: cleaner input, but RNNoise dims the voice (the desktop saw the
   wake word stop triggering), so not picked.
3. Option 1 plus voiceprint gating of every utterance against sung vocals: more rejections of the owner, later.

## Design
- `core::vad::Vad` takes an optional speech probability per chunk (`set_voice(p)`); with one, a frame counts as
  voiced only when it is loud enough **and** p > 0.5. Without one it behaves as today (desktop, tests).
- The phone loop runs `sora_host::denoise::Denoiser` on each mic chunk (after the echo canceller) for the
  probability only; the VAD and STT keep the raw samples.
- Before STT the phone drops an utterance whose `voice_share` is under 35 % and logs it, as the desktop does.

## Left to the builder
Where exactly the drop sits relative to the voiceprint check; the log wording.
