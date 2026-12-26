#!/usr/bin/sh
# GNU Parallel 20261122 for HP-UX 11.11: parallel, sem, niceload, parsort,
# sql, parset and env_parallel. Perl and shell scripts, nothing is compiled.
#
# Runs as root on ama-hpux00:
#   sh /sd/xfer/recipes/build-parallel.sh > /build/log/parallel-20261122.log 2>&1
#
# Source: https://ftp.gnu.org/gnu/parallel/parallel-20261122.tar.bz2
#   sha256 95d3f68a482561c68fbc1a136b7e10098b7068493451b53380b322388403aa6f
#   The same sum is in FreeBSD's sysutils/parallel/distinfo and in Homebrew's
#   Formula/p/parallel.rb. gpgv with https://ftp.gnu.org/gnu/gnu-keyring.gpg:
#   good signature of Ole Tange <tange@gnu.org>, RSA key
#   CDA01A4208C4F74506107E7BD1AB451688888888, made 2026-11-23.
#
# How this recipe differs from "./configure && make install":
#
# - Neither is run. The release's make has nothing to compile; it only makes
#   the manual again from the .pod files, with tools this host has not. The
#   scripts and the pages of the release are copied here one by one, and sem
#   is a link to parallel (src/parallel and src/sem are the same file; the
#   program looks at the name it was started with).
#
# - The first lines. The release says "#!/usr/bin/env perl", "#!/usr/bin/perl"
#   and "#!/usr/bin/env bash". root's PATH may have HP's perl 5.8 or none, so
#   the staged scripts name /opt/perl/bin/perl, /usr/bin/sh and the shell of
#   the depot an env_parallel file is for.
#
# - recipes/parallel/hpux.patch. The release starts "perl" by its bare name
#   for eleven kinds of work on this host: the filter behind "ps -ef" at
#   every start, the load, the free memory, the swap activity, --compress,
#   --shellquote, --pipe, --group-by, --tty, every job when no bash is in
#   PATH, and niceload --prg. They use the perl that runs the script now.
#   What goes to another host through ssh still says "perl": the path there
#   is that host's business. Every local run of the smoke test has a "perl"
#   first in its PATH that logs the call and fails, and the log has to stay
#   empty. parsort finds parallel beside itself and bash in its depot, and
#   takes one thread when the number is not known (it read all its input and
#   printed nothing). Its named pipes go into a directory of their own that
#   it empties: bash leaves those of a <(...) inside another one behind when
#   there is no /dev/fd. env_parallel --install and parset --install write the
#   lines for bash, zsh and mksh only, with the installed path.
#
# - What is left out. parcat needs a perl with threads ("use threads"), and
#   this perl has none; so do the options --shard and --bin. The probe
#   checks that the claim is still true. env_parallel.ash, .dash, .pdksh and
#   .fish are for shells this host has not; .csh and .tcsh are not tested by
#   anything here; .sh and .ksh are parsed with HP's /usr/bin/sh -n and
#   /usr/bin/ksh -n below, the answer goes to the log and to README.hpux, and
#   the files are not in the depot.
#
# - The citation notice (citation_notice(), src/parallel line 6663) is left
#   as it is. It is printed on standard error when that is a terminal, from
#   the fifth run of a user on, until "parallel --citation" has been run.
#   The check in a tmux pane below wants to see it. README.hpux names
#   --citation.
#
# - The longest command line. Parallel finds it by trying: /usr/bin/echo is
#   started with 324, 5184, 82944, 1327104 ... characters and then the limit
#   is halved in (real_max_length(), line 15190 on; about 16 starts for an
#   ARG_MAX of 2048000). It does so at the first start of each user and keeps
#   the number in ~/.parallel/tmp/sshlogin/<hostname>/linelen. No option turns
#   the search off (parse_sshlogin(), line 5670, asks for the number in every
#   run); a number written into that file before the first run does, and test
#   2 shows it. The time of the first and of the second run is measured,
#   printed and written into README.hpux.
#
# - Open files. A process starts with a limit of 60 here. Parallel tries how
#   many jobs fit before it starts the first (line 9443 on: 12 descriptors
#   and 4 for each job), says "Only enough file handles to run N jobs in
#   parallel" and goes on with N. Test 12 asks for 50 jobs, reads N, and does
#   it again after "ulimit -n 200". README.hpux gives the two numbers.
#
# - --load, --memfree and --noswap depend on the columns of HP's ps and
#   vmstat. They are measured, not required: README.hpux says for each what
#   it did here. --memfree reads the fifth number of "vmstat 1 1" as KB; the
#   probe prints it beside what top says, because HP's vmstat is believed to
#   count pages of 4 KB (the option would then see a quarter of the free
#   memory, which errs on the careful side).
#
# - Remote hosts. No test starts ssh. recipes/parallel/fakessh.pl is given
#   with --ssh and with PARALLEL_SSH; it logs its arguments and runs the
#   command here. The host name of the test is host.example.invalid and is
#   never looked up.
#
# - No test suite. The archive holds src/ and the documents and no test of
#   any kind (the project keeps its own in its repository, and they need
#   other hosts).
#
# - The gates for compiled programs have nothing to look at.
#   tools/depot-deps.sh runs and must print nothing; tools/depot-names.sh is
#   a report.
set -e
stopall() {
  "$TM" -S "$T/tmux.sock" kill-server > /dev/null 2>&1 || true
  # parsort's "cat > <fifo>" jobs lead process groups of their own. One whose
  # reader never came waits in open() for ever, so on a failed run they are
  # stopped by process id, found by the name of the test's own directory.
  for stop_pid in $(ps -ef | grep "$T/tmp/psort" | grep -v grep | awk '{ print $2 }'); do
    kill -9 "$stop_pid" || true
  done
}
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/parallel-build.status; stopall || true' EXIT
trap 'exit 143' HUP INT TERM

VER=20261122
TARBALL=/sd/xfer/src/parallel-${VER}.tar.bz2
TARSUM=95d3f68a482561c68fbc1a136b7e10098b7068493451b53380b322388403aa6f
PREFIX=/opt/parallel
SRC=/build/src/parallel-${VER}
STAGE=/build/pkg/parallel-${VER}
DEPOT=/build/depots/parallel-${VER}
PSF=/build/src/parallel.psf
P="$STAGE$PREFIX"
T=/build/tmp/parallel-check.$$
PERL=/opt/perl/bin/perl
BASH=/opt/bash/bin/bash
ZSH=/opt/zsh/bin/zsh
MKSH=/opt/mksh/bin/mksh
SQLITE=/opt/sqlite/bin/sqlite3
BZIP2=/opt/bzip2/bin/bzip2
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
# The tmux depot, or the one in the stage of its recipe (as recipes/lynx).
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux
SH=/usr/bin/sh
R=/sd/xfer/recipes
RUN=$R/parallel-run.pl
BINS="parallel niceload parsort sql parset env_parallel env_parallel.bash env_parallel.zsh env_parallel.mksh"
MAN1="env_parallel niceload parallel parset parsort sem sql"
MAN7="parallel_alternatives parallel_book parallel_design parallel_examples parallel_tutorial"

# The other recipes ask for the assembler directory of GCC 9.5. Nothing is
# compiled here; the host is taken as set up when it is there.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib): the build host is not set up"
  exit 1
fi
# The depot goes to /sd/out at the end. The recipe makes no mount.
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
# What the staged programs would read outside the scratch directory: the
# system-wide profile of parallel, and the system-wide aliases of sql.
for f in /etc/parallel/config /etc/parallel/sshloginfile /etc/sql/aliases; do
  if [ -f "$f" ] || [ -h "$f" ]; then
    echo "REFUSE: $f exists, and the programs of the smoke test would read it"
    exit 1
  fi
done
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
unset COLUMNS LINES || true
unset PARALLEL PARALLEL_HOME PARALLEL_SHELL PARALLEL_SSH PARALLEL_ENV || true
unset PERL5LIB PERL5OPT PERLLIB ENV CDPATH TMUX || true

for f in "$PERL" "$BASH" "$ZSH" "$MKSH" "$SQLITE" "$BZIP2" "$GTAR" "$TM" "$SH" \
    /usr/bin/ksh /usr/bin/patch /usr/bin/sleep /usr/bin/printf \
    /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for f in "$TARBALL" "$R/parallel.psf" "$R/parallel.configure" \
    "$R/parallel.unconfigure" "$RUN" "$R/parallel-probe.pl" \
    "$R/parallel-fakessh.pl" "$R/parallel-hpux.patch" \
    /sd/xfer/tools/man-hpux.pl /sd/xfer/tools/man-scan.pl /sd/xfer/tools/man-check.pl \
    /sd/xfer/tools/man-body.pl /sd/xfer/tools/depot-deps.sh \
    /sd/xfer/tools/depot-names.sh /sd/xfer/tools/depot-buildpaths.pl; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is not staged"
    exit 1
  fi
done
for n in tbl neqn nroff col cksum awk sed find sort cmp diff head tail wc tr cp \
    gzip ps hostname uptime tput stty; do
  if ! type "$n" > /dev/null 2>&1; then
    echo "REFUSE: no $n in $PATH"
    exit 1
  fi
done
for f in run probe fakessh; do
  "$PERL" -c "$R/parallel-$f.pl" || { echo "REFUSE: perl does not take $R/parallel-$f.pl"; exit 1; }
