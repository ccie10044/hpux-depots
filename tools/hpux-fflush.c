/*
 * fflush(NULL) writes out what waits in the output streams. The one of 11.11
 * also empties the input streams: for a file it puts the position back, but
 * what came from a pipe, a socket or a terminal is lost, without an error. Git
 * calls it before it starts a program: with a clean filter, "git update-index
 * --stdin" took one file of five from its list (2026-12-28). So the count and
 * the pointer of such streams are put back. The streams beyond the first
 * _NFILE (60) are not in this table and are not helped.
 *
 * tools/hpuxc99.h sends a package's calls here. A recipe that does not use it
 * compiles this file alone and gives its package -Dfflush=hpux_fflush.
 */
#ifdef fflush
#error "compile hpux-fflush.c without the macro fflush"
#endif

#include <sys/types.h>
#include <sys/stat.h>
#include <errno.h>
#include <stdio.h>

int
hpux_fflush(FILE *fp)
{
	struct {
		int		 cnt;
		unsigned char	*ptr;
	} in[_NFILE];
	struct stat	st;
	int	 before = errno, i, rc;

	if (fp != NULL)
		return (fflush(fp));
	for (i = 0; i < _NFILE; i++) {
		in[i].cnt = 0;
		if ((__iob[i].__flag & _IOREAD) != 0 && __iob[i].__cnt > 0 &&
		    fstat(fileno(&__iob[i]), &st) == 0 && !S_ISREG(st.st_mode)) {
			in[i].cnt = __iob[i].__cnt;
			in[i].ptr = __iob[i].__ptr;
		}
	}
	errno = before;
	rc = fflush(NULL);
	for (i = 0; i < _NFILE; i++)
		if (in[i].cnt > 0 && __iob[i].__cnt <= 0) {
			__iob[i].__cnt = in[i].cnt;
			__iob[i].__ptr = in[i].ptr;
		}
	return (rc);
}
