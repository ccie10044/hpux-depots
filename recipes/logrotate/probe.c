/*
 * recipes/logrotate/probe.c: what logrotate 3.22.0, popt 1.19 and
 * recipes/logrotate/hpux.patch take from the headers and the libc of
 * HP-UX 11.11, asked on the build host before the compile.
 *
 * build.sh compiles it with the flags of the build (the forced
 * tools/hpuxc99.h, -D_REENTRANT, -D_FILE_OFFSET_BITS=64, an undeclared
 * function made an error), links it with libhpuxc99.a and starts it in the
 * scratch directory of the smoke test. It includes every system header the
 * three patched files and popt include, so a missing header stops the
 * compile here, in the first minute.
 *
 * Lines "probe: X is defined / not defined" are for the log: they say which
 * #ifdef branches the source takes. Lines that end in ": yes" are answers
 * the patched source relies on; one ": NO" makes the exit status 1 and the
 * last line "probe: done" is not printed.
 *
 * It writes probe-file, probe-link and nothing else, both in the current
 * directory, and removes them. It opens no socket, writes nothing to the
 * system log and changes no id of the process that started it (the id
 * switch of the "su" directive is tried in a child).
 */
#include <limits.h>
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <glob.h>
#include <locale.h>
#include <sys/types.h>
#include <utime.h>
#include <stdint.h>
#include <libgen.h>
#include <grp.h>
#include <pwd.h>
#include <assert.h>
#include <wchar.h>
#include <wctype.h>
#include <fnmatch.h>
#include <sys/mman.h>
#include <inttypes.h>
#include <stdarg.h>
#include <syslog.h>
#include <float.h>
#include <math.h>

#if !defined(GLOB_ABORTED) && !defined(GLOB_ABEND)
#error "<glob.h> has neither GLOB_ABORTED nor GLOB_ABEND: config.c needs one"
#endif

/* popt's system.h defines this function when HAVE_STPCPY is not set, and
 * the config.h build.sh writes for popt does not set it. A <string.h> that
 * declares stpcpy() stops the compile here: then HAVE_STPCPY belongs into
 * that config.h. */
static inline char *stpcpy(char *dest, const char *src)
{
	register char *d = dest;
	register const char *s = src;

	do
		*d++ = *s;
	while (*s++ != '\0');
	return d - 1;
}

/* The strptime() hpux.patch gives logrotate.c: build.sh stages
 * recipes/logrotate/hpux-time.c beside this file under this name. It ends
 * with "#define strptime hpux_strptime". */
#include "logrotate-hpux-time.c"

static int bad;

static void def(const char *name, int is)
{
	printf("probe: %s is %s\n", name, is ? "defined" : "not defined");
}

static void need(int ok, const char *what)
{
	printf("probe: %s: %s\n", what, ok ? "yes" : "NO");
	if (!ok)
		bad = 1;
}

/* What the asprintf() of config.c does first. */
static int length_of(const char *fmt, ...)
{
	va_list ap;
	int n;

	va_start(ap, fmt);
	n = vsnprintf(NULL, 0, fmt, ap);
	va_end(ap);
	return n;
}

/* Functions the three files call that nothing below calls: each has to be
 * declared (an undeclared name does not compile) and in the libc (the
 * array is volatile, so the linker has to find every one). */
static void (*volatile linked[])(void) = {
	(void (*)(void))openlog, (void (*)(void))syslog,
	(void (*)(void))closelog, (void (*)(void))getpwnam,
	(void (*)(void))getgrnam, (void (*)(void))getpwuid,
	(void (*)(void))getgrgid, (void (*)(void))putenv,
	(void (*)(void))execvp, (void (*)(void))execlp,
	(void (*)(void))execl, (void (*)(void))pipe,
	(void (*)(void))dup2, (void (*)(void))wait,
	(void (*)(void))rename, (void (*)(void))mkdir,
	(void (*)(void))opendir, (void (*)(void))readdir,
	(void (*)(void))closedir, (void (*)(void))strcoll,
	(void (*)(void))difftime, (void (*)(void))tzset,
	(void (*)(void))random, (void (*)(void))srandom,
	(void (*)(void))qsort, (void (*)(void))memchr,
	(void (*)(void))strtod, (void (*)(void))strtoul,
	(void (*)(void))access, (void (*)(void))fdopen,
	(void (*)(void))sscanf, (void (*)(void))strdup
};

