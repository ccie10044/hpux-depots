/*
 * recipes/nrpe/probe.c: what the recipe and hpux.patch take for granted
 * about this host, asked in one small program before the long compile.
 *
 * The recipe compiles it with the flags NRPE gets (-include hpuxc99.h,
 * -include hpux-setenv.h, the getopt.h of tools/hpux-getopt.c) and links
 * it with what NRPE is linked with: hpux-setenv.o, libhpuxgetopt.a,
 * libhpuxc99.a, libssl.a and libcrypto.a. A construct of NRPE's sources
 * that this host's headers do not have stops the build here, in the
 * first minute, and a wrong answer prints a line "probe: FAIL ...".
 *
 * It connects to nowhere (the sockets of its test of select() listen on
 * 127.0.0.1 at a port the system picks and take no connection), looks up
 * no name (the one address is asked for with AI_NUMERICHOST), writes to
 * no log and calls no function of OpenSSL that would start its random
 * number generator.
 */
#include <sys/types.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <netdb.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <signal.h>
#include <time.h>
#include <pwd.h>
#include <grp.h>
#include <limits.h>
#include <inttypes.h>
#include <getopt.h>
#include <openssl/ssl.h>
#include <openssl/crypto.h>

extern char **environ;

static int fails;

static void fail(const char *what)
{
	printf("probe: FAIL %s\n", what);
	fails++;
}

/* src/snprintf.c vasprintf(): the length first, with no buffer. */
static int count(const char *fmt, ...)
{
	va_list ap;
	int n;

	va_start(ap, fmt);
	n = vsnprintf(NULL, 0, fmt, ap);
	va_end(ap);
	return n;
}

static const char *family(int f)
{
	if (f == AF_INET)
		return "AF_INET";
	if (f == AF_INET6)
		return "AF_INET6";
	return "another family";
}

static void printf_family(void)
{
	char buf[64];
	int n;

	/* What configure asks (its "C99 vsnprintf" test), through the forced
	 * header: the answers decide whether src/snprintf.c brings its own
	 * formatter or uses this one. */
	n = count("%s %d", "hello", 42);
	printf("probe: vsnprintf(NULL, 0) counts %d (C99: 8)\n", n);
	if (n != 8)
		fail("vsnprintf with no buffer does not return the length; vasprintf() of src/snprintf.c depends on it");
	memset(buf, 'x', sizeof(buf));
	n = snprintf(buf, 3, "hello");
	buf[sizeof(buf) - 1] = '\0';
	printf("probe: snprintf into 3 bytes returns %d and leaves [%s] (C99: 5 and [he])\n", n, buf);
	if (n != 5 || strcmp(buf, "he") != 0)
		fail("snprintf does not truncate the C99 way");
	/* src/utils.c logit(): the time of a log line. */
	snprintf(buf, sizeof(buf), "[%llu]", (unsigned long long)1766700000UL);
	printf("probe: %%llu prints %s\n", buf);
	if (strcmp(buf, "[1766700000]") != 0)
		fail("%llu, the time stamp of every line in the log file");
}

static void options(void)
{
	static struct option lo[] = {
		{"host", required_argument, 0, 'H'},
		{"command", required_argument, 0, 'c'},
		{"args", required_argument, 0, 'a'},
		{"no-ssl", no_argument, 0, 'n'},
		{0, 0, 0, 0}
	};
	static char *one[] = { "probe", "-H", "127.0.0.1", "-c", "name", "-a", "x", "y", NULL };
	static char *two[] = { "probe", "--host", "127.0.0.1", "--no-ssl", NULL };
	char seen[16];
	char arg[16];
	int c, n, idx;

	/* src/check_nrpe.c process_arguments(): optind = 0, then getopt_long()
	 * until -a, whose optind says where the arguments start. The function
	 * is called a second time for a configuration file, again from 0. */
	optind = 0;
	n = 0;
	idx = 0;
	arg[0] = '\0';
	while (n < 8 && (c = getopt_long(8, one, "H:c:a:n", lo, &idx)) != -1) {
		seen[n++] = (char)c;
		if (c == 'a') {
			strncpy(arg, optarg ? optarg : "(null)", sizeof(arg) - 1);
			arg[sizeof(arg) - 1] = '\0';
			break;
		}
	}
	seen[n] = '\0';
	printf("probe: getopt_long from optind 0: options [%s], argument of -a [%s], optind %d\n", seen, arg, optind);
	if (strcmp(seen, "Hca") != 0 || strcmp(arg, "x") != 0 || optind != 7)
		fail("getopt_long as check_nrpe calls it (want [Hca], [x] and 7)");
	optind = 0;
	n = 0;
	while (n < 8 && (c = getopt_long(4, two, "H:c:a:n", lo, &idx)) != -1)
		seen[n++] = (char)c;
	seen[n] = '\0';
	printf("probe: getopt_long a second time from optind 0, long options: [%s], optind %d\n", seen, optind);
	if (strcmp(seen, "Hn") != 0 || optind != 4)
		fail("getopt_long started again with optind 0 (want [Hn] and 4)");
}

