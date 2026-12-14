#!/bin/bash
# Removes the Yoga Book last-used-input service. Run as root.
set -euo pipefail
systemctl disable --now yogabook-input-mode.service || true
rm -f /etc/systemd/system/yogabook-input-mode.service /usr/local/bin/yogabook-input-mode /run/yogabook/input-mode
systemctl daemon-reload
