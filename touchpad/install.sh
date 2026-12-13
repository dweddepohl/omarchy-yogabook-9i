#!/bin/bash
# Installs the Yoga Book virtual touchpad service. Run as root.
set -euo pipefail
cd "$(dirname "$0")"
install -m 0755 yogabook-touchpad /usr/local/bin/yogabook-touchpad
[[ -f /etc/yogabook-touchpad.conf ]] || install -m 0644 yogabook-touchpad.conf /etc/yogabook-touchpad.conf
install -m 0644 yogabook-touchpad.service /etc/systemd/system/yogabook-touchpad.service
# After hibernation the touch controller must be re-attached (sleep-hook).
install -Dm 0755 sleep-hook /usr/lib/systemd/system-sleep/yogabook-touchpad
modprobe uinput
systemctl daemon-reload
systemctl enable --now yogabook-touchpad.service
systemctl restart yogabook-touchpad.service
# Haptic intensity (0-3) that the desktop user may change without root (yogabook-haptics).
install -d -m 0755 /var/lib/yogabook
[[ -f /var/lib/yogabook/haptics-level ]] || echo 3 > /var/lib/yogabook/haptics-level
chown "${SUDO_UID:-${PKEXEC_UID:-1000}}" /var/lib/yogabook/haptics-level
# On-screen keyboard: Lenovo's US layout file for the touch controller (not
# redistributable; ../onscreen-kbd/fetch-layout copies it from the Windows partition),
# and the user-writable on/off switch.
if [[ -f ../onscreen-kbd/US.bin ]]; then
  install -Dm 0644 ../onscreen-kbd/US.bin /usr/local/lib/yogabook/osk-US.bin
elif [[ ! -f /usr/local/lib/yogabook/osk-US.bin ]]; then
  echo "note: no keyboard layout file; the on-screen keyboard stays off (run onscreen-kbd/fetch-layout)" >&2
fi
[[ -f /var/lib/yogabook/osk-enabled ]] || echo 0 > /var/lib/yogabook/osk-enabled
[[ -f /var/lib/yogabook/osk-mode ]] || echo touchpad > /var/lib/yogabook/osk-mode
[[ -f /var/lib/yogabook/pad-hold ]] || echo 0 > /var/lib/yogabook/pad-hold   # touchpad off while dragged
chown "${SUDO_UID:-${PKEXEC_UID:-1000}}" /var/lib/yogabook/osk-enabled /var/lib/yogabook/osk-mode /var/lib/yogabook/pad-hold
# Group root may write the switch too: the service (root, but without capabilities)
# turns it off when the keyboard's own close key is tapped.
chmod 0664 /var/lib/yogabook/osk-enabled
systemctl restart yogabook-touchpad.service