static void addresses(void)
{
	struct sockaddr_storage ss;
	struct sockaddr_in6 s6;
	struct addrinfo hints, *res, *ai;
	char host[INET6_ADDRSTRLEN + 64], serv[32], text[INET6_ADDRSTRLEN];
	socklen_t len;
	int rc, s;

	memset(&ss, 0, sizeof(ss));
	memset(&s6, 0, sizeof(s6));
	ss.ss_family = AF_INET;
	len = (socklen_t)sizeof(ss);
	printf("probe: sockaddr_storage %d bytes with ss_family, sockaddr_in6 %d bytes, socklen_t %d bytes, INET6_ADDRSTRLEN %d\n",
		(int)sizeof(ss), (int)sizeof(s6), (int)sizeof(len), (int)INET6_ADDRSTRLEN);

	/* hpux.patch, hpux_getaddrinfo(): the address in digits, with
	 * AI_NUMERICHOST. No name service is asked. First as the daemon asks
	 * with address_family=4 and check_nrpe with -4 ... */
	memset(&hints, 0, sizeof(hints));
	hints.ai_family = AF_INET;
	hints.ai_socktype = SOCK_STREAM;
	hints.ai_flags = AI_NUMERICHOST;
	res = NULL;
	rc = getaddrinfo("127.0.0.1", "15666", &hints, &res);
	if (rc != 0 || res == NULL || res->ai_family != AF_INET || res->ai_next != NULL) {
		printf("probe: getaddrinfo 127.0.0.1 with AF_INET and AI_NUMERICHOST: %s\n",
			rc != 0 ? gai_strerror(rc) : "not one AF_INET answer");
		fail("getaddrinfo for an address in digits with AF_INET and AI_NUMERICHOST");
	} else {
		printf("probe: getaddrinfo 127.0.0.1 with AF_INET and AI_NUMERICHOST: one AF_INET answer\n");
	}
	if (rc == 0 && res != NULL)
		freeaddrinfo(res);
	/* ... then with any family, which is what both do without that. */
	memset(&hints, 0, sizeof(hints));
	hints.ai_family = AF_UNSPEC;
	hints.ai_socktype = SOCK_STREAM;
	hints.ai_flags = AI_NUMERICHOST;
	res = NULL;
	rc = getaddrinfo("127.0.0.1", "15666", &hints, &res);
	if (rc != 0 || res == NULL) {
		printf("probe: getaddrinfo 127.0.0.1 with AI_NUMERICHOST: %s\n", gai_strerror(rc));
		fail("getaddrinfo for an address in digits with AI_NUMERICHOST");
	} else {
		printf("probe: getaddrinfo 127.0.0.1 with AI_NUMERICHOST:");
		for (ai = res; ai != NULL; ai = ai->ai_next)
			printf(" %s", family(ai->ai_family));
		printf("\n");
		if (res->ai_family != AF_INET)
			fail("the first answer for 127.0.0.1 is not AF_INET");
		host[0] = serv[0] = '\0';
		/* src/nrpe.c create_listener() and src/utils.c my_connect(). */
		rc = getnameinfo(res->ai_addr, res->ai_addrlen, host, sizeof(host), serv, sizeof(serv),
			NI_NUMERICHOST | NI_NUMERICSERV);
		printf("probe: getnameinfo NI_NUMERICHOST | NI_NUMERICSERV: %d [%s] [%s]\n", rc, host, serv);
		if (rc != 0 || strcmp(host, "127.0.0.1") != 0 || strcmp(serv, "15666") != 0)
			fail("getnameinfo does not give the address and the port back in digits");
		text[0] = '\0';
		if (res->ai_family == AF_INET
			&& inet_ntop(AF_INET, &((struct sockaddr_in *)res->ai_addr)->sin_addr, text, sizeof(text)) == NULL)
			text[0] = '\0';
		printf("probe: inet_ntop: [%s]\n", text);
		if (strcmp(text, "127.0.0.1") != 0)
			fail("inet_ntop of the address getaddrinfo gave");
		freeaddrinfo(res);
	}

	/* src/utils.c add_listen_addr() without server_address: no host and
	 * AI_PASSIVE. With address_family=4, which README.hpux asks for. */
	memset(&hints, 0, sizeof(hints));
	hints.ai_family = AF_INET;
	hints.ai_socktype = SOCK_STREAM;
	hints.ai_flags = AI_PASSIVE;
	res = NULL;
	rc = getaddrinfo(NULL, "15666", &hints, &res);
	if (rc != 0 || res == NULL) {
		printf("probe: getaddrinfo passive AF_INET: %s\n", gai_strerror(rc));
		fail("getaddrinfo with no host, AI_PASSIVE and AF_INET");
	} else {
		printf("probe: getaddrinfo passive AF_INET:");
		for (ai = res; ai != NULL; ai = ai->ai_next)
			printf(" %s", family(ai->ai_family));
		printf("\n");
		freeaddrinfo(res);
	}
	/* The same with AF_UNSPEC, the default of the daemon: printed, not
	 * judged. An AF_INET6 answer costs one "socket:" line in the log of
	 * a daemon without address_family=4. */
	hints.ai_family = AF_UNSPEC;
	res = NULL;
	rc = getaddrinfo(NULL, "15666", &hints, &res);
	if (rc != 0 || res == NULL) {
		printf("probe: getaddrinfo passive AF_UNSPEC: %s\n", gai_strerror(rc));
	} else {
		printf("probe: getaddrinfo passive AF_UNSPEC:");
		for (ai = res; ai != NULL; ai = ai->ai_next)
			printf(" %s", family(ai->ai_family));
		printf("\n");
		freeaddrinfo(res);
	}
	s = socket(AF_INET6, SOCK_STREAM, 0);
	if (s < 0) {
		printf("probe: socket(AF_INET6): %s\n", strerror(errno));
	} else {
		printf("probe: socket(AF_INET6): there is one\n");
		close(s);
	}
}

