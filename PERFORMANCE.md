# Glance workspace measurements

## Dual-input replay in 0.12.0

On an M4 Pro, three runs per build used the same two English files, paced in real time with translation off. Order was old, new, new, old, old, new. The table shows medians from the smoke executable. All six results matched the same transcript fixture byte for byte.

| Build | CPU time (user + system) | Elapsed | First draft | Peak physical footprint | Peak feed overrun |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0.11.0 · 3 threads | 4.62 s | 10.03 s | 511 ms | 154.1 MiB | 90 ms |
| 0.12.0 · Efficient, 1 thread | 2.72 s | 10.11 s | 509 ms | 146.9 MiB | 131 ms |

Efficient saved 41% CPU time on this short replay. Peak feed overrun grew by about 41 ms. Fast retains the three-thread option. These measurements exclude the live device taps, echo filter, UI, history writes, translation and optional Qwen. They do not measure system energy use or predict the footprint of a long recording.

A separate 160,000-frame synthetic test at 16 kHz with 30 ms of echo delay measured 33 dB attenuation and 0.990 independent signal energy ratio. Real acoustic performance depends on device latency and the room.

## Regression checks in 0.11.0

A single run per prerecorded English case on the M4 Pro with 20 ms pacing and no translation. First draft starts at playback after loading the model. Peak physical memory comes from the process footprint in `/usr/bin/time -l`. These numbers exclude live input devices, voice processing, desktop rendering and optional Ollama.

| Case | First draft | Peak feed overrun | CPU seconds | Peak MiB |
| --- | ---: | ---: | ---: | ---: |
| Plan, 8.05 s | 340 ms | 91 ms | 3.50 | 109 |
| Fast, 9.785 s | 512 ms | 102 ms | 4.11 | 111 |
| Fast plus a short second input | 508 ms | 103 ms | 4.72 | 108 |

The two prerecorded streams also matched their individual outputs in the smoke suite. This checks routing and shared decoder state. A microphone can still pick up playback acoustically.

- `make test-workspace` checks 200 live appends, source changes, pauses, retained selection, drafts outside the transcript, returning to Latest and activity refresh.
- `make test-overlay` checks 250 different combinations of menu space, hover, pinning, review scroll position and collapse without ordering test panels onto the desktop.
- `make test-voice VOICE_ARGS=--pending` runs 100 cancellation races against an inert permission fixture. This path opens no devices.
- The other voice tests require explicit access to devices. `make test-voice VOICE_ARGS=--mic-only` briefly exercises the processed microphone using a dummy system tap. It delivered 11,194 resampled frames and stopped. The original combined test stalled in Core Audio while creating the system tap. The new startup sequence resolves that step off-main before opening the microphone. Live acoustic rejection and simultaneous device capture still need validation.
- With Accessibility enabled for the test process, `make test-insert ELECTRON=/path/to/Electron` opens disposable test editors. Run with `GLANCE_COLD_EDITOR=1` to start Electron without pre-enabled accessibility. In one native and two Electron 45.8.2 runs, each accepted 100 consecutive multilingual insertions, a 3,200-character replacement, and rejected cursor, field and password changes. These tests use synthetic text and no third-party account.

### Local model selection

