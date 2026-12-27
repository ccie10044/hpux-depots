/*
 * recipes/msmtp/probe.c: what the compiler, the headers and the libc of
 * the build host give the things msmtp 1.8.34 and recipes/msmtp/hpux.patch
 * take from them. The recipe compiles it with the flags of the build
 * (tools/hpuxc99.h forced in, libhpuxc99.a linked) and runs it before
 * configure, so that a wrong guess stops the build in its first minute.
 *
 * It asks no name service: the getaddrinfo() call is the one the patched
 * net_open_socket() makes first, with AI_NUMERICHOST. The one connection
 * it opens is from itself to itself on 127.0.0.1, on a port the system
 * picks, for the SO_RCVTIMEO line.
 *
 * Output: lines "probe: ..." for the log, and a last line "probe: done".
 * Exit 1 with a line "probe: FAIL ..." when
 * - vsnprintf() does not return the C99 length for a null buffer and for
 *   a buffer that is too small, or does not print again from the same
 *   va_list (src/xalloc.c, the vasprintf() msmtp uses where the libc has
 *   none; src/smtp.c, smtp_send_cmd()),
 * - getaddrinfo() refuses 127.0.0.1 with the hints of hpux.patch or
 *   answers something else,
 * - clock_gettime(CLOCK_REALTIME) fails (src/msgid.c),
 * - mkstemp() under the umask 077 does not make a file of mode 600 in the
 *   directory TMPDIR names, or the file cannot be written, rewound and
 *   read through fdopen() (hpux.patch, hpux_tmpfile()),
 * - the zone offset computed as hpux.patch computes it is not a whole
 *   number of minutes within 14 hours.
 * It does not compile when __hpux is not defined, or when the system has
 * no struct sockaddr_in6, AF_INET6, socklen_t, AI_NUMERICHOST, EAI_AGAIN,
 * EAI_SYSTEM, NI_NAMEREQD, NI_MAXHOST or SO_RCVTIMEO, which src/net.c
 * uses without a test in configure. It is
 * compiled with -D_FILE_OFFSET_BITS=64 as config.h has it, and calls
 * fseeko() as src/msmtp.c does.
 *
 * Three lines only report, and the recipe reads two of them:
 *   probe: strftime %z writes [...]        what hpux.patch replaces
 *   probe: SO_RCVTIMEO honoured|ignored|refused|unclear|not tried ...
 *                                          what "timeout" does after the
 *                                          connection is made; README.hpux
 *                                          gets its sentence from this line
 *   probe: sizeof ...                      time_t of 4 bytes: msmtp cannot
 *                                          print a certificate that expires
 *                                          after 2037 (src/mtls-openssl.c)
 */

/* config.h of msmtp says so (AC_USE_SYSTEM_EXTENSIONS). */
#define _HPUX_ALT_XOPEN_SOCKET_API 1

#include <sys/types.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <netdb.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#ifndef __hpux
#error "__hpux is not defined: the hunks of hpux.patch would not be compiled"
#endif

static void fail(const char *what)
{
    printf("probe: FAIL %s\n", what);
    exit(1);
}

/* src/xalloc.c, vasprintf(): measure with a null buffer, then print from
 * the same va_list. */
static int measure_then_print(char *out, size_t outsize, const char *format, ...)
{
    va_list args;
    int length;

    if (outsize > 0)
    {
        out[0] = '\0';
    }
    va_start(args, format);
    length = vsnprintf(NULL, 0, format, args);
    if (length >= 0 && (size_t)length < outsize)
    {
        vsnprintf(out, (size_t)length + 1, format, args);
    }
    va_end(args);
    return length;
}

/* src/smtp.c, smtp_send_cmd(): count = vsnprintf(line, size, ...), and
 * "count >= size" is the test for a command that is too long. */
static int too_long(char *out, size_t outsize, const char *format, ...)
{
    va_list args;
    int count;

    va_start(args, format);
    count = vsnprintf(out, outsize, format, args);
    va_end(args);
    return count;
}

