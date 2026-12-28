/* hpuxcxx.h - what the C++ library of /opt/gcc95 leaves out on HP-UX 11.11.
 *
 * libstdc++ has std::stoi() and its relatives only where the libc has all of
 * C99's stdlib.h, and std::round() only with all of its math.h. The libc of
 * 11.11 has neither. A C++ program that wants them is compiled with
 * -include hpuxcxx.h and with the headers and the library of hpuxlibc.sh.
 * It comes before -include hpuxc99.h: the macros of that one may only be seen
 * when <cstdio> and <string> have been read.
 */
#ifndef HPUXCXX_H
#define HPUXCXX_H
#include <cerrno>
#include <climits>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <math.h>
#include <stdlib.h>

/* hpuxc99.h only renames the functions. <cstdio> has been read under their old
 * names here, so nothing else declares the new ones to C++. */
#include <stdarg.h>
extern "C" {
int hpux_printf(const char *, ...) __attribute__((format(gnu_printf, 1, 2)));
int hpux_fprintf(FILE *, const char *, ...) __attribute__((format(gnu_printf, 2, 3)));
int hpux_sprintf(char *, const char *, ...) __attribute__((format(gnu_printf, 2, 3)));
int hpux_snprintf(char *, size_t, const char *, ...) __attribute__((format(gnu_printf, 3, 4)));
int hpux_vprintf(const char *, va_list);
int hpux_vfprintf(FILE *, const char *, va_list);
int hpux_vsprintf(char *, const char *, va_list);
int hpux_vsnprintf(char *, size_t, const char *, va_list);
int hpux_fflush(FILE *);
}
namespace std {
using ::hpux_printf;
using ::hpux_fprintf;
using ::hpux_sprintf;
using ::hpux_snprintf;
using ::hpux_vprintf;
using ::hpux_vfprintf;
using ::hpux_vsprintf;
using ::hpux_vsnprintf;
using ::hpux_fflush;
}
/* std::to_string() hands std::vsnprintf to a function of <string>. It gets the
 * one that knows C99. */
#define vsnprintf hpux_vsnprintf
#include <stdexcept>
#include <string>
#undef vsnprintf

/* The host's realpath() refuses to find memory for its answer. A program that
 * asks for that gets NULL: Cppcheck took all files for one (2026-12-27). */
extern "C" char *hpuxlibc_realpath(const char *, char *);
#define realpath(path, to) hpuxlibc_realpath((path), (to))

#if !_GLIBCXX_USE_C99_STDLIB
namespace hpuxcxx {
template<typename Ret, typename T, typename... Base>
Ret number(T (*f)(const char *, char **, Base...), const char *name, const std::string &s, std::size_t *used, Base... base)
{
	const int before = errno;
	char *end;

	errno = 0;
	const T v = f(s.c_str(), &end, base...);
	const int e = errno;
	errno = before;
	if (end == s.c_str())
		throw std::invalid_argument(name);
	if (e == ERANGE || static_cast<T>(static_cast<Ret>(v)) != v)
		throw std::out_of_range(name);
	if (used)
		*used = end - s.c_str();
	return static_cast<Ret>(v);
}
}
namespace std {
inline int stoi(const string &s, size_t *u = nullptr, int b = 10) { return hpuxcxx::number<int>(&::strtol, "stoi", s, u, b); }
inline long stol(const string &s, size_t *u = nullptr, int b = 10) { return hpuxcxx::number<long>(&::strtol, "stol", s, u, b); }
inline unsigned long stoul(const string &s, size_t *u = nullptr, int b = 10) { return hpuxcxx::number<unsigned long>(&::strtoul, "stoul", s, u, b); }
inline long long stoll(const string &s, size_t *u = nullptr, int b = 10) { return hpuxcxx::number<long long>(&::strtoll, "stoll", s, u, b); }
inline unsigned long long stoull(const string &s, size_t *u = nullptr, int b = 10) { return hpuxcxx::number<unsigned long long>(&::strtoull, "stoull", s, u, b); }
inline double stod(const string &s, size_t *u = nullptr) { return hpuxcxx::number<double>(&::hpuxlibc_strtod, "stod", s, u); }
#ifdef _GLIBCXX_USE_WCHAR_T
}
namespace hpuxcxx {
/* The same for wide strings. A number has only ASCII characters, and any
   other character ends it, so one byte stands for each wide character. */
inline std::string narrow(const std::wstring &w)
{
	std::string s;
	for (std::wstring::size_type i = 0; i < w.size(); i++)
		s += w[i] > 0 && w[i] < 128 ? static_cast<char>(w[i]) : '?';
	return s;
}
}
namespace std {
inline int stoi(const wstring &s, size_t *u = nullptr, int b = 10) { return stoi(hpuxcxx::narrow(s), u, b); }
inline long stol(const wstring &s, size_t *u = nullptr, int b = 10) { return stol(hpuxcxx::narrow(s), u, b); }
inline unsigned long stoul(const wstring &s, size_t *u = nullptr, int b = 10) { return stoul(hpuxcxx::narrow(s), u, b); }
inline long long stoll(const wstring &s, size_t *u = nullptr, int b = 10) { return stoll(hpuxcxx::narrow(s), u, b); }
inline unsigned long long stoull(const wstring &s, size_t *u = nullptr, int b = 10) { return stoull(hpuxcxx::narrow(s), u, b); }
inline double stod(const wstring &s, size_t *u = nullptr) { return stod(hpuxcxx::narrow(s), u); }
#endif
}
#endif

#if !_GLIBCXX_USE_C99_MATH_TR1
extern "C" {
double exp2(double);
double log2(double);
double cbrt(double);
double trunc(double);
double nearbyint(double);
double rint(double);
double erfc(double);
double lgamma(double);
double logb(double);
double asinh(double);
double acosh(double);
double atanh(double);
double fmax(double, double);
double fmin(double, double);
double fdim(double, double);
double remainder(double, double);
double copysign(double, double);
double nextafter(double, double);
int ilogb(double);
long lround(double);
}
namespace std {
using ::erf;
using ::expm1;
using ::log1p;
using ::round;
using ::tgamma;
using ::exp2;
using ::log2;
using ::cbrt;
using ::trunc;
using ::nearbyint;
using ::rint;
using ::erfc;
using ::lgamma;
using ::logb;
using ::asinh;
using ::acosh;
using ::atanh;
using ::fmax;
using ::fmin;
using ::fdim;
using ::remainder;
using ::copysign;
using ::nextafter;
using ::hypot;
using ::ilogb;
using ::lround;
/* The host has none. A long double may lie between x and the next double. */
inline double nexttoward(double x, long double y)
{
	if (x != x || y != y)
		return x + static_cast<double>(y);
	if (y == x)
		return static_cast<double>(y);
	return ::nextafter(x, y > x ? HUGE_VAL : -HUGE_VAL);
}
}
#endif
#endif
