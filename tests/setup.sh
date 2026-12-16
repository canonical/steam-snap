#!/bin/bash
# Install the graphics snap under test plus the dummy consumer, and connect them.
# Usage: tests/setup.sh path/to/gaming-graphics-core26_*.snap
set -euo pipefail
[ -f "${1:-}" ] || {
  echo "usage: $0 path/to/steam.snap" >&2
  exit 1
}
snap list core26 >/dev/null 2>&1 || sudo snap install core26
sudo snap install --dangerous "$1"
cd "$(dirname "$0")"

# --dangerous installs don't auto-connect.
sudo snap connect steam:gaming-graphics-core26 gaming-graphics-core26:gaming-graphics-core26
for plug in shmem camera desktop desktop-legacy wayland home x11 gsettings hardware-observe system-observe joystick network network-bind network-manager opengl audio-playback audio-record screen-inhibit-control process-control bluez network-control fuse-support steam-support removable-media udisks2 upower-observe uinput; do
  sudo snap connect "steam:$plug"
done
