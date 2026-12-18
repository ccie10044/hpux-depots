# Depot loop

Sequential. One package per pass. Stop on a repeated failure, or when the next package is GCC 9.5 and `swapinfo` still shows 1125 MB.

Acceptance for a pass: the binary or library is built on ama-hpux00, `swpackage` succeeds, `swinstall` on this host succeeds, a version or link check passes, the recipe is on `main`, and the `.depot` is a GitHub release. HP C and the Porting Centre gcc 4.6.1 are not published.

| Pass | Package | State |
|------|---------|-------|
| 1 | GNU make 4.4.1 | done, release `gmake-4.4.1` |
| 2 | zlib 1.3.1 | done, release `zlib-1.3.1` |
| 3 | xz 5.8.5 | done, release `xz-5.8.5` |
| 4 | bash 5.3.20 | done, release `bash-5.3.20` |
| 5 | perl 5.44.0 | done, release `perl-5.44.0` |
| 6 | OpenSSL 3.5.10 | done, release `openssl-3.5.10` |
| 7 | prngd 0.9.29 | done, release `prngd-0.9.29` |
| 8 | OpenSSL 3.5.10 rebuild | in progress (seed from egd/prngd; man pages at last poll) |
| 9 | OpenSSH 10.6p2 | recipe ready; waiting on pass 8 |
| 10 | curl 8.24.0 | recipe staged |
| 11 | sudo 1.9.17p2 | recipe staged |
| — | GCC 9.5 | blocked on RAM (1125 MB) |
| — | GCC 15 | waits on GCC 9.5 |
| — | btop 1.4.8 | source + recipe staged; needs GCC 15 + `src/hpux` port (see `recipes/btop/NOTES.md`) |

Build host stays this C3700. The second C3700 is the install test when it arrives.
