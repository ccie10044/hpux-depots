/*
 * recipes/monplugins/probe.c: what the Monitoring Plugins take for granted
 * and nobody has seen on HP-UX 11.11. build.sh compiles it with the flags of
 * the build and runs it before configure.
 *
 * One line "probe: ..." for each question; a line "probe: FAIL ..." and the
 * exit status 1 when an answer is not the one the build or the smoke test
 * needs; "probe: done" is the last line. The formats are copied from the
 * sources: a format that reads nothing gives a plugin that answers UNKNOWN,
 * or worse, one that reports zero.
 *
 * With -DPROBE_DHCP_HEADERS only the headers of plugins-root/check_dhcp.c
 * are compiled, by themselves, as that file has them (hpux.patch changes one
 * of them).
 *
 * With -DPROBE_LIBS it is another program: the headers of libcurl, uriparser
 * and Net-SNMP the way check_curl.c and check_snmp.c include them, and one
 * link with the three static libraries. It asks each for its version and
 * uriparser for the parts of one URL. It makes no request, and nothing in it
 * starts OpenSSL's random generator.
 */
/* What configure writes into config.h for this system. */
#define _FILE_OFFSET_BITS 64
#define _HPUX_ALT_XOPEN_SOCKET_API 1

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <unistd.h>
#include <sys/types.h>
#include <sys/time.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>

#ifdef PROBE_DHCP_HEADERS

#include <ctype.h>
#include <sys/ioctl.h>
#include <fcntl.h>
#include <netdb.h>
#include <net/if.h>
#include <signal.h>
#include <stropts.h>
#include <sys/poll.h>
#include <sys/dlpi.h>

static struct strbuf ctl = { 16, 0, NULL };
int probe_dhcp_headers(void);
int probe_dhcp_headers(void)
{
	dl_info_req_t info;
	dl_bind_req_t bind_req;
	dl_phys_addr_req_t phys;
	int flags = 0;

	info.dl_primitive = DL_INFO_REQ;
	bind_req.dl_primitive = DL_BIND_REQ;
	phys.dl_primitive = DL_PHYS_ADDR_REQ;
	phys.dl_addr_type = DL_CURR_PHYS_ADDR;
	ctl.len = (int)(info.dl_primitive + bind_req.dl_primitive + phys.dl_primitive);
	return getmsg(-1, &ctl, NULL, &flags) + putmsg(-1, &ctl, NULL, 0);
}

#elif defined(PROBE_LIBS)

#include <inttypes.h>
#include <netdb.h>
#include "curl/curl.h"
#include "uriparser/Uri.h"

/* plugins/check_snmp.d/config.h has these four lines. */
#define u_char  unsigned char
#define u_long  unsigned long
#define u_short unsigned short
#define u_int   unsigned int
#include <net-snmp/net-snmp-config.h>
#include <net-snmp/net-snmp-includes.h>
#include <net-snmp/library/snmp.h>
#include <net-snmp/session_api.h>
#include <net-snmp/library/parse.h>
#include <net-snmp/library/keytools.h>
#include <net-snmp/library/snmp_api.h>
#include <net-snmp/definitions.h>
#include <net-snmp/library/asn1.h>
#include <net-snmp/mib_api.h>
#include <net-snmp/library/snmp_impl.h>

/* What check_curl and check_snmp call, so that the link has to find it. */
typedef void (*any_function)(void);
static any_function volatile wanted[] = {
	(any_function)curl_global_init,   (any_function)curl_easy_init,
	(any_function)curl_easy_setopt,   (any_function)curl_easy_perform,
	(any_function)curl_easy_getinfo,  (any_function)curl_slist_append,
	(any_function)init_snmp,          (any_function)snmp_sess_init,
	(any_function)snmp_open,          (any_function)snmp_synch_response,
	(any_function)snmp_parse_oid,     (any_function)snprint_objid,
	(any_function)snmp_pdu_create,    (any_function)generate_Ku,
};

