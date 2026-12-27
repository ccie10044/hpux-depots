/*
 * The test of hpuxlibc.c. The answers are those of a libc that has the
 * functions: the same file passes on Linux with
 *   cc -D_GNU_SOURCE -DSYSTEM -o t hpuxlibc-test.c -lutil -lm
 */
#include <ctype.h>
#include <err.h>
#include <errno.h>
#include <error.h>
#include <fcntl.h>
#include <getopt.h>
#include <inttypes.h>
#include <math.h>
#include <paths.h>
#include <pty.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/cdefs.h>
#include <sys/ioctl.h>
#include <sys/random.h>
#include <sys/select.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#include <wchar.h>

static int n, bad;
static void ok(int good, const char *what)
{
	n++;
	if (!good) {
		printf("hpuxlibc-test: FAILED: %s\n", what);
		bad++;
	}
}
#define OK(e) ok((e) != 0, #e)
#define STR(a, b) ok(strcmp((a), (b)) == 0, #a)

/* What a child writes to standard error, and how it ends. */
static char said[300];
static int child(void (*f)(void))
{
	int p[2], st, got;
	size_t have = 0;
	pid_t pid;

	fflush(stdout);
	if (pipe(p) < 0)
		return -1;
	if ((pid = fork()) == 0) {
		dup2(p[1], 2);
		close(p[0]);
		close(p[1]);
		f();
		_exit(99);
	}
	close(p[1]);
	while ((got = read(p[0], said + have, sizeof said - 1 - have)) > 0)
		have += got;
	said[have] = '\0';
	close(p[0]);
	waitpid(pid, &st, 0);
	return WIFEXITED(st) ? WEXITSTATUS(st) : -1;
}
static int came;
static void on_usr1(int sig) { came = sig; }
static void f_err(void) { errno = ENOENT; err(3, "file %s, %zu", "x", (size_t) 7); }
static void f_errx(void) { errx(4, "no %d", 5); }
static void f_error(void) { error(6, 0, "plain"); }

/* How many of the upper 127 characters are something else as a signed char. */
static int ctype_differs(void)
{
	int i, d = 0;
	volatile signed char c;

	for (i = 128; i < 255; i++) {
		c = (signed char)i;
		d += !isalnum(i) != !isalnum(c) || !isalpha(i) != !isalpha(c) || !iscntrl(i) != !iscntrl(c);
		d += !isdigit(i) != !isdigit(c) || !isgraph(i) != !isgraph(c) || !islower(i) != !islower(c);
		d += !isprint(i) != !isprint(c) || !ispunct(i) != !ispunct(c) || !isspace(i) != !isspace(c);
		d += !isupper(i) != !isupper(c) || !isxdigit(i) != !isxdigit(c) || !isblank(i) != !isblank(c);
		d += toupper(i) != toupper(c) || tolower(i) != tolower(c);
	}
	return d;
}

