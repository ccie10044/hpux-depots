#!/usr/bin/sh
# Run coreutils' own test suite in the tree build.sh left and sum it up. Run
# as root on ama-hpux00 after build.sh, as the other suites are. Nothing is
# installed: the tests put the tree's src/ in front of PATH.
#   sh /sd/xfer/recipes/coreutils-check.sh [<srcdir>]
# The summary is printed, the full log is /build/log/coreutils-check.log and
# the result is in /var/tmp/coreutils-check-build.status.
#
# What plain "make check" does as root, and what this run leaves out:
# - 44 tests are for root only (all_root_tests in tests/local.mk), and they
#   run when root runs the suite. They mount and unmount file systems,
#   chroot, change owners, and one opens the disk device under the tree for
#   writing (tests/dd/skip-seek-past-dev.sh). all_root_tests= takes all 44
#   out of the list.
# - 49 tests would fail or do harm as root and skip themselves (skip_if_root_
#   in init.cfg). Four of them name "/" as an operand: rm/r-root,
#   chown/preserve-root, chmod/only-op and touch/not-owner. They know root by
#   what the tree's own "id -u" prints, so this script stops before the suite
#   when that program does not print what HP's id prints.
# - The other tests work in directories they make under the tree. They do
#   start the tree's dd, on files there: this script refuses to run unless
#   COREUTILS_SUITE_STARTS_DD=yes is in its environment.
# A user who is not root would run those 49 tests too, and would need the
# whole tree to be his. That run is not needed for a first result.
#
# SUBDIRS=. keeps make out of gnulib-tests, as build.sh did. gnulib's own
# tests are a second run:
#   sh /sd/xfer/tools/gnulib-check.sh coreutils /build/src/coreutils-9.13
# The suite looks for bash (/usr/local/bin) to run its scripts, because HP sh
# has no "local", and for perl (/opt/perl/bin) to run the 64 tests written in
# it; make-check.sh puts both on PATH. RUN_EXPENSIVE_TESTS and
# RUN_VERY_EXPENSIVE_TESTS stay unset, which skips 19 tests and the 41 runs
# of factor.
src=${1:-/build/src/coreutils-9.13}

# Held: 49 test scripts of the suite start the tree's dd, and a suite that
# starts dd is not run on this host until its owner has said so
# (tools/suite-scan.sh). The one who has that word sets the variable.
if [ "${COREUTILS_SUITE_STARTS_DD:-}" != yes ]; then
  echo "coreutils-check: not run. The suite starts dd; see the header of this script."
  exit 1
fi

want=`/usr/bin/id -u`
got=`"$src/src/id" -u 2>&1`
if [ "$got" != "$want" ]; then
  echo "coreutils-check: $src/src/id -u printed [$got] and /usr/bin/id -u [$want]; the suite is not run"
  exit 1
fi
# tools/make-check.sh, staged with the tools.
mc=/sd/xfer/tools/make-check.sh
[ -f "$mc" ] || mc=/sd/xfer/recipes/make-check.sh
exec sh "$mc" coreutils "$src" check SUBDIRS=. all_root_tests=
