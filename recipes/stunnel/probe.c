/*
 * recipes/stunnel/probe.c: what the compiler, the headers and the libc of
 * the build host give the things stunnel 5.83 and this recipe take from
 * them. The recipe compiles it with the flags of the build and runs it
 * before configure, so that a wrong guess stops the build in its first
 * minute and not after the compile.
 *
 * It opens no socket and sends nothing. The getaddrinfo() calls are the
 * ones the patched hostport2addrlist() of src/resolver.c makes for a
 * numeric address (recipes/stunnel/hpux.patch): AI_NUMERICHOST, which
 * keeps every name service out of them.
 *
 * Output: lines "probe: ..." for the log, and a last line "probe: done".
 * Exit 1 with a line "probe: FAIL ..." when
 * - setenv() and unsetenv() of recipes/stunnel/setenv.c do not do what
 *   the "setEnv" option of stunnel needs,
 * - a thread with the stack size of hpux.patch cannot be made, or cannot
 *   use most of that stack,
 * - getaddrinfo() refuses 127.0.0.1 with those hints or answers something
 *   else.
 * It does not compile when -U__ATOMIC_ACQ_REL did not take the macro
 * away, or when __hpux is not defined, and it does not compile or link
 * when the system has no gai_strerror(), freeaddrinfo() or struct
 * sockaddr_storage, which stunnel uses without a test in configure.
 */

/* config.h of stunnel says so (AC_USE_SYSTEM_EXTENSIONS of autoconf 2.72). */
#define _HPUX_ALT_XOPEN_SOCKET_API 1

/* The headers src/common.h includes without asking configure, and the ones
 * 11.11 is known to have among those it asks for: they have to compile
 * together under the flags of the build. */
#include <sys/types.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/ioctl.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <arpa/inet.h>
#include <netdb.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* src/sthreads.c, twice:
 *   #ifdef __ATOMIC_ACQ_REL
 *       if(__atomic_is_lock_free(sizeof *val, val))
 *           return __atomic_add_fetch(val, amount, __ATOMIC_ACQ_REL);
 *   #endif
 * On PA-RISC both are calls into libatomic. The recipe compiles with
 * -U__ATOMIC_ACQ_REL, and stunnel then takes CRYPTO_atomic_add(). */
#ifdef __ATOMIC_ACQ_REL
#error "__ATOMIC_ACQ_REL is still defined: src/sthreads.c would call into libatomic"
#endif
/* recipes/stunnel/hpux.patch tests __hpux in src/common.h and src/resolver.c. */
#ifndef __hpux
#error "__hpux is not defined: the two hunks of recipes/stunnel/hpux.patch would not be compiled"
#endif

/* The DEFAULT_STACK_SIZE of hpux.patch, and how much of it one frame of
 * the test thread takes. */
#define STACK 262144
#define FRAME 180000

static void def(const char *name, int is)
{
    printf("probe: %s is %s\n", name, is ? "defined" : "not defined");
}

static void fail(const char *what)
{
    printf("probe: FAIL %s\n", what);
    exit(1);
}

static void *deep(void *arg)
{
    volatile unsigned char big[FRAME];
    unsigned long sum = 0;
    size_t i;

    for (i = 0; i < sizeof big; i++)
        big[i] = (unsigned char)(i * 7 + 1);
    for (i = 0; i < sizeof big; i++)
        sum += big[i];
    *(unsigned long *)arg = sum;
    return arg;
}

