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
| — | GCC 9.5 | blocked on RAM (1125 MB) |
| 18 | tmux 3.8a | done, release `tmux-3.8a` |
| — | GCC 15.3.0 | building in tmux window `gcc15-resume2` since 2026-12-22 21:09 (`recipes/gcc15/resume.sh`); compiler built, target libraries not yet |
| — | btop 1.4.8 | source + recipe staged; needs GCC 15 + `src/hpux` port |

Build host stays this C3700. The second C3700 is the install test when it arrives.

## Version notes

- Current ansible-core needs Python >= 3.13. This host gets **Python 3.8.20** + **ansible-core 2.13.13**.
- btop needs C++23 and an HP-UX collector; not started at 1125 MB RAM.
