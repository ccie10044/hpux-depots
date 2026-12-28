/*
 * hpuxlibc.c: functions that programs of today expect and the libc of HP-UX
 * 11.11 does not have. tools/hpuxlibc.sh compiles this file once per part,
 * so that a program gets only the parts it calls, and writes the headers
 * that declare them.
 *
 * Not here on purpose: flock(). What fcntl() can do is not the same lock (it
 * is gone when any descriptor of the file is closed), so a package that asks
 * for flock() has to be looked at.
 */
#include <sys/types.h>
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <float.h>
#include <limits.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <time.h>
#include <unistd.h>

int hpux_vsnprintf(char *, size_t, const char *, va_list);

#ifdef PART_strtoll
/* The libc has the two under these names and declares neither. */
extern long long __strtoll(const char *, char **, int);
extern unsigned long long __strtoull(const char *, char **, int);
long long strtoll(const char *s, char **e, int b) { return __strtoll(s, e, b); }
unsigned long long strtoull(const char *s, char **e, int b) { return __strtoull(s, e, b); }
long long strtoimax(const char *s, char **e, int b) { return __strtoll(s, e, b); }
unsigned long long strtoumax(const char *s, char **e, int b) { return __strtoull(s, e, b); }
long long atoll(const char *s) { return __strtoll(s, NULL, 10); }
#endif

#ifdef PART_exit
void _Exit(int status)
{
	_exit(status);
}
#endif

#ifdef PART_wcstoll
#include <wchar.h>
#include <wctype.h>
extern long long __strtoll(const char *, char **, int);
extern unsigned long long __strtoull(const char *, char **, int);
/* A number is written in ASCII, so it is read by strtoll() from a copy. */
static char *narrow(const wchar_t *s, size_t *skipped)
{
	size_t i = 0, n;
	char *b;

	while (iswspace(s[i]))
		i++;
	*skipped = i;
	for (n = 0; (s[i + n] >= '0' && s[i + n] <= '9') || (s[i + n] >= 'a' && s[i + n] <= 'z') ||
	    (s[i + n] >= 'A' && s[i + n] <= 'Z') || (n == 0 && (s[i] == '+' || s[i] == '-')); n++)
		;
	if ((b = malloc(n + 1)) == NULL)
		return NULL;
	b[n] = 0;
	while (n-- > 0)
		b[n] = (char) s[i + n];
	return b;
}
#define WCSTO(type, name, with) \
type name(const wchar_t *s, wchar_t **e, int base) \
{ \
	size_t skipped; \
	char *end, *b = narrow(s, &skipped); \
	type r; \
	int saved; \
\
	if (b == NULL) { \
		if (e != NULL) \
			*e = (wchar_t *) s; \
		return 0; \
	} \
	r = with(b, &end, base); \
	if (e != NULL) \
		*e = (wchar_t *) (end == b ? s : s + skipped + (end - b)); \
	saved = errno; \
	free(b); \
	errno = saved; \
	return r; \
}
WCSTO(long long, wcstoll, __strtoll)
WCSTO(unsigned long long, wcstoull, __strtoull)
long long wcstoimax(const wchar_t *s, wchar_t **e, int b) { return wcstoll(s, e, b); }
unsigned long long wcstoumax(const wchar_t *s, wchar_t **e, int b) { return wcstoull(s, e, b); }
#endif

#ifdef PART_mbsnrtowcs
#include <wchar.h>
size_t mbsnrtowcs(wchar_t *to, const char **from, size_t bytes, size_t len, mbstate_t *ps)
{
	static mbstate_t own;
	mbstate_t copy;
	const char *s = *from;
	size_t n = 0, r;
	wchar_t c;

	if (ps == NULL)
		ps = &own;
	/* Counting changes neither the state nor the pointer. */
	if (to == NULL) {
		copy = *ps;
		ps = &copy;
	}
	while (bytes > 0 && (to == NULL || n < len)) {
		r = mbrtowc(&c, s, bytes, ps);
		if (r == (size_t) -1) {
			if (to != NULL)
				*from = s;
			return r;
		}
		if (r == (size_t) -2) {
			s += bytes;
			break;
		}
		if (to != NULL)
			to[n] = c;
		if (r == 0) {
			if (to != NULL)
				*from = NULL;
			return n;
		}
		n++;
		s += r;
		bytes -= r;
	}
	if (to != NULL)
		*from = s;
	return n;
}
#endif

#ifdef PART_loadavg
/* The 32-bit calls fail on a 64-bit kernel: see tools/depot-pstat.sh. */
#define _PSTAT64
#include <sys/param.h>
#include <sys/pstat.h>
int getloadavg(double *avg, int n)
{
	struct pst_dynamic d;

	if (pstat_getdynamic(&d, sizeof(d), 1, 0) != 1)
		return -1;
	if (n > 3)
		n = 3;
	if (n > 0)
		avg[0] = d.psd_avg_1_min;
	if (n > 1)
		avg[1] = d.psd_avg_5_min;
	if (n > 2)
		avg[2] = d.psd_avg_15_min;
	return n;
}
#endif

#ifdef PART_ifindex
/* Interfaces have no numbers that a program could use here. */
unsigned int if_nametoindex(const char *name)
{
	(void) name;
	errno = ENXIO;
	return 0;
}
char *if_indextoname(unsigned int index, char *name)
{
	(void) index;
	(void) name;
	errno = ENXIO;
	return NULL;
}
#endif

#ifdef PART_fma
#include <math.h>
/* The product of two doubles is exact in the long double of HP (113 bits). The
 * sum is rounded to odd there: what is lost shows in the last bit, and the
 * rounding to double is then the only one. */
