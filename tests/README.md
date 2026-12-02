# Testing the Steam snap

- `yarf/` contains local GUI tests run from the host against a VM over VNC.
- `smoke/` contains the graphics smoke checks shipped in the snap.
  Run them on a system with the Steam snap installed using `snap run steam.test`.

## Run with a desktop snapshot

```bash
./tests/yarf/install-deps.sh   # once; log out and back in if it asks
./tests/yarf/run-tests.sh      # installs the base VM if needed, then runs Hello-World
./tests/yarf/run-tests.sh --rebuild  # reinstall the base VM from scratch
```

Run the scripts as your regular user. `install-deps.sh` uses `sudo` to install
dependencies and add your account to `kvm` if needed. `run-tests.sh` uses the
per-user `qemu:///session` connection and does not use `sudo`.

Use `--cold-boot` to skip the snapshot and boot a fresh clone with the pinned
[Ubuntu GUI Testing Runner](https://github.com/canonical/ubuntu-gui-testing/tree/48ec9c29ccd565d972d2a8a708562e30ba77fa74/runner).
Unlike the snapshot path, the cold-boot runner provides vsock and TPM devices.

To skip provisioning, use `--source-domain my-ubuntu-desktop` with your own
shut-down VM in `qemu:///session`. It needs UEFI with a writable NVRAM file, a
qcow2 boot disk, and automatic login to an English desktop. Custom source VMs
always use a cold boot. `--rebuild` cannot be combined with `--source-domain`.

The runner checkout, ISO, base disk, desktop checkpoint, caches and VM pool
are under `tests/work/`.
Keep this directory in place while the base VM and pool are registered. Each
build and test run gets a fresh directory
under `tests/artifacts/`; for a test run the script prints the `log.html` path.

## Open the test VM in VNC

Install TigerVNC with `sudo apt install tigervnc-viewer` if needed. To
automatically open a view-only window that follows the guest's display size:

```bash
./tests/yarf/run-tests.sh --visual
```

To connect manually, use the `VNC port:` printed by the runner. For example,
if it prints `VNC port: 5903`, run this in another terminal:

```bash
xtigervncviewer -Shared -ViewOnly -RemoteResize=0 127.0.0.1::5903
```

Keep `-Shared` so the viewer doesn't disconnect YARF. Omit `-ViewOnly` to send
keyboard and mouse input for manual debugging, but expect that to interfere
with the test. The runner stops the VM when the test ends, so the viewer
disconnects and any manual changes are discarded before the next run.
