/*
 * recipes/datamash/probe.c: what GNU datamash takes from the HP-UX 11.11
 * libc and libm, asked for before its configure runs. The recipe compiles
 * this with the flags of the build (-include hpuxc99.h and the rest).
 *
 * Without -DFN: one program with three modes.
 *   probe           one line for each assumption; the recipe has the answers
 *   probe largest   the length of the largest long double in two formats.
 *                   datamash asks for it at every -R and --format
 *                   (src/text-options.c, finalize_numeric_output_buffer:
 *                   n = snprintf (&c, 1, numeric_output_format, LDBL_MAX)).
 *                   In a run of its own because an old printf may write past
 *                   a buffer of its own at 4937 characters.
 *   probe notes     lines for the job log that nothing is decided by
 *
 * With -DFN=floorl -DX=-2.5L -DWANT=-3.0L: is there a floorl() in <math.h>
 * and libm, and is its answer right? The test is the one gnulib's configure
 * makes (a pointer to the function, so that GCC cannot put its own answer
 * in). -DOWN declares the function here, for one that is in libm and not in
 * <math.h>. -DMODFL instead of -DFN is the same for modfl(). Exit status 0:
 * right, 3: wrong.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <float.h>
#include <math.h>

#if defined FN || defined MODFL

#define STR2(x) #x
#define STR(x) STR2(x)

#ifdef MODFL
# ifdef OWN
extern long double modfl(long double, long double *);
# endif
#else
# ifdef OWN
extern long double FN(long double);
# endif
#endif

static int
off(long double got, long double want)
{
	long double d = got - want;

	if (d < 0)
		d = -d;
	return !(d < 1e-18L);
}

int
main(void)
{
#ifdef MODFL
	long double (*volatile f)(long double, long double *) = modfl;
	volatile long double x = -2.5L;
	long double ip = 99, fp;

	fp = f(x, &ip);
	printf("modfl(-2.5) = %.14Lg and %.14Lg\n", fp, ip);
	return off(fp, -0.5L) || off(ip, -2.0L) ? 3 : 0;
#else
	long double (*volatile f)(long double) = FN;
	volatile long double x = X;
	long double r = f(x);

	printf("%s(%.14Lg) = %.14Lg\n", STR(FN), x, r);
	return off(r, WANT) ? 3 : 0;
#endif
}

#else	/* the probe itself */

#include <sys/types.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <locale.h>
#include <unistd.h>

static char buf[20000];

static int
cmp(const void *a, const void *b)
{
	long double x = *(const long double *)a, y = *(const long double *)b;

	return (x > y) - (x < y);
}

static int
largest(void)
{
	volatile long double big = LDBL_MAX;
	char c;
	int n;

	n = snprintf(&c, 1, "%.14Lg", big);
	printf("length of the largest long double, %%.14Lg: %d\n", n);
	fflush(stdout);
	n = snprintf(&c, 1, "%.3Lf", big);
	printf("length of the largest long double, %%.3Lf: %d\n", n);
	return 0;
}

static int
notes(void)
{
	volatile long double zero = 0, one = 1, big = LDBL_MAX;

	snprintf(buf, sizeof buf, "%.14Lg %.14Lg %.3Lf", zero / zero,
	    -(zero / zero), zero / zero);
	printf("note: nan prints as %s\n", buf);
	snprintf(buf, sizeof buf, "%.14Lg %.14Lg", one / zero, -one / zero);
	printf("note: infinity prints as %s\n", buf);
	printf("note: 2^64 with %%.0Lf (18446744073709551616): %.0Lf\n",
	    one * 18446744073709551616.0L);
	printf("note: 10^30 with %%.0Lf: %.0Lf\n", one * 1e30L);
	printf("note: 1/3 with %%.36Lg: %.36Lg\n", one / 3);
	snprintf(buf, sizeof buf, "%.3Lf", big);
	printf("note: the largest long double with %%.3Lf begins %.40s\n", buf);
	fflush(stdout);
	/* tests/datamash-output-format.pl has a format of this width. */
	snprintf(buf, sizeof buf, "%04000.0Lf", one);
	printf("note: %%04000.0Lf of 1: %d characters, the last one %c\n",
	    (int)strlen(buf), buf[strlen(buf) - 1]);
	return 0;
}

