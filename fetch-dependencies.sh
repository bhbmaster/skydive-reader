#!/bin/bash
# Source builds only. The downloadable .app contains everything it needs.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/downloads Vendor
base="https://github.com/k2-fsa/sherpa-onnx/releases/download"
fetch_archive() {
  local tag="$1" name="$2" digest="$3" archive=".build/downloads/$2.tar.bz2"
  if [[ ! -f "$archive" ]]; then
    curl -fL --retry 3 "$base/$tag/$name.tar.bz2" -o "$archive.part"
    mv "$archive.part" "$archive"
  fi
  echo "$digest  $archive" | shasum -a 256 -c -
  tar -xjf "$archive" -C Vendor
}
fetch_archive v1.13.8 sherpa-onnx-v1.13.8-osx-arm64-shared-lib ae77050cdae565496059d96f5ab33d77b397a0864282a4e4a26e3b3b3effb948
fetch_archive tts-models kokoro-int8-multi-lang-v1_0 72c347230107ef8a31098ec4d468a605244beef5f1ed00db97efa13518800653
