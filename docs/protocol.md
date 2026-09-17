# AW620M configuration protocol

Status of every statement in this document:

- `decompiled` — read from Dell's Windows software (Alienware Command Center 6.7.37.0, plugin
  `AW620M_VID_413C_PID_302D.dll`, namespace `Alienware_Peripherals.Core.Device`). Evidence pointers
  name the class and method; the decompiled code itself is not part of this repository.
- `verified` — confirmed on the mouse. The capture file in `docs/captures/` is named next to it.
- `unknown` — not found in the Windows software and not observed on hardware. Never guessed.

All offsets are **wire offsets** of the 64-byte report. The Windows code works on 65-byte buffers
whose first byte is the HID report ID (always 0), so a Windows index `hidData[n]` is wire offset
`n - 1`. Bytes not mentioned are zero.

## 1. Device identity

| Mode | USB VID:PID | Product string | Status |
|---|---|---|---|
| 2.4 GHz dongle | `413c:302d` | `Alienware AW620m Wireless Gaming mouse Dongle` | verified (ioreg, plan session) |
| USB cable | `413c:302e` | — | decompiled (`LightingDevice.predifinedAnimationDuplicateEntryFinderCallBack` checks `"0x302E"`; `DeviceConnectionDetector` treats only `12333` = 0x302D as wireless) |

The Windows plugin's own product ID (`deviceManager.PPid`) is embedded in every save packet
(§10), so the wired mouse gets `2e 30` where the dongle gets `2d 30`.

## 2. Transport

- Interface: the vendor-defined HID interface, usage page `0xFF00`, usage `1`
  (`MacroEngine.FindHidDeviceHandle(vid, pid, 65, 65, 1, 65280)` in `SettingsDevice.Start`). On the
  dongle this is interface 2. Report descriptor (verified, plan session):
  `06 00 ff 09 01 a1 01 09 02 15 00 26 ff 00 75 08 95 40 81 02 09 03 15 00 26 ff 00 75 08 95 40 91 02 c0`
  — one 64-byte Input report and one 64-byte Output report, no report IDs, no Feature reports.
- Write: `IOHIDDeviceSetReport(kIOHIDReportTypeOutput, reportID 0, 64 bytes)` — verified
  (`01-dongle-only-*.jsonl`): the dongle echoes within about 10 ms.
- macOS delivery: input reports arrive only with the run-loop API (`IOHIDManagerScheduleWithRunLoop`
  + per-device `IOHIDDeviceRegisterInputReportCallback`). With `IOHIDManagerSetDispatchQueue` no
  report was ever delivered, and registering a device callback after activation trips an IOKit
  assertion — verified 2026-09-17.
- Windows write path: plain
  `WriteFile` on the interface (`Alienware_Peripherals_Common.HidHelper.WriteData`). `SetFeature`
  exists in the helper but the AW620M plugin never calls it.
- Read: input reports arrive on the same interface. Windows reads with a 500 ms timeout
  (`HidHelper.ReadDataOverLapped(500, 65)`).
- Timing: Windows sleeps 7 ms before every write (5 ms for the button-map read), retries a command
  up to 6 times when no matching echo arrives within 500 ms (`MouseDevice.sendHid`).
- No handshake, unlock or session command exists. The first packet the plugin sends after opening
  is `c0 09` (RF link) followed by `c0 00` (device information).
- Mouse awake requirement — verified for reads (`01-dongle-only-status.jsonl`,
  `01-dongle-only-buttons.jsonl`): while the mouse is off or asleep the dongle itself answers
  `c0 09` and `c0 00`, and rejects commands that need the mouse (`c0 0a`, `c0 02`) at once with
  the failure echo `… 03 00 ec fa 0d`. Writes (`0x40`) in that state: not yet observed.
- macOS: opening the interface needs Input Monitoring (TCC `ListenEvent`); `IOHIDDeviceOpen`
  returns `kIOReturnNotPermitted` (0xE00002E2) otherwise. Verified in the AW620M-Battery project
  (node-hid) and expected for this app.

