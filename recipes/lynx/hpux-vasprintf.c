/*
 * vasprintf() for HP-UX 11.11, whose libc has none.
 *
 * Without it Lynx 2.9.3 formats every string with a parser of its own,
 * StrAllocVsprintf() in WWW/Library/Implementation/HTString.c. That parser
 * takes the argument of "%lld" with va_arg(long) and hands sprintf() an int,
 * so a 64-bit off_t would not be printed as its value (this is read from
 * the source, not seen on the host): the size column of a directory
 * listing and the "Size:" line are formatted that way. With a
 * vasprintf() to link, configure defines HAVE_VASPRINTF and Lynx formats
 * with the libc, as it does on every system that has the function.
 *
 * The 11.11 vsnprintf() returns -1 when the text does not fit, where C99
 * returns the length it needs. The buffer is doubled until the text fits.
 * The libc prints %lld; Lynx has no format with the C99 modifiers j, t or z.
 */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>

#define VAS_FIRST	256
#define VAS_LIMIT	(16 * 1024 * 1024)

int
vasprintf(char **out, const char *fmt, va_list ap)
{
	va_list	 ap2;
	char	*buf, *fit;
	size_t	 size;
	int	 n;

	*out = NULL;
	for (size = VAS_FIRST; size <= VAS_LIMIT; size *= 2) {
		if ((buf = malloc(size)) == NULL)
			return (-1);
		va_copy(ap2, ap);
		n = vsnprintf(buf, size, fmt, ap2);
		va_end(ap2);
		if (n >= 0 && (size_t)n < size) {
			/* Lynx keeps many of these strings: give back the
			 * part of the buffer the text does not use. */
			if ((fit = realloc(buf, (size_t)n + 1)) != NULL)
				buf = fit;
			*out = buf;
			return (n);
		}
		free(buf);
	}
	return (-1);
}
