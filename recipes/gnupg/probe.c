/*
 * recipes/gnupg/probe.c: what the compiler, the headers, the libc and the
 * build host give the things GnuPG 1.4.23 takes from them. The recipe
 * compiles it with the flags of the build (-O2 -DNO_ASM, zlib from the
 * archive-only directory) and runs it before configure, from the scratch
 * directory, so that a wrong assumption stops the build in its first
 * minute and not after the compile.
 *
 * It draws no random bytes: the one request it sends to prngd is EGD
 * command 0, "how many bits do you count", which takes nothing off the
 * count (prngd 0.9.29, serverloop.c, wait_command). It sends nothing to
 * any network address.
 *
 * Output: lines "probe: ..." and a last line "probe: done". The recipe
 * compares the lines named in its text. Exit 1 when an assumption that
 * the build cannot do without does not hold; the message says which.
 *
 * With the argument "egd" it does the count request only and prints the
 * two lines of that.
 */

/* What AC_SYS_LARGEFILE puts into config.h on this host; the recipe
 * checks config.h for it after configure. */
#define _FILE_OFFSET_BITS 64

#include <sys/types.h>
#include <sys/stat.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/mman.h>
#include <sys/utsname.h>
#include <errno.h>
#include <fcntl.h>
#include <langinfo.h>
#include <regex.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#include <zlib.h>

/* mpi/longlong.h line 96: "#if defined (__GNUC__) && !defined (NO_ASM)".
 * Without NO_ASM its __hppa section declares udiv_qrnnd as a call of
 * __udiv_qrnnd, a function that only mpi/hppa1.1/udiv-qrnnd.S has, and
 * --disable-asm leaves that file out. */
#ifndef NO_ASM
#error "compile the probe with -DNO_ASM, as the build is"
#endif
#ifndef __GNUC__
#error "the probe is for GCC"
#endif

/* The signatures of the shipped test material were made with a clock set
 * to 2026-01-01 00:01:00 UTC. gpg refuses a key or a signature from the
 * future (g10/sig-check.c, "time warp or clock problem"). */
#define MATERIAL_TIME 1767225660L

#define LOCKNAME "probe-lock-file-with-a-long-name.tmp"
#define LINKNAME "probe-lock-file-with-a-long-name.lnk"

static void fail(const char *what)
{
    printf("probe: FAIL: %s (errno %d: %s)\n", what, errno, strerror(errno));
    exit(1);
}

/* The test configure runs for "whether your system's regexp library is
 * broken", and the way g10/trustdb.c (check_regexp) uses the library. */
static void regex_checks(void)
{
    regex_t pat;
    static const char tsig[] = "<[^>]+[@.]example\\.com>$";

    if (regcomp(&pat, "foo.*bar", REG_NOSUB)
        || regexec(&pat, "foobar", 0, NULL, 0)) {
        printf("probe: FAIL: regcomp/regexec do not match foo.*bar on foobar; "
               "configure would take the regex of the archive, "
               "--disable-regex is the other way\n");
        exit(1);
    }
    regfree(&pat);
    printf("probe: regcomp and regexec pass the test of configure\n");

    if (regcomp(&pat, tsig, REG_ICASE | REG_NOSUB | REG_EXTENDED)) {
        printf("probe: FAIL: regcomp refuses %s\n", tsig);
        exit(1);
    }
    if (regexec(&pat, "Alice <alice@EXAMPLE.com>", 0, NULL, 0) != 0
        || regexec(&pat, "Bob <bob@example.invalid>", 0, NULL, 0) == 0) {
        printf("probe: FAIL: the expression of a trust signature, %s, "
               "does not sort two user ids\n", tsig);
        exit(1);
    }
    regfree(&pat);
    printf("probe: a trust signature expression matches as in trustdb.c\n");
}

/* The errors of mlock() that util/secmem.c (lock_pool) answers with the
 * warning "using insecure memory" and nothing else. For any other error
 * it calls log_error("can't lock memory"), and a gpg run that logged an
 * error ends with status 2 whatever else it did. */
static int secmem_only_warns(int e)
{
    if (e == EPERM)
        return 1;
#ifdef EAGAIN
    if (e == EAGAIN)
        return 1;
#endif
#ifdef ENOSYS
    if (e == ENOSYS)
        return 1;
#endif
#ifdef ENOMEM
    if (e == ENOMEM)
        return 1;
#endif
    return 0;
}

