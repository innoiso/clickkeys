#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export CLICKKEYS_BUILD_DIR="${CLICKKEYS_BUILD_DIR:-$PWD/.build}"
./build-app.sh --universal
cd "$CLICKKEYS_BUILD_DIR"
app=ClickKeys.app
version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
codesign --verify --strict --all-architectures "$app"

# Only package a standalone app. In particular, reject stale config files and
# symlinks in an old build directory. Keep user data out of release archives.
[[ -d "$app" && ! -L "$app" ]]
while IFS= read -r -d '' item; do
    [[ -f "$item" && ! -L "$item" ]] || { echo "Unexpected bundle entry" >&2; exit 1; }
    case "$item" in
        ClickKeys.app/Contents/Info.plist|ClickKeys.app/Contents/MacOS/ClickKeys|\
        ClickKeys.app/Contents/Resources/Shortcuts.tsv|ClickKeys.app/Contents/Resources/ClickKeys.icns|\
        ClickKeys.app/Contents/_CodeSignature/CodeResources) ;;
        *) echo "Unexpected bundle file. Use a clean build directory." >&2; exit 1 ;;
    esac
done < <(find "$app" ! -type d -print0)
for file in Contents/Resources/Shortcuts.tsv Contents/Resources/ClickKeys.icns Contents/MacOS/ClickKeys; do
    [[ -s "$app/$file" ]]
done

name="ClickKeys-$version-universal.zip"
ditto -c -k --norsrc --noextattr --noacl --keepParent "$app" "$name"
unzip -tq "$name"
shasum -a 256 "$name" > "$name.sha256"
shasum -a 256 -c "$name.sha256"
printf 'Packaged %s/%s\n' "$PWD" "$name"