done
if [ -d "$PREFIX" ]; then
  echo "note: $PREFIX exists on this host; no program of the test has it in its PATH"
fi

# --- helpers begin
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# show <file>: its first 40 lines, 300 characters of each.
show() {
  "$PERL" -e 'my $n = 0; while (<>) { chomp; print substr($_, 0, 300), "\n"; last if ++$n >= 40 }' "$1"
}
# infile <file> <text>: status 0 when the text is in the file, as a plain
# string. A file that is not there ends the build.
infile() {
  if [ ! -f "$1" ]; then
    echo "SMOKE FAIL: no file $1"
    exit 1
  fi
  "$PERL" -e 'my ($f, $s) = @ARGV; open my $h, "<", $f or exit 2; local $/; my $t = <$h>; $t = "" if !defined $t; exit(index($t, $s) >= 0 ? 0 : 1)' "$1" "$2"
}
has() {
  if ! infile "$1" "$2"; then
    echo "SMOKE FAIL: $3: no [$2] in $1"
    show "$1"
    exit 1
  fi
}
now() {
  "$PERL" -e 'print time'
}
# manfmt <page> <output name> <last heading> <phrase> ...: format the page
# as man does. No line on standard error, the last heading of the page, and
# the phrases. White space and hyphens are taken out of both sides before
# the comparison: nroff breaks lines at them. tools/man-body.pl takes the
# headers and footers of the sheets out, which can fall into a phrase.
manfmt() {
  m_page=$1
  m_out=$2
  m_last=$3
  shift 3
  cp /dev/null "$m_out.err"
  tbl -TX "$m_page" 2>> "$m_out.err" | neqn 2>> "$m_out.err" | nroff -man 2>> "$m_out.err" | col -bx > "$m_out.txt"
  head -n 20 "$m_out.err"
  eq "$(wc -l < "$m_out.err" | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in $m_page"
  if ! grep "^ *$m_last" "$m_out.txt" > /dev/null; then
    echo "SMOKE FAIL: the formatted $m_page has no heading \"$m_last\", its last one"
    tail -n 20 "$m_out.txt"
    exit 1
  fi
  "$PERL" /sd/xfer/tools/man-body.pl < "$m_out.txt" > "$m_out.body" || {
    echo "SMOKE FAIL: man-body.pl did not find the sheets of HP's man macros in the formatted $m_page"
    exit 1
  }
  "$PERL" -e 'local $/; my $t = <STDIN>; $t = "" if !defined $t; $t =~ s/[\s-]+//g; for my $w (@ARGV) { (my $k = $w) =~ s/[\s-]+//g; index($t, $k) >= 0 or die "SMOKE FAIL: the formatted page does not say [$w]\n" }' \
    "$@" < "$m_out.body"
}
# page <name> <directory> <suffix>: format <directory>/<name>.<1 or 7>. The
# phrases are lines of the release's pages that hold a quote, a backslash or
# a dollar sign, read in the source of each page.
page() {
  g_f="$2/man1/$1.1"
  g_o="$T/$3-$1"
  case "$1" in
    env_parallel)
      manfmt "$g_f" "$g_o" 'SEE ALSO' 'env_parallel - export environment to GNU parallel' \
        '# Record the "clean" environment (this only needs to be run once)' \
        "alias myalias='echo Aliases'" ;;
    niceload)
      manfmt "$g_f" "$g_o" 'SEE ALSO' 'niceload - slow down a program when the load average is above a certain limit' \
        '$, >, and " that should not be interpreted by the shell.' ;;
    parallel)
      manfmt "$g_f" "$g_o" 'SEE ALSO' 'parallel - build and execute shell command lines from standard input' \
        "Notice how spaces, \\'s, \"'s, and \$'s need to be quoted." \
        'Note how the $ and " need to be quoted using \.' ;;
    parset)
      manfmt "$g_f" "$g_o" 'SEE ALSO' 'parset - set shell variables in parallel' \
        'parset data ::: "${cmd[@]}"' \
        "\"echo '<<joe  \\\"double  space\\\"  cartoon>>'\"" ;;
    parsort)
      manfmt "$g_f" "$g_o" 'SEE ALSO' 'parsort - Sort (big files) in parallel' \
        'Change the number of sorts run concurrently to N.' ;;
    sem)
      manfmt "$g_f" "$g_o" 'SEE ALSO' 'sem - semaphore for executing shell command lines in parallel' \
        "sem -j 2 'sleep 1;echo 1 finished'; echo sem 1 exited" \
        'sem -j+0 gzip $i ";" echo done' ;;
    sql)
      manfmt "$g_f" "$g_o" 'SEE ALSO' 'sql - execute a command on a database determined by a dburl' \
        "sql -n pg:/// '\\dt' | parallel --colsep '\\|' -r sql pg:/// DROP TABLE {2};" \
        "If the arguments contain '\\n' or '\\x0a' this will be replaced with a" ;;
    parallel_alternatives)
      manfmt "$2/man7/$1.7" "$g_o" 'SEE ALSO' 'parallel_alternatives - Alternatives to GNU parallel' \
        'printf "%s\n" foo bar baz | parallel "touch /tmp/{1}.foo"' ;;
    parallel_book)
      manfmt "$2/man7/$1.7" "$g_o" 'Advanced usage' 'Learn GNU Parallel in 5 minutes' \
        "# If your system does not have 'seq', replace 'seq' with 'jot'" ;;
    parallel_design)
      manfmt "$2/man7/$1.7" "$g_o" 'Historical decisions' 'Design of GNU Parallel' \
        "parallel echo '\\*' ::: This will not" ;;
    parallel_examples)
      manfmt "$2/man7/$1.7" "$g_o" 'SEE ALSO' 'GNU PARALLEL EXAMPLES' \
        'print "exclusively\n";' ;;
    parallel_tutorial)
      manfmt "$2/man7/$1.7" "$g_o" 'Spread the word' 'GNU Parallel Tutorial' \
        'cat num_%header | parallel --header 2 --pipe -N3 echo JOB{#}\;cat' ;;
    *) echo "SMOKE FAIL: no phrases known for the page $1"; exit 1 ;;
  esac
}
# line1 <file of the release> <its first line> <staged file> <first line there>:
# copy with another first line, and nothing else changed.
line1() {
  "$PERL" -e '
    my ($in, $old, $out, $new) = @ARGV;
    local $/;
    open my $h, "<:raw", $in or die "$in: $!\n";
    my $t = <$h>;
    index($t, "$old\n") == 0 or die "FAIL: $in does not begin with the line [$old]\n";
    substr($t, 0, length($old)) = $new;
    open my $o, ">:raw", $out or die "$out: $!\n";
    print $o $t;
    close $o or die "$out: $!\n";
  ' "$1" "$2" "$3" "$4" || exit 1
  chmod 755 "$3"
}

# pr <name> [NAME=value ...] <program> [argument ...]
# One program of the test, through run.pl: standard input from the file IN,
# LIM seconds, the working directory W, the home HOMEDIR, the PATH LPATH and
# the job shell /usr/bin/sh unless the caller names others. Standard output
# goes to $T/<name>.out, standard error to $T/<name>.err, the exit status to
# RC. LPATH begins with a "perl" that logs its call and fails.
pr() {
  r_n=$1
  shift
  RC=0
  "$PERL" "$RUN" "in=$IN" "$LIM" "$W" "$HOMEDIR" "PATH=$LPATH" \
    "TMPDIR=$T/tmp" "PARALLEL_SHELL=$SH" "$@" > "$T/$r_n.out" 2> "$T/$r_n.err" || RC=$?
}
bad() {
  echo "SMOKE FAIL: $2"
  echo "exit status $RC; standard output:"
  show "$T/$1.out"
  echo "standard error:"
  show "$T/$1.err"
  exit 1
}
# want <name> <status> <what>: that exit status, nothing on standard error,
# and no file left in the TMPDIR of the run.
want() {
  [ "$RC" = "$2" ] || bad "$1" "$3: exit status $RC, want $2"
  [ ! -s "$T/$1.err" ] || bad "$1" "$3: something on standard error"
  notmp "$1" "$3"
}
notmp() {
  n_l=$(find "$T/tmp" ! -type d -print)
  if [ -n "$n_l" ]; then
    echo "$n_l"
    bad "$1" "$2: files left in TMPDIR"
  fi
}
# gives <name> <what> <line> ...: standard output is these lines.
gives() {
  g_n=$1
  g_w=$2
  shift 2
  printf '%s\n' "$@" > "$T/want.txt"
  if ! cmp "$T/want.txt" "$T/$g_n.out"; then
    echo "want:"
    show "$T/want.txt"
    bad "$g_n" "$g_w: not the expected lines"
  fi
}
# gives0 <name> <what>: standard output is empty.
gives0() {
  [ ! -s "$T/$1.out" ] || bad "$1" "$2: something on standard output"
}
# gone <process id> <name>: the process is not there any more, or is not the
# program it was. HP's ps takes -o with UNIX95 in its environment.
gone() {
  i=0
  while [ $i -lt 15 ]; do
    c=$(UNIX95=1 ps -p "$1" -o comm= 2> /dev/null) || c=
    case "$c" in
      *"$2"*) ;;
      *) return 0 ;;
    esac
    sleep 1
    i=$((i + 1))
  done
  echo "SMOKE FAIL: process $1 ($c) is still there"
  exit 1
}
# --- helpers end

