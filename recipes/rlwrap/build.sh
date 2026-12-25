#!/bin/sh
# Build rlwrap 0.48: readline's line editing, history and completion around
# a command that reads lines from the terminal and has none of its own, as
# HP's bc, dc and sh have not. "rlwrap bc" is bc with arrow keys.
#
# One program, linked with the archive of recipes/readline and HP's
# libtermcap.a: it loads the libc and nothing else. Its filters are perl
# scripts that start with "#!/usr/bin/env perl"; the test below runs one with
# the perl of recipes/perl first on the path.
#
# What 11.11 needed:
# - getopt_long(), from tools/hpux-getopt.c. Without it rlwrap ends at its
#   own first argument: "unrecognised option".
# - The termcap calls, not the terminfo ones. With <curses.h> rlwrap calls
#   tigetstr(), which only HP's X/Open curses has (-lcurses), and that
#   library's tgetent() answers 0 for "found", where the readline archive is
#   built for libtermcap.a, which answers 1 (recipes/readline). So configure
#   is told there is no <curses.h> and no <term.h>, a <termcap.h> with the
#   six declarations is written, and "bool", which rlwrap took from
#   <curses.h>, comes from the compiler's <stdbool.h>.
# - -ltermcap after -lreadline: HP ld reads archives in the order given.
#   configure does that by itself once -lcurses and -lncurses are ruled out.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
SOCK=rlwrap-check.$$
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/usr/local/bin/tmux
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/rlwrap-build.status; "$TM" -L "$SOCK" kill-server > /dev/null 2>&1 || true' EXIT
VER=0.48
SRC=/build/src/rlwrap-${VER}
STAGE=/build/pkg/rlwrap-${VER}
DEPOT=/build/depots/rlwrap-${VER}
PSF=/build/src/rlwrap.psf
P="$STAGE/opt/rlwrap"
T=/build/tmp/rlwrap-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
K=/build/stage/rlwrap-compat
RL=/build/pkg/readline-8.3/opt/readline
[ -f "$RL/lib/libreadline.a" ] || RL=/opt/readline
if [ ! -f "$RL/lib/libreadline.a" ]; then
  echo "REFUSE: no $RL/lib/libreadline.a. Build recipes/readline first."
  exit 1
fi

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# HP's sh exports COLUMNS and LINES; the panes of the check below would take
# them for their size. "|| true": unset of an unset variable returns 1.
unset COLUMNS LINES TMUX TMUX_PANE ENV || true
[ -x "$TM" ]

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# getopt_long(), and the header HP does not have.
sh /sd/xfer/tools/hpux-getopt.sh "$K" "$CC"
cat > "$K/include/termcap.h" << 'EOF'
/* HP-UX 11.11 has no <termcap.h>: the termcap functions, as <term.h> declares them. */
extern int tgetent(char *, char *);
extern int tgetflag(char *);
extern int tgetnum(char *);
extern char *tgetstr(char *, char **);
extern char *tgoto(char *, int, int);
extern int tputs(const char *, int, int (*)(int));
EOF

# The readline archive has to be one built for libtermcap.a. One that still
# has readline's two HP-UX macros knows no terminal when it is linked with
# that library: this program then prints "0 of 4".
mkdir -p "$T"
cd "$T"
cat > rl-caps.c << 'EOF'
#include <stdio.h>
#include <readline/readline.h>
int main(void)
{
	const char *caps[] = { "up", "le", "nd", "ce", 0 };
	int i, n = 0;

	rl_reset_terminal("vt100");
	for (i = 0; caps[i]; i++)
		if (rl_get_termcap(caps[i]))
			n++;
	printf("%d of %d\n", n, i);
	return 0;
}
EOF
"$CC" -O2 -I"$RL/include" -o rl-caps rl-caps.c -L"$RL/lib" -lreadline -ltermcap
caps=$(./rl-caps)
if [ "$caps" != "4 of 4" ]; then
  echo "REFUSE: the readline in $RL knows $caps capabilities of vt100. Build recipes/readline again first."
  exit 1