static void probe_printf(void)
{
    char buf[64];
    char small[8];
    int n;

    n = measure_then_print(buf, sizeof(buf), "%s <%s> port %d size %ld",
            "MAIL FROM:", "sender@example.com", 25, 10485760L);
    printf("probe: vsnprintf(NULL, 0) measures %d, the same va_list prints [%s]\n", n, buf);
    if (n != 53 || strcmp(buf, "MAIL FROM: <sender@example.com> port 25 size 10485760") != 0)
    {
        fail("vsnprintf() does not measure and then print as the vasprintf() of src/xalloc.c needs");
    }
    n = too_long(small, sizeof(small), "RCPT TO:<%s>", "recipient@example.com");
    printf("probe: vsnprintf() into 8 bytes of a text of 31 returns %d\n", n);
    if (n != 31)
    {
        fail("vsnprintf() does not return the full length of a text that did not fit (smtp_send_cmd)");
    }
}

/* hpux.patch, net_open_socket(): the first getaddrinfo() call. */
static void probe_numeric(void)
{
    struct addrinfo hints;
    struct addrinfo *res = NULL;
    char host[NI_MAXHOST];
    char serv[32];
    int err;

    /* Names src/net.c uses without a test in configure: the probe does not
     * compile on a system that has not got one of them. */
    printf("probe: PF_UNSPEC %d, EAI_AGAIN %d, EAI_SYSTEM %d, NI_NAMEREQD %d, NI_MAXHOST %d, AF_UNIX %d\n",
            (int)PF_UNSPEC, (int)EAI_AGAIN, (int)EAI_SYSTEM, (int)NI_NAMEREQD,
            (int)NI_MAXHOST, (int)AF_UNIX);
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    hints.ai_protocol = IPPROTO_TCP;
    hints.ai_flags = AI_NUMERICHOST;
    err = getaddrinfo("127.0.0.1", "25", &hints, &res);
    if (err != 0)
    {
        printf("probe: getaddrinfo(\"127.0.0.1\", \"25\", AI_NUMERICHOST): error %d (%s)\n",
                err, gai_strerror(err));
        fail("getaddrinfo() does not take a numeric address with the hints of hpux.patch");
    }
    if (res == NULL || res->ai_family != AF_INET)
    {
        fail("getaddrinfo() answered no IPv4 address");
    }
    host[0] = '\0';
    serv[0] = '\0';
    err = getnameinfo(res->ai_addr, res->ai_addrlen, host, sizeof(host),
            serv, sizeof(serv), NI_NUMERICHOST | NI_NUMERICSERV);
    printf("probe: getaddrinfo(\"127.0.0.1\", \"25\", AI_NUMERICHOST) is %s port %s (getnameinfo: %d)\n",
            host, serv, err);
    if (err != 0 || strcmp(host, "127.0.0.1") != 0 || strcmp(serv, "25") != 0)
    {
        fail("getaddrinfo() and getnameinfo(NI_NUMERICHOST) do not give the address back");
    }
    freeaddrinfo(res);
}

/* src/net.c, net_bind_source_ip_to_socket(): compiled for every build,
 * reached only with "source_ip". */
static void probe_in6(void)
{
    struct sockaddr_in6 sa6;
    int r;

    memset(&sa6, 0, sizeof(sa6));
    r = inet_pton(AF_INET6, "2001:db8::1", &sa6.sin6_addr);
    sa6.sin6_family = AF_INET6;
    printf("probe: struct sockaddr_in6 has %d bytes, inet_pton(AF_INET6, \"2001:db8::1\") returns %d\n",
            (int)sizeof(sa6), r);
}

/* src/msgid.c: clock_gettime(CLOCK_REALTIME) and, where the system has no
 * CLOCK_BOOTTIME and no CLOCK_MONOTONIC, the same clock again (hpux.patch). */