## 3. Packet framing

| Offset | Meaning | Status |
|---|---|---|
| `[0]` | family: `0x40` = write a setting, `0xC0` = read a value / unsolicited notification | decompiled (`MouseDevice.createCommon`) |
| `[1]` | subcommand | decompiled |
| `[2]` | payload length as declared by the sender (not always equal to the bytes that follow) | decompiled |
| `[3]` | always `0x00` | decompiled |
| `[4…]` | payload | decompiled |

Reply / echo (`MouseDevice.commonStatus`):

- The device answers every command with a report whose `[0]` and `[1]` equal the command's —
  verified. Reads carry their data from `[4]` on and put the payload length in `[2]`
  (`c0 09` → 1, `c0 00` → 0x20); writes echo the command.
- `[5] == 0xFA` marks a failure; `[6]` is the device's error code — verified. Known code:
  `0x0D` = the mouse is not linked to the dongle. A failure echo looks like
  `<cmd> <sub> 03 00 ec fa 0d`. Unknown first bytes (`00 …`, `01 …`) get the same failure echo.
- No checksum, sequence number or CRC.
- Unsolicited notifications use family `0xC0`: `c0 07` button events, `c0 09` link changes,
  `c0 0a` battery (all `decompiled`, `SettingsDevice.getKeyActionCallbackHid`). The AW620M-Battery
  project observed a `c0 0a` push about every 30 s (`unverified` here). With the mouse off the
  dongle sends nothing unsolicited (verified, 20 s passive capture `00-baseline-dongle-only.jsonl`).

Windows constants: `MouseDevice.maxRetries = 6`, `batteryCheckTimer = 5` (seconds).

## 4. Status, battery and RF link

### `c0 0a` battery status — decompiled (`MouseDevice.GetRFBatteryStatus`)

Request: `c0 0a 00 00 00 00` (length byte 0, two zero payload bytes).

Reply / push layout:

| Offset | Meaning |
|---|---|
| `[4]` | `1` = mouse linked to dongle |
| `[7]` | `1` = battery critical |
| `[10]` | battery percent |
| `[11]` | `0` idle, `1` charging, `2` or `3` quick charging |
| `[12]` | `1` = endurance mode on |

Open question (§14): the AW620M-Battery project reported the level at `[5]` and a link flag in
`[2]` (`0x09` linked / `0x08` dongle only) for the periodic push. The decompiled reader uses the
offsets above for both the reply and the push. `hidprobe listen` + `hidprobe status` decide.

An older reader, `MouseDevice.GetBatteryStatus`, sends `c0 0a 00 00 00` (one zero byte) and reads
the level from `[4]`; the plugin does not call it.

### `c0 09` RF link — decompiled (`MouseDevice.GetRFConnectionStatus`)

Request: `c0 09 00 00`. Reply and push: `[4] == 0xCC` means the mouse is linked. Verified for the
not-linked case: reply `c0 09 01 00 dd` (`01-dongle-only-rflink.jsonl`).
The plugin sends this once at start (`DeviceConnectionDetector` constructor) and reacts to the
push by refreshing the battery.

## 5. Device information and firmware version

### `c0 00` — decompiled (`MouseDevice.GetDeviceInformation`, struct `MouseDeviceInfo`)

Request: `c0 00 04 00 18 25 51 32` (a fixed 4-byte key).

Reply (60-byte struct starting at `[4]`):

| Offset | Field |
|---|---|
| `[4…7]` | firmware version, 4 bytes, shown as hex digits joined with `.` (`SettingsDevice.parseFirmwareVersion`) |
| `[8…9]` | product ID, little-endian |
| `[10]` | current profile number (0 = default, 1…5) |
| `[11]` | current report rate code (§7) |
| `[12]` | sensor snap (angle snapping) status |
| `[13]` | active DPI stage, 0-based |
| `[14…23]` | DPI stages 1…5, each UInt16 little-endian, **value = DPI / 100** |
| `[24]` | lift-off distance code (§11) |
| `[25…28]` | RF mouse firmware version |
| `[29…32]` | RF dongle firmware version |
| `[33]` | SKU color (0 dark gray, 1 white, 255 unsupported) |
| `[34]` | endurance mode (1 = on) |
| `[35]` | motion detection (1 = on) |

