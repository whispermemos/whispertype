# Hands-free dictation experiment

**A local speech detector plus one short transcription per pause was enough
to recognize “okay”, “alright”, and “so” on an M5 Pro.** The most useful
change was deciding *when* to transcribe. Once the first word has been
checked, the rest of that stretch of speech needs no more wake checks.

We tested this in a separate macOS app called OkaySo. It flashed and played
a chime on a match. It did not start dictation, paste text, or send a request
to an agent. WhisperType's behavior is unchanged.

## What counted as a trigger

| Speech | Result |
| --- | --- |
| After a pause, “Okay so I want you to look at the project…” | One chime for “Okay” |
| After a pause, “Alright let us try this again” | One chime for “Alright” |
| After a pause, “So can you please check my calendar?” | One chime for “So” |
| “That sounds okay to me” or “I think so too” | No chime |
| “Okay please check the time”, a pause, then “So I have another question” | Two chimes |

The first version looked for “okay, so” anywhere in overlapping two-second
windows, checking every 800 ms during speech. It caught words across window
boundaries, but a conversation could trigger it mid-sentence. A short
Australian English sample also came back as “Okay, sir”. Accepting a single
opening word removed the dependency on recognizing both words correctly.

## How the final detector worked

1. **Wait for quiet.** Resample the microphone to 16 kHz mono. Run
   [Silero VAD v6.2.1](https://huggingface.co/aufklarer/Silero-VAD-v6.2.1-CoreML)
   on the CPU using the Core ML implementation from Whisper Memos. Each
   512-sample frame lasts 32 ms. Require 16 consecutive frames with speech
   probability below 0.35 (512 ms), even at startup. This prevents starting
   the app halfway through a sentence from immediately triggering a check.
2. **Capture the opening.** When speech probability reaches 0.5, include
   the preceding 192 ms to preserve soft initial sounds. Collect up to
   960 ms from speech onset, ending earlier if another full pause occurs.
3. **Check once on the GPU.** Run the same
   [4-bit Cohere Transcribe 2 Nano checkpoint](https://huggingface.co/nativ-community/cohere-transcribe-2.0-nano-4bit/tree/eca8f6ddd116824c1f1c1b98bbf8742d90f1c8df)
   as WhisperType, using MLX Audio Swift 0.2.2, English, verbatim mode,
   temperature zero and a 48-token limit. Verbatim mode helps preserve
   leading fillers that could otherwise change which word appears first.
4. **Match the first word only.** Ignore case and punctuation. Accept
   “okay” or “OK”, “alright” or “all right”, and “so”. Reject “sorry”
   and “some”. After either a hit or a miss, wait for another full pause.
   A pause that ended a short clip already counts.

The detector kept microphone audio and transcripts in memory only. Once
the model was cached, recognition worked offline.

## Measurements on one Mac

We used an Apple M5 Pro with 18 CPU cores and 48 GiB of unified memory,
running macOS 27 on AC power. The transcription benchmark used WhisperType's
release libraries and clean mode with automatic language detection. Each
duration had 18 warm runs across three synthetic English voices. Timings
include loading the WAV and waiting for GPU work to finish.

| Audio length | Median back-to-back time | Speed relative to real time |
| --- | ---: | ---: |
| 1 s | 25 ms | 40× |
| 1.5 s | 29 ms | 53× |
| 2 s | 31 ms | 64× |
| 5 s | 46 ms | 108× |
| 10 s | 70 ms | 144× |
| 30 s | 156 ms | 192× |

**Spacing the one-second clips roughly a second apart raised the median to
72 ms (14×).** That better approximates intermittent use. Some cold first
inferences took 4–5 seconds, so the prototype ran a warm-up pass before
starting the mic. The live detector showed 77–103 ms of inference time for
the matches we observed. With a full 960 ms opening, that implies roughly
one second from speech onset to a chime. We did not time end-to-end latency.

We also sampled the running prototype with the final three-word rule.

| Resource | Observation |
| --- | --- |
| CPU | About 3% of one core during quiet stretches. Two roughly one-minute samples averaged 3.9% and 5.0% of one core, with brief bursts around 10–14%. |
| GPU | Metal execution time attributed to the app was about 0.9% of elapsed time over a 41-second sample. |
| Memory | About 530 MiB typically, with a process lifetime peak near 609 MiB. |
| CPU power | Process energy counters averaged about 12–19 mW across the two samples. This excludes the mic, GPU and other system costs. |

These observations describe resource use on one machine. We did not measure
battery life, slowdown of other apps, or the incremental cost inside
WhisperType with its model already loaded.

## What remains unproven

All 12 synthetic cases produced the expected checks and matches, including
isolated words, mid-sentence uses and two triggers separated by a pause.
They establish the timing and matching behavior. They cannot establish a
real-world false activation rate. A speaker on a call can genuinely start
a sentence with “so”, and a long hesitation can also rearm the detector.
There was no speaker or intent verification.

Three details matter for a future WhisperType trial.

- [SpeechPauseDetector](../WhisperType/Library/SpeechPauseDetector.swift)
  already runs Silero via MLX. Its callback marks a break after sustained
  speech and 256 ms of quiet. Wake detection needs an initial quiet period
  and a speech onset. The CPU measurements above used Core ML for Silero.
- [LocalCohere](../WhisperType/Helpers/LocalCohere.swift) already loads the
  checkpoint. A wake check could reuse it with in-memory samples and
  verbatim mode while ordinary dictation keeps its clean output.
- [RecordingManager](../WhisperType/Managers/Recording/RecordingManager.swift)
  would need to retain audio while the wake decision is pending. Someone
  saying “So can you…” may already be several words into the request when
  recognition finishes. Keep pre-activation audio out of history and
  [cloud uploads](../WhisperType/Helpers/Uploading.swift).

The next useful measurement is unintended activations per hour during
ordinary work and calls, broken down by wake word. Also count missed
intentional starts and check that dictation preserves the first words
spoken immediately after the trigger.
