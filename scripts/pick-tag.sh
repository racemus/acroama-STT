#!/usr/bin/env bash
# Prints the newest release tag among the tags on standard input, bare or as `git ls-remote` prints them.
# Usage: pick-tag.sh <ffmpeg|atomic-parsley>
set -euo pipefail

export LC_ALL=C
case "${1:-}" in
  ffmpeg) form='^n[0-9]+(\.[0-9]+)+$' ;;
  atomic-parsley) form='^[0-9]{8}\.[0-9]{6}\.[0-9a-f]+$' ;;
  *)
    echo "usage: pick-tag.sh <ffmpeg|atomic-parsley>" >&2
    exit 2
    ;;
esac

newest="$(sed 's|^.*refs/tags/||' | { grep -E "$form" || true; } | sort -V | tail -n 1)"
if [[ -z "$newest" ]]; then
  echo "pick-tag.sh: no release tag of $1 among the tags given" >&2
  exit 1
fi
printf '%s\n' "$newest"