int main(void)
{
	static const char url[] = "http://127.0.0.1:8080/a/b?c=d";
	UriParserStateA state;
	UriUriA uri;
	size_t i, n = 0;
	int rc;

	for (i = 0; i < sizeof(wanted) / sizeof(wanted[0]); i++)
		if (wanted[i] != NULL)
			n++;
	printf("probe: %d functions of libcurl and libnetsnmp\n", (int)n);
	printf("probe: libcurl: %s\n", curl_version());
	printf("probe: Net-SNMP: %s\n", netsnmp_get_version());
	printf("probe: privacy: DES %d, AES %d, AES192 %d, AES256 %d numbers\n",
	    (int)OID_LENGTH(usmDESPrivProtocol), (int)OID_LENGTH(usmAESPrivProtocol),
	    (int)OID_LENGTH(usmAES192PrivProtocol), (int)OID_LENGTH(usmAES256PrivProtocol));
	state.uri = &uri;
	rc = uriParseUriA(&state, url);
	if (rc != URI_SUCCESS) {
		printf("probe: FAIL uriParseUriA: %d\n", rc);
		return 1;
	}
	printf("probe: uriparser: host %.*s, port %.*s, an IPv4 address: %s\n",
	    (int)(uri.hostText.afterLast - uri.hostText.first), uri.hostText.first,
	    (int)(uri.portText.afterLast - uri.portText.first), uri.portText.first,
	    uri.hostData.ip4 != NULL ? "yes" : "no");
	uriFreeUriMembersA(&uri);
	printf("probe: done\n");
	return 0;
}

#else

#include <inttypes.h>
#include <math.h>
#include <float.h>
#include <time.h>
#include <netdb.h>
#include <stdint.h>
#include <utmpx.h>
#include <sys/un.h>
#include <net/if.h>
#include <netinet/in_systm.h>
#include <netinet/ip.h>
#include <netinet/ip6.h>
#include <netinet/ip_icmp.h>
#include <netinet/icmp6.h>

#ifndef INFINITY
# define INFINITY (__builtin_inff())
# define OWN_INFINITY "the compiler's"
#else
# define OWN_INFINITY "of <math.h>"
#endif

static int bad;

static void ask(int ok, const char *what)
{
	if (ok) {
		printf("probe: %s\n", what);
	} else {
		printf("probe: FAIL %s\n", what);
		bad = 1;
	}
	fflush(stdout);
}

/* lib/perfdata.c, lib/thresholds.c and plugins/utils.c: numbers of 64 bits. */
static void numbers(void)
{
	char buf[128];
	char *end = NULL;
	uint64_t u = 113636278272ULL;
	int64_t s;

	ask(sizeof(off_t) == 8, "off_t has 8 bytes");
	ask(sizeof(uint64_t) == 8 && sizeof(uintmax_t) == 8 && sizeof(long) == 4,
	    "uint64_t and uintmax_t have 8 bytes, long has 4");
	snprintf(buf, sizeof(buf), "%" PRIu64 " %" PRId64 " %llu", u, -(int64_t)u,
	    (unsigned long long)u);
	ask(strcmp(buf, "113636278272 -113636278272 113636278272") == 0,
	    "snprintf with PRIu64, PRId64 and %llu");
	snprintf(buf, sizeof(buf), "%zu %.3f %02d", sizeof(int), 1.5, 7);
	ask(strcmp(buf, "4 1.500 07") == 0, "snprintf with %zu, %.3f and %02d");
	ask(snprintf(buf, 4, "%s", "abcdefg") == 7, "snprintf returns the full length");
	errno = 0;
	s = strtoll("3221225472x", &end, 10);
	ask(s == 3221225472LL && end != NULL && *end == 'x' && errno == 0,
	    "strtoll (strtoimax of <inttypes.h>) reads 3221225472");
	ask(strtoull("18446744073709551615", NULL, 10) == 18446744073709551615ULL,
	    "strtoull (strtoumax of <inttypes.h>) reads 2^64-1");
	ask(strtod("4999999999", &end) == 4999999999.0 && *end == '\0', "strtod reads 4999999999");
	end = strndup("abcdef", 3);
	ask(end != NULL && strcmp(end, "abc") == 0, "strndup of recipes/monplugins/strndup.c");
	ask(strnlen("abcdef", 3) == 3 && strnlen("ab", 3) == 2,
	    "strnlen of recipes/monplugins/strndup.c");
	ask(SIZE_MAX == 4294967295U && UINT64_MAX == 18446744073709551615ULL,
	    "SIZE_MAX and UINT64_MAX of <stdint.h>");
}