# Checksums. cksum is the system's own; sha256 through perl's Digest::SHA.
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "3738937053 2784354" "cksum and size of $TARBALL"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of $TARBALL"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
HOME0=${HOME:-/}
TMPDIR0=${TMPDIR:-}
W=$T/work-directory-of-the-test
mkdir -p "$T"
mkdir "$T/home" "$T/home-without-bash" "$T/home-of-the-pane" "$T/home-of-install" \
  "$T/tmp" "$T/decoy" "$T/man" "$T/man/man1" "$T/man/man7" "$W"
chmod 700 "$T/home" "$T/home-without-bash" "$T/home-of-the-pane" "$T/tmp"
HOME="$T/home"
TMPDIR="$T/tmp"
export HOME TMPDIR
ulimit -c 0

# In two steps: a pipeline would hide a failure of bzip2.
"$BZIP2" -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in $BINS sem env_parallel.sh env_parallel.ksh parcat; do
  if [ ! -f "$SRC/src/$f" ]; then
    echo "FAIL: the archive did not unpack to $SRC: no src/$f"
    exit 1
  fi
done
cd "$SRC"
cmp src/parallel src/sem || { echo "FAIL: src/sem is not src/parallel, and cannot be a link to it"; exit 1; }

# The cheap steps that nobody has seen on this host come first.
echo "== probe: $(date)"
rc=0
"$PERL" "$RUN" file 300 "$T" "$T/home" "$PERL" "$R/parallel-probe.pl" "$T" "$BASH" > "$T/probe.out" 2>&1 || rc=$?
cat "$T/probe.out"
eq "$rc" "0" "exit status of the probe"
pline() {
  sed -n "s/^$1=//p" "$T/probe.out"
}
eq "$(pline perl-5.10-or-later)" "yes" "probe: the perl is 5.10 or later"
eq "$(pline threads)" "no" "probe: the perl has threads (yes: parcat, --shard and --bin could be in this depot after all)"
eq "$(pline modules)" "ok" "probe: the perl modules the programs load"
eq "$(pline env-before-inside-after)" "2,0,2" "probe: two variables before, inside and after a block with local %ENV"
eq "$(pline ps-header)" "yes" "probe: the first line of ps -ef has a column COMMAND"
eq "$(pline ps-pid-and-parent)" "yes" "probe: ps -ef has a process and its parent in columns 2 and 3"
eq "$(pline hostname)" "ok" "probe: hostname prints one word"
eq "$(pline job-group)" "ok" "probe: a process group of its own, stopped with a signal"
eq "$(pline links)" "2" "probe: the number of links of a file with two names"
eq "$(pline flock)" "ok" "probe: flock on a file under $T"
eq "$(pline bash-process-substitution)" "[one two ]" "probe: <( ) in $BASH"
eq "$(pline probe)" "done" "probe: ran to its end"
# $^X, which the programs start their other perls with, is the path in the
# first line of a script.
cat > "$T/print-the-interpreter" << EOF
#!$PERL -w
print "\$^X\\n";
EOF
chmod 755 "$T/print-the-interpreter"
x=$("$T/print-the-interpreter")
eq "$x" "$PERL" "\$^X in a script that begins with #!$PERL -w"
# run.pl gives a program what it names and nothing else.
PARALLEL=--no-such-option PARALLEL_ENV=stray "$PERL" "$RUN" file 60 "$T" "$T/home" MARK=x /usr/bin/env > "$T/env.out" 2>&1 || { cat "$T/env.out"; echo "SMOKE FAIL: run.pl with /usr/bin/env"; exit 1; }
eq "$(grep -c '^PARALLEL' "$T/env.out" || true)" "0" "PARALLEL variables of the caller that got through run.pl"
eq "$(grep -c '^MARK=x$' "$T/env.out" || true)" "1" "a variable given to run.pl"

echo "== manual pages: $(date)"
for n in $MAN1; do
  "$PERL" /sd/xfer/tools/man-hpux.pl -s < "src/$n.1" > "$T/man/man1/$n.1"
  page "$n" "$T/man" man
done
for n in $MAN7; do
  "$PERL" /sd/xfer/tools/man-hpux.pl -s < "src/$n.7" > "$T/man/man7/$n.7"
  page "$n" "$T/man" man
done

