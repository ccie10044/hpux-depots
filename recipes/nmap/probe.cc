/*
 * recipes/nmap/probe.cc: the C++ side of recipes/nmap/probe.c. Compiled and
 * linked with the flags of nmap and nping (hpuxc99cxx.h forced in, libstdc++
 * and libgcc static), so it says in a minute whether the header and the
 * link line hold.
 *
 *   nmap-probe-cxx <file>     a text file of two lines, "192.0.2.1 a" and "b"
 *
 * It opens no socket.
 */
#include <errno.h>
#include <inttypes.h>
#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#include <algorithm>
#include <climits>
#include <cmath>
#include <fstream>
#include <iostream>
#include <list>
#include <map>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

static int bad;

static void want(bool ok, const char *what) {
  printf("probe: C++ %s: %s\n", what, ok ? "yes" : "FAIL");
  if (!ok)
    bad = 1;
}

/* The way of nmap_error.cc and output.cc: a format through a va_list. */
static int through(char *buf, size_t size, const char *fmt, ...)
     __attribute__ ((format (printf, 3, 4)));
static int through(char *buf, size_t size, const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  int n = vsnprintf(buf, size, fmt, ap);
  va_end(ap);
  return n;
}

static int thrower(int n) {
  std::vector<std::string> v(3, "x");
  if (n > 2)
    throw std::runtime_error("thrown");
  return (int) v.at(n).size();
}

int main(int argc, char **argv) {
  char b[128];

  want((unsigned long long)LLONG_MAX == ULLONG_MAX / 2, "LLONG_MAX");
  want(through(b, 4, "%s", "abcdef") == 6 && strcmp(b, "abc") == 0,
       "vsnprintf() returns the whole length");
  snprintf(b, sizeof(b), "%zu %hhx %" PRIu64 " %" PRIX64 " %" PRId64, (size_t) 7,
           (unsigned char) 0xab, (uint64_t) 1 << 40, (uint64_t) 0xabcdef, (int64_t) -3);
  want(strcmp(b, "7 ab 1099511627776 ABCDEF -3") == 0,
       "snprintf() knows %zu, %hhx and the 64-bit macros");
  want(__builtin_isfinite(1.5) && !__builtin_isfinite(HUGE_VAL), "__builtin_isfinite()");

  std::ostringstream os;
  os << "n " << 42 << ' ' << 1.5;
  want(os.str() == "n 42 1.5", "ostringstream");

  std::map<std::string, int> m;
  m["b"] = 2;
  m["a"] = 1;
  std::set<int> s;
  s.insert(3);
  want(m.begin()->second == 1 && s.count(3) == 1, "map and set");

  /* An exception through a frame with something to destroy: the unwinder
     of the static libgcc. */
  int caught = 0;
  try {
    thrower(5);
  } catch (const std::exception &e) {
    caught = strcmp(e.what(), "thrown") == 0;
  }
  want(caught == 1, "an exception is caught");

  /* massdns.cc reads /etc/hosts this way. */
  if (argc > 1) {
    std::ifstream f(argv[1]);
    std::string line, ip, name;
    int n = 0;
    while (std::getline(f, line)) {
      if (n++ == 0) {
        std::istringstream is(line);
        is >> ip >> name;
      }
    }
    want(n == 2 && ip == "192.0.2.1" && name == "a", "ifstream, getline and istringstream");
  } else {
    want(false, "a file to read");
  }
  fflush(stdout);
  std::cout << "probe: C++ cout: yes" << std::endl;
  printf("probe: C++ done%s\n", bad ? " with failures" : "");
  return bad;
}
