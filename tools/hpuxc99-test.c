/*
 * Test for tools/hpuxc99.c and tools/hpuxc99-iconv.c. Compile with -include
 * hpuxc99.h and link with both. Prints one line for each check that fails and exits 1, or
 * prints "hpuxc99-test: ok" and exits 0.
 */
#include <stdarg.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <inttypes.h>
#include <iconv.h>
#include <unistd.h>

static int	failed;

static void
is(const char *what, const char *got, const char *want)
{
	if (strcmp(got, want) != 0) {
		failed = 1;
		puts(what);
		puts(got);
		puts(want);
	}
}

static void
isn(const char *what, int got, int want)
{
	char	g[32], w[32];

	sprintf(g, "%d", got);
	sprintf(w, "%d", want);
	is(what, g, w);
}

static int
via_vsnprintf(char *str, size_t size, const char *fmt, ...)
{
	va_list	ap;
	int	n;

	va_start(ap, fmt);
	n = vsnprintf(str, size, fmt, ap);
	va_end(ap);
	return (n);
}

static int
via_vsprintf(char *str, const char *fmt, ...)
{
	va_list	ap;
	int	n;

	va_start(ap, fmt);
	n = vsprintf(str, fmt, ap);
	va_end(ap);
	return (n);
}

static int
via_vfprintf(FILE *fp, const char *fmt, ...)
{
	va_list	ap;
	int	n;

	va_start(ap, fmt);
	n = vfprintf(fp, fmt, ap);
	va_end(ap);
	return (n);
}

int
main(int argc, char **argv)
{
	/* volatile, so that the compiler cannot work the results out itself */
	volatile size_t		z = 12345;
	volatile ptrdiff_t	t = -12345;
	volatile intmax_t	j = -1234567890123LL;
	volatile uintmax_t	u = 1234567890123ULL;
	volatile int		w = 8, small = 4;
	char			b[1200], big[700], line[200];
	FILE			*fp;
	int			n;

	n = snprintf(b, sizeof b, "%zu|%zd|%td|%jd|%ju|%s", z, z, t, j, u, "end");
	is("z t j then s", b, "12345|12345|-12345|-1234567890123|1234567890123|end");
	isn("z t j then s: length", n, 51);

	/* gzip -l prints with a width taken from the arguments. */
	snprintf(b, sizeof b, "%*jd %-*jd|%0*zu", w, j, w, (intmax_t)42, w, z);
	is("star width", b, "-1234567890123 42      |00012345");

	snprintf(b, sizeof b, "%hhd %hhu %hd %ld %lld %5.2f %F %%z %c%s", 65, 66, 67,
	    -68L, -69LL, 1.5, 2.5, 'x', "y");
	is("hh, F and the ones libc knows", b, "65 66 67 -68 -69  1.50 2.500000 %z xy");

	snprintf(b, sizeof b, "%2$s %1$zu", z, "first");
	is("numbered arguments", b, "first 12345");

	/* C99: the length the output would have had, and a terminated buffer. */
	n = snprintf(b, small, "%s", argc > 5 ? argv[0] : "truncated");
	isn("truncated: length", n, 9);
	is("truncated: buffer", b, "tru");
	isn("measuring: length", snprintf(NULL, 0, "%zu bytes", z), 11);

	n = via_vsnprintf(b, sizeof b, "%jd and %zu", j, z);
	is("vsnprintf", b, "-1234567890123 and 12345");
	isn("vsnprintf: length", n, 24);

	isn("sprintf: length", sprintf(b, "R%zu\n", z), 7);
	is("sprintf", b, "R12345\n");
	via_vsprintf(b, "L%d\n%jd\n", 2, j);
	is("vsprintf", b, "L2\n-1234567890123\n");

	/* A format too long for the buffer on the stack. */
	memset(big, 'a', sizeof big - 1);
	big[sizeof big - 1] = '\0';
	memcpy(big + 600, "%zu", 3);
	n = snprintf(b, sizeof b, big, z);
	isn("long format: length", n, 701);
	is("long format: the number", b + 598, strcat(strcpy(line, "aa12345"), big + 603));

	if ((fp = tmpfile()) == NULL) {
		puts("tmpfile failed");
		return (1);
	}
	fprintf(fp, "%jd %zu\n", j, z);
	via_vfprintf(fp, "%td %s\n", t, "vfprintf");
	rewind(fp);
	fgets(line, sizeof line, fp);
	is("fprintf", line, "-1234567890123 12345\n");
	fgets(line, sizeof line, fp);
	is("vfprintf", line, "-12345 vfprintf\n");
	fclose(fp);

	isn("printf: length", printf("printf: %zu\n", z), 14);

	/* fflush(NULL) of the 11.11 libc drops what was read from a pipe. */
	{
		int	 p[2];
		FILE	*in, *reg;

		if (pipe(p) != 0 || write(p[1], "one\ntwo\nthree\n", 14) != 14 ||
		    close(p[1]) != 0 || (in = fdopen(p[0], "r")) == NULL ||
		    (reg = tmpfile()) == NULL) {
			puts("no pipe or no file");
			return (1);
		}
		fputs("eins\nzwei\ndrei\n", reg);
		rewind(reg);
		fgets(line, sizeof line, in);
		fgets(line, sizeof line, reg);
		isn("fflush(NULL): status", fflush(NULL), 0);
		line[0] = '\0';
		fgets(line, sizeof line, in);
		is("fflush(NULL): the next line of a pipe", line, "two\n");
		fgets(line, sizeof line, reg);
		is("fflush(NULL): the next line of a file", line, "zwei\n");
		fflush(NULL);
		fgets(line, sizeof line, in);
		is("fflush(NULL): the last line of a pipe", line, "three\n");
		isn("fflush(NULL): then the end", fgets(line, sizeof line, in) == NULL, 1);
		fgets(line, sizeof line, reg);
		is("fflush(NULL): the last line of a file", line, "drei\n");
		fclose(in);
		fseek(reg, 0L, SEEK_END);
		fputs("vier\n", reg);
		isn("fflush(NULL): output", fflush(NULL), 0);
		fseek(reg, 0L, SEEK_END);
		isn("fflush(NULL): the file has grown", ftell(reg), 20);
		fclose(reg);
	}

	/* The two reset calls that end a program in the 11.11 libc, then a conversion. */
	{
		iconv_t	 cd = iconv_open("iso88591", "utf8");
		char	 in[] = "\303\251", out[8], *ip = in, *op = out;
		size_t	 il = 2, ol = sizeof out;

		if (cd == (iconv_t)-1)
			puts("iconv: no converter from utf8 to iso88591; not tested");
		else {
			isn("iconv: reset, four null pointers", (int)iconv(cd, NULL, NULL, NULL, NULL), 0);
			isn("iconv: reset, with a buffer", (int)iconv(cd, NULL, NULL, &op, &ol), 0);
			/* The 11.11 libc returns 1 here, not 0: it counts the character. */
			isn("iconv: conversion fails", iconv(cd, (void *)&ip, &il, &op, &ol) == (size_t)-1, 0);
			isn("iconv: bytes out", (int)(op - out), 1);
			isn("iconv: the byte", (unsigned char)out[0], 0xe9);
			iconv_close(cd);
		}
	}

	if (failed)
		return (1);
	puts("hpuxc99-test: ok");
	return (0);
}
