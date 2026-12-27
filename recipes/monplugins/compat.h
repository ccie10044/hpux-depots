/*
 * recipes/monplugins/compat.h: forced (gcc -include) into every compile of
 * the Monitoring Plugins behind tools/hpuxc99.h. Like that file it includes
 * nothing: config.h of the package has to come before any system header.
 *
 * strndup(), strnlen(): not in the 11.11 libc and not among the gnulib files
 * of the package, which calls the first in check_dns, check_http, check_smtp,
 * check_snmp and check_curl, and the second in check_curl. The functions are
 * in recipes/monplugins/strndup.c.
 *
 * strtoll(), strtoull(): not in the libc either (lib/perfdata.c,
 * plugins/utils.c and check_curl call them for the numbers of 64 bits).
 * <inttypes.h> has the same two functions as the macros strtoimax and
 * strtoumax; lib/perfdata.h of the package includes it before any use. A file
 * that used the names without <inttypes.h> would call an undeclared function,
 * and tools/make-implicit.sh stops the build there.
 *
 * configure compiles its questions with this file too. For strndup() and
 * strnlen() it gets "conflicting types" and answers no, which nothing reads.
 */
#ifndef HPUX_MONPLUGINS_COMPAT_H
#define HPUX_MONPLUGINS_COMPAT_H
char *strndup(const char *, __SIZE_TYPE__);
__SIZE_TYPE__ strnlen(const char *, __SIZE_TYPE__);
#define strtoll		strtoimax
#define strtoull	strtoumax
#endif
