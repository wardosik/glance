#!/bin/bash
set -euo pipefail
mkdir -p .deps build
fetch() {
    local dir="$1" url="$2" sha="$3"
    if [ ! -d ".deps/$dir" ]; then
        curl -fsSL --retry 3 "$url" -o ".deps/$dir.tgz"
        echo "$sha  .deps/$dir.tgz" | shasum -a 256 -c -
        tar xzf ".deps/$dir.tgz" -C .deps
    fi
}
if [ "$1" = echo ]; then
    fetch speexdsp-1.2.1 https://downloads.xiph.org/releases/speex/speexdsp-1.2.1.tar.gz 8c777343e4a6399569c72abc38a95b24db56882c83dbdb6c6424a5f4aeb54d3d
    (cd .deps/speexdsp-1.2.1 && ./configure --disable-shared --disable-examples --disable-sse && make -C libspeexdsp -j2)
    cp .deps/speexdsp-1.2.1/libspeexdsp/.libs/libspeexdsp.a build/
else
    fetch llama.cpp-b6789 https://codeload.github.com/ggml-org/llama.cpp/tar.gz/refs/tags/b6789 a48aca14ba1d035e59dd9b1687033fd5292d2d46d31db056d29e3c826446dbe6
    cmake -S .deps/llama.cpp-b6789 -B .deps/local -DBUILD_SHARED_LIBS=OFF -DCMAKE_BUILD_TYPE=Release -DLLAMA_BUILD_COMMON=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_TOOLS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=OFF -DGGML_METAL=OFF -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF -DGGML_BLAS=OFF -DGGML_ACCELERATE=ON
    cmake --build .deps/local --target llama -j3
    libtool -static -o build/liblocal.a .deps/local/src/libllama.a .deps/local/ggml/src/libggml*.a
fi
