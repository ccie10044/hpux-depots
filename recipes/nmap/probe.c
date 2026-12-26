/*
 * recipes/nmap/probe.c: what the recipe and hpux.patch take for granted
 * about HP-UX 11.11, asked before hours of compiling. Compiled with the
 * flags of the C part of the build (libhpuxc99, the compatibility headers,
 * the static OpenSSL, -lnm).
 *
 * Every line begins with "probe: ". A line with FAIL ends the recipe. A line
 * with "seen:" is for the log: the build does not depend on the answer, and
 * the comment beside it says who would like to know.
 *
 * It opens sockets on 127.0.0.1 only. It opens no raw socket and no DLPI
 * device, and gives getaddrinfo() an address in digits with AI_NUMERICHOST.
 */
#include <sys/types.h>
#include <sys/param.h>
#include <sys/time.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/ioctl.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <net/if.h>
#include <netdb.h>
#include <poll.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/mib.h>
#include <openssl/ssl.h>
#include <openssl/crypto.h>

int get_physical_stat(nmapi_phystat *, unsigned int *);

static int bad;

static void
want(int ok, const char *what)
{
	printf("probe: %s: %s\n", what, ok ? "yes" : "FAIL");
	if (!ok)
		bad = 1;
}

static void
nothing(int sig)
{
	(void)sig;
}

/* A child that lives a second. select() on a descriptor that stays silent
   waits meanwhile; what does it return when SIGCHLD is caught? */
static int
select_under(int flags, int *err)
{
	struct sigaction sa, old;
	struct timeval tv;
	fd_set r;
	int p[2], n;
	pid_t pid;

	if (pipe(p) < 0)
		return (-2);
	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = nothing;
	sigemptyset(&sa.sa_mask);
	sa.sa_flags = flags;
	sigaction(SIGCHLD, &sa, &old);
	pid = fork();
	if (pid == 0) {
		sleep(1);
		_exit(0);
	}
	FD_ZERO(&r);
	FD_SET(p[0], &r);
	tv.tv_sec = 4;
	tv.tv_usec = 0;
	errno = 0;
	n = select(p[0] + 1, &r, NULL, NULL, &tv);
	*err = errno;
	while (waitpid(pid, NULL, 0) < 0 && errno == EINTR)
		;
	sigaction(SIGCHLD, &old, NULL);
	close(p[0]);
	close(p[1]);
	return (n);
}

/* A TCP port of 127.0.0.1 nobody listens on: bound, asked for its number,
   closed again. */
static int
freeport(struct sockaddr_in *sin)
{
	socklen_t len = sizeof(*sin);
	int s = socket(AF_INET, SOCK_STREAM, 0);

	memset(sin, 0, sizeof(*sin));
	sin->sin_family = AF_INET;
	sin->sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	if (s < 0 || bind(s, (struct sockaddr *)sin, sizeof(*sin)) < 0 ||
	    getsockname(s, (struct sockaddr *)sin, &len) < 0)
		return (-1);
	close(s);
	return (0);
}

/* What scan_engine_connect.cc and nsock do for a closed port: a connect()
   that does not wait, then select() or poll(), then SO_ERROR. */
static void
refused(int with_poll)
{
	struct sockaddr_in sin;
	struct timeval tv;
	struct pollfd pf;
	fd_set r, w, x;
	socklen_t len;
	int s, rc, e, n, so = 0;

	if (freeport(&sin) < 0 || (s = socket(AF_INET, SOCK_STREAM, 0)) < 0) {
		want(0, "a socket on 127.0.0.1");
		return;
	}
	fcntl(s, F_SETFL, fcntl(s, F_GETFL, 0) | O_NONBLOCK);
	errno = 0;
	rc = connect(s, (struct sockaddr *)&sin, sizeof(sin));
	e = errno;
	if (rc < 0 && e == ECONNREFUSED) {
		printf("probe: seen: connect() to a closed port fails at once with ECONNREFUSED\n");
		close(s);
		return;
	}
	if (with_poll) {
		pf.fd = s;
		pf.events = POLLIN | POLLOUT;
		pf.revents = 0;
		n = poll(&pf, 1, 5000);
		printf("probe: seen: poll() on it returns %d, revents 0x%x\n", n, (unsigned)pf.revents);
	} else {
		FD_ZERO(&r);
		FD_ZERO(&w);
		FD_ZERO(&x);
		FD_SET(s, &r);
		FD_SET(s, &w);
		FD_SET(s, &x);
		tv.tv_sec = 5;
		tv.tv_usec = 0;
		n = select(s + 1, &r, &w, &x, &tv);
		printf("probe: seen: select() on it returns %d (read %d, write %d, except %d)\n",
		    n, FD_ISSET(s, &r) != 0, FD_ISSET(s, &w) != 0, FD_ISSET(s, &x) != 0);
	}
	len = sizeof(so);
	if (getsockopt(s, SOL_SOCKET, SO_ERROR, (char *)&so, &len) < 0)
		so = -errno;
	printf("probe: seen: connect() to a closed port, errno %d, then SO_ERROR %d (ECONNREFUSED is %d)\n",
	    e, so, ECONNREFUSED);
	want(n > 0 && so == ECONNREFUSED, with_poll ?
	    "poll() and SO_ERROR report a refused connection" :
	    "select() and SO_ERROR report a refused connection");
	close(s);
}

