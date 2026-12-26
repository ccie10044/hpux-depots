/*
 * recipes/nrpe/setenv.c: setenv() and unsetenv() for HP-UX 11.11, whose
 * libc has putenv() and neither of the two. NRPE 4.2.0 calls them with no
 * test in configure, so without them neither program links:
 *   src/nrpe.c init()            setenv("NRPE_MULTILINESUPPORT", "1", 1)
 *                                setenv("NRPE_PROGRAMVERSION", "4.2.0", 1)
 *   src/utils.c clean_environ()  unsetenv() of every name that is not in
 *                                keep_env_vars, then setenv() of PATH,
 *                                IFS, LOGNAME, USER, HOME and SHELL
 *
 * clean_environ() walks environ by index and calls unsetenv() for the entry
 * it stands on without stepping forward, so unsetenv() has to close the gap
 * in place, as this one does (and as the one of glibc does).
 *
 * The recipe compiles this file to an object that goes into LIBS, and
 * forces recipes/nrpe/setenv.h, the two declarations, into the compile.
 * The same two functions as recipes/stunnel/setenv.c and
 * recipes/gawk/setenv.c, which gawk and stunnel use on this host.
 */
#include <errno.h>
#include <stdlib.h>
#include <string.h>

extern char **environ;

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
