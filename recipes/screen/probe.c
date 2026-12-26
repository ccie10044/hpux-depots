/*
 * recipes/screen/probe.c: the questions GNU Screen's sources (with
 * hpux.patch) put to HP-UX 11.11, asked before the compile with the flags
 * of the build.
 *
 *   probe checks <scratch directory>
 *   probe window
 *
 * "checks" prints one line per question:
 *   probe: ok <question>
 *   probe: FAIL <question>: <what came back>
 *   probe: note <something the recipe only wants to have in its log>
 * and "probe: done" last. It makes one socket in the scratch directory and
 * removes it, and one pseudo-terminal pair of its own. Every child it makes
 * has an alarm, and so has the probe.
 *
 * "window" prints one line about the terminal on its standard input. The
 * smoke test runs it inside a window of the staged screen.
 */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE 1
#endif
#ifndef _HPUX_ALT_XOPEN_SOCKET_API
#define _HPUX_ALT_XOPEN_SOCKET_API 1
#endif

#include <sys/types.h>
#include <sys/param.h>
#include <sys/time.h>
#include <sys/stat.h>
#include <sys/ioctl.h>
#include <sys/file.h>
#include <sys/wait.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <sys/un.h>
#include <errno.h>
#include <fcntl.h>
#include <langinfo.h>
#include <locale.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stropts.h>
#include <termios.h>
#include <unistd.h>

#include "hpux-compat.h"

/* As in termcap.c and termcap.h of Screen: no curses header is included. */
extern int tgetent(char *, char *);
extern int tgetnum(char *);
extern char *tgetstr(char *, char **);

#ifdef CMSG_SPACE
#define HAD_CMSG_SPACE "yes"
#else
#define HAD_CMSG_SPACE "no"
#endif
/* What hpux.patch and socket.c make of it when the macros are missing. */
#ifndef _CMSG_DATA_ALIGN
#define _CMSG_DATA_ALIGN(n) (((n) + sizeof(long) - 1) & ~(sizeof(long) - 1))
#endif
#ifndef CMSG_LEN
#define CMSG_LEN(length) ((_CMSG_DATA_ALIGN(sizeof(struct cmsghdr))) + (length))
#endif
#ifndef CMSG_SPACE
#define CMSG_SPACE(length) ((_CMSG_DATA_ALIGN(sizeof(struct cmsghdr))) + (_CMSG_DATA_ALIGN(length)))
#endif

static void good(const char *what)
{
	printf("probe: ok %s\n", what);
	fflush(stdout);
}

static void bad(const char *what, const char *got)
{
	printf("probe: FAIL %s: %s (errno %d, %s)\n", what, got, errno, strerror(errno));
	fflush(stdout);
}

static void check(const char *what, int is_good, const char *got)
{
	if (is_good)
		good(what);
	else
		bad(what, got);
}

static void onchld(int sig)
{
	(void)sig;
}

