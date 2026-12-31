<p align="center"><img width="82" alt="Glance" src="site/glance.svg"></p>
<h1 align="center">Glance</h1>

<p align="center">Live multilingual captions for system audio or your microphone.<br>Choose a spoken language and an optional translation. Both run on device.</p>

<p align="center"><a href="https://github.com/nirtamir2/glance/releases/latest/download/Glance.zip">Download for Mac</a> · <a href="https://glance-captions.vercel.app/#preview">Play the demo</a> · <a href="#build-from-source">Build from source</a> · <a href="https://github.com/nirtamir2/glance/issues">Report an issue</a></p>

![Glance web demo showing Spanish captions and an English translation below a MacBook notch](site/social.png)

Glance runs in the menu bar on Apple silicon Macs with macOS 15 or later. The current source build downloads language packs as you choose them. Once downloaded, captions and translation run offline. No account or API key is required. The v0.4 release download still has the original English and Hebrew models. Build from source below for the new language choices.

## Recall speech at the cursor

This branch adds recent speech insertion, microphone input and optional local cleanup. The upstream release linked above predates these changes. To build this branch, use the commands below.

1. Choose **Audio input** while stopped. **System audio** captures other apps, including notifications. Choose **Microphone** for what you say. Glance uses one input at a time. Start captions with **⌥⌘G**.
2. Put the cursor in an editable field. Press **⌥⇧V** (Option–Shift–V) while listening to insert the last 30 seconds, one minute or two minutes. The newest draft is included even if you paused reading. A phrase counts from its last recognition update, so the cutoff is approximate. This replaces selected text and never presses Return.
3. Direct insertion requires macOS **Privacy & Security → Accessibility**. If the field does not support direct insertion, choose **Copy** in the dialog. Hover over the live notch for a one-click copy of the original words without cleanup.

**Keep only this window** expires old phrases about once per second and clears the transcript on stop. Enable it before starting. By default the full session stays available to save. The window does not erase text already inserted, copied, saved or sent to another process.

**Recognition** defaults to TinyASR Eco, which uses one inference thread and less frequent draft updates. Fast drafts uses three threads. These modes share weights. Drafts, segmentation and final wording may differ. Translation uses OPUS-MT and releases cached engines after pending translations finish when you stop or turn translation off.

