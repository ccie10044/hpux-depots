#!/bin/sh
# Build GNU readline 8.3 with the official patches readline83-001 to -006:
# libreadline.a and libhistory.a, their headers and their manuals. 11.11 has
# no readline of its own, and bash holds a private copy. The recipes of
# programs that read commands from a terminal link this one, which is what
# gives them line editing, completion and a history.
# Archives only, no shared library: a program holds the code it uses and
# needs no depot at run time. It links HP's libtermcap.a from /usr/lib, and
# is built for that library: a program that links -lcurses in its place gets
# no terminal capabilities (see the two macros below).
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
SOCK=readline-check.$$
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/usr/local/bin/tmux
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/readline-build.status; "$TM" -L "$SOCK" kill-server > /dev/null 2>&1 || true' EXIT
VER=8.3
SRC=/build/src/readline-${VER}
STAGE=/build/pkg/readline-${VER}
DEPOT=/build/depots/readline-${VER}
PSF=/build/src/readline.psf
P="$STAGE/opt/readline"
T=/build/tmp/readline-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# HP's sh exports COLUMNS and LINES; the pane of the check below would take
# them for its size. "|| true": unset of an unset variable returns 1.
unset COLUMNS LINES TMUX TMUX_PANE || true
[ -x "$TM" ]

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/readline-${VER}.tar.gz
cd "$SRC"

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
for p in /sd/xfer/src/readline-${VER}-patches/readline83-*; do
  /usr/bin/patch -p0 < "$p"
