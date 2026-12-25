#!/bin/sh
# Build tmux 3.8a against /opt/ncurses, with libevent 2.1.13 linked in
# statically. Run as root on ama-hpux00.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/tmux-build.status' EXIT
VER=3.8a
LEVER=2.1.13-stable
SRC=/build/src/tmux-${VER}
LESRC=/build/src/libevent-${LEVER}
# libevent and the libc shim are build-time static libraries only. They
# are not packaged, so the depot stays small (/opt has under 50 MB free).
LEPFX=/build/stage/libevent-${LEVER}
SHIM=/build/stage/tmux-hpuxc99
STAGE=/build/pkg/tmux-${VER}
DEPOT=/build/depots/tmux-${VER}
PSF=/build/src/tmux.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
NC=/opt/ncurses
# The manual is converted with mandoc (recipes/mandoc): from the stage until
# that depot is installed.
MANDOC=/build/pkg/mandoc-1.14.6/opt/mandoc/bin/mandoc
[ -x "$MANDOC" ] || MANDOC=/opt/mandoc/bin/mandoc
if [ ! -x "$MANDOC" ]; then
  echo "REFUSE: no mandoc. Build the mandoc recipe first."
  exit 1
fi
# gzip/gunzip live in /usr/contrib/bin; SSH PATH does not include it.
PATH="/usr/local/pa20_32/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/stage /build/depots /build/log

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SHIM" "$LESRC" "$LEPFX" "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done

# --- HP-UX 11.11 libc shim (static) ---
mkdir -p "$SHIM"
cd "$SHIM"
cat > hpuxc99.c << 'EOF'
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/*
 * HP-UX 11.11 vsnprintf() predates C99. It returns -1 when the output is
 * truncated and 0 for a zero size, and it does not know the hh, j, t or
 * z length modifiers. tmux and libevent size their buffers from the C99
 * return value, so both are compiled with -Dvsnprintf=hpux_vsnprintf
 * -Dsnprintf=hpux_snprintf and get these instead.
 */
#define HPUX_VSNPRINTF_MAX (16 * 1024 * 1024)

/* Rewrite the C99 length modifiers into ones this libc knows (ILP32). */
static char *
hpux_c99_format(const char *fmt)
{
	const char	*p;
	char		*out, *o;

	/* Only j grows the format, and only by one character. */
	if ((out = malloc(2 * strlen(fmt) + 1)) == NULL)
		return (NULL);
	o = out;
	for (p = fmt; *p != '\0'; ) {
		*o++ = *p;
		if (*p++ != '%')
			continue;
		while (*p != '\0' && strchr("-+ #0123456789.*'", *p) != NULL)
			*o++ = *p++;
		if (p[0] == 'h' && p[1] == 'h')
			p += 2;		/* a char argument is passed as int */
		else if (*p == 'z' || *p == 't') {
			*o++ = 'l';	/* size_t and ptrdiff_t are long */
			p++;
		} else if (*p == 'j') {
			*o++ = 'l';	/* intmax_t is long long */
			*o++ = 'l';
			p++;
		}
		if (*p != '\0')
			*o++ = *p++;
	}
	*o = '\0';
	return (out);
}

int
hpux_vsnprintf(char *str, size_t size, const char *fmt, va_list ap)
{
	va_list	 ap2;
	char	*f2 = NULL, *tmp;
	size_t	 len, copy;
	int	 n;

	if (strpbrk(fmt, "hjtz") != NULL) {
		if ((f2 = hpux_c99_format(fmt)) == NULL)
			return (-1);
		fmt = f2;
	}

	/* The usual case: the output fits and libc reports its length. */
	if (size > 0) {
		va_copy(ap2, ap);
		n = vsnprintf(str, size, fmt, ap2);
		va_end(ap2);
		if (n >= 0 && (size_t)n < size) {
			free(f2);
			return (n);
		}
	}

	/* Truncated, or the caller is measuring: grow until it fits. */
	n = -1;
	for (len = size < 128 ? 256 : 2 * size; len <= HPUX_VSNPRINTF_MAX;
	    len *= 2) {
		if ((tmp = malloc(len)) == NULL)
			break;
		va_copy(ap2, ap);
		n = vsnprintf(tmp, len, fmt, ap2);
		va_end(ap2);
		if (n >= 0 && (size_t)n < len) {
			if (size > 0) {
				copy = (size_t)n < size - 1 ? (size_t)n : size - 1;
				memcpy(str, tmp, copy);
				str[copy] = '\0';
			}
			free(tmp);
			break;
		}
		free(tmp);
		n = -1;
	}
	free(f2);
	return (n);
}