/* The formats of the plugins that read what a program prints. The lines are
   the ones the programs of this host print. */
static void formats(void)
{
	/* check_swap.d/swap.c: SWAP_FORMAT, two double. */
	static const char swapline[] =
	    "dev          3072       0    3072    0%       0       -    1  /dev/vg00/lvol2\n";
	static const char swaphead1[] =
	    "             Mb      Mb      Mb   PCT  START/      Mb\n";
	static const char swaphead2[] =
	    "TYPE      AVAIL    USED    FREE  USED   LIMIT RESERVE  PRI  NAME\n";
	/* check_procs.c: PS_FORMAT and PS_VARLIST. */
	static const char psline[] =
	    "S          0  1234     1     420  0.02 mpsleeptest     /scratch/a/x/mpsleeptest 300\n";
	/* uptime, against which the test compares check_load. */
	static const char upline[] =
	    "  7:10am  up 4 days, 18:44,  0 users,  load average: 1.53, 1.49, 1.15\n";
	/* check_ping.c. */
	static const char lossline[] =
	    "2 packets transmitted, 2 packets received, 0% packet loss\n";
	static const char tripline[] = "round-trip (ms)  min/avg/max = 0/3/7\n";
	double total = -1, avail = -1, a = -1, b = -1, c = -1;
	char state[8], prog[64];
	int uid = -1, vsz = -1, pos = 0, n, loss = -1, match = 0;
	pid_t pid = -1, ppid = -1;
	float pcpu = -1, rta = -1;

	n = sscanf(swapline, "%*s %lf %*d %lf", &total, &avail);
	printf("probe: swapinfo line: %d values, %.0f and %.0f\n", n, total, avail);
	ask(n == 2 && total == 3072 && avail == 3072, "sscanf reads a line of swapinfo -dfm");
	ask(sscanf(swaphead1, "%*s %lf %*d %lf", &total, &avail) < 1 &&
	    sscanf(swaphead2, "%*s %lf %*d %lf", &total, &avail) < 1,
	    "sscanf reads nothing from the two headings of swapinfo");

	state[0] = prog[0] = '\0';
	n = sscanf(psline, "%s %d %d %d %d %f %s %n", state, &uid, &pid, &ppid, &vsz,
	    &pcpu, prog, &pos);
	printf("probe: ps line: %d values, uid %d pid %d ppid %d vsz %d cpu %.2f prog %s, the arguments at %d\n",
	    n, uid, (int)pid, (int)ppid, vsz, pcpu, prog, pos);
	ask(n == 7 && strcmp(state, "S") == 0 && uid == 0 && pid == 1234 && ppid == 1 &&
	    vsz == 420 && pcpu > 0.019 && pcpu < 0.021 && strcmp(prog, "mpsleeptest") == 0 &&
	    pos > 0 && pos < (int)sizeof(psline) &&
	    strncmp(psline + pos, "/scratch/a/x/mpsleeptest 300", 28) == 0,
	    "sscanf reads a line of ps -eo");

	n = sscanf(upline, "%*[^l]load average: %lf, %lf, %lf", &a, &b, &c);
	ask(n == 3 && a > 1.52 && a < 1.54 && b > 1.48 && b < 1.50 && c > 1.14 && c < 1.16,
	    "sscanf reads the load average of uptime");

	n = sscanf(lossline, "%*d packets transmitted, %*d packets received, %d%% packet loss%n",
	    &loss, &match);
	ask(n == 1 && loss == 0 && match > 0, "sscanf reads the packet loss of ping");
	match = 0;
	n = sscanf(tripline, "round-trip (ms) min/avg/max = %*f/%f/%*f%n", &rta, &match);
	ask(n == 1 && rta > 2.9 && rta < 3.1 && match > 0, "sscanf reads the round trip of ping");
}