double fma(double a, double b, double c)
{
	union {
		long double d;
		unsigned int w[4];
	} s;
	long double p, t, e;

	if (!(fabs(a) <= DBL_MAX && fabs(b) <= DBL_MAX && fabs(c) <= DBL_MAX) || a == 0 || b == 0 || c == 0)
		return a * b + c;
	p = (long double) a * b;
	s.d = p + c;
	if (s.d == 0)
		return (double) s.d;
	t = s.d - p;
	e = (p - (s.d - t)) + (c - t);
	if (e != 0 && !(s.w[3] & 1)) {
		/* One step towards e, in the direction of the size of the number. */
		if ((e > 0) == (s.d > 0))
			s.w[3]++;
		else if (s.w[3]-- == 0 && s.w[2]-- == 0 && s.w[1]-- == 0)
			s.w[0]--;
	}
	return (double) s.d;
}
#endif

#ifdef PART_fmemopen
/* For reading only, from a file without a name that holds a copy: there is no
 * way to give stdio other functions here. Anything else is refused. */
FILE *fmemopen(void *buf, size_t size, const char *mode)
{
	FILE *f;
	int saved;

	if (buf == NULL || mode[0] != 'r' || strchr(mode, '+') != NULL) {
		errno = EINVAL;
		return NULL;
	}
	if ((f = tmpfile()) == NULL)
		return NULL;
	if (fwrite(buf, 1, size, f) != size || fflush(f) != 0 || fseek(f, 0L, SEEK_SET) != 0) {
		saved = errno;
		fclose(f);
		errno = saved;
		return NULL;
	}
	return f;
}
#endif

#ifdef PART_strtof
float strtof(const char *s, char **e) { return (float) strtod(s, e); }
#endif

#ifdef PART_copy
char *stpcpy(char *d, const char *s)
{
	while ((*d = *s++) != '\0')
		d++;
	return d;
}
char *stpncpy(char *d, const char *s, size_t n)
{
	char *end;

	while (n > 0 && *s != '\0') {
		*d++ = *s++;
		n--;
	}
	end = d;
	while (n-- > 0)
		*d++ = '\0';
	return end;
}
void *mempcpy(void *d, const void *s, size_t n) { return (char *) memcpy(d, s, n) + n; }
#endif

#ifdef PART_strn
size_t strnlen(const char *s, size_t n)
{
	size_t i = 0;

	while (i < n && s[i] != '\0')
		i++;
	return i;
}
char *strndup(const char *s, size_t n)
{
	size_t len = 0;
	char *p;

	while (len < n && s[len] != '\0')
		len++;
	if ((p = malloc(len + 1)) == NULL)
		return NULL;
	memcpy(p, s, len);
	p[len] = '\0';
	return p;
}
#endif

#ifdef PART_strl
size_t strlcpy(char *d, const char *s, size_t size)
{
	size_t len = strlen(s), n;

	if (size > 0) {
		n = len < size ? len : size - 1;
		memcpy(d, s, n);
		d[n] = '\0';
	}
	return len;
}
size_t strlcat(char *d, const char *s, size_t size)
{
	size_t have = 0, len = strlen(s), n;

	while (have < size && d[have] != '\0')
		have++;
	if (have == size)
		return size + len;
	n = len < size - have ? len : size - have - 1;
	memcpy(d + have, s, n);
	d[have + n] = '\0';
	return have + len;
}
#endif

#ifdef PART_search
char *strchrnul(const char *s, int c)
{
	while (*s != '\0' && *s != (char) c)
		s++;
	return (char *) s;
}
void *memrchr(const void *s, int c, size_t n)
{
	const unsigned char *p = (const unsigned char *) s + n;

	while (n-- > 0)
		if (*--p == (unsigned char) c)
			return (void *) p;
	return NULL;
}
void *memmem(const void *h, size_t hl, const void *n, size_t nl)
{
	const unsigned char *p = h, *q;

	if (nl == 0)
		return (void *) h;
	while (hl >= nl && (q = memchr(p, *(const unsigned char *) n, hl - nl + 1)) != NULL) {
		if (memcmp(q, n, nl) == 0)
			return (void *) q;
		hl -= q + 1 - p;
		p = q + 1;
	}
	return NULL;
}
char *strcasestr(const char *h, const char *n)
{
	size_t len = strlen(n);

	for (;; h++) {
		if (strncasecmp(h, n, len) == 0)
			return (char *) h;
		if (*h == '\0')
			return NULL;
	}
}
char *strsep(char **sp, const char *delim)
{
	char *s = *sp, *e;

	if (s == NULL)
		return NULL;
	e = s + strcspn(s, delim);
	if (*e != '\0')
		*e++ = '\0';
	else
		e = NULL;
	*sp = e;
	return s;
}
#endif

#ifdef PART_wcsdup
#include <wchar.h>
wchar_t *wcsdup(const wchar_t *s)
{
	size_t n = (wcslen(s) + 1) * sizeof *s;
	wchar_t *p = malloc(n);

	return p == NULL ? NULL : memcpy(p, s, n);
}
#endif

#ifdef PART_memory
void *reallocarray(void *p, size_t n, size_t size)
{
	if (size != 0 && n > (size_t) -1 / size) {
		errno = ENOMEM;
		return NULL;
	}
	/* This libc answers NULL to a size of 0. */
	return realloc(p, n * size != 0 ? n * size : 1);
}
extern void *memalign(size_t, size_t);
int posix_memalign(void **out, size_t align, size_t size)
{
	void *p;
	int saved = errno;

	if (align < sizeof(void *) || (align & (align - 1)) != 0)
		return EINVAL;
	p = memalign(align, size != 0 ? size : 1);
	errno = saved;
	if (p == NULL)
		return ENOMEM;
	*out = p;
	return 0;
}
void *aligned_alloc(size_t align, size_t size)
{
	return memalign(align, size != 0 ? size : 1);
}
#endif

