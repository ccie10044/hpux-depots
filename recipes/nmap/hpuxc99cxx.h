/*
 * recipes/nmap/hpuxc99cxx.h: tools/hpuxc99.h for C++.
 *
 * tools/hpuxc99.h renames the printf family of a C program before the first
 * header is read. In C++ that does not work: <cstdio> takes the names away
 * again (#undef printf) and says "using ::printf", which <stdio.h> has then
 * declared under the other name. So here the headers come first, with the
 * names of the libc, and the renaming afterwards. A header of the C++
 * library that is included later is guarded or uses the compiler's builtins
 * (c++locale.h: __builtin_vsnprintf), and no source of nmap, nping or
 * libnetutil writes std::printf, std::snprintf or one of their kin.
 *
 * iconv() is not renamed: none of these sources calls it.
 *
 * Forced into every C++ compile of nmap, nping and libnetutil with -include;
 * the functions are in libhpuxc99.a, which tools/hpuxc99.sh builds and
 * tries. The declarations are those of tools/hpuxc99.c.
 */
#ifndef NMAP_HPUXC99CXX_H
#define NMAP_HPUXC99CXX_H

/* nmap.cc and libnetutil define these in front of <inttypes.h>, which the
   headers below may already read. Empty, as there. */
#ifndef __STDC_FORMAT_MACROS
#define __STDC_FORMAT_MACROS
#endif
#ifndef __STDC_LIMIT_MACROS
#define __STDC_LIMIT_MACROS
#endif

#include <climits>
#include <cstdarg>
#include <cstdio>
#include <string>

/* GCC 9.5's <limits.h> has these for C99 and not for C++, and HP's has none.
   Without LLONG_MAX the header of Lua says "Compiler does not support 'long
   long'". */
#ifndef LLONG_MAX
#define LLONG_MAX	__LONG_LONG_MAX__
#define LLONG_MIN	(-LLONG_MAX - 1LL)
#define ULLONG_MAX	(LLONG_MAX * 2ULL + 1ULL)
#endif

extern "C" {
int hpux_vfprintf(FILE *, const char *, va_list);
int hpux_vprintf(const char *, va_list);
int hpux_fprintf(FILE *, const char *, ...);
int hpux_printf(const char *, ...);
int hpux_vsprintf(char *, const char *, va_list);
int hpux_sprintf(char *, const char *, ...);
int hpux_vsnprintf(char *, size_t, const char *, va_list);
int hpux_snprintf(char *, size_t, const char *, ...);
}

#define printf		hpux_printf
#define fprintf		hpux_fprintf
#define sprintf		hpux_sprintf
#define snprintf	hpux_snprintf
#define vprintf		hpux_vprintf
#define vfprintf	hpux_vfprintf
#define vsprintf	hpux_vsprintf
#define vsnprintf	hpux_vsnprintf

#endif
