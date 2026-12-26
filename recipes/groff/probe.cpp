// recipes/groff/probe.cpp: what the C++ of groff 1.25.0 needs of this
// host, in one small program that is compiled and linked the way the build
// compiles and links groff, before configure runs.
//
//   probe <directory>       prints one "name=value" line for each answer
//
// Linked with the patched src/libs/libgroff/progname.c, whose setenv() is
// the one groff, troff and grops will call, and with the static GNU
// libiconv that preconv gets.
#include <cerrno>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iconv.h>
#include <langinfo.h>
#include <locale.h>
#include <stack>
#include <stdexcept>
#include <string>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>

extern "C" {
extern const char *program_name;
int setenv(const char *, const char *, int);
}

struct counted {
  static int alive;
  counted() { alive++; }
  counted(const counted &) { alive++; }
  ~counted() { alive--; }
};
int counted::alive = 0;

static void thrower(int depth)
{
  counted c;
  if (depth == 0)
    throw std::runtime_error("caught");
  thrower(depth - 1);
}

int main(int argc, char **argv)
{
  program_name = argv[0];
  if (argc != 2 || chdir(argv[1]) != 0) {
    fprintf(stderr, "usage: probe directory\n");
    return 2;
  }

  // An exception through four frames, with their destructors, from a
  // statically linked libstdc++ and libgcc.
  try {
    thrower(3);
    printf("exception=none\n");
  } catch (const std::exception &e) {
    printf("exception=%s alive=%d\n", e.what(), counted::alive);
  }

  std::vector<int> v;
  std::stack<std::string> s;
  for (int i = 0; i < 1000; i++) {
    v.push_back(i);
    s.push(std::to_string(i));
  }
  printf("containers=%d %s\n", v[999], s.top().c_str());

  // The forms of printf groff uses: no C99 length modifier among them.
  char buf[64];
  int n = snprintf(buf, sizeof buf, "%d %5.1f %.3g %c %-4s|", 7, 2.5, 0.5, 'x', "ab");
  printf("printf=%s n=%d\n", buf, n);
  printf("math=%.4f %.4f\n", hypot(3.0, 4.0), atan2(1.0, 1.0));

  // The setenv() of the patch, seen by this program and by a child.
  setenv("GROFF_PROBE", "one", 1);
  setenv("GROFF_PROBE", "two", 0);
  printf("setenv-keep=%s\n", getenv("GROFF_PROBE"));
  setenv("GROFF_PROBE", "three", 1);
  printf("setenv-over=%s\n", getenv("GROFF_PROBE"));
  errno = 0;
  n = setenv("A=B", "x", 1);
  printf("setenv-bad=%d %s\n", n, errno == EINVAL ? "EINVAL" : "other");
  fflush(stdout);
  pid_t pid = fork();
  if (pid == 0) {
    execl("/usr/bin/sh", "sh", "-c", "echo \"setenv-child=$GROFF_PROBE\"", (char *)0);
    _exit(126);
  }
  int status = -1;
  waitpid(pid, &status, 0);
  printf("child-status=%d\n", status);

  // The temporary file of groff: mkstemp() with a long name in TMPDIR.
  char name[] = "groffXXXXXX";
  int fd = mkstemp(name);
  printf("mkstemp=%s\n", fd >= 0 && strcmp(name, "groffXXXXXX") != 0 ? "yes" : "no");
  if (fd >= 0) {
    close(fd);
    unlink(name);
  }

  setlocale(LC_ALL, "");
  printf("codeset=%s\n", nl_langinfo(CODESET));

  // preconv: iconv_open("UTF-32BE", <encoding of the file>). KOI8-R 0xC1
  // is U+0430.
  iconv_t cd = iconv_open("UTF-32BE", "KOI8-R");
  if (cd == (iconv_t)-1)
    printf("iconv=cannot open\n");
  else {
    char in[] = "\xC1";
    unsigned char out[8];
    // GNU libiconv's header has const char ** here (ICONV_CONST in groff).
    const char *ip = in;
    char *op = (char *)out;
    size_t il = 1, ol = sizeof out;
    size_t r = iconv(cd, &ip, &il, &op, &ol);
    printf("iconv=%d left=%d %02x%02x%02x%02x\n", (int)r, (int)il,
	   out[0], out[1], out[2], out[3]);
    iconv_close(cd);
  }
  printf("libiconv=%x\n", _libiconv_version);

  printf("probe=done\n");
  return 0;
}