Sent at plugin start and after every DPI-button notification.

Verified with the mouse off (`01-dongle-only-info.jsonl`): reply `c0 00 20 00 00 03 00 00 2d 30 …`
with `[29…32] = 00 03 00 00` — dongle firmware `0.3.0.0` (matches USB `bcdDevice` 0x0300), product
ID `2d 30`, and zeros for every mouse-side field. Offsets `[4…9]` and `[29…32]` are confirmed; the
mouse-side fields need the mouse linked.

## 6. DPI

- Five stages, values 100…26000 in steps of 100 (`SettingsDevice` rounds to 100; 26000 from
  the settings UI `MouseSettingsUserControl`). Encoding: `DPI / 100` as UInt16 little-endian.
  X and Y are not separate (`DPInXY` keys).
- Write all stages and the active one — `MouseDevice.SetDpi`, decompiled:
  `40 06 0c 00 <active> 01 <s1 lo> <s1 hi> <s2 lo> <s2 hi> <s3 lo> <s3 hi> <s4 lo> <s4 hi> <s5 lo> <s5 hi>`
  Example (800/1600/3200/6400/12800, stage 2 active): `40 06 0c 00 01 01 08 00 10 00 20 00 40 00 80 00`.
- Change only the active stage — `MouseDevice.SetDpiLevel`, decompiled: `40 06 0c 00 <active> 00`.
- Read: §5 (`c0 00`).
- Persist: `saveSettings` (§10) after a stage write; the plugin sends it whenever polling, LOD,
  DPI values or modes changed. The active-stage write alone is not followed by a save.
- DPI button notification — decompiled (`SettingsDevice.getKeyActionCallbackHid`): push
  `c0 07 0a 00 …` with `[12]` = 66 or 71 for DPI up, `[13]` = 67 for DPI down. The plugin then
  re-reads `c0 00` to learn the new active stage.

## 7. Polling rate

`40 04 01 00 <code>` — decompiled (`MouseDevice.SetReportRate`, enum `ReportRate`):

| Code | Interval | Rate |
|---|---|---|
| 0 | 1 ms | 1000 Hz |
| 1 | 2 ms | 500 Hz |
| 2 | 3 ms | 333 Hz |
| 3 | 4 ms | 250 Hz |

Read back from `c0 00` `[11]`. Persist with `saveSettings`. There is no 125 Hz code.

## 8. Lighting

Three zones, each its own subcommand — decompiled (`MouseDevice.SetLogoLEDAnimation`,
`SetSideLEDAnimation`, `SetScrollBarLEDAnimation`; LED indexes in `SetAnimationToRespectiveLED`):

| Zone | LED index | Subcommand |
|---|---|---|
| Logo | 1 | `0x11` |
| Side strips | 2 | `0x12` |
| Scroll wheel | 3 | `0x13` |

`0x10` (`SetLEDAnimation`) exists in the plugin but nothing calls it for this mouse.

Packet: `40 <zone> 0c 00 <effect> <brightness> <tempo> <r1 g1 b1> <r2 g2 b2> <r3 g3 b3>`

- effect (`BacklitMode`): 0 off, 1 static color, 2 breathing, 3 morphing, 4 spectrum, 5 pulse,
  6 color wave, 7 static default blue.
- brightness: 0…100. AWCC sends 35 % of the requested value when its global dim is on.
- tempo (`BacklitTempo`): 0 low, 1 medium, 2 high. Ignored by effects 0, 1, 7.
- colors: effects 1/2/5 use color 1; 3 uses colors 1 and 2; 4/6/7 use none. AWCC's default blue
  is `00 b0 f0`.
- Before writing lighting the plugin selects the target profile (`40 03`, §10).
- Persist: `40 60 07 00 <pid lo> <pid hi> 00 01` (`MouseDevice.SaveLEDAnimation`), sent once after
  the zone writes when the user saves. Without it the change is live but lost on power cycle
  (expected; `unverified`).
