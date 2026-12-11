# Steam Snap

[![Get it from the Snap Store](https://snapcraft.io/static/images/badges/en/snap-store-black.svg)](https://snapcraft.io/steam)

This is a snap of Valve's [Steam client][1]. It is intended to run on any system that supports snapd, providing a consistent environment to
run the games separate from the underlying host operating system.

## Installing

To install the Snap from the [official store](https://snapcraft.io/steam), run:

```
snap install steam
```

## Building & Installing Locally

To build this snap locally, you need [Snapcraft][2].  The project can
be built with the following command:

    snapcraft pack

Install with

    snap install steam.snap --dangerous

If you haven't installed the snap before, you may need to manually make the
connections for it to work correctly.

Run

    snap connections steam

Ensure that most plugs are connected. You can manually connect a plug with

    snap connect steam:my-plug-here

Most importantly, ensure `steam-support` is connected. Alternatively, install
the Steam snap from the store and then install a local build over it.

Run with

    snap run steam

After development and testing, be sure to revert to the official version of the Snap:

    snap refresh steam --stable --amend

### Build in a Workshop VM

With [Workshop](https://ubuntu.com/workshop/docs/), you can iterate and build
the snap from within a VM. This is optional, and just provides a more restricted
and reproducible environment.

```shell
# Launch the dev VM
workshop launch dev
# Run the `pack` action (does `snapcraft pack`) inside the VM
workshop run dev -- pack
```

Install the resulting `steam_*.snap` from the checkout root manually on the
host with `sudo snap install steam_*.snap --dangerous`.

To debug the snap, run `.workshop/connect-host.sh` (requires `yq`) to attach the
host Steam snap directories read-only.

Inside the VM, `/host/snap/steam/current` and
`/host/snap/gaming-graphics-core26/current` expose the revisions selected by the
host's `current` symlinks when the script last ran. Other revisions are not shared.

To also copy your OpenCode settings into the
[SDK's persistent config mount](https://github.com/canonical/opencode-sdk#opencode-config),
use one of these options (they start the VM if needed). The copy overwrites
matching files in the VM without deleting other settings. **Review what you share
first: settings may contain credentials.**

```shell
# Copy your host OpenCode config (but not provider connections)
.workshop/connect-host.sh --opencode
# Copy your OpenCode config AND provider connections
.workshop/connect-host.sh --opencode-providers
```

Run OpenCode with `workshop run dev -- opencode`.

Shell into the Workshop with `workshop shell dev`.

Remove the Workshop with `workshop remove dev`.

## Documentation

For more information, refer to the [official Steam snap documentation][3].

## Contributing

See [CONTRIBUTING.md](./CONTRIBUTING.md).

[1]: https://store.steampowered.com/about/
[2]: https://docs.snapcraft.io/snapcraft-overview
[3]: https://documentation.ubuntu.com/steam/
