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
#include <limits.h>
#include <math.h>
#include <sys/socket.h>
#include <net/if.h>
#include <paths.h>
#include <pty.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/cdefs.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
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
		clock_gettime(CLOCK_MONOTONIC, &t1);
		OK(usleep(1200000) == 0);
		clock_gettime(CLOCK_MONOTONIC, &t2);
		ns = (t2.tv_sec - t1.tv_sec) * 1000000000LL + t2.tv_nsec - t1.tv_nsec;
		OK(ns >= 1190000000 && ns < 6000000000LL);
		came = 0;
		signal(SIGALRM, on_usr1);
		ualarm(100000, 0);
		errno = 0;
		OK(usleep(900000) == -1 && errno == EINTR && came == SIGALRM);
		signal(SIGALRM, SIG_DFL);
		came = 0;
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
	{
		char b[40];

		uintmax_t u = 0;

		OK(snprintf(b, sizeof(b), "%" PRIiMAX, (intmax_t) -5000000000LL) == 11 && strcmp(b, "-5000000000") == 0);
		OK(snprintf(b, sizeof(b), "%" PRIdPTR " %" PRIXPTR, (intptr_t) -5, (uintptr_t) 0xabcdef12) == 11 && strcmp(b, "-5 ABCDEF12") == 0);
		OK(sscanf("5000000000", "%" SCNuMAX, &u) == 1 && u == 5000000000ULL);
		OK(snprintf(b, sizeof(b), "%" PRIXMAX, (uintmax_t) 0xfedcba9876543210ULL) == 16 && strcmp(b, "FEDCBA9876543210") == 0);
	}
	{
		static const wchar_t w1[] = L"  -5000000000,", w2[] = L"0xfedcba9876543210z", w3[] = L" x";
		wchar_t *e;
		char b[20];
		FILE *f;
		int m, st = 0;
		pid_t p;

		OK(wcstoll(w1, &e, 10) == -5000000000LL && e == w1 + 13);
		OK(wcstoull(w2, &e, 0) == 0xfedcba9876543210ULL && e == w2 + 18);
		OK(wcstoull(w3, &e, 10) == 0 && e == w3);
		errno = 0;
		OK(wcstoll(L"99999999999999999999", NULL, 10) == LLONG_MAX && errno == ERANGE);
		OK((f = fmemopen("ab\ncd", 5, "r")) != NULL);
		OK(f != NULL && fgets(b, sizeof(b), f) != NULL && strcmp(b, "ab\n") == 0 &&
		    fgets(b, sizeof(b), f) != NULL && strcmp(b, "cd") == 0 && fgets(b, sizeof(b), f) == NULL && feof(f));
		if (f != NULL)
			fclose(f);
		errno = 0;
		OK(fmemopen(b, sizeof(b), "w") == NULL && errno == EINVAL);
		OK((m = posix_openpt(O_RDWR | O_NOCTTY)) >= 0 && ptsname(m) != NULL);
		close(m);
		fflush(stdout);
		if ((p = fork()) == 0) {
			printf("this must not come out");
			_Exit(7);
		}
		OK(waitpid(p, &st, 0) == p && WIFEXITED(st) && WEXITSTATUS(st) == 7);
	}
	{
		static const double t[][4] = {
			{ 0x1.0000000000001p+0, 0x1.0000000000001p+0, 0x1.0000000000000p-53, 0x1.0000000000003p+0 },
			{ 0x1.0000000400000p+0, 0x1.0000020000000p+0, -0x1.0000002000000p-53, 0x1.0000020400000p+0 },
			{ 0x1.fffffffffffffp-1, 0x1.fffffffffffffp-1, 0x1.0000000000000p-106, 0x1.ffffffffffffep-1 },
			{ 0x1.0000000000000p+0, 0x1.0000000000001p+0, 0x1.0000000000000p-53, 0x1.0000000000002p+0 },
			{ 0x1.0000000000001p+0, 0x1.0000000000000p+0, 0x1.0000000000001p-53, 0x1.0000000000002p+0 },
			{ 0x1.0000000000001p+0, 0x1.0000000000000p+0, 0x1.fffffffffffffp-54, 0x1.0000000000001p+0 },
			{ 0x1.0000000000000p-540, 0x1.0000000000000p-540, 0x0.0000000000001p-1022, 0x0.0000000000001p-1022 },
			{ 0x1.8000000000000p-539, 0x1.0000000000000p-535, -0x0.0000000000001p-1022, 0x0.0p+0 },
			{ 0x1.e42d130773b76p+1023, 0x1.0000000000000p+1, -0x1.e42d130773b76p+1023, 0x1.e42d130773b76p+1023 },
			{ 0x1.999999999999ap-4, 0x1.4000000000000p+3, -0x1.0000000000000p+0, 0x1.0000000000000p-54 },
			{ 0x1.0000000000001p+0, 0x1.0000000000000p-53, 0x1.0000000000000p+0, 0x1.0000000000001p+0 },
			{ 0x1.0000000000000p-60, 0x1.0000000000000p-60, 0x1.0000000000001p+0, 0x1.0000000000001p+0 },
			{ -0x1.0000000000000p-60, 0x1.0000000000000p-60, 0x1.0000000000001p+0, 0x1.0000000000001p+0 },
			{ -0x1.3b2edb26ef735p-3, -0x1.5d39057aa5670p-2, -0x1.470c85e78c1a4p-4, -0x1.c047edba9bb19p-6 },
			{ 0x1.ad4d168b87174p+2, -0x1.8b6c3be0f8b0cp-1, 0x1.31d117b2ccabep-52, -0x1.4b8db95c6a7f6p+2 },
			{ -0x1.8c396de938545p-2, -0x1.7000feba80858p+2, -0x1.5eb280fbbe3afp-1, 0x1.8a3ad7c3058e5p+0 },
			{ 0x1.7ad18c673d612p+0, 0x1.644da6a445da2p-3, 0x1.f71f74cc60030p-2, 0x1.7f5f4e1da0c53p-1 },
			{ 0x1.48138e01eca82p+0, -0x1.555b828d0a02ap-1, 0x1.60058761340e7p-3, -0x1.5d75f0926b9ddp-1 },
			{ -0x1.2b2c9bf31fb04p+1, -0x1.2a928f67da34ap+1, 0x1.335aada7f5fa4p-50, 0x1.5ced34913c9c6p+2 },
			{ -0x1.3054555c75010p+3, 0x1.6303496333b3ap-2, 0x1.4c2259c890b1dp+1, -0x1.679a0346803aap-1 },
			{ -0x1.ce7652fc4041ep-3, -0x1.02e094c785eb0p-1, -0x1.fdb3831863647p-5, 0x1.a99e64c6f7518p-5 },
			{ -0x1.94c88739f781cp-3, 0x1.3265c798841cep+2, -0x1.9789571a1e596p-2, -0x1.581ea5f35dfbfp+0 },
			{ -0x1.20619ee13b4a7p+2, 0x1.70d08adaedba7p-4, 0x1.4aaac7d158b90p-3, -0x1.f443b86edce39p-3 },
			{ 0x1.e5bf2983887f4p+1, 0x1.1e8848ec70984p+1, -0x1.5142c591a7bd0p+2, 0x1.9cd6c5777c5afp+1 },
			{ -0x1.d142ad88d5130p+2, 0x1.2056951fa258bp-2, 0x1.111bab8e86ad3p+1, 0x1.62ef877848c63p-4 },
			{ -0x1.59225194861e7p-1, 0x1.44f9f5f8eb906p+3, 0x1.6d4bd2709aab8p-2, -0x1.9f4bb017b8719p+2 },
			{ -0x1.70b1ffa3b0adap+2, -0x1.5b5cedee61304p+0, -0x1.3f5a1b799c493p-2, 0x1.e0517a6f40a96p+2 },
			{ -0x1.69436c13a23e4p+0, 0x1.929ede9833ce7p-4, 0x1.28b3814cfc310p-1, 0x1.c35bfe3d45f1dp-2 },
			{ -0x1.aca39a1051fd1p+2, -0x1.46ebee68a380cp-2, -0x1.59d3508f6d07cp-52, 0x1.11b1afc7416c8p+1 },
			{ -0x1.7aa946a4c84c8p+0, -0x1.643c6f1711adep+2, -0x1.4541f13fa1152p-2, 0x1.fa98ab2740154p+2 },
			{ 0x1.eb156894ff82ep+2, -0x1.239c5d4fe8d28p-3, -0x1.9ad4ac8977a64p-3, -0x1.4b0d3a87c42fdp+0 },
			{ 0x1.4ca674b6c7d46p+3, 0x1.d565bb3055f44p-4, -0x1.350fa9f5fe314p-2, 0x1.c7694fc04f445p-1 },
			{ -0x1.355011a65175cp+0, -0x1.1ef6a7636a604p+2, 0x1.60bada8d7e6e2p+3, 0x1.070bcb80c6ec7p+4 },
			{ -0x1.2fc2956ea8a36p+1, 0x1.d78b73b43f32cp-1, -0x1.f3a70bb0135b1p+1, -0x1.85b4a4100abfdp+2 },
			{ -0x1.f2af6901022e1p+1, 0x1.f5de888d101d1p+0, -0x1.0ba613f7edba8p-4, -0x1.ecfffb9de0ad6p+2 },
			{ 0x1.412cf7d095100p+2, 0x1.2802b10c5d64cp+1, 0x1.1eb13c624985ep+1, 0x1.bb0bae1b48fbbp+3 },
			{ -0x1.21300f690d68fp+2, -0x1.5041c34f4444ap-2, -0x1.988dc9ca15875p-3, 0x1.48c7a4d5af455p+0 },
			{ 0x1.d3e520fd4565bp-3, -0x1.4905e7cb21e09p+2, -0x1.00aa8c71af48dp+0, -0x1.16ac56da61c51p+1 },
			{ 0x1.fbb49ba1e8e6fp-3, -0x1.23c3081166c20p-1, -0x1.481f3ae22dde4p+1, -0x1.5a34439e0bdc1p+1 },
			{ -0x1.52fa0f9bfe328p+1, -0x1.066dd25514b38p-3, -0x1.5ffb645f36356p-2, -0x1.1f835ac859063p-8 }
		};
		size_t k, wrong = 0;

		for (k = 0; k < sizeof(t) / sizeof(t[0]); k++)
			if (fma(t[k][0], t[k][1], t[k][2]) != t[k][3])
				wrong++;
		OK(wrong == 0);
		{
			static const double c[3] = { NAN, INFINITY, -INFINITY };

			OK(isnan(c[0]) && isinf(c[1]) && c[1] > 0 && isinf(c[2]) && c[2] < 0);
		}
		OK(isinf(fma(1e308, 1e308, -1e308)) && isnan(fma(HUGE_VAL, 0.0, 1.0)) && fma(0.0, 5.0, -2.0) == -2.0);
	}
	{
		double l[4];
		char b[IF_NAMESIZE];
		const char *p;
		wchar_t w[8], *e;
		mbstate_t st;

		l[0] = l[1] = l[2] = -1;
		l[3] = 77;
		OK(getloadavg(l, 4) == 3 && l[0] >= 0 && l[0] < 1000 && l[1] >= 0 && l[2] >= 0 && l[2] < 1000 && l[3] == 77);
		{
			char *m = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);

			OK(m != (char *) MAP_FAILED && m[0] == 0 && (m[4095] = 1) == 1 && munmap(m, 4096) == 0);
		}
		OK(if_nametoindex("lan0") == 0 && errno == ENXIO && if_indextoname(1, b) == NULL);
		OK(wcstoimax(L"-7x", &e, 10) == -7 && *e == L'x' && wcstoumax(L"777", NULL, 8) == 0777);
		memset(&st, 0, sizeof(st));
		p = "abcdef";
		OK(mbsnrtowcs(NULL, &p, 4, 0, &st) == 4 && *p == 'a');
		OK(mbsnrtowcs(w, &p, 4, 8, &st) == 4 && *p == 'e' && w[0] == L'a' && w[3] == L'd');
		OK(mbsnrtowcs(w, &p, 9, 8, &st) == 2 && p == NULL && w[1] == L'f' && w[2] == 0);
	}
	{
		char b[1100], *r = realpath("/usr/../usr/include/.", NULL);

		OK(r != NULL && strcmp(r, "/usr/include") == 0);
		OK(realpath("/usr/include/..", b) == b && strcmp(b, "/usr") == 0);
		errno = 0;
		OK(realpath("/usr/no-such-dir/x", NULL) == NULL && errno == ENOENT);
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

	/* The headers of HP say 14 for both. */
	OK(NAME_MAX == 255 && NAME_MAX == pathconf("/usr", _PC_NAME_MAX));
	OK(FILENAME_MAX > PATH_MAX);

	if (bad == 0)
		printf("hpuxlibc-test: ok, %d checks\n", n);
	return bad != 0;
}
