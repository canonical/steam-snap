#!/usr/bin/env bash
set -euo pipefail

if (( EUID == 0 )); then
    printf 'Run this script as your regular user, without sudo.\n' >&2
    exit 1
fi

sudo apt-get install curl git build-essential pkg-config libvirt-dev libvirt-daemon-system \
    python3-dev python3-venv qemu-system-x86 qemu-utils ovmf swtpm swtpm-tools virtinst genisoimage xorriso

if ! snap list yarf >/dev/null 2>&1; then
    sudo snap install yarf
fi
if ! snap list astral-uv >/dev/null 2>&1; then
    sudo snap install --classic astral-uv
fi

account=$(id -un)
kvm_group=$(getent group kvm)
IFS=: read -r _ _ kvm_gid _ <<< "$kvm_group"
account_groups=$(id -G "$account")
session_groups=$(id -G)
if [[ " $account_groups " != *" $kvm_gid "* ]]; then
    sudo usermod -aG kvm "$account"
fi
if [[ " $session_groups " != *" $kvm_gid "* ]]; then
    printf 'Log out and back in to activate your kvm group membership.\n' >&2
fi

failed=0
if [[ ! -w /dev/kvm ]]; then
    printf 'Cannot write /dev/kvm. Log out and back in if just added to kvm.\n' >&2
    failed=1
fi
if [[ ! -e /dev/vhost-vsock ]]; then
    printf 'For --cold-boot, load vsock first: sudo modprobe vhost_vsock\n' >&2
elif [[ ! -w /dev/vhost-vsock ]]; then
    printf 'Cold boots need writable /dev/vhost-vsock. See tests/README.md.\n' >&2
fi
if ! virsh -c qemu:///session list --all >/dev/null; then
    printf 'Cannot list libvirt session domains. See tests/README.md (Results and troubleshooting).\n' >&2
    failed=1
fi
for tool in yarf uv; do
    if ! command -v "$tool" >/dev/null; then
        printf '%s is not on PATH. Check that /snap/bin is on PATH.\n' "$tool" >&2
        failed=1
    fi
done
exit "$failed"