/* util/secmem.c, init_pool() and lock_pool(): an anonymous mapping, then
 * mlock() on it. Root may lock memory; the answer for another user is
 * EPERM and the warning "using insecure memory". The first call is the
 * test configure runs for "whether mlock is broken"; when that one fails,
 * configure defines HAVE_BROKEN_MLOCK and lock_pool() calls
 * plock(DATLOCK) and never mlock(). */
static void mlock_checks(void)
{
    long pg = sysconf(_SC_PAGESIZE);
    size_t n = 32768;
    void *pool;
    char *m;
    int configure_passes, e;

    if (pg <= 0)
        pg = 4096;
    printf("probe: page size %ld, uid %ld, euid %ld\n", pg, (long)getuid(),
           (long)geteuid());
    m = malloc(4096 + pg);
    if (!m)
        fail("malloc");
    m += (pg - ((long)m % pg));
    configure_passes = (!mlock(m, 4096) || errno == EPERM);
    if (configure_passes)
        printf("probe: the mlock test of configure passes\n");
    else
        printf("probe: the mlock test of configure fails, errno %d (%s): "
               "configure defines HAVE_BROKEN_MLOCK\n", errno,
               strerror(errno));
    n = (n + pg - 1) & ~((size_t)pg - 1);
#ifdef MAP_ANONYMOUS
    pool = mmap(0, n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS,
                -1, 0);
    if (pool == (void *)-1)
        printf("probe: mmap of an anonymous pool fails, errno %d (%s): "
               "secmem.c falls back to malloc\n", errno, strerror(errno));
    else if (mlock(pool, n)) {
        e = errno;
        printf("probe: mlock of the mapped pool fails, errno %d (%s)\n",
               e, strerror(e));
        if (configure_passes && !secmem_only_warns(e)) {
            printf("probe: FAIL: secmem.c takes that error for more than a "
                   "warning: every gpg run would print \"can't lock "
                   "memory\" and end with status 2\n");
            exit(1);
        }
    } else
        printf("probe: mlock of the mapped pool works\n");
#else
    printf("probe: no MAP_ANONYMOUS: secmem.c maps /dev/zero\n");
#endif
}

/* util/dotlock.c takes a lock with link() and a look at st_nlink, and
 * cipher/random.c locks random_seed with fcntl() and cuts it with
 * ftruncate(). Both names are longer than 14 characters, as dotlock's
 * own ".#lk<pointer>.<host>.<pid>" is. */
static void lock_checks(void)
{
    struct flock fl;
    struct stat sb;
    int fd;

    unlink(LINKNAME);
    fd = open(LOCKNAME, O_WRONLY | O_CREAT, S_IRUSR | S_IWUSR);
    if (fd == -1)
        fail("create " LOCKNAME);
    memset(&fl, 0, sizeof fl);
    fl.l_type = F_WRLCK;
    fl.l_whence = SEEK_SET;
    if (fcntl(fd, F_SETLK, &fl) == -1)
        fail("fcntl F_SETLK");
    if (write(fd, "0123456789", 10) != 10)
        fail("write");
    if (ftruncate(fd, 0))
        fail("ftruncate");
    if (lseek(fd, 0, SEEK_END) != (off_t)0)
        fail("lseek after ftruncate");
    (void)link(LOCKNAME, LINKNAME);
    if (fstat(fd, &sb))
        fail("fstat");
    if (sb.st_nlink != 2) {
        printf("probe: FAIL: after link() the file has %ld names, not 2: "
               "dotlock.c cannot lock in this directory\n", (long)sb.st_nlink);
        exit(1);
    }
    if (stat(LINKNAME, &sb))
        fail("stat " LINKNAME);
    close(fd);
    if (unlink(LINKNAME) || unlink(LOCKNAME))
        fail("unlink");
    printf("probe: fcntl lock, ftruncate and link with long names work here\n");
}

/* cipher/rndegd.c, rndegd_connect_socket(): the socket configure is told
 * with --with-egd-socket. Command 0 asks for the count and takes nothing. */
