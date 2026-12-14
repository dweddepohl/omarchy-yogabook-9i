#!/bin/bash
# Removes what install.sh set up. Run as your own user (it asks for sudo).
# Packages stay installed.
set -uo pipefail
cd "$(dirname "$(readlink -f "$0")")"
here=$PWD

pkill -f 'yogabook-rotate daemon' 2>/dev/null
omarchy plugin disable daan.yogabook >/dev/null 2>&1 || true
omarchy plugin disable daan.yogabook-blackout >/dev/null 2>&1 || true
for p in plugins/*; do
  l=~/.config/omarchy/plugins/$(basename "$p")
  [[ -L $l && $(readlink "$l") == "$here/$p" ]] && rm "$l"
done
for f in bin/*; do
  l=~/.local/bin/$(basename "$f")
  [[ -L $l && $(readlink "$l") == "$here/$f" ]] && rm "$l"
done
auto=~/.config/hypr/autostart.lua
[[ -f $auto ]] && sed -i '/^-- Lenovo Yoga Book 9i: rotation and keyboard dock (omarchy-yogabook-9i)\.$/d; /^o\.launch_on_start("yogabook-rotate daemon")$/d' "$auto"

sudo bash -c '
  systemctl disable --now yogabook-touchpad.service yogabook-hid-bpf.service 2>/dev/null
  systemctl disable --now yogabook-input-kind.service 2>/dev/null
  rm -f /etc/systemd/system/yogabook-input-kind.service /usr/local/bin/yogabook-input-kind /run/yogabook/input-kind
  rm -f /etc/systemd/system/yogabook-touchpad.service /etc/systemd/system/yogabook-hid-bpf.service \
        /etc/udev/rules.d/70-yogabook-hid-bpf.rules \
        /usr/local/bin/yogabook-touchpad /usr/local/bin/yogabook-hid-bpf \
        /usr/lib/systemd/system-sleep/yogabook-touchpad \
        /etc/modprobe.d/yogabook-audio.conf
  rm -rf /usr/local/lib/yogabook /var/lib/yogabook /run/yogabook
  rm -rf /sys/fs/bpf/yb9 2>/dev/null
  f=/etc/libinput/local-overrides.quirks
  if [[ -f $f ]] && head -1 "$f" | grep -q "^# Lenovo Yoga Book 9"; then rm -f "$f"; fi
  systemctl daemon-reload; udevadm control --reload
  echo "kept /etc/yogabook-touchpad.conf (your settings); remove it by hand if you like"
'
omarchy restart shell >/dev/null 2>&1 || true
echo "Removed. Log out and back in to drop the libinput quirks; reboot to unload the HID-BPF fixup."