#ifdef PART_asprintf
int vasprintf(char **out, const char *fmt, va_list ap)
{
	va_list again;
	int n;

	va_copy(again, ap);
	n = hpux_vsnprintf(NULL, 0, fmt, again);
	va_end(again);
	*out = NULL;
	if (n < 0 || (*out = malloc((size_t) n + 1)) == NULL)
		return -1;
	return hpux_vsnprintf(*out, (size_t) n + 1, fmt, ap);
}
int asprintf(char **out, const char *fmt, ...)
{
	va_list ap;
	int n;

	va_start(ap, fmt);
	n = vasprintf(out, fmt, ap);
	va_end(ap);
	return n;
}
int vdprintf(int fd, const char *fmt, va_list ap)
{
	char *s;
	int n = vasprintf(&s, fmt, ap), done = 0;

	while (n >= 0 && done < n) {
		ssize_t w = write(fd, s + done, n - done);

		if (w < 0 && errno == EINTR)
			continue;
		if (w < 0)
			n = -1;
		else
			done += w;
	}
	free(s);
	return n;
}
int dprintf(int fd, const char *fmt, ...)
{
	va_list ap;
	int n;

	va_start(ap, fmt);
	n = vdprintf(fd, fmt, ap);
	va_end(ap);
	return n;
}
#endif

#ifdef PART_getline
ssize_t getdelim(char **line, size_t *size, int delim, FILE *f)
{
	size_t n = 0;
	int c;

	if (line == NULL || size == NULL) {
		errno = EINVAL;
		return -1;
	}
	for (;;) {
		if (*line == NULL || n + 2 > *size) {
			size_t want = *line == NULL || *size < 60 ? 120 : *size * 2;
			char *p = realloc(*line, want);

			if (p == NULL)
				return -1;
			*line = p;
			*size = want;
		}
		if ((c = getc(f)) == EOF)
			break;
		(*line)[n++] = (char) c;
		if (c == delim)
			break;
	}
	(*line)[n] = '\0';
	/* What was read before an error is not a line. */
	return n == 0 || (c == EOF && ferror(f)) ? -1 : (ssize_t) n;
}
ssize_t getline(char **line, size_t *size, FILE *f) { return getdelim(line, size, '\n', f); }
#endif

#ifdef PART_setenv
extern char **environ;
int unsetenv(const char *name)
{
	size_t n = strlen(name);
	char **from, **to;

	if (n == 0 || strchr(name, '=') != NULL) {
		errno = EINVAL;
		return -1;
	}
	for (from = to = environ; from != NULL && *from != NULL; from++)
		if (strncmp(*from, name, n) != 0 || (*from)[n] != '=')
			*to++ = *from;
	if (to != NULL)
		*to = NULL;
	return 0;
}
int setenv(const char *name, const char *value, int overwrite)
{
	size_t n = strlen(name);
	char *s;

	if (n == 0 || strchr(name, '=') != NULL) {
		errno = EINVAL;
		return -1;
	}
	if (!overwrite && getenv(name) != NULL)
		return 0;
	/* putenv() keeps the string, so it is not freed. */
	if ((s = malloc(n + strlen(value) + 2)) == NULL)
		return -1;
	memcpy(s, name, n);
	s[n] = '=';
	strcpy(s + n + 1, value);
	return putenv(s) == 0 ? 0 : -1;
}
#endif

#ifdef PART_mkdtemp
#include <sys/stat.h>
#include <sys/time.h>
static int mktemp_any(char *path, int suffix, int dir)
{
	static const char set[] = "abcdefghijklmnopqrstuvwxyz0123456789";
	static unsigned long long seed;
	size_t len = strlen(path);
	char *x;
	int try, i, r;

	if (suffix < 0 || len < (size_t) suffix + 6 || memcmp(x = path + len - suffix - 6, "XXXXXX", 6) != 0) {
		errno = EINVAL;
		return -1;
	}
	for (try = 0; try < 1000; try++) {
		struct timeval tv;
		unsigned long long v;

		gettimeofday(&tv, NULL);
		seed = seed * 6364136223846793005ULL + 1442695040888963407ULL;
		v = seed ^ ((unsigned long long) tv.tv_usec << 20) ^ tv.tv_sec ^ ((unsigned long long) getpid() << 40);
		v ^= v >> 29;
		for (i = 0; i < 6; i++, v /= 36)
			x[i] = set[v % 36];
		/* The name can be guessed; O_EXCL and mkdir() make it safe. */
		r = dir ? mkdir(path, 0700) : open(path, O_RDWR | O_CREAT | O_EXCL, 0600);
		if (r >= 0 || errno != EEXIST)
			return r;
	}
	return -1;
}
char *mkdtemp(char *path) { return mktemp_any(path, 0, 1) < 0 ? NULL : path; }
int mkstemps(char *path, int suffix) { return mktemp_any(path, suffix, 0); }
#endif

