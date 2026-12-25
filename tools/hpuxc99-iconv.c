/*
 * iconv() for HP-UX 11.11.
 *
 * The 11.11 libc iconv() ends the program with a memory fault when its second
 * argument is a null pointer. POSIX gives that call a meaning: put the
 * converter back in its first state. It gives the same meaning to a call
 * whose second argument points to a null pointer, and that one works on
 * 11.11, so a null pointer is passed on in that form.
 *
 * tools/hpuxc99.h renames a package's iconv calls to hpux_iconv. This file is
 * an object of its own in libhpuxc99.a: only a program that calls iconv gets
 * it, and the libc import with it.
 */
#ifdef iconv
#error "compile hpuxc99-iconv.c without -include hpuxc99.h"
#endif

#include <stddef.h>
#include <iconv.h>

/* what(1) and tools/depot-iconv.sh find this file in a program by this. */
static const char hpuxc99_iconv_id[] __attribute__((used)) =
    "@(#)hpuxc99-iconv.c: iconv with a null input pointer for HP-UX 11.11";

size_t
hpux_iconv(iconv_t cd, void *in, size_t *inleft, char **out, size_t *outleft)
{
	char	*none = NULL;
	size_t	 zero = 0;

	if (in == NULL)
		return (iconv(cd, (void *)&none, &zero, out, outleft));
	return (iconv(cd, in, inleft, out, outleft));
}
