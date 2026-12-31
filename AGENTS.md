# AGENTS.md — hpux-depots

## Purpose
Current, CVE-patched open-source software for HP-UX 11i v1 (11.11) on PA-RISC, packaged as SD-UX depots. `recipes/<name>/` holds a build script and product spec per package; `tools/` holds build, test, and release helpers.

## Setup
- Builds run on the build host `ama-hpux00` (HP 9000/785 C3700, HP-UX B.11.11), build area `/build`.
- Recipes and tools are staged on the build host under `/sd/xfer/`. See `README.md`.

## Test
- On the build host: `sh /sd/xfer/tools/make-check.sh <name> /build/src/<tree>` (package test suite).
- `tools/depot-deps.sh` checks library dependencies; `tools/release-check.sh ~/hpux-out` compares GitHub release depots with local builds.

## Build
- `sh /sd/xfer/tools/tmux-build.sh start <name> /sd/xfer/recipes/build-<name>.sh` in tmux session `build`.

## Deploy
- Releases are published as GitHub release depots. Install with `swinstall -s /path/to/<depot> \*` or `tools/install-over.sh`. Publish only when Neil asks.

## Do not touch
- Secrets come from `~/git/.env`. Never commit them, and never print them.
- Do not change installed system files on the build host (for example `sshd_config`) without Neil.
- Off-limits repos: `~/git/agents/grok-bot/rules/off-limits.md`.

Shared rules: ~/git/agents/grok-bot/rules/INDEX.md