#ifdef PART_timegm
time_t timegm(struct tm *tm)
{
	static const int before[] = { 0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334 };
	long long y = tm->tm_year + 1900LL + tm->tm_mon / 12, days, t;
	int m = tm->tm_mon % 12;
	time_t r;
	struct tm *g;

	if (m < 0) {
		m += 12;
		y--;
	}
	/* The leap days before this month, counted from the year 0. */
	days = y * 365 + before[m] + tm->tm_mday - 1;
	if (m < 2)
		y--;
	days += y / 4 - y / 100 + y / 400 - 719527;
	t = ((days * 24 + tm->tm_hour) * 60 + tm->tm_min) * 60 + tm->tm_sec;
	r = (time_t) t;
	if (r != t || (g = gmtime(&r)) == NULL) {
		errno = ERANGE;
		return (time_t) -1;
	}
	*tm = *g;
	return r;
}
#endif

#ifdef PART_strsignal
char *strsignal(int sig)
{
	static const struct { int sig; const char *text; } t[] = {
		{ SIGHUP, "Hangup" }, { SIGINT, "Interrupt" }, { SIGQUIT, "Quit" },
		{ SIGILL, "Illegal instruction" }, { SIGTRAP, "Trace/breakpoint trap" },
		{ SIGABRT, "Aborted" }, { SIGFPE, "Floating point exception" },
		{ SIGKILL, "Killed" }, { SIGBUS, "Bus error" },
		{ SIGSEGV, "Segmentation fault" }, { SIGSYS, "Bad system call" },
		{ SIGPIPE, "Broken pipe" }, { SIGALRM, "Alarm clock" },
		{ SIGTERM, "Terminated" }, { SIGUSR1, "User defined signal 1" },
		{ SIGUSR2, "User defined signal 2" }, { SIGCHLD, "Child exited" },
		{ SIGPWR, "Power failure" }, { SIGWINCH, "Window changed" },
		{ SIGURG, "Urgent I/O condition" }, { SIGIO, "I/O possible" },
		{ SIGSTOP, "Stopped (signal)" }, { SIGTSTP, "Stopped" },
		{ SIGCONT, "Continued" }, { SIGTTIN, "Stopped (tty input)" },
		{ SIGTTOU, "Stopped (tty output)" }, { SIGVTALRM, "Virtual timer expired" },
		{ SIGPROF, "Profiling timer expired" },
	};
	static char buf[40];
	size_t i;

	for (i = 0; i < sizeof t / sizeof t[0]; i++)
		if (t[i].sig == sig)
			return (char *) t[i].text;
	sprintf(buf, "Unknown signal %d", sig);
	return buf;
}
#endif

#ifdef PART_err
int hpux_vfprintf(FILE *, const char *, va_list);
extern char **__argv_value;	/* crt0 sets it */
static const char *myname;
const char *getprogname(void)
{
	const char *p = __argv_value != NULL ? __argv_value[0] : NULL, *s;

	if (myname != NULL)
		return myname;
	if (p == NULL)
		return "?";
	return (s = strrchr(p, '/')) != NULL ? s + 1 : p;
}
void setprogname(const char *name)
{
	const char *s = strrchr(name, '/');

	myname = s != NULL ? s + 1 : name;
}
static void say(const char *who, int code, const char *fmt, va_list ap)
{
	fprintf(stderr, "%s: ", who);
	if (fmt != NULL)
		hpux_vfprintf(stderr, fmt, ap);
	if (code != 0)
		fprintf(stderr, "%s%s", fmt != NULL ? ": " : "", strerror(code));
	putc('\n', stderr);
}
void vwarn(const char *fmt, va_list ap) { say(getprogname(), errno, fmt, ap); }
void vwarnx(const char *fmt, va_list ap) { say(getprogname(), 0, fmt, ap); }
void verr(int status, const char *fmt, va_list ap) { say(getprogname(), errno, fmt, ap); exit(status); }
void verrx(int status, const char *fmt, va_list ap) { say(getprogname(), 0, fmt, ap); exit(status); }
void warn(const char *fmt, ...) { va_list ap; va_start(ap, fmt); vwarn(fmt, ap); va_end(ap); }
void warnx(const char *fmt, ...) { va_list ap; va_start(ap, fmt); vwarnx(fmt, ap); va_end(ap); }
void err(int status, const char *fmt, ...) { va_list ap; va_start(ap, fmt); verr(status, fmt, ap); }
void errx(int status, const char *fmt, ...) { va_list ap; va_start(ap, fmt); verrx(status, fmt, ap); }
#endif

/* On its own: a program with gnulib's error() would have it twice. */
#ifdef PART_error
int hpux_vfprintf(FILE *, const char *, va_list);
extern char **__argv_value;
void error(int status, int code, const char *fmt, ...)
{
	va_list ap;

	fflush(stdout);
	fprintf(stderr, "%s: ", __argv_value != NULL ? __argv_value[0] : "?");
	va_start(ap, fmt);
	hpux_vfprintf(stderr, fmt, ap);
	va_end(ap);
	if (code != 0)
		fprintf(stderr, ": %s", strerror(code));
	fputc('\n', stderr);
	if (status != 0)
		exit(status);
}
#endif

#ifdef PART_ids
int seteuid(uid_t u) { return setresuid(-1, u, -1); }
int setegid(gid_t g) { return setresgid(-1, g, -1); }
#endif

#ifdef PART_daemon
int daemon(int nochdir, int noclose)
{
	int fd;

	switch (fork()) {
	case -1:
		return -1;
	case 0:
		break;
	default:
		_exit(0);
	}
	if (setsid() == -1)
		return -1;
	if (!nochdir)
		(void) chdir("/");
	if (!noclose && (fd = open("/dev/null", O_RDWR)) != -1) {
		dup2(fd, 0);
		dup2(fd, 1);
		dup2(fd, 2);
		if (fd > 2)
			close(fd);
	}
	return 0;
}
#endif

