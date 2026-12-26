# AW620M for macOS

A native macOS menu bar app for the **Dell Alienware AW620M** wireless gaming mouse. Dell's
Alienware Command Center only runs on Windows; this app talks to the mouse (through its 2.4 GHz
dongle or the USB cable) directly over HID, with no third-party dependencies.

![The Buttons tab: the mouse with a label for every button](docs/images/buttons.png)

## What it does

- **Shows the mouse as it is.** The settings window is built around a drawing of the mouse that runs
  the same light effects. Click a button or a light on it to change it.
- **Five profiles**, one per onboard slot, each with its own name, DPI, polling rate, colors and
  buttons. Switch in the menu bar (⌘1…⌘5 while it is open), with a button of the mouse, or by app.
- **Profiles by app.** Give an app a profile. The mouse takes it while the app is in front and goes
  back afterwards. A profile you pick yourself always wins.
- **DPI and polling rate**, with five stages. A short note on screen names the stage when you press
  the DPI button, also above full-screen apps.
- **Lighting** for the logo, the side strip and the scroll wheel: eight effects and a few ready looks.
- **Buttons** can send a mouse click, a keyboard shortcut or a media key, or change DPI and profile.
- **Battery** in the menu bar, with a chart of the last two weeks, an estimate of the time left and a
  warning at 20% and 10%.

| Lighting | DPI |
|---|---|
| ![Lighting tab](docs/images/lighting.png) | ![DPI tab](docs/images/dpi.png) |
| **Mouse and battery** | **Menu bar** |
| ![Mouse tab with the battery chart](docs/images/mouse.png) | <img src="docs/images/popover.png" width="312" alt="Menu bar popover"> |

The pictures show the demo. The light effects in the window are a preview: the speed and the curves
of the firmware are not known, so the drawing and the mouse do not run in step.

## Requirements

- macOS 14 or later, Xcode 26 / Swift 6 toolchain
- The AW620M dongle (USB `413c:302d`) or the mouse on its cable (`413c:302e`)
- Input Monitoring permission for the app (macOS treats the dongle's configuration channel like a
  keyboard; the app only opens that vendor channel and never reads keystrokes or pointer movement)

## Build and run

```sh
swift build                      # library, app and probe tool
swift test                       # unit tests (no hardware needed)
swift run AW620M --demo          # the app with a fake mouse, no permission prompt
                                 # (`--show-settings` opens the window, `--tab buttons` picks a tab;
                                 #  Sources/AW620M/Support/DemoScript.swift lists the other options)
scripts/run.sh                   # bundle + sign + launch the real app
swift run hidprobe list          # which HID interfaces macOS sees
```

`scripts/bundle.sh` signs ad-hoc by default. Ad-hoc signatures change on every build and make
macOS ask for Input Monitoring again; set `AW620M_SIGN_IDENTITY=auto` to sign with your *Apple
Development* identity instead (the first run shows a keychain dialog for `codesign`; choose
"Always Allow"). `scripts/reset-tcc.sh` clears the Input Monitoring entry on purpose.
`scripts/make-icon.sh` draws the app icon again after a change to the artwork.

## Protocol

`docs/protocol.md` documents the 64-byte report protocol of the configuration interface, with a
status per command: `decompiled` (read from Dell's Windows software), `verified` (confirmed on the
mouse with a capture in `docs/captures/`) or `unknown`. `hidprobe` is the tool used to verify it.

This is an interoperability project for hardware the author owns. Dell's binaries, extracted
files and decompiled output are not part of this repository. Writes to the mouse change its
onboard memory; the app only sends commands that were verified on the author's mouse, but use it
at your own risk. This project is not affiliated with Dell or Alienware.

## License

MIT, see `LICENSE`.

## Layout

- `Sources/AW620MKit` — transport (IOKit HID), protocol, models, device actor, persistence
- `Sources/AW620M` — SwiftUI menu bar app
- `Sources/hidprobe` — command-line probe for hardware verification
- `Tests/AW620MKitTests`, `Tests/AW620MTests` — Swift Testing suites for the library and the app
- `docs/` — protocol, architecture, verification checklist, captures