static volatile int terms;

static void on_term(int sig)
{
	(void)sig;
	terms++;
}

/* A child waits the way the daemon does: a listening socket on 127.0.0.1
 * at a port the system picks, a handler for SIGTERM with the given flags
 * and every signal in its mask (set_stdio_sigs), and select() on that
 * socket with no time limit (wait_for_connections). The parent sends
 * SIGTERM after a second and looks for three seconds whether the child
 * came out of select(). 1: it did, with EINTR. 0: it was still waiting,
 * and the parent ended it. -1: the test itself did not run. */
static int select_under(int flags)
{
	int ready[2];
	pid_t pid, w;
	int status, i;
	char c;
	struct timeval tv;

	if (pipe(ready) != 0)
		return -1;
	pid = fork();
	if (pid == -1) {
		close(ready[0]);
		close(ready[1]);
		return -1;
	}
	if (pid == 0) {
		struct sigaction sa;
		struct sockaddr_in sin;
		fd_set set;
		int s, rc;

		close(ready[0]);
		s = socket(AF_INET, SOCK_STREAM, 0);
		if (s < 0)
			_exit(20);
		memset(&sin, 0, sizeof(sin));
		sin.sin_family = AF_INET;
		sin.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
		sin.sin_port = 0;
		if (bind(s, (struct sockaddr *)&sin, sizeof(sin)) != 0 || listen(s, 5) != 0)
			_exit(21);
		memset(&sa, 0, sizeof(sa));
		sa.sa_handler = on_term;
		sigfillset(&sa.sa_mask);
		sa.sa_flags = flags;
		if (sigaction(SIGTERM, &sa, NULL) != 0)
			_exit(22);
		FD_ZERO(&set);
		FD_SET(s, &set);
		if (write(ready[1], "r", 1) != 1)
			_exit(23);
		close(ready[1]);
		rc = select(s + 1, &set, NULL, NULL, NULL);
		if (rc == -1 && errno == EINTR && terms == 1)
			_exit(10);
		_exit(11);
	}
	close(ready[1]);
	if (read(ready[0], &c, 1) != 1) {
		close(ready[0]);
		kill(pid, SIGKILL);
		waitpid(pid, &status, 0);
		return -1;
	}
	close(ready[0]);
	tv.tv_sec = 1;
	tv.tv_usec = 0;
	select(0, NULL, NULL, NULL, &tv);
	kill(pid, SIGTERM);
	w = 0;
	for (i = 0; i < 12; i++) {
		w = waitpid(pid, &status, WNOHANG);
		if (w == pid)
			break;
		tv.tv_sec = 0;
		tv.tv_usec = 250000;
		select(0, NULL, NULL, NULL, &tv);
	}
	if (w != pid) {
		kill(pid, SIGKILL);
		waitpid(pid, &status, 0);
		return 0;
	}
	if (WIFEXITED(status) && WEXITSTATUS(status) == 10)
		return 1;
	return -1;
}

