# awf - Always Write Fast

<img src="assets/AppIcon-iOS-Default-1024x1024@1x.png" width="128" alt="TypeLogger icon" />

awf is a cute dog that monitors your typing-speed in MacOs. It runs from the menu bar, listens to global key events through `CGEventTap`, and shows live `WPM`, `Raw WPM`, `Accuracy`, and `Consistency` in a popover.

## Demo


https://github.com/user-attachments/assets/3d5ab981-fe7f-4c83-8a87-2b409e724dd7



## Current behavior

- Runs as a menu bar utility without a Dock icon.
- Requests Accessibility permission on launch.
- Tracks global `keyDown` events.
- Uses a 10-second sliding window for live metrics.
- Resets the active session after 3 seconds of inactivity.
- Stores the last session WPM as the full session average, using committed output over active typing time only.
- Does not persist typed text or history.

## Build

```bash
swift build
swift run TypeLogger
```

## Install

Run the installer once to build, install, and start the app in the background:

```bash
./install.sh
```

This installs the binary under `~/Library/Application Support/awf`, creates a LaunchAgent, and starts it immediately. The app will also relaunch on login.

For a full GUI app workflow, open the package directory in Xcode after selecting the full Xcode app as the active developer directory.

## Accessibility permission

The app needs to be listed in:

`System Settings > Privacy & Security > Accessibility`

If permission is denied, the menu bar shows `--` and the popover explains how to enable access.

## How does awf work

- `WPM`: final corrected output committed at word boundaries, normalized with `5 chars = 1 word`
- `Raw WPM`: all relevant key inputs, including backspace
- `Accuracy`: visible output characters divided by raw inputs
- `Consistency`: coefficient-of-variation mapping over the rolling per-second raw WPM series

## Limitations

- This is aimed at personal use / GitHub distribution, not the Mac App Store.
- Global capture depends on Accessibility trust and may behave differently across secure text fields or protected environments.
- The command-line Swift build produces an executable; packaging as a polished `.app` bundle is a separate step.
