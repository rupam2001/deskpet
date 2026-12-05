#!/bin/zsh
# Builds Deskpet and installs it into /Applications, then launches it.
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build-app.sh

pkill -x Deskpet 2>/dev/null || true
rm -rf /Applications/Deskpet.app
cp -R build/Deskpet.app /Applications/
echo "Installed /Applications/Deskpet.app"
open /Applications/Deskpet.app
