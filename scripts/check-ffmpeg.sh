#!/usr/bin/env bash
# Tries what the app asks of ffmpeg on fixtures/ and prints `ok <check>` or `failed <check>: <why>` for each.
# Usage: check-ffmpeg.sh <folder with ffmpeg and ffprobe>
set -euo pipefail

if [[ $# -ne 1 || -z "$1" ]]; then
  echo "usage: check-ffmpeg.sh <folder with ffmpeg and ffprobe>" >&2
  exit 2
fi
ffmpeg="${1%/}/ffmpeg"
ffprobe="${1%/}/ffprobe"
fixtures="$(cd "$(dirname "${BASH_SOURCE[0]}")/../fixtures" && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/check-ffmpeg.XXXXXX")"
trap 'rm -rf "$work"' EXIT

# Every tone of fixtures/ is this long, decoded with Homebrew's ffmpeg 9.1.
length_ms=3000
failed=0
why=""

# check <name> <function> [argument]: `set -e` is off inside the function, so each step there ends with `|| return 1`.
check() {
  local name="$1"
  shift
  why=""
  if "$@"; then
    echo "ok $name"
  else
    echo "failed $name: ${why:-no reason given}"
    failed=1
  fi
}

# tool <output file> <program> <arguments>: a failure leaves what the program said in `why`.
tool() {
  local output="$1" code=0
  shift
  "$@" >"$output" 2>"$work/stderr" </dev/null || code=$?
  [[ $code -eq 0 ]] && return 0
  why="$(grep -v '^[[:space:]]*$' "$work/stderr" | sed -n '1,3p;$p' | tr '\n' ' ' || true)"
  why="${1##*/} exited with $code${why:+: $why}"
  return 1
}

# expect <what> <found> <expected>
expect() {
  [[ "$2" == "$3" ]] && return 0
  why="$1 is '${2//$'\n'/, }', expected '${3//$'\n'/, }'"
  return 1
}

read_file() {
  local file="$fixtures/$1" found rate bytes difference
  tool "$work/probe.json" "$ffprobe" -v error -of json -show_format -show_streams "$file" || return 1
  found="$(python3 -c '
import json, sys
streams = [s for s in json.load(sys.stdin)["streams"] if s["codec_type"] == "audio"]
print(len(streams), *(int(s["sample_rate"]) for s in streams))
' <"$work/probe.json" 2>/dev/null)" || {
    why="ffprobe gave no JSON with the streams"
    return 1
  }
  rate="${found#* }"
  expect "the number of audio streams" "${found%% *}" 1 || return 1

  tool "$work/audio.raw" "$ffmpeg" -hide_banner -v error -nostdin -i "$file" -map 0:a:0 -ac 1 -ar "$rate" \
    -f s16le -c:a pcm_s16le pipe:1 || return 1
  bytes="$(wc -c <"$work/audio.raw")"
  # Two bytes a sample; the difference is in thousandths of a sample, so nothing is rounded.
  difference=$((bytes / 2 * 1000 - length_ms * rate))
  if ((${difference#-} > rate)); then
    why="decoded to $((bytes / 2)) samples at $rate Hz, expected $length_ms ms"
    return 1
  fi
}

cover() {
  tool /dev/null "$ffmpeg" -hide_banner -v error -nostdin -y -i "$fixtures/cover.webp" -frames:v 1 \
    "$work/cover.png" || return 1
  tool "$work/size" "$ffprobe" -v error -select_streams v:0 -show_entries stream=codec_name,width,height \
    -of csv=p=0 "$work/cover.png" || return 1
  expect "the converted cover" "$(<"$work/size")" "png,64,48"
}

# book <file> <sample format> <what ffprobe is asked of the audio> <what it says> <encoder arguments>
book() {
  local file="$work/$1" format="aformat=sample_fmts=$2:channel_layouts=stereo" asked="$3" expected="$4"
  shift 4
  printf '%s\n' ';FFMETADATA1' 'title=Tone' \
    '[CHAPTER]' 'TIMEBASE=1/1000' 'START=0' 'END=3000' 'title=One' \
    '[CHAPTER]' 'TIMEBASE=1/1000' 'START=3000' 'END=6000' 'title=Two' >"$work/meta.txt"
  tool /dev/null "$ffmpeg" -hide_banner -v error -nostdin -y \
    -i "$fixtures/tone.mp3" -i "$fixtures/tone.opus" -f ffmetadata -i "$work/meta.txt" \
    -filter_complex "[0:a:0]aresample=48000,${format}[a0];[1:a:0]${format}[a1];[a0][a1]concat=n=2:v=0:a=1[out]" \
    -map "[out]" -map_metadata 2 -map_chapters 2 "$@" -f ipod "$file" || return 1
  tool "$work/codec" "$ffprobe" -v error -select_streams a:0 \
    -show_entries "stream=$asked" -of csv=p=0 "$file" || return 1
  expect "the audio of the book" "$(<"$work/codec")" "$expected" || return 1
  tool "$work/chapters" "$ffprobe" -v error -show_entries chapter_tags=title -of csv=p=0 "$file" || return 1
  expect "the list of chapters" "$(<"$work/chapters")" $'One\nTwo'
}

pauses() {
  local found
  tool /dev/null "$ffmpeg" -hide_banner -nostats -nostdin -i "$fixtures/tone.wav" -map 0:a:0 \
    -af silencedetect=noise=-35dB:d=0.8 -f null - || return 1
  found="$(sed -nE 's/^.*silence_(start|end): ([0-9.]+).*$/\2/p' "$work/stderr" | awk '{printf "%.1f ", $1}')"
  expect "the start and the end of the pauses" "${found% }" "1.0 2.0"
}

for tone in tone.mp3 tone.m4a tone.flac tone.wav tone.ogg tone.opus; do
  check "read $tone" read_file "$tone"
done
check cover cover
check join book join.m4b s32p codec_name,bits_per_raw_sample alac,24 -c:a alac -bits_per_raw_sample 24
check aac book aac.m4b s16 codec_name aac -c:a aac_at -aac_at_mode vbr -q:a 2
check pauses pauses
exit "$failed"
