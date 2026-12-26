/*
 * The prototype of the vasprintf() in hpux-vasprintf.c: HP-UX 11.11 has no
 * such function, so its <stdio.h> declares none, and HTString.c of Lynx
 * calls it without a declaration of its own.
 *
 * Forced in with -include when Lynx's library is compiled, and not while
 * configure runs: configure tests for the function with a declaration
 * "char vasprintf (void);", which this one contradicts. It includes no
 * header (README, Forced headers).
 */
#ifndef LYNX_HPUX_VASPRINTF_H
#define LYNX_HPUX_VASPRINTF_H
extern int vasprintf(char **, const char *, __builtin_va_list);
#endif
