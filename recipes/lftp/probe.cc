// recipes/lftp/probe.cc: what recipes/lftp/build.sh takes for granted about
// HP-UX 11.11, asked with the compiler and the flags of the build before
// configure runs. Each line begins with "probe: "; a line with FAIL says
// what is not as the recipe has it, and the recipe stops there.
//
// Three programs come out of this file:
//   (nothing defined)   the probe that is run: probe <scratch file>
//   -DPROBE_RES         only compiled and linked, never run: res_search()
//                       with the arguments src/Resolver.cc gives it
//   -DPROBE_DN          the same for dn_expand() and dn_skipname()
// When one of the last two does not link, the recipe tells configure that
// the function is not there. Neither is run: res_search() asks a name server.
#include <sys/types.h>
#include <sys/socket.h>
#include <netdb.h>
#include <netinet/in.h>
#include <arpa/inet.h>

#if defined(PROBE_RES) || defined(PROBE_DN)
#define class _class
#include <arpa/nameser.h>
#undef class
#include <resolv.h>
#include <string.h>

int main(int argc, char **argv)
{
   unsigned char answer[0x1000];
   const char *name = argv[0];
   int len = 0;
   memset(answer, 0, sizeof answer);
#ifdef PROBE_RES
   len = res_search(name, 1, 33, answer, sizeof(answer));
#else
   char store[64];
   const unsigned char *scan = answer + 12;
   if (argc > 5)
      len = dn_expand(answer, scan + 20, scan, store, sizeof store);
   len += dn_skipname(scan, scan + 20);
   (void) name;
#endif
   return len < 0;
}

#else
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <locale.h>
#include <langinfo.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/stropts.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>

// The 11.11 libc has no strtoll(); hpux.patch uses this one.
extern "C" long long __strtoll(const char *, char **, int);

static int bad;

static void say(int ok, const char *what)
{
   printf("probe: %s%s\n", ok ? "" : "FAIL ", what);
   if (!ok)
      bad++;
}

// xstring and xarray have a member of this name. In C the large-file macros
// of HP's headers would rename it in one file and not in another; in C++
// the headers have inline functions in their place.
struct has_truncate
{
   int n;
   has_truncate() : n(9) {}
   void truncate(int k = 0) { n = k; }
};

#ifdef open
# define OPEN_IS "a macro"
#else
# define OPEN_IS "not a macro"
#endif

// PtyShell::getfd() and lftp_pty.c, call for call: the modules on the slave,
// a child in a session of its own that opens the slave again and stops
// itself, the parent that waits for the stop.
static void pty_test()
{
   int m = open("/dev/ptmx", O_RDWR | O_NOCTTY);
   if (m < 0 || grantpt(m) < 0 || unlockpt(m) < 0)
   {
      printf("probe: FAIL /dev/ptmx: %s\n", strerror(errno));
      bad++;
      return;
   }
   const char *name = ptsname(m);
   int s = name ? open(name, O_RDWR | O_NOCTTY) : -1;
   if (s < 0)
   {
      printf("probe: FAIL the slave %s: %s\n", name ? name : "(no name)", strerror(errno));
      bad++;
      return;
   }
   say(ioctl(s, I_PUSH, "ptem") >= 0, "I_PUSH ptem");
   say(ioctl(s, I_PUSH, "ldterm") >= 0, "I_PUSH ldterm");
   // Known to fail here (EINVAL); lftp does not look at the answer.
   printf("probe: I_PUSH ttcompat: %s\n",
      ioctl(s, I_PUSH, "ttcompat") >= 0 ? "pushed" : strerror(errno));
   struct termios tc;
   say(tcgetattr(s, &tc) == 0, "tcgetattr on the slave");
   tc.c_lflag = 0;
   tc.c_oflag = 0;
   tc.c_iflag = 0;
   tc.c_cc[VMIN] = 1;
   tc.c_cc[VTIME] = 0;
   say(tcsetattr(s, TCSANOW, &tc) == 0, "tcsetattr on the slave");
   fflush(stdout);
   pid_t pid = fork();
   if (pid == 0)
   {
      close(m);
      setsid();
      int t = open(name, O_RDWR);
      if (t >= 0)
         close(t);
      kill(getpid(), SIGSTOP);
      t = open("/dev/tty", O_RDWR);
      _exit(t >= 0 ? 7 : 8);
   }
   int info = 0;
   pid_t w = waitpid(pid, &info, WUNTRACED);
   say(w == pid && WIFSTOPPED(info), "waitpid with WUNTRACED sees a child that stopped itself");
   kill(pid, SIGCONT);
   w = waitpid(pid, &info, 0);
   say(w == pid && WIFEXITED(info) && WEXITSTATUS(info) == 7,
      "the child has the pty as its controlling terminal, so ssh can ask for a password");
   close(s);
   close(m);
}