echo "== patch: $(date)"
/usr/bin/patch -p0 < "$R/parallel-hpux.patch"
if ls src/*.rej > /dev/null 2>&1; then
  ls src/*.rej
  echo "FAIL: hunks of parallel-hpux.patch were rejected"
  exit 1
fi
eq "$(grep -c 'HP-UX:' src/parallel || true)" "10" "hunks in the patched src/parallel"
eq "$(grep -c 'HP-UX:' src/niceload || true)" "1" "hunks in the patched src/niceload"
eq "$(grep -c 'HP-UX:' src/parsort || true)" "7" "comments of the patch in src/parsort"
eq "$(grep -c 'HP-UX:' src/env_parallel || true)" "3" "comments of the patch in src/env_parallel"
eq "$(grep -c 'HP-UX:' src/parset || true)" "3" "comments of the patch in src/parset"

# HP's own shells and the files the release has for them: does each parse?
# The answer goes to README.hpux; the files are not in the depot.
parses() {
  p_rc=0
  "$PERL" "$RUN" file 120 "$T" "$T/home" "$1" -n "$2" > "$T/parse.out" 2>&1 || p_rc=$?
  show "$T/parse.out"
  if [ "$p_rc" = 0 ] && [ ! -s "$T/parse.out" ]; then
    PARSES="is parsed without an error"
  else
    PARSES="is not parsed (status $p_rc)"
  fi
  echo "$1 -n $2: $PARSES"
}
parses /usr/bin/sh "$SRC/src/env_parallel.sh"
PARSE_SH=$PARSES
parses /usr/bin/ksh "$SRC/src/env_parallel.ksh"
PARSE_KSH=$PARSES

echo "== stage: $(date)"
mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/man/man7" "$P/share/doc/parallel"
line1 src/parallel '#!/usr/bin/env perl' "$P/bin/parallel" "#!$PERL"
line1 src/niceload '#!/usr/bin/perl -w' "$P/bin/niceload" "#!$PERL -w"
line1 src/parsort '#!/usr/bin/perl' "$P/bin/parsort" "#!$PERL"
line1 src/sql '#!/usr/bin/perl -w' "$P/bin/sql" "#!$PERL -w"
line1 src/parset '#!/usr/bin/env bash' "$P/bin/parset" "#!$SH"
line1 src/env_parallel '#!/usr/bin/env bash' "$P/bin/env_parallel" "#!$SH"
line1 src/env_parallel.bash '#!/usr/bin/env bash' "$P/bin/env_parallel.bash" "#!$BASH"
line1 src/env_parallel.zsh '#!/usr/bin/env zsh' "$P/bin/env_parallel.zsh" "#!$ZSH"
line1 src/env_parallel.mksh '#!/usr/bin/env mksh' "$P/bin/env_parallel.mksh" "#!$MKSH"
ln -s parallel "$P/bin/sem"
for n in $MAN1; do
  cp "$T/man/man1/$n.1" "$P/share/man/man1/$n.1"
done
for n in $MAN7; do
  cp "$T/man/man7/$n.7" "$P/share/man/man7/$n.7"
done
for f in CITATION CREDITS NEWS README LICENSES/GPL-3.0-or-later.txt \
    LICENSES/GFDL-1.3-or-later.txt LICENSES/CC-BY-SA-4.0.txt; do
  cp "$f" "$P/share/doc/parallel/"
done
for n in parallel niceload parsort sql; do
  "$PERL" -c "$P/bin/$n" || { echo "FAIL: perl does not take the staged $n"; exit 1; }
done
for n in parset env_parallel; do
  "$SH" -n "$P/bin/$n" || { echo "FAIL: $SH does not take the staged $n"; exit 1; }
done
"$BASH" -n "$P/bin/env_parallel.bash" || { echo "FAIL: bash -n env_parallel.bash"; exit 1; }
"$ZSH" -f -n "$P/bin/env_parallel.zsh" || { echo "FAIL: zsh -n env_parallel.zsh"; exit 1; }
"$MKSH" -n "$P/bin/env_parallel.mksh" || { echo "FAIL: mksh -n env_parallel.mksh"; exit 1; }

# --- smoke test begins
# Everything runs from the stage, as root but with a home, a TMPDIR and a
# working directory of its own. Nothing here talks to another host.
HN=$(hostname)
HOMEDIR="$T/home"
IN=/dev/null
LIM=300
CACHE=.parallel/tmp/sshlogin/$HN
# The decoy. Whatever starts "perl" by its bare name gets this one.
cat > "$T/decoy/perl" << EOF
#!$SH
echo "perl \$*" >> "$T/decoy.log"
exit 9
EOF
chmod 755 "$T/decoy/perl"
APATH="/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
LPATH="$T/decoy:$P/bin:/opt/bash/bin:$APATH"
# With the real perl: what stands for another host, and the shell functions
# of env_parallel, which start perl by name in the user's own shell.
OPATH="/opt/perl/bin:$P/bin:/opt/bash/bin:/opt/sqlite/bin:$APATH"
pr decoy perl -e 1
eq "$RC" "9" "exit status of the decoy perl, first in the PATH of the test"
rm -f "${T:?}/decoy.log"

echo "== test 0, versions: $(date)"
pr version "$P/bin/parallel" --version
want version 0 "parallel --version"
eq "$(head -n 1 "$T/version.out")" "GNU parallel $VER" "parallel --version"
pr version "$P/bin/sem" --version
want version 0 "sem --version"
eq "$(head -n 1 "$T/version.out")" "GNU parallel $VER" "sem --version (sem has no name of its own there, line 3351)"
for n in niceload parsort sql; do
  pr version "$P/bin/$n" --version
  want version 0 "$n --version"
  eq "$(head -n 1 "$T/version.out")" "GNU $n $VER" "$n --version"
done

# 1. The first run of a user, with the search for the longest command line,
#    and the second. PCHECK_MARK: the search empties %ENV for each command it
#    starts, and the jobs behind it still have to see the variable.
echo "== test 1, first run: $(date)"
t0=$(now)
pr first "PCHECK_MARK=still here" "$P/bin/parallel" -k -j2 'echo {} $PCHECK_MARK' ::: 1 2 3 4 5 6 7 8 9 10
t1=$(now)
want first 0 "ten jobs, -k -j2, first run"
gives first "ten jobs, -k -j2, first run" "1 still here" "2 still here" \
  "3 still here" "4 still here" "5 still here" "6 still here" "7 still here" \
  "8 still here" "9 still here" "10 still here"
t2=$(now)
pr second "PCHECK_MARK=still here" "$P/bin/parallel" -k -j2 'echo {} $PCHECK_MARK' ::: 1 2 3 4 5 6 7 8 9 10
t3=$(now)
want second 0 "ten jobs, -k -j2, second run"
cmp "$T/first.out" "$T/second.out" || bad second "the second run does not print what the first did"
FIRSTSECS=$((t1 - t0))
SECONDSECS=$((t3 - t2))
[ -f "$T/home/$CACHE/linelen" ] || bad first "no file $CACHE/linelen after the first run"
LINELEN=$(cat "$T/home/$CACHE/linelen")
echo "first run: $FIRSTSECS s, second run: $SECONDSECS s, longest command line found: $LINELEN"
case "$LINELEN" in
  '' | *[!0-9]*) bad first "$CACHE/linelen holds [$LINELEN], not a number" ;;
esac
if [ "$LINELEN" -lt 65536 ]; then
  bad first "the longest command line found is $LINELEN; HP-UX takes far more"
fi
if [ "$FIRSTSECS" -gt 120 ]; then
  bad first "the first run took $FIRSTSECS seconds"
fi
[ -f "$T/home/$CACHE/setpgrp_func" ] || bad first "no file $CACHE/setpgrp_func after the first run"
echo "how a job is started when bash is in PATH: $(cat "$T/home/$CACHE/setpgrp_func")"

# 2. No bash in PATH: every job is started through a perl of its own, which
#    must not be the decoy. The longest command line is written into the
#    cache by hand, and is taken: that is how the search is avoided.
echo "== test 2, no bash in PATH: $(date)"
HOMEDIR="$T/home-without-bash"
mkdir -p "$HOMEDIR/$CACHE"
echo 100000 > "$HOMEDIR/$CACHE/linelen"
pr nobash "PATH=$T/decoy:$P/bin:$APATH" "$P/bin/parallel" -k -j2 'echo job {}' ::: a b c
want nobash 0 "three jobs without bash in PATH"
gives nobash "three jobs without bash in PATH" "job a" "job b" "job c"
eq "$(cat "$HOMEDIR/$CACHE/linelen")" "100000" "the number written into linelen by hand"
OTHERBASH=no
for d in /usr/contrib/bin /usr/bin /usr/sbin /sbin; do
  [ ! -x "$d/bash" ] || OTHERBASH=$d/bash
done
if [ "$OTHERBASH" = no ]; then
  has "$HOMEDIR/$CACHE/setpgrp_func" "open3_setpgrp_external" "the way a job is started when no bash is in PATH"
else
  echo "note: $OTHERBASH is in every PATH of this test; it was not without bash"
fi
HOMEDIR="$T/home"

# 3. Input sources and replacement strings.
echo "== test 3, input and replacement strings: $(date)"
pr pairs "$P/bin/parallel" -k -j2 echo '{1}-{2}' ::: a b c ::: x y
want pairs 0 "all pairs of two input sources"
gives pairs "all pairs of two input sources" a-x a-y b-x b-y c-x c-y
pr repl "$P/bin/parallel" -k -j1 echo '{} {.} {/} {//} {/.} {#} {%}' ::: sub/dir.d/name.txt other.c
want repl 0 "replacement strings"
gives repl "replacement strings" \
  "sub/dir.d/name.txt sub/dir.d/name name.txt sub/dir.d name 1 1" \
  "other.c other other.c . other 2 1"
printf 'first line\nsecond line\nthird' > "$W/arguments-in-a-file.txt"
pr argfile "$P/bin/parallel" -k -j2 -a arguments-in-a-file.txt echo got
want argfile 0 "-a file"
gives argfile "-a file" "got first line" "got second line" "got third"
IN="$W/arguments-in-a-file.txt"
pr stdin "$P/bin/parallel" -k -j2 echo got
IN=/dev/null
want stdin 0 "arguments from standard input"
gives stdin "arguments from standard input" "got first line" "got second line" "got third"
pr colsep "$P/bin/parallel" -k -j2 --colsep , echo '{2}+{1}' ::: a,b c,d
want colsep 0 "--colsep"
gives colsep "--colsep" b+a d+c

# 4. Arguments with characters a shell looks at come through as they are:
#    with the quoting {} does by itself, and with -q.
echo "== test 4, quoting: $(date)"
pr quote "$P/bin/parallel" -k -j2 "/usr/bin/printf '<%s>\\n' {}" ::: 'a  b' "it's" '*' '$HOME' 'say "x"' 'back\slash' '; exit 7'
want quote 0 "arguments with special characters"
gives quote "arguments with special characters" '<a  b>' "<it's>" '<*>' '<$HOME>' '<say "x">' '<back\slash>' '<; exit 7>'
pr quoteq "$P/bin/parallel" -k -j2 -q "$PERL" -e 'print "<@ARGV>\n"' 'x  y' '$z' ::: 'b  c' '*'
want quoteq 0 "-q"
gives quoteq "-q" '<x  y $z b  c>' '<x  y $z *>'
pr shq "$P/bin/parallel" -j1 --shellquote ::: 'a  b'
want shq 0 "--shellquote"
gives shq "--shellquote" "'a  b'"
pr dry "$P/bin/parallel" -k -j1 --dry-run 'touch dry-run-made-{}' ::: x 'y z'
want dry 0 "--dry-run"
gives dry "--dry-run" "touch dry-run-made-x" "touch dry-run-made-'y z'"
if ls "$W"/dry-run-made-* > /dev/null 2>&1; then
  bad dry "--dry-run ran its jobs"
fi

# 5. Two jobs at the same time: each waits for the file of the other. With
#    -k the first is printed first although it cannot end before the second
#    has started.
echo "== test 5, two jobs at once: $(date)"
cat > "$T/meet-the-other-job.sh" << 'EOF'
# meet-the-other-job.sh <directory> <me> <other>
echo here > "$1/$2.here"
i=0
while [ ! -f "$1/$3.here" ]; do
  i=$((i + 1))
  if [ $i -gt 60 ]; then
    echo "$2 waited for $3 in vain"
    exit 1
  fi
  sleep 1
done
echo "$2 met $3"
EOF
mkdir "$W/meeting-of-parallel" "$W/meeting-of-sem"
pr meet "$P/bin/parallel" -k -j2 "$SH" "$T/meet-the-other-job.sh" meeting-of-parallel '{1} {2}' ::: one two :::+ two one
want meet 0 "two jobs that wait for each other, -j2"
gives meet "two jobs that wait for each other, -j2" "one met two" "two met one"
pr tag "$P/bin/parallel" -k -j2 --tag echo 'x{}' ::: a b
want tag 0 "--tag"
printf 'a\txa\nb\txb\n' > "$T/want.txt"
cmp "$T/want.txt" "$T/tag.out" || bad tag "--tag: not the argument, a tab and the line"

# 6. --pipe, --pipepart, --group-by. 20000 numbers of 108894 bytes; the
#    counts and the sums of the blocks add up to 20000 and 200010000.
echo "== test 6, --pipe: $(date)"
awk 'BEGIN { for (i = 1; i <= 20000; i++) print i }' > "$W/twenty-thousand-numbers.txt"
eq "$(wc -c < "$W/twenty-thousand-numbers.txt" | tr -d ' ')" "108894" "bytes of the numbers 1 to 20000"
# addup <name> <what>: the output has a line "count sum" for each block.
addup() {
  a_t=$(awk '{ n += $1; s += $2; b++ } END { printf "%d %d\n", n, s; }' "$T/$1.out")
  a_b=$(wc -l < "$T/$1.out" | tr -d ' ')
  echo "$2: $a_b blocks"
  eq "$a_t" "20000 200010000" "$2: lines and sum over all blocks"
  if [ "$a_b" -lt 5 ]; then
    bad "$1" "$2: $a_b blocks of 10k for 108894 bytes"
  fi
}
SUMUP='awk "{ s += \$1 } END { printf \"%d %d\\n\", NR, s }"'
IN="$W/twenty-thousand-numbers.txt"
pr pipe "$P/bin/parallel" -j2 --pipe --block 10k "$SUMUP"
IN=/dev/null
want pipe 0 "--pipe --block 10k"
addup pipe "--pipe --block 10k"
pr pipepart "$P/bin/parallel" -j2 --pipepart -a twenty-thousand-numbers.txt --block 10k "$SUMUP"
want pipepart 0 "--pipepart --block 10k"
addup pipepart "--pipepart --block 10k"
printf 'a 1\na 2\nb 3\n' > "$W/lines-of-two-groups.txt"
IN="$W/lines-of-two-groups.txt"
pr groupby "$P/bin/parallel" -k -j1 --pipe --colsep ' ' --group-by 1 -N1 "awk 'END { print NR }'"
IN=/dev/null
want groupby 0 "--pipe --group-by 1"
gives groupby "--pipe --group-by 1" 2 1
pr compress "$P/bin/parallel" -k -j2 --compress --compress-program gzip echo 'packed {}' ::: a b
want compress 0 "--compress --compress-program gzip"
gives compress "--compress --compress-program gzip" "packed a" "packed b"

# 7. --joblog and --resume. Column 7 is the exit value, 8 the signal, 9 the
#    command (line 3845).
echo "== test 7, --joblog: $(date)"
logcols() {
  awk -F'	' 'NR > 1 { print $1, $7, $8, $9 }' "$W/$1" > "$T/$2.out"
}
pr joblog "$P/bin/parallel" -j1 --joblog log-of-three-jobs.txt 'echo ran {#}; exit {}' ::: 0 3 0
want joblog 1 "--joblog with one job of three that fails"
gives joblog "--joblog with one job of three that fails" "ran 1" "ran 2" "ran 3"
logcols log-of-three-jobs.txt joblog
gives joblog "the log" "1 0 0 echo ran 1; exit 0" "2 3 0 echo ran 2; exit 3" "3 0 0 echo ran 3; exit 0"
pr resume "$P/bin/parallel" -j1 --resume --joblog log-of-three-jobs.txt 'echo ran {#}; exit {}' ::: 0 3 0 0
want resume 0 "--resume with one new job"
gives resume "--resume with one new job" "ran 4"
logcols log-of-three-jobs.txt resume
gives resume "the log after --resume" "1 0 0 echo ran 1; exit 0" "2 3 0 echo ran 2; exit 3" "3 0 0 echo ran 3; exit 0" "4 0 0 echo ran 4; exit 0"
# A job that a signal ends: signal 9, exit value 128 + 9 (line 6453).
echo 'kill 9, $$; sleep 60;' > "$T/kill-myself.pl"
pr killed "$P/bin/parallel" -j1 --joblog log-of-a-killed-job.txt "exec $PERL $T/kill-myself.pl" ::: x
eq "$RC" "1" "exit status with one job that a signal ended"
awk -F'	' 'NR > 1 { print $1, $7, $8 }' "$W/log-of-a-killed-job.txt" > "$T/killed.out"
gives killed "the log of a job ended by signal 9" "1 137 9"

# 8. Exit status, --halt, --timeout. No process is left.
echo "== test 8, exit status, --halt, --timeout: $(date)"
pr three "$P/bin/parallel" -j2 'exit {}' ::: 1 2 3 0
want three 3 "three jobs that fail"
gives0 three "three jobs that fail"
cat > "$T/job-of-the-halt-test.sh" << 'EOF'
# job-of-the-halt-test.sh fails|stays <file>: "stays" writes its process id
# to the file and sleeps, "fails" waits for that file and ends with 5.
case "$1" in
  stays)
    echo $$ > "$2"
    exec /usr/bin/sleep 120 ;;
  fails)
    i=0
    while [ ! -s "$2" ] && [ $i -lt 60 ]; do
      sleep 1
      i=$((i + 1))
    done
    exit 5 ;;
esac
EOF
pr halt "$P/bin/parallel" -j2 --halt now,fail=1 "$SH" "$T/job-of-the-halt-test.sh" '{}' pid-of-the-job-that-stays ::: fails stays
[ "$RC" = 5 ] || bad halt "--halt now,fail=1: exit status $RC, want 5, the status of the job that failed"
has "$T/halt.err" "This job failed" "the message of --halt"
notmp halt "--halt now,fail=1"
[ -s "$W/pid-of-the-job-that-stays" ] || bad halt "the second job did not start"
p=$(cat "$W/pid-of-the-job-that-stays")
gone "$p" sleep
pr timeout "$P/bin/parallel" -j1 --timeout 5 "$SH" "$T/job-of-the-halt-test.sh" stays '{}' ::: pid-of-the-job-timed-out
[ "$RC" = 1 ] || bad timeout "--timeout 5: exit status $RC, want 1, one job failed"
has "$T/timeout.err" "timed out" "the message of --timeout"
notmp timeout "--timeout"
[ -s "$W/pid-of-the-job-timed-out" ] || bad timeout "the job did not start"
p=$(cat "$W/pid-of-the-job-timed-out")
gone "$p" sleep

# 9. --results.
echo "== test 9, --results: $(date)"
pr results "$P/bin/parallel" -k -j2 --results results-of-two-jobs 'echo out-{}; echo err-{} >&2' ::: a b
want results 0 "--results"
gives0 results "--results, which writes to files and prints nothing"
for n in a b; do
  for f in stdout stderr seq; do
    [ -f "$W/results-of-two-jobs/1/$n/$f" ] || { find "$W/results-of-two-jobs" -print; bad results "no file 1/$n/$f in the directory of --results"; }
  done
  eq "$(cat "$W/results-of-two-jobs/1/$n/stdout")" "out-$n" "results-of-two-jobs/1/$n/stdout"
  eq "$(cat "$W/results-of-two-jobs/1/$n/stderr")" "err-$n" "results-of-two-jobs/1/$n/stderr"
done

# 10. sem. With a limit of one the second job starts behind the end of the
#     first: the order of four lines, no clock. With a limit of two the two
#     jobs meet, so the first result is the limit's doing. Both starters
#     come back at once and "sem --wait" waits.
echo "== test 10, sem: $(date)"
cat > "$T/two-jobs-for-sem.sh" << EOF
S="$P/bin/sem"
"\$S" --id one-at-a-time -j1 'echo a-start >> order-of-sem; sleep 3; echo a-end >> order-of-sem' || exit 11
"\$S" --id one-at-a-time -j1 'echo b-start >> order-of-sem; echo b-end >> order-of-sem' || exit 12
"\$S" --id one-at-a-time --wait || exit 13
"\$S" --id two-at-a-time -j2 $SH $T/meet-the-other-job.sh meeting-of-sem one two || exit 14
"\$S" --id two-at-a-time -j2 $SH $T/meet-the-other-job.sh meeting-of-sem two one || exit 15
"\$S" --id two-at-a-time --wait || exit 16
EOF
pr sem "$SH" "$T/two-jobs-for-sem.sh"
want sem 0 "sem"
LC_ALL=C sort "$T/sem.out" > "$T/semsorted.out"
gives semsorted "two jobs of sem -j2 that wait for each other" "one met two" "two met one"
[ -f "$W/order-of-sem" ] || bad sem "the jobs of sem -j1 wrote nothing"
cp "$W/order-of-sem" "$T/semorder.out"
gives semorder "the order of two jobs of sem -j1" a-start a-end b-start b-end
pr semfg "$P/bin/sem" --fg --id one-at-a-time -j1 'exit 6'
want semfg 6 "sem --fg gives the status of its job"

# 11. The shell of the jobs: what PARALLEL_SHELL names. Without it Parallel
#     takes the shell it was started from, which it looks for in "ps -ef",
#     and then \$SHELL; what that finds here is printed.
echo "== test 11, shells: $(date)"
pr shsh "$P/bin/parallel" -j1 'echo "[${BASH_VERSION:+bash}${ZSH_VERSION:+zsh}]" {}' ::: 1
want shsh 0 "a job in $SH"
gives shsh "a job in $SH" "[] 1"
pr shbash "PARALLEL_SHELL=$BASH" "$P/bin/parallel" -j1 'a=(x y); echo "[${BASH_VERSION:+bash}]" ${a[1]} {}' ::: 1
want shbash 0 "a job in bash"
gives shbash "a job in bash" "[bash] y 1"
pr shzsh "PARALLEL_SHELL=$ZSH" "$P/bin/parallel" -j1 'echo "[${ZSH_VERSION:+zsh}]" {}' ::: 1
want shzsh 0 "a job in zsh"
gives shzsh "a job in zsh" "[zsh] 1"
pr shmksh "PARALLEL_SHELL=$MKSH" "$P/bin/parallel" -j1 'a=(x y); echo ${a[1]} {}' ::: 1
want shmksh 0 "a job in mksh"
gives shmksh "a job in mksh" "y 1"
pr shfound PARALLEL_SHELL= "$BASH" -c "$P/bin/parallel -j1 'echo \"[\${BASH_VERSION:+bash}]\"' ::: 1; true"
want shfound 0 "a job without PARALLEL_SHELL, started from bash"
case "$(cat "$T/shfound.out")" in
  '[bash] 1') SHFOUND="found bash" ;;
  '[] 1') SHFOUND="did not find bash and used \$SHELL" ;;
  *) bad shfound "a job without PARALLEL_SHELL, started from bash" ;;
esac
echo "started from bash without PARALLEL_SHELL, Parallel $SHFOUND"

# 12. Open files. 60 is what a process starts with here.
echo "== test 12, -j50 with 60 descriptors: $(date)"
manyjobs() {
  pr many "$SH" -c 'ulimit -n $0 && exec "$@"' "$1" "$P/bin/parallel" -k -j50 echo ::: \
    1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 \
    31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60
  [ "$RC" = 0 ] || bad many "60 jobs with -j50 and $1 descriptors"
  gives many "60 jobs with -j50 and $1 descriptors" \
    1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 \
    31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60
  notmp many "60 jobs with -j50"
  show "$T/many.err"
  SLOTS=$(sed -n 's/^.*Only enough file handles to run \([0-9][0-9]*\) jobs in parallel.*$/\1/p' "$T/many.err" | head -n 1)
  [ -n "$SLOTS" ] || SLOTS=50
  echo "-j50 with $1 descriptors: $SLOTS jobs at a time"
}
manyjobs 60
SLOTS60=$SLOTS
if [ "$SLOTS60" -lt 2 ]; then
  bad many "no two jobs at a time with 60 descriptors"
fi
manyjobs 200
SLOTS200=$SLOTS

# 13. The number of processors, the default number of jobs, and the three
#     options that ask ps and vmstat. Measured: README.hpux says what each
#     did. A run that does not start its jobs is ended after two minutes.
echo "== test 13, what is asked of the system: $(date)"
pr cpus "$P/bin/parallel" --number-of-threads
want cpus 0 "--number-of-threads"
CPUS=$(cat "$T/cpus.out" | tr -d ' ')
echo "--number-of-threads: [$CPUS]"
pr defaultj "$P/bin/parallel" -k echo ::: a b c
want defaultj 0 "three jobs without -j"
gives defaultj "three jobs without -j" a b c
printf 'a\nb\n' > "$T/ab.txt"
measure() {
  LIM=120
  pr measure "$P/bin/parallel" "$@" -k -j2 echo ::: a b
  LIM=300
  if [ "$RC" = 0 ] && cmp -s "$T/ab.txt" "$T/measure.out"; then
    MEASURED="two jobs ran"
  else
    MEASURED="the jobs were not run (status $RC)"
  fi
  show "$T/measure.err"
  echo "$*: $MEASURED"
}
measure --load 100
MLOAD=$MEASURED
measure --memfree 1M
MMEM=$MEASURED
measure --noswap
MSWAP=$MEASURED
# A run that was ended can leave its temporary file; the rest of the test
# starts from an empty directory again.
for f in "$T"/tmp/*; do
  if [ -f "$f" ]; then
    echo "left by a measured run: $f"
    rm -f "${T:?}/tmp/${f##*/}"
  fi
