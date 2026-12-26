/*
 * recipes/uctags/probe.c: what Universal Ctags 6.2.1 takes for granted of
 * the compiler, the libc and the libraries of the recipe, asked before the
 * long compile.
 *
 *   probe <directory> <file name in it>
 *
 * It is compiled with the flags of the build, -D_FILE_OFFSET_BITS=64 (which
 * the build gets from config.h) and the forced header, and linked the way
 * ctags is. It prints one line for each assumption; the recipe compares
 * them with the answers it expects and stops at the first that differs. A
 * line that begins with "note" is a value the recipe only prints.
 *
 * The temporary file is made the way main/routines.c makes one: mkstemp()
 * on $TMPDIR/tags.XXXXXX. The program removes it by name.
 */
#include <sys/types.h>
#include <sys/stat.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <iconv.h>
#include <limits.h>
#include <math.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static const char *wanted;

/* main/mio.c:786 and main/options.c:675: the length of the whole output. */
static int
measure(const char *fmt, ...)
{
	va_list	ap;
	char	dummy;
	int	n;

	va_start(ap, fmt);
	n = vsnprintf(&dummy, 1, fmt, ap);
	va_end(ap);
	return (n);
}

/* misc/packcc/src/packcc.c:868: the same with no buffer at all. */
static int
measure0(const char *fmt, ...)
{
	va_list	ap;
	int	n;

	va_start(ap, fmt);
	n = vsnprintf(NULL, 0, fmt, ap);
	va_end(ap);
	return (n);
}

/* main/options.c, parseAllConfigurationFilesOptionsInDirectory(). */
static int
select_one(const struct dirent *d)
{
	return (strcmp(d->d_name, wanted) == 0);
}

static int
by_name(const struct dirent **a, const struct dirent **b)
{
	return (strcmp((*a)->d_name, (*b)->d_name));
}

