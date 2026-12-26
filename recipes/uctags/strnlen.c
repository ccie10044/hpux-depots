/*
 * recipes/uctags/strnlen.c: strnlen() for HP-UX 11.11, whose libc has none.
 *
 * Universal Ctags 6.2.1 calls it in three places:
 *
 *   misc/packcc/src/packcc.c:391   the parser generator that the build
 *                                  compiles and runs; the strnlen_ of its
 *                                  own at line 51 is for MinGW only
 *   main/vstring.c:127             in libctags.a, and again in libutil.a,
 *                                  which is compiled without gnulib's
 *                                  headers and linked into readtags after
 *                                  libgnu.a and into utiltest without it
 *   the five generated parsers     pcc_strndup_e() in peg/varlink.c and
 *                                  its like; their pcc_strnlen is for
 *                                  MinGW only too
 *
 * gnulib would put a strnlen.o into libgnu.a, and that reaches the objects
 * of libctags.a only (its vstring.o and the generated parsers). packcc is
 * linked with no library at all. HP's ld takes a member of an archive only
 * for a name that is still missing when it reads the archive, so the
 * vstring.o of libutil.a, which comes after libgnu.a on the link line of
 * readtags, asks too late, and utiltest has no libgnu.a.
 *
 * So the recipe gives the build what a libc with strnlen() would: this
 * function in libuctagscompat.a at the end of LIBS, and its declaration in
 * the header every compile is given (-include). configure then finds
 * strnlen declared and working, gnulib adds none of its own, and every
 * program of the build has this one.
 */
#include <stddef.h>

size_t
strnlen(const char *s, size_t maxlen)
{
	size_t	n;

	for (n = 0; n < maxlen && s[n] != '\0'; n++)
		;
	return (n);
}
