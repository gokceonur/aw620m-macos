# Architecture

Swift 6 (strict concurrency), SwiftUI, IOKit HID. No third-party dependencies. One SwiftPM
package with three products: the `AW620MKit` library, the `AW620M` menu bar app and the
`hidprobe` command-line tool. `scripts/bundle.sh` wraps the app executable into `AW620M.app`.

## Layers

```
App (SwiftUI, @MainActor)          DeviceState  ←  DeviceCoordinator  →  MouseDevice
                                   (observable)     (edits, profiles)    (actor)
                                   DataFolder (files) · LightingPreviewer · DesignSystem
Kit / Device                       MouseDevice: one packet in flight, reply matching,
                                   retries, hot-plug, status timer
Kit / Protocol                     Packet · Command (byte layouts) · ProtocolConstants ·
                                   StatusReport / DeviceInformation / ButtonMap parsers
Kit / Transport                    HIDTransport protocol · IOKitHIDTransport (HIDQueueContext) ·
                                   FakeTransport (tests, --demo) · HIDEnumerator
Kit / Model, Persistence           DPIStages, PollingRate, LightingSetting, ButtonAction,
                                   MouseSettings (+Diff, rebased) · EditHistory, HeldEdits ·
                                   ProfileAutomation · BatteryHistory · LightingAnimation,
                                   LightingLook · SettingsStore, JSONFile, ProfileDocument
```

Byte-level knowledge lives only in `Command.steps(productID:)` and `ProtocolConstants`; every
constant cites a section of `docs/protocol.md`. If hardware verification changes a layout, those
two files and the parsers change, nothing else.

`DeviceCoordinator` has three files: the connection and reading, `+Editing` (the draft, undo, Apply)
and `+Profiles` (switching, app rules, files). Views only read `DeviceState`. Every change goes through
the coordinator.

## Transport

`HIDQueueContext` owns an `IOHIDManager` scheduled on the CFRunLoop of one dedicated thread;
every IOKit call and all mutable state live on that thread, and public methods hop onto it with
`CFRunLoopPerformBlock`. The dispatch-queue mode of IOHIDManager was tried first and rejected: on
the real dongle it never delivered input reports, and registering a per-device report callback
after activation trips an IOKit assertion. Matching uses
`DeviceUsagePage`/`DeviceUsage` = `0xFF00`/`1` plus vendor and product IDs, so only the
configuration interface is ever opened; the mouse and keyboard interfaces are never touched.
Devices are opened one by one with `IOHIDDeviceOpen(kIOHIDOptionsTypeNone)` (non-exclusive) so
the error code (`kIOReturnNotPermitted` for a missing Input Monitoring grant,
`kIOReturnExclusiveAccess` for a node-hid daemon) stays visible. Callbacks only yield into an
`AsyncStream`. When both a wired mouse and a dongle are present the wired one is preferred.

## Device actor

`MouseDevice.send` takes a FIFO gate (one packet in flight), registers a reply stream before
writing, then races the matching reply against `RetryPolicy.replyTimeout`. Only a timeout is
retried (3 attempts, 150/400/1000 ms); permission and exclusive-access failures surface at once.
On attach the actor asks for the RF link (`c0 09`) and, only when the mouse is linked, for the
battery (`c0 0a`); while not linked it polls the link every 5 s, and a "linked" push triggers a
status request at once. Commands that touch the mouse (`Command.requiresMouseAwake`) throw
`mouseAsleep` when the mouse is known to be unlinked, so the UI can say "move the mouse" instead
of waiting through retries. A `0xFA` echo becomes `mouseAsleep` for code `0x0D` and
`deviceRejected` otherwise.

## Sync policy

| Change | When it is written | Saved to onboard memory |
|---|---|---|
| active DPI stage | immediately (write-through) | no (the mouse keeps it) |
| profile selection | immediately; differences to the stored profile are written too (see Profiles) | DPI, polling and buttons: yes; lighting: no |
| lighting edits | immediately, debounced 100 ms, as a preview | on Apply (`40 60 … 00 01`) |
| DPI stage values, polling rate | on Apply | on Apply (`40 60 … 01`) |
| button assignments | on Apply | on Apply, once per button |

