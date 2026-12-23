# hpux-depots

Current, CVE-patched open-source software for HP-UX 11i v1 (11.11) on PA-RISC, packaged as SD-UX depots.

The last public 11.11 builds (HP-UX Porting and Archive Centre, Merijn's ITRC builds) stop at OpenSSH 6.4p1–7.6p1 and OpenSSL 1.0.2. This repo holds the recipes to build current releases and package them with `swpackage`.

## Layout

| Path | What |
|------|------|
| `recipes/<name>/` | Build script and `<name>.psf` product spec for one package |
| `tools/tmux-build.sh` | Runs a build in a tmux session on the build host |
| `tools/depot-deps.sh` | Lists what a depot's programs load from outside `/usr/lib`; exit 1 when a program depends on the build tree |
| `tools/pstat-sz.c` | Prints a process's real sizes from `pstat_getproc()`; `ps -o vsz` leaves out `mmap` and under-reports the compiler |
| `docs/` | Notes written so they can become a blog post |
| Releases | Built `.depot` files, attached to GitHub Releases (not committed) |

## Build host

`ama-hpux00`: HP 9000/785 C3700, HP-UX B.11.11. Build area `/build` (`src`, `pkg`, `stage`, `depots`).

Depots are cut on the build host as each package is built. HP C and the Porting Centre gcc 4.6.1 stay off GitHub. A second C3700 is the install test when it arrives. This machine stays the build host.

## Published

| Release | What it installs |
|---------|------------------|
| `gmake-4.4.1` | `/opt/gmake/bin/make` (GNU make 4.4.1) |
| `zlib-1.4` | `/opt/zlib` (libz 1.4, shared `libz.sl.1.4`) |
| `xz-5.8.5` | `/opt/xz/bin/xz` (XZ Utils 5.8.5, `liblzma.sl.13`) |
| `bash-5.3.20` | `/opt/bash/bin/bash` (bash 5.3.20) |
| `perl-5.44.0` | `/opt/perl/bin/perl` (perl 5.44.0; peep.c `S_maybe_multideref` forced `-O0` for gcc 4.6.1) |
| `openssl-3.5.10` | `/opt/openssl` (OpenSSL 3.5.10 LTS; `--with-rand-seed=egd,os`; shared libs under `lib/pa1.1`, set `SHLIB_PATH`; needs prngd) |
| `prngd-0.9.29` | `/opt/prngd` (EGD socket `/var/run/egd-pool`; no `/dev/random` on 11.11) |
| `openssh-10.6p2` | `/opt/openssh` (OpenSSH 10.6p2; needs openssl + zlib + prngd) |
| `curl-8.24.0` | `/opt/curl` (curl 8.24.0; needs openssl + zlib + prngd) |
| `pgrep-1.0` | `/opt/pgrep/bin/pgrep` and `pkill` (HP-UX 11.11 has no stock pgrep) |
| `sudo-1.9.17p2` | `/opt/sudo/bin/sudo` (sudo 1.9.17p2; static sudoers, zlib from `/opt/zlib`) |
| `ncurses-6.5` | `/opt/ncurses` (ncurses 6.5 widec, `libncursesw.sl`) |
| `zsh-5.9` | `/opt/zsh/bin/zsh` (zsh 5.9; needs `/opt/ncurses`) |
| `mtr-0.95` | `/opt/mtr/sbin/mtr` (mtr 0.95; needs `/opt/ncurses`) |
| `python3-3.8.20` | `/opt/python3/bin/python3` (Python 3.8.20; needs `/opt/openssl`, `/opt/zlib`, and prngd) |
| `tmux-3.8a` | `/opt/tmux/bin/tmux` (tmux 3.8a; libevent 2.1.13 linked in; needs `/opt/ncurses`; adds a `tmux-256color` entry to the HP-UX terminfo database) |

## Run a build

Builds run in the tmux session `build` on the build host, one at a time, so they outlive the ssh connection. `tools/tmux-build.sh` is staged as `/sd/xfer/tools/tmux-build.sh`.

```sh
sh /sd/xfer/tools/tmux-build.sh start <name> /sd/xfer/recipes/build-<name>.sh
sh /sd/xfer/tools/tmux-build.sh status
tmux attach -t build        # watch it; detach with C-b d
```

Output goes to the window and to `/build/log/<name>-build.log`. The last line of the log is the exit status. The recipe still writes `/var/tmp/<name>-build.status`.

## Recipe drafts on the build host

`/usr/bin/recipe-agent <package>` reads `/sd/xfer/recipes/build-<package>.sh`, the matching `.psf`, and `/build/log/<package>-build.log`. It asks `brain` at `https://llm.dcloud.run/v1` and writes a draft under `/build/recipe-agent/<package>/`. It does not replace the live recipe and it does not start the build. The key stays in `/var/adm/recipe-agent/curl.conf`, mode 600.

## Install a release depot

```sh
swinstall -s /path/to/<name>-<version>-hppa-11.11.depot \*
```
