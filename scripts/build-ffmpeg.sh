#!/usr/bin/env bash
# Builds self-contained ffmpeg and ffprobe under LGPL 2.1 from an FFmpeg tag (see README.md).
# Usage: build-ffmpeg.sh [--dry-run] <tag> <target> <out dir>
set -euo pipefail

# shellcheck source=lib/build.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/build.sh"
: "${arch:?}" "${out:?}" "${checks:?}"

fetch https://github.com/FFmpeg/FFmpeg

options=(--disable-autodetect --enable-zlib --enable-audiotoolbox --disable-network --disable-doc
  --disable-ffplay --disable-debug
  --extra-cflags=-mmacosx-version-min=11.0 --extra-ldflags=-mmacosx-version-min=11.0)
if [[ "$arch" == x86_64 ]]; then
  options+=(--enable-cross-compile --target-os=darwin --arch=x86_64 "--cc=clang -arch x86_64")
fi
# FFmpeg's configure writes into the folder it is started from.
run mkdir "$out/build"
start="$PWD"
run cd "$out/build"
run ../source/configure "${options[@]}"
run cd "$start"
compile make -C "$out/build"

deliver "$out/build/ffmpeg" ffmpeg -version
deliver "$out/build/ffprobe" ffprobe -version
run "$checks/check-ffmpeg.sh" "$out"
report ffmpeg
report ffprobe
