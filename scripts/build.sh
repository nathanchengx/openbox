#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build=(swift build -c release)
if [[ "${OBOX_UNIVERSAL:-0}" == 1 ]]; then
    build+=(--arch arm64 --arch x86_64)
fi
"${build[@]}"
bin="$("${build[@]}" --show-bin-path)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
app="$tmp/Obox Driver.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$tmp/Obox.iconset" dist
swift scripts/icon.swift "$tmp/Obox.iconset"
iconutil --convert icns "$tmp/Obox.iconset" --output "$app/Contents/Resources/Obox.icns"
cp Resources/Info.plist "$app/Contents/"
cp "$bin/OboxDriver" "$app/Contents/MacOS/"
if [[ "${OBOX_UNIVERSAL:-0}" == 1 ]]; then
    lipo "$app/Contents/MacOS/OboxDriver" -verify_arch arm64
    lipo "$app/Contents/MacOS/OboxDriver" -verify_arch x86_64
fi
mkdir "$app/Contents/Resources/Web"
cp Sources/OboxDriver/Web/{app.js,app.css,index.html,obox.png} "$app/Contents/Resources/Web/"
codesign --force --sign "${SIGN_IDENTITY:--}" --options runtime "$app"
codesign --verify --deep --strict "$app"
rm -rf 'dist/Obox Driver.app'
ditto "$app" 'dist/Obox Driver.app'
echo "Built dist/Obox Driver.app"
if [[ "${1:-}" == "--dmg" ]]; then
    mkdir "$tmp/install"
    mv "$app" "$tmp/install/"
    ln -s /Applications "$tmp/install/Applications"
    hdiutil create -volname "Obox" -srcfolder "$tmp/install" -ov -format UDZO dist/Obox.dmg
    (cd dist && shasum -a 256 Obox.dmg > Obox.dmg.sha256)
fi
