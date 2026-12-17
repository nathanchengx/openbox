#!/bin/bash
# Package an already-signed app without changing its signature or notarization ticket.
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:?Supply a built Open Box Driver.app}"
codesign --verify --all-architectures --deep --strict "$app"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/install" dist
ditto "$app" "$tmp/install/Open Box Driver.app"
ln -s /Applications "$tmp/install/Applications"
cp Resources/Install.txt "$tmp/install/How to install.txt"
hdiutil create -volname "Open Box" -srcfolder "$tmp/install" -format UDZO "$tmp/Open-Box.dmg"
hdiutil verify "$tmp/Open-Box.dmg" >/dev/null
(cd "$tmp" && shasum -a 256 Open-Box.dmg > Open-Box.dmg.sha256)
mv "$tmp/Open-Box.dmg" "$tmp/Open-Box.dmg.sha256" dist/