fi
cd /build/tmp

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/rlwrap-${VER}.tar.gz
cd "$SRC"

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# --without-libptytty: rlwrap's own pty code, which opens /dev/ptym/clone.
CC="$CC" CFLAGS="-O2" CPPFLAGS="-include stdbool.h -I$RL/include -I$K/include" \
  LDFLAGS="-L$RL/lib -L$K" LIBS="-lhpuxgetopt" \
  ./configure --prefix=/opt/rlwrap --without-libptytty \
  ac_cv_lib_curses_tgetent=no ac_cv_lib_ncurses_tgetent=no \
  ac_cv_header_curses_h=no ac_cv_header_term_h=no
grep '^LIBS = -lhpuxgetopt  *-lreadline -ltermcap$' src/Makefile > /dev/null
grep '^#define HAVE_TERMCAP_H 1$' config.h > /dev/null
grep '^#define HAVE_GETOPT_LONG 1$' config.h > /dev/null
grep '^#define PTYS_ARE_CLONE 1$' config.h > /dev/null
if grep '^#define HAVE_CURSES_H' config.h; then
  echo "configure found <curses.h> after all"
  exit 1
fi
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# Smoke test from the staged tree.
X="$P/bin/rlwrap"
cd "$T"
eq "$("$X" --version)" "rlwrap $VER" "--version"
eq "$("$X" -v)" "rlwrap $VER" "-v"
eq "$("$X" --help 2>&1 | head -1)" "Usage: rlwrap [options] command ..." "the first line of --help"
# The program loads nothing but the libc: readline and termcap are in it.
eq "$(/usr/ccs/bin/odump -sllibloadlist "$X" | grep -c '/usr/lib/libc\.2')" "1" "libc in the load list"
eq "$(/usr/ccs/bin/odump -sllibloadlist "$X" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld)\.2$')" "0" "other libraries in the load list"
# Input that is no terminal goes to the command as it is.
eq "$(echo '2+3' | HOME=$T "$X" -H "$T/h0" /usr/bin/bc)" "5" "bc under rlwrap, with input from a pipe"
# The exit status of the command is rlwrap's.
rc=0
HOME=$T "$X" -H "$T/h0" /usr/bin/sh -c 'exit 3' < /dev/null || rc=$?
eq "$rc" "3" "the exit status of the command"
rc=0
out=$(HOME=$T "$X" -H "$T/h0" "$T/no-such-command" < /dev/null 2>&1) || rc=$?
eq "$rc|$out" "1|rlwrap: error: Cannot execute $T/no-such-command: No such file or directory" "a command that does not exist"

# (1) HP's bc on a terminal, in a pane of a tmux server of its own, as
# vt100, which HP's terminfo has:
#   2^10                                  -> 1024
#   the up arrow, *2                      -> 2^10*2, from the history
#   9, ^A, 1, ^E, +1                      -> 19+1
#   ^R ^10*                               -> 2^10*2, found by search
#   sq, the Tab key, (16)                 -> sqrt (16), from the word list
#   qu, the Tab key                       -> quit
printf 'scale\nsqrt\nquit\nlength\n' > words
"$TM" -L "$SOCK" -f /dev/null new-session -d -s b -x 80 -y 24 "TERM=vt100 HOME=$T $X -H $T/hist -f $T/words /usr/bin/bc; echo rlwrap-exit-\$?; sleep 30"
sleep 4
"$TM" -L "$SOCK" send-keys -t b '2^10' Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t b Up '*2' Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t b '9' C-a '1' C-e '+1' Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t b C-r '^10*' Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t b 'sq' Tab '(16)' Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t b 'qu' Tab Enter
sleep 3
"$TM" -L "$SOCK" capture-pane -p -t b | grep -v '^$' | sed 's/ *$//' > pane.out
"$TM" -L "$SOCK" kill-session -t b
eq "$(cat pane.out | tr '\n' '|')" "2^10|1024|2^10*2|2048|19+1|20|2^10*2|2048|sqrt (16)|4|quit|rlwrap-exit-0|" "the session with HP's bc"
eq "$(sed 's/ *$//' hist | tr '\n' '|')" "2^10|2^10*2|19+1|2^10*2|sqrt (16)|quit|" "the history file of that session"

