/*
 * recipes/mutt/probe.c: what the compiler, the headers and the libc of the
 * build host give the things Mutt 2.5.0 and recipes/mutt/hpux.patch take
 * from them. The recipe compiles it with the flags of the build (the
 * printf names of tools/hpuxc99.h forced in, libhpuxc99.a and the GNU
 * libiconv archive linked) and runs it before configure, so that a wrong
 * guess stops the build in its first minute and not after the compile.
 *
 * It asks no name service: the getaddrinfo() calls are the ones the
 * patched raw_socket_open() makes first, with AI_NUMERICHOST, for the
 * address 127.0.0.1. It opens no connection. It writes one file, lock.tmp,
 * in the directory it is started in, and removes it.
 *
 * Output: lines "probe: ..." for the log, and a last line "probe: done".
 * Exit 1 with a line "probe: FAIL ..." when
 * - <stdint.h> (the compiler's, or the stand-in of the recipe) does not
 *   give uint32_t of 4 bytes, uint64_t of 8 and intptr_t of the size of a
 *   pointer (md5.h, sha1.h, mutt_random.c),
 * - strtoimax() and strtoumax() of <inttypes.h> do not convert the largest
 *   64-bit numbers, do not stop at the first character that is no digit,
 *   or do not set errno to ERANGE for a number that is too large
 *   (hpux.patch, lib.c: mutt_atoll() and mutt_atoull()),
 * - snprintf() and vsnprintf() do not return the C99 length for a buffer
 *   that is too small, or do not end the string (buffer.c
 *   mutt_buffer_printf() and safe_asprintf.c grow their buffer by that
 *   return value; Mutt has no configure test for it), or do not print
 *   %lld and %zu,
 * - regcomp("foo.*bar", REG_NOSUB) and regexec() of "foobar" do not
 *   answer 0: the test of configure.ac (mutt_cv_regex_broken) that decides
 *   between the regex of the libc and the old GNU one in the archive,
 * - getaddrinfo() refuses "127.0.0.1" and port "25" with AI_NUMERICHOST
 *   and AF_INET, or answers another address (hpux.patch, mutt_socket.c),
 * - iswprint(L'a') is false or wcwidth(L'a') is not 1 in the C locale
 *   (mbyte.c, curs_lib.c),
 * - iconv_open("UTF-8", "ISO-8859-1") fails, 0xE9 does not become C3 A9,
 *   or the call that only resets the state, iconv(cd, 0, 0, &ob, &obl),
 *   does not return 0 (charset.c and rfc2047.c make that call; the libc's
 *   iconv() faults on it, which is why the build links GNU libiconv),
 * - fcntl(F_SETLK) does not lock and unlock a file in the scratch
 *   directory (mx.c mx_lock_file()),
 * - setgid(getgid()) fails (dotlock.c, which is compiled with USE_SETGID
 *   and calls SETEGID at every start: that is setegid() where configure
 *   finds one and setgid() where it does not. The libc of 11.11 has no
 *   setegid(): the first run of the recipe, queue job 301, ended at the
 *   link of this file, which called it. build.sh checks that config.h
 *   leaves HAVE_SETEGID undefined).
 * It does not compile when __hpux is not defined (hpux.patch would then
 * change nothing), or without AI_NUMERICHOST.
 *
 * Six lines only report, and the recipe prints them into README.hpux or
 * the log:
 *   probe: sizeof ...                     time_t of 4 bytes: dates end in
 *                                         January 2038
 *   probe: _SC_HOST_NAME_MAX ...          defined or not (hpux.patch,
 *                                         getdomain.c)
 *   probe: getaddrinfo AF_UNSPEC ...      what the first call of the
 *                                         patch answers while use_ipv6 is
 *                                         set, which is Mutt's default
 *   probe: /dev/urandom ...               Mutt's own generator
 *                                         (mutt_random.c) takes its seed
 *                                         from the clock and the process
 *                                         ids without it
 *   probe: nl_langinfo(CODESET) ...       what $charset becomes in the C
 *                                         locale
 *   probe: uname nodename ...             the name Mutt starts from when
 *                                         "hostname" is not set
 */

