#!/usr/bin/sh
# The test suite of libxslt 1.1.45, in the tree its depot was built from.
# Run on 2026-12-25 (queue job 269, 34 seconds): runtest 748 tests, no
# errors; four DocBook outputs differ in one line each, a link whose url
# attribute begins with a line break and comes out with eleven spaces in
# front. libxslt 1.1.45 on libxml2 2.15.2 on the workstation prints the
# same, so the expected files are older than the parser; the status of
# this script stays 1 for them. "make check" there:
# - compiles three check programs: xsltproc/testThreads (in this build its
#   test is compiled out: no <pthread.h> was given to configure, and
#   libxml2 has no threads), tests/fuzz/testTargets and tests/runtest;
# - runs, a directory after the other:
#   xsltproc: testThreads, with its output in /dev/null;
#   tests/xmlspec: the XML specification through xmlspec.xsl, twice, with
#     "xsltproc -timing" (the times are printed, so the heading
#     "REC-xml-20001006 result" appears in every run);
#   tests/multiple: one stylesheet that writes 25 files with xsl:document
#     into tests/multiple/out;
#   tests/xinclude: one document with and without --xinclude;
#   tests/XSLTMark: 40 stylesheets of the XSLTMark benchmark; perl writes
#     their documents db100.xml, db1000.xml and db10000.xml first
#     (dbgen.pl, a counter, nothing random);
#   tests/docbook: one book through the DocBook stylesheets of 2002 that
#     the release carries (html, fo, xhtml, and html in chunks);
#   tests/fuzz: testTargets, two calls of the fuzzing entry points;
#   tests: runtest, every *.xsl of REC2, REC, general, encoding, documents,
#     numbers, keys, namespaces, extensions, reports and exslt/* against the
#     answers beside it. It ends with "Total <n> tests, no errors" or with
#     the count of errors and status 1.
#   The directories libxslt, libexslt and doc have nothing to check.
#
# The suite runs as root. What was read before the first run, in the
# release (2026-12-25, on the workstation; run tools/suite-scan.sh on the
# tree all the same):
# - no dd in any Makefile.am of the tests or in dbgen.pl;
# - no socket(), connect(), gethostbyname(), getaddrinfo() or sendto() in
#   any *.c of libxslt, libexslt, xsltproc, tests and tests/fuzz, and
#   libxml2 2.15 has no HTTP client. Four of the directories start
#   xsltproc without --nonet; a name with http:// in a test document (the
#   DOCTYPE of the DocBook book, namespace names) is then a file that does
#   not exist. This script also reads the import list of the built
#   xsltproc and refuses when it has a socket or resolver function;
# - no system(), popen(), fork() or exec in a test program, no /tmp and no
#   TMPDIR in the test programs and their makefiles;
# - the files written are all in the build tree: .memdump, debug, *.out,
#   *.res, *.tmp, db*.xml, result/ and out/ under tests/<directory>. Most
#   are removed by the rule that wrote them; what stays (the db*.xml of
#   XSLTMark, the .memdump files, the result directories of docbook) stays
#   in the tree. runtest writes nothing (only with -u, which "make check"
#   does not give it). No stylesheet of the tests names a file outside
#   its directory for xsl:document, xt:document or exsl:document.
# doc/Makefile.am has a rule "rebuild" that names a stylesheet by URL;
# "make check" does not reach it, and this script starts no other target.
# The three greps below ask the tree the same questions again and this
# script refuses to start the suite when one of them finds something: a
# tree that is not the release that was read.
#
# The Makefile rules of xmlspec, multiple, xinclude, XSLTMark and docbook
# never fail: they print what diff found. So the status of this script is
# CHECK_DONE:0 only when make ended with 0, runtest printed its total
# without errors, and the log has no line of a diff ("< " or "> " at the
# start). The lines are printed.
#
# The test programs are compiled as the library was: without the forced
# printf header (libxslt needs none; see recipes/libxslt/build.sh).
S=/build/src/libxslt-1.1.45
D=/build/tmp/libxslt-suite
log=/build/log/libxslt-check.log
st=/var/tmp/libxslt-check-build.status
if [ ! -x "$S/xsltproc/xsltproc" ] || [ ! -f "$S/Makefile" ] || [ ! -f "$S/tests/Makefile" ]; then
  echo "CHECK_FAIL:no built tree $S" > $st
  echo "no built tree $S: run build-libxslt.sh first"
  exit 1