#ifdef PART_pty
#include <stropts.h>
#include <sys/ioctl.h>
#include <sys/termios.h>
#include <termios.h>
void cfmakeraw(struct termios *t)
{
	t->c_iflag &= ~(IGNBRK | BRKINT | PARMRK | ISTRIP | INLCR | IGNCR | ICRNL | IXON);
	t->c_oflag &= ~OPOST;
	t->c_lflag &= ~(ECHO | ECHONL | ICANON | ISIG | IEXTEN);
	t->c_cflag &= ~(CSIZE | PARENB);
	t->c_cflag |= CS8;
	t->c_cc[VMIN] = 1;
	t->c_cc[VTIME] = 0;
}
int posix_openpt(int flags)
{
	return open("/dev/ptmx", flags);
}
int openpty(int *master, int *slave, char *name, const struct termios *tio, const struct winsize *ws)
{
	int m, s = -1, saved;
	char *n;
	struct termios t;

	if ((m = open("/dev/ptmx", O_RDWR | O_NOCTTY)) < 0)
		return -1;
	if (grantpt(m) < 0 || unlockpt(m) < 0 || (n = ptsname(m)) == NULL ||
	    (s = open(n, O_RDWR | O_NOCTTY)) < 0)
		goto bad;
	/* Without these two it is a pipe: no line editing, no signals, no size. */
	if (ioctl(s, I_PUSH, "ptem") < 0 || ioctl(s, I_PUSH, "ldterm") < 0)
		goto bad;
	if (tio != NULL)
		t = *tio;
	else {
		/* A new one has no settings at all here. */
		if (tcgetattr(s, &t) < 0)
			goto bad;
		t.c_iflag = BRKINT | ICRNL | IXON;
		t.c_oflag = OPOST | ONLCR;
		t.c_cflag = CS8 | CREAD | HUPCL;
		t.c_lflag = ISIG | ICANON | ECHO | ECHOE | ECHOK | IEXTEN;
		t.c_cc[VINTR] = 3;
		t.c_cc[VQUIT] = 28;
		t.c_cc[VERASE] = 127;
		t.c_cc[VKILL] = 21;
		t.c_cc[VEOF] = 4;
		t.c_cc[VSUSP] = 26;
		t.c_cc[VSTART] = 17;
		t.c_cc[VSTOP] = 19;
	}
	/* 300 baud otherwise, and full-screen programs pace themselves by it. */
	if (cfgetospeed(&t) <= B300) {
		cfsetispeed(&t, B38400);
		cfsetospeed(&t, B38400);
	}
	if (tcsetattr(s, TCSANOW, &t) < 0 || (ws != NULL && ioctl(s, TIOCSWINSZ, ws) < 0))
		goto bad;
	if (name != NULL)
		strcpy(name, n);
	*master = m;
	*slave = s;
	return 0;
bad:
	saved = errno;
	if (s >= 0)
		close(s);
	close(m);
	errno = saved;
	return -1;
}
int login_tty(int fd)
{
	/* The first terminal a session leader opens becomes its own. */
	char *n = ttyname(fd);
	int s;

	setsid();
	if (n == NULL || (s = open(n, O_RDWR)) < 0)
		return -1;
	dup2(s, 0);
	dup2(s, 1);
	dup2(s, 2);
	if (s > 2)
		close(s);
	if (fd > 2)
		close(fd);
	return 0;
}
pid_t forkpty(int *master, char *name, const struct termios *tio, const struct winsize *ws)
{
	int m, s;
	pid_t pid;

	if (openpty(&m, &s, name, tio, ws) < 0)
		return -1;
	switch (pid = fork()) {
	case -1:
		close(m);
		close(s);
		return -1;
	case 0:
		close(m);
		if (login_tty(s) < 0)
			_exit(127);
		return 0;
	}
	close(s);
	*master = m;
	return pid;
}
#endif

#ifdef PART_math
#include <math.h>
/* Exact for whole numbers up to 23!; through lgamma() otherwise. */
double tgamma(double x)
{
	double r = 1;
	int i;

	if (x == floor(x) && x <= 0)
		return x == 0 ? 1 / x : (x - x) / (x - x);
	if (x == floor(x) && x <= 171) {
		for (i = 2; i < (int) x; i++)
			r *= i;
		return r;
	}
	r = exp(lgamma(x));
	return x < 0 && fmod(floor(x), 2) != 0 ? -r : r;
}
#endif

#ifdef PART_random
#include <sys/socket.h>
#include <sys/un.h>
/*
 * Random bytes. The kernel has no /dev/urandom unless KRNG11i is installed;
 * prngd (recipes/prngd) answers on a socket. It counts what it gives and
 * gives nothing when the count is at zero, so a program asks once, for a key,
 * and arc4random() makes the rest of it with ChaCha20 (RFC 8439). There is no
 * weaker source to fall back to: without one of the two these fail.
 */
int getentropy(void *buf, size_t n)
{
	struct sockaddr_un a;
	unsigned char *p = buf, q[2], got;
	int fd, tries = 0;
	ssize_t r;

	if (n > 256) {
		errno = EIO;
		return -1;
	}
	if ((fd = open("/dev/urandom", O_RDONLY)) >= 0) {
		while (n > 0 && ((r = read(fd, p, n)) > 0 || (r < 0 && errno == EINTR)))
			if (r > 0) {
				p += r;
				n -= r;
			}
		close(fd);
		if (n == 0)
			return 0;
	}
	if ((fd = socket(AF_UNIX, SOCK_STREAM, 0)) < 0)
		return -1;
	memset(&a, 0, sizeof a);
	a.sun_family = AF_UNIX;
	strcpy(a.sun_path, "/var/run/egd-pool");
	if (connect(fd, (struct sockaddr *) &a, sizeof a) < 0)
		goto bad;
	while (n > 0) {
		/* Command 1: up to so many bytes, now; a count comes first. */
		q[0] = 1;
		q[1] = n < 255 ? n : 255;
		if (write(fd, q, 2) != 2 || read(fd, &got, 1) != 1)
			goto bad;
		if (got > q[1])
			goto bad;
		if (got == 0) {
			if (++tries > 30)
				goto bad;
			sleep(1);
		}
		while (got > 0) {
			if ((r = read(fd, p, got)) <= 0) {
				if (r < 0 && errno == EINTR)
					continue;
				goto bad;
			}
			p += r;
			n -= r;
			got -= r;
		}
	}
	close(fd);
	return 0;
bad:
	close(fd);
	errno = EIO;
	return -1;
}