**Cleanup model** defaults to verbatim on every launch. To opt in, start a trusted local [Ollama](https://ollama.com) server with a language model installed, choose **Find Ollama models…**, then select a model. Glance requests the model list at `127.0.0.1:11434` and filters out entries marked as remote or cloud. Only the insert shortcut sends recent text to that server, for punctuation and spelling cleanup. Glance requests immediate unload after inference. The server controls its own retention and network access. Check the result before sending it. If the field or selection changes during generation, Glance offers to copy instead.

## Quick start

1. Download and unzip **Glance.zip**, then move Glance to Applications. This early release is signed locally and has no Apple notarization. macOS may block a downloaded copy. You can also build from source below.
2. Open Glance and click the captions bubble in the menu bar. Choose **Preview** to watch a sample sentence stream into your chosen layout without starting audio capture.
3. Choose **Spoken language** and, if needed, a **Translate to** language. For example, choose **Spanish** and turn on **English**. Wait for **Start captions**. You can change the spoken language while stopped.
4. Press **⌥⌘G** or choose **Start captions**. Allow system audio capture when macOS asks. Play a conversation, video or podcast. Glance listens to all apps, including notifications. Microphone mode separately requests Microphone permission when selected and started.
5. Scroll up over the **Notch** to read an earlier phrase while Glance keeps listening. Scroll down to step forward or click **Live** to catch up. In any layout, tap **⌥⌘B** or choose **Pause reading**, then use the menu arrows to step through phrases. Tap **⌥⌘B** again to return to live captions. Hold the shortcut for a quick pause and release to resume.
6. Press **⌥⌘G** again to stop. With full history enabled, copy or save the transcript as UTF-8 text before starting the next session. **Copied** confirms that the clipboard was updated. Choose **Clear**, then **Clear?** to remove the transcript from memory. Quit with the power button.

If you see no captions, check System Settings → Privacy & Security → Screen & System Audio Recording, then restart Glance. Some protected content may be unavailable. If the shortcut is taken, use the menu bar control.

### Language packs

The spoken language menu offers 94 TinyASR choices including dialects and script variants. **Auto · EN + HE** detects English and Hebrew after pauses. For other languages, choose the input explicitly. Type the first letters of a language in either menu to jump to it.

Choosing a spoken language downloads its speech pack and the shared voice detector. Only Auto downloads the language detector. Selecting a translation enables it and downloads the missing OPUS-MT packs. To use only captions, turn translation off. Stop listening before changing the pair. Glance remembers the translation setting for each input.

Some languages share a download. Spanish, Italian and Portuguese use the same speech pack. Translation choices depend on the input. Glance prefers direct models, and shows **Via English** when translation takes two steps. Translation quality varies, especially for low-resource languages, names, numbers and dates.

The first download contacts Hugging Face for the selected model files. Audio and captions are processed on your Mac. Optional cleanup sends selected text to your Ollama server as described above. You can cancel or retry a download in the menu. Completed packs stay in `~/Library/Application Support/Glance/Models`. To reclaim space, quit Glance and remove unneeded pack folders there. Reselecting the language downloads a missing pack again.

### Reading live captions

Glance splits speech at punctuation, pauses and word boundaries. The panel reserves two lines per language. Each caption gets 1.5 to 3.5 seconds of reading time when another is waiting. A translation gets its reading time when it appears on screen.

During continuous speech, Glance aims to show the next waiting phrase within two seconds of recognizing it. If the queue falls behind, two short, finalized phrases can share one caption when both translations are ready. They stay separate in the transcript and scroll history. Reading time takes priority, so very fast speech can still build up a delay.

Each trackpad gesture or wheel tick moves one phrase. The time on the left shows how long ago Glance recognized the phrase. Keep the pointer over the notch to keep reading. After two seconds outside the notch, Glance returns to the latest words if speech continued, or hides the panel until someone speaks again. Moving the pointer back cancels the countdown. **Pause reading** and **⌥⌘B** let you stay paused even with the pointer elsewhere. Click **Live** to catch up immediately.

New words brighten over 120 ms. Corrections stay at full contrast. Enable **Reduce Motion** in macOS Accessibility settings to see each update at full contrast immediately.

### Placement

- **Notch** extends the camera housing into one black panel. While captions are on screen, hold **⌥ Option** to pass clicks and scrolling through to the app underneath. Hold it over the top edge to reveal menu items behind the notch. On a display without a camera cutout the panel sits below the menu bar.
- **Top** and **Bottom** put a click-through panel on the selected screen.
- **Floating** lets you drag the panel by its background. The small handle marks the draggable placement.

### Privacy and limitations

Listening starts off. Glance keeps temporary audio buffers in memory and discards them as it processes them. By default it retains the transcript until you clear it, successfully start another session or quit. If startup fails or you cancel during **Starting…**, the previous transcript stays available. Only your preferences persist automatically. Copy sends text to the system clipboard and Save writes a file you select. The caption window can be visible during screen sharing.

This is an early version. Automatic language selection works best with distinct pauses. It can miss short turns, overlapping speakers and mid-sentence switches. Partial words and numbers may change. Translation waits for a repeated phrase or a final transcript, so it can lag behind the speaker. Expect errors with accents, jargon and names. If contributing, please use synthetic or consented samples without sensitive information.

## Build from source

Install Xcode Command Line Tools, [Blood 0.0.25](https://github.com/anomalyco/blood), a recent stable Rust toolchain with Cargo, CMake, Git and Python 3. The build expects Blood's standard binary installation with its license files. On this release we tested Rust 1.93.1.

```sh
git clone --branch feature/notch-recall https://github.com/wardosik/glance.git
cd glance
make test
make run
```

The first build downloads pinned engine sources and builds the native libraries. The app downloads and verifies models when needed. Subsequent builds reuse `.deps`. Run `make zip` to produce a locally signed archive. `make clean` removes build products. The smoke tests download their language packs into `build/test-models` and use the web demo and synthetic speech from macOS voices. The bilingual test runs if Carmit is installed.

## How it works

[Blood](src) owns recent phrase selection, expiry, cleanup request encoding, the session, draft stability, translation scheduling, event handling and transcript export. [AppKit](mac/Host.m) draws the overlay and [menu controls](mac/Controls.m). The [Core Audio tap or microphone input](mac/Audio.m) feeds a bounded ring buffer, then a worker resamples to mono at 16 kHz. [TinyASR and TinyLID](mac/Speech.m) handle streaming recognition and optional language detection. [SentencePiece and CTranslate2](mac/Translate.cc) run the selected OPUS-MT models on a separate queue.

The interactive [landing page](site) plays a nine-second [Spanish conversation](site/demo.mp3) synthesized with Kokoro. The Spanish captions and English translations are scripted for the demo. The Spanish smoke test also feeds this recording to the actual recognition and translation engines. Drag the waveform or use the arrow keys to revisit a phrase. The page never accesses your microphone or system audio.

Run `make test-overlay` in a graphical macOS session to check caption placement and render example panels into `build/`. Run `make test-site` with uv and Chrome installed to exercise the local demo, keyboard navigation, motion preferences and responsive layouts.

## License

Glance is [MIT licensed](LICENSE). See [third-party licenses and model credits](THIRD_PARTY.md) for the bundled components.
