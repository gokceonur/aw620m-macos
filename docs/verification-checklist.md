# Verification checklist (real hardware)

Run in order. Every step that changes something is followed by a restore. Record captures in
`docs/captures/` and flip the matching rows of `docs/protocol.md` to `verified`.

Before starting: wake the mouse, photograph the current lighting, note the active DPI stage and
close any other AW620M tool (a node-hid daemon holds the interface exclusively).

## 0. Baseline

- [ ] `swift run hidprobe list` → one `413c:302d` (or `302e`) line with usage page `ff00`, 64 in / 64 out.
- [ ] `swift run hidprobe listen --seconds 90 --out docs/captures/00-baseline.hex` → periodic `c0 0a`
      push; note its cadence and which offset holds the battery percent (§14 question 1).
- [ ] Press the DPI button during the listen → `c0 07` push with `[12]`/`[13]` markers.
- [ ] Switch the mouse off/on → `c0 09` push (`[4]` = `cc` when linked).

## 1. Read-only queries (golden state)

- [ ] `hidprobe status --out docs/captures/01-readback-status.hex`
- [ ] `hidprobe rflink --out docs/captures/01-readback-rflink.hex`
- [ ] `hidprobe info --out docs/captures/01-readback-info.hex` → firmware, DPI stages, polling; matches AWCC's values if known.
- [ ] `hidprobe buttons --out docs/captures/01-readback-buttons.hex` → function codes; note which IDs exist.
- [ ] Compare `status` with `battery.js` from the AW620M-Battery project at the same moment.

## 2. Lighting (reversible, visible)

- [ ] `hidprobe send 40 03 01 00 01` (select profile 1)
- [ ] `hidprobe send 40 11 0c 00 01 64 01 ff 00 00` → logo turns red. Then brightness 20, then breathing.
- [ ] Restore: write the photographed look back, then `hidprobe send 40 60 07 00 2d 30 00 01` only if the original was saved.
- [ ] Re-plug the dongle: does the unsaved preview survive? (§14 question 4)

## 3. DPI

- [ ] Change a stage that is not active (from the `info` readback) with `40 06 0c 00 …`, switch to it with
      `40 06 0c 00 <n> 00`, feel the pointer speed, switch back, restore the original values.
- [ ] `hidprobe info` after a physical DPI button press shows the new active stage.

## 4. Polling

- [ ] `hidprobe pollrate --seconds 5` at 1000 Hz → median ≈ 1 ms.
- [ ] `hidprobe send 40 04 01 00 01` → `pollrate` ≈ 2 ms; then `40 04 01 00 00` and re-measure.

## 5. Buttons (last)

- [ ] Forward button → F13: `hidprobe script` with the macro row, `40 1a 07 00 05 05 …` and the save;
      confirm in a text field; restore with `40 1a 07 00 05 ff …` + save. Never touch button 1.
- [ ] Media key row: `hidprobe script docs/captures/10-consumer-macro-row.txt --i-know --record …` writes a
      consumer action into spare slot 40 and reads it back. Then the press test of §7.

## 6. Profiles

- [x] Button maps are separate per slot (`09-slot-readback.jsonl`): slot 1 `41 41`, slot 2 `42 43`.
- [ ] `40 03 01 00 02`, `info` shows profile 2; change one stage; back to 1; `info` shows the old values.
      This answers whether the slots also hold separate DPI data (`docs/protocol.md` §10). The app works in both cases.
- [ ] Same for lighting, by eye: on profile 2 set the logo to a new color with `40 11 …`, select 1, select 2.
      Does the logo come back in the new color without any lighting write?
- [ ] Same for macro rows: write a key to one slot on profile 1, select 2, read the slot with `c0 <0x20+slot-1> 04 00`.
- [ ] Only after 1–5 are green: Apply from the app with values identical to the golden readback.

## 7. App

- [ ] Popover: click each of the five profiles (or ⌘1…⌘5). The mouse lights change to the profile's
      colors; the check mark moves; the DPI row shows the profile's stages.
- [ ] Settings: give two profiles different DPI stages, colors and a key on the forward button; Apply
      each; switch back and forth from the popover; pointer speed, colors and the key follow.
- [ ] Settings: edit something, click another profile without Apply. The mouse switches at once, a dot
      stays on the first profile. Go back: the edit is there, and the mouse shows its light.
- [ ] Settings: change a color, press ⌘Z. The mouse goes back to the old color. ⇧⌘Z brings the new one.
- [ ] General: turn on the shortcuts, press ⌃⌥2 in another app. The mouse switches and the note shows.
      Let the mouse sleep, press ⌃⌥3, move the mouse: the profile arrives.
- [ ] `open aw620m://profile/next` switches the mouse. `open aw620m://dpi/1` changes the pointer speed.
- [ ] Export all profiles, quit, move `settings.json` away, start, import the file, Apply. Colors, keys
      and names are back.
- [ ] Assign "Next profile" to a button, press it: the mouse switches at once. Does the popover follow
      at once (then the mouse pushes `c0 07` for function 65) or only within 30 s? Record with
      `hidprobe record` while pressing.
- [ ] Assign "Previous profile" to a button, Apply, press it: the app switches one profile back
      (from profile 1 to profile 5). This needs the `c0 07` push with `0xB0`, which was only seen
      in the decompile. With the app closed the button does nothing.
- [ ] Assign "Media key → Volume up" to a side button, Apply, press it: the macOS volume overlay
      shows. This answers whether the firmware carries out consumer actions (`docs/protocol.md` §9).
      Also try Play / Pause with a player open. `hidprobe keys` prints the raw report (ID 2).
- [ ] "Copy to all profiles…", then switch through the profiles: the profile buttons work in each.
- [ ] Quit and relaunch: names, colors and the active profile are still there.

- [ ] `scripts/run.sh`: menu bar shows the percentage within 2 s; unplug → icon changes within 1 s; plug → recovers without relaunch.
- [ ] `scripts/reset-tcc.sh` + relaunch: prompt once; deny → explanation view; grant in System Settings → recovers.
- [ ] DPI tab: a click on a stage number changes the pointer speed; a physical DPI button updates it.
- [ ] DPI tab: type `1850` into a stage field. The field shows `1850` while you type and `1900` after
      Return or Tab. Apply is enabled before Return.
- [ ] Lighting tab preview shows live; Apply survives a power cycle.
- [ ] Buttons tab: back → F13 lands in the test area.
- [ ] Sleep: edit something, let the mouse fall asleep. The edit stays and Apply is off; after moving
      the mouse, Apply works and writes the edit.
- [ ] Sleep: pick a color while the mouse is off. It shows on the mouse a moment after it is back.
- [ ] Press the physical DPI button: the note on screen names the new stage. Try it in a full-screen app.
- [ ] Apply a DPI change in the app: no note shows up for it.
- [ ] Apps tab: give an app a profile and switch to it with ⌘Tab. The mouse changes after about a
      second and changes back in the next app. ⌘Tab quickly through it: nothing changes.
- [ ] Put the Mac to sleep and wake it. Battery and profile are right within a few seconds.
- [ ] Mouse tab: after a day of use, the chart has data and the estimate is plausible.
- [ ] Buttons tab: press the side buttons and the wheel. The drawing selects them.
- [ ] The color of the shell in the drawing matches the mouse (`c0 00` `[33]`, `docs/protocol.md` §5).

## Never

Firmware update, bootloader, pairing, and any packet whose first byte is not `40`/`c0`.
