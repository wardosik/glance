#!/bin/bash
set -euo pipefail
mkdir -p .deps
checkout() {
  local path=.deps/$1 url=https://github.com/$2.git rev=$3
  if [[ ! -d "$path/.git" ]]; then
    git init -q "$path"
    git -C "$path" remote add origin "$url"
    git -C "$path" config remote.origin.promisor true
    git -C "$path" config remote.origin.partialclonefilter blob:none
    if [[ "$1" == tinyasr ]]; then git -C "$path" sparse-checkout set --cone src include; fi
  fi
  if [[ $(git -C "$path" rev-parse HEAD 2>/dev/null || true) != "$rev" ]]; then
    git -C "$path" fetch --depth 1 --filter=blob:none origin "$rev"
    git -C "$path" checkout -q --detach FETCH_HEAD
  fi
  test "$(git -C "$path" rev-parse HEAD)" = "$rev"
}
checkout tinyasr dkaraush/tinyasr c2e03f26442ab2e4b9e14c3919a85eede2f86d84
checkout ct2 OpenNMT/CTranslate2 9682411cc1fe1251617838ea02e70fa91112159b
checkout sp google/sentencepiece 31646a467d2051eb904e0b45de3a73e91fe1c1e3
# Retry a blank first decode sooner without changing full beam width or
# the normal cadence once words arrive. Verify against the pinned source.
if ! git -C .deps/tinyasr apply --reverse --check ../../scripts/first-draft.patch 2>/dev/null; then
  git -C .deps/tinyasr apply ../../scripts/first-draft.patch
fi
(cd .deps/tinyasr && cargo build --offline --release --features c-api)
bash scripts/native.sh
