#!/bin/bash
# Build the pinned English-only helper in its own Blood workspace.
set -euo pipefail
rev=9d2bb14a1a004902de43393d4eced2e2a5d3d0c3
archive=".deps/whisper-$rev.tar.gz"
mkdir -p .deps build
if [[ ! -f "$archive" ]]; then
    curl -fsSL --retry 3 "https://codeload.github.com/Heman10x-NGU/whisper.blood/tar.gz/$rev" -o "$archive.part"
    mv "$archive.part" "$archive"
fi
echo "f356a4b280cb388027f7c7f167f5c33ed00ef0594273520c749e91fb53251bc1  $archive" | shasum -a 256 -c -
dir=.deps/whisper
mkdir -p "$dir"
tar -xzf "$archive" -C "$dir" --strip-components=1
# Only one concurrent chunk to bound the Metal cache. Pipe PCM from the app,
# never a file path. Keep the upstream CLI for reproducible smoke tests.
python3 - "$dir" <<'PY'
from pathlib import Path
import sys
src=Path(sys.argv[1])/'src'
p=src/'metal_bridge.m'
code=p.read_text()
anchor='        int fd = open(p, O_RDONLY | O_CLOEXEC);'
assert code.count(anchor)==1
p.write_text(code.replace(anchor,'''        if (!strcmp(p, "-")) {
            // Input is a canonical RIFF header plus at most two minutes of PCM16.
            uint32_t header[2];
            if (fread(header,1,8,stdin)!=8 || header[0]!=0x46464952 ||
                header[1]<36 || header[1]>36+120*32000) return wb_fail("invalid audio size");
            size_t length=8+header[1];
            id<MTLBuffer> audio=[WB_OBJ(id<MTLDevice>,dev) newBufferWithLength:length options:MTLResourceStorageModeShared];
            if (!audio) return wb_fail("cannot allocate audio buffer");
            memcpy(audio.contents,header,8);
            if (fread((uint8_t *)audio.contents+8,1,length-8,stdin)!=length-8) return wb_fail("incomplete audio");
            *out_file_len=length;
            *out_buf=(uint64_t)(__bridge_retained void *)audio;
            return 0;
        }
'''+anchor))
p=src/'main.blood'
code=p.read_text()
anchor='let en = Encoder.open(g, m, l, if batch == 0 { 1u32 } else { batch })?'
assert code.count(anchor)==1
p.write_text(code.replace(anchor,anchor.replace('batch == 0','batch == 0 || args[2] == "-"')))
PY
target="$PWD/$1"
mkdir -p "$(dirname "$target")"
(cd "$dir" && BLOOD_TOOLCHAIN=local blood build wb.main --release -o "$target")
strip -x "$target"
codesign --force --sign - --timestamp=none "$target"
