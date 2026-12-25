#!/usr/bin/sh
# The test suite of jq 1.8.2, in the tree its depot was built from: jq's own
# test files run with "jq --run-tests" (jq.test, man.test, onig.test and the
# rest). The shell script tests/shtest is left out: it starts dd on
# /dev/urandom, and a suite that starts dd is not run on this host until its
# owner has said so (tools/suite-scan.sh). TESTS below is the list of the
# package's Makefile without it.
#
# "make check" links jq again: the same code with a new link time in its
# header. A second run therefore stops at the cmp below until the staged
# program has been copied back into the tree.
#
# The suite runs as root. tools/suite-scan.sh found no test that names a
# device or writes under a system directory. Every test script asks for a
# directory with "mktemp -d -t jqXXXXXX" and removes it when it ends. HP's
# mktemp has no such form ("couldn't generate a unique pathname"), and the
# scripts then stop at "Your OS does not support mktemp(1) -d". The mktemp
# written here is first on the path of the run: it makes a new directory
# under /build/tmp/jq-suite and answers only when mkdir has just made it.
S=/build/src/jq-1.8.2
M=/build/pkg/jq-1.8.2/opt/jq/bin/jq
B=/build/stage/jq-check-bin
D=/build/tmp/jq-suite
cmp "$S/jq" "$M" || { echo "CHECK_FAIL:the staged jq is not the one in $S" > /var/tmp/jq-check-build.status; exit 1; }
mkdir -p "$B" "$D"
cat > "$B/mktemp.new" << 'EOF'
#!/usr/bin/sh
# mktemp -d -t <name>XXXXXX: the one form the tests of jq ask for.
if [ "$1" != "-d" ] || [ "$2" != "-t" ] || [ -z "$3" ] || [ $# != 3 ]; then
  echo "mktemp of recipes/jq/check.sh: only -d -t <template>" >&2
  exit 2
fi
base=`echo "$3" | sed 's/X*$//'`
n=0
while [ $n -lt 100 ]; do
  d=/build/tmp/jq-suite/$base.$$.$n
  if mkdir "$d" 2> /dev/null; then
    echo "$d"
    exit 0
  fi
  n=`expr $n + 1`
done
exit 1
EOF
chmod 755 "$B/mktemp.new"
mv "$B/mktemp.new" "$B/mktemp"
# The path of tools/make-check.sh with that directory in front. A variable on
# the command line of make is in the environment of what make starts.
sh /sd/xfer/tools/make-check.sh jq "$S" check \
  "PATH=$B:/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin:/usr/local/bin" \
  "TESTS=tests/mantest tests/jqtest tests/utf8test tests/base64test tests/uritest tests/optionaltest tests/onigtest tests/manonigtest"
# The counts of "jq --run-tests" are in the log of each test script.
for t in jqtest mantest onigtest manonigtest optionaltest base64test uritest utf8test; do
  l="$S/tests/$t.log"
  [ -f "$l" ] || continue
  echo "--- $t: `grep -E '^[0-9]+ of [0-9]+ tests passed' "$l" | paste -s -d' ' -`"
  grep -E '^\*\*\* |^Test #[0-9]+: .* failed|^jq: error' "$l" | cut -c1-200 | head -n 20
done
echo "--- directories the tests left in $D: `ls "$D" | wc -l | tr -d ' '`"
