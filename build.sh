#!/bin/zsh
# Builds AudioVolumeManager.app (without Xcode, only the Command Line Tools are needed).
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/AudioVolumeManager"

APP="build/AudioVolumeManager.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AudioVolumeManager"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Ad-hoc signing (needed so that macOS can assign the audio permission to the app)
codesign --force --deep --sign - "$APP"

echo "Done: $PWD/$APP"
echo "Install:  cp -R \"$APP\" /Applications/ && open /Applications/AudioVolumeManager.app"
