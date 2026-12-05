#!/bin/zsh
# Builds build/Deskpet.app and packs it into build/Deskpet.dmg (drag-to-Applications installer).
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build-app.sh

STAGE=build/dmg
rm -rf "$STAGE" build/Deskpet.dmg
mkdir -p "$STAGE"
cp -R build/Deskpet.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"

hdiutil create -volname "Deskpet" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ build/Deskpet.dmg >/dev/null
rm -rf "$STAGE"
echo "Created build/Deskpet.dmg ($(du -h build/Deskpet.dmg | cut -f1))"