done

# 14. parsort against sort: 100000 numbers in no order, from two files and
#     from standard input. The input is longer than the two blocks of 286 KB
#     that parsort gives to its two sorts.
echo "== test 14, parsort: $(date)"
awk 'BEGIN { for (i = 1; i <= 100000; i++) print (i * 7919) % 100003 }' > "$W/numbers-out-of-order-1.txt"
awk 'BEGIN { for (i = 1; i <= 1000; i++) print (i * 7) % 1009 }' > "$W/numbers-out-of-order-2.txt"
LC_ALL=C sort -n "$W/numbers-out-of-order-1.txt" "$W/numbers-out-of-order-2.txt" > "$T/sorted.txt"
pr parsort "$P/bin/parsort" --parallel=2 -n numbers-out-of-order-1.txt numbers-out-of-order-2.txt
want parsort 0 "parsort -n of two files"
cmp "$T/sorted.txt" "$T/parsort.out" || bad parsort "parsort -n of two files is not what sort -n prints"
LC_ALL=C sort "$W/numbers-out-of-order-1.txt" > "$T/sorted.txt"
IN="$W/numbers-out-of-order-1.txt"
pr parsort "$P/bin/parsort" --parallel=2
IN=/dev/null
want parsort 0 "parsort of standard input"
cmp "$T/sorted.txt" "$T/parsort.out" || bad parsort "parsort of standard input is not what sort prints"

