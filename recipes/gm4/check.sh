#!/usr/bin/sh
# The test suite of GNU m4, in the tree its depot was built from, and then
# gnulib's own tests, which "make check" does not reach on 11.11: two of the
# test programs do not compile, and automake builds them all before it runs
# one. m4 keeps gnulib's tests in "tests", not in "gnulib-tests".
sh /sd/xfer/tools/make-check.sh gm4 /build/src/m4-1.4.21
sh /sd/xfer/tools/gnulib-check.sh gm4 /build/src/m4-1.4.21 tests