static void compat(void)
{
	char b[8];
	char *p;
	struct timeval a, z;
	long ms;

	memset(b, 'x', sizeof(b));
	check("strlcpy cuts and returns the whole length",
	      strlcpy(b, "abcdefghij", 5) == 10 && strcmp(b, "abcd") == 0 && b[5] == 'x', b);
	memset(b, 'x', sizeof(b));
	strcpy(b, "ab");
	check("strlcat cuts and returns the whole length",
	      strlcat(b, "cdefgh", 5) == 8 && strcmp(b, "abcd") == 0 && b[5] == 'x', b);
	memset(b, 'x', sizeof(b));
	strcpy(b, "ab");
	check("strlcat with room, and with none",
	      strlcat(b, "c", 8) == 3 && strcmp(b, "abc") == 0 &&
	      strlcat(b, "de", 2) == 4 && strcmp(b, "abc") == 0, b);
	p = strndup("abcdef", 3);
	check("strndup", p != NULL && strcmp(p, "abc") == 0, p ? p : "NULL");
	check("setenv sets, keeps and replaces",
	      setenv("PROBE_NAME_LONG", "one", 0) == 0 && setenv("PROBE_NAME_LONG", "two", 0) == 0 &&
	      strcmp(getenv("PROBE_NAME_LONG"), "one") == 0 &&
	      setenv("PROBE_NAME_LONG", "three", 1) == 0 &&
	      strcmp(getenv("PROBE_NAME_LONG"), "three") == 0, "another value");
	check("unsetenv takes the name away",
	      unsetenv("PROBE_NAME_LONG") == 0 && getenv("PROBE_NAME_LONG") == NULL, "still there");
	strcpy(b, "secret");
	explicit_bzero(b, sizeof(b));
	check("explicit_bzero", b[0] == 0 && b[7] == 0, "not cleared");
	check("seteuid and setegid of the same ids",
	      seteuid(geteuid()) == 0 && setegid(getegid()) == 0, "refused");
	gettimeofday(&a, NULL);
	hpux_msleep(1200);
	gettimeofday(&z, NULL);
	ms = (z.tv_sec - a.tv_sec) * 1000 + (z.tv_usec - a.tv_usec) / 1000;
	snprintf(b, sizeof(b), "%ld", ms);
	check("hpux_msleep(1200) sleeps more than a second", ms >= 1100 && ms < 20000, b);
}

/*
 * The socket of a session: bind() and connect() with the length Screen
 * gives (the path and two bytes), and the mode, which is where Screen keeps
 * whether somebody is attached.
 */
static void sockets(const char *dir)
{
	struct sockaddr_un a;
	struct stat st;
	char path[200];
	char got[80];
	int s, c, n;
	socklen_t len;

	snprintf(got, sizeof(got), "%d", (int)sizeof(a.sun_path));
	check("sun_path has 92 bytes or more", sizeof(a.sun_path) >= 92, got);
	printf("probe: note sun_path has %s bytes\n", got);
	snprintf(path, sizeof(path), "%s/probe-socket-name", dir);
	memset(&a, 0, sizeof(a));
	a.sun_family = AF_UNIX;
	strncpy(a.sun_path, path, sizeof(a.sun_path) - 1);
	unlink(path);
	s = socket(AF_UNIX, SOCK_STREAM, 0);
	if (s == -1 || bind(s, (struct sockaddr *)&a, strlen(path) + 2) == -1 || listen(s, 5) == -1) {
		bad("a socket in the scratch directory", "no listener");
		return;
	}
	n = stat(path, &st);
	check("the socket has the name it was given", n == 0 && S_ISSOCK(st.st_mode), "no socket there");
	n = chmod(path, 0600) == 0 && stat(path, &st) == 0 && (st.st_mode & 0777) == 0600 &&
	    chmod(path, 0700) == 0 && stat(path, &st) == 0 && (st.st_mode & 0777) == 0700;
	check("chmod of a socket between 600 and 700", n, "another mode");
	c = socket(AF_UNIX, SOCK_STREAM, 0);
	n = connect(c, (struct sockaddr *)&a, strlen(path) + 2);
	check("connect to it", n == 0, "refused");
	len = sizeof(a);
	n = accept(s, (struct sockaddr *)&a, &len);
	check("accept with the length of a sockaddr_un", n >= 0, "failed");
	close(n);
	close(c);
	close(s);
	c = socket(AF_UNIX, SOCK_STREAM, 0);
	memset(&a, 0, sizeof(a));
	a.sun_family = AF_UNIX;
	strncpy(a.sun_path, path, sizeof(a.sun_path) - 1);
	n = connect(c, (struct sockaddr *)&a, strlen(path) + 2);
	check("connect to a socket nobody listens on is refused", n == -1, "it connected");
	close(c);
	unlink(path);
}