# (2) The terminal the command gets: it is the command's controlling
# terminal, and it has the settings of the terminal rlwrap was started on.
# A new pty on 11.11 has neither by itself (README, Pseudo-terminals): "#"
# would erase a character there and "@" the line. Then a line wider than
# the screen: two rows, and after ^L they are the only two. rlwrap leaves the
# last column free, as bash does: HP's vt100 entry has no automatic margin.
cat > session.sh << EOF
stty -a > $T/outer.stty
$X -H $T/h1 /usr/bin/sh -c "tty > $T/tty.out; (echo via-dev-tty > /dev/tty) 2> $T/devtty.err; stty -a > $T/inner.stty"
$X -H $T/h2 /usr/bin/cat > $T/cat.out
echo exit-\$? > $T/cat.rc
EOF
W=0123456789a123456789b123456789c123456789d123456789e123456789f123456789g123456789h123456789i123456789
"$TM" -L "$SOCK" -f /dev/null new-session -d -s t -x 80 -y 24 "TERM=vt100 HOME=$T /usr/bin/sh $T/session.sh; sleep 30"
sleep 5
"$TM" -L "$SOCK" send-keys -t t 'a#b@c' Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t t "$W" C-a 'X'
sleep 1
"$TM" -L "$SOCK" capture-pane -p -t t | grep -v '^$' | sed 's/ *$//' | tail -n 2 > wrap.got
"$TM" -L "$SOCK" send-keys -t t C-l
sleep 1
"$TM" -L "$SOCK" capture-pane -p -t t | grep -v '^$' | sed 's/ *$//' > clear.got
"$TM" -L "$SOCK" send-keys -t t Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t t C-d
sleep 3
"$TM" -L "$SOCK" kill-session -t t
eq "$(grep -c '^/dev/' tty.out)" "1" "a terminal name from tty in the command"
eq "$(wc -c < devtty.err | tr -d ' ')" "0" "bytes of complaint when the command opens /dev/tty"
cmp outer.stty inner.stty
eq "$(grep -c 'erase = DEL; kill = \^U' inner.stty)" "1" "the erase and kill characters of the command's terminal"
eq "$(cat cat.out | tr '\n' '|')" "a#b@c|X$W|" "the two lines cat read"
eq "$(cat cat.rc)" "exit-0" "the exit status after ^D"
WANT="X$(echo "$W" | cut -c1-78)|$(echo "$W" | cut -c79-)|"
eq "$(cat wrap.got | tr '\n' '|')" "$WANT" "a line wider than the screen"
eq "$(cat clear.got | tr '\n' '|')" "$WANT" "the screen after ^L"

# (3) A filter: pipeto sends what the command prints for "cmd | pipeline"
# through the pipeline. It waits for the command's next prompt, so the
# command is a shell with one. The perl is the first on PATH.
if [ -x /opt/perl/bin/perl ]; then
  "$TM" -L "$SOCK" -f /dev/null new-session -d -s f -x 80 -y 24 "TERM=vt100 HOME=$T PS1='sh> ' PATH=/opt/perl/bin:/usr/bin RLWRAP_FILTERDIR=$P/share/rlwrap/filters $X -H $T/h3 -z pipeto /usr/bin/sh -i; echo exit-\$?; sleep 30"
  sleep 6
  "$TM" -L "$SOCK" send-keys -t f 'echo 64 6464 | tr 4 X' Enter
  sleep 4
  "$TM" -L "$SOCK" send-keys -t f 'exit' Enter
  sleep 2
  "$TM" -L "$SOCK" capture-pane -p -t f | grep -v '^$' | sed 's/ *$//' > filter.out
  eq "$(cat filter.out | tr '\n' '|')" "sh> echo 64 6464 | tr 4 X|6X 6X6X|sh> exit|exit-0|" "the session with the pipeto filter"
else
  echo "NOTE: no /opt/perl/bin/perl: the filters were not tried"
fi
"$TM" -L "$SOCK" kill-server > /dev/null 2>&1 || true

# The manual through the pipeline HP's man uses.
tbl -TX "$P/share/man/man1/rlwrap.1" 2> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
eq "$(wc -l < man.err | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in rlwrap.1"
grep 'rlwrap - readline wrapper' man.txt > /dev/null

for f in rl-caps.c rl-caps words hist pane.out session.sh outer.stty inner.stty tty.out devtty.err \
  cat.out cat.rc h0 h1 h2 h3 wrap.got clear.got filter.out man.err man.txt; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# No C99-only printf conversion may be left in it.
sh /sd/xfer/tools/depot-printf.sh "$P"

cp /sd/xfer/recipes/rlwrap.psf "$PSF"
for cs in rlwrap.configure rlwrap.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/rlwrap-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/rlwrap-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/rlwrap-build.status
trap - EXIT