/* posix_spawn(): what the shell says, how it ends, and what cannot start. */
static void spawned(void)
{
	extern char **environ;
	char *av[] = { "sh", "-c", "read a; echo \"$a $X\"; exit 7", NULL };
	char *ev[] = { "X=set", "PATH=/usr/bin:/bin", NULL };
	posix_spawn_file_actions_t fa;
	posix_spawnattr_t at;
	char b[40];
	int p[2], st = 0, got;
	pid_t pid = 0;

	OK(pipe(p) == 0);
	OK(posix_spawn_file_actions_init(&fa) == 0);
	OK(posix_spawn_file_actions_addclose(&fa, p[0]) == 0);
	OK(posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0) == 0);
	OK(posix_spawn_file_actions_adddup2(&fa, p[1], 1) == 0);
	OK(posix_spawn_file_actions_addclose(&fa, p[1]) == 0);
	OK(posix_spawnattr_init(&at) == 0 && posix_spawnattr_setflags(&at, POSIX_SPAWN_SETPGROUP) == 0 &&
	    posix_spawnattr_setpgroup(&at, 0) == 0);
	OK(posix_spawn(&pid, "/bin/sh", &fa, &at, av, ev) == 0 && pid > 0);
	OK(getpgid(pid) == pid);
	close(p[1]);
	got = read(p[0], b, sizeof b - 1);
	b[got > 0 ? got : 0] = '\0';
	STR(b, " set\n");
	OK(waitpid(pid, &st, 0) == pid && WIFEXITED(st) && WEXITSTATUS(st) == 7);
	close(p[0]);
	OK(posix_spawn_file_actions_destroy(&fa) == 0 && posix_spawnattr_destroy(&at) == 0);
	OK(posix_spawn(&pid, "/nonexistent/program", NULL, NULL, av, ev) == ENOENT);
	OK(waitpid(-1, &st, WNOHANG) == -1 && errno == ECHILD);
	OK(posix_spawn_file_actions_init(&fa) == 0 && posix_spawn_file_actions_adddup2(&fa, 77, 1) == 0);
	OK(posix_spawnp(&pid, "sh", &fa, NULL, av, environ) == EBADF);
	OK(posix_spawn_file_actions_destroy(&fa) == 0);
	av[2] = "exit 3";
	OK(posix_spawnp(&pid, "sh", NULL, NULL, av, environ) == 0 && waitpid(pid, &st, 0) == pid && WEXITSTATUS(st) == 3);
}