/* The call of the patched src/resolver.c for one host and port. */
static void numeric(const char *host, const char *port, int passive)
{
    struct addrinfo hints, *res = NULL;
    char h[64], p[16];
    int err;

    memset(&hints, 0, sizeof hints);
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    hints.ai_protocol = IPPROTO_TCP;
    hints.ai_flags = AI_NUMERICHOST | (passive ? AI_PASSIVE : 0);
    err = getaddrinfo(host, port, &hints, &res);
    if (err != 0) {
        printf("probe: getaddrinfo(\"%s\", \"%s\", AI_NUMERICHOST%s): error %d\n",
            host, port, passive ? "|AI_PASSIVE" : "", err);
        fail("getaddrinfo() does not take a numeric address with the hints of hpux.patch");
    }
    if (res == NULL || res->ai_family != AF_INET ||
        res->ai_addrlen != sizeof(struct sockaddr_in))
        fail("getaddrinfo() answered no IPv4 address");
    /* src/network.c and src/client.c print addresses this way. */
    err = getnameinfo(res->ai_addr, res->ai_addrlen, h, sizeof h, p, sizeof p,
        NI_NUMERICHOST | NI_NUMERICSERV);
    if (err != 0) {
        printf("probe: getnameinfo(NI_NUMERICHOST|NI_NUMERICSERV): error %d\n", err);
        fail("getnameinfo() does not print the address");
    }
    printf("probe: getaddrinfo(\"%s\", \"%s\", AI_NUMERICHOST%s) is %s port %s\n",
        host, port, passive ? "|AI_PASSIVE" : "", h, p);
    if (strcmp(h, host) != 0 || strcmp(p, port) != 0)
        fail("getaddrinfo() and getnameinfo() do not give the address back");
    freeaddrinfo(res);
}

