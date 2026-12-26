/*
 * recipes/fping/probe.c: what the headers and the libc of the build host
 * give the things fping 5.6 takes from them. The recipe compiles it with
 * the flags of the build and runs it before configure, so that a missing
 * header, structure member or constant stops the build in its first minute
 * and with the compiler's own words.
 *
 * It opens no socket and sends nothing. The one getaddrinfo() call is the
 * call the patched add_name() of fping makes for a numeric address:
 * AI_NUMERICHOST, which keeps every name service out of it.
 *
 * Output: lines "probe: ..." for the log, and a last line "probe: done".
 * Exit 1 when getaddrinfo() refuses 127.0.0.1 with fping's hints or does
 * not answer 127.0.0.1, or when the clock cannot be read.
 */

/* config.h of fping says so (AC_USE_SYSTEM_EXTENSIONS of autoconf 2.73). */
#define _HPUX_ALT_XOPEN_SOCKET_API 1

#include <sys/types.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <netinet/in.h>
#include <netinet/in_systm.h>
#include <netinet/ip.h>
#include <netinet/ip_icmp.h>
#include <arpa/inet.h>
#include <netdb.h>
#include <sys/select.h>
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <float.h>
#include <inttypes.h>
#include <limits.h>
#include <signal.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static void def(const char *name, int is)
{
    printf("probe: %s is %s\n", name, is ? "defined" : "not defined");
}

