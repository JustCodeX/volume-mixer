# volume-mixer

Volume mixer for the Mac menu bar: controls each app separately from 0 to 150%, plus mute and the overall volume. The settings are remembered per app.

## What you need

- macOS 14.2 or newer
- Apple's Command Line Tools: `xcode-select --install` (Xcode itself is not needed)

## Install

```bash
git clone https://github.com/JustCodeX/volume-mixer.git
cd volume-mixer
./build.sh
cp -R build/AudioVolumeManager.app /Applications/
open /Applications/AudioVolumeManager.app
```

The slider icon appears in the menu bar. The first time you adjust an app, macOS asks for permission to capture system audio. You can find it later under System Settings › Privacy & Security › Screen & System Audio Recording.

## Good to know

- The list shows apps that are playing sound or have been adjusted before.
- Double-clicking the percentage resets an app to 100%.
- To start it automatically, add the app under System Settings › General › Login Items.
- After each new build, macOS may ask for permission again, because the app is only signed locally.

## How it works

If an app is not at 100%, the mixer captures its sound with Core Audio process taps, mutes the original and plays it at the new volume. Nothing is recorded or sent anywhere. No additional audio driver is needed.

[MIT License](LICENSE)
