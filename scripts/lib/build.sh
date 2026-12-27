# shellcheck shell=bash
# The part the three build-<module>.sh scripts share; each sources it with its own arguments:
# [--dry-run] <tag> <target> <out dir>. Sets dry_run, tag, arch, out and checks.

dry_run=0
if [[ "${1:-}" == "--dry-run" ]]; then
  dry_run=1
  shift
fi

usage() {
  echo "usage: ${0##*/} [--dry-run] <tag> <aarch64-apple-darwin|x86_64-apple-darwin> <out dir>" >&2
  exit 2
}

[[ $# -eq 3 && -n "$1" && -n "$3" ]] || usage
tag="$1"
case "$2" in
  aarch64-apple-darwin) arch=arm64 ;;
  x86_64-apple-darwin) arch=x86_64 ;;
  *) usage ;;
esac
out="${3%/}"
checks="$(dirname "${BASH_SOURCE[0]}")/.."

run() {
  if [[ $dry_run -eq 1 ]]; then
    local line
    printf -v line '%q ' "$@"
    printf '%s\n' "${line% }"
  else
    "$@"
  fi
}

# fetch <url>: the source of the tag in $out/source, without what an earlier build left there.
fetch() {
  run mkdir -p "$out"
  run rm -rf "$out/source" "$out/build"
  run git clone --depth 1 --branch "$tag" "$1" "$out/source"
}

# compile <command>: with as many jobs as the machine has processors; a bare -j starts them all at once.
compile() {
  run "$@" -j "$(getconf _NPROCESSORS_ONLN)"
}

# deliver <built file> <program> <argument the app starts it with>
deliver() {
  run cp "$1" "$out/$2"
  run codesign --force -s - "$out/$2"
  run "$checks/check-program.sh" "$out/$2" "$arch" "$3"
}

# report <program>: the line publish-module.sh reads.
report() {
  if [[ $dry_run -eq 1 ]]; then
    run shasum -a 256 "$out/$1"
    return
  fi
  local sum size
  sum="$(shasum -a 256 "$out/$1" | awk '{print $1}')"
  size="$(wc -c <"$out/$1" | tr -d ' ')"
  printf '%s %s %s\n' "$1" "$sum" "$size"
}