static const char *select_word(int r)
{
	if (r == 1)
		return "interrupted (EINTR)";
	if (r == 0)
		return "started again, still waiting after 3 s";
	return "the test did not run";
}

/* src/nrpe.c: the daemon's handler for SIGTERM and SIGHUP only sets a
 * flag, which the loop of wait_for_connections() reads after select() has
 * returned. The release sets the handler with SA_NODEFER | SA_RESTART.
 * HP-UX 11.11 then starts a select() on a set of descriptors again when
 * the handler returns (it comes back with EINTR only when the set is
 * empty), and the daemon would see the signal at its next connection:
 * the first run of the recipe that reached the daemon (queue job 293)
 * waited 30 seconds for "Daemon shutdown". hpux.patch leaves SA_RESTART
 * out on HP-UX. The answer with the patch's flags is judged; the answer
 * with the release's flags is printed, and the recipe says what it
 * expects of it. */
static void interrupted_select(void)
{
	int patched, released;

	patched = select_under(SA_NODEFER);
	released = select_under(SA_NODEFER | SA_RESTART);
	printf("probe: select() on a listening socket, handler with SA_NODEFER: %s\n", select_word(patched));
	printf("probe: select() on a listening socket, handler with SA_NODEFER | SA_RESTART: %s\n", select_word(released));
	if (patched != 1)
		fail("select() on a listening socket does not come back with EINTR after a handled SIGTERM, with the flags hpux.patch gives the daemon's handler: nrpe would see SIGTERM only at its next connection");
	if (released == -1)
		fail("the test of select() with the release's flags did not run");
}

static void accounts(void)
{
	struct sigaction sa;
	struct passwd *pw;
	struct group *gr;
	int rc;

	printf("probe: uid %ld, euid %ld, gid %ld, egid %ld\n",
		(long)getuid(), (long)geteuid(), (long)getgid(), (long)getegid());
	/* config.h SETEUID(id): setresuid((uid_t)-1, id, (uid_t)-1), because
	 * this libc has no seteuid(). Called here with the id it has. */
	rc = setresuid((uid_t)-1, geteuid(), (uid_t)-1);
	printf("probe: setresuid(-1, euid, -1): %d\n", rc);
	if (rc != 0)
		fail("setresuid, which stands in for seteuid in drop_privileges()");
	pw = getpwnam("bin");
	gr = getgrnam("bin");
	if (pw == NULL || gr == NULL) {
		fail("no user bin or no group bin; the daemons of the smoke test run as bin");
	} else {
		printf("probe: user bin is uid %ld, group bin is gid %ld\n", (long)pw->pw_uid, (long)gr->gr_gid);
	}
	printf("probe: user nagios: %s; user nrpe: %s (README.hpux says the owner makes the account)\n",
		getpwnam("nagios") != NULL ? "there" : "none", getpwnam("nrpe") != NULL ? "there" : "none");

	/* src/nrpe.c set_stdio_sigs(). */
	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = SIG_IGN;
	sigfillset(&sa.sa_mask);
	sa.sa_flags = SA_NODEFER | SA_RESTART;
	rc = sigaction(SIGPIPE, &sa, NULL);
	printf("probe: sigaction with SA_NODEFER | SA_RESTART: %d\n", rc);
	if (rc != 0)
		fail("sigaction as set_stdio_sigs() calls it");
	/* src/nrpe.c wait_for_connections(). */
	printf("probe: fd_mask %d bytes, NFDBITS %d\n", (int)sizeof(fd_mask), (int)NFDBITS);
#ifdef O_NOFOLLOW
	printf("probe: O_NOFOLLOW is defined; open_log_file() uses it\n");
#else
	printf("probe: no O_NOFOLLOW; open_log_file() checks the link count and the type after the open\n");
#endif
	printf("probe: FILENAME_MAX %d, int16_t %d bytes, int32_t %d bytes, time_t %d bytes\n",
		(int)FILENAME_MAX, (int)sizeof(int16_t), (int)sizeof(int32_t), (int)sizeof(time_t));
	if (sizeof(int16_t) != 2 || sizeof(int32_t) != 4)
		fail("int16_t or int32_t, the fields of the packet");
}

