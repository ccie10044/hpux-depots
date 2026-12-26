#!/usr/bin/sh
# The test suite of libxml2 2.15.4, in the tree its depot was built from.
# Run three times on 2026-12-25 (queue jobs 264, 267 and 268); the third
# passed. "make check" there:
# - compiles the check programs of the top directory (runtest, runsuite,
#   runxmlconf, testapi, testcatalog, testchar, testdict, testlimits,
#   testparser, testrecurse, testModule and the static testdso), the
#   sixteen programs of example/ (compiled, not run) and fuzz/genSeed and
#   fuzz/testFuzzer;
# - runs, as the lines of the one rule check-local: runtest (every file of
#   test/ against the answers in result/), testrecurse, testapi,
#   testcatalog, testchar, testdict, testparser, testModule (prints "Module
#   support not compiled in" in this build), runxmlconf (the W3C suite is
#   not in the release: no xmlconf directory, so it counts no test),
#   runsuite (the XML Schema and RELAX NG suites under test/),
#   test/scripts/test.sh with ./xmllint --shell, and test/catalogs/test.sh
#   and test_sgml.sh with ./xmlcatalog --shell;
# - in fuzz/: writes the seed files with genSeed and runs testFuzzer over
#   them.
#
# The suite runs as root. What was read before the first run, in the
# release and with the patterns of tools/suite-scan.sh over its *.c, *.h,
# *.sh, *.am, *.in and files without a suffix (2026-12-25, on the
# workstation; run tools/suite-scan.sh on the tree all the same):
# - no dd anywhere;
# - no socket(), connect(), bind(), gethostbyname() or getaddrinfo() in any
#   file of the release, library and tests alike: 2.15 has no HTTP client.
#   The http:// names in testparser.c, testcatalog.c and the test documents
#   are namespace names, text for the URI functions, or are answered by a
#   loader the test installs itself (example.invalid, example.org);
# - no system(), popen(), fork() or exec in a test program;
# - no device but /dev/null, no /tmp and no TMPDIR in the tests; the hits
#   for /tmp are libtool's and install-sh's, which "make check" does not
#   reach in a static build;
# - the files written are all in the build tree: <name>.res in its top
#   directory (runtest, removed by name after each test), runxmlconf.log,
#   runsuite.log, shell.out, shell.err, catalog.out, catalog_sgml.out and
#   mycatalog (the scripts remove theirs by name), writer1.tmp is not
#   written because example/ is only compiled, and fuzz/seed/*.
# The three greps below ask the tree the same questions again and this
# script refuses to start the suite when one of them finds something: a
# tree that is not the release that was read.
#
# Two things differ from a plain "make check":
# - make runs with -i. check-local is one rule, and a plain make ends it
#   at the first program that reports a failed test; with -i every line
#   runs and a failed one is marked "(ignored)" in the log. This script
#   counts those marks and writes the status itself: CHECK_DONE:0 when
#   there is none.
# - test/scripts/test.sh compares with "diff -u", which HP's diff does not
#   have: every one of its tests would count as failed for the usage
#   message alone. A small diff that turns -u into -c is first on the path
#   of the run. Only whether diff prints something counts there, and HP's
#   diff -c prints "No differences encountered" for two equal files: on
#   the first run of this script every scripts test was reported for that
#   line alone, so the stand-in drops it.
# - runtest.c, the program with most of the tests, calls setenv(), which
#   this libc does not have (its Windows branch uses putenv): on the first
#   run it did not link and none of its tests ran. The setenv() of
#   recipes/stunnel/setenv.c is compiled here and put on the link line of
#   runtest alone.
#
# The test programs are compiled as the library was, with the forced
# printf header (CPPFLAGS of the configure run): they take lengths from
# snprintf() as the library does (runtest.c: "snprintf(...) >= 499"), and
# none of them tests the libc.
S=/build/src/libxml2-2.15.4
D=/build/tmp/libxml2-suite
log=/build/log/libxml2-check.log
st=/var/tmp/libxml2-check-build.status
if [ ! -x "$S/xmllint" ] || [ ! -f "$S/Makefile" ]; then
  echo "CHECK_FAIL:no built tree $S" > $st
  echo "no built tree $S: run build-libxml2.sh first"
  exit 1
fi
# The three questions. A file that matches is printed.
bad=0
if grep -l -E '(^|[^A-Za-z0-9_./-])dd +(if|of|bs|count|conv|seek|skip)=' \
    "$S"/Makefile.am "$S"/fuzz/Makefile.am "$S"/example/Makefile.am \
    "$S"/test/scripts/test.sh "$S"/test/catalogs/test.sh \
    "$S"/test/catalogs/test_sgml.sh; then
  echo "REFUSE: the files above start dd"
  bad=1