/* config.h of Mutt says so (AC_USE_SYSTEM_EXTENSIONS). */
#define _HPUX_ALT_XOPEN_SOCKET_API 1

#ifndef __hpux
# error "recipes/mutt/probe.c is for HP-UX: __hpux is not defined, and hpux.patch would change nothing"
#endif

#include <sys/types.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <netdb.h>
#include <errno.h>
#include <fcntl.h>
#include <langinfo.h>
#include <locale.h>
#include <regex.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <wchar.h>
#include <wctype.h>
#include <stdint.h>
#include <inttypes.h>
#include <iconv.h>

static int failed = 0;

static void fail(const char *what)
{
    printf("probe: FAIL %s\n", what);
    failed = 1;
}

/* safe_asprintf.c and buffer.c: one vsnprintf() into a buffer that is too
 * small, and the length it reports. */
static int vlen(char *buf, size_t size, const char *fmt, ...)
{
    va_list ap;
    int n;

    va_start(ap, fmt);
    n = vsnprintf(buf, size, fmt, ap);
    va_end(ap);
    return n;
}

static void check_types(void)
{
    printf("probe: sizeof int %d long %d long long %d pointer %d time_t %d off_t %d size_t %d\n",
           (int) sizeof(int), (int) sizeof(long), (int) sizeof(long long),
           (int) sizeof(void *), (int) sizeof(time_t), (int) sizeof(off_t),
           (int) sizeof(size_t));
    printf("probe: sizeof uint32_t %d uint64_t %d intptr_t %d intmax_t %d\n",
           (int) sizeof(uint32_t), (int) sizeof(uint64_t),
           (int) sizeof(intptr_t), (int) sizeof(intmax_t));
    if (sizeof(uint32_t) != 4 || sizeof(uint64_t) != 8 ||
        sizeof(intptr_t) != sizeof(void *))
        fail("<stdint.h> does not give uint32_t of 4 bytes, uint64_t of 8 and intptr_t of a pointer's size");
    if (sizeof(intmax_t) < 8)
        fail("intmax_t has fewer than 64 bits, so strtoimax() cannot stand in for strtoll()");
}

/* hpux.patch, lib.c: what mutt_atoll() and mutt_atoull() get. */
static void check_strto(void)
{
    char *e = NULL;
    intmax_t s;
    uintmax_t u;

    errno = 0;
    s = strtoimax("9223372036854775807", &e, 10);
    if (s != (intmax_t) 9223372036854775807LL || errno != 0 || e == NULL || *e != '\0')
        fail("strtoimax() does not convert 9223372036854775807");
    errno = 0;
    e = NULL;
    s = strtoimax("-42 rest", &e, 10);
    if (s != -42 || errno != 0 || e == NULL || strcmp(e, " rest") != 0)
        fail("strtoimax() does not stop at the first character that is no digit");
    errno = 0;
    s = strtoimax("99999999999999999999", &e, 10);
    if (errno != ERANGE)
        fail("strtoimax() does not set errno to ERANGE for 99999999999999999999");
    errno = 0;
    e = NULL;
    u = strtoumax("18446744073709551615", &e, 10);
    if (u != (uintmax_t) 18446744073709551615ULL || errno != 0 || e == NULL || *e != '\0')
        fail("strtoumax() does not convert 18446744073709551615");
    errno = 0;
    u = strtoumax("99999999999999999999", &e, 10);
    if (errno != ERANGE)
        fail("strtoumax() does not set errno to ERANGE for 99999999999999999999");
    printf("probe: strtoimax() and strtoumax() of <inttypes.h> convert 64-bit numbers\n");
}

