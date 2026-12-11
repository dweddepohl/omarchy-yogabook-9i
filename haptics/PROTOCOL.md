# Haptics reverse engineering — status 2026-12-11

## Transport
OSKP frames over the CDC-ACM data interface (3-6:1.1, bulk OUT ep 0x01 / IN 0x81) = `/dev/ttyACM0`.
Writes work from Linux (the HID haptics interface 1.5 / report 65 does NOT: its OUT endpoint is never drained).
Frame: `"OSKP"` + u16le payload length + payload; payload[0] = command id.
The controller answers the first keepalive after (re)open with `0x75` (8 bytes).

## Commands seen in the Windows captures
| id | dir | meaning (confidence) |
|---|---|---|
| 0x20 `01 00` | out | keepalive / "PingMCU", ~1/s (high) |
| 0x28 `en lvl` | out | haptic intensity: 00 00 off, 01 01..01 03 low..high (very high) |
| 0x31 (48 B) | out | `SendRectToMCU`: touchpad frameRect, LButton, RButton, noteRect + 2 small squares, u16le px of the 2880x1800 bottom panel (high) |
| 0x4a (28 B) | out | two rects (0,0)-(1440,1100) and (1441,0)-(2880,1100): `SetKBRectToMCU` l/r? used around intensity test (medium) |
| 0x25 `01`/`00` | out | some mode on/off, sent in bursts while touching (unknown) |
| 0x71/0x95/0x96 | in | touch reports (coordinates) — only arrive once the MCU is in OSK/touch mode |
| 0x77 (38 B) | in | press (…01…) then release (…00…) ~70 ms later, after 0x4a + 0x25 01 (medium: "key hit" event) |

## Linux experiments (none produced haptics)
1. 0x28 01 03 alone (+keepalive).
2. Capture-1 replay: 0x31 touchpad rect + 0x28 01 03 + keepalive 60 s, tapping the touchpad.
3. Intensity replay: 0x28 + 0x4a + 0x25 01 + keepalive, tapping the upper bottom screen.
4. Same with the all-zero 0x31 first.
In all cases the MCU sends **no** 0x71/0x77 back while touched, unlike Windows.

