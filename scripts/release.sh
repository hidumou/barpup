#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

usage() {
    echo "Usage: $0 [--dry-run | --publish]"
    echo "Test and package locally by default. Only --publish creates a GitHub release."
}
fail() { echo "Release stopped: $*" >&2; exit 1; }

if (( $# > 1 )); then usage >&2; exit 2; fi
case ${1:---dry-run} in
    --dry-run) publish=false ;;
    --publish) publish=true ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

repo=hidumou/barpup
archive=BarPup-macOS-universal.zip
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Invalid bundle version."
tag="v$version"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
notes="$work/notes.md"
awk -v version="$version" '
    /^## / { active = ($2 == version); if (active) count++; next }
    active { print; if (NF) content = 1 }
    END { if (count != 1 || !content) exit 1 }
' CHANGELOG.md > "$notes" || fail "Expected one nonempty CHANGELOG section for $version."

src=$PWD
if $publish; then
    [[ -z $(git status --porcelain) ]] || fail "Commit or set aside local changes first."
    sha=$(git rev-parse HEAD)
    [[ $(gh api "repos/$repo/commits/main" --jq .sha) == "$sha" ]] || fail "HEAD must match $repo's main branch."
    refs=$(gh api "repos/$repo/git/matching-refs/tags/$tag" --jq '.[].ref')
    if grep -Fxq "refs/tags/$tag" <<< "$refs"; then fail "$tag already exists."; fi

    # An ignored local source file must never change a published binary.
    src="$work/source"
    mkdir "$src"
    git archive "$sha" | tar -x -C "$src"
fi

echo "Preparing BarPup $tag"
(
    cd "$src"
    swift test
    ./scripts/build.sh --universal
    cd dist
    /usr/bin/zip -q -X -r "$work/$archive" 'BarPup.app'
)

# Check the exact bytes users will receive, including both slices and the signature.
(
    cd "$work"
    unzip -q "$archive"
    app='BarPup.app'
    exe="$app/Contents/MacOS/BarPup"
    codesign --verify --strict --all-architectures "$app"
    lipo "$exe" -verify_arch arm64 x86_64
    cmp "$app/Contents/Info.plist" "$src/Resources/Info.plist"
    cmp "$app/Contents/Resources/LICENSE" "$src/LICENSE"
    if LC_ALL=C grep -aFq '/Users/' "$exe"; then fail "Binary contains a local home directory."; fi
    shasum -a 256 "$archive" > SHA256SUMS
    shasum -a 256 -c SHA256SUMS
)
mkdir -p dist
cp "$work/$archive" "$work/SHA256SUMS" dist/
printf '\n### Download · 下载\n\n%s\n\n%s\n\n' \
    'macOS 14+ · Apple silicon & Intel · Ad hoc signed, not notarized · 临时签名，未经 Apple 公证。' \
    "[Installation · 安装与权限](https://github.com/$repo/blob/$tag/README.md#安装)" >> "$notes"
printf '    %s\n' "$(cat "$work/SHA256SUMS")" >> "$notes"

if $publish; then
    gh release create "$tag" "$work/$archive" "$work/SHA256SUMS" \
        --repo "$repo" --target "$sha" --latest --title "BarPup $tag" --notes-file "$notes"
else
    cat "$notes"
    echo "Dry run complete. Files are in dist/. Nothing was published."
fi
