#!/bin/zsh
# Baut AudioVolumeManager.app (ohne Xcode, nur Command Line Tools nötig).
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/AudioVolumeManager"

APP="build/AudioVolumeManager.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AudioVolumeManager"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Ad-hoc signieren (nötig, damit macOS die Audio-Freigabe der App zuordnen kann)
codesign --force --deep --sign - "$APP"

echo "Fertig: $PWD/$APP"
echo "Installieren:  cp -R \"$APP\" /Applications/ && open /Applications/AudioVolumeManager.app"