/* What goes on between SendAttachMsg() and ReceiveMsg(): only a note. */
static void passing(void)
{
	int sv[2], fd = -1;
	struct msghdr msg;
	struct iovec iov;
	struct cmsghdr *cmsg;
	char byte = 'x';
	char out[CMSG_SPACE(sizeof(int))] __attribute__((aligned(8)));
	char in[1024] __attribute__((aligned(8)));
	struct stat st;

	printf("probe: note CMSG_SPACE in the headers: %s\n", HAD_CMSG_SPACE);
	if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == -1) {
		printf("probe: note no socketpair: %s\n", strerror(errno));
		return;
	}
	memset(&msg, 0, sizeof(msg));
	memset(out, 0, sizeof(out));
	memset(in, 0, sizeof(in));
	iov.iov_base = &byte;
	iov.iov_len = 1;
	msg.msg_iov = &iov;
	msg.msg_iovlen = 1;
	msg.msg_control = out;
	msg.msg_controllen = sizeof(out);
	cmsg = CMSG_FIRSTHDR(&msg);
	cmsg->cmsg_level = SOL_SOCKET;
	cmsg->cmsg_type = SCM_RIGHTS;
	cmsg->cmsg_len = CMSG_LEN(sizeof(int));
	memcpy(CMSG_DATA(cmsg), &sv[0], sizeof(int));
	msg.msg_controllen = cmsg->cmsg_len;
	if (sendmsg(sv[0], &msg, 0) == -1) {
		printf("probe: note sendmsg of a descriptor: %s\n", strerror(errno));
		return;
	}
	msg.msg_control = in;
	msg.msg_controllen = sizeof(in);
	msg.msg_flags = 0;
	if (recvmsg(sv[1], &msg, 0) != 1) {
		printf("probe: note recvmsg of a descriptor: %s\n", strerror(errno));
		return;
	}
	cmsg = CMSG_FIRSTHDR(&msg);
	if (msg.msg_controllen != 0 && cmsg != NULL && cmsg->cmsg_type == SCM_RIGHTS)
		memcpy(&fd, CMSG_DATA(cmsg), sizeof(int));
	printf("probe: note a descriptor over a socket: controllen %d, usable %s\n",
	       (int)msg.msg_controllen, fd > sv[1] && fstat(fd, &st) == 0 ? "yes" : "no");
	close(sv[0]);
	close(sv[1]);
	if (fd != -1)
		close(fd);
}

static void say(int fd, const char *what)
{
	char b[200];

	snprintf(b, sizeof(b), "%s: %s; ", what, strerror(errno));
	(void)write(fd, b, strlen(b));
}

/* The child of ForkWindow(), in the same order. "out" gets what failed. */
static void child(const char *name, int slave, int master, int out)
{
	struct termios t;
	struct winsize w;
	int fd, tty;

	alarm(30);
	if (setsid() == -1)
		say(out, "setsid");
	close(0);
	fd = open(name, O_RDWR);
	if (fd != 0) {
		say(out, "open of the slave as descriptor 0");
		_exit(1);
	}
	close(slave);
	if (ioctl(0, I_PUSH, "ptem") == -1)
		say(out, "I_PUSH ptem");
	if (ioctl(0, I_PUSH, "ldterm") == -1)
		say(out, "I_PUSH ldterm");
	if (tcsetpgrp(0, getpid()) == -1)
		say(out, "tcsetpgrp");
	close(master);
	if (tcgetattr(0, &t) == -1)
		say(out, "tcgetattr");
	t.c_iflag &= ~ISTRIP;
	t.c_iflag |= ICRNL;
	t.c_oflag |= OPOST | ONLCR;
	t.c_lflag |= ISIG | ICANON;
	t.c_lflag &= ~ECHO;
	t.c_cc[VINTR] = 3;
	cfsetospeed(&t, B9600);
	cfsetispeed(&t, B9600);
	if (tcsetattr(0, TCSADRAIN, &t) == -1)
		say(out, "tcsetattr");
	if (tcgetattr(0, &t) == -1 || (t.c_iflag & ISTRIP) || t.c_cc[VINTR] != 3 ||
	    cfgetospeed(&t) != B9600)
		say(out, "the modes just set are not there");
	memset(&w, 0, sizeof(w));
	w.ws_row = 24;
	w.ws_col = 80;
	if (ioctl(0, TIOCSWINSZ, &w) == -1)
		say(out, "TIOCSWINSZ");
	memset(&w, 0, sizeof(w));
	if (ioctl(0, TIOCGWINSZ, &w) == -1 || w.ws_row != 24 || w.ws_col != 80)
		say(out, "TIOCGWINSZ");
	tty = open("/dev/tty", O_RDWR);
	if (tty == -1)
		say(out, "open of /dev/tty");
	else
		close(tty);
	if (tcgetpgrp(0) != getpid())
		say(out, "not the foreground group");
	if (!isatty(0) || ttyname(0) == NULL)
		say(out, "isatty or ttyname");
	(void)write(0, "line-from-the-child\n", 20);
	_exit(0);
}