fi
if grep -l -E '(^|[^A-Za-z0-9_])(socket|connect|gethostbyname|getaddrinfo|sendto) *\(' \
    "$S"/*.c "$S"/fuzz/*.c "$S"/example/*.c; then
  echo "REFUSE: the files above open a network connection"
  bad=1
fi
if grep -l -E '(^|[^A-Za-z0-9_])(system|popen|fork|execl|execv|execvp) *\(|"/tmp|/tmp/[a-zA-Z]|TMPDIR' \
    "$S"/run*.c "$S"/test*.c "$S"/fuzz/*.c "$S"/example/*.c \
    "$S"/test/scripts/test.sh "$S"/test/catalogs/test.sh \
    "$S"/test/catalogs/test_sgml.sh; then
  echo "REFUSE: the files above start a program or name /tmp"
  bad=1
fi
if [ "$bad" != 0 ]; then
  echo "CHECK_FAIL:the tree is not the release that was read" > $st
  exit 1
fi
# The suite runs with XML_CATALOG_FILES unset (below), and the library then
# reads /etc/xml/catalog when there is one. This host has none; with one,
# the run would read a file that is not part of the test.
if [ -f /etc/xml/catalog ] || [ -h /etc/xml/catalog ]; then
  echo "CHECK_FAIL:/etc/xml/catalog exists" > $st
  echo "/etc/xml/catalog exists: the suite runs with XML_CATALOG_FILES unset and would read it"
  exit 1
fi
# A directory of the run: the diff below, and HOME and TMPDIR for whatever
# reads them (the compiler's temporary files).
if [ -d "$D" ]; then
  mv "$D" "$D.old.$$"
fi
mkdir -p "$D/bin"
cat > "$D/bin/diff.new" << 'EOF'
#!/usr/bin/sh
# diff for test/scripts/test.sh of libxml2: HP's diff has no -u.
if [ "$1" = "-u" ]; then
  shift
  rc=0
  out=$(/usr/bin/diff -c "$@") || rc=$?
  if [ -n "$out" ] && [ "$out" != "No differences encountered" ]; then
    printf '%s\n' "$out"
  fi
  exit $rc
fi
exec /usr/bin/diff "$@"
EOF
chmod 755 "$D/bin/diff.new"
mv "$D/bin/diff.new" "$D/bin/diff"
HOME=$D
TMPDIR=$D
export HOME TMPDIR
# setenv() for runtest.
if [ ! -f /sd/xfer/recipes/stunnel-setenv.c ]; then
  echo "CHECK_FAIL:no /sd/xfer/recipes/stunnel-setenv.c" > $st
  echo "no /sd/xfer/recipes/stunnel-setenv.c (recipes/stunnel/setenv.c, staged)"
  exit 1
fi
if ! PATH=/usr/local/pa20_32/bin:/usr/bin /opt/gcc95/bin/gcc -O2 -c -o "$D/hpux-setenv.o" /sd/xfer/recipes/stunnel-setenv.c; then
  echo "CHECK_FAIL:setenv.c did not compile" > $st
  echo "recipes/stunnel/setenv.c did not compile"
  exit 1
fi
# What the library and xmllint read from the environment. Not set, as in
# upstream's own runs: the catalog tests are written for that. The default
# catalog, /etc/xml/catalog, does not exist on this host.
unset XML_CATALOG_FILES SGML_CATALOG_FILES XML_DEBUG_CATALOG XMLLINT_INDENT RNG_INCLUDE_LIMIT || true
# The path of tools/make-check.sh with that directory in front. A variable
# on the command line of make is in the environment of what make starts.
# HP's ld leaves its output file behind when a link ends with an
# unsatisfied symbol, without the execute bits. The first run of this
# script left such a runtest: on the second, make called it up to date
# and the shell answered "Permission denied".
if [ -f "$S/runtest" ] && [ ! -x "$S/runtest" ]; then
  echo "runtest is the output of a failed link (no execute bit): removed, make links it again"
  rm -f "${S:?}/runtest"
fi
# runtest_LDADD is the line of Makefile.am with the object behind it; make
# expands the three names itself.
sh /sd/xfer/tools/make-check.sh libxml2 "$S" check -i \
  "PATH=$D/bin:/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin:/usr/local/bin" \
  "runtest_LDADD=\$(THREAD_LIBS) \$(Z_LIBS) \$(LDADDS) $D/hpux-setenv.o"
# What make itself ended with: -i passes over a failed command, not over a
# missing rule or a makefile that cannot be read.
mrc=`sed -n 's/^CHECK_DONE://p' $st`
# The programs' own counts: runtest, testrecurse, runxmlconf and runsuite
# end with "Total <n> tests, ...", each part of them with "Ran <n> tests";
# fuzz/testFuzzer with "Successfully tested <n> inputs".
echo "--- totals"
grep -n -E '^Total [0-9]+ tests|^Successfully tested [0-9]+ inputs' "$log" | cut -c1-160
echo "--- parts with errors"
grep -n -E '^Ran [0-9]+ tests, [0-9]+ errors|errors were expected' "$log" | cut -c1-160 | head -n 40
echo "--- the scripts"
grep -n -E '^## (Scripts|Catalog|SGML catalog) regression tests|^[A-Za-z0-9_.-]+ result$' "$log" | cut -c1-160 | head -n 40
# The lines of check-local (and of the compiles) that failed.
n=`grep -c 'Error [0-9]* (ignored)' "$log"`
echo "--- lines that failed: $n"
for l in `grep -n 'Error [0-9]* (ignored)' "$log" | cut -d: -f1 | head -n 30`; do
  sed -n "${l}p" "$log" | cut -c1-160
done
echo "--- compile errors"
grep -n -E ' error: |undefined reference|Unsatisfied symbols|not found' "$log" | cut -c1-160 | head -n 20
# The directory of the run: its one file by name, then rmdir. Anything
# else in it is a file nobody expected, and is listed.
rm -f "${D:?}/bin/diff" "${D:?}/hpux-setenv.o"
rmdir "$D/bin"
rmdir "$D" || { echo "--- the run left files in $D:"; ls -la "$D"; }
# CHECK_DONE:0: no line of the run failed, and the programs printed their
# totals (four of them end with one: runtest, testrecurse, runxmlconf and
# runsuite).
if [ "$mrc" = 0 ] && [ "$n" = 0 ] && grep -E '^Total [0-9]+ tests' "$log" > /dev/null; then
  echo "CHECK_DONE:0" > $st
else
  echo "CHECK_DONE:1" > $st
fi
