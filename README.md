# Android Screen Share for macOS

A small native SwiftUI app for viewing Android devices with `scrcpy`. It uses
ADB only for devices that the owner has explicitly authorized.

## Requirements

- macOS 13 or later
- Xcode Command Line Tools
- Android Platform Tools (`adb`) and `scrcpy`

Install the Android tools with Homebrew:

```sh
brew install android-platform-tools scrcpy
```

## Run

```sh
swift run AndroidMirror
```

Connect a phone over USB and accept its USB debugging prompt, or pair it from
the phone's **Developer options → Wireless debugging** screen using the app's
pairing dialog. If a paired Wi-Fi device is not listed automatically, use
**Connect Wi-Fi device** and enter the IP address and connection port shown on
the phone's Wireless debugging screen.

The app lists unauthorized devices but won't start screen mirroring for them.
It does not scan the network or enable debugging on a phone. Turn off Wireless
debugging or revoke the computer's debugging authorization on the phone when
you no longer need access.
