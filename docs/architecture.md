# Architecture

Swift 6 (strict concurrency), SwiftUI, IOKit HID. No third-party dependencies. One SwiftPM
package with three products: the `AW620MKit` library, the `AW620M` menu bar app and the
`hidprobe` command-line tool. `scripts/bundle.sh` wraps the app executable into `AW620M.app`.

## Layers

```
App (SwiftUI, @MainActor)         DeviceState  ←  DeviceCoordinator  →  MouseDevice
                                   (observable)     (intents, sync)      (actor)
Kit / Device                       MouseDevice: one packet in flight, reply matching,
                                   retries, hot-plug, status timer
Kit / Protocol                     Packet · Command (byte layouts) · ProtocolConstants ·
                                   StatusReport / DeviceInformation / ButtonMap parsers
Kit / Transport                    HIDTransport protocol · IOKitHIDTransport (HIDQueueContext) ·
                                   FakeTransport (tests, --demo) · HIDEnumerator
Kit / Model, Persistence           DPIStages, PollingRate, LightingSetting, ButtonAction,
                                   MouseSettings (+Diff) · SettingsStore (JSON)
```

Byte-level knowledge lives only in `Command.steps(productID:)` and `ProtocolConstants`; every
constant cites a section of `docs/protocol.md`. If hardware verification changes a layout, those
two files and the parsers change, nothing else.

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
| active DPI stage, profile selection | immediately (write-through) | no (the mouse keeps it) |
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

## Permissions

Opening the interface needs Input Monitoring. `DeviceCoordinator.start` checks
`IOHIDCheckAccess`; a `denied` result shows `PermissionExplanationView` and polls every 2 s
until granted, then reconnects. `scripts/bundle.sh` signs with an Apple Development identity when
one exists so the grant survives rebuilds (TCC keys on bundle ID + certificate). `--demo` or
`AW620M_DEMO=1` swaps in `FakeTransport` and never touches IOKit.

## Testing

`swift test` runs Swift Testing suites for packet encoding (golden bytes per command), report
parsing, the device actor against `FakeTransport` (reply, timeout/retry, FIFO, detach, sleep
gate, rejected echo, apply order), settings persistence, Codable round-trips and the key code
table. Hardware checks are manual: `docs/verification-checklist.md`.