Reason: hardware tests showed that every accepted write survives a mouse power cycle even without
the save packet, so each write may well touch flash; batching behind Apply keeps a slider drag from
becoming hundreds of writes. The Windows software also separates the setting from the save, and
the app sends the save on Apply as Windows does. Lighting previews are therefore real changes:
Revert writes the previous look back. On connect the mouse is read (`c0 00`, `c0 02`) and wins for what it can
report; lighting and keyboard assignments, which it cannot report, come from
`~/Library/Application Support/AW620M/settings.json`.

The draft survives a mouse that goes away. When the mouse sleeps, `deviceSettings` becomes nil and the
draft stays. When it is back, `loadFromDevice` reads it and `MouseSettings.rebased(from:onto:)` merges
three ways: edited values stay edited, untouched values follow the mouse. Light that was edited during
that time is written then (`showDraftLighting`), because the mouse still shows the old one.

## Edits

Every change of the user goes through `DeviceCoordinator.edit`. It records a step for undo, replaces the
draft, shows changed light on the mouse, and saves the edits a second later.

- **Undo.** `EditHistory` keeps the settings before and after each step. Undo takes back only the fields
  that the step changed, so a value that the mouse changed in the meantime survives. Changes of the same
  field within 0.7 s are one step, because a slider sends many values. Revert and an imported file are
  one step each, so both can be undone. The history belongs to the active profile and ends with a switch.
- **Edits that wait.** A switch does not drop edits. `holdEdits` puts them into `heldEdits` under their
  slot, and `restoreEdits` brings them back when that profile is active again. A dot marks such a
  profile. This is why no dialog asks about them, and why a button on the mouse or an app rule may switch
  at any time.
- **Restart.** `edits.json` holds the edits of all profiles. It exists only while there are some.

## Files

All files are in `~/Library/Application Support/AW620M` (`DataFolder`).

| File | Content | When it cannot be read |
|---|---|---|
| `settings.json` | the five profiles | renamed to `settings (unreadable <date>).json`, the user is told |
| `preferences.json` | app rules, saved looks and other choices about the app | renamed in the same way |
| `edits.json` | edits that were not applied | ignored |
| `battery.json` | the battery history | ignored |

A file is never overwritten when it could not be read. The light and the keys in it exist nowhere else.

`ProfileDocument` is the format of an exported `.aw620m` file. Such a file is untrusted input: the models
correct values out of range while they decode, and an assignment of the left button is dropped.
`MouseDevice.apply` never writes the left button either.

## Overlapping operations

The coordinator runs on the main actor, but every `await` lets something else run. These rules keep the
app and the mouse together:

- An operation of several packets sets a flag (`isLoadingSettings`, `isApplying`, `isResetting`,
  `switchingToSlot`). Others look at `isBusy` and wait or do nothing.
- A switch or a write that has started is never cancelled. Only waiting is: the delay of an app rule and
  the 100 ms before a light preview (`LightingPreviewer`).
- `pendingSlot` holds the last profile that was asked for. `selectPendingProfile` runs after every
  operation and goes on until none is left.
- No light preview goes out during a switch, because it could land in the other slot.
- After an Apply that failed halfway (`isMouseIncomplete`), the mouse is read again, but its values do not
  replace the stored profile. Apply then writes the difference.

## Settings window

The window has two halves that share an `EditorSelection` (tab, light zone, button):

- `MouseStage` draws the mouse on a dark stage. `MouseGeometry` holds the outlines in a design space
  of 620 × 1000 units, drawn by hand after photos. `MouseArtwork` paints the shell once and the light
  on every frame, at most 30 per second. The labels, the click targets and the light use the same
  transform. The lit window on the palm rest is a plain egg shape on purpose: the maker's logo is a
  trademark.
- The panel on the right holds the controls of one tab and, while there is something to apply, the
  Apply bar.

`ConnectionNotice` says why the mouse cannot be used and what helps. There is one per connection state.
The stage and the popover show the same one.

`DesignSystem/` holds the tokens (`Space`, `Radius`, `Motion`, fonts) and the controls. A view does not
draw its own control surface; it uses `ControlSurface`, so that hover, selection and "Increase contrast"
look the same everywhere. `motion(_:value:)` replaces `animation(_:value:)` and stands still with "Reduce
motion".

While the window is open, the app has a Dock icon and a menu bar (`setActivationPolicy(.regular)`), so
that ⌘Tab finds it. The shortcuts of the menus exist once more in the window (`WindowShortcuts`), because
SwiftUI updates menu items only when a menu opens.

