/*
 * recipes/nrpe/setenv.h: the declarations of recipes/nrpe/setenv.c. The
 * recipe forces this file into every compile of NRPE (-include), so that
 * src/nrpe.c and src/utils.c call the two functions with a declaration. It
 * includes no header (a forced header that includes <string.h> or
 * <inttypes.h> breaks a configure test that declares a function itself).
 */
#ifndef NRPE_HPUX_SETENV_H
#define NRPE_HPUX_SETENV_H
int setenv(const char *, const char *, int);
int unsetenv(const char *);
#endif