- Read back: `unknown`. The device information block has no lighting fields.

## 9. Buttons

### Button IDs — decompiled (`MouseDevice.MouseButtonNames`)

| ID | Button |
|---|---|
| 1 | left |
| 2 | right |
| 3 | wheel click |
| 4 | side button 1 (back) |
| 5 | side button 2 (forward) |
| 6 | extra button 1 |
| 7 | extra button 2 |
| 8 | extra button 3 |
| 9 | DPI up |
| 10 | DPI down |
| 11 | Fn1 + left |

Which of 6…10 exist physically on the AW620M: `unknown` until the `c0 02` map is read (§14).

### Assign — `40 1a 07 00 <button> <function> 00 <repeat> <keyType> <key1> <key2>` (`MouseDevice.SetButton`)

Function codes (`MouseButtonFunction`):

| Code | Meaning | Extra bytes |
|---|---|---|
| 0 | disabled | — |
| 1…40 | run macro slot n | — |
| 64 | mouse function | `key1`: 1 left, 2 right, 3 middle, 4 back, 5 forward (`MacroDevice.setKeyActionsEntryProcessorCallBack`) |
| 65 | next profile | — |
| 66 | DPI up | — |
| 67 | DPI down | — |
| 68 | sniper (hold) | — |
| 69 | Fn1 | — |
| 70 | Fn2 | — |
| 255 | factory default | — |

`repeat`: 0 once, 224 while pressed, 225 toggle, 1…223 repeat count (only for macros).

### Keyboard keys — macro slot (`MouseDevice.WriteMacroData`, `SetMacroKey`)

AWCC has no direct "send key" function; a keystroke is stored as a macro in the slot whose
number equals the button ID, then the button is assigned function code = slot.

Row packet: `40 <0x1f + slot> <len> <page> <10 × 6-byte actions>`; first page always declares
`len = 60`. Actions:

- Action `[0]` type: 0 mouse, 1 keyboard, 2 consumer. `[1]` modifier bitmap (bit 0 L-Ctrl,
  1 L-Shift, 2 L-Alt, 3 L-GUI, 4 R-Ctrl, 5 R-Shift, 6 R-Alt, 7 R-GUI). `[2]` HID usage 1,
  `[3]` HID usage 2, `[4…5]` delay ms little-endian.
- The first action is a header: `[0]` = number of following actions, `[2…5]` = their byte size.
- A keystroke is `header, press (modifiers + usage), release (all zero, delay 250)`.
  Example, F13 (usage 0x68) on side button 2 (slot 5):
  `40 24 3c 00 02 00 0c 00 00 00 01 00 68 00 00 00 01 00 00 00 fa 00`
- Then `40 1a 07 00 05 05 00 00 00 00 00` and the save with slot 5 (§10).

### Read — `c0 02 00 00 00` (`MouseDevice.GetKeyMapIndexTable`)

Reply `[4…33]`: function code per button ID (index 0 = button 1). Windows reads it with a 5 ms
pre-delay. Macro slot contents can be read with `c0 <0x20+slot> 04 00` (`GetMacroSlotData`), not
needed by this app.

### Button notifications — `c0 07` push

`[4…13]` holds `0xB0` at position `button-1` while a button with function 0 (disabled) is held;
all zero on release. DPI up/down markers in `[12]`/`[13]` (§6).

## 10. Onboard profiles and saving

- Select: `40 03 01 00 <profile>` — `MouseDevice.SetCurrentProfileNumber`, profile 0 = default,
  1…5 (`ProfileNo`). Windows selects profile 1 before every settings batch and every lighting or
  button write; the app does the same.
