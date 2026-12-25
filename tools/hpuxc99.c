/*
 * C99 printf for HP-UX 11.11.
 *
 * The printf family in the 11.11 libc predates C99. It does not know the
 * length modifiers hh, j, t and z, or the conversion F. It prints "%zu" as
 * "zu" and leaves the argument where it was, so a later %s reads a number as
 * a pointer. vsnprintf() returns -1 when the output is truncated, and 0 for
 * a zero size.
 *
 * A recipe compiles its package with "-include hpuxc99.h", which renames the
 * package's calls to the functions below, and links it with this file. Each
 * function rewrites the format for this libc and then calls the libc
 * function. On 11.11 size_t and ptrdiff_t are as wide as long, and intmax_t
 * is long long.
 *
 * hh is dropped, not emulated: the promoted argument is printed whole, which
 * is the C99 result only when the value fits the char type. %hhn is not
 * supported.
 */
#ifdef printf
#error "compile hpuxc99.c without -include hpuxc99.h"
#endif

#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define HPUX_FORMAT_STACK	512
#define HPUX_VSNPRINTF_MAX	(16 * 1024 * 1024)

/* what(1) and tools/depot-printf.sh find this file in a program by this. */
static const char hpuxc99_id[] __attribute__((used)) =
    "@(#)hpuxc99.c: C99 printf for HP-UX 11.11";

/* What may stand between a % and the length modifier. */
#define HPUX_FLAGS		"-+ #0123456789.*'$"

/* Does the format use something this libc does not know? */
static int
hpux_c99_needed(const char *fmt)
{
	const char	*p;

	for (p = fmt; (p = strchr(p, '%')) != NULL; ) {
		p++;
		p += strspn(p, HPUX_FLAGS);
		if (*p == 'j' || *p == 't' || *p == 'z' ||
		    (p[0] == 'h' && p[1] == 'h'))
			return (1);
		p += strspn(p, "hlL");
		if (*p == 'F')
			return (1);
		if (*p != '\0')
			p++;
	}
	return (0);
}

/*
 * Rewrite fmt into out, which holds 2 * strlen(fmt) + 1 bytes: only j makes
 * a format longer, and only by one character.
 */
static void
hpux_c99_rewrite(const char *fmt, char *out)
{
	const char	*p;
	char		*o = out;
	size_t		 n;

	for (p = fmt; *p != '\0'; ) {
		*o++ = *p;
		if (*p++ != '%')
			continue;
		n = strspn(p, HPUX_FLAGS);
		memcpy(o, p, n);
		o += n;
		p += n;
		if (p[0] == 'h' && p[1] == 'h')
			p += 2;		/* a char argument is passed as an int */
		else if (*p == 'z' || *p == 't') {
			*o++ = 'l';
			p++;
		} else if (*p == 'j') {
			*o++ = 'l';
			*o++ = 'l';
			p++;
		} else {
			n = strspn(p, "hlL");
			memcpy(o, p, n);
			o += n;
			p += n;
		}
		if (*p == 'F') {
			*o++ = 'f';	/* F differs from f only for inf and nan */
			p++;
		} else if (*p != '\0')
			*o++ = *p++;
	}
	*o = '\0';
}

/*
 * Return the format this libc should be given: fmt itself when it needs no
 * change, otherwise a rewritten copy in buf or, for a long format, in *heap.
 * NULL when that copy cannot be allocated.
 */
static const char *
hpux_c99_format(const char *fmt, char *buf, size_t buflen, char **heap)
{
	size_t	need;

	*heap = NULL;
	if (!hpux_c99_needed(fmt))
		return (fmt);
	need = 2 * strlen(fmt) + 1;
	if (need > buflen) {
		if ((*heap = malloc(need)) == NULL)
			return (NULL);
		buf = *heap;
	}
	hpux_c99_rewrite(fmt, buf);
	return (buf);
}

int
hpux_vfprintf(FILE *fp, const char *fmt, va_list ap)
{
	char		 buf[HPUX_FORMAT_STACK], *heap;
	const char	*f;
	int		 n;

	if ((f = hpux_c99_format(fmt, buf, sizeof buf, &heap)) == NULL)
		return (-1);
	n = vfprintf(fp, f, ap);
	free(heap);
	return (n);
}

int
hpux_vprintf(const char *fmt, va_list ap)
{
	return (hpux_vfprintf(stdout, fmt, ap));
}

int
hpux_fprintf(FILE *fp, const char *fmt, ...)
{
	va_list	ap;
	int	n;

	va_start(ap, fmt);
	n = hpux_vfprintf(fp, fmt, ap);
	va_end(ap);
	return (n);
}

int
hpux_printf(const char *fmt, ...)
{
	va_list	ap;
	int	n;

	va_start(ap, fmt);
	n = hpux_vfprintf(stdout, fmt, ap);
	va_end(ap);
	return (n);
}

int
hpux_vsprintf(char *str, const char *fmt, va_list ap)
{
	char		 buf[HPUX_FORMAT_STACK], *heap;
	const char	*f;
	int		 n;

	if ((f = hpux_c99_format(fmt, buf, sizeof buf, &heap)) == NULL)
		return (-1);
	n = vsprintf(str, f, ap);
	free(heap);
	return (n);
}

int
hpux_sprintf(char *str, const char *fmt, ...)
{
	va_list	ap;
	int	n;

	va_start(ap, fmt);
	n = hpux_vsprintf(str, fmt, ap);
	va_end(ap);
	return (n);
}

/* As C99 has it: the result is the length the whole output would have. */
int
hpux_vsnprintf(char *str, size_t size, const char *fmt, va_list ap)
{
	va_list		 ap2;
	char		 buf[HPUX_FORMAT_STACK], *heap, *tmp;
	const char	*f;
	size_t		 len, copy;
	int		 n;

	if ((f = hpux_c99_format(fmt, buf, sizeof buf, &heap)) == NULL)
		return (-1);

	/* The usual case: the output fits and libc reports its length. */
	if (size > 0) {
		va_copy(ap2, ap);
		n = vsnprintf(str, size, f, ap2);
		va_end(ap2);
		if (n >= 0 && (size_t)n < size) {
			free(heap);
			return (n);
		}
	}

	/* Truncated, or the caller is measuring: grow until it fits. */
	n = -1;
	for (len = size < 128 ? 256 : 2 * size; len <= HPUX_VSNPRINTF_MAX;
	    len *= 2) {
		if ((tmp = malloc(len)) == NULL)
			break;
		va_copy(ap2, ap);
		n = vsnprintf(tmp, len, f, ap2);
		va_end(ap2);
		if (n >= 0 && (size_t)n < len) {
			if (size > 0) {
				copy = (size_t)n < size - 1 ? (size_t)n : size - 1;
				memcpy(str, tmp, copy);
				str[copy] = '\0';
			}
			free(tmp);
			break;
		}
		free(tmp);
		n = -1;
	}
	free(heap);
	return (n);
}

int
hpux_snprintf(char *str, size_t size, const char *fmt, ...)
{
	va_list	ap;
	int	n;

	va_start(ap, fmt);
	n = hpux_vsnprintf(str, size, fmt, ap);
	va_end(ap);
	return (n);
}