int main(void)
{
    struct ip ip;
    struct icmp icp;
    struct sockaddr_storage ss;
    struct sockaddr_in *sin;
    struct msghdr mh;
    struct iovec iov;
    struct sigaction act;
    struct addrinfo hints, *res;
    struct timespec t0, t1;
    fd_set fds;
    socklen_t sl = sizeof(ss);
    int64_t ns;
    long n;
    int rc, i, lb;
    char buf[64];

    /* The stand-in for setlinebuf() of recipes/fping/hpux.patch, before
     * anything is written, as in fping. */
    lb = setvbuf(stdout, (char *)0, _IOLBF, BUFSIZ);

    /* What fping's #ifdef lines will see. */
#ifdef _XOPEN_SOURCE_EXTENDED
    def("_XOPEN_SOURCE_EXTENDED", 1);
#else
    def("_XOPEN_SOURCE_EXTENDED", 0);
#endif
#ifdef CLOCK_MONOTONIC
    def("CLOCK_MONOTONIC", 1);
#else
    def("CLOCK_MONOTONIC", 0);
#endif
#ifdef SO_TIMESTAMP
    def("SO_TIMESTAMP", 1);
#else
    def("SO_TIMESTAMP", 0);
#endif
#ifdef SO_TIMESTAMPNS
    def("SO_TIMESTAMPNS", 1);
#else
    def("SO_TIMESTAMPNS", 0);
#endif
#ifdef MSG_DONTWAIT
    def("MSG_DONTWAIT", 1);
#else
    def("MSG_DONTWAIT", 0);
#endif
#ifdef IP_PKTINFO
    def("IP_PKTINFO", 1);
#else
    def("IP_PKTINFO", 0);
#endif
#ifdef IP_RECVTOS
    def("IP_RECVTOS", 1);
#else
    def("IP_RECVTOS", 0);
#endif
#ifdef IP_RECVTTL
    def("IP_RECVTTL", 1);
#else
    def("IP_RECVTTL", 0);
#endif
#ifdef IP_MTU_DISCOVER
    def("IP_MTU_DISCOVER", 1);
#else
    def("IP_MTU_DISCOVER", 0);
#endif
#ifdef IP_DONTFRAG
    def("IP_DONTFRAG", 1);
#else
    def("IP_DONTFRAG", 0);
#endif
#ifdef SO_BINDTODEVICE
    def("SO_BINDTODEVICE", 1);
#else
    def("SO_BINDTODEVICE", 0);
#endif
#ifdef SO_MARK
    def("SO_MARK", 1);
#else
    def("SO_MARK", 0);
#endif
#ifdef h_errno
    def("h_errno", 1);
#else
    def("h_errno", 0);
#endif

    /* The members and constants fping.c and socket4.c name. */
    memset(&ip, 0, sizeof(ip));
    memset(&icp, 0, sizeof(icp));
    memset(&ss, 0, sizeof(ss));
    memset(&mh, 0, sizeof(mh));
    memset(&act, 0, sizeof(act));
    iov.iov_base = buf;
    iov.iov_len = sizeof(buf);
    mh.msg_name = &ss;
    mh.msg_namelen = sl;
    mh.msg_iov = &iov;
    mh.msg_iovlen = 1;
    act.sa_flags = SA_RESTART;
    sigemptyset(&act.sa_mask);
    FD_ZERO(&fds);
    FD_SET(0, &fds);
    n = ip.ip_tos + ip.ip_ttl + ip.ip_hl + ip.ip_p + (long)ip.ip_dst.s_addr;
    n += icp.icmp_type + icp.icmp_code + icp.icmp_id + icp.icmp_seq + icp.icmp_cksum;
    n += (long)icp.icmp_otime + (long)icp.icmp_rtime + (long)icp.icmp_ttime;
    n += (long)icp.icmp_dun.id_ts.its_otime + (long)icp.icmp_dun.id_ts.its_rtime
        + (long)icp.icmp_dun.id_ts.its_ttime;
    n += (long)mh.msg_iovlen - 1 + FD_ISSET(1, &fds) + ss.ss_family + act.sa_flags - SA_RESTART;
    /* Named outside "#ifdef IPV6" too: fping.h, format_numeric_addr() and
     * addr_cmp(). <netinet/in.h> of HP-UX brings <netinet/in6.h>. */
    n += (long)sizeof(((struct sockaddr_in6 *)&ss)->sin6_addr) - (long)sizeof(struct in6_addr);
    printf("probe: AF_INET %d AF_INET6 %d INET6_ADDRSTRLEN %d, sizeof struct sockaddr_in %d, struct sockaddr_in6 %d\n",
        AF_INET, AF_INET6, INET6_ADDRSTRLEN, (int)sizeof(struct sockaddr_in),
        (int)sizeof(struct sockaddr_in6));
    printf("probe: ICMP_ECHO %d ECHOREPLY %d TSTAMP %d TSTAMPREPLY %d UNREACH %d SOURCEQUENCH %d REDIRECT %d TIMXCEED %d PARAMPROB %d MINLEN %d\n",
        ICMP_ECHO, ICMP_ECHOREPLY, ICMP_TSTAMP, ICMP_TSTAMPREPLY, ICMP_UNREACH,
        ICMP_SOURCEQUENCH, ICMP_REDIRECT, ICMP_TIMXCEED, ICMP_PARAMPROB, ICMP_MINLEN);
    printf("probe: IPPROTO_IP %d IPPROTO_ICMP %d IP_TOS %d IP_TTL %d SOL_SOCKET %d O_NONBLOCK %d F_GETFL %d F_SETFL %d\n",
        IPPROTO_IP, IPPROTO_ICMP, IP_TOS, IP_TTL, SOL_SOCKET, O_NONBLOCK, F_GETFL, F_SETFL);
    printf("probe: sizeof struct ip %d, struct icmp %d, struct sockaddr_storage %d, socklen_t %d, struct msghdr %d, int64_t %d, FD_SETSIZE %d, zero %ld\n",
        (int)sizeof(ip), (int)sizeof(icp), (int)sizeof(ss), (int)sizeof(sl),
        (int)sizeof(mh), (int)sizeof(ns), (int)FD_SETSIZE, n);

    /* The stand-in for seteuid() of hpux.patch. Three times -1 changes no
     * id; the call shows that setresuid() is declared and links. */
    rc = setresuid((uid_t)-1, (uid_t)-1, (uid_t)-1);
    printf("probe: setvbuf(_IOLBF) returned %d, setresuid(-1, -1, -1) returned %d\n", lb, rc);
    printf("probe: random() gave %ld, PRId64 prints %" PRId64 "\n", (long)(random() & 0), (int64_t)1234567890123LL);

    /* The clock fping measures with here, and the size of its steps. */
    if (clock_gettime(CLOCK_REALTIME, &t0) != 0) {
        printf("probe: clock_gettime(CLOCK_REALTIME): %s\n", strerror(errno));
        return 1;
    }
    t1 = t0;
    for (i = 0; i < 2000000; i++) {
        if (clock_gettime(CLOCK_REALTIME, &t1) != 0)
            break;
        if (t1.tv_sec != t0.tv_sec || t1.tv_nsec != t0.tv_nsec)
            break;
    }
    ns = ((int64_t)t1.tv_sec - (int64_t)t0.tv_sec) * 1000000000 + (t1.tv_nsec - t0.tv_nsec);
    printf("probe: CLOCK_REALTIME moved by %" PRId64 " ns after %d more readings\n", ns, i + 1);

    /* add_name() of the patched fping.c, for a numeric address. */
    memset(&hints, 0, sizeof(hints));
    hints.ai_flags = AI_NUMERICHOST;
    hints.ai_socktype = SOCK_RAW;
    hints.ai_family = AF_INET;
    hints.ai_protocol = IPPROTO_ICMP;
    res = 0;
    rc = getaddrinfo("127.0.0.1", NULL, &hints, &res);
    if (rc != 0) {
        printf("probe: getaddrinfo(127.0.0.1, AI_NUMERICHOST, SOCK_RAW, IPPROTO_ICMP) failed: %d %s\n",
            rc, gai_strerror(rc));
        return 1;
    }
    if (res == 0 || res->ai_family != AF_INET || res->ai_addr == 0) {
        printf("probe: getaddrinfo(127.0.0.1) gave no AF_INET address\n");
        return 1;
    }
    sin = (struct sockaddr_in *)res->ai_addr;
    buf[0] = '\0';
    if (inet_ntop(AF_INET, &sin->sin_addr, buf, sizeof(buf)) == NULL)
        printf("probe: inet_ntop: %s\n", strerror(errno));
    printf("probe: getaddrinfo numeric: family %d, socktype %d, protocol %d, addrlen %d, address %s\n",
        res->ai_family, res->ai_socktype, res->ai_protocol, (int)res->ai_addrlen, buf);
    if (strcmp(buf, "127.0.0.1") != 0)
        return 1;
    buf[0] = '\0';
    rc = getnameinfo(res->ai_addr, res->ai_addrlen, buf, sizeof(buf), NULL, 0, NI_NUMERICHOST);
    printf("probe: getnameinfo NI_NUMERICHOST: %d %s\n", rc, rc == 0 ? buf : gai_strerror(rc));
    freeaddrinfo(res);
    if (rc != 0 || strcmp(buf, "127.0.0.1") != 0)
        return 1;

    printf("probe: done\n");
    return 0;
}
