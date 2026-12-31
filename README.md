# synology-kernelmodules

> [!NOTE]
> The optional kernel modules newer Docker releases need on Synology NAS, compiled from Synology's own toolchains and kernel sources.
>
> Companion to [synology-docker](https://github.com/telnetdoogie-labs/synology-docker), which updates Docker itself.

[![Build Kernel Modules](https://github.com/telnetdoogie-labs/synology-kernelmodules/actions/workflows/build-modules.yml/badge.svg)](https://github.com/telnetdoogie-labs/synology-kernelmodules/actions/workflows/build-modules.yml) ![Release][kernelmodules-release] ![Last Commit][kernelmodules-last-commit] ![Issues][kernelmodules-issues] ![Pull Requests][kernelmodules-pulls]

## Why this exists

Docker 28 and newer needs firewall modules that Synology leaves out of DSM 7.

This repo builds them for every x86_64 platform Synology publishes DSM 7 sources for:

| Module            | What it's for                                                                            |
| ----------------- | ---------------------------------------------------------------------------------------- |
| `iptable_raw.ko`  | IPv4 `raw` firewall table, which Docker 28 and newer needs                               |
| `ip6table_raw.ko` | The same for IPv6                                                                        |
| `overlay.ko`      | The overlay filesystem, used by Docker's `overlay2` storage driver (not on 3.10 kernels) |

**Updating Docker with synology-docker?** You don't need to do anything here. It downloads the two `raw` modules for your NAS, checks them, and loads them before Docker starts.

> [!IMPORTANT]
> **This is not supported by Synology.**
> Kernel modules run as root, and a bad one can crash your NAS. Always have backups.
> Each module is checked against its platform's kernel version when it's built, but not every platform has been tested on hardware. The builds for 3.10 kernels (avoton, braswell, bromolow, cedarview, and grantley) haven't been tested on hardware at all.

- [Install a module](#install-a-module)
- [Build a module yourself](#build-a-module-yourself)
- [How releases are made](#how-releases-are-made)
- [Contributing](#contributing)

## Install a module

### 1. Find your platform and kernel

Run this on your NAS:

```bash
uname -r   # kernel version, for example 4.4.302+
uname -a   # ends with your platform, for example synology_geminilake_920+
```

In that example, the platform is `geminilake`. Both have to match: a module built for another kernel version won't load.

### 2. Download the modules

Get `<platform>.zip` from the [latest release](https://github.com/telnetdoogie-labs/synology-kernelmodules/releases/latest). The release notes list every platform with its kernel version. The same files are in [`compiled_modules/`](compiled_modules), sorted by kernel version and platform.

If your platform isn't listed, Synology may not have published its sources yet. New platforms are added automatically when it does.

### 3. Load them

Unzip the file, copy the `.ko` files to your NAS, and run this from the folder they're in:

```bash
for m in iptable_raw ip6table_raw; do
  sudo install -o root -g root -m 644 "$m.ko" /lib/modules/
  sudo insmod "/lib/modules/$m.ko"
done
lsmod | grep raw
```

`iptable_raw` and `ip6table_raw` should both be listed. If `insmod` reports an error:

- **`File exists`**: the module is already loaded.
- **`Invalid module format`**: the module is for a different kernel. Check step 1 again.

Most people don't need `overlay.ko`. If you do, install it the same way.

### 4. Load them at every boot

Modules loaded with `insmod` are gone after a restart. In DSM, go to **Control Panel > Task Scheduler**, create a triggered task that runs a user-defined script at boot-up as `root`, and add:

```bash
insmod /lib/modules/iptable_raw.ko
insmod /lib/modules/ip6table_raw.ko
```

After a DSM update, check that the modules still load. If the kernel version has changed, you need the matching ones.

## Build a module yourself

You need Docker on a Linux machine (WSL works). Set `PLATFORM` to your platform:

```bash
docker build -t compile_modules .
docker run --privileged --rm -v ./compiled_modules:/compiled_modules:rw -e PLATFORM=apollolake compile_modules
```

> [!WARNING]
> Don't build on your NAS. Synology's toolkit advises against it, and the build needs a privileged container.

The modules end up in `compiled_modules/<kernel>/<platform>/`, for example `compiled_modules/4.4.302+/apollolake/iptable_raw.ko`. Each build starts from scratch and downloads the toolchain and sources again.

Check that `vermagic` matches `uname -r` on your NAS exactly, including the `+`:

```bash
modinfo compiled_modules/4.4.302+/apollolake/iptable_raw.ko
```

```
license:        GPL
depends:        ip_tables
retpoline:      Y
vermagic:       4.4.302+ SMP mod_unload
```

### 3.10 kernels

avoton, braswell, bromolow, cedarview, and grantley run Linux 3.10, which needs an older compiler:

```bash
docker build -t compile_modules_legacy -f Dockerfile_legacy .
docker run --privileged --rm -v ./compiled_modules:/compiled_modules:rw -e PLATFORM=avoton compile_modules_legacy
```

There's no `overlay.ko` for these. The overlay filesystem arrived in Linux 3.18, and Synology's 3.10 kernel ships aufs instead.

### Choosing platforms and sources

There's no platform list to maintain. Each build reads [Synology's toolchain archive](https://archive.synology.com/download/ToolChain) and uses the newest DSM 7 release that includes your platform. Platforms that Synology stops updating keep building from their last release.

- **List the platforms:** `python3 discover_platforms.py | jq -r 'keys[]'`
- **Build for an older DSM:** add `-e DSM_VERSION=7.2`
- **Pin exact sources:** mount your own list with `-v ./my_platforms.json:/synology-toolkit/platforms.json:ro`, in the format `discover_platforms.py` prints
- **Build every platform:** run `./compile_for_all.sh` after building the `compile_modules` image. It leaves out 3.10 kernels.

### Changing the build

- `entrypoint.sh` runs the whole build, so start there.
- `config_modification.json` lists the kernel options to turn on.
- `apply_patches.sh` runs before compiling, for changes to the kernel source.
- `fix_relocs.py` makes the 3.10 modules loadable by that kernel.
- `discover_platforms.py` finds the platforms. Its `DSM7_KERNELS` table is the only thing to update by hand, and only when Synology moves to a new kernel series. Until then, discovery stops with an error that names the platform.

If the build needs a new file, copy it into the image in the Dockerfile.

To build without Docker, see the [original manual steps](NON-DOCKER-README.md).

## How releases are made

The [Build Kernel Modules](.github/workflows/build-modules.yml) workflow runs the same Docker build on GitHub, with one job per platform. It checks that every expected module was built and that its `vermagic` matches the platform's kernel.

| When                                     | What happens                                                                                                                    |
| ---------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| Every Monday                             | Rebuilds platforms with new Synology sources, merges the result, and publishes a release. If nothing changed, nothing is built. |
| Build files change, in a PR or on `main` | Builds every platform as a test. Nothing is published.                                                                          |
| Run by hand from the Actions tab         | Builds the platforms and DSM version you choose, then does nothing, opens a PR, or merges and releases.                         |
| A tag such as `v2.0.0` is pushed         | Builds every platform from scratch and releases it under that tag.                                                              |

A platform that fails the weekly build is left out and tried again the next week. The others still ship.

If Synology's server sends a broken toolchain or kernel source, that platform is skipped with a warning and keeps its current modules. Tags are the exception: they release every platform, so a broken download stops the release.

To ship modules after changing the build scripts, run the workflow by hand with _merge and release_, or push a tag.

### Versions and release files

Automatic releases raise the minor version when they add a platform (`v1.1.0` to `v1.2.0`) and the patch version otherwise (`v1.1.0` to `v1.1.1`).

Each release has one zip per platform, `all-platforms.zip`, and `sources.json`, which lists the exact toolchain and kernel URLs used. Releases after v1.0.1 also include `SHA256SUMS` for those files.

To write your own release notes, save a **draft** release for the tag before you push it. The build attaches its files, adds the generated notes below yours, and publishes it. The files in a published release can't be changed.

### Checksums

`compiled_modules/SHA256SUMS` covers every module on `main` and is updated whenever they change:

```bash
cd compiled_modules && sha256sum -c SHA256SUMS
```

The checksums come from this repo, like the modules, so they catch damaged downloads, not a compromised repo.

### Repository settings

- **Settings > Actions > General > Workflow permissions:** allow GitHub Actions to create and approve pull requests.
- **Protected `main`:** if it requires reviews or status checks, add GitHub Actions to the bypass list. Otherwise, the weekly run stops at an open PR.
- **Inactive repo:** GitHub pauses scheduled workflows after 60 days without activity. You can turn them back on from the Actions tab.

## Contributing

PRs are **VERY** welcome here. Users like you have contributed many recent updates.

1. Open an [issue](https://github.com/telnetdoogie-labs/synology-kernelmodules/issues) and wait for a maintainer to agree on the approach. You can skip this for a small bug fix.
2. [Fork the repo](https://github.com/telnetdoogie-labs/synology-kernelmodules/fork)
3. Make your change and test it, on real hardware if it affects the modules
4. Open a PR, and link the issue if you opened one
5. Say what you changed, what you tested it on, and what happened

Leave rebuilt files in `compiled_modules/` out of your PR, because the workflow updates them itself. [AGENTS.md](AGENTS.md) has the full guidelines, for people as well as AI agents.

Using AI? Follow [AGENTS.md](AGENTS.md): start your issue or PR with its `AI-assisted:` line, read everything before you submit it, and keep to one AI-assisted PR at a time. PRs that no person has read will be closed without review.

Loaded a module on a 3.10 NAS? Please [open an issue](https://github.com/telnetdoogie-labs/synology-kernelmodules/issues) and tell us whether it worked.

Questions are welcome in [Discussions](https://github.com/orgs/telnetdoogie-labs/discussions).

## License

The build scripts, workflow and docs are released under the [MIT License](LICENSE). The files in `compiled_modules/` and in the releases are Linux kernel modules built from Synology's kernel sources, so they stay under the kernel's own license, GPL-2.0.

## Credits

- Original work by [@telnetdoogie](https://github.com/telnetdoogie)
- Automated builds and releases, 3.10 module fixes, and maintenance by [@ajmarqs](https://github.com/ajmarqs)
- r1000nk modules by [@kurz-schluss](https://github.com/kurz-schluss)
- v1000 modules by [@hirenshah](https://github.com/hirenshah)
- Dockerfile fix by [@andyzickler](https://github.com/andyzickler)

[kernelmodules-release]: https://img.shields.io/github/v/release/telnetdoogie-labs/synology-kernelmodules.svg
[kernelmodules-last-commit]: https://img.shields.io/github/last-commit/telnetdoogie-labs/synology-kernelmodules.svg
[kernelmodules-issues]: https://img.shields.io/github/issues/telnetdoogie-labs/synology-kernelmodules.svg
[kernelmodules-pulls]: https://img.shields.io/github/issues-pr-raw/telnetdoogie-labs/synology-kernelmodules.svg
