/*
 * What sqlite's shell.c calls and the libc of HP-UX 11.11 does not have:
 * strtoll(), setenv() and unsetenv(). recipes/sqlite/build.sh compiles this
 * file into the program and declares the three to shell.c with -include,
 * because a call with no declaration in sight returns an int.
 */
#include <errno.h>
#include <inttypes.h>
#include <stdlib.h>
#include <string.h>

extern char **environ;

/* 11.11 has the 64-bit parser under the C99 name for intmax_t. */
long long
strtoll(const char *s, char **end, int base)
{
	return strtoimax(s, end, base);
}

int
unsetenv(const char *name)
{
	size_t n;
	char **e, **w;

	if (name == NULL || *name == '\0' || strchr(name, '=') != NULL) {
		errno = EINVAL;
		return -1;
	}
	if (environ == NULL)
		return 0;
	n = strlen(name);
	for (e = w = environ; *e != NULL; e++)
		if (strncmp(*e, name, n) != 0 || (*e)[n] != '=')
			*w++ = *e;
	*w = NULL;
	return 0;
}

int
setenv(const char *name, const char *value, int overwrite)
{
	size_t n, v;
	char *s;

	if (name == NULL || *name == '\0' || strchr(name, '=') != NULL) {
		errno = EINVAL;
		return -1;
	}
	if (!overwrite && getenv(name) != NULL)
		return 0;
	n = strlen(name);
	v = strlen(value);
	s = malloc(n + v + 2);
	if (s == NULL)
		return -1;
	memcpy(s, name, n);
	s[n] = '=';
	memcpy(s + n + 1, value, v + 1);
	/* putenv() keeps the string itself, so it is not freed. */
	return putenv(s) != 0 ? -1 : 0;
}