done
[ "$(tail -n 1 patchlevel)" = "6" ]
# The printf family of 11.11 is older than C99, and a library cannot bring
# tools/hpuxc99.c along. Two places in readline need the newer one:
# - export-completions prints a size_t with %zd, which came out as "zd";
# - rl_message() takes the length it needs from vsnprintf(), which returns
#   -1 here when the text does not fit: a message over 127 bytes was cut.
/usr/bin/patch -p0 < /sd/xfer/recipes/readline-printf-hpux.patch
if ls ./*.rej > /dev/null 2>&1; then
  ls ./*.rej
  exit 1
fi
grep '"%lu\\n", (unsigned long)len' complete.c > /dev/null
grep 'while ((bneed < 0 && msg_bufsiz < 65536)' display.c > /dev/null

CC="$CC" CFLAGS="-O2" ./configure --prefix=/opt/readline --disable-shared --enable-static
# For the log: the terminal library, and what was found for wide characters.
grep '^TERMCAP_LIB = ' Makefile
grep -E '^#define (HAVE_VSNPRINTF|HAVE_WCWIDTH|HANDLE_MULTIBYTE|WCWIDTH_BROKEN) ' config.h || true
grep '^TERMCAP_LIB = -ltermcap$' Makefile > /dev/null
# configure gives every HP-UX build -DTGETENT_BROKEN -DTGETFLAG_BROKEN. They
# fit HP's X/Open curses (-lcurses, the shared libxcurses.1), where tgetent()
# and tgetflag() answer 0 for "yes" and -1 for "no". This library is linked
# with /usr/lib/libtermcap.a, HP's older curses as an archive, and there the
# two answer 1 and 0, as everywhere else. With the macros readline took
# vt100, xterm and hpterm for unknown terminals and had no capability of
# theirs: a line wider than the screen scrolled sideways on one row, and ^L
# cleared nothing.
grep '^LOCAL_CFLAGS = -DTGETENT_BROKEN -DTGETFLAG_BROKEN ' Makefile > /dev/null
sed 's/^LOCAL_CFLAGS = -DTGETENT_BROKEN -DTGETFLAG_BROKEN /LOCAL_CFLAGS = /' Makefile > Makefile.new
mv Makefile.new Makefile
grep '^LOCAL_CFLAGS = -DRL_LIBRARY_VERSION' Makefile > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
# readline.pc asks for a package "termcap", and nothing here has a
# termcap.pc: pkg-config --static --libs readline ended in "Package termcap
# was not found". The library is HP's, so it is named as one.
grep '^Requires.private: termcap$' "$P/lib/pkgconfig/readline.pc" > /dev/null
sed 's/^Requires.private: termcap$/Libs.private: -ltermcap/' "$P/lib/pkgconfig/readline.pc" > "$P/lib/pkgconfig/readline.pc.new"
mv "$P/lib/pkgconfig/readline.pc.new" "$P/lib/pkgconfig/readline.pc"
grep '^Libs.private: -ltermcap$' "$P/lib/pkgconfig/readline.pc" > /dev/null

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test: a program compiled and linked against the staged library.
mkdir -p "$T"
cd "$T"
for f in include/readline/readline.h include/readline/history.h lib/libreadline.a lib/libhistory.a \
    lib/pkgconfig/readline.pc lib/pkgconfig/history.pc share/man/man3/readline.3 share/man/man3/history.3 \
    share/info/readline.info share/doc/readline/README; do
  [ -f "$P/$f" ] || { echo "SMOKE FAIL: $f is not in the stage"; exit 1; }
done
cat > rl-smoke.c << 'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <readline/readline.h>
#include <readline/history.h>

static char *words[] = { "abc", "abd", NULL };

static char *gen(const char *text, int state)
{
	static int i;
	char *w;

	if (state == 0)
		i = 0;
	while ((w = words[i]) != NULL) {
		i++;
		if (strncmp(w, text, strlen(text)) == 0)
			return strdup(w);
	}
	return NULL;
}

static char **comp(const char *text, int start, int end)
{
	rl_attempted_completion_over = 1;
	return rl_completion_matches(text, gen);
}

static void quiet(void)
{
}

int main(int argc, char **argv)
{
	char *line, *exp, big[301];
	FILE *out;
	int n = 0, r;

	if (argc > 1 && strcmp(argv[1], "version") == 0) {
		printf("%s %x\n", rl_library_version, rl_readline_version);
		return 0;
	}
	if (argc > 2 && strcmp(argv[1], "caps") == 0) {
		/* How many of ten capabilities readline has for a terminal. */
		static const char *caps[] = { "up", "le", "nd", "ce", "cl", "cr", "ku", "kd", "im", "dc", NULL };

		rl_reset_terminal(argv[2]);
		for (r = 0; caps[r]; r++)
			if (rl_get_termcap(caps[r]))
				n++;
		printf("%d of %d\n", n, r);
		return 0;
	}
	if (argc > 2 && strcmp(argv[1], "lines") == 0) {
		/* Five lines, read with editing, completion and a history. */
		if ((out = fopen(argv[2], "w")) == NULL)
			return 1;
		rl_attempted_completion_function = comp;
		using_history();
		while (n < 5 && (line = readline("rl> ")) != NULL) {
			if (*line)
				add_history(line);
			fprintf(out, "%d [%s]\n", ++n, line);
			fflush(out);
			free(line);
		}
		fclose(out);
		return 0;
	}
	if (argc > 2 && strcmp(argv[1], "api") == 0) {
		using_history();
		add_history("echo one two");
		add_history("ls -l /tmp");
		r = history_expand("!! | wc; !echo:2", &exp);
		printf("expand %d [%s]\n", r, exp);
		r = write_history(argv[2]);
		clear_history();
		printf("write %d, after clear %d\n", r, history_length);
		r = read_history(argv[2]);
		printf("read %d, entries %d, first [%s]\n", r, history_length,
		    history_get(history_base)->line);
		/* export-completions prints a size_t. */
		rl_outstream = stdout;
		rl_attempted_completion_function = comp;
		rl_initialize();
		rl_replace_line("ab", 0);
		rl_point = rl_end;
		rl_export_completions(1, 0);
		/* A message longer than the 128 bytes rl_message() starts with. */
		rl_redisplay_function = quiet;
		memset(big, 'm', 300);
		big[300] = '\0';
		rl_message("%s", big);
		printf("message %d\n", (int)strlen(rl_display_prompt));
		return 0;
	}
	return 2;
}
EOF
"$CC" -O2 -Wall -I"$P/include" -o rl-smoke rl-smoke.c -L"$P/lib" -lreadline -lhistory -ltermcap
eq "$(./rl-smoke version)" "8.3 803" "the version in the library"
# What readline knows of a terminal. Built with -DTGETENT_BROKEN the three
# answers were "0 of 10", "0 of 10" and "1 of 10".
eq "$(./rl-smoke caps vt100)" "10 of 10" "capabilities readline has for vt100"
eq "$(./rl-smoke caps hpterm)" "10 of 10" "capabilities readline has for hpterm"
eq "$(./rl-smoke caps no-such-terminal)" "0 of 10" "capabilities readline has for a terminal that does not exist"
# History expansion, the history file, export-completions, a long message.
# Before printf-hpux.patch the fourth line was "zd" and the last "message 127".
cat > api.want << 'EOF'
expand 1 [ls -l /tmp | wc; two]
write 0, after clear 0
read 0, entries 2, first [echo one two]
3
ab
0:2
ab
abc
abd
message 300
EOF
./rl-smoke api "$T/hist.txt" < /dev/null > api.got 2> api.err
if ! cmp -s api.got api.want; then
  diff api.want api.got || true
  cat api.err
  echo "SMOKE FAIL: the answers of the library calls"
  exit 1