# 15. Another host, played by fakessh.pl. "1/" gives the number of its
#     processors, so nothing is asked of it but the two jobs.
echo "== test 15, a stand-in for ssh: $(date)"
cat > "$T/stand-in-for-ssh" << EOF
#!$SH
exec $PERL $R/parallel-fakessh.pl "\$@"
EOF
chmod 755 "$T/stand-in-for-ssh"
pr ssh "PATH=$OPATH" "FAKESSH_LOG=$T/fakessh.log" "$P/bin/parallel" -k --ssh "$T/stand-in-for-ssh" -S 1/host.example.invalid echo 'remote job {}' ::: a 'b  c'
[ -f "$T/fakessh.log" ] && show "$T/fakessh.log"
want ssh 0 "two jobs through --ssh"
gives ssh "two jobs through --ssh" "remote job a" "remote job b  c"
n=$(grep -c ' host\.example\.invalid -- ' "$T/fakessh.log" || true)
if [ "$n" -lt 2 ]; then
  bad ssh "the stand-in for ssh was started $n times with the host name, want 2 or more"
fi
rm -f "${T:?}/fakessh.log"
pr ssh "PATH=$OPATH" "FAKESSH_LOG=$T/fakessh.log" "PARALLEL_SSH=$T/stand-in-for-ssh" "$P/bin/parallel" -S 1/host.example.invalid 'echo remote status; exit {}' ::: 4
[ -f "$T/fakessh.log" ] || bad ssh "PARALLEL_SSH was not used"
want ssh 1 "a job that fails through PARALLEL_SSH"
gives ssh "a job that fails through PARALLEL_SSH" "remote status"

# 16. niceload and sql. niceload asks uptime for the load; its limit is far
#     above any load. sql hands its arguments to sqlite3. The address names
#     a file in the working directory: parse_dburl() ends the name at a
#     slash, which has to be written %2F.
echo "== test 16, niceload and sql: $(date)"
pr niceload "$P/bin/niceload" --load 1000 'echo under niceload; exit 3'
want niceload 3 "niceload --load 1000"
gives niceload "niceload --load 1000" "under niceload"
pr sql "PATH=$T/decoy:$P/bin:/opt/sqlite/bin:$APATH" "$P/bin/sql" sqlite3:///database-of-the-test \
  'create table t (n integer, w text);' "insert into t values (40, 'x'), (2, 'it''s');" \
  'select sum(n) as total, max(w) as w from t;'
want sql 0 "sql with a sqlite3 database"
gives sql "sql with a sqlite3 database" "total|w" "42|x"

# 17. env_parallel and parset, in the three shells that have a file here.
echo "== test 17, env_parallel and parset: $(date)"
envtest() {
  cat > "$T/env-parallel-test.$1" << EOF
. $P/bin/env_parallel.$1
my_function() { echo "f(\$1) sees \$my_variable"; }
my_variable='two  blanks and a "'
my_array=(zero one two)
env_parallel -k -j2 my_function ::: a b
env_parallel -k -j2 'echo \${my_array[{}]}' ::: $3 $4
parset first,second -j2 -k echo 'value {}' ::: x 'y  z'
echo "[\$first] [\$second]"
EOF
  pr env "PATH=$OPATH" "PARALLEL_SHELL=$2" "SHELL=$2" "$2" $5 "$T/env-parallel-test.$1"
  want env 0 "env_parallel and parset in $2"
  gives env "env_parallel and parset in $2" 'f(a) sees two  blanks and a "' \
    'f(b) sees two  blanks and a "' zero two "[value x] [value y  z]"
}
# zsh counts the elements of an array from 1. -f: no start files.
envtest bash "$BASH" 0 2 ""
envtest zsh "$ZSH" 1 3 -f
envtest mksh "$MKSH" 0 2 ""
# --install, twice: one line in the start file of each of the three shells.
HOMEDIR="$T/home-of-install"
for i in 1 2; do
  for n in env_parallel parset; do
    pr install "$P/bin/$n" --install
    want install 0 "$n --install"
  done
done
eq "$(cat "$HOMEDIR/.bashrc")" ". $PREFIX/bin/env_parallel.bash" ".bashrc after env_parallel --install"
eq "$(cat "$HOMEDIR/.zshenv")" ". $PREFIX/bin/env_parallel.zsh" ".zshenv after env_parallel --install"
eq "$(cat "$HOMEDIR/.mkshrc")" ". $PREFIX/bin/env_parallel.mksh" ".mkshrc after env_parallel --install"
HOMEDIR="$T/home"

