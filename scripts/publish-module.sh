#!/usr/bin/env bash
# Builds and publishes the newest version of one module for one processor when manifest.json lacks it (see README.md).
# Usage: publish-module.sh <module> <target>
set -euo pipefail

usage() {
  echo "usage: publish-module.sh <whisper-cpp|ffmpeg|atomic-parsley> <aarch64-apple-darwin|x86_64-apple-darwin>" >&2
  exit 2
}

fail() {
  echo "publish-module.sh: $*" >&2
  exit 1
}

[[ $# -eq 2 ]] || usage
module="$1"
target="$2"
case "$module" in
  whisper-cpp) source_url=https://github.com/ggml-org/whisper.cpp ;;
  ffmpeg) source_url=https://github.com/FFmpeg/FFmpeg ;;
  atomic-parsley) source_url=https://github.com/wez/atomicparsley ;;
  *) usage ;;
esac
case "$target" in
  aarch64-apple-darwin) arch=arm64 ;;
  x86_64-apple-darwin) arch=x86_64 ;;
  *) usage ;;
esac
[[ -n "${GITHUB_REPOSITORY:-}" ]] || fail "GITHUB_REPOSITORY is not set"
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Reads all of revisions.txt, refuses a wrong line, prints the number of this build when it has one.
# The versions are joined with "" because awk would compare 9.1 and 9.10 as equal numbers.
build_number() {
  awk -v module="$module" -v version="$1" -v target="$target" '
    function refuse(what) {
      printf "publish-module.sh: revisions.txt, line %d %s: %s\n", NR, what, $0 >"/dev/stderr"
      wrong = 1
      exit 1
    }
    /^#/ || /^[ \t]*$/ { next }
    NF != 4 || $1 !~ /^(whisper-cpp|ffmpeg|atomic-parsley)$/ ||
      $3 !~ /^(aarch64|x86_64)-apple-darwin$/ || $4 !~ /^([2-9]|[1-9][0-9]+)$/ {
      refuse("is not `<module> <version> <target> <number from 2>`")
    }
    seen[$1 " " $2 " " $3]++ { refuse("is the second one for the same build") }
    $1 == module && ($2 "") == (version "") && $3 == target { number = $4 }
    END {
      if (!wrong) print number
    }
  ' revisions.txt
}

if [[ "$module" == whisper-cpp ]]; then
  tag="$(gh release view --repo ggml-org/whisper.cpp --json tagName -q .tagName)"
  version="${tag#v}"
else
  tag="$(git ls-remote --tags --refs "$source_url" | scripts/pick-tag.sh "$module")"
  version="$tag"
  [[ "$module" != ffmpeg ]] || version="${tag#n}"
fi
[[ -n "$version" ]] || fail "no newest version of $module found"

number="$(build_number "$version")" || exit 1
version="$version${number:+-$number}"

listed="$(python3 scripts/update_manifest.py manifest.json --version-of --module "$module" --target "$target")"
if [[ "$listed" == "$version" ]]; then
  echo "$module $version for $target is in the list already"
  exit 0
fi
echo "$module for $target: the list has '$listed', building $version from the tag $tag"

out="out/$module-$target"
release="$module-$version"
mkdir -p "$out/assets"
scripts/"build-$module.sh" "$tag" "$target" "$out/" | tee "$out/build.log"

assets=()
files=()
programs=0
while read -r program sha256 size; do
  asset="$out/assets/$program-$arch"
  cp "$out/$program" "$asset"
  assets+=("$asset")
  url="https://github.com/$GITHUB_REPOSITORY/releases/download/$release/$program-$arch"
  files+=(--file "$program" "$url" "$sha256" "$size")
  single=(--url "$url" --sha256 "$sha256" --size "$size")
  programs=$((programs + 1))
done < <(grep -E '^[^ ]+ [0-9a-f]{64} [0-9]+$' "$out/build.log")
[[ $programs -gt 0 ]] || fail "build-$module.sh named no program"
# Release 0.1.0 of the app reads url, sha256 and size of a build and knows no `files`.
if [[ $programs -eq 1 ]]; then
  files=("${single[@]}")
fi

if [[ "$module" != whisper-cpp ]]; then
  archive="$out/assets/$release-source.tar.gz"
  git -C "$out/source" archive --format=tar.gz --prefix="$release/" HEAD >"$archive"
  assets+=("$archive")
  licences=0
  for text in "$out/source"/COPYING* "$out/source"/LICENSE*; do
    [[ -f "$text" ]] || continue
    assets+=("$text")
    licences=$((licences + 1))
  done
  [[ $licences -gt 0 ]] || fail "no licence text in the source of $module $tag"
fi

if ! gh release view "$release" >/dev/null 2>&1; then
  gh release create "$release" --title "$module $version" \
    --notes "Built from the tag $tag of $source_url by scripts/build-$module.sh of this repository, for macOS 11.0 or later."
fi
gh release upload "$release" "${assets[@]}" --clobber
python3 scripts/update_manifest.py manifest.json --module "$module" --version "$version" --target "$target" "${files[@]}"
echo "$module $version for $target is published"