int
hpux_snprintf(char *str, size_t size, const char *fmt, ...)
{
	va_list	ap;
	int	n;

	va_start(ap, fmt);
	n = hpux_vsnprintf(str, size, fmt, ap);
	va_end(ap);
	return (n);
}

/*
 * HP-UX 11.11 libc has no strtoll, strtoull, llabs or strsignal. It
 * exports the first two under the names inttypes.h uses for strtoimax().
 */
extern long long		__strtoll(const char *, char **, int);
extern unsigned long long	__strtoull(const char *, char **, int);

long long
strtoll(const char *s, char **end, int base)
{
	return (__strtoll(s, end, base));
}

unsigned long long
strtoull(const char *s, char **end, int base)
{
	return (__strtoull(s, end, base));
}

long long
llabs(long long n)
{
	return (n < 0 ? -n : n);
}

char *
strsignal(int sig)
{
	static char	buf[32];

	snprintf(buf, sizeof buf, "Signal %d", sig);
	return (buf);
}
EOF
# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
"$CC" -std=gnu99 $OPT -c hpuxc99.c
ar rc libhpuxc99.a hpuxc99.o
# Every vsnprintf and snprintf call in libevent and tmux goes to the shim.
# The stdio.h prototypes are renamed with them, so the calls stay typed.
C99="-Dvsnprintf=hpux_vsnprintf -Dsnprintf=hpux_snprintf"

# --- libevent (static) ---
"$GTAR" -C /build/src -xzf /sd/xfer/src/libevent-${LEVER}.tar.gz
cd "$LESRC"
# HP-UX 11.11 without the IPv6 product has no if_nametoindex(). libevent
# calls it only to resolve an IPv6 scope name, which tmux never does.
sed 's/if_index = if_nametoindex(scope + 1);/if_index = 0;/' evutil.c > evutil.c.hpux
mv evutil.c.hpux evutil.c
grep 'if_index = 0;' evutil.c >/dev/null
CC="$CC" CFLAGS="$OPT" \
  CPPFLAGS="$C99" \
  LDFLAGS="-L${SHIM}" \
  LIBS="-lhpuxc99" \
  ./configure --prefix="$LEPFX" \
    --disable-shared \
    --disable-openssl \
    --disable-samples \
    --disable-libevent-regress \
    --disable-thread-support
grep '^S\["CFLAGS"\]=.*-fno-tree-sra' config.status > /dev/null
"$MAKE" -j1
"$MAKE" install
test -f "$LEPFX/lib/libevent_core.a"

