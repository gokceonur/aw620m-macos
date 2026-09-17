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

## 6. Profiles

- [ ] `40 03 01 00 02`, `info` shows profile 2; change one stage; back to 1; `info` shows the old values.
- [ ] Only after 1–5 are green: Apply from the app with values identical to the golden readback.

## 7. App

- [ ] `scripts/run.sh`: menu bar shows the percentage within 2 s; unplug → icon changes within 1 s; plug → recovers without relaunch.
- [ ] `scripts/reset-tcc.sh` + relaunch: prompt once; deny → explanation view; grant in System Settings → recovers.
- [ ] Popover DPI picker moves the pointer speed; physical DPI button updates the picker.
- [ ] Lighting tab preview shows live; Apply survives a power cycle.
- [ ] Buttons tab: back → F13 lands in the test area.
- [ ] Sleep: with the mouse asleep, Apply shows "move the mouse"; after moving it, Apply succeeds.

## Never

Firmware update, bootloader, pairing, and any packet whose first byte is not `40`/`c0`.
