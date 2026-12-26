/*
 * recipes/screen/hpux-compat.c: the functions GNU Screen 5.0.4 calls and the
 * libc of HP-UX 11.11 does not have. Built into libscreencompat.a by the
 * recipe. Nothing here prints, so the C99 printf shim is not needed.
 */
#include <sys/types.h>
#include <sys/time.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "hpux-compat.h"

extern char **environ;

size_t strlcpy(char *dst, const char *src, size_t size)
{
	size_t len = strlen(src);

	if (size != 0) {
		size_t n = len < size ? len : size - 1;

		memcpy(dst, src, n);
		dst[n] = '\0';
	}
	return len;
}

size_t strlcat(char *dst, const char *src, size_t size)
{
	size_t n = 0;

	while (n < size && dst[n] != '\0')
		n++;
	if (n == size)
		return size + strlen(src);
	return n + strlcpy(dst + n, src, size - n);
}

char *strndup(const char *s, size_t max)
{
	size_t n = 0;
	char *p;

	while (n < max && s[n] != '\0')
		n++;
	if ((p = malloc(n + 1)) == NULL)
		return NULL;
	memcpy(p, s, n);
	p[n] = '\0';
	return p;
}

/* putenv() keeps the string it is given, so each call allocates a new one. */
int setenv(const char *name, const char *value, int overwrite)
{
	size_t n;
	char *p;

	if (name == NULL || *name == '\0' || strchr(name, '=') != NULL) {
		errno = EINVAL;
		return -1;
	}
	if (!overwrite && getenv(name) != NULL)
		return 0;
	n = strlen(name);
	if ((p = malloc(n + strlen(value) + 2)) == NULL)
		return -1;
	memcpy(p, name, n);
	p[n] = '=';
	strcpy(p + n + 1, value);
	if (putenv(p) != 0) {
		free(p);
		return -1;
	}
	return 0;
}

/* putenv("NAME") does not take a name away here: the list is closed up. */
int unsetenv(const char *name)
{
	size_t n;
	char **from, **to;

	if (name == NULL || *name == '\0' || strchr(name, '=') != NULL) {
		errno = EINVAL;
		return -1;
	}
	n = strlen(name);
	for (from = to = environ; *from != NULL; from++)
		if (strncmp(*from, name, n) != 0 || (*from)[n] != '=')
			*to++ = *from;
	*to = NULL;
	return 0;
}

void explicit_bzero(void *p, size_t n)
{
	volatile unsigned char *v = p;

	while (n-- > 0)
		*v++ = 0;
}

int seteuid(uid_t uid)
{
	return setresuid((uid_t)-1, uid, (uid_t)-1);
}

int setegid(gid_t gid)
{
	return setresgid((gid_t)-1, gid, (gid_t)-1);
}

void hpux_msleep(int ms)
{
	struct timeval tv;

	if (ms <= 0)
		return;
	tv.tv_sec = ms / 1000;
	tv.tv_usec = (ms % 1000) * 1000;
	(void)select(0, NULL, NULL, NULL, &tv);
}