static void egd_checks(const char *name)
{
    struct sockaddr_un addr;
    struct stat sb;
    unsigned char buf[4];
    int fd, n, got;

    if (stat(name, &sb)) {
        printf("probe: FAIL: no %s (errno %d: %s): prngd is not running, "
               "and gpg has no other source of random bytes in this build\n",
               name, errno, strerror(errno));
        exit(1);
    }
    if (!S_ISSOCK(sb.st_mode)) {
        printf("probe: FAIL: %s is not a socket\n", name);
        exit(1);
    }
    if (strlen(name) + 1 >= sizeof addr.sun_path) {
        printf("probe: FAIL: %s is too long for sun_path\n", name);
        exit(1);
    }
    memset(&addr, 0, sizeof addr);
    addr.sun_family = AF_UNIX;
    strcpy(addr.sun_path, name);
    fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd == -1)
        fail("socket(AF_UNIX)");
    if (connect(fd, (struct sockaddr *)&addr, sizeof addr) == -1)
        fail("connect to the EGD socket");
    buf[0] = 0;
    if (write(fd, buf, 1) != 1)
        fail("write to the EGD socket");
    for (got = 0; got < 4; got += n) {
        n = read(fd, buf + got, 4 - got);
        if (n <= 0)
            fail("read from the EGD socket");
    }
    close(fd);
    printf("probe: %s answers the count request\n", name);
    printf("probe: prngd counts %lu bits\n",
           ((unsigned long)buf[0] << 24) | ((unsigned long)buf[1] << 16)
           | ((unsigned long)buf[2] << 8) | (unsigned long)buf[3]);
}

int main(int argc, char **argv)
{
    union { long l; char c[sizeof(long)]; } u;
    struct termios term;
    struct utsname uts;
    time_t now;
    const char *cs;

    /* "probe egd": only the count of prngd, for the smoke test, which
     * prints it before and after the one gpg run that draws from prngd. */
    if (argc > 1 && !strcmp(argv[1], "egd")) {
        egd_checks("/var/run/egd-pool");
        return 0;
    }

    /* The test of configure (acinclude.m4, GNUPG_CHECK_ENDIAN). */
    u.l = 1;
    if (u.c[sizeof(long) - 1] != 1) {
        printf("probe: FAIL: this is not a big-endian host\n");
        return 1;
    }
    printf("probe: byte order big-endian\n");

    /* include/types.h: u16, u32, and u64 from unsigned long long. */
    printf("probe: sizes short %d int %d long %d long-long %d pointer %d "
           "off_t %d time_t %d\n", (int)sizeof(unsigned short),
           (int)sizeof(unsigned int), (int)sizeof(unsigned long),
           (int)sizeof(unsigned long long), (int)sizeof(void *),
           (int)sizeof(off_t), (int)sizeof(time_t));

    printf("probe: NO_ASM is defined\n");
#ifdef __hppa
    printf("probe: __hppa is defined\n");
#else
    printf("probe: __hppa is not defined\n");
#endif
#ifdef _PA_RISC1_1
    printf("probe: _PA_RISC1_1 is defined\n");
#else
    printf("probe: _PA_RISC1_1 is not defined\n");
#endif

    now = time(NULL);
    if (now == (time_t)-1 || (long)now <= MATERIAL_TIME) {
        printf("probe: FAIL: the clock of this host says %ld, which is not "
               "after %ld (2026-01-01 00:01 UTC), the time of the shipped "
               "test signatures; gpg would refuse them as made in the "
               "future\n", (long)now, MATERIAL_TIME);
        return 1;
    }
    printf("probe: the clock is past the time of the test material\n");

    /* util/ttyio.c: the passphrase prompt switches the echo off. */
    memset(&term, 0, sizeof term);
    term.c_lflag &= ~(ECHO | ECHOE | ECHOK | ECHONL);
    if (tcgetattr(0, &term) == 0)
        printf("probe: standard input is a terminal\n");
    else
        printf("probe: tcgetattr on standard input: errno %d\n", errno);
    printf("probe: TCSAFLUSH is %d\n", (int)TCSAFLUSH);

    /* util/strgutil.c, set_native_charset(NULL). Without NLS gpg never
     * calls setlocale(), so this is the answer of the C locale. */
    cs = nl_langinfo(CODESET);
    printf("probe: nl_langinfo(CODESET) in the C locale is [%s]\n",
           cs ? cs : "(null)");

    /* util/dotlock.c writes the node name into its lock file. */
    if (uname(&uts))
        fail("uname");
    printf("probe: uname gives a node name of %d characters\n",
           (int)strlen(uts.nodename));

    printf("probe: zlib %s, header %s\n", zlibVersion(), ZLIB_VERSION);
    if (strcmp(zlibVersion(), ZLIB_VERSION)) {
        printf("probe: FAIL: the zlib header and the zlib archive differ\n");
        return 1;
    }

    regex_checks();
    mlock_checks();
    lock_checks();
    egd_checks("/var/run/egd-pool");

    printf("probe: done\n");
    return 0;
}