The app has no color of its own. Its accent is the light of the active profile, moved toward white or
black until it has a contrast of 4.5:1 with the background (`RGB.readable(on:)`), because it also carries
small text.

The light stands still while the window is covered or closed (`onWindowVisibility`). A covered window
uses about 0.1 % of a CPU core, a visible one with moving light 5 to 9 %.
`LightingAnimation` computes the effects. Names, colors and the three speeds come from the protocol;
the curves and the periods are guesses.

In the Buttons tab a local event monitor selects the button that the user presses. It sees only events
of the app's own windows and needs no permission.

## Profiles by app

`AppWatcher` reports the app in front (`NSWorkspace`, no permission). `ProfileAutomation` is a plain
value that decides the slot, so every sequence is covered by tests:

- An app with a rule gets its profile; the profile before it is remembered and comes back later.
- A profile that the user picks, in the app or with a mouse button, wins and becomes the one to come
  back to.

`DeviceCoordinator.selectPendingProfile` does the switch. A profile that cannot be selected now stays in
`pendingSlot`: the mouse sleeps, or another operation runs. It tries again after the next read, Apply or
status report. Global shortcuts and links use the same way, so a profile asked for while the mouse sleeps
arrives when it wakes up.

An app must stay in front for 700 ms, so that ⌘Tab through several apps writes nothing. Each switch
sends one select, two reads and three light zones. Zone writes persist (see "Sync policy"), so they
may touch flash memory. This is the reason for the delay.

## From other programs

- `GlobalShortcuts` registers ⌃⌥1 … ⌃⌥5 with the Carbon hot key API. It needs no permission, because the
  app learns only about these five keys. The registration is exclusive, so macOS reports a conflict. It is
  off by default, because no other app gets the keys then.
- `RemoteCommand` reads `aw620m://` links. Any program and any web page can open one, so there is no link
  that changes or deletes a setting.

## Battery

Status reports arrive every 30 s. `BatteryHistory` keeps a sample when the level or the charging state
changed, or after an hour, for 30 days (`battery.json`). The estimate divides the drop since the last
charge by the time it took, idle time included. It needs a drop of three points over two hours. The
level wavers by a point or two, so the warning compares with the lowest level since the last charge.

## Overlay

`OverlayController` shows a DPI stage or a profile that changed outside of the app's windows, and the
battery warning. The panel never takes the focus, ignores the pointer and joins full-screen spaces.
A stage that the user picks in the app shows nothing.

## Profiles

The mouse has five onboard profile slots (`40 03`, `docs/protocol.md` §10). The app keeps one
`MouseProfile` per slot in a `ProfileLibrary`: a name, a full `MouseSettings` (DPI, polling rate,
lighting, buttons) and two flags. `SettingsStore` writes the library to `settings.json`
(schema 2; a schema 1 file, which held one `MouseSettings`, becomes the profile of its slot).

- The draft in the settings window always edits the active profile. Selecting a profile, in the
  popover or in the settings window, also switches the mouse. Edits that were not applied wait (see
  "Edits").
- `MouseDevice.activateProfile` does the switch: select the slot, read `c0 00` and `c0 02`, write
  and save what differs from the stored profile, then write the three lighting zones without the
  save packet. It is not known whether the firmware keeps separate data per slot. The sequence gives
  the same result in both cases; when the firmware does keep them, only the select, the two reads
  and the three zone writes are sent.
- `isSynced` is false until a profile met the mouse. The first contact copies DPI, polling rate
  and buttons from the mouse into the profile, so a new profile starts as what the mouse already
  does. After that the stored profile wins on every activation.
- `isLightingOnMouse` is false until the app wrote the profile's lighting once. Until then
  `deviceSettings.lighting` is empty, the draft differs, and Apply is enabled.