fi
eq "$(cat hist.txt | tr '\n' '|')" "echo one two|ls -l /tmp|" "the history file"
# The program loads nothing but the libc: readline and termcap are in it.
eq "$(/usr/ccs/bin/odump -sllibloadlist rl-smoke | grep -c '/usr/lib/libc\.2')" "1" "libc in the load list of the test program"
eq "$(/usr/ccs/bin/odump -sllibloadlist rl-smoke | grep '/' | grep -v -c -E '/usr/lib/(libc|libdld)\.2')" "0" "other libraries in the load list of the test program"

# Line editing on a terminal, in a pane of a tmux server of its own, as
# vt100, which HP's terminfo has. Five lines are read:
#   hello, to the line start with ^A, X           -> Xhello
#   the up arrow                                  -> Xhello, from the history
#   a, the Tab key, c                             -> abc, a completed to ab
#   ^R hel                                        -> Xhello, found by search
#   100 characters, ^A, X                         -> a line wider than the
#       screen. It takes two rows, and after ^L they are the only two.
"$TM" -L "$SOCK" -f /dev/null new-session -d -s rl -x 80 -y 24 "TERM=vt100 $T/rl-smoke lines $T/lines.out"
sleep 3
"$TM" -L "$SOCK" send-keys -t rl 'hello' C-a 'X' Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t rl Up Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t rl 'a' Tab 'c' Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t rl C-r 'hel' Enter
sleep 1
W=0123456789a123456789b123456789c123456789d123456789e123456789f123456789g123456789h123456789i123456789
"$TM" -L "$SOCK" send-keys -t rl "$W" C-a 'X'
sleep 1
"$TM" -L "$SOCK" capture-pane -p -t rl | grep -v '^$' | sed 's/ *$//' | tail -n 2 > wrap.got
"$TM" -L "$SOCK" send-keys -t rl C-l
sleep 1
"$TM" -L "$SOCK" capture-pane -p -t rl | grep -v '^$' | sed 's/ *$//' > clear.got
"$TM" -L "$SOCK" send-keys -t rl Enter
sleep 3
"$TM" -L "$SOCK" kill-server > /dev/null 2>&1 || true
eq "$(cat lines.out | tr '\n' '|')" "1 [Xhello]|2 [Xhello]|3 [abc]|4 [Xhello]|5 [X$W]|" "the five lines read on the terminal"
# Built with -DTGETENT_BROKEN the line stayed on one row that ended "g123>".
WANT="rl> X0123456789a123456789b123456789c123456789d123456789e123456789f123456789g1234|56789h123456789i123456789|"
eq "$(cat wrap.got | tr '\n' '|')" "$WANT" "a line wider than the screen"
eq "$(cat clear.got | tr '\n' '|')" "$WANT" "the screen after ^L"

# pkg-config, when the pkgconf build is there: what a static link needs.
PKGC=/build/pkg/pkgconf-3.0.11/opt/pkgconf/bin/pkgconf
[ -x "$PKGC" ] || PKGC=/opt/pkgconf/bin/pkgconf
if [ -x "$PKGC" ]; then
  eq "$(PKG_CONFIG_PATH=$P/lib/pkgconfig "$PKGC" --static --libs readline)" "-L/opt/readline/lib -lreadline -ltermcap" "pkgconf --static --libs readline"
  eq "$(PKG_CONFIG_PATH=$P/lib/pkgconfig "$PKGC" --modversion history)" "8.3" "pkgconf --modversion history"
fi
# The manuals through HP's nroff.
for m in readline history; do
  nroff -man "$P/share/man/man3/$m.3" 2> "$m.err" | col -bx > "$m.txt"
  eq "$(wc -l < "$m.err" | tr -d ' ')" "0" "lines HP nroff -man complained about in $m.3"
done
grep 'readline - get a line from a user with editing' readline.txt > /dev/null
grep 'history - GNU History Library' history.txt > /dev/null
# No C99-only printf conversion is left in the two archives.
for a in libreadline.a libhistory.a; do
  n=$(strings -a "$P/lib/$a" | grep -c -E '%[0-9.+# -]*(z|j|t|ll|hh)[diouxX]' || true)
  eq "$n" "0" "C99-only printf conversions in $a"
done

for f in rl-smoke.c rl-smoke api.want api.got api.err hist.txt lines.out wrap.got clear.got readline.err readline.txt history.err history.txt; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
rmdir "$T"

cp /sd/xfer/recipes/readline.psf "$PSF"
for cs in readline.configure readline.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/readline-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/readline-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/readline-build.status
trap - EXIT
