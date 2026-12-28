#!/usr/bin/sh
# Build what the libc and the headers of HP-UX 11.11 lack into <dir>, for a
# package that is written for a system of today, and run the test.
#   hpuxlibc.sh <dir> <cc> [flags...]
# <dir>/libhpuxlibc.a then holds the functions of hpuxlibc.c, one object per
# part, the C99 printf of hpuxc99.c and the getopt_long() of hpux-getopt.c.
# <dir>/include has a header for each one that is missing (err.h, getopt.h,
# ...) and one in front of each that lacks a declaration: it includes the one
# of the system and adds to it. A recipe builds a package in C with
#   CPPFLAGS="-include $L/hpuxc99.h -I$L/include" LDFLAGS="-L$L" LIBS="-lhpuxlibc"
# and one in C++ with -include tools/hpuxcxx.h in front of the other, because
# hpuxc99.h renames printf with macros, which the headers of libstdc++ do not
# survive when they are read later. It goes into CXXFLAGS then, not CPPFLAGS.
# A C++ package that prints no "%zu" needs neither; depot-printf.sh -o tells.
# Nothing is included before the package's own config.h this way.
set -e
dir=$1
cc=$2
shift 2
src=`dirname "$0"`
src=`cd "$src" && pwd`
sh "$src/hpuxc99.sh" "$dir" "$cc" "$@"
sh "$src/hpux-getopt.sh" "$dir" "$cc" "$@"
cp "$src/hpuxlibc.c" "$src/hpuxlibc-test.c" "$dir"
cd "$dir"
# hpuxlibc.c needs this one itself.
cat > spawn.h << 'EOF'
#ifndef HPUXLIBC_SPAWN_H
#define HPUXLIBC_SPAWN_H
#include <signal.h>
#include <sys/types.h>
#ifdef __cplusplus
extern "C" {
#endif
#define POSIX_SPAWN_RESETIDS 1
#define POSIX_SPAWN_SETPGROUP 2
#define POSIX_SPAWN_SETSIGDEF 4
#define POSIX_SPAWN_SETSIGMASK 8
struct hpuxlibc_action { int what, fd, fd2, flags; mode_t mode; char *path; };
typedef struct { int n; struct hpuxlibc_action *v; } posix_spawn_file_actions_t;
typedef struct { short flags; pid_t pgroup; sigset_t def, mask; } posix_spawnattr_t;
int posix_spawn(pid_t *, const char *, const posix_spawn_file_actions_t *, const posix_spawnattr_t *, char *const [], char *const []);
int posix_spawnp(pid_t *, const char *, const posix_spawn_file_actions_t *, const posix_spawnattr_t *, char *const [], char *const []);
int posix_spawn_file_actions_init(posix_spawn_file_actions_t *);
int posix_spawn_file_actions_destroy(posix_spawn_file_actions_t *);
int posix_spawn_file_actions_addclose(posix_spawn_file_actions_t *, int);
int posix_spawn_file_actions_adddup2(posix_spawn_file_actions_t *, int, int);
int posix_spawn_file_actions_addopen(posix_spawn_file_actions_t *, int, const char *, int, mode_t);
int posix_spawnattr_init(posix_spawnattr_t *);
int posix_spawnattr_destroy(posix_spawnattr_t *);
int posix_spawnattr_setflags(posix_spawnattr_t *, short);
int posix_spawnattr_setpgroup(posix_spawnattr_t *, pid_t);
int posix_spawnattr_setsigdefault(posix_spawnattr_t *, const sigset_t *);
int posix_spawnattr_setsigmask(posix_spawnattr_t *, const sigset_t *);
#ifdef __cplusplus
}
#endif
#endif
EOF
parts=`sed -n 's/^#ifdef PART_//p' hpuxlibc.c`
objs="hpuxc99.o hpuxc99-iconv.o hpux-fflush.o hpux-getopt.o"
for p in $parts; do
	# -fno-builtin: strndup() must not become a call of strndup().
	"$cc" -std=gnu99 -O2 -Wall -fno-builtin "$@" -DPART_$p -c -o part-$p.o hpuxlibc.c
	objs="$objs part-$p.o"
done
rm -f libhpuxlibc.a
ar rc libhpuxlibc.a $objs

