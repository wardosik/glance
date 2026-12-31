<p align="center"><img width="82" alt="Glance" src="site/glance.svg"></p>
<h1 align="center">Glance</h1>

<p align="center">A private, on-device conversation log for macOS.<br>Scrub through speech, find the exact words and turn on live captions when you want them.</p>

Glance runs on Apple silicon Macs with macOS 15 or later. Build the [active branch](#build-from-source) for the dashboard and transcript workspace. The original upstream release and web demo predate these features. Language packs download on demand, then recognition and translation work offline.

## Workspace and notch

Save any open transcript and quit the previous copy before switching.

**Start and stop.** Click the waveform. The first row has **System**, **Microphone** and **Both**. Select either microphone option and allow the macOS prompt. During capture, select the new source and confirm **Stop & switch**. Dismiss the menu to cancel. Starting again is a separate step. If access was denied, choose **Open Microphone Settings** and enable Glance. Selecting an input never starts recording. Choose **System** to keep the microphone off. Press **⌥⌘G** to start and again to stop. Recording is off at launch. System audio includes notifications. In Both, **Reduce speaker echo** compares the microphone with the system tap using SpeexDSP. This input-only processing can leave some speaker bleed. Turn it off with headphones to save work. Both tracks use the same language and share recognition weights. Mac and Mic identify inputs. Use capture only where everyone has agreed.

**Quit immediately.** Click the menu bar waveform and choose the red **Quit** button, or right-click it and choose **Stop & Quit Glance**. The menu shows the listening state and selected source during capture. Quit disconnects the inputs, drops unfinished drafts and closes Glance. Session-only text disappears on exit. Already submitted encrypted history writes can finish. To keep reviewing the current session, use **Stop Listening** instead. Closing the caption window alone leaves listening on.

**Library.** Opening Glance shows your transcripts. Open the app again, click the sliders, or right-click the waveform and choose Transcript library. The sidebar groups new listening sessions and gaps of at least three minutes. Choose a conversation or scroll through All transcripts. Settings includes language, placement, CPU use, insert shortcuts and history.

**Dashboard.** Click the chevron by the camera. Two live lines fit inside the menu bar. Both shows Mac and Mic separately. Rest the pointer for 85 ms to see four lines of scrollback. Moving across the strip postpones expansion. Click the text or the arrow to pin eight lines. Scroll back to review. The minus hides the strip and leaves capture running. Rolling mode omits finalized scrollback.

Drag the left grip to set a width, including past the automatic menu boundary. Manual width can cover app menus. Double-click to restore automatic sizing. With Accessibility permission Glance measures menu positions when the frontmost app changes. A compact fallback applies if measurement fails.

**Captions.** The separate window starts off. Choose **Captions** on the dashboard or **Add live captions** in the menu to follow new speech. **Hide live captions** leaves transcription running.

**Copy and save.** **Copy all** and **Save TXT** export the finalized lines still in the capture buffer, including matching translations. Both labels each source. For a shorter excerpt, right-click the waveform during capture and choose **Copy last**. This uses the insert duration and includes drafts. Both limits this action to your microphone.

**Auto-save TXT.** More → Auto-save TXT offers a local folder under `~/Library/Application Support/Glance/Transcripts`. After you opt in, each listening session writes a new plain text file starting with the next finalized phrase. Open Local files to reveal the destination, or manage the setting in More. TXT copies remain after corrections or deletion of encrypted history. A synced folder may upload text. Rolling mode disables automatic TXT.

**History.** Choose a retention policy before starting. Finalized phrases appear automatically while the workspace is open.

| Mode | What stays available |
| --- | --- |
| Session (default) | Text stays in memory until Clear, the next successful session or quit. |
| Rolling | Retain only the selected insertion window in memory, clear on stop and omit these words from Workspace. |
| Until deleted · Encrypted | Finalized text and input labels stay in a local archive across restarts until explicitly deleted. The live insertion buffer holds about two minutes. |

**Review.** Search by word, displayed date or local time. Filter by input. Use ⌘A and ⌘C in the transcript, or Copy all, to copy the visible conversation or matching text. More → Toggle timeline shows a two-track density graph. Drag across the bars and use arrow keys to move between phrases. Latest resumes following. Drafts and finalized text appear together.

**Summarize.** Get timestamped key sentences grouped by microphone and Mac audio. Glance ranks phrases locally by detail, requests and commitments, with coverage across the conversation. Summarizing an unfiltered conversation saves the result with the first phrase under the same retention policy. All transcripts defaults to the latest conversation. Filtered or selected excerpts show a temporary preview. Hide the summary and run again to refresh it after edits. More → Copy last minute uses the minute at the playhead.

**Run Shortcut on selection…** previews the input before passing it to a named Apple Shortcut. Choose a trusted shortcut because it may share data or perform actions.

**Dictionary.** Open Dictionary from More in Workspace. Enter a preferred spelling and optionally what Glance usually hears. These rules replace whole words or phrases in future drafts and finalized text. They do not retrain the speech recognizer. Select text within one Transcript line and click **Correct…** to edit the workspace entry. The original capture buffer used for Copy, Save and insertion stays unchanged. Check **Remember** to save a correction for next time.

Turn on **Suggest repeated terms and learn from edits** to preselect Remember and suggest words heard on at least three different finalized lines. The app counts up to 384 distinct words in memory per session, skips Rolling mode and clears counts when stopped. Approve the spelling before saving. Dictionary entries stay in the local Keychain until removed from Dictionary, independently of transcript deletion. The limit is 64 entries or 3,800 encoded bytes.

**Storage.** Glance loads the most recent page first and adds older pages in the background. Closing the window releases the transcript view's data. A purgeable in-memory cache holds up to 2,048 decrypted entries to speed up reopening. Switching history modes leaves archived entries in place. More → Delete history erases stored transcripts and summaries.

**Locked history after an update.** Version 0.13.1 skips older encrypted rows on startup. They stay in the archive. New encrypted entries use a separate Keychain item. Only **Unlock earlier… → Request access** can initiate an interactive request for the earlier key. macOS may describe this as exporting a key. Denial stops the operation and keeps those entries locked. Access granted for one operation may be insufficient for the whole archive. Background reads do not request interactive access. The app never needs your password entered in a Glance field.

**Privacy.** The live Activity panel shows the last 12 event descriptions since launch, held in memory. Glance does not save audio files. With encrypted history enabled, Apple Security seals each entry using ECIES with AES-GCM and a private key stored in the login Keychain. The SQLite file in `~/Library/Application Support/Glance/History` contains plaintext timestamps and encrypted payloads. File sizes and timing are visible. Clear removes the live transcript. Neither Clear nor Delete history retracts clipboard content, text already pasted, backups or saved files. If the key becomes unavailable the app cannot recover existing entries. Screen sharing can reveal the dashboard, workspace and captions.

## Recall speech at the cursor

- In the waveform menu, change **Insert last** at any time while listening. Click the shortcut to record a new combination with Command, Option or Control, optionally Shift, or a function key from F1 to F20. Escape cancels. Busy indicates that registration failed. Choose a free shortcut.
- While listening press **⌥⇧V** by default to insert the last 30 seconds, one minute or two minutes at the cursor. In dual mode this shortcut selects only microphone text. It includes the latest draft and uses approximate phrase boundaries. It replaces selected text without pressing Return.
- Allow the installed Glance in **Privacy & Security → Accessibility** for direct insertion. A locally signed update may need the previous Glance entry removed with − and the new app added with +. Until macOS recognizes this build, pressing Insert copies recent text locally for ⌘V. Glance checks the front app, editor and selection again after cleanup. Native fields use Accessibility text replacement. Chromium and Electron editors can take a few seconds to expose their accessibility tree. Glance sends a single Unicode key event pair to the target process in compatible editors, with control characters replaced by spaces. A sent event does not prove that the editor accepted it. If the field is unavailable, Glance offers a temporary Copy button. It never presses Return.
- **On insert** starts on Verbatim. Light runs on device without any model. It tidies spacing and punctuation, with limited capitalization and contraction fixes for English. It does not alter saved text.
- Optional **Qwen 0.5B** downloads directly in Glance (429 MB, verified against a pinned SHA-256 digest). The bundled helper loads it only during requested insertion cleanup and exits afterwards. No separate app or server is required. Insertion keeps the original if the output changes words. Cleanup never rewrites history.

- Optional **Whisper · English** downloads OpenAI Small English (488 MB). Select English before listening. This mode retains the selected 30, 60 or 120 seconds of audio in RAM. With both inputs only the microphone is included. Stop, clearing the buffer, or switching modes drops it. On insert a short-lived Metal helper reads that audio through a pipe, then exits. No recording is saved. This second pass can change words and names. It leaves captions and the archive unchanged. If no new result is available Glance uses live text.

**Recognition** uses full TinyASR decoding for all modes. Efficient uses one decoder thread. Fast uses three unless Low Power Mode is active. Restart listening after switching power sources. See [measured resource use](PERFORMANCE.md).

## Quick start

1. Build the branch below and open Glance. The app uses a local signature and has no Apple notarization.
2. Click the waveform in the menu bar. Choose **Preview** to see a sample without starting audio capture.
3. Click the sliders, then **More → Audio & caption settings…**. Choose your language, translation and retention mode before starting.
4. Press **⌥⌘G** or choose **Start listening**. Allow the required audio permissions when macOS asks.
5. Click the sliders for your library or **Add live captions** for a separate caption window.
6. Press **⌥⌘G** again to stop. In Session mode, save the transcript before starting another session or quitting. Select encrypted history before recording to keep it across launches.

If you see no speech after starting, check System Settings → Privacy & Security → Screen & System Audio Recording, then restart Glance. Some protected content may be unavailable. If the shortcut is taken, use the menu bar control.

### Language packs

English, Simplified Chinese, Hindi, Spanish, Arabic and French are pinned first. The spoken language menu offers 94 TinyASR choices including dialects and script variants. **Auto · EN + HE** detects English and Hebrew after pauses. For other languages, choose the input explicitly. Type the first letters of a language in either menu to jump to it.

Choosing a spoken language downloads its speech pack and the shared voice detector. Only Auto downloads the language detector. Selecting a translation enables it and downloads the missing OPUS-MT packs. To use only captions, turn translation off. You can change translation targets while listening. Transcription continues while a missing pack downloads. Turn translation off to cancel the download. Stop before changing the spoken language. Glance remembers the translation setting for each input.

Some languages share a download. Spanish, Italian and Portuguese use the same speech pack. Translation choices depend on the input. Glance prefers direct models, and shows **Via English** when translation takes two steps. Translation quality varies, especially for low-resource languages, names, numbers and dates.

The first download contacts Hugging Face for the selected model files. Audio and captions are processed on your Mac. Optional Qwen runs locally. A Shortcut can share the selected text. You can cancel or retry a download in the menu. Completed packs stay in `~/Library/Application Support/Glance/Models`. To reclaim space, quit Glance and remove unneeded pack folders there. Reselecting the language downloads a missing pack again.

### Reading live captions

Live captions follow the newest partial or final result. Glance segments speech at punctuation, pauses and word boundaries. Standard captions allow two lines per language. Long phrases roll forward at your selected size. Short adjacent phrases can share context on one input when translation is off. The transcript keeps each finalized phrase. Translations can arrive later and stay with the matching source. Recognition can still revise words after you pause a video. Captions hide after 2.4 seconds without changed speech. Each input has its own activity clock. After 1.8 seconds without a signal, a late result can still finalize history but cannot open live captions. This detects digital silence. A microphone can still pick up ambient noise, and the system audio input includes alerts. Stopping resets the caption toggle. Explicit samples are marked Preview.

Hover over a standard caption to reveal the controls. The two **A** buttons adjust type from 12 to 24 points. The half-filled circle cycles through 94%, 70%, 40% and clear. The **Background** slider in the menu adjusts caption opacity from 0% to 100% while keeping the text visible. Below 50%, standard captions gain a black outline and shadow. Reduce Transparency keeps the background opaque. The **×** hides captions while listening continues. The **red square** or **⌥⌘G** stops listening. The caption closes immediately while the worker finishes any captured audio for the transcript.

To review, press pause on the strip, tap **⌥⌘B** or choose **Review captions** in settings. **Back** and **Next** step one phrase at a time while paused. You can also scroll in Floating mode. Press the live button or tap the shortcut again to jump to the newest phrase. Holding the shortcut pauses temporarily. The dashboard keeps following speech.

New words brighten over 80 ms. Enable **Reduce Motion** in macOS Accessibility settings for immediate full contrast. For the shortest start delay, select the spoken language directly. Auto listens to the start of each turn to identify its language.

### Placement

- **Notch** uses the spaces beside the MacBook camera and passes clicks through. The latest words continue to the right if space permits. A second row can show translation. Use the waveform menu to change opacity or hide captions. Displays without a cutout fall back to Bottom.
- **Top** and **Bottom** put a click-through panel on the selected screen.
- **Floating** lets you drag the panel by its background. The small handle marks the draggable placement.

### Privacy and limitations

Listening starts off. Glance keeps temporary audio buffers in memory and discards them as it processes them. By default it retains the transcript until you clear it, successfully start another session or quit. If startup fails or you cancel during **Starting…**, the previous transcript stays available. Encrypted history enables in-app search across sessions. Separate plain text files require manual Save or Auto-save TXT. Glance’s Copy buttons request a Mac-only clipboard to avoid Universal Clipboard sync. Local clipboard managers can still read copies. Save writes a file you select. The caption window can be visible during screen sharing.

This is an early version. Automatic language selection works best with distinct pauses. It can miss short turns, overlapping speakers and mid-sentence switches. Partial words and numbers may change. Translation waits for a repeated phrase or a final transcript, so it can lag behind the speaker. Expect errors with accents, jargon and names. If contributing, please use synthetic or consented samples without sensitive information.

## Build from source

Install Xcode Command Line Tools, [Blood 0.0.25](https://github.com/anomalyco/blood), a recent stable Rust toolchain with Cargo, CMake, Git and Python 3. The build expects Blood's standard binary installation with its license files. On this release we tested Rust 1.93.1.

```sh
git clone --branch feature/notch-recall https://github.com/wardosik/glance.git
cd glance
make test test-overlay test-workspace
make run
```

The first build downloads pinned engine sources and builds the native libraries. The app downloads and verifies models when needed. Subsequent builds reuse `.deps`. Run `make zip` to produce a locally signed archive. `make clean` removes build products. The smoke tests download their language packs into `build/test-models` and use the web demo and synthetic speech from macOS voices. The bilingual test runs if Carmit is installed.

## How it works

[Blood](src) owns recent phrase selection, expiry, cleanup request encoding, the session, draft stability, translation scheduling, event handling and transcript export. [AppKit](mac/Host.m) draws the overlay and [menu controls](mac/Controls.m). The [Core Audio tap or microphone input](mac/Audio.m) feeds a bounded ring buffer, then a worker resamples to mono at 16 kHz. [TinyASR and TinyLID](mac/Speech.m) handle streaming recognition and optional language detection. [SentencePiece and CTranslate2](mac/Translate.cc) run the selected OPUS-MT models on a separate queue.

The interactive [landing page](site) plays a nine-second [Spanish conversation](site/demo.mp3) synthesized with Kokoro. The Spanish captions and English translations are scripted for the demo. The Spanish smoke test also feeds this recording to the actual recognition and translation engines. Drag the waveform or use the arrow keys to revisit a phrase. The page never accesses your microphone or system audio.

Run `make test-workspace` for encrypted history, paging, summaries, live text and timeline tests. Run `make test-overlay` in a graphical macOS session for caption, hover and resize checks. Run `make test-echo` for a synthetic echo test and `make test-model` with Qwen installed. After building the English test pack, `bash tests/route.sh` uses an isolated AppKit test editor and synthetic speech to exercise the global shortcut and menu. Set ELECTRON to an Electron executable for the second editor. Quit Glance first and leave focus with the test windows. The driver requires Accessibility access. Run `make test-site` with uv and Chrome installed for the web demo.

## License

Glance is [MIT licensed](LICENSE). See [third-party licenses and model credits](THIRD_PARTY.md) for the bundled components.
