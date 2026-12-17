#!/bin/bash
# Package an already-signed app without changing its signature or notarization ticket.
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:?Supply a built Obox Driver.app}"
codesign --verify --all-architectures --deep --strict "$app"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/install" dist
ditto "$app" "$tmp/install/Obox Driver.app"
ln -s /Applications "$tmp/install/Applications"
hdiutil create -volname "Obox" -srcfolder "$tmp/install" -format UDZO "$tmp/Obox.dmg"
hdiutil verify "$tmp/Obox.dmg" >/dev/null
(cd "$tmp" && shasum -a 256 Obox.dmg > Obox.dmg.sha256)
mv "$tmp/Obox.dmg" "$tmp/Obox.dmg.sha256" dist/