static void check_printf(void)
{
    char buf[32];
    int n;

    memset(buf, 'x', sizeof(buf));
    n = snprintf(buf, 4, "%s", "abcdefgh");
    printf("probe: snprintf(buf, 4, \"abcdefgh\") returns %d and writes [%.8s]\n", n, buf);
    if (n != 8 || strcmp(buf, "abc") != 0)
        fail("snprintf() does not return the C99 length for a buffer that is too small");
    memset(buf, 'x', sizeof(buf));
    n = vlen(buf, 4, "%s-%d", "abcdefgh", 12);
    if (n != 11 || strcmp(buf, "abc") != 0)
        fail("vsnprintf() does not return the C99 length for a buffer that is too small");
    n = vlen(buf, sizeof(buf), "%lld/%zu", 1234567890123LL, (size_t) 4096);
    printf("probe: vsnprintf(\"%%lld/%%zu\") writes [%s]\n", buf);
    if (n != 18 || strcmp(buf, "1234567890123/4096") != 0)
        fail("vsnprintf() does not print %lld and %zu");
}

/* configure.ac, mutt_cv_regex_broken: the same two calls. */
static void check_regex(void)
{
    regex_t blah;
    int rc;

    rc = regcomp(&blah, "foo.*bar", REG_NOSUB);
    if (rc == 0)
        rc = regexec(&blah, "foobar", 0, NULL, 0) ? 2 : 0;
    printf("probe: regcomp(\"foo.*bar\", REG_NOSUB) and regexec(\"foobar\"): %s\n",
           rc == 0 ? "match" : (rc == 2 ? "no match" : "regcomp failed"));
    if (rc != 0)
        fail("the regcomp() of the libc fails the test of configure.ac (mutt_cv_regex_broken)");
}

/* hpux.patch, mutt_socket.c: the first getaddrinfo() call. */
static int numeric(int family, const char *label)
{
    struct addrinfo hints, *res = NULL;
    char host[64];
    int err, port = 0;

    memset(&hints, 0, sizeof(hints));
    hints.ai_family = family;
    hints.ai_socktype = SOCK_STREAM;
    hints.ai_flags = AI_NUMERICHOST;
    err = getaddrinfo("127.0.0.1", "25", &hints, &res);
    if (err != 0)
    {
        printf("probe: getaddrinfo %s (\"127.0.0.1\", \"25\", AI_NUMERICHOST): error %d (%s)\n",
               label, err, gai_strerror(err));
        return 0;
    }
    host[0] = '\0';
    if (res != NULL && res->ai_family == AF_INET && res->ai_addr != NULL)
    {
        struct sockaddr_in *sin = (struct sockaddr_in *) res->ai_addr;

        strncpy(host, inet_ntoa(sin->sin_addr), sizeof(host) - 1);
        host[sizeof(host) - 1] = '\0';
        port = ntohs(sin->sin_port);
    }
    printf("probe: getaddrinfo %s (\"127.0.0.1\", \"25\", AI_NUMERICHOST) is [%s] port %d\n",
           label, host, port);
    if (res != NULL)
        freeaddrinfo(res);
    return strcmp(host, "127.0.0.1") == 0 && port == 25;
}

static void check_locale(void)
{
    const char *loc = setlocale(LC_ALL, "");
    const char *cs;
    int w;

    printf("probe: setlocale(LC_ALL, \"\") is [%s]\n", loc ? loc : "(null)");
    cs = nl_langinfo(CODESET);
    printf("probe: nl_langinfo(CODESET) is [%s]\n", cs ? cs : "(null)");
    w = wcwidth(L'a');
    printf("probe: iswprint(L'a') is %s, wcwidth(L'a') is %d\n",
           iswprint(L'a') ? "true" : "false", w);
    if (!iswprint(L'a') || w != 1)
        fail("iswprint() or wcwidth() is wrong for the letter a in the C locale");
}

