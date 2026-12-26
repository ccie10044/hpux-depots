/*
 * recipes/screen/hpux-compat.h: what GNU Screen 5.0.4 calls and the libc of
 * HP-UX 11.11 does not have. os.h includes it (hpux.patch); the functions
 * are in hpux-compat.c.
 */
#ifndef SCREEN_HPUX_COMPAT_H
#define SCREEN_HPUX_COMPAT_H

#include <sys/types.h>

extern size_t strlcpy(char *, const char *, size_t);
extern size_t strlcat(char *, const char *, size_t);
extern char *strndup(const char *, size_t);
extern int setenv(const char *, const char *, int);
extern int unsetenv(const char *);
extern void explicit_bzero(void *, size_t);
extern int seteuid(uid_t);
extern int setegid(gid_t);

/* Sleep for that many milliseconds. usleep() refuses a second or more. */
extern void hpux_msleep(int);

#endif