fi
# The three questions. A file that matches is printed.
bad=0
if grep -l -E '(^|[^A-Za-z0-9_./-])dd +(if|of|bs|count|conv|seek|skip)=' \
    "$S"/Makefile.am "$S"/tests/Makefile.am "$S"/tests/*/Makefile.am \
    "$S"/xsltproc/Makefile.am "$S"/doc/Makefile.am \
    "$S"/tests/XSLTMark/dbgen.pl; then
  echo "REFUSE: the files above start dd"
  bad=1
fi
if grep -l -E '(^|[^A-Za-z0-9_])(socket|connect|gethostbyname|getaddrinfo|sendto) *\(' \
    "$S"/libxslt/*.c "$S"/libexslt/*.c "$S"/xsltproc/*.c \
    "$S"/tests/*.c "$S"/tests/fuzz/*.c; then
  echo "REFUSE: the files above open a network connection"
  bad=1
fi
if grep -l -E '(^|[^A-Za-z0-9_])(system|popen|fork|execl|execv|execvp) *\(|"/tmp|/tmp/[a-zA-Z]|TMPDIR' \
    "$S"/xsltproc/testThreads.c "$S"/tests/*.c "$S"/tests/fuzz/*.c \
    "$S"/tests/Makefile.am "$S"/tests/*/Makefile.am \
    "$S"/xsltproc/Makefile.am "$S"/tests/XSLTMark/dbgen.pl; then
  echo "REFUSE: the files above start a program or name /tmp"
  bad=1
fi
if [ "$bad" != 0 ]; then
  echo "CHECK_FAIL:the tree is not the release that was read" > $st
  exit 1
fi
# The built xsltproc holds libxml2, libxslt and libexslt, the same
# archives the check programs are linked with. It imports no socket call
# and no name lookup from the libc; malloc shows that the list was read.
imp=$(/usr/ccs/bin/odump -slimportlist "$S/xsltproc/xsltproc" 2> /dev/null | awk '{ print $NF }')
net=$(echo "$imp" | grep -c -E '^(socket|connect|bind|listen|accept|send|sendto|recv|recvfrom|gethostbyname|gethostbyaddr|getaddrinfo|getnameinfo|getservbyname|res_init|res_query)$')
mal=$(echo "$imp" | grep -c '^malloc$')
if [ "$mal" = 0 ] || [ "$net" != 0 ]; then
  echo "CHECK_FAIL:the import list of xsltproc" > $st
  echo "the import list of $S/xsltproc/xsltproc: $mal lines for malloc (want one or more), $net socket or resolver functions (want 0)"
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
# A directory of the run: HOME and TMPDIR for whatever reads them (the
# compiler's temporary files).
if [ -d "$D" ]; then
  mv "$D" "$D.old.$$"
fi
mkdir -p "$D"
HOME=$D
TMPDIR=$D
LC_ALL=C
export HOME TMPDIR LC_ALL
# What the libraries and xsltproc read from the environment. Not set, as
# in upstream's own runs. SOURCE_DATE_EPOCH would change date:date-time().
unset XML_CATALOG_FILES SGML_CATALOG_FILES XML_DEBUG_CATALOG RNG_INCLUDE_LIMIT || true
unset LIBXSLT_PLUGINS_PATH SOURCE_DATE_EPOCH || true
sh /sd/xfer/tools/make-check.sh libxslt "$S" check
# What make itself ended with.
mrc=$(sed -n 's/^CHECK_DONE://p' $st)
# The parts that ran, runtest's counts, and the headings under which the
# Makefile rules print what diff found (xmlspec prints its two headings in
# every run, with the times).
echo "--- parts"
grep -n -E '^## Running ' "$log" | cut -c1-160
echo "--- runtest"
grep -n -E '^Total [0-9]+ tests|^Ran [0-9]+ tests' "$log" | cut -c1-160 | head -n 40
echo "--- headings of differences"
grep -n -E '^(result|[A-Za-z0-9_.-]+ result|REC-xml-20001006 \(show.diff.markup\) result)$' "$log" | cut -c1-160 | head -n 60
# Lines of a diff: the wanted and the written output differ.
n=$(grep -c -E '^[<>] ' "$log")
echo "--- lines of a diff: $n"
grep -n -E '^[<>] ' "$log" | cut -c1-160 | head -n 40
echo "--- errors of runtest"
grep -n -E '^(Result|Error) for .* failed|^file .* is [0-9]+ bytes, result is|^failed to ' "$log" | cut -c1-160 | head -n 40
echo "--- compile and make errors"
grep -n -E ' error: |undefined reference|Unsatisfied symbols|not found|\*\*\* ' "$log" | cut -c1-160 | head -n 20
# The directory of the run is empty unless something wrote into HOME or
# TMPDIR and left it there; that is listed.
rmdir "$D" || { echo "--- the run left files in $D:"; ls -la "$D"; }
# CHECK_DONE:0: make ended with 0, runtest counted no error, and no rule
# printed a difference.
if [ "$mrc" = 0 ] && [ "$n" = 0 ] && grep -E '^Total [0-9]+ tests, no errors' "$log" > /dev/null; then
  echo "CHECK_DONE:0" > $st
else
  echo "CHECK_DONE:1" > $st
fi