# 18. On a terminal, in a pane of 80 by 24 of a tmux server of its own. The
#     citation notice comes from the fifth run of a user on; the count of the
#     four before is written by hand. The second run gives the terminal to
#     its job. What is typed is short (recipes/lynx says why).
echo "== test 18, in a tmux pane: $(date)"
mkdir -p "$T/home-of-the-pane/$CACHE"
echo 100000 > "$T/home-of-the-pane/$CACHE/linelen"
printf 4 > "$T/home-of-the-pane/.parallel/runs-without-willing-to-cite"
cat > "$T/go.sh" << EOF
unset COLUMNS LINES
$PERL $RUN tty 120 $W $T/home-of-the-pane PATH=$LPATH TMPDIR=$T/tmp PARALLEL_SHELL=$SH $P/bin/parallel -j1 echo pane-job-{} ::: 1
echo pane-exit-\$?
EOF
cat > "$T/go2.sh" << EOF
unset COLUMNS LINES
$PERL $RUN tty 120 $W $T/home PATH=$LPATH TMPDIR=$T/tmp PARALLEL_SHELL=$SH $P/bin/parallel --tty -j1 'test -t 0 && echo job-{}-has-the-terminal' ::: 1
echo tty-exit-\$?
EOF
pane() {
  "$TM" -S "$T/tmux.sock" capture-pane -p -t n
}
waitfor() {
  i=0
  while ! pane | grep "$1" > /dev/null; do
    i=$((i + 1))
    if [ $i -gt 130 ]; then
      echo "SMOKE FAIL: no line $1 in the pane; the screen:"
      pane || true
      exit 1
    fi
    sleep 1
  done
}
HISTFILE="$T/pane-history"
TMOUT=600
export HISTFILE TMOUT
"$TM" -S "$T/tmux.sock" -f /dev/null new-session -d -s n -x 80 -y 24 -c "$T"
sleep 2
"$TM" -S "$T/tmux.sock" send-keys -t n "sh $T/go.sh" Enter
waitfor '^pane-exit-'
pane > "$T/screen1.txt"
cat "$T/screen1.txt"
has "$T/screen1.txt" "pane-exit-0" "exit status in the pane"
has "$T/screen1.txt" "pane-job-1" "the job in the pane"
has "$T/screen1.txt" "please cite:" "the citation notice in the pane"
has "$T/screen1.txt" "run 'parallel --citation' once" "the citation notice in the pane, its last line"
eq "$(cat "$T/home-of-the-pane/.parallel/runs-without-willing-to-cite")" "5" "the runs Parallel has counted"
"$TM" -S "$T/tmux.sock" send-keys -t n "sh $T/go2.sh" Enter
waitfor '^tty-exit-'
pane > "$T/screen2.txt"
cat "$T/screen2.txt"
has "$T/screen2.txt" "job-1-has-the-terminal" "--tty: the standard input of the job is the terminal"
has "$T/screen2.txt" "tty-exit-0" "exit status of parallel --tty"
"$TM" -S "$T/tmux.sock" kill-server
unset HISTFILE TMOUT

# 19. Nothing started "perl" by its bare name in all of the above, and no
#     process of the test is left. HP's ps -ef shows the first 60 or so
#     characters of a command: the stage and the test directory come early in
#     them. "sleep 10101" is what stands for a job while the descriptors are
#     counted.
if [ -f "$T/decoy.log" ]; then
  show "$T/decoy.log"
  echo "SMOKE FAIL: something started perl by its bare name; the calls are above"
  exit 1
fi
i=0
while :; do
  ps -ef > "$T/ps.txt"
  n=$(grep -c -e "$T" -e "$STAGE/" -e "sleep 10101" "$T/ps.txt" || true)
  [ "$n" != 0 ] || break
  i=$((i + 1))
  if [ $i -gt 20 ]; then
    grep -e "$T" -e "$STAGE/" -e "sleep 10101" "$T/ps.txt"
    echo "SMOKE FAIL: $n processes of the test are still there"
    exit 1
  fi
  sleep 1
done

# 20. The pages of the staged tree, and the scan for what HP's nroff prints
#     wrongly without a message.
echo "== test 20, the staged pages: $(date)"
for n in $MAN1 $MAN7; do
  page "$n" "$P/share/man" sman
done
rc=0
"$PERL" /sd/xfer/tools/man-scan.pl "$P" || rc=$?
eq "$rc" "0" "exit status of man-scan.pl (1: a page is listed above, 2: it read no page)"
rc=0
"$PERL" /sd/xfer/tools/man-check.pl "$P" || rc=$?
eq "$rc" "0" "exit status of man-check.pl (1: HP's man does not print a page above to its end, 2: it read no page)"

# README.hpux, with what was measured above.
case "$CPUS" in
  '') CPUNOTE="The number of processors was not found in the check of this build
(mpsched), and one job at a time is run when -j is not given. Give -j." ;;
  *) CPUNOTE="Without -j Parallel runs one job for each processor it finds; in the
check of this build it found $CPUS." ;;
esac
cat > "$P/share/doc/parallel/README.hpux" << EOF
GNU Parallel ${VER} for HP-UX B.11.11 (PA-RISC)
===============================================

Built from https://ftp.gnu.org/gnu/parallel/parallel-${VER}.tar.bz2
(sha256 ${TARSUM}),
with recipes/parallel/hpux.patch of this repository. Installed under
${PREFIX}. Links in /usr/local/bin: parallel, sem, niceload, parsort,
sql, parset, env_parallel, env_parallel.bash, env_parallel.zsh and
env_parallel.mksh. moreutils also has a program named parallel; this is
not that one.

Examples
--------

  parallel gzip ::: *.log
  parallel -j3 -k uname -a ::: 1 2 3
  parallel -S host1,host2 --nonall uptime
  parallel --joblog run.log --resume -a list-of-files process-one

Citation
--------

Parallel asks for a citation when it is used for published work. The
notice is printed when standard error is a terminal, from the fifth run of
a user on. This depot does not silence it. "parallel --citation" shows the
text to cite and, when you answer "will cite", turns the notice off for
that user. The text is also in the file CITATION in this directory.

What it needs
-------------

  /opt/perl/bin/perl    always (the perl depot)
  ssh                   for -S host; the other host needs a perl in its PATH
  rsync                 on both sides for --transferfile, --return, --cleanup
  /opt/bash/bin/bash    for parsort; and a job starts faster when a bash is
                        in PATH
  sqlite3               in PATH, for sql with sqlite3:// addresses
  env_parallel, parset  perl and parallel in the PATH of your shell

The shell of the jobs
---------------------

Parallel runs a job with the shell PARALLEL_SHELL names, else with the
shell it was started from, which it looks for with "ps -ef", else with
\$SHELL. Started from bash without PARALLEL_SHELL, the check of this build
${SHFOUND}. For a fixed answer:

  export PARALLEL_SHELL=/usr/bin/sh

The first run of a user
-----------------------

At its first run Parallel looks for the longest command line by starting
/usr/bin/echo with longer and longer arguments, and keeps the number in
~/.parallel/tmp/sshlogin/<hostname>/linelen. In the check of this build the
first run took ${FIRSTSECS} seconds and the second ${SECONDSECS}; the number was
${LINELEN}. No option turns the search off. To avoid it, write a number into
that file before the first run:

  mkdir -p ~/.parallel/tmp/sshlogin/\$(hostname)
  echo 100000 > ~/.parallel/tmp/sshlogin/\$(hostname)/linelen

How many jobs at a time
-----------------------

${CPUNOTE}

A process has 60 file descriptors here, and Parallel needs several for each
job. With -j50 it ran ${SLOTS60} jobs at a time in the check of this build and said
so in a warning; after "ulimit -n 200" it was ${SLOTS200}. -j0 means as many as
there are descriptors for.

What it writes
--------------

  ~/.parallel           the number above, the way a job is started, the
                        count for the citation notice, semaphores
                        (~/.parallel/semaphores, for sem), load and swap
                        activity for --load and --noswap; ~/.parallel/config
                        and ~/.parallelrc are read
  TMPDIR, --tmpdir      the output of running jobs. /tmp when TMPDIR is not
                        set. The files are removed when a job ends

PARALLEL_HOME names another directory in the place of ~/.parallel.
/etc/parallel/config is read when it exists; this depot has none.

--load, --memfree, --noswap
---------------------------

These ask HP's ps and vmstat. In the check of this build:

  --load 100     ${MLOAD}
  --memfree 1M   ${MMEM}
  --noswap       ${MSWAP}

--memfree takes the free memory of vmstat for KB. HP's vmstat is believed
to count pages of 4 KB; Parallel then sees a quarter of what is free.

env_parallel and parset
-----------------------

They are functions of your shell. Put the line into the start file, or run
"env_parallel --install", which does it for the three shells:

  bash   . ${PREFIX}/bin/env_parallel.bash
  zsh    . ${PREFIX}/bin/env_parallel.zsh
  mksh   . ${PREFIX}/bin/env_parallel.mksh

The check of this build used a function, a variable and an array in each
of the three. The release has files for more shells, which are not in this
depot: this host has no ash, dash, pdksh or fish, and those for csh and
tcsh were not tried. For HP's own shells, parsed only and never used:

  /usr/bin/sh    env_parallel.sh ${PARSE_SH}
  /usr/bin/ksh   env_parallel.ksh ${PARSE_KSH}

What is not there
-----------------

  parcat, --shard, --bin   need a perl with threads. In the place of
                           "parcat a b c":  parallel -j0 --lb cat ::: a b c
  --cat, --fifo with -S    the release sends the path of its own perl to
                           the other host: they work with -S only where
                           that host has /opt/perl/bin/perl too
  --csv                    needs the perl module Text::CSV
  --sqlmaster, --sqlworker need the perl module DBI
  niceload -M, -I, -N      read /proc/meminfo, "iostat -x" and the columns
                           of Linux's vmstat. The default, -l, asks uptime
  sql                      only sqlite3 was tried; the other databases need
                           their own clients. A slash in the file name is
                           written %2F:  sql sqlite3:///%2Ftmp%2Fa.db "..."

What was changed
----------------