static void
libnm(void)
{
	struct nmparms parms;
	nmapi_phystat *st;
	unsigned int len;
	int fd, i, n = 0;

	if ((fd = open_mib("/dev/ip", O_RDONLY, 0, NM_ASYNC_OFF)) < 0) {
		printf("probe: seen: open_mib: errno %d\n", errno);
		return;
	}
	len = sizeof(n);
	parms.objid = ID_ifNumber;
	parms.buffer = (void *)&n;
	parms.len = (void *)&len;
	i = get_mib_info(fd, &parms);
	close_mib(fd);
	printf("probe: seen: get_mib_info(ID_ifNumber) returns %d, %d interfaces\n", i, n);
	if (i < 0 || n < 1 || n > 1000 || (st = calloc(n, sizeof(*st))) == NULL)
		return;
	len = n * sizeof(*st);
	i = get_physical_stat(st, &len);
	printf("probe: seen: get_physical_stat returns %d\n", i);
	for (i = 0; i < n; i++)
		printf("probe: seen: interface [%.16s] index %d mtu %d, hardware address of %d bytes\n",
		    st[i].nm_device, (int)st[i].if_entry.ifIndex,
		    (int)st[i].if_entry.ifMtu,
		    (int)st[i].if_entry.ifPhysAddress.o_length);
	free(st);
}

/* The list libdnet's intf.c starts from. */
static void
interfaces(void)
{
	struct ifconf ifc;
	struct ifreq *ifr, one;
	static char buf[8192];
	int s = socket(AF_INET, SOCK_DGRAM, 0), n = 0, lo = 0;
	char *p;

	memset(&ifc, 0, sizeof(ifc));
	ifc.ifc_len = sizeof(buf);
	ifc.ifc_buf = (caddr_t)buf;
	if (s < 0 || ioctl(s, SIOCGIFCONF, (caddr_t)&ifc) < 0) {
		printf("probe: seen: SIOCGIFCONF: errno %d\n", errno);
		return;
	}
	for (p = buf; p + sizeof(*ifr) <= buf + ifc.ifc_len; p += sizeof(*ifr)) {
		ifr = (struct ifreq *)p;
		memset(&one, 0, sizeof(one));
		strncpy(one.ifr_name, ifr->ifr_name, sizeof(one.ifr_name) - 1);
		if (ioctl(s, SIOCGIFFLAGS, (caddr_t)&one) < 0)
			one.ifr_flags = 0;
		printf("probe: seen: SIOCGIFCONF names %.16s, flags 0x%x\n",
		    ifr->ifr_name, (unsigned)one.ifr_flags & 0xffff);
		n++;
		if (strncmp(ifr->ifr_name, "lo0", 4) == 0)
			lo = 1;
	}
	close(s);
	printf("probe: seen: SIOCGIFCONF: %d names, lo0 %s\n", n, lo ? "among them" : "not among them");
}