#define ROT(v, n)	((v) << (n) | (v) >> (32 - (n)))
#define QUARTER(a, b, c, d) \
	(a += b, d = ROT(d ^ a, 16), c += d, b = ROT(b ^ c, 12), \
	 a += b, d = ROT(d ^ a, 8), c += d, b = ROT(b ^ c, 7))
void hpuxlibc_chacha20(unsigned int out[16], const unsigned int in[16])
{
	unsigned int x[16];
	int i;

	memcpy(x, in, sizeof x);
	for (i = 0; i < 10; i++) {
		QUARTER(x[0], x[4], x[8], x[12]);
		QUARTER(x[1], x[5], x[9], x[13]);
		QUARTER(x[2], x[6], x[10], x[14]);
		QUARTER(x[3], x[7], x[11], x[15]);
		QUARTER(x[0], x[5], x[10], x[15]);
		QUARTER(x[1], x[6], x[11], x[12]);
		QUARTER(x[2], x[7], x[8], x[13]);
		QUARTER(x[3], x[4], x[9], x[14]);
	}
	for (i = 0; i < 16; i++)
		out[i] = x[i] + in[i];
}

static unsigned int state[16];
static unsigned char pool[1024];
static size_t left;
static pid_t owner;
static void refill(void)
{
	unsigned int block[16];
	size_t i;

	if (owner != getpid()) {
		/* The first call, or a child: it must not go on as its parent does. */
		state[0] = 0x61707865;
		state[1] = 0x3320646e;
		state[2] = 0x79622d32;
		state[3] = 0x6b206574;
		if (getentropy(state + 4, 32) < 0) {
			static const char no[] = "no random bytes: neither /dev/urandom nor prngd answers\n";

			write(2, no, sizeof no - 1);
			abort();
		}
		owner = getpid();
	}
	state[12] = 0;
	for (i = 0; i < sizeof pool; i += 64) {
		hpuxlibc_chacha20(block, state);
		memcpy(pool + i, block, 64);
		state[12]++;
	}
	/* The key for the next time, and what was given out is not in here. */
	memcpy(state + 4, pool, 32);
	memset(pool, 0, 32);
	memset(block, 0, sizeof block);
	left = sizeof pool - 32;
}
void arc4random_buf(void *buf, size_t n)
{
	unsigned char *p = buf;

	while (n > 0) {
		size_t k;

		if (left == 0 || owner != getpid())
			refill();
		k = n < left ? n : left;
		memcpy(p, pool + sizeof pool - left, k);
		memset(pool + sizeof pool - left, 0, k);
		left -= k;
		p += k;
		n -= k;
	}
}
unsigned int arc4random(void)
{
	unsigned int v;

	arc4random_buf(&v, sizeof v);
	return v;
}
unsigned int arc4random_uniform(unsigned int max)
{
	unsigned int v, low;

	if (max < 2)
		return 0;
	/* The lowest 2**32 % max values would come too often. */
	low = -max % max;
	while ((v = arc4random()) < low)
		;
	return v % max;
}
#endif

#ifdef PART_pselect
#include <signal.h>
#include <sys/time.h>
#include <time.h>
/*
 * The mask cannot be changed and the wait begun in one step here. A signal in
 * between runs its handler, and select() would then wait for nothing. So with
 * a mask a wait is one second at most and ends as if a signal had come, which
 * is what a caller of pselect() with a mask looks for anyway.
 */
int pselect(int n, fd_set *r, fd_set *w, fd_set *e, const struct timespec *ts, const sigset_t *mask)
{
	struct timeval tv, *tp = NULL;
	sigset_t old;
	int rc, saved, cut = 0;

	if (ts != NULL) {
		tv.tv_sec = ts->tv_sec;
		tv.tv_usec = (ts->tv_nsec + 999) / 1000;
		if (tv.tv_usec >= 1000000) {
			tv.tv_sec++;
			tv.tv_usec -= 1000000;
		}
		tp = &tv;
	}
	if (mask == NULL)
		return select(n, r, w, e, tp);
	if (tp == NULL || tv.tv_sec > 1 || (tv.tv_sec == 1 && tv.tv_usec > 0)) {
		tv.tv_sec = 1;
		tv.tv_usec = 0;
		tp = &tv;
		cut = 1;
	}
	if (sigprocmask(SIG_SETMASK, mask, &old) < 0)
		return -1;
	rc = select(n, r, w, e, tp);
	saved = errno;
	sigprocmask(SIG_SETMASK, &old, NULL);
	errno = saved;
	if (rc == 0 && cut) {
		errno = EINTR;
		return -1;
	}
	return rc;
}
#endif

#ifdef PART_realpath
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <sys/param.h>
#undef realpath
/* realpath() that takes memory for its answer when it is given none, as POSIX
 * has had it since 2008. The one of this libc says EINVAL. */
