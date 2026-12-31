<p align="center"><img width="82" alt="Glance" src="site/glance.svg"></p>
<h1 align="center">Glance</h1>

<p align="center">A private, on-device conversation log for macOS.<br>Review topics, find the exact words and turn on live captions when you want them.</p>

Glance runs on Apple silicon Macs with macOS 15 or later. Build the [active branch](#build-from-source) for the dashboard and transcript workspace. The original upstream release and web demo predate these features. Language packs download on demand, then recognition and translation work offline.

## Workspace and notch

Save any open transcript and quit the previous copy before switching.

**Start and stop.** Click the waveform. The first row has **System**, **Microphone** and **Both**. Select either microphone option and allow the macOS prompt. During capture, select the new source and confirm **Stop & switch**. Dismiss the menu to cancel. Starting again is a separate step. If access was denied, choose **Open Microphone Settings** and enable Glance. Selecting an input never starts recording. Choose **System** to keep the microphone off. Press **⌥⌘G** to start and again to stop. Recording is off at launch. System audio includes notifications. In Both, **Reduce speaker echo** uses macOS voice processing on the microphone. The Mac stream still receives the separate system tap. Voice processing can affect playback volume and leave some echo. If a route fails or you use headphones, right-click the waveform and turn this setting off before starting the next session. The two recognition streams share model weights but have separate audio buffers and decoding state. Input labels identify the audio source, not a verified speaker. Both tracks use the same language selection. Use capture only where everyone has agreed.

**Quit immediately.** Click the menu bar waveform and choose the red **Quit** button, or right-click it and choose **Stop & Quit Glance**. The menu shows the listening state and selected source during capture. Quit disconnects the inputs, drops unfinished drafts and closes Glance. Session-only text disappears on exit. Already submitted encrypted history writes can finish. To keep reviewing the current session, use **Stop Listening** instead. Closing the caption window alone leaves listening on.

**Workspace.** Use **Open workspace** in the waveform menu or right-click the waveform for direct access. Resize the window by dragging an edge. Glance remembers its size. The sidebar includes **Dictionary**, **Cleanup model**, **Auto-save TXT** and **Activity**.

**Dashboard.** Click the chevron by the camera or choose **Notch controls** in the waveform’s right-click menu. The two live lines fit inside the menu bar. Both shows Mac and Mic separately. While listening, hover for four lines or click the text or lower arrow to pin eight. Scroll the lower area to review recent phrases. Unpin and move away to shrink. The top chevron or Escape dismisses the strip. Stop discards the strip’s text. Rolling mode omits finalized scrollback.

Drag the left grip to limit width. Double-click it to restore automatic sizing. With Accessibility access on the main notched screen, Glance measures top-level menu positions when the front app changes and uses the space before the camera. The right side is bounded by Glance’s own status item. Other menu icons stay in place. Missing measurements use a compact fallback that can still overlap a long menu.

**Captions.** The separate window starts off. Choose **Captions** on the dashboard or **Add live captions** in the menu to follow new speech. **Hide live captions** leaves transcription running. Use the slider icon in the menu bar popover to open language, placement, power, cleanup and history settings.

**Copy and save.** **Copy all** and **Save TXT** export the finalized lines still in the capture buffer, including matching translations. Both labels each source. For a shorter excerpt, right-click the waveform during capture and choose **Copy last**. This uses the insert duration and includes drafts. Both limits this action to your microphone.

**Auto-save TXT.** With Session history selected, choose a folder in Workspace once. Glance starts a new file on the first finalized line and appends timestamps, input labels and original text. This applies to future lines only. The setting persists across launches. Use **Manage** to turn it off. Switching history modes also disables it. TXT files are plain text and survive Clear, Delete history and later corrections. Choose a local folder outside of synced storage for privacy. Delete these files in Finder.

**History.** Choose a retention policy before starting. Finalized phrases appear automatically while the workspace is open.

| Mode | What stays available |
| --- | --- |
| Session (default) | Text stays in memory until Clear, the next successful session or quit. |
| Rolling | Retain only the selected insertion window in memory, clear on stop and omit these words from Workspace. |
| Encrypted | Keep finalized text and input labels in an encrypted local archive for 24 hours. The live buffer holds two minutes and clears on stop. Use Workspace for older chapters. |

**Highlights.** Open Workspace and choose Highlights. A new local day, a session, a three-minute pause or a manual bookmark starts a chapter. Within a chapter, the workspace looks for transition phrases and starts a new topic after 15 minutes of continuous conversation. Topic titles come from the opening words. Local rules pick up to four excerpts and suggest labels for questions, decisions and follow-ups. They can miss cues and misclassify speech. Select any point to inspect its source.

**Timeline and transcript.** Workspace opens on the transcript. Each sidebar chapter shows its local day, time range and two activity lanes. Click a mark to jump to a nearby phrase. Purple marks represent the Mac and mint marks represent the mic. The marks show phrase times, independent of volume. During capture, unfinished words appear separately below the transcript and stay out of history. A source change, chapter boundary or a detected quiet interval of about 1.6 seconds starts a new heading. Background sound and decoder timing can affect these estimates. Each underlying phrase remains individually editable and TXT files retain their original timestamps.

Search for words or a local time such as `14:30`. Filter by input or choose the last one, three or 24 hours. Select **All** in Transcript for a chronological log across the matching topics. Select text before using any handoff in this view. The **Latest** button clears filters and returns to the newest line. Timestamps mark recognition commits and can lag speech. Input labels distinguish the microphone from computer playback. Multiple people on one input share a label.

**Dictionary.** Open Dictionary from the waveform menu or the workspace. Enter a preferred spelling and optionally what Glance usually hears. These rules replace whole words or phrases in future drafts and finalized text. They do not retrain the speech recognizer. Select text within one Transcript line and click **Correct…** to edit the workspace entry. The original capture buffer used for Copy, Save and insertion stays unchanged. Check **Remember** to save a correction for next time.

Turn on **Suggest repeated terms and learn from edits** to preselect Remember and suggest words heard on at least three different finalized lines. The app counts up to 384 distinct words in memory per session, skips Rolling mode and clears counts when stopped. Approve the spelling before saving. Dictionary entries stay in the local Keychain until removed from Dictionary, independently of transcript deletion. The limit is 64 entries or 3,800 encoded bytes.

**Ask or hand off.** Choose a chapter and optionally select a smaller excerpt. Enter a question or leave it empty for decisions and next steps. Copy brief puts a timestamped prompt on the clipboard. Run shortcut previews the exact input before passing it to a trusted Apple Shortcut by name through standard input. The shortcut may share data or perform actions. Nothing runs automatically. No inbound server or MCP listener is needed. Ask Ollama requests confirmation before sending the excerpt and question to the chosen model. Verify any answer against the source.

**Privacy.** The live Activity panel shows the last 12 event descriptions since launch, held in memory. Glance does not save audio files. With encrypted history enabled, Apple Security seals each entry using ECIES with AES-GCM and a private key stored in the login Keychain. The SQLite file in `~/Library/Application Support/Glance/History` contains plaintext timestamps and encrypted payloads. File sizes and timing are visible. Expired entries are pruned at launch, on archive reads and periodically while running. Changing modes leaves existing entries until expiry or Delete history. Delete history removes workspace rows. Clear removes the live transcript. Neither retracts clipboard content, text already pasted, server requests, backups or saved files. If the key becomes unavailable the app cannot recover existing entries. Screen sharing can reveal the dashboard, workspace and captions.

## Recall speech at the cursor

- In the waveform menu, change **Insert last** at any time while listening. Click the shortcut to record a new combination with Command, Option or Control, optionally Shift, or a function key from F1 to F20. Escape cancels. Busy indicates that registration failed. Choose a free shortcut.
- While listening press **⌥⇧V** by default to insert the last 30 seconds, one minute or two minutes at the cursor. In dual mode this shortcut selects only microphone text. It includes the latest draft and uses approximate phrase boundaries. It replaces selected text without pressing Return.
- Allow Glance in **Privacy & Security → Accessibility** for direct insertion. Glance checks the front app, editor and selection again after cleanup. Native fields use Accessibility text replacement. Chromium and Electron editors can take a few seconds to expose their accessibility tree. Glance sends a single Unicode key event pair to the target process in compatible editors, with control characters replaced by spaces. A sent event does not prove that the editor accepted it. If the field is unavailable, Glance offers a temporary Copy button. It never presses Return.
- **Cleanup model** starts on Verbatim. Light runs on device without any model. It tidies spacing and punctuation, with limited capitalization and contraction fixes for English. It does not alter saved text.
- With [Ollama](https://ollama.com) installed, choose **Get Qwen 0.5B** in Cleanup model to start Ollama if needed and request [Qwen2.5 0.5B](https://ollama.com/library/qwen2.5:0.5b) (398 MB). The choice applies for this launch. The download request includes the model name. Use **Find Ollama models** to select an installed model. Glance filters models marked remote or cloud. The shortcut sends only recent text to `127.0.0.1:11434` and requests immediate unload. Your server controls retention and network access. If focus changes during inference, Glance offers to copy the result.

**Recognition** uses full TinyASR decoding for all modes. Adaptive uses one thread per recognizer, increasing to three for dual input on AC power outside Low Power Mode. Fast and Battery override this choice. Restart listening after switching power sources. See [measured resource use](PERFORMANCE.md).

## Quick start

1. Build the branch below and open Glance. The app uses a local signature and has no Apple notarization.
2. Click the waveform in the menu bar. Choose **Preview** to see a sample without starting audio capture.
3. Click the sliders to set **Spoken language** and optionally **Translate to**. Choose the input and retention mode before starting.
4. Press **⌥⌘G** or choose **Start listening**. Allow the required audio permissions when macOS asks.
5. Open **Workspace** to review the conversation or **Add live captions** to see speech in a separate window.
6. Press **⌥⌘G** again to stop. With full history enabled, copy or save the transcript as UTF-8 text before starting the next session. **Copied** confirms that the clipboard was updated. Choose **Clear**, then **Clear?** to remove the transcript from memory. Choose **Quit** to exit.

If you see no speech after starting, check System Settings → Privacy & Security → Screen & System Audio Recording, then restart Glance. Some protected content may be unavailable. If the shortcut is taken, use the menu bar control.

### Language packs

English, Simplified Chinese, Hindi, Spanish, Arabic and French are pinned first. The spoken language menu offers 94 TinyASR choices including dialects and script variants. **Auto · EN + HE** detects English and Hebrew after pauses. For other languages, choose the input explicitly. Type the first letters of a language in either menu to jump to it.

Choosing a spoken language downloads its speech pack and the shared voice detector. Only Auto downloads the language detector. Selecting a translation enables it and downloads the missing OPUS-MT packs. To use only captions, turn translation off. You can change translation targets while listening. Transcription continues while a missing pack downloads. Turn translation off to cancel the download. Stop before changing the spoken language. Glance remembers the translation setting for each input.

Some languages share a download. Spanish, Italian and Portuguese use the same speech pack. Translation choices depend on the input. Glance prefers direct models, and shows **Via English** when translation takes two steps. Translation quality varies, especially for low-resource languages, names, numbers and dates.

The first download contacts Hugging Face for the selected model files. Audio and captions are processed on your Mac. Optional AI and Shortcut handoffs share text as described above. You can cancel or retry a download in the menu. Completed packs stay in `~/Library/Application Support/Glance/Models`. To reclaim space, quit Glance and remove unneeded pack folders there. Reselecting the language downloads a missing pack again.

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

Run `make test-workspace` for ephemeral-key archive, expiry, filtering, and chapter tests. Run `make test-overlay` in a graphical macOS session to check caption placement offscreen and render example panels into `build/`. Run `make test-site` with uv and Chrome installed to exercise the local demo, keyboard navigation, motion preferences and responsive layouts.

## License

Glance is [MIT licensed](LICENSE). See [third-party licenses and model credits](THIRD_PARTY.md) for the bundled components.
