#!/bin/sh
# Input kind (touch | pen | keys) for the keyboard tab on the bottom screen.
set -e
cd "$(dirname "$0")"
install -Dm755 yogabook-input-kind /usr/local/bin/yogabook-input-kind
install -Dm644 yogabook-input-kind.service /etc/systemd/system/yogabook-input-kind.service
systemctl daemon-reload
systemctl enable yogabook-input-kind.service
systemctl restart yogabook-input-kind.service