static void terminal(void)
{
	int m, slave, ends[2], n, i, status, last = -2, laste = 0, polled = 0;
	char *name, line[64], text[2000], errs[1000];
	size_t have = 0;
	pid_t pid;
	struct pollfd pfd;
	struct sigaction sa;

	m = open("/dev/ptmx", O_RDWR | O_NOCTTY);
	if (m == -1 || grantpt(m) == -1 || unlockpt(m) == -1 || (name = ptsname(m)) == NULL) {
		bad("open, grantpt, unlockpt and ptsname of /dev/ptmx", "no slave name");
		return;
	}
	strncpy(line, name, sizeof(line) - 1);
	line[sizeof(line) - 1] = '\0';
	printf("probe: note the slave is %s\n", line);
	check("the name of a slave fits into 31 characters", strlen(line) < 32, line);
	if (fcntl(m, F_SETFL, O_NONBLOCK) == -1)
		bad("O_NONBLOCK on a master", "refused");
	/* Screen's own handler for SIGCHLD has SA_RESTART. */
	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = onchld;
	sigemptyset(&sa.sa_mask);
	sa.sa_flags = SA_RESTART;
	sigaction(SIGCHLD, &sa, NULL);
	slave = open(line, O_RDWR | O_NOCTTY);
	if (slave == -1 || pipe(ends) == -1) {
		bad("open of a slave", line);
		return;
	}
	errno = 0;
	n = read(m, text, sizeof(text));
	check("a read of a master with nothing to read is EAGAIN", n == -1 && errno == EAGAIN, "something else");
	pid = fork();
	if (pid == -1) {
		bad("fork", "no child");
		return;
	}
	if (pid == 0) {
		close(ends[0]);
		child(line, slave, m, ends[1]);
	}
	close(slave);
	close(ends[1]);
	have = 0;
	while (have < sizeof(errs) - 1 && (n = read(ends[0], errs + have, sizeof(errs) - 1 - have)) > 0)
		have += n;
	errs[have] = '\0';
	close(ends[0]);
	errno = 0;
	check("a slave opened after setsid becomes the terminal of the session", have == 0, errs);
	/* The text, and then the end: poll() has to wake up for both. */
	have = 0;
	for (i = 0; i < 20 && last != 0; i++) {
		pfd.fd = m;
		pfd.events = POLLIN;
		pfd.revents = 0;
		if (poll(&pfd, 1, 1000) <= 0)
			continue;
		polled = pfd.revents;
		errno = 0;
		last = read(m, text + have, sizeof(text) - 1 - have);
		laste = errno;
		if (last > 0)
			have += last;
		else if (last == -1 && laste != EAGAIN && laste != EINTR)
			break;
	}
	text[have] = '\0';
	waitpid(pid, &status, 0);
	check("the text of the child comes out of the master",
	      strcmp(text, "line-from-the-child\r\n") == 0, text);
	snprintf(line, sizeof(line), "last read %d errno %d revents 0x%x", last, laste, polled);
	errno = laste;
	check("after the last close poll() wakes up and one read returns 0", last == 0, line);
	printf("probe: note %s after %d polls\n", line, i);
	close(m);
}