char *hpuxlibc_realpath(const char *path, char *to)
{
	char b[MAXPATHLEN + 1];

	if (to != NULL)
		return realpath(path, to);
	if (path == NULL) {
		errno = EINVAL;
		return NULL;
	}
	return realpath(path, b) != NULL ? strdup(b) : NULL;
}
#endif

#ifdef PART_strtod
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#undef strtod
/* strtod() that also knows inf, infinity, nan, nan(...) and 0x1.8p+3, as C99
 * has it. The one of this libc takes none of them. */
static int hexval(int c)
{
	static const char d[] = "0123456789abcdef";
	const char *p;

	if (c >= 'A' && c <= 'F')
		c += 'a' - 'A';
	p = c != 0 ? strchr(d, c) : NULL;
	return p != NULL ? p - d : -1;
}
/* v times 2 to the power e. Not ldexp(), which would need libm. Two steps are
 * enough for what is not 0 or infinity, and only the last one can round. */
static double scaled(double v, int e)
{
	while (e != 0) {
		int n = e > 1000 ? 1000 : e < -1000 ? -1000 : e, i;
		double p = 1;

		for (i = 0; i < (n < 0 ? -n : n); i++)
			p *= n < 0 ? 0.5 : 2.0;
		v *= p;
		e -= n;
	}
	return v;
}
double hpuxlibc_strtod(const char *s, char **end)
{
	const char *p = s;
	int neg = 0;
	double v;

	while (*p == ' ' || (*p >= '\t' && *p <= '\r'))
		p++;
	if (*p == '+' || *p == '-')
		neg = *p++ == '-';
	if (strncasecmp(p, "inf", 3) == 0) {
		v = __builtin_inf();
		p += strncasecmp(p, "infinity", 8) == 0 ? 8 : 3;
	} else if (strncasecmp(p, "nan", 3) == 0) {
		v = __builtin_nan("");
		p += 3;
		if (*p == '(') {
			const char *q = p + 1;

			while (*q == '_' || (*q >= '0' && *q <= '9') ||
			    (*q >= 'A' && *q <= 'Z') || (*q >= 'a' && *q <= 'z'))
				q++;
			if (*q == ')')
				p = q + 1;
		}
	} else if (p[0] == '0' && (p[1] == 'x' || p[1] == 'X') &&
	    (hexval(p[2]) >= 0 || (p[2] == '.' && hexval(p[3]) >= 0))) {
		unsigned long long m = 0;
		int e = 0, dot = 0, sticky = 0, h;

		for (p += 2; (h = hexval(*p)) >= 0 || (*p == '.' && !dot); p++) {
			if (*p == '.') {
				dot = 1;
				continue;
			}
			if (m >> 59 == 0)
				m = m << 4 | h;
			else {
				e += 4;
				sticky |= h != 0;
			}
			if (dot)
				e -= 4;
		}
		if (*p == 'p' || *p == 'P') {
			const char *q = p + 1;

			if (*q == '+' || *q == '-')
				q++;
			if (*q >= '0' && *q <= '9') {
				long x = strtol(p + 1, (char **)&p, 10);

				e += x > 9999 ? 9999 : x < -9999 ? -9999 : x;
			}
		}
		v = scaled((double)(m | sticky), e);
	} else
		return strtod(s, end);
	if (end != NULL)
		*end = (char *)p;
	return neg ? -v : v;
}
#endif

#ifdef PART_clock
#include <time.h>
#include <sys/time.h>
/* clock_gettime() with the clock that is never set back: gethrtime() of HP,
 * in nanoseconds from some moment in the past. */
int hpuxlibc_clock_gettime(clockid_t id, struct timespec *ts)
{
	hrtime_t t;

	if ((int)id != 6)
		return clock_gettime(id, ts);
	t = gethrtime();
	ts->tv_sec = t / 1000000000;
	ts->tv_nsec = t % 1000000000;
	return 0;
}
#endif

#ifdef PART_usleep
#include <sys/time.h>

/*
 * usleep() of HP-UX 11.11 runs on the timer of alarm() and ualarm(): an alarm
 * that is due during the pause never comes. It also refuses 1,000,000 or more.
 */
int hpuxlibc_usleep(unsigned int);
int hpuxlibc_usleep(unsigned int us)
{
	struct timeval t;

	t.tv_sec = us / 1000000;
	t.tv_usec = us % 1000000;
	return select(0, NULL, NULL, NULL, &t);
}
#endif

#ifdef PART_spawn
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/types.h>
#include <sys/wait.h>
#include "spawn.h"
/* posix_spawn() by fork() and exec. The child tells what went wrong before the
 * new program through a pipe that a good exec closes. Of the attributes only
 * the process group, the signals and the mask are known: no scheduling. */
extern char **environ;

int posix_spawn_file_actions_init(posix_spawn_file_actions_t *a)
{
	a->n = 0;
	a->v = NULL;
	return 0;
}

int posix_spawn_file_actions_destroy(posix_spawn_file_actions_t *a)
{
	int i;

	for (i = 0; i < a->n; i++)
		free(a->v[i].path);
	free(a->v);
	a->n = 0;
	a->v = NULL;
	return 0;
}

static int add(posix_spawn_file_actions_t *a, int what, int fd, int fd2, const char *path, int flags, mode_t mode)
{
	struct hpuxlibc_action *v;
	char *p = NULL;

	if (fd < 0 || fd2 < 0)
		return EBADF;
	if (path != NULL) {
		if ((p = malloc(strlen(path) + 1)) == NULL)
			return ENOMEM;
		strcpy(p, path);
	}
	if ((v = realloc(a->v, (a->n + 1) * sizeof *v)) == NULL) {
		free(p);
		return ENOMEM;
	}
	a->v = v;
	v += a->n++;
	v->what = what;
	v->fd = fd;
	v->fd2 = fd2;
	v->path = p;
	v->flags = flags;
	v->mode = mode;
	return 0;
}

