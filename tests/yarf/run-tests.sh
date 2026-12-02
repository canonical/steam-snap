#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
work_dir="$repo_root/tests/work"
artifacts_root="$repo_root/tests/artifacts"
suite_dir="$repo_root/tests/yarf"
checkout="$work_dir/ubuntu-gui-testing"
runner_url=https://github.com/canonical/ubuntu-gui-testing.git
runner_commit=48ec9c29ccd565d972d2a8a708562e30ba77fa74
managed_domain=steam-yarf-base
managed_dir="$work_dir/base"
managed_disk="$managed_dir/ubuntu.qcow2"
desktop_domain=steam-yarf-desktop
desktop_dir="$work_dir/desktop"
desktop_disk="$desktop_dir/desktop.qcow2"
desktop_nvram="$desktop_dir/nvram.qcow2"
release_url=https://releases.ubuntu.com/26.04
iso_name=ubuntu-26.04.1-desktop-amd64.iso

usage() {
    cat <<'EOF'
Usage: run-tests.sh [--source-domain DOMAIN] [--rebuild] [--cold-boot] [--visual] [TEST...]

Run this repository's YARF suites (default: Hello-World) on fresh VM clones.
  --source-domain DOMAIN   Use an existing shut-down VM instead of provisioning one.
  --rebuild                Reinstall the managed Ubuntu Desktop base VM.
  --cold-boot              Boot a fresh VM instead of restoring the desktop checkpoint.
  --visual                 Open a view-only VNC window for each test VM.
  -h, --help               Show this help and exit.
EOF
}

prepare_iso() (
    local sha manifest candidate=$iso_path
    manifest=$(curl -fsSL "$release_url/SHA256SUMS")
    sha=$(awk -v iso="$iso_name" '$2 == iso || $2 == "*" iso {print $1}' <<< "$manifest")
    if [[ ! "$sha" =~ ^[[:xdigit:]]{64}$ ]]; then
        printf 'No valid checksum published for %s.\n' "$iso_name" >&2
        exit 1
    fi
    if [[ ! -f "$iso_path" ]]; then
        candidate=$(mktemp "$iso_path.part.XXXXXX")
        trap 'rm -f -- "$candidate"' EXIT
        curl -fL "$release_url/$iso_name" -o "$candidate"
    fi
    if ! printf '%s  %s\n' "$sha" "$candidate" | sha256sum --check --status; then
        printf 'Checksum mismatch for %s. Remove it if cached and try again.\n' "$iso_name" >&2
        exit 1
    fi
    if [[ "$candidate" != "$iso_path" ]]; then
        mv -T -- "$candidate" "$iso_path"
    fi
)

