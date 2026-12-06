#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift build -c release --product SuperPrompter
binary_dir="$(swift build -c release --show-bin-path)"
install_dir="${1:-/Applications}"
app="$install_dir/超级提词器.app"
mkdir -p "$install_dir"
staging="$(mktemp -d "${TMPDIR:-/tmp}/superprompter-package.XXXXXX")"
trap 'rm -rf "$staging"' EXIT

bundle="$staging/超级提词器.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
install -m 755 "$binary_dir/SuperPrompter" "$bundle/Contents/MacOS/SuperPrompter"
cp -X scripts/Info.plist "$bundle/Contents/Info.plist"

if command -v iconutil >/dev/null 2>&1; then
    iconset="$staging/AppIcon.iconset"
    swift scripts/generate-icon.swift "$iconset"
    iconutil -c icns "$iconset" -o "$bundle/Contents/Resources/AppIcon.icns"
fi

xattr -cr "$bundle"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"

if [[ -d "$app" ]]; then mv "$app" "$staging/previous.app"; fi
if ! mv "$bundle" "$app"; then
    if [[ -d "$staging/previous.app" ]]; then mv "$staging/previous.app" "$app"; fi
    exit 1
fi
xattr -cr "$app"
codesign --verify --strict "$app"

lsreg="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ -x "$lsreg" ]]; then
    "$lsreg" -f "$app" || true
fi

printf '%s\n' "$app"