int
main(int argc, char **argv)
{
	volatile double	 zero = 0.0, one = 1.0;
	struct dirent	**dents;
	struct stat	 st;
	const char	*tmpdir;
	char		 name[1024], buf[64], in[2], out[8];
	char		*ip, *op;
	size_t		 il, ol;
	iconv_t		 cd;
	fpos_t		 pos;
	FILE		*fp;
	int		 fd, n, i;

	if (argc != 3) {
		fprintf(stderr, "usage: probe <directory> <file name>\n");
		return (2);
	}
	wanted = argv[2];

	/* config.h has _FILE_OFFSET_BITS 64; main/entry.c takes stdint.h. */
	printf("off_t=%d uint64_t=%d\n", (int)sizeof(off_t), (int)sizeof(uint64_t));
	printf("note long=%d size_t=%d fpos_t=%d dirent=%d\n", (int)sizeof(long),
	    (int)sizeof(size_t), (int)sizeof(fpos_t), (int)sizeof(struct dirent));
#ifdef PATH_MAX
	/* main/routines.c:429 gives getcwd() a buffer of this size. */
	printf("note PATH_MAX=%d\n", (int)PATH_MAX);
#else
	printf("note PATH_MAX is not defined, main/routines.c:137 takes 256\n");
#endif

	/* The printf of the forced header: C99 results and C99 formats. */
	printf("vsnprintf=%d,%d\n", measure("%s", "abcdef"), measure0("%s-%d", "abc", 42));
	snprintf(buf, sizeof buf, "%zu %jd", (size_t)42, (intmax_t)-7);
	printf("formats=[%s]\n", buf);

	/* libuctagscompat.a, declared in the forced header. */
	printf("strnlen=%d,%d\n", (int)strnlen("abc", 10), (int)strnlen("abcdefgh", 5));

	/* main/routines.c, tempFileFP(); main/mio.c:608; main/entry.c. */
	tmpdir = getenv("TMPDIR");
	if (tmpdir == NULL || strlen(tmpdir) > sizeof name - 20) {
		printf("mkstemp=no TMPDIR\n");
		return (1);
	}
	sprintf(name, "%s/tags.XXXXXX", tmpdir);
	fd = mkstemp(name);
	if (fd == -1) {
		printf("mkstemp=failed (%s)\n", strerror(errno));
		return (1);
	}
	printf("mkstemp=ok\n");
	fp = fdopen(fd, "w+");
	if (fp == NULL) {
		printf("fdopen=failed (%s)\n", strerror(errno));
		remove(name);
		return (1);
	}
	fputs("first line\nsecond line\n", fp);
	fflush(fp);
	n = (fseek(fp, 11, SEEK_SET) == 0 && fgetpos(fp, &pos) == 0 &&
	    fgets(buf, sizeof buf, fp) != NULL && strcmp(buf, "second line\n") == 0 &&
	    fseek(fp, 0, SEEK_END) == 0 && ftell(fp) == 23 &&
	    fsetpos(fp, &pos) == 0 && ftell(fp) == 11);
	printf("fgetpos=%s\n", n ? "ok" : "wrong");
	n = (ftruncate(fileno(fp), (off_t)5) == 0 && fstat(fileno(fp), &st) == 0) ?
	    (int)st.st_size : -1;
	printf("ftruncate=%d\n", n);
	fclose(fp);
	n = (truncate(name, (off_t)2) == 0 && stat(name, &st) == 0) ? (int)st.st_size : -1;
	printf("truncate=%d\n", n);
	if (remove(name) != 0) {
		printf("remove=failed (%s)\n", strerror(errno));
		return (1);
	}

	/* scandir() with a 64-bit off_t: the names have to be where d_name is. */
	n = scandir(argv[1], &dents, select_one, by_name);
	if (n == 1 && strcmp(dents[0]->d_name, wanted) == 0)
		printf("scandir=found\n");
	else
		printf("scandir=%d entries match (%s)\n", n, n < 0 ? strerror(errno) : "names differ");
	for (i = 0; i < n; i++)
		free(dents[i]);
	if (n >= 0)
		free(dents);

	/* dsl/es.c:2588, with a libm that configure may or may not add. */
	printf("isnan=%d,%d isinf=%d,%d\n", isnan(zero / zero) != 0, isnan(one) != 0,
	    isinf(one / zero) != 0, isinf(one) != 0);

	/* main/mbcs.c: GNU libiconv, its names, and the reset call at line 99. */
#ifdef _LIBICONV_VERSION
	printf("libiconv=yes\n");
	printf("note _LIBICONV_VERSION=0x%x\n", (unsigned)_LIBICONV_VERSION);
#else
	printf("libiconv=no, this iconv.h is not GNU libiconv's\n");
#endif
	cd = iconv_open("UTF-8", "ISO-8859-1");
	if (cd == (iconv_t)-1) {
		printf("iconv_open=failed (%s)\n", strerror(errno));
	} else {
		in[0] = (char)0xe9;
		in[1] = 'x';
		ip = in;
		il = 2;
		op = out;
		ol = sizeof out;
		memset(out, 0, sizeof out);
		if (iconv(cd, &ip, &il, &op, &ol) == (size_t)-1)
			printf("iconv=failed (%s)\n", strerror(errno));
		else
			printf("iconv=%02x%02x%02x left=%d\n", (unsigned char)out[0],
			    (unsigned char)out[1], (unsigned char)out[2], (int)il);
		iconv(cd, NULL, NULL, NULL, NULL);
		printf("iconv_reset=ok\n");
		iconv_close(cd);
	}

	/*
	 * extra-cmds/acutest.h:294 takes clock_gettime(), which is in librt
	 * here, when both names are defined; utiltest is linked without it.
	 */
#if defined CLOCK_PROCESS_CPUTIME_ID && defined CLOCK_MONOTONIC
	printf("posix_timer_macros=both, utiltest would need clock_gettime\n");
#else
	printf("posix_timer_macros=no\n");
#endif
	return (0);
}
