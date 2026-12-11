#!/bin/bash
# libinput quirks: treat the touch controller's keyboard as external and keep the
# virtual touchpad awake, so both keep working in tablet mode (physical keyboard off). Run as root; takes effect at the
# next login (libinput reads quirks once per compositor start).
set -euo pipefail
cd "$(dirname "$0")"
f=/etc/libinput/local-overrides.quirks
if [[ ! -f $f ]] || head -1 "$f" | grep -q '^# Lenovo Yoga Book 9'; then
  install -Dm0644 yogabook.quirks "$f"          # absent, or only ours (any version)
elif ! grep -q 'Yoga Book 9' "$f"; then
  { echo; cat yogabook.quirks; } >> "$f"        # someone else's quirks: add ours
else
  echo "$f mixes other quirks with an older copy of ours; merge yogabook.quirks by hand" >&2
fi