Three synthetic tasks covered an order recap, a three-word launch title and a decision with an owner and deadline. At temperature zero, the 88 MB and 105 MB [SmolLM2 135M variants](https://ollama.com/library/smollm2/tags) changed a completed cancellation into a future action. Both missed the title-length constraint and neither reliably reported the decision. [Qwen2.5 0.5B](https://ollama.com/library/qwen2.5:0.5b) retained the decision and action but also missed the title length. Timings for these short responses were 299–741 ms for SmolLM2 and 337–717 ms for Qwen, including loading with an immediate unload requested. Model sizes refer to downloads. This small comparison supports leaving automatic chapter highlights extractive and model-free. Review generated answers against the transcript.

## Channel checks in 0.10.0

The smoke test interleaves two different English WAV fixtures through separate decoders with shared weights. Each final transcript matched its own single-input run byte for byte. This checks decoder isolation. It cannot measure microphone leakage from speakers, live latency or real meeting accuracy. Workspace → Activity reports the first signal per input, dropped audio frames on overflow and finalized line counts when stopped. No continuous CPU or memory sampler runs in Glance.

## Dashboard and streaming 0.9.0

On an M4 Pro I ran three single-input English fixtures once per configuration, with 20 ms blocks paced at playback speed. Adaptive uses the one-thread setting for single input. Fast uses three threads. No microphone, UI rendering, translation or LLM was involved. The first draft is the first nonempty callback after playback starts with the model loaded. It includes any leading silence and says little about the delay of subsequent words.

| Clip | Mode | First draft | CPU seconds (user + system) | Peak physical memory |
| --- | --- | ---: | ---: | ---: |
| Fast, 9.785 s | Adaptive | 504 ms | 2.44 | 147 MiB |
| Fast, 9.785 s | Fast | 514 ms | 4.32 | 141 MiB |
| Plan, 8.05 s | Adaptive | 352 ms | 2.12 | 142 MiB |
| Plan, 8.05 s | Fast | 345 ms | 3.61 | 149 MiB |
| Speech, 11 s | Adaptive | 882 ms | 2.83 | 172 MiB |
| Speech, 11 s | Fast | 876 ms | 5.03 | 176 MiB |

The six final CLI outputs matched the earlier build byte for byte. This is a regression check on three clips. It provides no general accuracy estimate. The fast clip needed 480 ms of audio for the first draft, down from 640 ms. The [decoder patch](scripts/first-draft.patch) retries a blank early pass sooner while preserving the beam width and normal refresh interval once words appear. On that clip the one-thread run used more CPU time than the previous one-thread run. We kept the faster first draft. The folded notch defers text measurement until opened, and the decoder skips digital zeroes after four seconds of sustained silence.

TinyASR runs its current model format on CPU. The presence of a Neural Engine in the machine does not establish performance or power savings. A compatible Core ML model would need [device-level profiling](https://developer.apple.com/documentation/coreml/analyzing-a-core-ml-model-s-performance-in-xcode) and accuracy comparisons on matching audio.

## Live captions 0.8.2

Live display follows the latest recognition result without the previous 1.5–3.5 second wait per phrase. Tests cover bursts, revisions, late translations, manual review, hover controls, size, opacity, stop priority, close and silence.

I fed 9.785 seconds of fast English to TinyASR in 20 ms blocks at playback speed. Each row is one run on this Mac without translation or an LLM. The paired test feeds the same clip to two decoders sharing weights. Each run produced 27 partials on the first channel and identical final text.

| Configuration | First draft | Largest feed overrun | CPU seconds | Peak physical memory |
| --- | ---: | ---: | ---: | ---: |
| Fast, one input | 673 ms | 106 ms | 4.05 | 141 MiB |
| Battery, one input | 661 ms | 126 ms | 2.08 | 137 MiB |
| Fast, two simulated inputs | 671 ms | 136 ms | 6.05 | 155 MiB |

First draft measures time from playback start after model loading to the first nonempty recognition callback, with 640 ms of audio consumed. Overrun measures how late the calls to feed all active decoders finished against the playback clock. Neither measurement includes microphone capture or screen rendering. CPU time and memory cover the whole command. These short samples cannot predict a whole meeting’s energy use.

To repeat with a 16 kHz mono WAV, set GLANCE_TEST_REALTIME=1 and GLANCE_TEST_THREADS=3 for --smoke, using 1 for Battery. Add GLANCE_TEST_PAIR=1 to simulate dual input. GLANCE_TEST_TIMING=1 reports audio position without pacing. The CLI prints recognized text to standard output, so use non-sensitive fixtures.

The three English inputs listed under 0.8.0 produced byte-identical final CLI output on 0.8.1 and 0.8.2. This checks for regressions on those samples only.

## Listening indicator 0.8.1

The overlay test checks that Glance has no idle overlay, listening uses a 48 × 2 point shadowless line and the collapsed panel ignores mouse events and cannot take keyboard focus. Speech and caption toggles leave the dashboard collapsed. The earlier dimensions below apply to 0.8.0.

## Dashboard build 0.8.0

The uncompressed app occupies 4.02 MiB. The app launched with capture off, a 328 × 38 point dashboard centered over the camera on a 1800 × 1169 point display, and a 17.8 MiB idle footprint in one vmmap sample. Caption windows are off at launch. Neither recognition model is included in that app size.

### Small English model comparison

Cells show median **CPU seconds / wall seconds / peak physical MiB** from three runs on this Mac with three CPU threads, no translation, no LLM, and no live capture. Each run includes loading the model. Lower is better. All three Glance transcripts were identical across builds 0.7.2 and 0.8.0.

| English input | Glance TinyASR stream | Whisper Tiny.en whole file | Whisper Tiny.en rolling |
| --- | ---: | ---: | ---: |
| Fast speech | 2.44 / 1.22 / 131 | 1.20 / 0.44 / 126 | 8.34 / 2.93 / 132 |
| Demo rescheduling | 2.12 / 1.09 / 147 | 0.92 / 0.34 / 124 | 7.12 / 2.49 / 132 |
| JFK sample | 2.85 / 1.36 / 178 | 0.93 / 0.35 / 125 | 8.18 / 2.85 / 133 |

The 30.7 MiB [Whisper Tiny.en Q5_1 weights](https://huggingface.co/ggerganov/whisper.cpp/blob/main/ggml-tiny.en-q5_1.bin) were cheaper for a completed clip. Updating every second with the last five seconds of context used 2.9–3.4 times the CPU time of Glance’s stateful TinyASR stream. This is a comparison of two inference strategies. The rolling test repeated work and did not include reconciling the text. Other implementations and chunk sizes could differ. The clips are too few to estimate accuracy. On the synthetic planning clip TinyASR recognized the name Maya and Whisper produced “my of”.

For reproduction, use the fast fixture below, the [whisper.cpp v1.8.2](https://github.com/ggml-org/whisper.cpp/tree/v1.8.2) sample at `samples/jfk.wav` and a macOS Alex voice at default speed saying “Let's move the demo from Tuesday to Thursday. I'll send Maya the updated version by five. Did you say fifteen percent or fifty percent?” Convert to mono 16 kHz PCM16. Run the Glance smoke command below with three threads. Build whisper.cpp in Release mode with Metal disabled, then measure `whisper-cli -m ggml-tiny.en-q5_1.bin -l en -t 3 -bs 4 -ng -nt -np -f clip.wav` with macOS time. For the rolling column pass each successive window as an additional `-f` argument in one process. Start at one second, advance one second at a time, include the final partial second and limit each window to five seconds.

## Earlier workspace build 0.7.2

One Apple silicon Mac, 24 GiB RAM, 12 logical CPUs. Measurements compare upstream `3a83786` with the workspace build. The default Adaptive setting chooses Fast on AC and Battery on battery power or in Low Power Mode when listening starts. Both use the original full decoder, including beam width 4. Battery changes thread count, without reducing draft frequency or search width.

## File recognition

Three runs per case. Each cell lists **CPU seconds / elapsed seconds / peak MiB**, with medians computed independently. CPU seconds sum user and system time across threads. Peak is the physical memory footprint reported by macOS time. These tests process the file as quickly as possible. They do not measure capture latency, battery life or a steady-state live CPU percentage.

| Input | Upstream | Fast | Battery |
| --- | ---: | ---: | ---: |
| English, fast speech | 2.24 / 1.09 / 132 | 2.31 / 1.14 / 140 | 1.65 / 1.68 / 139 |
| Spanish | 1.53 / 0.69 / 87 | 1.56 / 0.71 / 97 | 0.99 / 1.02 / 89 |
| Hebrew | 1.71 / 0.76 / 105 | 1.75 / 0.78 / 101 | 1.26 / 1.30 / 84 |
| English + Hebrew, Auto | 2.66 / 1.22 / 183 | 2.67 / 1.22 / 181 | 1.92 / 1.95 / 168 |
| English, 30 seconds of digital silence between repetitions | 2.49 / 1.13 / 222 | 1.66 / 0.81 / 120 | 1.11 / 1.13 / 116 |

Final transcripts matched upstream byte-for-byte on these five clips. That is a regression check on a small test set. It does not establish general accuracy. The Arabic smoke sample, for example, had transcription errors. A battery run took longer but used roughly 26–35% less CPU time on the first four clips. Fast stayed close to upstream throughput. Some active memory peaks increased. Exact digital zeros beyond eight seconds are skipped until a nonzero sample arrives. Real microphone noise rarely qualifies.

## App and model costs

The GUI used 17.7 MiB physical footprint after startup and sampled at 0.0% CPU over three seconds without capture. A temporary bundle identifier isolated it from a running installation. In a separate single run on the fast English fixture, Adaptive used about 133 MiB peak for one recognizer, 132 MiB for two concurrent sessions sharing the weights, and 295 MiB with Hebrew translation enabled on one session. The paired test fed two file streams serially through the shared weights. It did not open live hardware. The second stream adds compute and its own decoder state, even though the peaks here are close. Peak figures include temporary buffers, so subtraction does not isolate exact model allocations.

No general-purpose LLM runs for transcription, OPUS translation or Light cleanup. An optional Ollama runner is a separate process and was off for the measurements. Its RAM and disk usage depend on the selected model.

| On disk | MiB |
| --- | ---: |
| Upstream source build, before downloads | 10.84 |
| Workspace build, before downloads | 3.96 |
| Shared voice detector | 2.11 |
| English speech pack | 36.49 |
| Six pinned speech packs plus shared voice detector | 243.13 |
| Optional language detector for Auto | 4.24 |
| Optional English to Hebrew translation | 79.68 |

An English-only install uses roughly 43 MiB. All six pinned languages bring the total to about 247 MiB. The language files are shared across builds under Application Support. Totals exclude optional translations, history, build tools and the download archive. The app's largest icon is 512 physical pixels.

## Reproduce

Build the upstream release binary from the commit above in a separate checkout. Run `make test test-overlay test-workspace` on this branch. Point both apps at the same test models. Use the same macOS voice and WAV for each comparison. Example commands for this branch follow.

```sh
export GLANCE_MODEL_DIR="$PWD/build/test-models"
app=build/Glance.app/Contents/MacOS/Glance
GLANCE_TEST_THREADS=3 /usr/bin/time -l "$app" --smoke build/fast.wav en
GLANCE_TEST_THREADS=1 /usr/bin/time -l "$app" --smoke build/fast.wav en
GLANCE_TEST_PAIR=1 /usr/bin/time -l "$app" --smoke build/fast.wav en
/usr/bin/time -l "$app" --smoke build/fast.wav en he
```

Additional cases use `spanish.wav es`, `he.wav he` and `both.wav auto`. The Hebrew fixtures require the Carmit system voice. For the silence case concatenate the mono 16 kHz English fixture `en.wav`, 480,000 zero samples and the same fixture again in a WAV file. Compare standard output with `cmp`. The smoke CLI overrides apply only to testing.

## English second pass in 0.13

We compared the first six sorted utterances from each of five LibriSpeech test-clean speakers (1284, 1320, 1995, 2094 and 260) on one M4 Pro. Each recognizer received the same 235.66 seconds of speech in 30 individual 16 kHz files. EnglishTextNormalizer and word-level Levenshtein distance produced 621 reference words. Times include process startup. The long-file suite ran concurrently for part of this comparison.

| Engine | Word errors | WER | Total wall time | Total CPU time | Median peak footprint |
| --- | ---: | ---: | ---: | ---: | ---: |
| Glance streaming recognizer, one thread, unpaced | 31 | 4.99% | 49.54 s | 48.25 s | 143.5 MiB |
| Whisper Base English, chunks | 14 | 2.25% | 4.25 s | 1.98 s | 343.3 MiB |
| Whisper Small English, chunks | 5 | 0.81% | 10.25 s | 4.71 s | 808.3 MiB |
| ACFT Base English, trim | 14 | 2.25% | 2.64 s | 2.04 s | 343.3 MiB |

[whisper.blood at 9d2bb14](https://github.com/Heman10x-NGU/whisper.blood/tree/9d2bb14a1a004902de43393d4eced2e2a5d3d0c3) also passed its five-file 6,825-word chunk suite. Small scored 2.30%, Base 3.08%, and ACFT Base trim 3.24%. Only Small is offered for optional re-recognition. Metal runs work on the GPU too, so CPU time cannot be used to infer energy consumption. Complete-file speed does not predict first caption latency. Read English speech does not measure overlapping voices, other languages, or personal vocabulary. One synthetic name was correct in the live engine and misspelled by all three Whisper variants.

The upstream input test wrote the original four magic bytes to test an invalid file. The unmodified test passed 18/19. A local rerun with a genuinely invalid header passed 19/19. All 24 unit and 58 Metal cases passed using Blood 0.0.25. The Glance model test accepts GLANCE_WHISPER_TEST_MODEL and GLANCE_WHISPER_TEST_WAV for an optional English pipe check using a short 16 kHz PCM16 fixture mentioning Thursday and fifteen percent.