int main(int argc, char **argv)
{
   char buf[80];
   char *end;
   long long v;
   unsigned long long u;

   setlocale(LC_ALL, "");
   if (argc != 2)
      return 2;

   printf("probe: open is %s in C++, sizeof(off_t) is %d, sizeof(time_t) is %d\n",
      OPEN_IS, (int) sizeof(off_t), (int) sizeof(time_t));
   say(sizeof(off_t) == 8, "off_t has 64 bits");
   has_truncate h;
   h.truncate(4);
   say(h.n == 4, "a member function named truncate is itself");

   v = __strtoll("5000000000x", &end, 10);
   say(v == 5000000000LL && *end == 'x', "__strtoll() takes a number above 32 bits");
   sprintf(buf, "%lld %llu %12lld|", -5000000000LL, 10000000000ULL, 6000000000LL);
   say(strcmp(buf, "-5000000000 10000000000   6000000000|") == 0, "%lld and %llu of the libc's sprintf");
   printf("probe: sprintf wrote [%s]\n", buf);
   v = 0;
   u = 0;
   say(sscanf("size=7000000000 9000000000", "size=%lld %llu", &v, &u) == 2 &&
      v == 7000000000LL && u == 9000000000ULL, "%lld and %llu of the libc's sscanf");

   // hpux.patch asks this about every host name before a lookup.
   struct in_addr a;
   memset(&a, 0, sizeof a);
   say(inet_pton(AF_INET, "192.0.2.77", &a) == 1 && ntohl(a.s_addr) == 0xC000024DUL,
      "inet_pton() takes a dotted address");
   say(inet_pton(AF_INET, "example.invalid", &a) != 1 && inet_pton(AF_INET, "192.0.2", &a) != 1,
      "inet_pton() refuses a name and three numbers");
   errno = 0;
   int s6 = socket(AF_INET6, SOCK_STREAM, 0);
   printf("probe: an AF_INET6 socket: %s\n", s6 < 0 ? strerror(errno) : "there is one");
   if (s6 >= 0)
      close(s6);

   // A 64-bit file position.
   int fd = open(argv[1], O_RDWR | O_CREAT | O_TRUNC, 0600);
   struct stat st;
   say(fd >= 0 && lseek(fd, (off_t) 5000000000LL, SEEK_SET) == (off_t) 5000000000LL &&
      fstat(fd, &st) == 0 && st.st_size == 0, "lseek() to 5000000000 in an empty file");

   // The torrent code writes and reads its blocks with these two. The 32-bit
   // calls would take the upper half of the offset, which is 0 here, and
   // answer with the byte at the start.
   char at3 = 0;
   say(fd >= 0 && pwrite(fd, "abcdef", 6, (off_t) 0) == 6 && pwrite(fd, "X", 1, (off_t) 3) == 1 &&
      pread(fd, &at3, 1, (off_t) 3) == 1 && at3 == 'X' &&
      pread(fd, &at3, 1, (off_t) 0) == 1 && at3 == 'a', "pwrite() and pread() at offset 3");
   if (fd >= 0)
      close(fd);

   // PollVec::Block() is select() with a timeval of two longs.
   int p[2];
   say(pipe(p) == 0, "pipe()");
   fd_set in;
   FD_ZERO(&in);
   FD_SET(p[0], &in);
   struct timeval tv = { 0, 200000 };
   say(select(p[0] + 1, &in, 0, 0, &tv) == 0, "select() ends after 0.2 seconds with nothing to read");
   FD_ZERO(&in);
   FD_SET(p[0], &in);
   tv.tv_sec = 5;
   tv.tv_usec = 0;
   say(write(p[1], "x", 1) == 1 && select(p[0] + 1, &in, 0, 0, &tv) == 1, "select() sees a byte in a pipe");

   // For README.hpux: what a user's locale says about the character set.
   printf("probe: nl_langinfo(CODESET) is [%s]\n", nl_langinfo(CODESET));
   printf("probe: O_NONBLOCK on a socket that connects gives EINPROGRESS=%d\n", EINPROGRESS);

   pty_test();

   printf(bad ? "probe: %d of these are not as the recipe has them\n" : "probe: done\n", bad);
   return bad != 0;
}
#endif
