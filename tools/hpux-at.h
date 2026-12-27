/* openat() and mkdirat() for HP-UX 11.11, which has neither, nor O_NOFOLLOW and
 * O_DIRECTORY. Programs that write under names a stranger gave (lrz) or into a
 * file they were told to change (astyle) use those so that they do not write
 * through a symbolic link. Include it after <fcntl.h> in the one file that does.
 *
 * open_nofollow() and this openat() never follow a link, whatever the flags say:
 *  - a new file is made with O_CREAT | O_EXCL, which does not follow one;
 *  - of what is there, lstat() says that it is no link, and fstat() of the open
 *    file says that it is the same one. It is cut to length 0 only after that.
 * The directory is changed for the call and changed back: not for a program with
 * more than one thread.
 */
#include <errno.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <sys/stat.h>

#ifndef O_NOFOLLOW
#define O_NOFOLLOW 0
#endif
#ifndef O_DIRECTORY
#define O_DIRECTORY 0
#endif
#define AT_UNUSED __attribute__((unused))

static AT_UNUSED int at_enter(int dir)
{
	int back = open(".", O_RDONLY);
	int e;

	if (back < 0)
		return -1;
	if (fchdir(dir) < 0) {
		e = errno;
		close(back);
		errno = e;
		return -1;
	}
	return back;
}

static AT_UNUSED void at_leave(int back)
{
	int e = errno;

	if (fchdir(back) < 0) {
		perror("the way back to the directory");
		exit(128);
	}
	close(back);
	errno = e;
}

static AT_UNUSED int open_nofollow(const char *name, int flags, int mode)
{
	struct stat a, b;
	int fd, e;

	if ((flags & O_CREAT) && (flags & O_EXCL))
		return open(name, flags, mode);
	if (lstat(name, &a) < 0) {
		if (errno != ENOENT || !(flags & O_CREAT))
			return -1;
		return open(name, flags | O_EXCL, mode);
	}
	if (S_ISLNK(a.st_mode)) {
		errno = ELOOP;
		return -1;
	}
	fd = open(name, flags & ~(O_CREAT | O_TRUNC));
	if (fd < 0)
		return -1;
	if (fstat(fd, &b) < 0 || a.st_dev != b.st_dev || a.st_ino != b.st_ino) {
		close(fd);
		errno = ELOOP;
		return -1;
	}
	if ((flags & O_TRUNC) && S_ISREG(b.st_mode) && ftruncate(fd, 0) < 0) {
		e = errno;
		close(fd);
		errno = e;
		return -1;
	}
	return fd;
}

static AT_UNUSED int openat(int dir, const char *name, int flags, ...)
{
	va_list ap;
	int back, fd, mode = 0;

	if (flags & O_CREAT) {
		va_start(ap, flags);
		mode = va_arg(ap, int);
		va_end(ap);
	}
	back = at_enter(dir);
	if (back < 0)
		return -1;
	fd = open_nofollow(name, flags, mode);
	at_leave(back);
	return fd;
}

static AT_UNUSED int mkdirat(int dir, const char *name, mode_t mode)
{
	int back = at_enter(dir), rc;

	if (back < 0)
		return -1;
	rc = mkdir(name, mode);
	at_leave(back);
	return rc;
}