int posix_spawn_file_actions_addclose(posix_spawn_file_actions_t *a, int fd)
{
	return add(a, 1, fd, 0, NULL, 0, 0);
}

int posix_spawn_file_actions_adddup2(posix_spawn_file_actions_t *a, int fd, int fd2)
{
	return add(a, 2, fd, fd2, NULL, 0, 0);
}

int posix_spawn_file_actions_addopen(posix_spawn_file_actions_t *a, int fd, const char *path, int flags, mode_t mode)
{
	return add(a, 3, fd, 0, path, flags, mode);
}

int posix_spawnattr_init(posix_spawnattr_t *a)
{
	memset(a, 0, sizeof *a);
	sigemptyset(&a->def);
	sigemptyset(&a->mask);
	return 0;
}

int posix_spawnattr_destroy(posix_spawnattr_t *a)
{
	(void)a;
	return 0;
}

int posix_spawnattr_setflags(posix_spawnattr_t *a, short flags)
{
	if (flags & ~(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_RESETIDS))
		return EINVAL;
	a->flags = flags;
	return 0;
}

int posix_spawnattr_setpgroup(posix_spawnattr_t *a, pid_t pgroup)
{
	a->pgroup = pgroup;
	return 0;
}

int posix_spawnattr_setsigdefault(posix_spawnattr_t *a, const sigset_t *set)
{
	a->def = *set;
	return 0;
}

int posix_spawnattr_setsigmask(posix_spawnattr_t *a, const sigset_t *set)
{
	a->mask = *set;
	return 0;
}

/* In the child: 0, or what went wrong. The pipe moves out of the way. */
static int prepare(const posix_spawn_file_actions_t *fa, const posix_spawnattr_t *at, int *tell)
{
	int i, fd;

	if (at != NULL) {
		if ((at->flags & POSIX_SPAWN_SETPGROUP) && setpgid(0, at->pgroup) < 0)
			return errno;
		if ((at->flags & POSIX_SPAWN_RESETIDS) && (setgid(getgid()) < 0 || setuid(getuid()) < 0))
			return errno;
		if (at->flags & POSIX_SPAWN_SETSIGDEF)
			for (i = 1; i < NSIG; i++)
				if (sigismember(&at->def, i) == 1)
					signal(i, SIG_DFL);
		if (at->flags & POSIX_SPAWN_SETSIGMASK)
			sigprocmask(SIG_SETMASK, &at->mask, NULL);
	}
	for (i = 0; fa != NULL && i < fa->n; i++) {
		const struct hpuxlibc_action *v = &fa->v[i];
		int to = v->what == 2 ? v->fd2 : v->fd;

		if (to == *tell) {
			if ((fd = fcntl(*tell, F_DUPFD, to + 1)) < 0)
				return errno;
			fcntl(fd, F_SETFD, FD_CLOEXEC);
			close(*tell);
			*tell = fd;
		}
		if (v->what == 1) {
			close(v->fd);
		} else if (v->what == 2) {
			/* The same number twice: it only has to stay open. */
			if (v->fd == v->fd2 ? fcntl(v->fd, F_SETFD, 0) < 0 : dup2(v->fd, v->fd2) < 0)
				return errno;
		} else {
			if ((fd = open(v->path, v->flags, v->mode)) < 0)
				return errno;
			if (fd != v->fd) {
				if (dup2(fd, v->fd) < 0)
					return errno;
				close(fd);
			}
		}
	}
	return 0;
}

static int spawn(pid_t *pid, const char *file, const posix_spawn_file_actions_t *fa, const posix_spawnattr_t *at,
    char *const argv[], char *const envp[], int search)
{
	int p[2], e = 0, tell;
	ssize_t got;
	pid_t child;

	if (pipe(p) < 0)
		return errno;
	fcntl(p[0], F_SETFD, FD_CLOEXEC);
	fcntl(p[1], F_SETFD, FD_CLOEXEC);
	if ((child = fork()) < 0) {
		e = errno;
		close(p[0]);
		close(p[1]);
		return e;
	}
	if (child == 0) {
		close(p[0]);
		tell = p[1];
		if ((e = prepare(fa, at, &tell)) == 0) {
			if (search) {
				if (envp != NULL)
					environ = (char **)envp;
				execvp(file, argv);
			} else {
				execve(file, argv, envp != NULL ? envp : environ);
			}
			e = errno;
		}
		write(tell, &e, sizeof e);
		_exit(127);
	}
	close(p[1]);
	while ((got = read(p[0], &e, sizeof e)) < 0 && errno == EINTR)
		;
	close(p[0]);
	if (got == (ssize_t)sizeof e) {
		while (waitpid(child, NULL, 0) < 0 && errno == EINTR)
			;
		return e;
	}
	if (pid != NULL)
		*pid = child;
	return 0;
}

int posix_spawn(pid_t *pid, const char *path, const posix_spawn_file_actions_t *fa, const posix_spawnattr_t *at,
    char *const argv[], char *const envp[])
{
	return spawn(pid, path, fa, at, argv, envp, 0);
}

int posix_spawnp(pid_t *pid, const char *file, const posix_spawn_file_actions_t *fa, const posix_spawnattr_t *at,
    char *const argv[], char *const envp[])
{
	return spawn(pid, file, fa, at, argv, envp, 1);
}
#endif