static void probe_clock(void)
{
    struct timespec ts;

    ts.tv_sec = 0;
    ts.tv_nsec = -1;
    if (clock_gettime(CLOCK_REALTIME, &ts) != 0)
    {
        printf("probe: clock_gettime(CLOCK_REALTIME): errno %d\n", errno);
        fail("clock_gettime(CLOCK_REALTIME) fails");
    }
    printf("probe: clock_gettime(CLOCK_REALTIME) is %ld s (time() says %ld), CLOCK_MONOTONIC is %s, CLOCK_BOOTTIME is %s\n",
            (long)ts.tv_sec, (long)time(NULL),
#ifdef CLOCK_MONOTONIC
            "defined",
#else
            "not defined",
#endif
#ifdef CLOCK_BOOTTIME
            "defined"
#else
            "not defined"
#endif
          );
    if (ts.tv_sec < 1000000000L || ts.tv_nsec < 0 || ts.tv_nsec > 999999999L)
    {
        fail("clock_gettime(CLOCK_REALTIME) gave no time");
    }
}

/* hpux.patch, hpux_tmpfile(): the same calls in the same order. */
static void probe_tmpfile(void)
{
    const char *dir = getenv("TMPDIR");
    char name[1024];
    char back[32];
    struct stat st;
    mode_t mask;
    int fd;
    FILE *f;

    if (!dir || dir[0] == '\0')
    {
        fail("TMPDIR is not set for the probe");
    }
    if (strlen(dir) + 20 > sizeof(name))
    {
        fail("TMPDIR is too long for the probe");
    }
    sprintf(name, "%s/msmtpXXXXXX", dir);
    mask = umask(077);
    fd = mkstemp(name);
    (void)umask(mask);
    if (fd < 0)
    {
        printf("probe: mkstemp(\"%s/msmtpXXXXXX\"): errno %d\n", dir, errno);
        fail("mkstemp() makes no file in TMPDIR");
    }
    if (fstat(fd, &st) != 0 || strncmp(name, dir, strlen(dir)) != 0)
    {
        fail("mkstemp() gave a file that is not in TMPDIR, or fstat() fails on it");
    }
    printf("probe: mkstemp() under umask 077 made %s with mode %o\n", name,
            (unsigned int)(st.st_mode & 07777));
    if (unlink(name) != 0)
    {
        fail("the file mkstemp() made cannot be unlinked");
    }
    if ((st.st_mode & 07777) != 0600)
    {
        fail("mkstemp() under umask 077 made a file whose mode is not 600");
    }
    if (!(f = fdopen(fd, "w+")))
    {
        fail("fdopen(\"w+\") refuses the descriptor of mkstemp()");
    }
    /* fseeko() as src/msmtp.c calls it, with the 64-bit off_t of the build.
     * The recipe gives the compiler's output to tools/make-implicit.sh,
     * which stops the build when <stdio.h> did not declare the function. */
    if (fputs("To: recipient@example.com\n", f) == EOF
            || fseeko(f, 0, SEEK_SET) != 0
            || !fgets(back, sizeof(back), f)
            || strcmp(back, "To: recipient@example.com\n") != 0)
    {
        fail("the temporary file cannot be written, rewound and read back");
    }
    if (fclose(f) != 0)
    {
        fail("fclose() of the temporary file fails");
    }
    printf("probe: the unlinked temporary file was written, rewound and read back\n");
}