int main(void)
{
    pthread_attr_t attr;
    pthread_t th;
    unsigned long sum = 0, want = 0;
    void *ret = NULL;
    const char *v;
    long fds;
    size_t i;
    int err;

    setvbuf(stdout, (char *)0, _IOLBF, BUFSIZ);

    /* What stunnel's #ifdef lines will see. */
#ifdef __ILP32__
    def("__ILP32__ (src/common.h: 65536 bytes of thread stack without hpux.patch)", 1);
#else
    def("__ILP32__ (src/common.h: 131072 bytes of thread stack without hpux.patch)", 0);
#endif
#ifdef _XOPEN_SOURCE_EXTENDED
    def("_XOPEN_SOURCE_EXTENDED", 1);
#else
    def("_XOPEN_SOURCE_EXTENDED", 0);
#endif
#ifdef AI_ADDRCONFIG
    def("AI_ADDRCONFIG (src/resolver.c sets it for a name lookup)", 1);
#else
    def("AI_ADDRCONFIG (src/resolver.c sets it for a name lookup)", 0);
#endif
#ifdef POLLRDHUP
    def("POLLRDHUP (src/network.c: s_poll_rdhup() looks at POLLHUP without it)", 1);
#else
    def("POLLRDHUP (src/network.c: s_poll_rdhup() looks at POLLHUP without it)", 0);
#endif
#ifdef SO_REUSEPORT
    def("SO_REUSEPORT", 1);
#else
    def("SO_REUSEPORT", 0);
#endif
#ifdef SO_ORIGINAL_DST
    def("SO_ORIGINAL_DST (transparent = destination)", 1);
#else
    def("SO_ORIGINAL_DST (transparent = destination)", 0);
#endif
#ifdef IP_BINDANY
    def("IP_BINDANY (transparent = source)", 1);
#else
    def("IP_BINDANY (transparent = source)", 0);
#endif
#ifdef FIONREAD
    def("FIONREAD", 1);
#else
    def("FIONREAD", 0);
#endif
#ifdef PTHREAD_STACK_MIN
    printf("probe: PTHREAD_STACK_MIN is %ld\n", (long)PTHREAD_STACK_MIN);
#else
    def("PTHREAD_STACK_MIN", 0);
#endif
    printf("probe: sizeof(size_t) is %d, sizeof(res->ai_addrlen) is %d\n",
        (int)sizeof(size_t), (int)sizeof(((struct addrinfo *)0)->ai_addrlen));

    /* src/fd.c: max_fds=sysconf(_SC_OPEN_MAX), and
     * max_clients=max_fds>=256 ? max_fds*125/256 : (max_fds-6)/2 */
    fds = sysconf(_SC_OPEN_MAX);
    printf("probe: sysconf(_SC_OPEN_MAX) is %ld: stunnel will allow %ld clients at a time\n",
        fds, fds >= 256 ? fds * 125 / 256 : (fds - 6) / 2);

    /* setenv() and unsetenv() of recipes/stunnel/setenv.c, as the "setEnv"
     * option calls them: setenv(name, value, 1), and unsetenv(name) for an
     * empty value. */
    if (setenv("STUNNEL_PROBE", "one", 1) != 0)
        fail("setenv() of a new variable");
    v = getenv("STUNNEL_PROBE");
    if (v == NULL || strcmp(v, "one") != 0)
        fail("getenv() after setenv()");
    if (setenv("STUNNEL_PROBE", "two=2", 1) != 0)
        fail("setenv() of a variable that is set");
    v = getenv("STUNNEL_PROBE");
    if (v == NULL || strcmp(v, "two=2") != 0)
        fail("getenv() after the second setenv()");
    if (unsetenv("STUNNEL_PROBE") != 0 || getenv("STUNNEL_PROBE") != NULL)
        fail("unsetenv()");
    if (unsetenv("STUNNEL_PROBE") != 0)
        fail("unsetenv() of a variable that is not set");
    if (getenv("PATH") == NULL)
        fail("unsetenv() took PATH away too");
    printf("probe: setenv() and unsetenv() of recipes/stunnel/setenv.c work\n");

    /* A thread as src/sthreads.c makes one for a connection:
     * pthread_attr_setstacksize(&pth_attr, arg->opt->stack_size). It fills
     * and adds up one frame of FRAME bytes. */
    for (i = 0; i < FRAME; i++)
        want += (unsigned char)(i * 7 + 1);
    err = pthread_attr_init(&attr);
    if (err != 0) {
        printf("probe: pthread_attr_init: error %d (%s)\n", err, strerror(err));
        fail("pthread_attr_init()");
    }
    err = pthread_attr_setstacksize(&attr, STACK);
    if (err != 0) {
        printf("probe: pthread_attr_setstacksize(%d): error %d (%s)\n", STACK, err, strerror(err));
        fail("pthread_attr_setstacksize() with the stack size of hpux.patch");
    }
    err = pthread_create(&th, &attr, deep, &sum);
    if (err != 0) {
        printf("probe: pthread_create: error %d (%s)\n", err, strerror(err));
        fail("pthread_create() (a program linked without -lpthread gets the stubs of the libc)");
    }
    err = pthread_join(th, &ret);
    if (err != 0) {
        printf("probe: pthread_join: error %d (%s)\n", err, strerror(err));
        fail("pthread_join()");
    }
    (void)pthread_attr_destroy(&attr);
    if (ret != (void *)&sum || sum != want)
        fail("the thread did not come back with the sum of its frame");
    printf("probe: a thread with a stack of %d bytes used a frame of %d bytes\n", STACK, FRAME);

    /* "accept = 127.0.0.1:port" and "connect = 127.0.0.1:port". */
    numeric("127.0.0.1", "80", 1);
    numeric("127.0.0.1", "80", 0);

    /* Two things stunnel takes without asking configure. src/protocol.c
     * (the SOCKS client) calls the libc's gai_strerror() and freeaddrinfo()
     * by name, and src/resolver.c has "case EAI_NONAME:" without an #ifdef;
     * src/prototypes.h has a struct sockaddr_storage in its union of
     * addresses. If one of them is not there, this file does not compile
     * or link, and neither would stunnel after its whole compile. */
    {
        struct sockaddr_storage ss;
        const char *m = gai_strerror(EAI_NONAME);

        memset(&ss, 0, sizeof ss);
        printf("probe: gai_strerror(EAI_NONAME) is \"%s\", sizeof(struct sockaddr_storage) is %d\n",
            m != NULL ? m : "(null)", (int)sizeof ss);
    }

    printf("probe: done\n");
    return 0;
}