/* np_net_connect() copies a path into sun_path; hpux.patch takes its size. */
static void sizes(void)
{
	volatile double rtmin = INFINITY;
	unsigned int tdiff = 250;

	printf("probe: sun_path has %d bytes\n",
	    (int)sizeof(((struct sockaddr_un *)0)->sun_path));
	ask(sizeof(((struct sockaddr_un *)0)->sun_path) >= 64, "sun_path has 64 bytes or more");
	ask((double)tdiff < rtmin, "a time is less than INFINITY (" OWN_INFINITY ")");
	printf("probe: struct ip has %d bytes, struct icmp %d, struct icmp6_hdr %d\n",
	    (int)sizeof(struct ip), (int)sizeof(struct icmp), (int)sizeof(struct icmp6_hdr));
	ask(sizeof(struct ip) == 20, "struct ip has 20 bytes");
#ifdef _SC_NPROCESSORS_ONLN
	printf("probe: _SC_NPROCESSORS_ONLN is there and gives %ld\n", sysconf(_SC_NPROCESSORS_ONLN));
#else
	printf("probe: no _SC_NPROCESSORS_ONLN\n");
#endif
#ifdef SO_TIMESTAMP
	printf("probe: SO_TIMESTAMP is defined\n");
#else
	printf("probe: no SO_TIMESTAMP\n");
#endif
}

/* check_icmp.c send_icmp_ping() and recvfrom_wto(): sendmsg() to an address
   in msg_name, select(), and recvmsg() that fills in the sender. Here with
   UDP on 127.0.0.1, which needs no raw socket. */
static void messages(void)
{
	struct sockaddr_in here;
	struct sockaddr_storage from;
	struct msghdr hdr;
	struct iovec iov;
	struct timeval to;
	fd_set rd;
	socklen_t len = sizeof(here);
	char text[] = "sixteen letters.";
	char buf[64];
	int in, out, n;

	in = socket(AF_INET, SOCK_DGRAM, 0);
	out = socket(AF_INET, SOCK_DGRAM, 0);
	memset(&here, 0, sizeof(here));
	here.sin_family = AF_INET;
	here.sin_addr.s_addr = inet_addr("127.0.0.1");
	if (in < 0 || out < 0 || bind(in, (struct sockaddr *)&here, sizeof(here)) != 0 ||
	    getsockname(in, (struct sockaddr *)&here, &len) != 0) {
		ask(0, "two UDP sockets, one of them bound to 127.0.0.1");
		return;
	}
	memset(&iov, 0, sizeof(iov));
	iov.iov_base = text;
	iov.iov_len = 16;
	memset(&hdr, 0, sizeof(hdr));
	hdr.msg_name = (struct sockaddr *)&here;
	hdr.msg_namelen = sizeof(here);
	hdr.msg_iov = &iov;
	hdr.msg_iovlen = 1;
	errno = 0;
	n = sendmsg(out, &hdr, 0);
	if (n != 16)
		printf("probe: sendmsg: %d, %s\n", n, strerror(errno));
	ask(n == 16, "sendmsg to 127.0.0.1");
	FD_ZERO(&rd);
	FD_SET(in, &rd);
	to.tv_sec = 5;
	to.tv_usec = 0;
	n = select(in + 1, &rd, NULL, NULL, &to);
	ask(n == 1, "select reports the datagram");
	if (n != 1)
		return;
	memset(&iov, 0, sizeof(iov));
	iov.iov_base = buf;
	iov.iov_len = sizeof(buf);
	memset(&hdr, 0, sizeof(hdr));
	memset(&from, 0, sizeof(from));
	hdr.msg_name = (struct sockaddr *)&from;
	hdr.msg_namelen = sizeof(from);
	hdr.msg_iov = &iov;
	hdr.msg_iovlen = 1;
	n = recvmsg(in, &hdr, 0);
	ask(n == 16 && memcmp(buf, text, 16) == 0, "recvmsg returns the 16 bytes");
	ask(from.ss_family == AF_INET &&
	    ((struct sockaddr_in *)&from)->sin_addr.s_addr == inet_addr("127.0.0.1"),
	    "recvmsg fills in the sender's address");
	close(in);
	close(out);
}

