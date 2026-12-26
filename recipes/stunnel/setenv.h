/*
 * recipes/stunnel/setenv.h: the declarations of recipes/stunnel/setenv.c.
 * The recipe forces this file into every compile of stunnel (-include), so
 * that src/options.c calls the two functions with a declaration. It
 * includes no header (a forced header that includes <string.h> or
 * <inttypes.h> breaks a configure test that declares a function itself).
 */
#ifndef STUNNEL_HPUX_SETENV_H
#define STUNNEL_HPUX_SETENV_H
int setenv(const char *, const char *, int);
int unsetenv(const char *);
#endif