- Connecting to a mouse that is on the active slot only reads, and the mouse wins for what it can
  report. When the mouse is on another slot than the library says (a button assigned to "Next
  profile", or another tool), the app activates that profile. The check runs on connect, after each
  periodic status report and after DPI button events.
- Keyboard keys use one macro slot per (profile, button) pair (`ButtonAction.macroSlot`), see
  `docs/protocol.md` §9. `DeviceSnapshot.merged` trusts a stored key only when the button points at
  that slot.
- The mouse keeps one button map per slot (verified, `docs/protocol.md` §10), so every profile needs
  its own assignments. "Copy to all profiles" in the Buttons tab writes the active profile's
  buttons into the four other profiles of the library; each slot receives them when it is
  activated. A profile that never met the mouse keeps such copied buttons on first contact
  (`adoptingDeviceValues(of:keepingStoredButtons:)`).
- Unused profiles get one default color each (blue, green, red, purple, orange), so the active
  profile can be read from the mouse itself.

## Buttons

Most actions are one function code of the mouse (`ButtonAction.commands`). Three kinds need more:

- Keyboard keys and media keys live in a macro slot. A media key is a consumer-page action
  (`MacroAction.consumer`), which the mouse sends on its own consumer control collection, so it
  works without the app.
- "Next profile" is the firmware's function 65. The mouse switches by itself; the app notices it
  (after a `c0 07` push with unknown content, or with the next status report) and activates that
  profile, which writes its lighting.
- "Previous profile" does not exist in the firmware. `ButtonAction.isHandledByApp` marks such
  actions: the button is written as disabled, the mouse reports each press with `c0 07`, and
  `DeviceCoordinator.carryOutAction` carries the action out. Presses are counted and carried out one
  profile switch at a time. The target is counted from the slot the mouse reports, not from the
  library, because the mouse can be ahead of the app. It works only while the app runs.
  `DeviceSnapshot.merged` reads "disabled" on the mouse as the stored app-side action.

The popover shows the mouse, the battery and the profiles. The active DPI stage is changed in the DPI tab or with the
DPI buttons of the mouse.

## Errors and logs

`Problem` turns an error into a title (what did not happen) and advice (what helps). The technical text
goes to the log, subsystem `com.gokce.aw620m`. A read in the background that fails because the mouse is
away is no problem: the connection state says so already. "Copy diagnostics" in the General tab collects
versions, states and the last log messages, without the serial number and without names.

## Quitting

`applicationWillTerminate` saves the edits and nothing else. It must not wait for the coordinator: that
needs the main thread, which is busy quitting. macOS closes the dongle with the process.

## Permissions

Opening the interface needs Input Monitoring. `DeviceCoordinator.start` checks
`IOHIDCheckAccess`; a `denied` result shows a `ConnectionNotice` and polls every 2 s
until granted, then reconnects. `scripts/bundle.sh` signs with an Apple Development identity when
one exists so the grant survives rebuilds (TCC keys on bundle ID + certificate). `--demo` or
`AW620M_DEMO=1` swaps in `FakeTransport` and never touches IOKit.

## Testing

`swift test` runs Swift Testing suites for packet encoding (golden bytes per command), report
parsing, the device actor against `FakeTransport` (reply, timeout/retry, FIFO, detach, sleep
gate, rejected echo, apply order, profile activation against the demo mouse), the profile library
(slots, macro slot numbering, schema 1 migration), settings persistence, Codable round-trips and
the key code table. Hardware checks are manual: `docs/verification-checklist.md`.

`Tests/AW620MTests` runs the real `DeviceCoordinator` against the demo mouse: edits while the mouse
sleeps, during Apply, across a switch and a restart; undo; files; profiles by app; links; the overlay
and the battery warning.

`scripts/check.sh` runs the style check (`swift-format`, part of the toolchain), the build and the tests.

The app has no UI tests. Scripts can look at the demo instead. `DemoScript` lists the options that make
it act on its own (`--select-profile 3`, `--press-dpi 4`, `--sleep`, `--fail permission`, …).

- `--no-activate` opens the settings window without taking the keyboard focus.
- `AW620M_DEMO_STORE=<dir>` reads and writes the demo's files there, for prepared profiles.
- `--pictures <dir>` takes a picture of every tab and of the popover, and quits. It uses
  `screencapture`, so the terminal needs the Screen Recording permission.

`FakeTransport.demo()` keeps DPI, polling rate and buttons per profile, so switching profiles behaves
like a mouse with separate slots.

The DPI field (`DPIField`) holds the typed characters as text and never rewrites them while it has
the focus. The draft follows the text at once as the nearest valid value
(`DPIStages.value(fromTypedText:)`), so the bar and Apply react during typing. Return, Tab or a
click into another field makes the field show the valid value.
