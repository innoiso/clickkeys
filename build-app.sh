#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
build="${CLICKKEYS_BUILD_DIR:-$PWD/.build}"
mkdir -p "$build"
build="$(cd "$build" && pwd)"
app="$build/ClickKeys.app"
export SWIFTPM_MODULECACHE_OVERRIDE="$build/modules"
export CLANG_MODULE_CACHE_PATH="$build/modules"
case "${1:-}" in
    "") architectures=("$(uname -m)") ;;
    --universal) architectures=(arm64 x86_64) ;;
    *) echo "Usage: ./build-app.sh [--universal]" >&2; exit 2 ;;
esac
binaries=()
for cpu in "${architectures[@]}"; do
    args=(-c release --scratch-path "$build/swift-$cpu" --triple "$cpu-apple-macosx13.0")
    swift build "${args[@]}" --product ClickKeys
    binaries+=("$(swift build "${args[@]}" --show-bin-path)/ClickKeys")
done
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$build/ClickKeys.iconset"
# Keep private configuration and the rest of the checkout out of the app.
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/Shortcuts.tsv "$app/Contents/Resources/Shortcuts.tsv"
if [[ "${#binaries[@]}" == 1 ]]; then
    cp "${binaries[0]}" "$app/Contents/MacOS/ClickKeys"
else
    xcrun lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/ClickKeys"
fi
for cpu in "${architectures[@]}"; do
    xcrun lipo -verify_arch "$cpu" "$app/Contents/MacOS/ClickKeys"
done
strip -x "$app/Contents/MacOS/ClickKeys"
swiftc -module-cache-path "$build/modules" Scripts/Icon.swift -o "$build/MakeIcon"
"$build/MakeIcon" "$build/ClickKeys.iconset"
iconutil -c icns "$build/ClickKeys.iconset" -o "$app/Contents/Resources/ClickKeys.icns"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign "${CLICKKEYS_SIGN_IDENTITY:--}" --options runtime --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"
du -sh "$app"
printf 'Built %s\n' "$app"
