#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

args=(-c release)
if [[ $# == 1 && $1 == --universal ]]; then
    args+=(--arch arm64 --arch x86_64)
elif [[ $# != 0 ]]; then
    echo "Usage: $0 [--universal]" >&2
    exit 2
fi
swift build "${args[@]}"
bin="$(swift build "${args[@]}" --show-bin-path)/BarPup"

# Assemble a fresh bundle so files from an older build cannot enter a release.
mkdir -p dist
dest="$PWD/dist/BarPup.app"
stage="$(mktemp -d "$PWD/dist/.build.XXXXXXXX")"
cleanup() {
    if [[ -e "$stage/previous" && ! -e "$dest" ]]; then
        mv "$stage/previous" "$dest"
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
app="$stage/BarPup.app"
icons="$stage/BarPup.iconset"
exe="$app/Contents/MacOS/BarPup"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
"$bin" --iconset "$icons"
iconutil --convert icns --output "$app/Contents/Resources/BarPup.icns" "$icons"
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
install -m 644 LICENSE "$app/Contents/Resources/LICENSE"
strip -S -x -no_code_signature_warning -o "$exe" "$bin"
if [[ ${1:-} == --universal ]]; then
    lipo "$exe" -verify_arch arm64 x86_64
fi
codesign --force --sign - "$app"
codesign --verify --strict --all-architectures "$app"

if [[ -e "$dest" ]]; then
    mv "$dest" "$stage/previous"
fi
mv "$app" "$dest"
printf '%s\n' "$dest"