# --- tmux ---
"$GTAR" -C /build/src -xzf /sd/xfer/src/tmux-${VER}.tar.gz
cd "$SRC"
test -f ./configure
# tmux wants en_US.UTF-8 or C.UTF-8. HP-UX has neither name, and its
# C.utf8 cannot decode multibyte input. univ.utf8 decodes the BMP.
sed 's/setlocale(LC_CTYPE, "C.UTF-8") == NULL) {/setlocale(LC_CTYPE, "C.UTF-8") == NULL \&\& setlocale(LC_CTYPE, "univ.utf8") == NULL) {/' tmux.c > tmux.c.hpux
mv tmux.c.hpux tmux.c
grep 'univ.utf8' tmux.c >/dev/null
# HP-UX headers do not declare environ.
awk '{print} /#include "compat.h"/{print ""; print "extern char **environ;"}' compat/setenv.c > compat/setenv.c.hpux
mv compat/setenv.c.hpux compat/setenv.c
grep 'extern char \*\*environ;' compat/setenv.c >/dev/null
# HP-UX 11.11 sscanf does not know %hhx, so "#rrggbb" colours fail to
# parse. The six hex digits are already validated; convert them at once.
sed 's|n = sscanf(s + 1, "%2hhx%2hhx%2hhx", &r, &g, &b);|i = strtoul(s + 1, NULL, 16); r = i >> 16; g = i >> 8; b = i; n = 3;|' colour.c > colour.c.hpux
mv colour.c.hpux colour.c
grep 'i = strtoul(s + 1, NULL, 16);' colour.c >/dev/null
# HP-UX 11.11 declares CLOCK_REALTIME as an enum constant (1), not a
# macro. compat.h sees no macro and defines it as 0, which is
# CLOCK_INVALID here: clock_gettime() fails, get_timer() returns stack
# garbage, and every format expansion hits its time limit and comes
# back empty. Keep the enum. 11.11 has no CLOCK_MONOTONIC.
sed 's/^#define CLOCK_REALTIME 0$/#define CLOCK_REALTIME CLOCK_REALTIME/' compat.h > compat.h.hpux
mv compat.h.hpux compat.h
grep '^#define CLOCK_REALTIME CLOCK_REALTIME$' compat.h >/dev/null
# HP-UX 11.11 has no TIOCSCTTY, and tmux opens the slave of a pane's pty
# with O_NOCTTY, so the command in a pane had no controlling terminal:
# no /dev/tty, no job control, control-C and control-Z did nothing, and
# kill-session left the command running. A new pty also has the settings
# of a terminal that nothing has set up: the eighth bit of every input
# byte is cleared, '@' erases the line, the interrupt key is DEL and there
# is no suspend key. The patch opens the slave once more without the flag
# and sets those keys.
/usr/bin/patch -p0 compat/forkpty-hpux.c < /sd/xfer/recipes/tmux-forkpty-hpux.patch
grep 'open(path, O_RDWR)) == -1' compat/forkpty-hpux.c > /dev/null
grep 'c_iflag &= ~ISTRIP' compat/forkpty-hpux.c > /dev/null
[ ! -f compat/forkpty-hpux.c.rej ]
# HP's sh puts COLUMNS and LINES in the environment, set from the size of the
# terminal it starts on, and a shell keeps the values it is started with. The
# server took them from the shell that started it and gave them to every
# pane: a pane of another size than that terminal, or one below a status
# line, had a wrong COLUMNS and LINES, and curses takes those two before it
# asks the terminal. nano in an 80 by 24 pane of a server started on a 132
# by 40 terminal drew for 132 by 40. The patch leaves the two out of the
# server's environment; the shell in a pane then sets them from the pane.
/usr/bin/patch -p0 tmux.c < /sd/xfer/recipes/tmux-environ-size-hpux.patch
grep '^	environ_unset(global_environ, "COLUMNS");$' tmux.c > /dev/null
grep '^	environ_unset(global_environ, "LINES");$' tmux.c > /dev/null
[ ! -f tmux.c.rej ]
# The shim defines these. Without a prototype gcc assumes they return
# int, and compat/strtonum.c would then read the wrong half of every
# long long on PA-RISC.
cat >> compat.h << 'EOF'

/* HP-UX 11.11: defined in libhpuxc99.a. */
long long		 strtoll(const char *, char **, int);
unsigned long long	 strtoull(const char *, char **, int);
long long		 llabs(long long);
char			*strsignal(int);
EOF