/* poll() and a SIGCHLD that comes with SA_RESTART: how long it takes. */
static void restart(void)
{
	struct timeval a, z;
	struct pollfd pfd;
	int sv[2], n;
	pid_t pid;

	if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == -1)
		return;
	pid = fork();
	if (pid == 0) {
		alarm(30);
		hpux_msleep(500);
		_exit(0);
	}
	pfd.fd = sv[0];
	pfd.events = POLLIN;
	pfd.revents = 0;
	gettimeofday(&a, NULL);
	n = poll(&pfd, 1, 3000);
	gettimeofday(&z, NULL);
	printf("probe: note poll(3000) with a SIGCHLD after 500 ms: %d after %ld ms\n", n,
	       (long)((z.tv_sec - a.tv_sec) * 1000 + (z.tv_usec - a.tv_usec) / 1000));
	waitpid(pid, NULL, 0);
	close(sv[0]);
	close(sv[1]);
}

static void termcap(void)
{
	static char buf[4096], caps[4096];
	char *area = caps;
	char *cm;
	int n;

	n = tgetent(buf, "vt100");
	check("tgetent(vt100) is 1", n == 1, "not 1");
	check("vt100 has 80 columns", tgetnum("co") == 80, "another number");
	cm = tgetstr("cm", &area);
	check("vt100 has cm", cm != NULL && *cm != '\0', "nothing");
	n = tgetent(buf, "screen");
	check("tgetent(screen) is 1", n == 1, "not 1");
	n = tgetent(buf, "no-such-terminal-name");
	check("tgetent of an unknown name is not 1", n != 1, "1");
}

/* The speeds and the line controls of the serial mode, for the log. */
static void serial(void)
{
	printf("probe: note speeds:"
#ifdef B19200
	       " B19200"
#endif
#ifdef B38400
	       " B38400"
#endif
#ifdef B57600
	       " B57600"
#endif
#ifdef B115200
	       " B115200"
#endif
#ifdef B230400
	       " B230400"
#endif
#ifdef B460800
	       " B460800"
#endif
	       "\n");
	printf("probe: note line controls:"
#ifdef CRTSCTS
	       " CRTSCTS"
#endif
#ifdef TIOCSBRK
	       " TIOCSBRK"
#endif
#ifdef TIOCMGET
	       " TIOCMGET"
#endif
#ifdef TIOCPKT
	       " TIOCPKT"
#endif
#ifdef TIOCEXCL
	       " TIOCEXCL"
#endif
#ifdef TIOCCONS
	       " TIOCCONS"
#endif
#ifdef EXTA
	       " EXTA"
#endif
	       "\n");
#if defined(EXTA) && defined(B19200)
	printf("probe: note EXTA is B19200: %s\n", EXTA == B19200 ? "yes" : "no");
#endif
}

static int window(void)
{
	struct winsize w;
	struct termios t;
	int tty;

	memset(&w, 0, sizeof(w));
	memset(&t, 0, sizeof(t));
	if (ioctl(0, TIOCGWINSZ, &w) == -1 || tcgetattr(0, &t) == -1) {
		printf("window: standard input is no terminal: %s\n", strerror(errno));
		return 1;
	}
	tty = open("/dev/tty", O_RDWR);
	printf("window: rows %d cols %d istrip %s controlling %s foreground %s\n",
	       (int)w.ws_row, (int)w.ws_col, (t.c_iflag & ISTRIP) ? "yes" : "no",
	       tty != -1 ? "yes" : "no", tcgetpgrp(0) == getpgrp() ? "yes" : "no");
	return 0;
}

int main(int argc, char **argv)
{
	alarm(120);
	if (argc == 2 && strcmp(argv[1], "window") == 0)
		return window();
	if (argc != 3 || strcmp(argv[1], "checks") != 0) {
		printf("usage: probe checks <scratch directory> | probe window\n");
		return 2;
	}
	compat();
	sockets(argv[2]);
	passing();
	terminal();
	restart();
	termcap();
	serial();
	printf("probe: note the codeset of the C locale is %s\n", nl_langinfo(CODESET));
	if (setlocale(LC_ALL, "en_US.utf8") == NULL)
		printf("probe: note no locale en_US.utf8\n");
	else
		printf("probe: note the codeset of en_US.utf8 is %s\n", nl_langinfo(CODESET));
	printf("probe: done\n");
	return 0;
}
