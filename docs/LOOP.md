# Depot loop

Sequential. One package per pass. Stop on a repeated failure, or when the next package is GCC 9.5 and `swapinfo` still shows 1125 MB.

Acceptance for a pass: the binary or library is built on ama-hpux00, `swpackage` succeeds, `swinstall` on this host succeeds, a version or link check passes, the recipe is on `main`, and the `.depot` is a GitHub release. HP C and the Porting Centre gcc 4.6.1 are not published.

| Pass | Package | State |
|------|---------|-------|
| 1 | GNU make 4.4.1 | done, release `gmake-4.4.1` |
| 2 | zlib 1.4 | done, release `zlib-1.4` (replaces 1.3.1) |
| 3 | xz 5.8.5 | done, release `xz-5.8.5` |
| 4 | bash 5.3.20 | done, release `bash-5.3.20` |
| 5 | perl 5.44.0 | done, release `perl-5.44.0` |
| 6 | OpenSSL 3.5.10 | done, release `openssl-3.5.10` |
| 7 | prngd 0.9.29 | done, release `prngd-0.9.29` |
| 8 | OpenSSL 3.5.10 rebuild | done (egd; release asset replaced) |
| 9 | OpenSSH 10.6p2 | done, release `openssh-10.6p2` |
| 10 | curl 8.24.0 | done, release `curl-8.24.0` |
| 11 | sudo 1.9.17p2 | done, release `sudo-1.9.17p2` |
| — | pgrep 1.0 | done, release `pgrep-1.0` (`/opt/pgrep/bin/pgrep`) |
| 12 | ncurses 6.5 | done, release `ncurses-6.5` |
| 13 | zsh 5.9 | done, release `zsh-5.9` |
| 14 | mtr 0.95 | done, release `mtr-0.95` |
| 15 | Python 3.8.20 | done, release `python3-3.8.20` |
| 16 | ansible-core 2.13.13 | recipe + source staged (needs python3; see NOTES) |
| — | GCC 9.5.0 | built and swinstalled as `gcc95` (`/opt/gcc95` links to `/build/opt/gcc95`); no release yet |
| 17 | ntp 4.2.8p18 | built and swinstalled (`/opt/ntp/bin/ntpd`); no release yet |
| 18 | tmux 3.8a | done, release `tmux-3.8a` |
| — | GCC 15.3.0 | built and swinstalled as `gcc15` (`/opt/gcc15` links to `/build/opt/gcc15`). Rebuilt on 2026-12-22 with the atomic functions in libgcc (`recipes/gcc15/resume.sh`) and swinstalled again on 2026-12-23; the installed compiler links a threaded C++ program, shared and static. No release yet |
| — | btop 1.4.8 | built with GCC 15 and the collector in `recipes/btop/hpux`; swinstalled 2026-12-23 (`/opt/btop/bin/btop`); no release yet |
| — | bzip2 1.0.8, less 710, gzip 1.15, GNU tar 1.35 (`gtar`), GNU patch 2.8.1 (`gpatch`), rsync 3.5.2 | built 2026-12-22, each smoke-tested from its staged tree; swinstalled 2026-12-23; no release yet |
| — | curl 8.24.0, xz 5.8.5 static relink | the programs are linked with their libraries inside (`tools/depot-deps.sh` showed the published curl loading libcurl from the build tree); swinstalled 2026-12-23 over the same revisions; release assets not replaced |

Build host stays this C3700. The second C3700 is the install test when it arrives.

## Version notes

- Current ansible-core needs Python >= 3.13. This host gets **Python 3.8.20** + **ansible-core 2.13.13**.
- btop needs C++23 and an HP-UX collector. Both are in the repo: `recipes/gcc15` and `recipes/btop/hpux`.
