#!/bin/bash
# Installs the Yoga Book 9i virtual input set on Omarchy: virtual touchpad with
# haptic click buttons, haptic on-screen keyboard, screen rotation and keyboard dock
# handling, and the Yoga Book 9i bar widget. Run as your own user (it asks for sudo).
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
here=$PWD

say() { printf '\n\033[1m%s\033[0m\n' "$*"; }

# --- checks ------------------------------------------------------------------
[[ $EUID -ne 0 ]] || { echo "run as your own user, not root" >&2; exit 1; }
command -v omarchy >/dev/null || { echo "this is made for Omarchy (omarchy command not found)" >&2; exit 1; }
product=$(cat /sys/class/dmi/id/product_version 2>/dev/null || true)
if [[ $product != "Yoga Book 9 14IAH10" ]]; then
  echo "warning: built for the Yoga Book 9 14IAH10, this is '$product'" >&2
  read -rp "continue anyway? [y/N] " a; [[ $a == [yY]* ]] || exit 1
fi
if ! ls /sys/bus/wmi/drivers/lenovo-yb9-kbdock/*/keyboard_position >/dev/null 2>&1; then
  echo "warning: the lenovo-yb9-kbdock driver is not loaded (it comes with the Omarchy kernel);" >&2
  echo "         without it the keyboard position is unknown and the touchpad never appears." >&2
fi

# --- packages ----------------------------------------------------------------
say "Packages"
sudo pacman -S --needed --noconfirm python-evdev clang bpf socat jq iio-sensor-proxy innoextract inotify-tools

# --- on-screen keyboard layout (Lenovo's file: from Windows or Lenovo's installer)
if [[ ! -f onscreen-kbd/US.bin && ! -f /usr/local/lib/yogabook/osk-US.bin ]]; then
  say "On-screen keyboard layout"
  ./onscreen-kbd/fetch-layout || echo "skipped: the on-screen keyboard stays off until you run onscreen-kbd/fetch-layout" >&2
fi

# --- system parts (root) -----------------------------------------------------
say "System services (sudo)"
sudo bash onscreen-kbd/install.sh     # libinput quirks (take effect at the next login)
sudo bash haptics/hid-bpf/install.sh  # HID-BPF fixup that exposes the touchpad report
sudo bash touchpad/install.sh         # yogabook-touchpad service
sudo bash input/install.sh            # yogabook-input-kind service (touch | pen | keys, for the keyboard tab)
sudo install -m 0644 audio/yogabook-audio.conf /etc/modprobe.d/yogabook-audio.conf  # speaker fix (after reboot)

# --- user parts --------------------------------------------------------------
say "Commands, plugins and autostart"
mkdir -p ~/.local/bin ~/.config/omarchy/plugins
for f in bin/*; do ln -sfn "$here/$f" ~/.local/bin/; done
for p in plugins/*; do ln -sfn "$here/$p" ~/.config/omarchy/plugins/; done

auto=~/.config/hypr/autostart.lua
if [[ -f $auto ]] && ! grep -q 'yogabook-rotate daemon' "$auto"; then
  printf '\n-- Lenovo Yoga Book 9i: rotation and keyboard dock (omarchy-yogabook-9i).\no.launch_on_start("yogabook-rotate daemon")\n' >> "$auto"
elif [[ ! -f $auto ]]; then
  echo "note: $auto not found; start 'yogabook-rotate daemon' with your session yourself" >&2
fi

omarchy plugin enable daan.yogabook-blackout >/dev/null 2>&1 || true
omarchy bar put daan.yogabook --section right >/dev/null 2>&1 || true
omarchy restart shell >/dev/null 2>&1 || true
pgrep -f 'yogabook-rotate daemon' >/dev/null || setsid -f ~/.local/bin/yogabook-rotate daemon >/dev/null 2>&1

say "Done"
cat <<EOF
Log out and back in once: libinput reads the quirks that keep the on-screen
keyboard and the touchpad working in tablet mode only at login. The speaker fix
takes effect after the next reboot.

  keyboard on the top of the bottom screen   -> virtual touchpad with haptic buttons
  keyboard off the screen                    -> eight fingers (both hands) on the bottom
                                                screen open the on-screen keyboard
  bar panel (keyboard icon)                  -> bottom screen layout, haptics strength, rotation lock
EOF
