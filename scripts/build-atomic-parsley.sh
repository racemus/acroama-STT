#!/usr/bin/env bash
# Builds one self-contained AtomicParsley from a tag of wez/atomicparsley (see README.md).
# Usage: build-atomic-parsley.sh [--dry-run] <tag> <target> <out dir>
set -euo pipefail

# shellcheck source=lib/build.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/build.sh"
: "${arch:?}" "${out:?}"

fetch https://github.com/wez/atomicparsley

run cmake -S "$out/source" -B "$out/build" -DCMAKE_BUILD_TYPE=Release \
  "-DCMAKE_OSX_ARCHITECTURES=$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0
compile cmake --build "$out/build"

deliver "$out/build/AtomicParsley" AtomicParsley --version
report AtomicParsley
