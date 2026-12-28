# AGENTS.md

Guidance for AI agents (and the people steering them) contributing to this repository. Read this before opening an issue or pull request. Human contributors are welcome to follow it too.

## What this project is

`synology-kernelmodules` builds the optional kernel modules that Synology leaves out of DSM 7 (`iptable_raw.ko`, `ip6table_raw.ko`, and `overlay.ko`), mainly so newer Docker releases run on Synology NAS devices. It builds them with Synology's own toolchains and kernel sources, one set per platform, and publishes them in `compiled_modules/` and as GitHub releases.

Most users never build anything. They download the modules for their platform, copy them to `/lib/modules`, and load them as root with `insmod`, often following another project's guide. A module built for the wrong kernel fails to load, and a bad one can crash the NAS. Judge every change from their point of view.

## A person has to be involved

We accept AI-assisted work. We don't review work that no person has read. If you are an agent:

- **Stop before you submit.** Don't open an issue or PR, or post a comment or review, on your own. Prepare the branch and a draft, then hand both to the person you are working for. Submit only after they have read the whole diff or draft and told you to go ahead. A request to "fix this and open a PR" made before they saw the result doesn't count.
- **Identify yourself.** Start the body of every AI-assisted issue and PR with this line:

  ```text
  AI-assisted: <tool and model> | Read by a person: <yes/no> | Loaded on a NAS: <yes/no>
  ```

  Start comments you write with `AI-assisted: <tool and model>`.

- **Don't answer for the person.** Write "yes" or tick a template box only if it really happened: they told you they read it, or one of you ran it. If you don't know, the answer is "no".
- **Use the template.** `gh pr create --body` and the API skip it, so copy in `.github/PULL_REQUEST_TEMPLATE.md` and fill it out, including the AI box and how you used the tool. For issues, use the headings from the matching form in `.github/ISSUE_TEMPLATE/`.
- **Let the person explain why.** They should say in their own words what problem they hit and why this change fixes it. They also need to understand the change well enough to answer review comments. Don't post generated replies they haven't read.
- **Non-maintainers may have only one AI-assisted PR open at a time.**
- **Never approve or merge your own PR.**

If nobody has read the code, don't open a PR. Open an issue that describes the problem instead: what happened, what you expected, the NAS model, platform, and DSM version, and the exact error. That is more useful to us than unread code. Report only problems someone has actually hit or reproduced, not ones guessed from reading the code.

PRs that no person has read will be closed without review.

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
7. **Agree on it first.** A small bug fix can go straight to a PR. Anything bigger, including every new module, needs an issue where a maintainer has agreed. Link the issue if there is one (`Fixes #123`), but don't open one only to have something to link.
8. **Use conventional commit titles**, such as `fix: ...`, `feat: ...`, `docs: ...`, `ci: ...`. Release notes group changes by these prefixes, so write a clear PR title. Don't hand-write release notes.
9. **Look for existing work.** Search open and closed issues and PRs first. Don't open a second PR for the same change, or bring back a declined idea unless you have new information.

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

## Before you open a PR

- [ ] A person has read the whole diff, can explain it, and said to submit it
- [ ] The PR body starts with the `AI-assisted:` line, if AI was used, and includes the filled-out template
- [ ] It's in scope, it's one change, and nobody has already proposed it
- [ ] There's an agreed issue and the PR links it, unless it's a small bug fix
- [ ] Nothing in `compiled_modules/` is changed
- [ ] No new tools, languages, or dependencies, unless agreed
- [ ] Built at least one platform per affected kernel series, and `verify-modules.sh` passes
- [ ] ShellCheck shows no new warnings on changed scripts
- [ ] The PR description says what changed, why, how it was tested (including hardware), what wasn't, and how AI was used
