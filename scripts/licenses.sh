#!/bin/bash
set -eu
dest=build/Glance.app/Contents/Resources/Licenses
mkdir -p "$dest"
cp LICENSE THIRD_PARTY.md assets/Silero-LICENSE.txt "$dest"
blood_dir=$(dirname "$(command -v blood)")/..
for file in LICENSE UNICODE-LICENSE.txt THIRD-PARTY-NOTICES.md; do
    cp "$blood_dir/$file" "$dest/Blood-$file"
done
cp .deps/speexdsp-1.2.1/COPYING "$dest/SpeexDSP.txt"
cp .deps/llama.cpp-b6789/LICENSE "$dest/llama.cpp.txt"
cp .deps/whisper/LICENSE "$dest/whisper.blood.txt"
cp .deps/whisper/THIRD_PARTY.md "$dest/whisper.blood-notices.md"
cd .deps
{
for lib in tinyasr ct2 sp ct2/third_party/{spdlog,ruy,ruy/third_party/cpuinfo,ruy/third_party/cpuinfo/deps/clog} sp/third_party/{absl,darts_clone,esaxx,protobuf-lite}; do
  printf '\n\n=== %s ===\n' "$lib"
  cat "$lib/LICENSE"
done
cat ct2/third_party/spdlog/include/spdlog/fmt/bundled/fmt.license.rst
head -n 19 ct2/include/half_float/half.hpp
head -n 26 ct2/third_party/neon_mathfun.h
} > "../$dest/Native.txt"
