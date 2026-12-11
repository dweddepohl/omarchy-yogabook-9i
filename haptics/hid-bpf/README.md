# yb9-report80 (HID-BPF)

Declares the MCU's undocumented touchpad-mode report 80 on the touch interface (3-6:1.3), so
hid-core passes it to hidraw instead of dropping it. Needed for the haptic click buttons of the
virtual touchpad (TOUCHPAD_HAPTICS in /etc/yogabook-touchpad.conf).

Install (as root; needs clang + bpftool to build, bpftool at runtime):

    ./install.sh

- `yb9-report80.bpf.o` is built once with hid_id 0 into /usr/local/lib/yogabook/.
- `yogabook-hid-bpf` writes the current HID device id into a copy, registers it with
  `bpftool struct_ops register` and pins the link in /sys/fs/bpf/yb9 (gone after a reboot),
  then try-restarts yogabook-touchpad.
- Started at boot (`yogabook-hid-bpf.service`) and by a udev rule whenever the touch
  interface (re)appears. A no-op when report 80 is already declared.
- Unload by hand: `sudo rm -r /sys/fs/bpf/yb9` (the touch interface re-probes; the
  touchpad falls back to plain touch).

Side effect: hid-input creates a harmless "Emulated Touchpad" event device (ABS_MISC only).
