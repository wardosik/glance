# Third-party software and models

The MIT license in this repository covers Glance. Each bundled component keeps its own license. The app packages the notices in Contents/Resources/Licenses.

- [Blood](https://github.com/anomalyco/blood), MIT. The runtime includes third-party and Unicode notices.
- [TinyASR and TinyLID](https://github.com/dkaraush/tinyasr) by Telegram, Apache 2.0. [Model card and attribution](https://huggingface.co/TelegramMessenger/TinyASR) including YODAS v3 (ESPnet, CC BY 3.0). Glance downloads the selected TinyASR packs from the pinned TelegramMessenger snapshot. The voice activity detector is [Silero VAD](https://github.com/snakers4/silero-vad), MIT.
- [Helsinki-NLP OPUS-MT](https://github.com/Helsinki-NLP/Opus-MT). Language packs use the [manancode CTranslate2 conversions](https://huggingface.co/manancode) and SentencePiece files, including [multilingual to English](https://huggingface.co/Helsinki-NLP/opus-mt-mul-en) and [English to multilingual](https://huggingface.co/Helsinki-NLP/opus-mt-en-mul). English to Korean uses the [ooeoeo conversion](https://huggingface.co/ooeoeo/opus-mt-tc-big-en-ko-ct2-float16) of [OPUS-MT TC-Big](https://huggingface.co/Helsinki-NLP/opus-mt-tc-big-en-ko). Each model retains its upstream license and attribution.
- [CTranslate2](https://github.com/OpenNMT/CTranslate2), MIT. Its dependencies include [ruy](https://github.com/google/ruy), cpuinfo, clog, spdlog, fmt, [BS::thread_pool](https://github.com/bshoshany/thread-pool) (Copyright 2021–2026 Barak Shoshany, MIT), JSON for Modern C++ (Copyright 2013–2022 Niels Lohmann, MIT), half and neon_mathfun.
- [SentencePiece](https://github.com/google/sentencepiece), Apache 2.0, with Abseil, protobuf-lite, Darts and esaxx.

- [SpeexDSP 1.2.1](https://www.speex.org/), Xiph.org, BSD license. The app links the echo canceller statically.
- [llama.cpp b6789](https://github.com/ggml-org/llama.cpp/tree/b6789), MIT. The bundled GlancePolish helper uses its CPU inference library.
- [Qwen2.5 0.5B Instruct GGUF](https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF), Apache 2.0. The optional Q4_0 weights download separately.

The build downloads unmodified snapshots pinned in scripts/deps.sh, scripts/local.sh and scripts/models.py. Checksums refer to the uncompressed resources. The app downloads additional packs using the pinned revisions in assets/languages.json. The original model weights are not stored in the Git repository.

## Optional English recognition

[whisper.blood](https://github.com/Heman10x-NGU/whisper.blood/tree/9d2bb14a1a004902de43393d4eced2e2a5d3d0c3) is MIT licensed. The packaged helper adds bounded standard input and single-chunk processing for microphone or system audio. See whisper.blood.txt and whisper.blood-notices.md in Resources/Licenses. English Small weights are a separate opt-in download from ggerganov/whisper.cpp (OpenAI Whisper, MIT). No ACFT weights are included.