/* hpux.patch, print_time_rfc2822(): the offset of local time from UTC. */
static void probe_zone(void)
{
    time_t t = time(NULL);
    struct tm lt;
    struct tm *gt;
    char z[64];
    long off;
    int days;

    lt = *localtime(&t);
    gt = gmtime(&t);
    days = lt.tm_yday - gt->tm_yday;
    if (lt.tm_year != gt->tm_year)
    {
        days = (lt.tm_year > gt->tm_year) ? 1 : -1;
    }
    off = days * 1440L + (lt.tm_hour - gt->tm_hour) * 60L + (lt.tm_min - gt->tm_min);
    z[0] = '\0';
    (void)strftime(z, sizeof(z), "%z", &lt);
    printf("probe: strftime %%z writes [%s]\n", z);
    printf("probe: zone offset %c%02ld%02ld (TZ is %s)\n", off < 0 ? '-' : '+',
            (off < 0 ? -off : off) / 60, (off < 0 ? -off : off) % 60,
            getenv("TZ") ? getenv("TZ") : "not set");
    if (off < -14 * 60 || off > 14 * 60 || lt.tm_sec != gt->tm_sec)
    {
        fail("the zone offset computed from localtime() and gmtime() is not one");
    }
}

static void on_alarm(int sig)
{
    (void)sig;
}

/* src/net.c, net_set_io_timeout(): setsockopt(SO_RCVTIMEO) with a struct
 * timeval, its result thrown away. Does a read on such a socket come back
 * by itself? A connection from this process to itself on 127.0.0.1, a
 * timeout of one second, and an alarm of six that only interrupts. */
static void probe_rcvtimeo(void)
{
    struct sockaddr_in sa;
    struct sigaction act;
    struct timeval tv;
    int alen = sizeof(sa);
    int ls, cs, r, e, set;
    time_t t0;
    char c;

    memset(&sa, 0, sizeof(sa));
    sa.sin_family = AF_INET;
    sa.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    sa.sin_port = 0;
    ls = socket(AF_INET, SOCK_STREAM, 0);
    cs = socket(AF_INET, SOCK_STREAM, 0);
    if (ls < 0 || cs < 0
            || bind(ls, (struct sockaddr *)&sa, sizeof(sa)) != 0
            || listen(ls, 1) != 0
            || getsockname(ls, (struct sockaddr *)&sa, (void *)&alen) != 0
            || connect(cs, (struct sockaddr *)&sa, sizeof(sa)) != 0)
    {
        printf("probe: SO_RCVTIMEO not tried: no connection to 127.0.0.1 (errno %d)\n", errno);
        return;
    }
    tv.tv_sec = 1;
    tv.tv_usec = 0;
    errno = 0;
    set = setsockopt(cs, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    e = errno;
    if (set != 0)
    {
        printf("probe: SO_RCVTIMEO refused: setsockopt() returns %d with errno %d\n", set, e);
        close(cs);
        close(ls);
        return;
    }
    memset(&act, 0, sizeof(act));
    act.sa_handler = on_alarm;
    sigemptyset(&act.sa_mask);
    act.sa_flags = 0;
    sigaction(SIGALRM, &act, NULL);
    t0 = time(NULL);
    alarm(6);
    errno = 0;
    r = recv(cs, &c, 1, 0);
    e = errno;
    alarm(0);
    if (r < 0 && e == EINTR)
    {
        printf("probe: SO_RCVTIMEO ignored: setsockopt() returns 0, and recv() waited until the alarm after %ld s\n",
                (long)(time(NULL) - t0));
    }
    else if (r < 0 && (e == EAGAIN || e == EWOULDBLOCK || e == ETIMEDOUT))
    {
        printf("probe: SO_RCVTIMEO honoured: recv() returned %d with errno %d after %ld s\n",
                r, e, (long)(time(NULL) - t0));
    }
    else
    {
        printf("probe: SO_RCVTIMEO unclear: recv() returned %d with errno %d after %ld s\n",
                r, e, (long)(time(NULL) - t0));
    }
    close(cs);
    close(ls);
}

int main(void)
{
    probe_printf();
    probe_numeric();
    probe_in6();
    probe_clock();
    probe_tmpfile();
    probe_zone();
    printf("probe: sizeof time_t %d, long %d, off_t %d, socklen_t %d\n",
            (int)sizeof(time_t), (int)sizeof(long), (int)sizeof(off_t),
            (int)sizeof(socklen_t));
    probe_rcvtimeo();
    printf("probe: done\n");
    return 0;
}