static void environment(void)
{
	char name[256], line[64];
	size_t len;
	FILE *fp;
	int i, turns, status;

	/* src/utils.c clean_environ(): every name but the kept ones goes,
	 * with unsetenv() for the entry the index stands on. */
	if (setenv("NRPE_PROBE_KEEP", "1", 1) != 0 || setenv("NRPE_PROBE_DROP", "x", 1) != 0)
		fail("setenv");
	i = 0;
	turns = 0;
	while (environ[i] != NULL && turns++ < 10000) {
		len = strcspn(environ[i], "=");
		if (len == 0 || len >= sizeof(name)) {
			i++;
			continue;
		}
		memcpy(name, environ[i], len);
		name[len] = '\0';
		if (strcmp(name, "NRPE_PROBE_KEEP") == 0) {
			i++;
			continue;
		}
		unsetenv(name);
	}
	printf("probe: after the walk of clean_environ(): %s, NRPE_PROBE_DROP %s, PATH %s\n",
		environ[0] != NULL && environ[1] == NULL ? "one name left" : "not one name left",
		getenv("NRPE_PROBE_DROP") == NULL ? "gone" : "still there",
		getenv("PATH") == NULL ? "gone" : "still there");
	if (turns >= 10000 || environ[0] == NULL || environ[1] != NULL
		|| getenv("NRPE_PROBE_KEEP") == NULL || getenv("NRPE_PROBE_DROP") != NULL || getenv("PATH") != NULL)
		fail("unsetenv in the loop of clean_environ()");
	/* ... then PATH with overwrite, HOME without. */
	setenv("PATH", "/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin", 1);
	setenv("HOME", "/nonexistent", 0);
	setenv("NRPE_PROBE_KEEP", "2", 0);
	if (getenv("PATH") == NULL || getenv("HOME") == NULL || strcmp(getenv("NRPE_PROBE_KEEP"), "1") != 0)
		fail("setenv with and without overwrite");

	/* src/nrpe.c my_system_child(): the command through popen(). */
	line[0] = '\0';
	status = -1;
	fp = popen("/usr/bin/echo probe-popen", "r");
	if (fp != NULL) {
		if (fgets(line, sizeof(line), fp) == NULL)
			line[0] = '\0';
		status = pclose(fp);
	}
	line[strcspn(line, "\n")] = '\0';
	printf("probe: popen in the cleaned environment: [%s], status %d\n", line, status);
	if (strcmp(line, "probe-popen") != 0 || status == -1 || !WIFEXITED(status) || WEXITSTATUS(status) != 0)
		fail("popen of a command");
}

int main(void)
{
	printf_family();
	options();
	addresses();
	interrupted_select();
	accounts();
	/* The library the two programs are linked with. Neither call starts
	 * the random number generator. */
	printf("probe: %s\n", OpenSSL_version(OPENSSL_VERSION));
	if (TLS_server_method() == NULL || TLS_client_method() == NULL)
		fail("TLS_server_method or TLS_client_method");
	/* Last: it empties the environment. */
	environment();
	printf("probe: %d wrong\n", fails);
	printf("probe: done\n");
	return fails ? 1 : 0;
}