int main(int argc, char **argv)
{
	char b[40], *p, *q, *line = NULL;
	size_t size = 0;
	struct tm tm;
	void *m;
	FILE *f;
	int fd, ma, sl, st;
	wchar_t *w;
	pid_t pid;
	struct winsize ws, ws2;
	struct termios t;

	/* A shell starts a job in the background with SIGINT ignored. */
	signal(SIGINT, SIG_DFL);
	OK(ctype_differs() == 0);
	spawned();
	{
		struct timespec t1, t2;
		long long ns;

		OK(clock_gettime(CLOCK_MONOTONIC, &t1) == 0 && t1.tv_nsec >= 0 && t1.tv_nsec < 1000000000);
		usleep(200000);
		OK(clock_gettime(CLOCK_MONOTONIC, &t2) == 0);
		ns = (t2.tv_sec - t1.tv_sec) * 1000000000LL + t2.tv_nsec - t1.tv_nsec;
		OK(ns >= 190000000 && ns < 5000000000LL);
		OK(clock_gettime(CLOCK_REALTIME, &t1) == 0 && t1.tv_sec - time(NULL) <= 1 && time(NULL) - t1.tv_sec <= 1);
	}
	OK((p = alloca(20)) != NULL && strcpy(p, "alloca") == p);
	OK(!isdigit(EOF) && !isspace(EOF) && toupper(EOF) == EOF);
	OK(isdigit('7') && isspace('\t') && !isalpha('7') && toupper('a') == 'A' && tolower('Z') == 'z');
	OK(strtoll("-9223372036854775807", &p, 10) == -9223372036854775807LL && *p == '\0');
	OK(strtoull("0xffffffffffffffff", NULL, 0) == 18446744073709551615ULL);
	OK(strtoimax("4294967296 x", &p, 10) == 4294967296LL && *p == ' ');
	OK(strtoumax("777", NULL, 8) == 511);
	OK(atoll("5000000000") == 5000000000LL);
	OK(strtof("1.5e2z", &p) == 150.0f && *p == 'z');

	OK(stpcpy(b, "abc") == b + 3);
	memset(b, 'x', sizeof b);
	OK(stpncpy(b, "ab", 5) == b + 2 && b[4] == '\0' && b[5] == 'x');
	OK(stpncpy(b, "abcdef", 3) == b + 3 && b[3] == '\0');
	OK(mempcpy(b, "hello", 6) == b + 6);
	OK(strnlen("hello", 3) == 3 && strnlen("hi", 10) == 2);
	STR(strndup("hello", 4), "hell");
	STR(strndup("hi", 40), "hi");
	OK(strlcpy(b, "abcdef", 4) == 6 && strcmp(b, "abc") == 0);
	OK(strlcat(b, "defg", 6) == 7 && strcmp(b, "abcde") == 0);
	OK(strlcat(b, "zz", 3) == 5 && strcmp(b, "abcde") == 0);
	OK(*strchrnul("a:b", ':') == ':' && *strchrnul("ab", ':') == '\0');
	p = "a/b/c";
	OK(memrchr(p, '/', 5) == p + 3 && memrchr(p, '/', 3) == p + 1 && memrchr(p, 'z', 5) == NULL);
	OK(memmem("aaab", 4, "aab", 3) != NULL && memmem("aaa", 3, "aab", 3) == NULL && memmem("a", 1, "", 0) != NULL);
	STR(strcasestr("The Quick", "qui"), "Quick");
	OK(strcasestr("abc", "d") == NULL && strcasestr("", "") != NULL);
	strcpy(b, "a,,b");
	q = b;
	STR(strsep(&q, ","), "a");
	STR(strsep(&q, ","), "");
	STR(strsep(&q, ","), "b");
	OK(q == NULL && strsep(&q, ",") == NULL);
	w = wcsdup(L"wide");
	OK(w != NULL && wcslen(w) == 4 && w[3] == L'e');

	OK(reallocarray(NULL, (size_t) -1, 4) == NULL && errno == ENOMEM);
	OK((m = reallocarray(NULL, 10, 10)) != NULL);
	OK(posix_memalign(&m, 64, 100) == 0 && (unsigned long) m % 64 == 0);
	OK(posix_memalign(&m, 3, 100) == EINVAL);
	{
		char *e;

		OK(strtod("-inf ", &e) < -1e308 && *e == ' ');
		OK(strtod("Infinity", &e) > 1e308 && *e == '\0');
		OK(strtod(" nan(0x1)x", &e) != strtod("nan", NULL) && *e == 'x');
		OK(strtod("0x1.5p+5", &e) == 42.0 && *e == '\0');
		OK(strtod("-0x.8", &e) == -0.5 && *e == '\0');
		OK(strtod("0xg", &e) == 0.0 && *e == 'x');
		OK(strtod("0x1fffffffffffff.8p0", NULL) == 9007199254740992.0);
		OK(strtod("12.5e1z", &e) == 125.0 && *e == 'z');
		OK(atof("+inf") > 1e308 && atof("1e3") == 1000.0);
	}
	OK((m = aligned_alloc(128, 256)) != NULL && (unsigned long) m % 128 == 0);

	OK(asprintf(&p, "%s-%zu-%lld", "x", (size_t) 5, 5000000000LL) == 14);
	STR(p, "x-5-5000000000");

	strcpy(b, "/tmp/hpuxlibc.XXXXXX");
	OK(mkdtemp(b) == b && stat(b, &(struct stat) { 0 }) == 0 && rmdir(b) == 0);
	strcpy(b, "/tmp/hpuxlibc.XXXXXX.txt");
	OK((fd = mkstemps(b, 4)) >= 0 && strcmp(b + 20, ".txt") == 0);
	OK(dprintf(fd, "one %d\ntwo", 1) == 9 && lseek(fd, 0, SEEK_SET) == 0);
	f = fdopen(fd, "r");
	OK(getline(&line, &size, f) == 6 && strcmp(line, "one 1\n") == 0);
	OK(getline(&line, &size, f) == 3 && strcmp(line, "two") == 0);
	OK(getline(&line, &size, f) == -1);
	fclose(f);
	OK((f = fopen(b, "w+")) != NULL);
	for (st = 0; st < 5000; st++)
		putc('a' + st % 26, f);
	fprintf(f, ";rest");
	rewind(f);
	OK(getdelim(&line, &size, ';', f) == 5001 && line[4999] == 'a' + 4999 % 26 && line[5000] == ';' && line[5001] == '\0');
	fclose(f);
	OK(unlink(b) == 0);

	OK(setenv("HPUXLIBC", "one", 1) == 0 && setenv("HPUXLIBC", "two", 0) == 0);
	STR(getenv("HPUXLIBC"), "one");
	OK(setenv("HPUXLIBC", "", 1) == 0 && *getenv("HPUXLIBC") == '\0');
	OK(unsetenv("HPUXLIBC") == 0 && getenv("HPUXLIBC") == NULL && getenv("PATH") != NULL);
	OK(setenv("a=b", "c", 1) == -1 && errno == EINVAL);

	memset(&tm, 0, sizeof tm);
	tm.tm_year = 70;
	tm.tm_mday = 1;
	OK(timegm(&tm) == 0);
	tm.tm_year = 126; tm.tm_mon = 11; tm.tm_mday = 27; tm.tm_hour = 18; tm.tm_min = 30; tm.tm_sec = 5;
	OK(timegm(&tm) == 1798396205 && tm.tm_wday == 0 && tm.tm_yday == 360);
	tm.tm_year = 100; tm.tm_mon = 1; tm.tm_mday = 30; tm.tm_hour = tm.tm_min = tm.tm_sec = 0;
	OK(timegm(&tm) == 951868800 && tm.tm_mon == 2 && tm.tm_mday == 1);
	tm.tm_year = 69; tm.tm_mon = 11; tm.tm_mday = 31;
	OK(timegm(&tm) == -86400);

	STR(strsignal(SIGINT), "Interrupt");
	STR(strsignal(SIGTERM), "Terminated");
	STR(strsignal(SIGSEGV), "Segmentation fault");

	p = strrchr(argv[0], '/') != NULL ? strrchr(argv[0], '/') + 1 : argv[0];
#ifndef SYSTEM
	STR(getprogname(), p);
#endif
	OK(child(f_err) == 3);
	OK(strncmp(said, p, strlen(p)) == 0 && strcmp(said + strlen(p), ": file x, 7: No such file or directory\n") == 0);
	OK(child(f_errx) == 4 && strcmp(said + strlen(p), ": no 5\n") == 0);
	OK(child(f_error) == 6 && strncmp(said, argv[0], strlen(argv[0])) == 0 && strcmp(said + strlen(argv[0]), ": plain\n") == 0);

	OK(tgamma(5) == 24 && tgamma(1) == 1 && fabs(tgamma(0.5) - 1.7724538509055160) < 1e-14);
	OK(fabs(tgamma(-0.5) + 3.5449077018110320) < 1e-14 && fabs(tgamma(-1.5) - 2.3632718012073547) < 1e-14);

	{
		unsigned char r1[32], r2[32];
		int i, seen = 0, p2[2];
		unsigned int v, u1, u2;

		memset(r1, 0, 32);
		OK(getentropy(r1, 32) == 0);
		for (i = 0; i < 32; i++)
			seen += r1[i] != 0;
		OK(seen > 16);
		OK(getentropy(r1, 257) == -1 && errno == EIO);
		arc4random_buf(r1, 32);
		arc4random_buf(r2, 32);
		OK(memcmp(r1, r2, 32) != 0);
		for (i = seen = 0; i < 20000; i++) {
			v = arc4random_uniform(6);
			seen += v == 5;
			if (v > 5)
				seen = -100000;
		}
		/* 3333 are expected, and 53 is one standard deviation. */
		OK(seen > 3000 && seen < 3670);
		/* A child must not make the bytes its parent makes. */
		fflush(stdout);
		OK(pipe(p2) == 0);
		if ((pid = fork()) == 0) {
			v = arc4random();
			write(p2[1], &v, sizeof v);
			_exit(0);
		}
		u2 = arc4random();
		OK(read(p2[0], &u1, sizeof u1) == sizeof u1 && u1 != u2);
		waitpid(pid, &st, 0);
	}
#ifndef SYSTEM
	{
		/* RFC 8439, 2.3.2 */
		extern void hpuxlibc_chacha20(unsigned int *, const unsigned int *);
		static const unsigned int in[16] = {
			0x61707865, 0x3320646e, 0x79622d32, 0x6b206574,
			0x03020100, 0x07060504, 0x0b0a0908, 0x0f0e0d0c,
			0x13121110, 0x17161514, 0x1b1a1918, 0x1f1e1d1c,
			0x00000001, 0x09000000, 0x4a000000, 0x00000000 };
		static const unsigned int want[16] = {
			0xe4e7f110, 0x15593bd1, 0x1fdd0f50, 0xc47120a3,
			0xc7f4d1c7, 0x0368c033, 0x9aaa2204, 0x4e6cd4c3,
			0x466482d2, 0x09aa9f07, 0x05d7c214, 0xa2028bd9,
			0xd19c12b5, 0xb94e16de, 0xe883d0cb, 0x4e3c50a2 };
		unsigned int out[16];

		hpuxlibc_chacha20(out, in);
		OK(memcmp(out, want, sizeof want) == 0);
	}
#endif

	OK(seteuid(geteuid()) == 0 && setegid(getegid()) == 0);
	STR(_PATH_DEVNULL, "/dev/null");

	{
		struct timespec ts = { 0, 1000 };
		struct sigaction sa;
		sigset_t none, usr1;

		OK(pselect(0, NULL, NULL, NULL, &ts, NULL) == 0);
		memset(&sa, 0, sizeof sa);
		sa.sa_handler = on_usr1;
		sigaction(SIGUSR1, &sa, NULL);
		sigemptyset(&none);
		sigemptyset(&usr1);
		sigaddset(&usr1, SIGUSR1);
		sigprocmask(SIG_BLOCK, &usr1, NULL);
		OK(pselect(0, NULL, NULL, NULL, &ts, &none) == 0);
		kill(getpid(), SIGUSR1);
		OK(came == 0);
		errno = 0;
		OK(pselect(0, NULL, NULL, NULL, NULL, &none) == -1 && errno == EINTR && came == SIGUSR1);
		sigprocmask(SIG_BLOCK, NULL, &none);
		OK(sigismember(&none, SIGUSR1) == 1);
	}

	ws.ws_row = 24;
	ws.ws_col = 80;
	ws.ws_xpixel = ws.ws_ypixel = 0;
	OK(openpty(&ma, &sl, b, NULL, &ws) == 0);
	OK(isatty(sl) && ioctl(sl, TIOCGWINSZ, &ws2) == 0 && ws2.ws_row == 24 && ws2.ws_col == 80);
	OK(tcgetattr(sl, &t) == 0 && (t.c_lflag & ICANON) && cfgetospeed(&t) == B38400);
	cfmakeraw(&t);
	OK(!(t.c_lflag & (ICANON | ECHO)) && t.c_cc[VMIN] == 1);
	close(sl);
	close(ma);
	/* The child has the terminal as its own: /dev/tty opens, and C-c ends it. */
	fflush(stdout);
	pid = forkpty(&ma, NULL, NULL, &ws);
	if (pid == 0) {
		fd = open("/dev/tty", O_RDWR);
		if (fd < 0 || write(fd, "R", 1) != 1)
			_exit(1);
		sleep(20);
		_exit(2);
	}
	OK(pid > 0 && read(ma, b, 1) == 1 && b[0] == 'R');
	OK(write(ma, "\003", 1) == 1);
	OK(waitpid(pid, &st, 0) == pid && WIFSIGNALED(st) && WTERMSIG(st) == SIGINT);

	if (bad == 0)
		printf("hpuxlibc-test: ok, %d checks\n", n);
	return bad != 0;
}
