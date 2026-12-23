# AGENTS.md

Guidance for AI agents (and the people steering them) contributing to this repository. Read this before opening an issue or pull request. Human contributors are welcome to follow it too.

## What this project is

`synology-kernelmodules` builds the optional kernel modules that Synology leaves out of DSM 7 (`iptable_raw.ko`, `ip6table_raw.ko`, and `overlay.ko`), mainly so newer Docker releases run on Synology NAS devices. It builds them with Synology's own toolchains and kernel sources, one set per platform, and publishes them in `compiled_modules/` and as GitHub releases.

Most users never build anything. They download the modules for their platform, copy them to `/lib/modules`, and load them as root with `insmod`, often following another project's guide. A module built for the wrong kernel fails to load, and a bad one can crash the NAS. Judge every change from their point of view.

## Scope

**In scope:**

- Building the modules listed in `config_modification.json` for every DSM 7 platform Synology publishes sources for
- Platform discovery (`discover_platforms.py`), the build containers (`Dockerfile`, `Dockerfile_legacy`, `entrypoint.sh`, `apply_patches.sh`, `fix_relocs.py`)
- The build, verify, and release workflow and its scripts (`.github/workflows/build-modules.yml`, `.github/scripts/`)
- Docs for building and installing the modules

**Out of scope:**

- New modules. Each one is more for users to trust and for CI to build. Open an issue first.
- Installers, loaders, or boot scripts that run on the NAS
- DSM 6 or other operating systems
- Running the build on the NAS itself

If you are unsure whether something is in scope, open an issue and ask before writing code.

## Rules for pull requests

1. **One change per PR.** One bug fix, one build change, or one docs fix. Large PRs will be sent back to be split, not reviewed.
2. **Keep it small.** Prefer the smallest change that fixes the problem. Do not refactor, rename, reformat, or "modernize" code you didn't need to touch.
3. **Never commit build output.** Don't add or change anything in `compiled_modules/` (modules, `sources.json`, or `SHA256SUMS`). The workflow rebuilds and commits those itself, and CI builds every platform on your PR.
4. **No new tools, languages, or dependencies without asking first.** Shell and the Python standard library only. No pip packages, new CI jobs, linters, or package manifests without an issue where a maintainer has agreed.
5. **No style-only churn.** Do not mix formatting changes into behavior changes.
6. **Don't change user-facing behavior silently.** If a change alters which platforms are built, which modules ship, where files land, or how releases are versioned, say so plainly in the PR description.
7. **Link an issue.** Reference the issue the PR fixes (`Fixes #123`). For anything beyond a small bug fix, the issue should exist and be agreed upon before the PR.
8. **Use conventional commit titles**, such as `fix: ...`, `feat: ...`, `docs: ...`, `ci: ...`. Release notes group changes by these prefixes, so write a clear PR title. Don't hand-write release notes.

## Writing the code

- `entrypoint.sh` and `apply_patches.sh` are `#!/bin/sh` and must stay POSIX `sh`. Scripts in `.github/scripts/` are Bash.
- `fix_relocs.py` runs in the legacy CentOS 7 image, so it must work on Python 3.6. All Python here uses only the standard library.
- Keep shell scripts with LF line endings (`.gitattributes` enforces this).
- Match the indentation of the file you are editing.
- Shell must pass ShellCheck with no new warnings.
- If you add a file the build needs, copy it into the image in both Dockerfiles where it applies, and add it to the workflow's `paths` filters so changes to it trigger a test build.

## Safety rules

Users load these modules into a running kernel as root.

- **Fail closed.** If discovery, a download, a patch, or a build step fails, stop with a clear error. Never fall back to a guessed kernel version, another platform's sources, or an older toolchain without saying so. CI makes one exception: if Synology's server sends a broken toolchain or kernel source, it skips that platform with a warning, except on a tag release.
- **Never weaken verification.** `verify-modules.sh` checks that every expected module was built, that its `vermagic` matches the platform's kernel exactly, and that 3.x modules contain only relocations the 3.10 loader accepts. Don't loosen these checks or ship a module that fails them.
- **Platforms come from Synology's archive.** Don't add a hand-maintained platform list. The only table to update is the kernel series table in `discover_platforms.py`, and only when Synology moves to a new kernel series.
- **Patches must be narrow.** `apply_patches.sh` changes kernel source. Each patch should change only what it must, say why in a comment, and report whether it applied.
- **Keep the layout on `main` stable.** [synology-docker](https://github.com/telnetdoogie-labs/synology-docker) downloads modules straight from `main` at `compiled_modules/<kernel>/<platform>/<module>.ko` and checks them against `compiled_modules/SHA256SUMS`, whose paths are relative to `compiled_modules/`. Don't change those paths, file names, or the `SHA256SUMS` format without an agreed issue and a matching change there.
- **Releases are immutable.** Don't change tagging, version numbering, or the merge-and-release steps without maintainer agreement. Keep actions pinned to a commit SHA and keep workflow permissions as narrow as they are now.

## Output for users

- Error messages should say what happened and what to do next, in plain words, as `entrypoint.sh` does for an unknown platform or the wrong image.
- Any command printed or documented for users to copy must work when pasted as-is.
- Keep output short. Don't add banners, emoji, or promotional links.

## Testing

Build in Docker on a Linux machine or in CI, never on the NAS:

```bash
docker build -t compile_modules .
docker run --privileged --rm -v ./compiled_modules:/compiled_modules:rw -e PLATFORM=apollolake compile_modules
```

For 3.10 platforms (avoton, braswell, bromolow, grantley, cedarview), build with the legacy image:

```bash
docker build -t compile_modules_legacy -f Dockerfile_legacy .
docker run --privileged --rm -v ./compiled_modules:/compiled_modules:rw -e PLATFORM=avoton compile_modules_legacy
```

Then check the output with `.github/scripts/verify-modules.sh compiled_modules/<kernel>/<platform> <kernel>`. Discard the changed `compiled_modules/` files before committing.

- Build at least one platform from each kernel series your change touches.
- CI builds every platform on your PR. If CI hasn't run yet (fork workflows need maintainer approval), say so.
- For changes to what a module contains, load it on real hardware: `insmod`, check `lsmod`, and use it (for example, start Docker).

## Being honest about testing

- A module that builds and passes `verify-modules.sh` is not a module that loads. Say whether you loaded it on a NAS.
- In the PR description, say exactly what you ran: which platforms you built, which NAS model and DSM version you loaded modules on, and what you didn't test.
- The legacy 3.10 builds haven't been tested on hardware. Don't claim they work unless you loaded them on a 3.10 NAS.

## AI disclosure

- Tick the AI box in the PR template and say which tool you used and how.
- Say what a human actually checked: what was read, what was run, and what was not.
- Non-maintainers may have only one AI-assisted PR open at a time.
- An agent must not approve or merge its own PR.

## Before you open a PR

- [ ] It's in scope, and it's one change
- [ ] There's an agreed issue, and the PR links it
- [ ] Nothing in `compiled_modules/` is changed
- [ ] No new tools, languages, or dependencies, unless agreed
- [ ] Built at least one platform per affected kernel series, and `verify-modules.sh` passes
- [ ] ShellCheck passes on changed scripts
- [ ] The PR description says what changed, why, how it was tested (including hardware), and how AI was used
