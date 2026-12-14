#!/bin/bash
# Installs the Yoga Book last-used-input service. Run as root.
# Remove again with: uninstall.sh
set -euo pipefail
cd "$(dirname "$0")"
install -m 0755 yogabook-input-mode /usr/local/bin/yogabook-input-mode
install -m 0644 yogabook-input-mode.service /etc/systemd/system/yogabook-input-mode.service
systemctl daemon-reload
systemctl enable yogabook-input-mode.service
systemctl restart yogabook-input-mode.service