- Save (`MouseDevice.SetDeviceInformation` / `SaveLEDAnimation` / `SaveMacroDataToMemory`):
  `40 60 07 00 <pid lo> <pid hi> <profileFlag> <lightingFlag> <buttonFlag> <slot> <slot>`
  - settings (DPI stages, polling, LOD, modes): `40 60 07 00 2d 30 01 00 00 00 00`
  - lighting: `40 60 07 00 2d 30 00 01`
  - button: `40 60 07 00 2d 30 00 00 01 <slot> <slot>` (slot 0 when no macro was written)
- Profile count / names / read: `ProfileDevice` returns failure for everything — `unknown`.

## 11. Power and sensor settings

- Lift-off distance: `40 07 01 00 <code>`, codes 2 (low) and 6 (high) — decompiled
  (`SettingsDevice` "LOD"). Read from `c0 00` `[24]`.
- Endurance mode: `40 15 01 00 <0|1>`; motion detection: `40 16 01 00 <0|1>` — decompiled.
- Sleep timer: enum exists (`SleepTimer`: off, 10, 15, 30, 45, 60, 90 min) but no command
  writes it — `unknown`.
- Sensor calibration: `40 08 01 00 02` starts it, `c0 08 00 00` polls (`[4]`: 0 finished,
  1 running, 2 timeout, 3 fail) — decompiled, never used by the app.

## 12. Never send

The tools refuse these unless `--i-know` is given; the app never sends the first three at all.

| Packet | Why |
|---|---|
| anything whose `[0]` is not `0x40`/`0xC0` | could be a bootloader or pairing command (no override) |
| `40 62 08 00 36 31 18 38 27 98 10 94` | factory reset (`MouseDevice.ResetDefaults`); only from the app's confirmed "Reset" action |
| `40 08 …` | sensor calibration |
| `40 20…47 …` | macro slot rows (the app writes them only for its own keyboard assignments) |
| `40 15`, `40 16`, `40 07` | power/sensor modes |
| firmware update | done by a separate updater (`SnowMouseFirmwareUpdater`, bootloader modes `BootloaderWired`/`BootloaderWireless`); not part of this protocol and never implemented |
| pairing | not found in the plugin — `unknown`, never sent |

## 13. Evidence index

| Topic | Assembly · type · member |
|---|---|
| framing, retries | `AW620M_VID_413C_PID_302D.dll` · `MouseDevice` · `createCommon`, `finlizeCommon`, `commonStatus`, `sendHid` |
| battery | same · `GetRFBatteryStatus`, `GetBatteryStatus`; `SettingsDevice.getKeyActionCallbackHid` (push) |
| RF link | same · `GetRFConnectionStatus`; `DeviceConnectionDetector` |
| device information | same · `GetDeviceInformation`, struct `MouseDeviceInfo`; `SettingsDevice.parseFirmwareVersion` |
| DPI | same · `SetDpi`, `SetDpiLevel`; `SettingsDevice.settingsEntryProcessorCallBack` |
| polling | same · `SetReportRate`, enum `ReportRate` |
| lighting | same · `SetLogoLEDAnimation`, `SetSideLEDAnimation`, `SetScrollBarLEDAnimation`, `SaveLEDAnimation`, enums `BacklitMode`/`BacklitTempo`; `LightingDevice` |
| buttons | same · `SetButton`, `SetMacroKey`, `WriteMacroData`, `GetKeyMapIndexTable`, enums `MouseButtonNames`/`MouseButtonFunction`; `MacroDevice.setKeyActionsEntryProcessorCallBack` |
| profiles, save | same · `SetCurrentProfileNumber`, `SetDeviceInformation`, `SaveMacroDataToMemory` |
| transport | `Alienware_Peripherals_Common.dll` · `HidHelper` |

## 14. Open questions

1. Battery push layout: `[10]` (decompiled) versus `[5]` (AW620M-Battery). Needs `hidprobe listen`.
2. Which button IDs 6…10 the AW620M reports in `c0 02`, and what the factory map looks like.
3. Reads are rejected with `fa 0d` while the mouse sleeps (answered). Still open: are `0x40` writes
   rejected the same way?
4. Whether lighting writes persist across a dongle re-plug without `40 60`.
5. Error codes in `[6]` after `0xFA`.
6. Sleep timer command.