## Missing: startup initialisation (never in the captures)
Strings in `C:\Program Files\Lenovo\YB9App\` (YB9.Service.exe, YB9.PhantomKB.exe, YB9.TouchPad.exe):
`CPyxisServiceCenter::InitMCU`, `EnablePanelTouch - Panel:%d, Enable:%d`, `EiSetScreenMode`,
`SendScreenInfoToMCU bX/bY/cX/cY`, `SendScreenOriToMCU oriB/oriC`, `TouchPadSetMcuTouchMode`,
`[InitOSKParamOnMCU] - Start enter detecting 8 mode`, `Blob file loaded in MCU` (GraphicsOsk/BIN/{S,M,L}/*.bin,
`send candidates binary data to MCU`), `MainWindow::SetVibrationSwitch`.

## Next step
Windows capture of a cold start of the Lenovo software: start USBPcap, then restart the YB9 service and
the YB9.TouchPad / YB9.PhantomKB processes, dock the keyboard on top, click, change intensity.

## Findings 2026-12-11

- `init` (Windows service-start sequence) wakes the MCU: reply `0x50` with the firmware string.
- `blob` uploads `GraphicsOsk/BIN/M/US.bin` with cmd `0x10`: `[type 0x10][u16 idx][u32 total][498 bytes]`,
  per `SendBinaryDataToMCU` in YB9.PhantomKB.exe. After that the firmware string reads
  `Lighter_US_KBD_1.0.1`.
- **Haptics work** with `0x31` rects + `0x25 01` (x9) + `0x28 01 03`, refreshed by `0x20 01 00` keepalives.
  `0x31` = 4 rects (u16 x0,y0,x1,y1, bottom-screen pixels 2880x1800) + 1 byte + 1 rect.
  Rect 0 = touchpad frame, 1 = left button, 2 = right button. Haptics fire only inside button
  rects and only if the frame rect is set. Buttons covering the whole frame = haptic tap everywhere.
- Side effect: touches inside the frame are no longer reported on HID (hidraw3 report 56):
  920 contacts before, 2 during, 277 after. The cursor dies. Nothing comes back over serial either.
- Reset: `0x25 00` + an all-zero `0x31` (`...04...`) restores normal touch.
- Open question: how does YB9.TouchPad.exe get the touch data back in this mode?
- Tiny frame rect in a corner + buttons over the touchpad: no haptics and still no touch (0x25 01 mutes the
  whole bottom screen on HID). No touch data over serial in this mode either, even after full init.
- `yb9-haptics demo <0-3> [secs]`: init + rects + mode + intensity, then reset. Verified 2026-12-11:
  intensity 0 = no tap, 3 = tap. **Briefing goal (off + high under Linux, no Windows) reached.**
- Not solved: having cursor and haptics at the same time. No mouse/PTP HID collection exists; Windows must
  get the touches back another way (YB9.TouchPad.exe: "HidGraphicsTouchPadTrigger", raw input).

## Touch data in touchpad mode: HID report 80 (2026-12-11)

- Found in the Windows captures (`USB capture intensity.pcapng`, dev 3 ep 0x84): while `0x25 01` is active
  the MCU sends **report id 80 (0x50), 32 bytes, ~170 Hz** on the touchscreen interface 1.3.
  Report 80 is *not* in the interface's report descriptor, so Linux hid-core drops it before hidraw.
- Seen on Linux via usbmon (`experiments/usbmon80.py`): 1191 contact frames during swipes with Lenovo's layout.
- Layout (so far): `50 [flags] [x u16] [y u16]` per contact, apparently 5 contacts x 5 bytes (bytes 1-25),
  bytes 26-27 scan time, 28-29 counter, 30 = 01, 31 = 04 when idle / 00 when touched.
  flags 0x07 = touching. Coordinates are bottom-screen pixels (2880x1800).
- Haptics fire in the button rects only; touches inside a button rect give a single contact frame,
  touches in the rest of the frame stream as movement. Lenovo's layout (`lenovo_rects.py`) = taps on
  bottom-left/right clicks, movement elsewhere (user confirmed).
- Next: make report 80 visible without usbmon, e.g. a runtime HID-BPF report-descriptor fixup that
  declares report 80, then let the virtual touchpad read it.
- 2026-12-11: `hid-bpf/yb9-report80.bpf.c` (rdesc fixup, appends a vendor collection with report 80,
  31 bytes) loaded via bpftool: report 80 now arrives on /dev/hidraw3 (292 contact frames during a
  20 s swipe test). Touch, pen and virtual touchpad keep working (user confirmed).
- 2026-12-11: report 80 decoded: per contact `[flags][x u16][y u16]` x5, flags bit0 valid, bit1 tip,
  bits2+ contact id; byte 31 bit1 = left button, bit2 = right button (touches in the button strip are
  consumed by the MCU). Integrated in touchpad/yogabook-touchpad (McuBridge, TOUCHPAD_HAPTICS=1..3):
  cursor, scroll, tap and haptic left/right click buttons all work (user confirmed). Button dividers
  drawn by the blackout plugin (6th field in the state file).

## On-screen keyboard mode (2026-12-11, keyboard off the screen)

- Layout blob matters: `BIN/L/US.bin` (39616 B) gives firmware string `Standard_KBD_1.0.2` (as Windows);
  `BIN/M/US.bin` is the compact "Lighter" variant. Blobs are SCBT containers (encrypted/compressed).
- Activation as Windows (experiments/kbd_test.py): init, keepalive, 0x31 x2, `0x25 01` x9, `0x28 01 03`,
  `0x4a 00000000 a005 4c04 a105 0000 400b 4c04 a005 a005` (= halves 0,0-1440,1100 and 1441,0-2880,1100:
  the keyboard sits in the top 1100 px of the bottom panel, by the hinge).
- Result: haptic taps on keys, and the MCU **types real keys itself** on its HID keyboard interface
  (event5 "INGENIC Gadget Serial and keyboard Keyboard"): 122 key events incl. space, alt, meta, enter.
- Serial events seen: 0x71 = up to 8 finger positions (the 8-finger "open keyboard" gesture), 0x76 =
  key rect + state (x,y,w,h u32), 0x77 = key press/release (Windows), 0x9f/0xa0 = ?, 0x95/0x96 = touch.
- Typing did not reach any app: udev tags the 17ef:6161 keyboard `ID_INTEGRATION=internal`, and libinput
  suspends internal keyboards while the dock switch reports tablet mode (keyboard off the screen).
  `onscreen-kbd/yogabook.quirks` (AttrKeyboardIntegration=external, /etc/libinput/local-overrides.quirks)
  fixes it in a fresh libinput context (debug-events: 200+ key events in tablet mode). Hyprland needs a
  re-login to load quirks.
- Layout orientation is right: by the hinge = top row (Esc, Backspace), halfway down = bottom row
  (Ctrl/Shift left, arrows right). Lenovo's layout has Win+H (dictation) on a key.
- 2026-12-11 after reboot: the quirk works. Typing on the bare bottom screen in MCU keyboard mode reached
  apps (user typed text into Claude Code). HID-BPF autoload at boot confirmed (hid_id 0x1a).
  The MCU forgets the layout blob across a reboot: upload BIN/L/US.bin before keyboard mode.
- Key map measured by swiping (experiments/keymap_rec.py): 0x76 = `76 [u32 counter][state 1/0]
  [u32 x][u32 y][u32 w][u32 h] 25800100 ...`, one per key entered/left, also while sliding. Result:
  onscreen-kbd/layout-us.json (82 keys, bottom-panel px; preview PNG). Rows: top y40 h100 (pitch 158),
  then y150/330/510/690 h170 (key 180 + 10 gap), bottom y870 h190 with half-height up/down arrows.
  Top row: Esc, mute, vol-, vol+, mic, bright-, bright+, Super+P, Super+I, Super+L, 4 keys sending nothing,
  Delete, 2 unobserved. Bottom: Ctrl, Fn (no output), Super, Alt, Space, AltGr, Super+H (dictation), arrows.

## On-screen keyboard: findings 2026-12-11 (afternoon)

- `0x77` is not "Windows key": it is an *app key*, a key the MCU layout reserves for
  Lenovo's app: `77 [u32 n][id][state][u32 x][u32 y][u32 w][u32 h]`. Ids seen:
  `0x3c` settings (2550,40 148x100) and `0x3d` close keyboard (2708,40 148x100).
- Top row: 16 MCU keys, x 22..2392 pitch 158. Fn only works while held (MCU-side, sends
  nothing itself): Esc, F1-F9 over the media keys, then F10, F11, F12, Insert, SysRq; the
  five keys before Del type nothing without Fn. The mic key sends KEY_UNKNOWN (remapped to
  KEY_MICMUTE by yogabook-touchpad).
- Mode switches need no start-up sequence (Windows: only 0x4a / 0x25 01 / 0x25 00 per
  keyboard session); the sequence is needed once per boot and after suspend.
- 0x4a with an offset region (y0 = 700) moves the whole keyboard to the user's end.
- libinput suspends "internal" keyboards and touchpads in tablet mode; see
  onscreen-kbd/yogabook.quirks.