/* hpux.patch asks getaddrinfo() for an address in digits with AI_NUMERICHOST,
   for the plugins and for check_curl (AI_CANONNAME as well). All of these are
   numbers; no name is looked up. */
static int address(int family, int flags, char *text, size_t size)
{
	struct addrinfo hints, *res = NULL;
	int rc;

	memset(&hints, 0, sizeof(hints));
	hints.ai_family = family;
	hints.ai_socktype = SOCK_STREAM;
	hints.ai_protocol = IPPROTO_TCP;
	hints.ai_flags = flags;
	text[0] = '\0';
	rc = getaddrinfo("127.0.0.1", "80", &hints, &res);
	if (rc != 0)
		return rc;
	if (res->ai_family == AF_INET)
		snprintf(text, size, "%s", inet_ntoa(((struct sockaddr_in *)res->ai_addr)->sin_addr));
	else
		snprintf(text, size, "family %d", res->ai_family);
	freeaddrinfo(res);
	return 0;
}

static void addresses(void)
{
	char text[64];
	int rc, s;

#ifdef AI_NUMERICHOST
	printf("probe: AI_NUMERICHOST is defined\n");
	rc = address(AF_INET, AI_NUMERICHOST, text, sizeof(text));
	printf("probe: 127.0.0.1 with AF_INET and AI_NUMERICHOST: %d [%s]\n", rc, text);
	ask(rc == 0 && strcmp(text, "127.0.0.1") == 0, "getaddrinfo reads 127.0.0.1 as an IPv4 address");
	rc = address(AF_INET, AI_NUMERICHOST | AI_CANONNAME, text, sizeof(text));
	ask(rc == 0 && strcmp(text, "127.0.0.1") == 0, "the same with AI_CANONNAME");
	rc = address(AF_INET6, AI_NUMERICHOST, text, sizeof(text));
	printf("probe: 127.0.0.1 with AF_INET6 and AI_NUMERICHOST: %d [%s]\n", rc, text);
	ask(rc != 0, "getaddrinfo does not take 127.0.0.1 for an IPv6 address");
#else
	/* gnulib's <netdb.h> then has a number of its own for the plugins, which
	   this getaddrinfo() may turn down; hpux.patch asks again without it. */
	printf("probe: no AI_NUMERICHOST\n");
	rc = address(AF_INET, 0, text, sizeof(text));
	ask(rc == 0 && strcmp(text, "127.0.0.1") == 0, "getaddrinfo reads 127.0.0.1 as an IPv4 address");
#endif
	s = socket(AF_INET6, SOCK_STREAM, 0);
	printf("probe: socket(AF_INET6): %s\n", s < 0 ? strerror(errno) : "there is one");
	if (s >= 0)
		close(s);
}

/* check_users.d/users.c counts these; sslutils.c prints a date this way. */
static void system_calls(void)
{
	struct utmpx *u;
	int users = 0, records = 0;
	time_t t = 0;
	char buf[100];

	setutxent();
	while ((u = getutxent()) != NULL) {
		records++;
		if (u->ut_type == USER_PROCESS)
			users++;
	}
	endutxent();
	printf("probe: utmpx has %d records, %d of them a user's\n", records, users);
	ask(records > 0, "getutxent reads records");
	buf[0] = '\0';
	strftime(buf, sizeof(buf), "%c %z", gmtime(&t));
	printf("probe: strftime with %%c %%z: [%s]\n", buf);
}

int main(void)
{
	numbers();
	formats();
	sizes();
	messages();
	addresses();
	system_calls();
	printf("probe: done\n");
	return bad;
}

#endif
