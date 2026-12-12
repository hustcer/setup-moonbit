# Changelog
All notable changes to this project will be documented in this file.

## [1.27] - 2026-12-12

### Bug Fixes

- Stage MoonBit updates before replacing toolchain (#119)
- Validate archives and protect Windows updates (#121)
- Prefer 7z for archive extraction on Windows

### Features

- Print MoonBit toolchain versions after setup
- Resume interrupted MoonBit downloads (#122)

## [1.26] - 2026-11-10

### Miscellaneous Tasks

- Try to fix ci error

### Deps

- Upgrade hustcer/setup-nu & Nu to latest version
- Upgrade nu to 0.117.0 & hustcer/setup-nu

## [1.25] - 2026-09-04

### Deps

- Upgrade Nu to 0.114.1
- Upgrade hustcer/setup-nu to v3.27 and Nu to 0.115
- Upgrade Nu to 0.115.1

## [1.23] - 2026-07-21

### Breaking Changes

- Drop macOS Intel (`darwin-x86_64`) support, which has been removed by the official install scripts (#116)

### Features

- Sync `moonbit.nu` with the latest official install scripts: create `moonx` link for `moon` and remove `AGENTS.md` linking (#114)
- Support `MOONBIT_INSTALL_DEV` env var to install dev channel binaries (#116)
- Support ARM64 Windows by installing the x86_64 build via emulation (#117)
- Print binary verification and shell completion notes after installation (#117)

### Bug Fixes

- Fail fast on download HTTP errors by adding `-f` to curl (#116)
- Exit with non-zero code when core bundling fails instead of continuing silently (#116)

### Deps

- Upgrade hustcer/setup-nu to v3.25 & Nu to 0.113.1
- Upgrade actions/checkout to v7 (#115)

## [1.22] - 2026-05-22

### Bug Fixes

- Resolve action path at runtime so container jobs work (#107)

### CI

- Install CA certificates in container test job
- Use pull_request and local action ref to actually test PR changes (#109)

### Tests

- Add container job test case for #107 (#108)

### Miscellaneous Tasks

- Use Official DeepSeek V4 pro model for code review


## [1.21] - 2026-05-22

### Bug Fixes

- Fix core bundle fetching by separating remote URL suffix from local file name


## [1.20] - 2026-04-21

### Features

- Add ubuntu-22.04-arm runner support (#46)

### Deps

- Upgrade Nu to 0.111.0
- Upgrade Nu to 0.112.2

## [1.19] - 2026-02-10

### Bug Fixes

- Fix bundling of core due to upstream changes (#98)

## [1.18] - 2026-01-23

### Features

- Add user agent for assets downloading (#91)
- Use curl instead of aria2c to avoid 403 error

### Miscellaneous Tasks

- Update README.md
- Pin Nu to 0.108 for upstream-check.yml
- Update Nushell to 0.110.0 (#96)

### Deps

- Upgrade `nushell` to v0.108.0
- Upgrade hustcer/setup-nu to v3.21
- Upgrade actions/checkout to v6 (#93)
- Update Nu to 0.109.1 (#94)
- Upgrade hustcer/setup-nu to v3.22 & Nu

## [1.17] - 2025-09-20

### Features

- Add `--warn-list -a` flags for moon bundle
- Honor `MOONBIT_INSTALL_VERSION` for installing moon bins
- Update `moonbit.nu` with latest upstream changes (#88)

### Deps

- Upgrade `actions/checkout` to v5
- Upgrade `nushell` to v0.107.0

## [1.16] - 2025-07-25

### Bug Fixes

- Fix getting Nu binary path for Nushell 0.106

### Miscellaneous Tasks

- Try testing 0.6.18+8382ed77e
- Improve output logs

### Deps

- Upgrade `Nu` to 0.106 and pin `hustcer/setup-nu` to **v3.20** (#77)

## [1.15] - 2025-06-11

### Features

- Add `nightly` version support (#75)

### Miscellaneous Tasks

- Print core assets url while downloading (#73)
- Upgrade `Nu` to 0.105 and pin [`hustcer/setup-nu`](https://github.com/hustcer/setup-nu) to v3.19 (#76)

## [1.13] - 2025-05-19

### Miscellaneous Tasks

- Update setup `bleeding` version (#68)
- Update version names and rename `nightly` to `pre-release` align with the official ones (#70)

## [1.12] - 2025-03-15

### Features

- Add bundle core for `llvm` backend support with bleeding version (#58)

### Miscellaneous Tasks

- Upgrade Nushell to `0.103.0`
- Add `upstream-check.yml` workflow to update upstream scripts automatically

## [1.11.0] - 2025-02-17

### Features

- Add DeepSeek Code review support by `hustcer/deepseek-review`
- Add support for specifying Moonbit Core version by `core-version` input (#55)

### Miscellaneous Tasks

- Update README (#53)

### Deps

- Upgrade Nushell to v0.102 (#51)

## [1.10] - 2025-01-29

**Celebrate Chinese New Year with our festive update!** 🐉✨

### Bug Fixes

- Unzip zip ball and override existing files without prompting on Windows (#40)
- Create one and only one failed alert issue for failed jobs in daily checking (#48)

### Features

- Support setting moon home by `MOONBIT_HOME` env var (#38)

## [1.9.0] - 2025-01-08

### Bug Fixes

- Fix basic workflow error
- Fix setup moonbit scripts for the latest release (#34)

### Miscellaneous Tasks

- Add daily checking badge

### Refactor

- Remove common.nu (#30)

### Deps

- Upgrade Nu to v0.101 (#32)

## [1.8.0]

### Features

- Add nightly version support (#25)
- Add bleeding version support (#27)

### Miscellaneous Tasks

- Update daily checking workflow, add develop and main branch check

### Refactor

- Add bundle-core helper

## [1.7.0] - 2024-11-08

### Features

- Add wasm-gc bundle target for moonbit core lib (#20)
- Upgrade `Nushell` to v0.99.1

### Miscellaneous Tasks

- Change action icon from code to circle
- Quiet unzip output for Windows (#23)
- Add cspell checking hook
- Add milestone workflow (#18)

## [1.6.1] - 2024-09-16

### Features

- Add `setup-core` input support
- Add `bleeding` version support for macOS only

### Miscellaneous Tasks

- Try to remove GITHUB_TOKEN env setting

## [1.6.0] - 2024-09-16

### Bug Fixes

- Fix just fetch command
- Fix moonbit setup and release scripts

### Features

- Add download specified version of moonbit toolchains support
- Add version input to action

### Miscellaneous Tasks

- Change bin dir from ~/.moon to ~/.moon/bin
- Update Nu to v0.97.1

### Deps

- Upgrade actions/checkout and use latest version of Nu for action

## [1.5.1] - 2024-05-05

### Features

- Make sure major version tag always point to the latest semver tag that has the same major version

## [1.5] - 2024-04-27

### Features

- Add `moon_cove_report` download support for non-Windows OS

### Deps

- Upgrade to Nu v0.92.2 for the shell engine
- Upgrade setup-nu to v3.10 to fix macOS arm64 support


## [1.3] - 2024-03-07

### Bug Fixes

- Fix `aria2c` download for local Windows machine
- Fix daily checking workflow, create an issue if it fails
- Fix all workflows
- Fix `just release` task

### Features

- Add daily checking workflow to make sure `setup-moonbit` works, close #1 (#3)
- Make moonbit.nu works on both Github runners and local machine
- Use `http get` instead of `aria2c` for binary downloading when `aria2c` is not installed (#9)
- Add moondoc command

### Miscellaneous Tasks

- Use ubuntu-latest instead of ubuntu-22.04 in workflows
- Upgrade Nu to 0.91.0
- Turn off fail fast for daily workflow

## [1.2] - 2023-11-02

### Refactor

- Use modules instead of embedded scripts

## [1.1] - 2023-11-02

### Bug Fixes

- Embed scripts into action.yml

## [1.0] - 2023-11-02

### Documentation

- Add README.md

### Features

- Add setup-moonbit Action for Windows, Ubuntu and macOS support

### Miscellaneous Tasks

- Test moon new and run