The first lines of the scripts name the programs above by full path. The
release starts "perl" by its bare name for its own work on this host; here
that is the perl of the script. parsort finds parallel and bash by full
path and takes one thread when the number of processors is not known.
"--install" writes the lines for three shells, with full paths. sem is a
link to parallel. The pages were made readable for HP's nroff.

Manual: man parallel, sem, niceload, parsort, sql, parset, env_parallel, and
in section 7 parallel_tutorial, parallel_examples, parallel_book,
parallel_design and parallel_alternatives.

The release has no test suite in its archive. The build ran every program
above from the staged tree; no test used another host.

Licence: GPL version 3 or later for the programs, GFDL 1.3 or later and
CC-BY-SA 4.0 for the documents; the texts are in this directory.
EOF
chmod 644 "$P"/share/doc/parallel/* "$P"/share/man/man1/* "$P"/share/man/man7/*
has "$P/share/doc/parallel/README.hpux" 'parallel --citation' "README.hpux"
has "$P/share/doc/parallel/README.hpux" '  export PARALLEL_SHELL=/usr/bin/sh' "README.hpux"
has "$P/share/doc/parallel/README.hpux" 'sshlogin/$(hostname)/linelen' "README.hpux"
eq "$(awk 'length($0) > 79 { n++ } END { print n + 0 }' "$P/share/doc/parallel/README.hpux")" "0" "lines of README.hpux longer than 79 characters"

# Cleanup: each file by its name, then the directories.
for n in $MAN1; do
  rm -f "${T:?}/man/man1/$n.1"
done
for n in $MAN7; do
  rm -f "${T:?}/man/man7/$n.7"
done
for n in $MAN1 $MAN7; do
  for f in "man-$n.err" "man-$n.txt" "man-$n.body" "sman-$n.err" "sman-$n.txt" "sman-$n.body"; do
    rm -f "${T:?}/$f"
  done
done
for n in decoy version first second nobash pairs repl argfile stdin colsep \
    quote quoteq shq dry meet tag pipe pipepart groupby compress joblog resume \
    killed three halt timeout results sem semsorted semorder semfg shsh shbash \
    shzsh shmksh shfound many cpus defaultj measure parsort ssh niceload sql env \
    install; do
  rm -f "${T:?}/$n.out" "${T:?}/$n.err"
done
for f in probe.out print-the-interpreter env.out parse.out want.txt decoy/perl \
    meet-the-other-job.sh kill-myself.pl job-of-the-halt-test.sh \
    two-jobs-for-sem.sh ab.txt sorted.txt stand-in-for-ssh fakessh.log \
    env-parallel-test.bash env-parallel-test.zsh env-parallel-test.mksh \
    go.sh go2.sh screen1.txt screen2.txt pane-history tmux.sock ps.txt; do
  rm -f "${T:?}/$f"
done
for f in arguments-in-a-file.txt twenty-thousand-numbers.txt \
    lines-of-two-groups.txt log-of-three-jobs.txt log-of-a-killed-job.txt \
    pid-of-the-job-that-stays pid-of-the-job-timed-out order-of-sem \
    numbers-out-of-order-1.txt numbers-out-of-order-2.txt database-of-the-test \
    meeting-of-parallel/one.here meeting-of-parallel/two.here \
    meeting-of-sem/one.here meeting-of-sem/two.here; do
  rm -f "${W:?}/$f"
done
for n in a b; do
  for f in seq stderr stdout; do
    rm -f "${W:?}/results-of-two-jobs/1/$n/$f"
  done
done
for d in home home-without-bash home-of-the-pane; do
  rm -f "${T:?}/$d/$CACHE/linelen" "${T:?}/$d/$CACHE/setpgrp_func"
  rm -f "${T:?}/$d/.parallel/runs-without-willing-to-cite"
done
# The load and the swap activity of this host, and what a run that was ended
# in test 13 left of them.
for f in "$T/home/.parallel/tmp/sshlogin/:"/*; do
  if [ -f "$f" ]; then
    rm -f "${T:?}/home/.parallel/tmp/sshlogin/:/${f##*/}"
  fi
done
for f in .bashrc .zshenv .mkshrc; do
  rm -f "${T:?}/home-of-install/$f"
done
cd /build/tmp
# Two directories that are there only when a measured option made them.
for d in "home/.parallel/tmp/sshlogin/:" home/.parallel/semaphores; do
  [ ! -d "$T/$d" ] || rmdir "$T/$d" || { echo "SMOKE FAIL: files nobody expected in $T/$d"; ls -la "$T/$d"; exit 1; }
done
for h in home home-without-bash home-of-the-pane; do
  for d in "$CACHE" .parallel/tmp/sshlogin .parallel/tmp .parallel; do
    rmdir "$T/$h/$d" || { echo "SMOKE FAIL: files nobody expected in $T/$h/$d"; ls -la "$T/$h/$d"; exit 1; }
  done
done
for d in results-of-two-jobs/1/a results-of-two-jobs/1/b results-of-two-jobs/1 \
    results-of-two-jobs meeting-of-parallel meeting-of-sem; do
  rmdir "$W/$d" || { echo "SMOKE FAIL: files nobody expected in $W/$d"; ls -la "$W/$d"; exit 1; }
done
for d in work-directory-of-the-test man/man1 man/man7 man decoy tmp home \
    home-without-bash home-of-the-pane home-of-install; do
  rmdir "$T/$d" || { echo "SMOKE FAIL: files nobody expected in $T/$d"; ls -la "$T/$d"; exit 1; }
done
# --- smoke test ends

# The staged tree: these files and no others.
cat > "$T/expected.raw" << 'EOF'
bin/env_parallel
bin/env_parallel.bash
bin/env_parallel.mksh
bin/env_parallel.zsh
bin/niceload
bin/parallel
bin/parset
bin/parsort
bin/sql
share/doc/parallel/CC-BY-SA-4.0.txt
share/doc/parallel/CITATION
share/doc/parallel/CREDITS
share/doc/parallel/GFDL-1.3-or-later.txt
share/doc/parallel/GPL-3.0-or-later.txt
share/doc/parallel/NEWS
share/doc/parallel/README
share/doc/parallel/README.hpux
share/man/man1/env_parallel.1
share/man/man1/niceload.1
share/man/man1/parallel.1
share/man/man1/parset.1
share/man/man1/parsort.1
share/man/man1/sem.1
share/man/man1/sql.1
share/man/man7/parallel_alternatives.7
share/man/man7/parallel_book.7
share/man/man7/parallel_design.7
share/man/man7/parallel_examples.7
share/man/man7/parallel_tutorial.7
EOF
LC_ALL=C sort "$T/expected.raw" > "$T/expected.txt"
find "$P" -type f -print | sed "s|^$P/||" | LC_ALL=C sort > "$T/staged.txt"
if ! cmp "$T/expected.txt" "$T/staged.txt"; then
  echo "FAIL: the files of the staged tree are not the expected ones (< expected, > staged):"
  diff "$T/expected.txt" "$T/staged.txt" || true
  exit 1
fi
eq "$(find "$STAGE" ! -type f ! -type d -print)" "$P/bin/sem" "what in the staged tree is neither file nor directory"
eq "$(ls -ld "$P/bin/sem" | sed 's/^.* -> //')" "parallel" "what bin/sem is a link to"
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "setuid or setgid files in the staged tree"
for n in $BINS; do
  [ -x "$P/bin/$n" ] || { echo "FAIL: $P/bin/$n is not executable"; exit 1; }
  l=$(head -n 1 "$P/bin/$n")
  case "$l" in
    "#!$PERL" | "#!$PERL -w" | "#!$SH" | "#!$BASH" | "#!$ZSH" | "#!$MKSH") ;;
    *) echo "FAIL: the first line of bin/$n is [$l]"; exit 1 ;;
  esac
done
ls -l "$P/bin"
echo "size of the staged tree in KB: $(du -sk "$P" | awk '{ print $1 }')"
rm -f "${T:?}/expected.raw" "${T:?}/expected.txt" "${T:?}/staged.txt"
rmdir "$T" || { echo "FAIL: files nobody expected in $T"; ls -la "$T"; exit 1; }
# swpackage and swlist write the files of their session to $HOME/.sw: HOME
# and TMPDIR get the values the recipe was started with.
HOME=$HOME0
export HOME
if [ -n "$TMPDIR0" ]; then
  TMPDIR=$TMPDIR0
  export TMPDIR
else
  unset TMPDIR
fi

# Gates. The depot has no compiled program: depot-deps.sh has to find the
# scripts and print nothing (no library is loaded from anywhere).
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
"$PERL" /sd/xfer/tools/depot-buildpaths.pl -v "$P" || { echo "FAIL: depot-buildpaths.pl: the build directory is named in a staged file"; exit 1; }
# A report: status 0 and 1 both mean that the tool has looked.
rc=0
sh /sd/xfer/tools/depot-names.sh "$P" || rc=$?
echo "depot-names.sh: exit $rc (a report)"
if [ "$rc" != 0 ] && [ "$rc" != 1 ]; then
  echo "depot-names.sh did not look at the depot"
  exit 1
fi

cp "$R/parallel.psf" "$PSF"
for cs in parallel.configure parallel.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/parallel-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
if [ -d "$T" ] || [ -h "$T" ]; then
  ls -la "$T"
  echo "FAIL: $T is there again after swpackage and swlist"
  exit 1
fi
cp /build/depots/parallel-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/parallel-build.status
trap - EXIT
