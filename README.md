# omarchy-yogabook-9i

Virtual input and speaker fix for the **Lenovo Yoga Book 9i (14IAH10, 2025, machine type 83KJ)** on
[Omarchy](https://omarchy.org): the bottom screen becomes a **haptic touchpad** when the
keyboard lies on it, and a **haptic on-screen keyboard** when it does not, just like on
Windows. It talks to the laptop's touch controller the way Lenovo's own software does,
worked out from USB captures; no firmware is changed.

> **Full disclosure: 100% vibe coded.** The reverse engineering and all the code were
> done by an AI coding agent (Claude Code), steered and tested by hand on one 9i.

![The on-screen keyboard with its touchpad on the bottom screen](docs/on-screen-keyboard.png)

## What you get

**Keyboard on the top half of the bottom screen**: a virtual touchpad below it
- cursor, tap, two-finger scroll, and haptic **left and right click buttons** along its
  bottom edge (click and drag works too)
- an outline on screen; the rest of the bottom screen stays black (OLED pixels off)

**Keyboard off the screen**: the haptic on-screen keyboard
- **eight fingers** (both hands) on the bottom screen open it; the close key (top right)
  closes it
- a tap you can feel per key, typed by the touch controller itself
- keys light up under your fingers; Shift shows the shifted characters, Fn the F-keys;
  a Caps Lock lamp
- **sticky modifiers**: tap Shift/Ctrl/Alt/Super for the next key, tap twice to lock,
  Shift twice for Caps Lock
- three layouts: with a touchpad under the keys (like Windows), or the keyboard alone at
  the top or the bottom of the screen; windows make room for it, and the mouse pointer
  skips the keys
- or **the touchpad alone**: the rest of the bottom screen stays an ordinary screen for
  windows, finger and pen. Buttons beside the touchpad add the keyboard or put the
  touchpad away. In a bottom corner (handy for a thumb with the laptop upright) or
  dragged anywhere with its drag button it lies see-through over the windows, and the
  pointer clicks straight through it. One button folds it away to a small tab on the
  screen edge that brings it back
- **a pull tab** on the keyboard at the bottom: pull it down and the keyboard slides
  away, pull it up and the touchpad comes in under it (the full layout). There a grip
  above the top row of keys pulls it back down to the keyboard alone, and a button
  beside the touchpad does the same. With the keyboard away, the keyboard tab at the
  bottom edge pulls it up again
- **dictation buttons**: two buttons at the foot of the screen, no keyboard. The left
  one sends `XF86Launch4` (bind it to start and stop dictation), the right one is Enter
- the on-screen keyboard goes away while the laptop is turned (book mode, upside down)
  and comes back when it is upright again
- dims to faint outlines after 30 s (OLED burn-in); the touch that wakes it types nothing

**Rotation**: both screens rotate together with the accelerometer (laptop, upside down,
book mode), and pen and touch follow. Super+Shift+Alt+R locks rotation if you bind it (see
below).

**Yoga mode**: the top screen shows the same picture as the bottom one, upside down, for
whoever sits across from you. `yogabook-rotate yoga on|off|auto`; `auto` turns it on by
itself while the laptop stands as a tent (hinge past flat) and off again afterwards.

**Tablet posture**: folded all the way round (hinge at 360 degrees), the screen that
faces down goes off, with its pen and touch, and its workspaces move to the screen that
faces up, which rotates by its own tilt sensor. Turn the tablet over and the screens
swap; open it again and everything goes back.

**Speakers that sound right**: out of the box Linux takes this laptop's audio for a
Legion gaming laptop, and the speakers lose nearly everything above 4 kHz: muffled, like
someone talking in a box. One driver option fixes it (measured flat to 16 kHz again, and
fuller bass); it takes effect after a reboot. Want only this? Copy
[`audio/yogabook-audio.conf`](audio/yogabook-audio.conf) to `/etc/modprobe.d/` and
reboot.

**Bar panel** (keyboard icon): what the bottom screen shows while the keyboard is off it
(free, touchpad, keyboard, both), haptics strength (off, light, medium, strong) and the
rotation lock. It works like Omarchy's own panels: keyboard navigation, the mouse wheel
on the icon sets the haptics, right click turns the on-screen keyboard on or off, and
`omarchy-shell daan.yogabook toggle` opens it from a key binding. The settings key of
the on-screen keyboard opens it too.

## Requirements

- Omarchy with its kernel: the keyboard position comes from the `lenovo-yb9-kbdock`
  driver it ships.
- Lenovo's layout file for the touch controller, for the on-screen keyboard. It can not
  be distributed here (it is encrypted for the controller, so no own version either).
  `onscreen-kbd/fetch-layout` (run by the installer) copies it from the Windows partition
  that came with the laptop (read only), or, without Windows, takes it from Lenovo's own
  "YogaBook9 Solutions" installer on download.lenovo.com (885 MB download, checksums
  verified, only the one 39 KB file is kept). Without it everything except the on-screen
  keyboard works.
- Only the US layout is drawn (the keys type whatever layout you use).

## Install

```bash
git clone https://github.com/dweddepohl/omarchy-yogabook-9i ~/.local/share/omarchy-yogabook-9i
~/.local/share/omarchy-yogabook-9i/install.sh
```

Then **log out and back in once** (libinput reads its quirks at login).

The installer asks for sudo. It installs packages (`python-evdev clang bpf socat jq
iio-sensor-proxy innoextract inotify-tools`), gets the layout file (see above), installs two system services and
a udev rule, links the commands into `~/.local/bin` and the two shell plugins into
`~/.config/omarchy/plugins`, puts the widget on the bar and adds
`yogabook-rotate daemon` to `~/.config/hypr/autostart.lua`. Keep the clone: the links
point into it, so `git pull` updates the scripts and plugins (run `install.sh` again
after an update of the service).

Rotation lock, the touchpad and the on-screen keyboard on keys, in `~/.config/hypr/bindings.lua`
(none of these clash with Omarchy's own bindings):

```lua
o.bind("SUPER + SHIFT + ALT + R", "Toggle rotation lock", "yogabook-rotate lock toggle")
o.bind("SUPER + SHIFT + ALT + T", "Toggle virtual touchpad", "yogabook-osk touch")
o.bind("SUPER + SHIFT + ALT + K", "Toggle on-screen keyboard", "yogabook-osk keys")
o.bind("SUPER + CTRL + SHIFT + F", "Spread window over both screens", "yogabook-rotate span toggle")
```

T and K each add or remove their part on the bottom screen: both together is the full
keyboard-with-touchpad layout, K alone puts the keyboard where it was last put (top or bottom).

Uninstall: `./uninstall.sh` (packages and `/etc/yogabook-touchpad.conf` stay).

## Settings

| What | How |
|---|---|
| Haptics strength | bar panel, or `yogabook-haptics 0-3` |
| On-screen keyboard on/off, layout | bar panel, or `yogabook-osk on\|off\|toggle`, `yogabook-osk mode touchpad\|top\|bottom\|pad\|pad-left\|pad-right` (`pad` = the touchpad alone; `pad@x,y` = dragged there), `yogabook-osk collapse`, `yogabook-osk touch\|keys` |
| Touchpad area, button strip height | `/etc/yogabook-touchpad.conf`, then `sudo systemctl restart yogabook-touchpad` |
| Rotation | `yogabook-rotate status`, `yogabook-rotate lock on\|off\|toggle` |
| Yoga mode (top screen mirrors the bottom one, upside down) | `yogabook-rotate yoga on\|off\|auto\|toggle\|status` |
| One window over both screens (full height upright, full width in book mode) | `yogabook-rotate span on\|off\|toggle\|status` |

## How it works

| Part | Where | What it does |
|---|---|---|
| `yogabook-touchpad` | `touchpad/`, root service | Reads the bottom touchscreen (or the controller's touchpad report), creates the virtual touchpad with uinput, drives the controller over its serial port: touchpad and keyboard modes, haptics, keep-alive, re-init after suspend. In keyboard mode it passes the controller's keyboard through a virtual one (sticky modifiers) and tells the overlay which keys are touched. Runs without capabilities. |
| `yogabook-input-mode` | `input-mode/`, root service | Publishes whether the last input was touch (finger or pen) or a key on a physical keyboard (which device spoke, never what it said). With it the bottom screen shows a small keyboard tab while an app has a text field active (asked from fcitx5) and you work by touch or pen; pull it up and the keys come with it. |
| `yb9-report80` | `haptics/hid-bpf/` | A HID-BPF fixup that declares the controller's undocumented touchpad report, so the kernel passes it on. Loaded at boot and whenever the device reappears. |
| libinput quirks | `onscreen-kbd/` | With the keyboard off, the laptop is in tablet mode and libinput would switch off the controller's keyboard and the virtual touchpad. |
| `daan.yogabook` | `plugins/`, bar widget | The settings panel. |
| `daan.yogabook-blackout` | `plugins/`, shell service | Draws the on-screen keyboard, the touchpad outline and its buttons on the bottom screen, and blacks out the rest of the covered part. |
| `yogabook-rotate` | `bin/` | Rotation, keyboard dock positions, pen and touch mapping. |
| speaker fix | `audio/`, `/etc/modprobe.d/` | The kernel picks the Realtek fixup for PCI SSID 17aa:3813, which belongs to a Legion 7i; `hda_model=alc287-yoga9-bass-spk-pin` gives the codec the speaker routing of its Yoga siblings instead. The proper fix is a codec-SSID quirk (17aa:390b) in the kernel. |

The controller's serial protocol (`OSKP` frames) as far as it is known:
[`haptics/PROTOCOL.md`](haptics/PROTOCOL.md). `haptics/yb9-haptics` is a small tool to
talk to it by hand; `haptics/research/` holds the scripts used to work it out.

Logs: `journalctl -u yogabook-touchpad`.

## Not working (yet)

- Touches in the empty area beside the on-screen keyboard's touchpad do not wake a dimmed
  keyboard (the controller does not report them); a key or the touchpad does.
- The eight fingers that open the keyboard also reach the app under them as touches.
- Other models and other keyboard layouts are untested.

## Credits

- **Dave Carey** for `lenovo-yb9-kbdock`, the kernel driver that reports where the
  keyboard lies; everything here starts from it.
- [Omarchy](https://omarchy.org) and its shell, which make plugins like these easy to
  write.

## License

MIT, except `haptics/hid-bpf/yb9-report80.bpf.c`, which is GPL-2.0 as the kernel requires
for HID-BPF programs. Not affiliated with Lenovo; Lenovo's layout file is not included.
