/*
 * recipes/monplugins/strndup.c: strndup() and strnlen() for HP-UX 11.11,
 * whose libc has neither. Declared in recipes/monplugins/compat.h; the recipe
 * puts the object into libmpcompat.a, which is on every link line.
 */
#include <stdlib.h>
#include <string.h>

__SIZE_TYPE__ strnlen(const char *s, __SIZE_TYPE__ n)
{
	__SIZE_TYPE__ len = 0;

	while (len < n && s[len] != '\0')
		len++;
	return len;
}

char *strndup(const char *s, __SIZE_TYPE__ n)
{
	__SIZE_TYPE__ len = strnlen(s, n);
	char *p = malloc(len + 1);

	if (p == NULL)
		return NULL;
	memcpy(p, s, len);
	p[len] = '\0';
	return p;
}
