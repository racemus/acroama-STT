#!/usr/bin/env bash
# Fails unless a built program is for one processor, self-contained, signed and starts.
# Usage: check-program.sh <program> <arm64|x86_64> <argument the app starts it with>
set -euo pipefail

if [[ $# -ne 3 || -z "$1" || ("$2" != arm64 && "$2" != x86_64) ]]; then
  echo "usage: check-program.sh <program> <arm64|x86_64> <argument>" >&2
  exit 2
fi
program="$1"
arch="$2"
argument="$3"

fail() {
  echo "check-program.sh: $program: $*" >&2
  exit 1
}

# Without a slash the shell would start a program of that name from PATH instead.
[[ "$program" == */* ]] || program="./$program"

archs="$(lipo -archs "$program")" || fail "lipo cannot read it"
archs="${archs% }"
[[ "$archs" == "$arch" ]] || fail "lipo -archs printed '$archs', expected '$arch'"

libraries="$(otool -L "$program" | tail -n +2 | awk '{print $1}')" || fail "otool cannot read it"
foreign="$(grep -v -e '^/usr/lib/' -e '^/System/' <<<"$libraries" || true)"
[[ -z "$foreign" ]] || fail "links libraries outside /usr/lib and /System: $foreign"

codesign --verify "$program" || fail "codesign --verify did not pass"

start=("$program" "$argument")
if [[ "$arch" == x86_64 ]]; then
  start=(arch -x86_64 "${start[@]}")
fi
output="$("${start[@]}" 2>&1 </dev/null)" || fail "'${start[*]}' did not exit 0: $output"
