# AW620M for macOS

A native macOS menu bar app for the **Dell Alienware AW620M** wireless gaming mouse. Dell's
Alienware Command Center only runs on Windows; this app talks to the mouse (through its 2.4 GHz
dongle or the USB cable) directly over HID, with no third-party dependencies.

Features: the mouse's battery percentage in the menu bar, DPI stages and polling rate, the three
RGB lighting zones, button assignments, and five profiles. Each profile has its own name, DPI,
polling rate, colors and buttons, and lives in one of the mouse's five onboard slots. Switch
between them from the menu bar popover (or ⌘1…⌘5 while it is open), or with a mouse button
assigned to "Next profile" or "Previous profile". A button can also send a keyboard key or a media
key (play/pause, next and previous track, volume up and down, mute).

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
                                 # (`--show-settings` opens the window, `--tab buttons` picks a tab,
                                 #  `--select-profile 3` switches, `--press-button 10` fakes a press,
                                 #  `--type-dpi 1850` types into the first DPI field)
scripts/run.sh                   # bundle + sign + launch the real app
swift run hidprobe list          # which HID interfaces macOS sees
```

`scripts/bundle.sh` signs ad-hoc by default. Ad-hoc signatures change on every build and make
macOS ask for Input Monitoring again; set `AW620M_SIGN_IDENTITY=auto` to sign with your *Apple
Development* identity instead (the first run shows a keychain dialog for `codesign`; choose
"Always Allow"). `scripts/reset-tcc.sh` clears the Input Monitoring entry on purpose.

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
- `Tests/AW620MKitTests` — Swift Testing suites and fixtures
- `docs/` — protocol, architecture, verification checklist, captures