int
main(void)
{
	char b[256], host[NI_MAXHOST];
	struct addrinfo hints, *ai = NULL;
	struct sockaddr_storage ss;
	struct timespec ts;
	struct timeval t0, t1, tv;
	struct rlimit rl;
	struct tm *tm;
	time_t zero = 0;
	int n, e;
	long ms;

	setvbuf(stdout, NULL, _IONBF, 0);
	alarm(100);
	printf("probe: seen: sizes: long %d, pointer %d, time_t %d, off_t %d, size_t %d, sockaddr_storage %d, sockaddr_in6 %d\n",
	    (int)sizeof(long), (int)sizeof(void *), (int)sizeof(time_t),
	    (int)sizeof(off_t), (int)sizeof(size_t),
	    (int)sizeof(struct sockaddr_storage), (int)sizeof(struct sockaddr_in6));

	/* nbase_str.c takes the return value of vsnprintf() as C99 has it. */
	n = snprintf(b, 4, "%s", "abcdef");
	want(n == 6 && strcmp(b, "abc") == 0, "snprintf() cuts and returns the whole length");
	snprintf(b, sizeof(b), "%zu %llu %hhu %lld", (size_t)7,
	    12345678901234ULL, (unsigned char)200, -5LL);
	want(strcmp(b, "7 12345678901234 200 -5") == 0, "snprintf() knows %zu, %llu, %hhu and %lld");

	/* nbase_misc.c and nmap.cc after hpux.patch. */
	want(__builtin_isfinite(1.0) && !__builtin_isfinite(HUGE_VAL), "__builtin_isfinite()");

	/* nbase_usleep() of hpux.patch is nanosleep(). */
	ts.tv_sec = 1;
	ts.tv_nsec = 100000000;
	gettimeofday(&t0, NULL);
	n = nanosleep(&ts, NULL);
	gettimeofday(&t1, NULL);
	ms = (t1.tv_sec - t0.tv_sec) * 1000 + (t1.tv_usec - t0.tv_usec) / 1000;
	want(n == 0 && ms >= 1000 && ms < 10000, "nanosleep() of 1.1 seconds");
	errno = 0;
	n = usleep(1000000);
	e = errno;
	printf("probe: seen: usleep(1000000) of the libc returns %d, errno %d (hpux.patch does not use it)\n", n, e);
	/* ncat_listen.c gave select() such a timeout; hpux.patch divides it. */
	tv.tv_sec = 0;
	tv.tv_usec = 1100000;
	errno = 0;
	n = select(0, NULL, NULL, NULL, &tv);
	e = errno;
	printf("probe: seen: select() with a tv_usec of 1100000 returns %d, errno %d\n", n, e);

	/* luaconf.h after hpux.patch leaves these to Lua. */
	printf("probe: seen: strtod(\"0x1p4\") of the libc gives %g\n", strtod("0x1p4", NULL));
	tm = gmtime(&zero);
	b[0] = '\0';
	if (tm != NULL)
		strftime(b, sizeof(b), "%Y-%m-%d %H:%M:%S", tm);
	want(strcmp(b, "1970-01-01 00:00:00") == 0, "strftime() for the date of a scan");

	/* setenv_portable() of hpux.patch. */
	want(putenv((char *)"NMAP_PROBE_WORD=set") == 0 && getenv("NMAP_PROBE_WORD") != NULL &&
	    strcmp(getenv("NMAP_PROBE_WORD"), "set") == 0, "putenv()");

	/* resolve_numeric() and canonicalize_address(). */
	memset(&hints, 0, sizeof(hints));
	hints.ai_family = AF_UNSPEC;
	hints.ai_socktype = SOCK_DGRAM;
	hints.ai_flags = AI_NUMERICHOST;
	n = getaddrinfo("127.0.0.1", NULL, &hints, &ai);
	want(n == 0 && ai != NULL && ai->ai_family == AF_INET, "getaddrinfo(\"127.0.0.1\", AI_NUMERICHOST)");
	if (n == 0 && ai != NULL) {
		memset(&ss, 0, sizeof(ss));
		memcpy(&ss, ai->ai_addr, ai->ai_addrlen);
		want(ss.ss_family == AF_INET, "ss_family of a sockaddr_storage");
		/* netutil.cc gives the size of the storage and not of the
		   address. */
		n = getnameinfo((struct sockaddr *)&ss, sizeof(ss), host, sizeof(host), NULL, 0, NI_NUMERICHOST);
		printf("probe: seen: getnameinfo() with the length of a sockaddr_storage returns %d\n", n);
		n = getnameinfo((struct sockaddr *)&ss, sizeof(struct sockaddr_in), host, sizeof(host), NULL, 0, NI_NUMERICHOST);
		want(n == 0 && strcmp(host, "127.0.0.1") == 0, "getnameinfo(NI_NUMERICHOST)");
		freeaddrinfo(ai);
	}
	/* nse_nsock.cc goes on to a real lookup only for EAI_NONAME. */
	ai = NULL;
	n = getaddrinfo("not-a-number", NULL, &hints, &ai);
	printf("probe: seen: getaddrinfo(\"not-a-number\", AI_NUMERICHOST) returns %d (EAI_NONAME is %d)\n", n, EAI_NONAME);
	want(n != 0, "AI_NUMERICHOST refuses a name");

	errno = 0;
	n = socket(AF_INET6, SOCK_STREAM, 0);
	printf("probe: seen: socket(AF_INET6) returns %d, errno %d\n", n, errno);

	/* ncat's netexec() leaves its loop when SIGCHLD ends the select(). */
	n = select_under(0, &e);
	want(n == -1 && e == EINTR, "select() ends with EINTR under a handler without SA_RESTART");
	n = select_under(SA_RESTART, &e);
	printf("probe: seen: select() under a handler with SA_RESTART returns %d, errno %d (0: it waited on)\n", n, e);

	refused(0);
	refused(1);

	if (getrlimit(RLIMIT_NOFILE, &rl) == 0)
		printf("probe: seen: descriptors: soft %ld, hard %ld, FD_SETSIZE %d\n",
		    (long)rl.rlim_cur, (long)rl.rlim_max, (int)FD_SETSIZE);

	interfaces();
	libnm();

	/* The static archives link. Neither call starts the generator. */
	printf("probe: seen: %s\n", OpenSSL_version(OPENSSL_VERSION));
	want(TLS_client_method() != NULL && OpenSSL_version_num() == OPENSSL_VERSION_NUMBER,
	    "libssl and libcrypto are those of the headers");

	printf("probe: done%s\n", bad ? " with failures" : "");
	return (bad);
}