SHLIB_PATH="${NC}/lib${SHLIB_PATH:+:$SHLIB_PATH}"
export SHLIB_PATH
# -D_REENTRANT declares localtime_r, gmtime_r and ctime_r.
# -D_LARGEFILE_SOURCE declares fseeko and ftello.
# There is no pkg-config here, so LIBNCURSESW_* name the library directly.
# Without them configure adds -lncurses, which /opt/ncurses does not have.
CC="$CC" CFLAGS="$OPT" \
  CPPFLAGS="$C99 -D_REENTRANT -D_LARGEFILE_SOURCE -I${LEPFX}/include" \
  LDFLAGS="-L${LEPFX}/lib -L${SHIM} -Wl,+b,${NC}/lib" \
  LIBS="-lhpuxc99" \
  LIBNCURSESW_CFLAGS="-I${NC}/include" \
  LIBNCURSESW_LIBS="-L${NC}/lib -lncursesw" \
  ./configure --prefix=/opt/tmux
grep '^S\["CFLAGS"\]=.*-fno-tree-sra' config.status > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
# HP-UX nroff has no mdoc macros. Install the man(7) form instead.
# tmux reads its system configuration from /etc/tmux.conf.
# mandoc writes the man(7) form, and tools/man-hpux.pl fits it to HP's nroff
# and tbl. Until 2026-12-24 the mdoc2man.awk of tmux's archive did this. HP's
# nroff showed that page with "[ti]" for the ~ of ~/.tmux.conf and "[aq]" for
# an apostrophe, and the tables of format variables came out as lines like
# "session_alerts" Ta "" Ta "List of window indexes with alerts".
M1="$STAGE/opt/tmux/share/man/man1/tmux.1"
sed -e 's|@SYSCONFDIR@|/etc|g' tmux.1 > tmux.hpux.1
"$MANDOC" -Tman tmux.hpux.1 | /opt/perl/bin/perl /sd/xfer/tools/man-hpux.pl -s > "$M1"
# The page as HP's man shows it: through tbl, neqn, nroff and col.
tbl -TX "$M1" 2> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
if [ -s man.err ]; then
  echo "tmux.1: tbl, neqn or nroff complained:"
  cat man.err
  exit 1
fi
grep '~/\.tmux\.conf' man.txt > /dev/null
grep 'session_alerts.*List of window indexes with alerts' man.txt > /dev/null
grep 'host_short.*#h.*Hostname of local host' man.txt > /dev/null
if grep -E '\[(aq|ti)\]|" Ta "' man.txt; then
  echo "tmux.1: a special character or a table row came out unconverted"
  exit 1
fi
echo "tmux.1: `wc -l < man.txt | tr -d ' '` lines through HP's man pipeline"
# tmux sets TERM=tmux-256color in every pane. HP-UX curses programs (vi,
# more, tput) read /usr/share/lib/terminfo, which has no such entry, and
# refuse to start. Compile one with the HP tic from the ncurses source,
# limited to the capabilities HP-UX knows. tmux.configure links it into
# the system database.
HPTI="$STAGE/opt/tmux/share/hpux-terminfo"
mkdir -p "$HPTI"
"$NC/bin/infocmp" -RHP tmux-256color > tmux-256color.ti
TERMINFO="$HPTI" /usr/bin/tic tmux-256color.ti
test -f "$HPTI/t/tmux-256color"
TERMINFO="$HPTI" TERM=tmux-256color /usr/bin/tput clear >/dev/null
TMUXBIN="$STAGE/opt/tmux/bin/tmux"
test -x "$TMUXBIN"
"$TMUXBIN" -V
# Sessions, panes, formats, numeric arguments, colours and vi in a pane.
# TERMINFO stands in for the symlink tmux.configure makes at install.
TERMINFO="$HPTI" sh /sd/xfer/recipes/check-tmux.sh "$TMUXBIN"

cp /sd/xfer/recipes/tmux.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in tmux.configure tmux.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/tmux-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/tmux-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/tmux-build.status
trap - EXIT