int main(void)
{
	char buf[256];
	struct stat a, b;
	struct tm tm, tm2, *lt;
	struct flock fl;
	struct utimbuf ub;
	time_t now, t1, t2;
	glob_t g;
	wchar_t wc;
	char *end, *copy, *map;
	pid_t pid;
	gid_t egid;
	size_t i, count;
	int fd, fd2, st, n;

	/* 1. Which branches the source takes. */
#ifdef O_NOFOLLOW
	def("O_NOFOLLOW", 1);
#else
	def("O_NOFOLLOW", 0);
#endif
#ifdef O_DIRECTORY
	def("O_DIRECTORY", 1);
#else
	def("O_DIRECTORY", 0);
#endif
#ifdef O_CLOEXEC
	def("O_CLOEXEC", 1);
#else
	def("O_CLOEXEC", 0);
#endif
#ifdef LOCK_EX
	def("LOCK_EX", 1);
#else
	def("LOCK_EX", 0);
#endif
#ifdef MAP_POPULATE
	def("MAP_POPULATE", 1);
#else
	def("MAP_POPULATE", 0);
#endif
#ifdef GLOB_TILDE
	def("GLOB_TILDE", 1);
#else
	def("GLOB_TILDE", 0);
#endif
#ifdef GLOB_ABORTED
	def("GLOB_ABORTED", 1);
#else
	def("GLOB_ABORTED", 0);
#endif
#ifdef ENOTSUP
	def("ENOTSUP", 1);
	n = ENOTSUP;
#else
	def("ENOTSUP", 0);
	/* hpux.patch: #define ENOTSUP EOPNOTSUPP */
	n = EOPNOTSUPP;
#endif
	printf("probe: the errno logrotate gives a log that is no regular file is %d\n", n);
#ifdef isblank
	def("isblank (as a macro)", 1);
#else
	def("isblank (as a macro)", 0);
#endif
#ifdef iswblank
	def("iswblank (as a macro)", 1);
#else
	def("iswblank (as a macro)", 0);
#endif
#ifdef PATH_MAX
	printf("probe: PATH_MAX is %d\n", (int)PATH_MAX);
#else
	def("PATH_MAX", 0);
#endif
	/* Constants the patched source names without asking. */
	n = O_NOCTTY | O_NONBLOCK | ELOOP | ENOTDIR | EEXIST | F_SETLKW |
	    FD_CLOEXEC | FNM_PERIOD | FNM_PATHNAME | LOG_USER | LOG_DEBUG |
	    LOG_INFO | LOG_WARNING | LOG_ERR | LOG_CRIT | LC_COLLATE | INT_MAX;
	(void)n;
	printf("probe: sizeof off_t %d, time_t %d, intmax_t %d, size_t %d, SIZE_MAX %lu\n",
	    (int)sizeof(off_t), (int)sizeof(time_t), (int)sizeof(intmax_t),
	    (int)sizeof(size_t), (unsigned long)SIZE_MAX);
	need(sizeof(off_t) == 8, "off_t has 64 bits under -D_FILE_OFFSET_BITS=64");
	need(sizeof(intmax_t) == 8, "intmax_t has 64 bits");

	/* 2. printf through tools/hpuxc99.c: the %jd and %zu of logrotate's
	 * messages, and the length vsnprintf() gives for no buffer. */
	snprintf(buf, sizeof buf, "%jd %zu", (intmax_t)5000000000LL, (size_t)42);
	need(strcmp(buf, "5000000000 42") == 0, "snprintf() prints %jd and %zu");
	need(length_of("%s%s", "/a/state", ".lock") == 13,
	    "vsnprintf(NULL, 0, ...) answers the length (asprintf() of config.c)");

	/* 3. strtoull() and strtoll() by way of <inttypes.h>. */
	end = NULL;
	need(strtoumax("5000000000", &end, 0) == 5000000000ULL && end != NULL && *end == '\0',
	    "strtoumax() reads 5000000000 (hpux.patch: strtoull in config.c)");
	end = NULL;
	need(strtoimax("-5000000000", &end, 0) == -5000000000LL && end != NULL && *end == '\0',
	    "strtoimax() reads -5000000000 (popt.patch: strtoll in popt.c)");

	/* 4. Time. */
	now = time(NULL);
	lt = localtime(&now);
	memset(&tm, 0, sizeof tm);
	localtime_r(&now, &tm);
	need(lt != NULL && tm.tm_year == lt->tm_year && tm.tm_yday == lt->tm_yday &&
	    tm.tm_hour == lt->tm_hour && tm.tm_min == lt->tm_min,
	    "localtime_r() fills in what localtime() gives");
	buf[0] = '\0';
	n = (int)strftime(buf, sizeof buf, "-%Y%m%d", &tm);
	need(n == 9 && buf[0] == '-' && strspn(buf + 1, "0123456789") == 8,
	    "strftime(\"-%Y%m%d\") gives a hyphen and eight digits");
	printf("probe: today's default dateext is [%s]\n", buf);
	buf[0] = '\0';
	strftime(buf, sizeof buf, "%s|%z|%V|%H|%M|%S", &tm);
	printf("probe: strftime(\"%%s|%%z|%%V|%%H|%%M|%%S\") gives [%s]\n", buf);
	/* compGlobResult() of logrotate.c: the date of an old log's name,
	 * read with the format of "dateformat", then mktime(). */
	memset(&tm, 0, sizeof tm);
	end = strptime("-01022020", "-%d%m%Y", &tm);
	need(end != NULL && *end == '\0' && tm.tm_mday == 1 && tm.tm_mon == 1 && tm.tm_year == 120,
	    "the strptime() of hpux-time.c reads -01022020 with -%d%m%Y");
	t1 = mktime(&tm);
	memset(&tm2, 0, sizeof tm2);
	end = strptime("-02012020.gz", "-%d%m%Y", &tm2);
	need(end != NULL && strcmp(end, ".gz") == 0 && tm2.tm_mday == 2 && tm2.tm_mon == 0,
	    "and -02012020.gz, stopping at the extension");
	t2 = mktime(&tm2);
	need(t1 != (time_t)-1 && t2 != (time_t)-1 && t2 < t1,
	    "mktime() puts 2 January 2020 before 1 February 2020");

	/* 5. <libgen.h>, on a copy as logrotate calls them. */
	copy = strdup("/build/tmp/x/app.log");
	need(copy != NULL && strcmp(dirname(copy), "/build/tmp/x") == 0,
	    "dirname(\"/build/tmp/x/app.log\") is /build/tmp/x");
	free(copy);
	copy = strdup("/build/tmp/x/app.log");
	need(copy != NULL && strcmp(basename(copy), "app.log") == 0,
	    "basename(\"/build/tmp/x/app.log\") is app.log");
	free(copy);

	/* 6. The ids. hpux.patch: seteuid(u) is setresuid(-1, u, -1) and
	 * setegid(g) is setresgid(-1, g, -1); switch_user() calls the group
	 * first, both ways. Tried in a child, with id 1, as root only. */
	need(setresgid((gid_t)-1, (gid_t)-1, (gid_t)-1) == 0 &&
	    setresuid((uid_t)-1, (uid_t)-1, (uid_t)-1) == 0,
	    "setresgid() and setresuid() with -1 three times change nothing and succeed");
	if (geteuid() == 0) {
		fflush(stdout);
		pid = fork();
		if (pid == 0) {
			alarm(20);
			egid = getegid();
			if (setresgid((gid_t)-1, (gid_t)1, (gid_t)-1) ||
			    setresuid((uid_t)-1, (uid_t)1, (uid_t)-1))
				_exit(11);
			if (geteuid() != 1 || getegid() != 1 || getuid() != 0)
				_exit(12);
			if (setresgid((gid_t)-1, egid, (gid_t)-1) ||
			    setresuid((uid_t)-1, (uid_t)0, (uid_t)-1))
				_exit(13);
			if (geteuid() != 0 || getegid() != egid)
				_exit(14);
			_exit(0);
		}
		st = -1;
		need(pid > 0 && waitpid(pid, &st, 0) == pid && WIFEXITED(st) && WEXITSTATUS(st) == 0,
		    "a root process takes effective uid 1 and gid 1 and comes back (the \"su\" directive)");
		printf("probe: wait status of that child: %d\n", st);
	} else {
		printf("probe: not root: the id switch of the \"su\" directive was not tried\n");
	}

	/* 7. What hpux.patch has in place of O_NOFOLLOW. */
	unlink("probe-link");
	unlink("probe-file");
	need(symlink("probe-nowhere", "probe-link") == 0, "a symbolic link in the scratch directory");
	errno = 0;
	fd = open("probe-link", O_WRONLY | O_CREAT | O_EXCL, 0600);
	n = errno;
	if (fd >= 0)
		close(fd);
	need(fd < 0 && n == EEXIST,
	    "open(O_CREAT | O_EXCL) of a dangling symbolic link fails with EEXIST");
	need(lstat("probe-nowhere", &a) != 0, "and did not create the file the link names");
	need(lstat("probe-link", &a) == 0 && S_ISLNK(a.st_mode), "lstat() shows the link itself");
	unlink("probe-link");
	unlink("probe-nowhere");

	fd = open("probe-file", O_RDWR | O_CREAT | O_EXCL, 0600);
	need(fd >= 0 && write(fd, "probe\n", 6) == 6, "a file in the scratch directory");
	need(lstat("probe-file", &a) == 0 && fstat(fd, &b) == 0 && a.st_dev == b.st_dev &&
	    a.st_ino == b.st_ino && b.st_size == 6 && S_ISREG(b.st_mode),
	    "lstat() of a name and fstat() of its descriptor show one device and inode");

	/* 8. The lock hpux.patch takes in place of flock(). */
	need(fcntl(fd, F_SETFD, FD_CLOEXEC) == 0, "fcntl(F_SETFD, FD_CLOEXEC)");
	memset(&fl, 0, sizeof fl);
	fl.l_type = F_WRLCK;
	fl.l_whence = SEEK_SET;
	need(fcntl(fd, F_SETLK, &fl) == 0, "a write lock on the whole file with fcntl(F_SETLK)");
	fflush(stdout);
	pid = fork();
	if (pid == 0) {
		alarm(20);
		fd2 = open("probe-file", O_WRONLY);
		if (fd2 < 0)
			_exit(21);
		memset(&fl, 0, sizeof fl);
		fl.l_type = F_WRLCK;
		fl.l_whence = SEEK_SET;
		if (fcntl(fd2, F_SETLK, &fl) == 0)
			_exit(22);
		if (errno == EACCES)
			_exit(31);
		if (errno == EAGAIN)
			_exit(32);
		_exit(23);
	}
	st = -1;
	need(pid > 0 && waitpid(pid, &st, 0) == pid && WIFEXITED(st) &&
	    (WEXITSTATUS(st) == 31 || WEXITSTATUS(st) == 32),
	    "a second process is refused that lock, with EACCES or EAGAIN");
	printf("probe: wait status of that child: %d (exit 31 is EACCES, 32 is EAGAIN, 22 is \"got the lock\")\n",
	    WIFEXITED(st) ? WEXITSTATUS(st) : -1);
	close(fd);

	/* 9. readConfigFile(): a read lock on a file opened for reading,
	 * then the file mapped. A kernel may refuse to map a file that holds
	 * a record lock; hpux.patch then gives the lock back and maps again.
	 * The first answer is for the log, the second one is needed. */
	fd = open("probe-file", O_RDONLY);
	memset(&fl, 0, sizeof fl);
	fl.l_type = F_RDLCK;
	fl.l_whence = SEEK_SET;
	n = (fd >= 0) ? fcntl(fd, F_SETLK, &fl) : -1;
	printf("probe: a read lock on a file opened O_RDONLY: %s\n",
	    n == 0 ? "taken" : strerror(errno));
	map = mmap(NULL, 6, PROT_READ, MAP_PRIVATE, fd, (off_t)0);
	if (map == (char *)MAP_FAILED) {
		printf("probe: mmap() of the file that lock is on: refused, %s (errno %d)\n",
		    strerror(errno), errno);
		fl.l_type = F_UNLCK;
		fcntl(fd, F_SETLK, &fl);
		map = mmap(NULL, 6, PROT_READ, MAP_PRIVATE, fd, (off_t)0);
	} else {
		printf("probe: mmap() of the file that lock is on: mapped\n");
	}
	need(map != (char *)MAP_FAILED && memcmp(map, "probe\n", 6) == 0,
	    "mmap(PROT_READ, MAP_PRIVATE) gives the six bytes of the file, with the lock or after giving it back");
	if (map != (char *)MAP_FAILED)
		munmap(map, 6);
	if (fd >= 0)
		close(fd);

	/* 10. copytruncate, the new log, the times of a compressed log. */
	fd = open("probe-file", O_RDWR);
	need(fd >= 0 && ftruncate(fd, (off_t)0) == 0 && fstat(fd, &b) == 0 && b.st_size == 0,
	    "ftruncate() empties the file");
	need(fsync(fd) == 0, "fsync()");
	need(fchmod(fd, 0640) == 0 && fstat(fd, &b) == 0 && (b.st_mode & 07777) == 0640,
	    "fchmod() to 0640");
	/* createOutputFile() passes the st_mode of another file as it is,
	 * with the bits that say "regular file". */
	need(fstat(fd, &b) == 0 && fchmod(fd, b.st_mode) == 0 && fstat(fd, &a) == 0 &&
	    a.st_mode == b.st_mode,
	    "fchmod() takes a whole st_mode, file type bits included");
	need(fchown(fd, b.st_uid, b.st_gid) == 0, "fchown() to the owner it has");
	n = fcntl(fd, F_GETFL);
	need(n != -1 && fcntl(fd, F_SETFL, n & ~O_NONBLOCK) == 0, "fcntl(F_GETFL) and fcntl(F_SETFL)");
	close(fd);
	ub.actime = 31536000;
	ub.modtime = 31536000;
	need(utime("probe-file", &ub) == 0 && stat("probe-file", &b) == 0 && b.st_mtime == 31536000,
	    "utime() sets the time of last change");

	/* 11. glob(), as config.c and logrotate.c call it. */
	memset(&g, 0, sizeof g);
	n = glob("probe-no-such-file", GLOB_NOCHECK, NULL, &g);
	need(n == 0 && g.gl_pathc == 1 && strcmp(g.gl_pathv[0], "probe-no-such-file") == 0,
	    "glob(GLOB_NOCHECK) gives back a name that matches nothing");
	if (n == 0)
		globfree(&g);
	memset(&g, 0, sizeof g);
	n = glob("probe-fil[a-e]", 0, NULL, &g);
	need(n == 0 && g.gl_pathc == 1 && strcmp(g.gl_pathv[0], "probe-file") == 0,
	    "glob() finds probe-file with a bracket expression");
	if (n == 0)
		globfree(&g);
	memset(&g, 0, sizeof g);
	n = glob("probe-nothing-[0-9][0-9]", 0, NULL, &g);
	need(n == GLOB_NOMATCH, "glob() without a match answers GLOB_NOMATCH");
	if (n == 0)
		globfree(&g);
	need(fnmatch("*.bak", "x.bak", FNM_PERIOD) == 0 && fnmatch("*.bak", "x.bar", FNM_PERIOD) != 0,
	    "fnmatch() with a taboo pattern");

	/* 12. The locale calls of main() and of readPath(). */
	setlocale(LC_ALL, "");
	setlocale(LC_COLLATE, "C");
	wc = 0;
	need(mbrtowc(&wc, "a", 1, NULL) == 1 && iswprint((wint_t)wc) && !iswprint((wint_t)1),
	    "mbrtowc() and iswprint() know the letter a");

	/* 13. readConfigPath(): fchdir() back to where it was. */
	fd = open(".", O_RDONLY);
	need(fd >= 0 && fchdir(fd) == 0, "open(\".\") and fchdir()");
	if (fd >= 0)
		close(fd);

	stpcpy(buf, "x");
	count = 0;
	for (i = 0; i < sizeof linked / sizeof linked[0]; i++)
		if (linked[i] != NULL)
			count++;
	need(count == sizeof linked / sizeof linked[0], "the other functions the sources call are in the libc");

	unlink("probe-file");
	if (bad) {
		printf("probe: FAILED\n");
		return 1;
	}
	printf("probe: done\n");
	return 0;
}