int
main(int argc, char **argv)
{
	volatile long double three = 3, big = 9007199254740992.0L, e20 = 1e20L;
	volatile unsigned long ul = 4000000000UL;
	long double v[5] = { 2.25L, -1.5L, 1e10L, 0, -3 };
	struct in_addr a4;
	struct in6_addr a6;
	struct timeval tv;
	long r1, r2;
	FILE *p;
	int i, rc;

	if (argc > 1)
		return strcmp(argv[1], "largest") == 0 ? largest() : notes();

	printf("long double: %d bytes, %d bits, exponent to %d\n",
	    (int)sizeof(long double), LDBL_MANT_DIG, LDBL_MAX_EXP);
	/* 2^53 + 1 is lost in a double, 10^20 + 1 in 64 bits of mantissa. */
	printf("2^53 + 1: %.0Lf\n", big + 1);
	printf("10^20 + 1 - 10^20: %.14Lg\n", (e20 + 1) - e20);
	printf("2 / 3: %.14Lg\n", 2 / three);
	/* datamash divides by a count of the type size_t. */
	printf("4000000000 from an unsigned long: %.14Lg\n", (long double)ul);
	snprintf(buf, sizeof buf, "%.14Lg %.14Lg %.14Lg %.3Lf %.3Lf",
	    three * 1e100L / 3, -three / 6, three, 3.14159L, -2.5L);
	printf("snprintf: %s\n", buf);
	/* datamash --format '%.2F' becomes "%.2LF"; hpuxc99.c turns the F
	 * into the f this libc knows. */
	snprintf(buf, sizeof buf, "%08.3Lf %.2LF %.3Le", 55.0L, 55.0L, 1500.0L);
	printf("flags, F and e: %s\n", buf);
	qsort(v, 5, sizeof v[0], cmp);
	printf("qsort:");
	for (i = 0; i < 5; i++)
		printf(" %.14Lg", v[i]);
	printf("\n");
	three = 0;
	printf("isnan of a long double: %d %d\n", isnan(three / three) != 0,
	    isnan(big) != 0);

	rc = inet_pton(AF_INET, "192.0.2.33", &a4);
	printf("inet_pton 192.0.2.33: %d %08lX\n", rc,
	    (unsigned long)ntohl(a4.s_addr));
	printf("inet_pton 192.0.2: %d\n", inet_pton(AF_INET, "192.0.2", &a4));
	rc = inet_aton("192.0.2.33", &a4);
	printf("inet_aton 192.0.2.33: %d %08lX\n", rc != 0,
	    (unsigned long)ntohl(a4.s_addr));
	memset(&a6, 0xff, sizeof a6);
	rc = inet_pton(AF_INET6, "2001:db8::1", &a6);
	printf("inet_pton 2001:db8::1: %d ", rc);
	for (i = 0; i < 16; i++)
		printf("%02X", a6.s6_addr[i]);
	printf("\n");

	srandom(7);
	r1 = random();
	srandom(7);
	r2 = random();
	printf("random repeats after srandom: %s\n", r1 == r2 ? "yes" : "no");
	tv.tv_sec = 0;
	rc = gettimeofday(&tv, NULL);
	printf("gettimeofday: %d %s\n", rc,
	    tv.tv_sec > 1000000000L ? "after 2001" : "no time");
	printf("decimal point: [%s]\n", localeconv()->decimal_point);
	fflush(stdout);
	p = popen("exit 3", "r");
	if (p == NULL) {
		printf("popen failed\n");
		return 1;
	}
	rc = pclose(p);
	printf("pclose after exit 3: %d\n", WIFEXITED(rc) ? WEXITSTATUS(rc) : -1);
	printf("access: %d %d\n", access("/usr/bin/sort", X_OK),
	    access("/nowhere/bin/gsort", X_OK));
	return 0;
}

#endif