static void check_iconv(void)
{
    iconv_t cd;
    char in[2], out[8];
    char *ib = in, *ob = out;
    size_t ibl = 1, obl = sizeof(out), r;

#ifdef _LIBICONV_VERSION
    printf("probe: <iconv.h> is GNU libiconv %d.%d\n",
           _LIBICONV_VERSION >> 8, _LIBICONV_VERSION & 0xff);
#else
    fail("<iconv.h> is not the header of GNU libiconv (no _LIBICONV_VERSION)");
#endif
    in[0] = (char) 0xe9;
    in[1] = '\0';
    cd = iconv_open("UTF-8", "ISO-8859-1");
    if (cd == (iconv_t) -1)
    {
        fail("iconv_open(\"UTF-8\", \"ISO-8859-1\") fails");
        return;
    }
    r = iconv(cd, &ib, &ibl, &ob, &obl);
    if (r == (size_t) -1 || obl != sizeof(out) - 2 ||
        (unsigned char) out[0] != 0xc3 || (unsigned char) out[1] != 0xa9)
        fail("iconv() does not turn the ISO-8859-1 byte E9 into the UTF-8 bytes C3 A9");
    /* charset.c mutt_convert_string() and rfc2047.c: reset the state and
     * write what the state still holds. */
    r = iconv(cd, 0, 0, &ob, &obl);
    printf("probe: iconv(cd, 0, 0, &ob, &obl) returns %ld\n", (long) r);
    if (r != 0)
        fail("the iconv() call that resets the state does not return 0");
    iconv_close(cd);
}

/* mx.c mx_lock_file(): F_SETLK for the whole file, then F_UNLCK. */
static void check_lock(void)
{
    struct flock lck;
    int fd;

    fd = open("lock.tmp", O_RDWR | O_CREAT | O_EXCL, 0600);
    if (fd < 0)
    {
        printf("probe: open lock.tmp: %s\n", strerror(errno));
        fail("no scratch file lock.tmp in the directory of the probe");
        return;
    }
    memset(&lck, 0, sizeof(lck));
    lck.l_type = F_WRLCK;
    lck.l_whence = SEEK_SET;
    if (fcntl(fd, F_SETLK, &lck) != 0)
    {
        printf("probe: fcntl(F_SETLK, F_WRLCK): %s\n", strerror(errno));
        fail("fcntl() does not lock a file in the scratch directory");
    }
    lck.l_type = F_UNLCK;
    if (fcntl(fd, F_SETLK, &lck) != 0)
        fail("fcntl() does not unlock the file");
    close(fd);
    if (unlink("lock.tmp") != 0)
        fail("lock.tmp could not be removed");
    printf("probe: fcntl(F_SETLK) locks and unlocks a file in the scratch directory\n");
}

int main(void)
{
    struct utsname uts;
    int fd;

    check_types();
    check_strto();
    check_printf();
    check_regex();

#ifdef _SC_HOST_NAME_MAX
    printf("probe: _SC_HOST_NAME_MAX is defined, sysconf() answers %ld\n",
           (long) sysconf(_SC_HOST_NAME_MAX));
#else
    printf("probe: _SC_HOST_NAME_MAX is not defined, hpux.patch gives getdomain.c the length 256\n");
#endif

    if (!numeric(AF_INET, "AF_INET"))
        fail("getaddrinfo() does not take a numeric address with the hints of hpux.patch");
    if (!numeric(AF_UNSPEC, "AF_UNSPEC"))
        printf("probe: with use_ipv6 set (the default) the patched call falls through to the plain getaddrinfo()\n");

    fd = open("/dev/urandom", O_RDONLY);
    printf("probe: /dev/urandom %s\n", fd >= 0 ? "opens" : "does not open");
    if (fd >= 0)
        close(fd);

    check_locale();
    check_iconv();
    check_lock();

    if (setgid(getgid()) != 0)
    {
        printf("probe: setgid(getgid()): %s\n", strerror(errno));
        fail("setgid() to the real group fails");
    }
    else
        printf("probe: setgid(getgid()) returns 0\n");

    if (uname(&uts) < 0)
        printf("probe: uname() fails: %s\n", strerror(errno));
    else
        printf("probe: uname nodename is [%s]\n", uts.nodename);

    if (failed)
        return 1;
    printf("probe: done\n");
    return 0;
}
