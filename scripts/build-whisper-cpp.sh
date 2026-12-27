#!/usr/bin/env bash
# Builds one self-contained whisper-cli from a whisper.cpp tag (see README.md).
# Usage: build-whisper-cpp.sh [--dry-run] <tag> <target> <out dir>
set -euo pipefail

# shellcheck source=lib/build.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/build.sh"
: "${arch:?}" "${out:?}"

fetch https://github.com/ggml-org/whisper.cpp

options=(-DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0
  -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_EXAMPLES=ON "-DCMAKE_OSX_ARCHITECTURES=$arch")
if [[ "$arch" == arm64 ]]; then
  options+=(-DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON)
else
  # The instructions are named because the machine that builds is not the one that runs the program.
  options+=(-DGGML_METAL=OFF -DGGML_NATIVE=OFF -DGGML_AVX=ON -DGGML_AVX2=ON -DGGML_FMA=ON
    -DGGML_F16C=ON -DGGML_BMI2=ON)
fi
run cmake -S "$out/source" -B "$out/build" "${options[@]}"
compile cmake --build "$out/build" --target whisper-cli

deliver "$out/build/bin/whisper-cli" whisper-cli --help
report whisper-cli