uses_disk() {
    local blocks type device path
    blocks=$(virsh -c qemu:///session domblklist "$1" --inactive --details) || return 1
    while read -r type device _ path; do
        if [[ "$type" == file && "$device" == disk && "$path" == "$2" ]]; then
            return 0
        fi
    done <<< "$blocks"
    return 1
}

prepare_base() {
    local install_artifacts replace=0
    if [[ $'\n'"$domains"$'\n' == *$'\n'"$managed_domain"$'\n'* ]]; then
        if ! uses_disk "$managed_domain" "$managed_disk"; then
            printf 'VM %s exists but is not managed by this checkout. Use --source-domain or rename that VM.\n' \
                "$managed_domain" >&2
            exit 1
        fi
        if [[ $'\n'"$inactive_domains"$'\n' != *$'\n'"$managed_domain"$'\n'* ]]; then
            printf 'Shut down the managed VM %s before running tests.\n' "$managed_domain" >&2
            exit 1
        fi
        if [[ -f "$managed_dir/ready" && -f "$managed_disk" ]] && (( ! rebuild )); then
            return
        fi
        replace=1
    fi

    if [[ $'\n'"$domains"$'\n' == *$'\n'"$desktop_domain"$'\n'* &&
          $'\n'"$inactive_domains"$'\n' != *$'\n'"$desktop_domain"$'\n'* ]]; then
        printf 'Shut down %s before replacing the base VM.\n' "$desktop_domain" >&2
        exit 1
    fi

    for tool in curl genisoimage virt-install xorriso; do
        if ! command -v "$tool" >/dev/null; then
            printf '%s is missing. Run %s/install-deps.sh.\n' "$tool" "$suite_dir" >&2
            exit 1
        fi
    done
    iso_path="$work_dir/$iso_name"
    prepare_iso
    mkdir -p "$managed_dir"
    install_artifacts=$(mktemp -d "$artifacts_root/base.XXXXXX")
    cp -- "$suite_dir/autoinstall.yaml" "$install_artifacts/user-data"
    printf 'instance-id: steam-yarf-base\n' > "$install_artifacts/meta-data"
    genisoimage -quiet -output "$install_artifacts/seed.iso" -volid cidata -joliet -rock \
        "$install_artifacts/user-data" "$install_artifacts/meta-data"
    if (( replace )); then
        virsh -c qemu:///session undefine "$managed_domain" --nvram
    fi
    rm -f -- "$managed_dir/ready" "$managed_disk"
    printf 'Installing Ubuntu Desktop into %s. Serial log: %s/serial.log\n' "$managed_domain" "$install_artifacts"
    # Older osinfo databases lack a 26.04 entry; the verified ISO determines the installed release.
    if ! virt-install --connect qemu:///session --name "$managed_domain" --memory 6144 --vcpus 4 \
        --os-variant ubuntu24.04 \
        --boot loader=/usr/share/OVMF/OVMF_CODE_4M.fd,loader.readonly=yes,loader.type=pflash,nvram.template=/usr/share/OVMF/OVMF_VARS_4M.fd \
        --disk "path=$managed_disk,size=24,format=qcow2,bus=virtio" \
        --disk "path=$install_artifacts/seed.iso,device=cdrom" --network none \
        --location "$iso_path,kernel=casper/vmlinuz,initrd=casper/initrd" \
        --extra-args 'boot=casper autoinstall console=tty0 console=ttyS0,115200' \
        --graphics none --serial "file,path=$install_artifacts/serial.log" \
        --noautoconsole --noreboot --wait 25 ||
        ! grep -Eq $'^STEAM_YARF_INSTALL_COMPLETE\r*$' "$install_artifacts/serial.log"; then
        if uses_disk "$managed_domain" "$managed_disk" 2>/dev/null; then
            virsh -c qemu:///session destroy "$managed_domain" >/dev/null 2>&1 || :
        fi
        printf 'Ubuntu installation failed. See %s/serial.log.\n' "$install_artifacts" >&2
        exit 1
    fi
    touch "$managed_dir/ready"
}

desktop_display() {
    local address
    address=$(virsh -c qemu:///session vncdisplay "$desktop_domain") || return 1
    [[ "$address" =~ ^127\.0\.0\.1:([0-9]+)$ ]] || return 1
    printf '%s\n' "${BASH_REMATCH[1]}"
}

# shellcheck disable=SC2329
stop_desktop() {
    virsh -c qemu:///session destroy "$desktop_domain" >/dev/null 2>&1 || :
}

prepare_desktop() (
    local base_id boot_artifacts display
    base_id=$(stat -Lc 'v2:%d:%i:%s:%y:%z' "$managed_disk")
    if [[ $'\n'"$domains"$'\n' == *$'\n'"$desktop_domain"$'\n'* ]]; then
        if ! uses_disk "$desktop_domain" "$desktop_disk" ||
            [[ $'\n'"$inactive_domains"$'\n' != *$'\n'"$desktop_domain"$'\n'* ]]; then
            printf 'VM %s must be shut down and managed by this checkout.\n' "$desktop_domain" >&2
            exit 1
        fi
        if [[ -f "$desktop_dir/base-id" && $(< "$desktop_dir/base-id") == "$base_id" &&
              -f "$desktop_disk" && -f "$desktop_nvram" ]] &&
            virsh -c qemu:///session snapshot-info "$desktop_domain" logged-in >/dev/null 2>&1; then
            exit 0
        fi
        virsh -c qemu:///session undefine "$desktop_domain" --snapshots-metadata --keep-nvram
    fi

    mkdir -p "$desktop_dir"
    rm -f -- "$desktop_dir/base-id" "$desktop_disk" "$desktop_nvram"
    qemu-img create -q -f qcow2 -F qcow2 -b "$managed_disk" "$desktop_disk"
    # Internal snapshots require writable UEFI variables to be in qcow2 too.
    qemu-img convert -f raw -O qcow2 /usr/share/OVMF/OVMF_VARS_4M.fd "$desktop_nvram"
    boot_artifacts=$(mktemp -d "$artifacts_root/desktop.XXXXXX")
    printf 'Booting Ubuntu once to snapshot the logged-in desktop. Log: %s/log.html\n' "$boot_artifacts"
    trap 'if uses_disk "$desktop_domain" "$desktop_disk" 2>/dev/null; then stop_desktop; fi' EXIT
    virt-install --connect qemu:///session --name "$desktop_domain" --import --noautoconsole \
        --memory 4096 --vcpus 2 --os-variant ubuntu24.04 \
        --boot "loader=/usr/share/OVMF/OVMF_CODE_4M.fd,loader.readonly=yes,loader.type=pflash,nvram=$desktop_nvram" \
        --xml 'xpath.set=./os/nvram/@format=qcow2' \
        --disk "path=$desktop_disk,format=qcow2,bus=virtio" --tpm none --network user,model=virtio \
        --graphics vnc,listen=127.0.0.1 --video virtio --input type=tablet,bus=usb
    display=$(desktop_display)
    TMPDIR="$work_dir/tmp" VNC_HOST=127.0.0.1 VNC_PORT="$display" \
        yarf --platform=Vnc "$repo_root/tests/fixtures/yarf" --outdir "$boot_artifacts" -- --suite Desktop-Ready
    virsh -c qemu:///session snapshot-create-as "$desktop_domain" logged-in --halt
    printf '%s\n' "$base_id" > "$desktop_dir/base-id"
    trap - EXIT
)

run_desktop_suite() (
    local display
    printf 'Restoring the logged-in desktop snapshot.\n'
    trap stop_desktop EXIT
    if ! virsh -c qemu:///session snapshot-revert "$desktop_domain" logged-in --running; then
        rm -f -- "$desktop_dir/base-id"
        printf 'Could not restore the snapshot. Rerun to recreate it or use --cold-boot.\n' >&2
        exit 1
    fi
    display=$(desktop_display) || exit 1
    printf 'VNC port: %s\n' "$((5900 + 10#$display))"
    TMPDIR="$work_dir/tmp" VNC_HOST=127.0.0.1 VNC_PORT="$display" \
        yarf --platform=Vnc "$suite_dir" --outdir "$2" -- --suite "$1"
)

watch_vnc() (
    viewer_pid=
    trap 'if [[ -n "$viewer_pid" ]]; then
        kill "$viewer_pid" 2>/dev/null || :
        wait "$viewer_pid" 2>/dev/null || :
    fi' EXIT
    while IFS= read -r line || [[ -n "$line" ]]; do
        printf '%s\n' "$line"
        if [[ -z "$viewer_pid" && "$line" =~ ^(INFO:ubuntu_gui_testing_runner\.base:)?VNC\ port:\ ([0-9]+)$ ]]; then
            xtigervncviewer -Shared -ViewOnly -RemoteResize=0 -ReconnectOnError=0 \
                "127.0.0.1::${BASH_REMATCH[2]}" </dev/null >&2 9>&- &
            viewer_pid=$!
        fi
    done
)

run_cold_suite() {
    TMPDIR="$work_dir/tmp" UV_CACHE_DIR="$work_dir/uv-cache" VNC_HOST=127.0.0.1 \
        uv run --project "$checkout/runner" --locked --python /usr/bin/python3 \
        ubuntu-gui-testing-runner --pool-name steam-snap-yarf --pool-dir "$work_dir/pool" \
        --suite "$suite_dir" --test "$1" --source-domain="$source_domain" --artifacts-dir "$2"
}

run_suite() {
    if (( cold_boot )); then run_cold_suite "$@"; else run_desktop_suite "$@"; fi
}

source_domain=
rebuild=0
visual=0
cold_boot=0
tests=()
while (( $# )); do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --rebuild) rebuild=1 ;;
        --visual) visual=1 ;;
        --cold-boot) cold_boot=1 ;;
        --source-domain)
            if [[ -n "$source_domain" || -z ${2-} || $2 == -* ]]; then
                usage >&2
                exit 2
            fi
            source_domain=$2
            shift ;;
        *)
            if [[ ! "$1" =~ ^[[:alnum:]_][[:alnum:]_.\ -]*$ ]]; then
                printf 'Invalid test name or option: %s\n' "$1" >&2
                usage >&2
                exit 2
            fi
            tests+=("$1") ;;
    esac
    shift