I=include
mkdir -p $I/sys
cp spawn.h $I/spawn.h
# head <header>: the one of the system first, then what is added.
head() {
	g=HPUXLIBC_`echo "$1" | tr 'a-z./' 'A-Z__'`
	echo "/* tools/hpuxlibc.sh of hpux-depots: the $1 of HP-UX 11.11 and more. */"
	# No complaint about #include_next under -Wpedantic.
	echo "#pragma GCC system_header"
	echo "#include_next <$1>"
	echo "#ifndef $g"
	echo "#define $g"
	echo "#ifdef __cplusplus"
	echo "extern \"C\" {"
	echo "#endif"
}
tail() {
	echo "#ifdef __cplusplus"
	echo "}"
	echo "#endif"
	echo "#endif"
}
{
	# HP declares fseeko() and ftello() with this only; g++ sets it itself.
	echo "#ifndef _LARGEFILE_SOURCE"
	echo "#define _LARGEFILE_SOURCE 1"
	echo "#endif"
	head stdio.h
	cat << 'EOF'
/* 14 in the headers of HP, where a file name has up to 255 characters and a
 * path 1023: programs make their buffers of these. */
#undef FILENAME_MAX
#define FILENAME_MAX 1024
#include <stdarg.h>
#include <sys/types.h>
int asprintf(char **, const char *, ...);
int vasprintf(char **, const char *, va_list);
int dprintf(int, const char *, ...);
int vdprintf(int, const char *, va_list);
ssize_t getline(char **, size_t *, FILE *);
ssize_t getdelim(char **, size_t *, int, FILE *);
FILE *fmemopen(void *, size_t, const char *);
EOF
	tail
} > $I/stdio.h
{
	head limits.h
	cat << 'EOF'
#undef NAME_MAX
#define NAME_MAX 255
EOF
	tail
} > $I/limits.h
{
	head stdlib.h
	cat << 'EOF'
#include <sys/types.h>
float strtof(const char *, char **);
long long strtoll(const char *, char **, int);
unsigned long long strtoull(const char *, char **, int);
long long atoll(const char *);
void _Exit(int) __attribute__((noreturn));
int posix_openpt(int);
int getloadavg(double *, int);
int setenv(const char *, const char *, int);
int unsetenv(const char *);
char *mkdtemp(char *);
int mkstemps(char *, int);
int posix_memalign(void **, size_t, size_t);
void *aligned_alloc(size_t, size_t);
void *reallocarray(void *, size_t, size_t);
const char *getprogname(void);
void setprogname(const char *);
unsigned int arc4random(void);
unsigned int arc4random_uniform(unsigned int);
void arc4random_buf(void *, size_t);
#ifndef alloca
#define alloca(size) __builtin_alloca(size)
#endif
double hpuxlibc_strtod(const char *, char **);
char *hpuxlibc_realpath(const char *, char *);
#ifndef __cplusplus
#undef realpath
#define realpath hpuxlibc_realpath
#undef strtod
#undef atof
#define strtod hpuxlibc_strtod
#define atof(s) hpuxlibc_strtod((s), (char **) 0)
#endif
EOF
	tail
} > $I/stdlib.h
{
	# With a char that has the top bit set the macros of HP read in front of
	# their table: in the C locale isdigit() is wrong for 50 of the 128. Other
	# systems take such a char, and programs count on it.
	echo "#pragma GCC system_header"
	echo "#include_next <ctype.h>"
	echo "#if !defined HPUXLIBC_CTYPE_H && !defined __cplusplus"
	echo "#define HPUXLIBC_CTYPE_H"
	for f in isalnum isalpha isblank iscntrl isdigit isgraph islower isprint ispunct isspace isupper isxdigit tolower toupper; do
		echo "static __inline__ int hpuxlibc_$f(int c) { return $f(c < -1 ? c + 256 : c); }"
		echo "#undef $f"
		echo "#define $f(c) hpuxlibc_$f(c)"
	done
	echo "#endif"
} > $I/ctype.h
{
	head math.h
	echo 'double tgamma(double);'
	echo 'double fma(double, double, double);'
	# In HP's header they are variables, and cannot be in an initializer.
	echo '#undef NAN'
	echo '#undef INFINITY'
	echo '#define NAN __builtin_nanf("")'
	echo '#define INFINITY __builtin_inff()'
	tail
} > $I/math.h
{
	head string.h
	cat << 'EOF'
#include <sys/types.h>
#include <strings.h>
char *stpcpy(char *, const char *);
char *stpncpy(char *, const char *, size_t);
void *mempcpy(void *, const void *, size_t);
size_t strnlen(const char *, size_t);
char *strndup(const char *, size_t);
size_t strlcpy(char *, const char *, size_t);
size_t strlcat(char *, const char *, size_t);
char *strchrnul(const char *, int);
void *memrchr(const void *, int, size_t);
void *memmem(const void *, size_t, const void *, size_t);
char *strcasestr(const char *, const char *);
char *strsep(char **, const char *);
char *strsignal(int);
EOF
	tail
} > $I/string.h
{
	head inttypes.h
	cat << 'EOF'
#include <stddef.h>
intmax_t wcstoimax(const wchar_t *, wchar_t **, int);
uintmax_t wcstoumax(const wchar_t *, wchar_t **, int);
#ifndef strtoimax
intmax_t strtoimax(const char *, char **, int);
#endif
#ifndef strtoumax
uintmax_t strtoumax(const char *, char **, int);
#endif
#ifndef PRIiMAX
#define PRIiMAX PRIi64
#endif
#ifndef PRIXMAX
#define PRIXMAX PRIX64
#endif
#ifndef SCNuMAX
#define SCNuMAX SCNu64
#endif
#ifndef PRIdPTR
#define PRIdPTR PRId32
#define PRIiPTR PRIi32
#define PRIoPTR PRIo32
#define PRIuPTR PRIu32
#define PRIxPTR PRIx32
#define PRIXPTR PRIX32
#endif
EOF
	tail
} > $I/inttypes.h
mkdir -p $I/net $I/sys
{
	head sys/mman.h
	cat << 'EOF'
#ifndef MAP_ANON
#define MAP_ANON MAP_ANONYMOUS
#endif
EOF
	tail
} > $I/sys/mman.h
{
	head net/if.h
	cat << 'EOF'
#ifndef IF_NAMESIZE
#define IF_NAMESIZE IFNAMSIZ
#endif
unsigned int if_nametoindex(const char *);
char *if_indextoname(unsigned int, char *);
EOF
	tail
} > $I/net/if.h
{
	head wchar.h
	echo 'wchar_t *wcsdup(const wchar_t *);'
	echo 'long long wcstoll(const wchar_t *, wchar_t **, int);'
	echo 'unsigned long long wcstoull(const wchar_t *, wchar_t **, int);'
	# HP's wchar.h has no mbstate_t under gcc -ansi.
	echo '#ifdef _INCLUDE__STDC_A1_SOURCE'
	echo 'size_t mbsnrtowcs(wchar_t *, const char **, size_t, size_t, mbstate_t *);'
	echo '#endif'
	tail
} > $I/wchar.h
{
	head time.h
	# The clocks of HP are an enum, which "#ifdef CLOCK_REALTIME" does not see.
	cat << 'EOF'
#include <sys/types.h>
#include <sys/time.h>
time_t timegm(struct tm *);
#define CLOCK_REALTIME CLOCK_REALTIME
#ifndef CLOCK_MONOTONIC
#define CLOCK_MONOTONIC ((clockid_t)6)
int hpuxlibc_clock_gettime(clockid_t, struct timespec *);
#define clock_gettime hpuxlibc_clock_gettime
#endif
EOF
	tail
} > $I/time.h
{
	head unistd.h
	cat << 'EOF'
#include <sys/types.h>
int seteuid(uid_t);
int setegid(gid_t);
int daemon(int, int);
int getentropy(void *, size_t);
/* The one of the system takes the timer of alarm() and refuses a second. */
int hpuxlibc_usleep(unsigned int);
#define usleep hpuxlibc_usleep
EOF
	tail
} > $I/unistd.h
{
	head termios.h
	echo 'void cfmakeraw(struct termios *);'
	tail
} > $I/termios.h
# The ones there are none of. "head" would include the one of the system.
cat > $I/err.h << 'EOF'
#ifndef HPUXLIBC_ERR_H
#define HPUXLIBC_ERR_H
#include <stdarg.h>
#ifdef __cplusplus
extern "C" {
#endif
void err(int, const char *, ...) __attribute__((__noreturn__));
void errx(int, const char *, ...) __attribute__((__noreturn__));
void verr(int, const char *, va_list) __attribute__((__noreturn__));
void verrx(int, const char *, va_list) __attribute__((__noreturn__));
void warn(const char *, ...);
void warnx(const char *, ...);
void vwarn(const char *, va_list);
void vwarnx(const char *, va_list);
#ifdef __cplusplus
}
#endif
#endif
EOF
cat > $I/error.h << 'EOF'
#ifndef HPUXLIBC_ERROR_H
#define HPUXLIBC_ERROR_H
#ifdef __cplusplus
extern "C" {
#endif
void error(int, int, const char *, ...);
#ifdef __cplusplus
}
#endif
#endif
EOF
cat > $I/pty.h << 'EOF'
#ifndef HPUXLIBC_PTY_H
#define HPUXLIBC_PTY_H
#include <sys/types.h>
#include <sys/ioctl.h>
#include <sys/termios.h>
#include <termios.h>
#ifdef __cplusplus
extern "C" {
#endif
int openpty(int *, int *, char *, const struct termios *, const struct winsize *);
int login_tty(int);
pid_t forkpty(int *, char *, const struct termios *, const struct winsize *);
#ifdef __cplusplus
}
#endif
#endif
EOF
cat > $I/sys/select.h << 'EOF'
#ifndef HPUXLIBC_SELECT_H
#define HPUXLIBC_SELECT_H
#include <sys/types.h>
#include <sys/time.h>
#include <time.h>
#include <signal.h>
#ifdef __cplusplus
extern "C" {
#endif
int pselect(int, fd_set *, fd_set *, fd_set *, const struct timespec *, const sigset_t *);
#ifdef __cplusplus
}
#endif
#endif
EOF
echo '#include <unistd.h>' > $I/sys/random.h
cat > $I/sys/cdefs.h << 'EOF'
#ifndef HPUXLIBC_CDEFS_H
#define HPUXLIBC_CDEFS_H
#ifdef __cplusplus
#define __BEGIN_DECLS	extern "C" {
#define __END_DECLS	}
#else
#define __BEGIN_DECLS
#define __END_DECLS
#endif
#ifndef __P
#define __P(args)	args
#endif
#endif
EOF
cat > $I/paths.h << 'EOF'
#ifndef HPUXLIBC_PATHS_H
#define HPUXLIBC_PATHS_H
#define _PATH_BSHELL	"/usr/bin/sh"
#define _PATH_DEVNULL	"/dev/null"
#define _PATH_TTY	"/dev/tty"
#define _PATH_TMP	"/tmp/"
#define _PATH_VARTMP	"/var/tmp/"
#define _PATH_VI	"/usr/bin/vi"
#define _PATH_MAILDIR	"/var/mail"
#define _PATH_DEFPATH	"/usr/bin:/usr/ccs/bin"
#endif
EOF
cat > $I/libintl.h << 'EOF'
/* No message catalogues: English only. */
#ifndef HPUXLIBC_LIBINTL_H
#define HPUXLIBC_LIBINTL_H
#define gettext(s)		((char *) (s))
#define dgettext(d, s)		((char *) (s))
#define dcgettext(d, s, c)	((char *) (s))
#define ngettext(s, p, n)	((char *) ((n) == 1 ? (s) : (p)))
#define dngettext(d, s, p, n)	((char *) ((n) == 1 ? (s) : (p)))
#define textdomain(d)		((char *) 0)
#define bindtextdomain(d, p)	((char *) 0)
#define bind_textdomain_codeset(d, c)	((char *) 0)
#endif
EOF

"$cc" -std=gnu99 -O2 -Wall -Werror=implicit-function-declaration "$@" -include "$dir/hpuxc99.h" -I"$dir/include" \
	-o hpuxlibc-test hpuxlibc-test.c -L"$dir" -lhpuxlibc -lm
./hpuxlibc-test
# Every header has to compile alone, and in the strict mode of gcc -ansi, which
# hides much of HP's headers.
n=0
for h in `cd "$I" && find . -name '*.h' | sort`; do
	echo "#include <$h>" | sed 's,<\./,<,' > header.c
	for m in ansi std=gnu99; do
		"$cc" -$m -D_HPUX_SOURCE -include "$dir/hpuxc99.h" -I"$dir/include" -fsyntax-only header.c
	done
	n=`expr $n + 1`
done
echo "hpuxlibc.sh: $n headers compile"
