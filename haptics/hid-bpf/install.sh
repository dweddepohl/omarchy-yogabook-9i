#!/bin/bash
# Builds and installs the yb9-report80 HID-BPF fixup and its loader. Run as root.
# Build needs clang and bpftool (packages clang, bpf); at runtime only bpftool.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
bpftool btf dump file /sys/kernel/btf/vmlinux format c > "$tmp/vmlinux.h"
clang -O2 -g -target bpf -DHID_ID=0 -I"$tmp" -c yb9-report80.bpf.c -o "$tmp/yb9-report80.bpf.o" 2>/dev/null
install -Dm 0644 "$tmp/yb9-report80.bpf.o" /usr/local/lib/yogabook/yb9-report80.bpf.o
install -m 0755 yogabook-hid-bpf /usr/local/bin/yogabook-hid-bpf
install -m 0644 yogabook-hid-bpf.service /etc/systemd/system/yogabook-hid-bpf.service
install -m 0644 70-yogabook-hid-bpf.rules /etc/udev/rules.d/70-yogabook-hid-bpf.rules
systemctl daemon-reload
udevadm control --reload
systemctl enable yogabook-hid-bpf.service
systemctl start yogabook-hid-bpf.service