done
if (( rebuild )) && [[ -n "$source_domain" ]]; then
    printf '%s\n' '--rebuild only applies to the managed base VM, not --source-domain.' >&2
    exit 2
fi
if (( ${#tests[@]} == 0 )); then
    tests=(Hello-World)
fi
if (( visual )) && ! command -v xtigervncviewer >/dev/null; then
    printf '%s\n' '--visual needs TigerVNC. Install it with: sudo apt install tigervnc-viewer' >&2
    exit 1
fi

if [[ ! -w /dev/kvm ]] || ! command -v yarf >/dev/null ||
    ! virsh -c qemu:///session list --all --name >/dev/null; then
    printf 'Host not ready. Run %s/install-deps.sh and check the troubleshooting section in tests/README.md.\n' \
        "$suite_dir" >&2
    exit 1
fi
mkdir -p "$work_dir/tmp" "$work_dir/uv-cache" "$work_dir/pool" "$artifacts_root"
exec 9>"$work_dir/yarf.lock"
flock -n 9 || { printf 'Another YARF run is using this checkout.\n' >&2; exit 1; }
inactive_domains=$(virsh -c qemu:///session list --inactive --name)
if [[ -z "$source_domain" ]]; then
    source_domain=$managed_domain
    domains=$(virsh -c qemu:///session list --all --name)
    prepare_base
elif [[ $'\n'"$inactive_domains"$'\n' != *$'\n'"$source_domain"$'\n'* ]]; then
    printf 'Source VM %s is missing or still running. Use --source-domain with a shut-down Ubuntu Desktop VM.\n' \
        "$source_domain" >&2
    printf 'List VMs with: virsh -c qemu:///session list --all\n' >&2
    exit 1
else
    cold_boot=1
fi
source_xml=$(virsh -c qemu:///session dumpxml --inactive "$source_domain")
if [[ "$source_xml" != *'<nvram>'* && "$source_xml" != *'<nvram '* ]]; then
    printf 'Source VM %s has no UEFI NVRAM file. Choose a UEFI VM with a qcow2 boot disk (see tests/README.md).\n' \
        "$source_domain" >&2
    exit 1
fi

if (( cold_boot )); then
    if [[ ! -w /dev/vhost-vsock ]] || ! command -v uv >/dev/null; then
        printf 'Cold boot needs uv and writable /dev/vhost-vsock. See tests/README.md.\n' >&2
        exit 1
    fi
    if [[ ! -e "$checkout" ]]; then git clone "$runner_url" "$checkout"; fi
    if [[ ! -d "$checkout/.git" ]]; then
        printf 'Not a runner clone: %s\n' "$checkout" >&2
        exit 1
    fi
    if [[ $(git -C "$checkout" rev-parse --verify HEAD) != "$runner_commit" ]]; then
        git -C "$checkout" fetch origin "$runner_commit"
        git -C "$checkout" checkout --detach "$runner_commit"
    fi
else
    prepare_desktop
fi

failed=0
for test_name in "${tests[@]}"; do
    test_artifacts=$(mktemp -d "$artifacts_root/$test_name.XXXXXX")
    printf 'Running repository YARF suite: %s\n' "$test_name"
    if (( visual )); then
        run_suite "$test_name" "$test_artifacts" 2>&1 | watch_vnc || failed=1
    else
        run_suite "$test_name" "$test_artifacts" || failed=1
    fi
    printf '%s log: %s/log.html\n' "$test_name" "$test_artifacts"
done
exit "$failed"
