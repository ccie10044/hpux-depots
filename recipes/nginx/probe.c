/*
 * recipes/nginx/probe.c: the questions nginx's sources put to HP-UX 11.11,
 * asked before the long compile, with the compiler flags of the build and
 * the three names auto/os/conf defines for HP-UX.
 *
 *   probe <scratch directory> <user>
 *
 * It is run as root, like the master process. It writes one file in the
 * scratch directory and opens sockets on 127.0.0.1 only. One line per
 * question:
 *   probe: <question>: ok
 *   probe: FAIL <question>: <what came back>
 *   probe: note <something the recipe only wants to know>
 * and "probe: done" last. Every child it makes ends by itself, and an
 * alarm ends the probe after 60 seconds.
 */
#ifndef _XOPEN_SOURCE
#define _XOPEN_SOURCE
#endif
#ifndef _XOPEN_SOURCE_EXTENDED
#define _XOPEN_SOURCE_EXTENDED 1
#endif
#ifndef _HPUX_ALT_XOPEN_SOCKET_API
#define _HPUX_ALT_XOPEN_SOCKET_API
#endif

#include <sys/types.h>
#include <sys/time.h>
#include <unistd.h>
#include <inttypes.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <ctype.h>
#include <errno.h>
#include <string.h>
#include <signal.h>
#include <pwd.h>
#include <grp.h>
#include <dirent.h>
#include <glob.h>
#include <time.h>
#include <sys/param.h>
#include <sys/statvfs.h>
#include <sys/ioctl.h>
#include <sys/uio.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <sys/wait.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sched.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <arpa/inet.h>
#include <netdb.h>
#include <sys/un.h>
#include <limits.h>
#include <poll.h>

/* What hpux.patch adds to src/os/unix/ngx_posix_config.h. */
#ifdef MAP_ANON
#define HAD_MAP_ANON "yes"
#else
#define HAD_MAP_ANON "no"
#define MAP_ANON  MAP_ANONYMOUS
#endif
#ifdef CMSG_SPACE
#define HAD_CMSG_SPACE "yes"
#else
#define HAD_CMSG_SPACE "no"
#endif
#ifdef CMSG_LEN
#define HAD_CMSG_LEN "yes"
#else
#define HAD_CMSG_LEN "no"
#endif
#ifndef CMSG_ALIGN
#define CMSG_ALIGN(len)  (((len) + sizeof(long) - 1) & ~(sizeof(long) - 1))
#endif
#ifndef CMSG_SPACE
#define CMSG_SPACE(len)  (CMSG_ALIGN(sizeof(struct cmsghdr)) + CMSG_ALIGN(len))
#endif
#ifndef CMSG_LEN
#define CMSG_LEN(len)  (CMSG_ALIGN(sizeof(struct cmsghdr)) + (len))
#endif

static void ok(const char *what)
{
    printf("probe: %s: ok\n", what);
    fflush(stdout);
}

static void bad(const char *what, const char *why, int a, int b)
{
    printf("probe: FAIL %s: %s (%d, %d)\n", what, why, a, b);
    fflush(stdout);
}

/* Wait for one child; its exit status, or 1000 + the signal. */
static int reap(pid_t pid)
{
    int st;
    while (waitpid(pid, &st, 0) == -1) {
        if (errno != EINTR) {
            return 2000 + errno;
        }
    }
    return WIFEXITED(st) ? WEXITSTATUS(st) : 1000 + WTERMSIG(st);
}

/*
 * ngx_shmem.c: memory mapped before the fork is the same memory after it.
 */
static void q_shared(void)
{
    volatile int *m;
    pid_t pid;
    int rc;

    m = (volatile int *) mmap(NULL, 65536, PROT_READ|PROT_WRITE,
                              MAP_ANON|MAP_SHARED, -1, 0);
    if ((void *) m == MAP_FAILED) {
        bad("shared memory", "mmap(MAP_ANON|MAP_SHARED), errno", errno, 0);
        return;
    }
    m[0] = 1;
    pid = fork();
    if (pid == 0) {
        m[100] = 4711;
        _exit(m[0] == 1 ? 0 : 3);
    }
    rc = reap(pid);
    if (rc != 0 || m[100] != 4711) {
        bad("shared memory", "child's status, value it wrote", rc, m[100]);
        return;
    }
    ok("shared memory");
}

/*
 * ngx_channel.c: a descriptor goes from the master to a worker through a
 * socketpair whose two ends do not block, in msg_control.
 */
static void q_channel(const char *file)
{
    int sv[2], fd, on = 1, rc, got, flags;
    pid_t pid;
    ssize_t n;
    struct iovec iov[1];
    struct msghdr msg;
    struct pollfd pf;
    char payload[16];
    struct stat a, b;
    union {
        struct cmsghdr cm;
        char space[CMSG_SPACE(sizeof(int))];
    } cmsg;

    if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == -1) {
        bad("descriptor passing", "socketpair, errno", errno, 0);
        return;
    }
    if (ioctl(sv[0], FIONBIO, &on) == -1 || ioctl(sv[1], FIONBIO, &on) == -1) {
        bad("descriptor passing", "ioctl(FIONBIO), errno", errno, 0);
        return;
    }
    flags = fcntl(sv[0], F_GETFD);
    if (flags == -1 || fcntl(sv[0], F_SETFD, FD_CLOEXEC) == -1) {
        bad("descriptor passing", "FD_CLOEXEC, errno", errno, 0);
        return;
    }
    /*
     * ngx_process.c asks for these two as well and starts no worker when
     * one is refused; hpux.patch leaves them out. Only to be known.
     */
    on = 1;
    rc = ioctl(sv[0], FIOASYNC, &on);
    printf("probe: note ioctl(FIOASYNC) on a socketpair: %d, errno %d\n",
           rc, rc == -1 ? errno : 0);
    rc = fcntl(sv[0], F_SETOWN, getpid());
    printf("probe: note fcntl(F_SETOWN) on a socketpair: %d, errno %d\n",
           rc, rc == -1 ? errno : 0);
    on = 0;
    (void) ioctl(sv[0], FIOASYNC, &on);
    fflush(stdout);

    /* An empty end: recvmsg() has to say EWOULDBLOCK (NGX_EAGAIN). */
    memset(&msg, 0, sizeof(msg));
    iov[0].iov_base = payload;
    iov[0].iov_len = sizeof(payload);
    msg.msg_iov = iov;
    msg.msg_iovlen = 1;
    msg.msg_control = (void *) &cmsg;
    msg.msg_controllen = sizeof(cmsg);
    n = recvmsg(sv[1], &msg, 0);
    if (n != -1 || errno != EWOULDBLOCK) {
        bad("descriptor passing", "recvmsg on an empty end: result, errno",
            (int) n, errno);
        return;
    }

    pid = fork();
    if (pid == 0) {
        close(sv[0]);
        pf.fd = sv[1];
        pf.events = POLLIN;
        pf.revents = 0;
        if (poll(&pf, 1, 20000) != 1) {
            _exit(11);
        }
        memset(&msg, 0, sizeof(msg));
        iov[0].iov_base = payload;
        iov[0].iov_len = sizeof(payload);
        msg.msg_iov = iov;
        msg.msg_iovlen = 1;
        msg.msg_control = (void *) &cmsg;
        msg.msg_controllen = sizeof(cmsg);
        n = recvmsg(sv[1], &msg, 0);
        if (n != (ssize_t) sizeof(payload)) {
            _exit(12);
        }
        /* the three tests of ngx_read_channel() */
        if (cmsg.cm.cmsg_len < (socklen_t) CMSG_LEN(sizeof(int))) {
            _exit(13);
        }
        if (cmsg.cm.cmsg_level != SOL_SOCKET || cmsg.cm.cmsg_type != SCM_RIGHTS) {
            _exit(14);
        }
        if (msg.msg_flags & (MSG_TRUNC|MSG_CTRUNC)) {
            _exit(15);
        }
        memcpy(&got, CMSG_DATA(&cmsg.cm), sizeof(int));
        if (stat(file, &a) == -1 || fstat(got, &b) == -1) {
            _exit(16);
        }
        _exit(a.st_ino == b.st_ino && a.st_dev == b.st_dev ? 0 : 17);
    }

    close(sv[1]);
    fd = open(file, O_RDONLY);
    memset(&cmsg, 0, sizeof(cmsg));
    memset(&msg, 0, sizeof(msg));
    memset(payload, 'x', sizeof(payload));
    iov[0].iov_base = payload;
    iov[0].iov_len = sizeof(payload);
    msg.msg_iov = iov;
    msg.msg_iovlen = 1;
    msg.msg_control = (void *) &cmsg;
    msg.msg_controllen = sizeof(cmsg);
    cmsg.cm.cmsg_len = CMSG_LEN(sizeof(int));
    cmsg.cm.cmsg_level = SOL_SOCKET;
    cmsg.cm.cmsg_type = SCM_RIGHTS;
    memcpy(CMSG_DATA(&cmsg.cm), &fd, sizeof(int));
    n = sendmsg(sv[0], &msg, 0);
    got = errno;
    rc = reap(pid);
    close(sv[0]);
    close(fd);
    if (n != (ssize_t) sizeof(payload)) {
        bad("descriptor passing", "sendmsg: result, errno", (int) n, got);
        return;
    }
    if (rc != 0) {
        bad("descriptor passing",
            "the receiving side (11 poll, 12 recvmsg, 13 length, 14 type, 15 truncated, 16 fstat, 17 another file)",
            rc, 0);
        return;
    }
    ok("descriptor passing");
}

/*
 * ngx_shmtx.c without atomic operations: record locks on a file whose name
 * is removed right after it was opened, taken through a descriptor that was
 * inherited.
 */
static void q_locks(const char *file)
{
    struct flock fl;
    int fd, rc, up[2], down[2];
    pid_t pid;
    char c = 'x';

    fd = open(file, O_RDWR|O_CREAT|O_TRUNC, 0644);
    if (fd == -1 || unlink(file) == -1 || pipe(up) == -1 || pipe(down) == -1) {
        bad("record locks", "open, unlink or pipe, errno", errno, 0);
        return;
    }
    pid = fork();
    if (pid == 0) {
        memset(&fl, 0, sizeof(fl));
        fl.l_type = F_WRLCK;
        fl.l_whence = SEEK_SET;
        if (fcntl(fd, F_SETLK, &fl) == -1) {
            _exit(21);
        }
        if (write(up[1], &c, 1) != 1 || read(down[0], &c, 1) != 1) {
            _exit(22);
        }
        _exit(0);           /* the lock goes with the process */
    }
    if (read(up[0], &c, 1) != 1) {
        bad("record locks", "the child has no lock, its status", reap(pid), 0);
        return;
    }
    memset(&fl, 0, sizeof(fl));
    fl.l_type = F_WRLCK;
    fl.l_whence = SEEK_SET;
    rc = fcntl(fd, F_SETLK, &fl);
    if (rc != -1 || (errno != EACCES && errno != EAGAIN)) {
        bad("record locks", "F_SETLK of a held lock: result, errno", rc, errno);
        return;
    }
    printf("probe: note F_SETLK of a held lock: errno %d (EACCES %d, EAGAIN %d, EWOULDBLOCK %d)\n",
           errno, EACCES, EAGAIN, EWOULDBLOCK);
    fflush(stdout);
    if (write(down[1], &c, 1) != 1) {
        bad("record locks", "pipe, errno", errno, 0);
        return;
    }
    memset(&fl, 0, sizeof(fl));
    fl.l_type = F_WRLCK;
    fl.l_whence = SEEK_SET;
    if (fcntl(fd, F_SETLKW, &fl) == -1) {
        bad("record locks", "F_SETLKW after the holder ended, errno", errno, 0);
        return;
    }
    rc = reap(pid);
    fl.l_type = F_UNLCK;
    if (rc != 0 || fcntl(fd, F_SETLK, &fl) == -1) {
        bad("record locks", "child's status, errno of F_UNLCK", rc, errno);
        return;
    }
    close(fd);
    close(up[0]);
    close(up[1]);
    close(down[0]);
    close(down[1]);
    ok("record locks");
}

/*
 * ngx_event_accept.c, ngx_event_connect.c, ngx_recv.c: a socket under
 * FIONBIO answers EWOULDBLOCK where nginx compares with NGX_EAGAIN, a
 * connect() is under way with EINPROGRESS or done, and poll() sees it.
 */
static void q_sockets(void)
{
    int ls, c, s, on = 1, err;
    socklen_t len;
    struct sockaddr_in sa;
    struct pollfd pf;
    char b[8];
    ssize_t n;

    ls = socket(AF_INET, SOCK_STREAM, 0);
    memset(&sa, 0, sizeof(sa));
    sa.sin_family = AF_INET;
    sa.sin_addr.s_addr = inet_addr("127.0.0.1");
    sa.sin_port = 0;
    if (ls == -1 || setsockopt(ls, SOL_SOCKET, SO_REUSEADDR, &on, sizeof(on)) == -1
        || bind(ls, (struct sockaddr *) &sa, sizeof(sa)) == -1
        || ioctl(ls, FIONBIO, &on) == -1 || listen(ls, 5) == -1) {
        bad("sockets", "the listener on 127.0.0.1, errno", errno, 0);
        return;
    }
    len = sizeof(sa);
    if (getsockname(ls, (struct sockaddr *) &sa, &len) == -1) {
        bad("sockets", "getsockname, errno", errno, 0);
        return;
    }
    len = sizeof(struct sockaddr_in);
    s = accept(ls, NULL, NULL);
    if (s != -1 || errno != EWOULDBLOCK) {
        bad("sockets", "accept with nobody there: result, errno", s, errno);
        return;
    }
    c = socket(AF_INET, SOCK_STREAM, 0);
    if (c == -1 || ioctl(c, FIONBIO, &on) == -1) {
        bad("sockets", "the client socket, errno", errno, 0);
        return;
    }
    if (connect(c, (struct sockaddr *) &sa, sizeof(sa)) == -1
        && errno != EINPROGRESS) {
        bad("sockets", "connect: errno, EINPROGRESS", errno, EINPROGRESS);
        return;
    }
    pf.fd = ls;
    pf.events = POLLIN;
    pf.revents = 0;
    if (poll(&pf, 1, 10000) != 1 || !(pf.revents & POLLIN)) {
        bad("sockets", "poll on the listener: revents, errno", pf.revents, errno);
        return;
    }
    len = sizeof(struct sockaddr_in);
    s = accept(ls, (struct sockaddr *) &sa, &len);
    if (s == -1 || len != sizeof(struct sockaddr_in)) {
        bad("sockets", "accept: length, errno", (int) len, errno);
        return;
    }
    if (ioctl(s, FIONBIO, &on) == -1) {
        bad("sockets", "FIONBIO on an accepted socket, errno", errno, 0);
        return;
    }
    pf.fd = c;
    pf.events = POLLOUT;
    pf.revents = 0;
    if (poll(&pf, 1, 10000) != 1 || !(pf.revents & POLLOUT)) {
        bad("sockets", "poll on the client: revents, errno", pf.revents, errno);
        return;
    }
    err = -1;
    len = sizeof(int);
    if (getsockopt(c, SOL_SOCKET, SO_ERROR, &err, &len) == -1 || err != 0) {
        bad("sockets", "SO_ERROR: value, errno", err, errno);
        return;
    }
    if (setsockopt(c, IPPROTO_TCP, TCP_NODELAY, &on, sizeof(on)) == -1) {
        bad("sockets", "TCP_NODELAY, errno", errno, 0);
        return;
    }
    n = recv(s, b, sizeof(b), 0);
    if (n != -1 || errno != EWOULDBLOCK) {
        bad("sockets", "recv with nothing sent: result, errno", (int) n, errno);
        return;
    }
    if (send(c, "abc", 3, 0) != 3) {
        bad("sockets", "send, errno", errno, 0);
        return;
    }
    close(c);
    pf.fd = s;
    pf.events = POLLIN;
    pf.revents = 0;
    if (poll(&pf, 1, 10000) != 1 || recv(s, b, sizeof(b), 0) != 3) {
        bad("sockets", "the three bytes, errno", errno, 0);
        return;
    }
    pf.revents = 0;
    if (poll(&pf, 1, 10000) != 1 || recv(s, b, sizeof(b), 0) != 0) {
        bad("sockets", "the end of the connection: revents, errno", pf.revents, errno);
        return;
    }
    close(s);
    close(ls);
    ok("sockets");
}

/*
 * ngx_files.c: pread() and pwrite() with a 64-bit offset (the names stand
 * for pread64 and pwrite64 here as in the build), lseek() with writev().
 */
static void q_offsets(const char *file)
{
    int fd;
    char b[8];
    off_t at;
    struct iovec iov[2];
    struct stat st;

    if (sizeof(off_t) != 8) {
        bad("file offsets", "bytes of off_t", (int) sizeof(off_t), 0);
        return;
    }
    fd = open(file, O_RDWR|O_CREAT|O_TRUNC, 0600);
    if (fd == -1) {
        bad("file offsets", "open, errno", errno, 0);
        return;
    }
    if (pwrite(fd, "later", 5, (off_t) 70000) != 5
        || pwrite(fd, "early", 5, (off_t) 10) != 5) {
        bad("file offsets", "pwrite, errno", errno, 0);
        return;
    }
    if (fstat(fd, &st) == -1 || st.st_size != (off_t) 70005) {
        bad("file offsets", "size after pwrite at 70000", (int) st.st_size, 70005);
        return;
    }
    memset(b, 0, sizeof(b));
    if (pread(fd, b, 5, (off_t) 70000) != 5 || strcmp(b, "later") != 0) {
        bad("file offsets", "pread at 70000, errno", errno, 0);
        return;
    }
    memset(b, 0, sizeof(b));
    if (pread(fd, b, 5, (off_t) 10) != 5 || strcmp(b, "early") != 0) {
        bad("file offsets", "pread at 10, errno", errno, 0);
        return;
    }
    at = lseek(fd, (off_t) 70005, SEEK_SET);
    iov[0].iov_base = (char *) "ab";
    iov[0].iov_len = 2;
    iov[1].iov_base = (char *) "cd";
    iov[1].iov_len = 2;
    if (at != (off_t) 70005 || writev(fd, iov, 2) != 4
        || fstat(fd, &st) == -1 || st.st_size != (off_t) 70009) {
        bad("file offsets", "lseek and writev: size, errno", (int) st.st_size, errno);
        return;
    }
    close(fd);
    ok("file offsets");
}

/*
 * ngx_process_cycle.c: the master blocks its signals and waits for them in
 * sigsuspend(); setitimer() wakes it with SIGALRM. Handlers are set with
 * SA_SIGINFO, and the sender's process id is logged.
 */
static volatile sig_atomic_t seen_alrm;
static volatile sig_atomic_t seen_hup;
static volatile sig_atomic_t hup_pid;

static void handler(int signo, siginfo_t *info, void *ctx)
{
    (void) ctx;
    if (signo == SIGALRM) {
        seen_alrm = 1;
    }
    if (signo == SIGHUP) {
        seen_hup = 1;
        hup_pid = (info != NULL) ? (sig_atomic_t) info->si_pid : -1;
    }
}

static void q_signals(void)
{
    struct sigaction sa;
    struct itimerval itv;
    sigset_t set, none;
    int i;

    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = handler;
    sa.sa_flags = SA_SIGINFO;
    sigemptyset(&sa.sa_mask);
    if (sigaction(SIGALRM, &sa, NULL) == -1 || sigaction(SIGHUP, &sa, NULL) == -1) {
        bad("signals", "sigaction, errno", errno, 0);
        return;
    }
    sigemptyset(&set);
    sigaddset(&set, SIGALRM);
    sigaddset(&set, SIGHUP);
    sigprocmask(SIG_BLOCK, &set, NULL);
    sigemptyset(&none);

    kill(getpid(), SIGHUP);
    if (seen_hup) {
        bad("signals", "a blocked signal was delivered", 0, 0);
        return;
    }
    for (i = 0; i < 5 && !seen_hup; i++) {
        sigsuspend(&none);
    }
    itv.it_interval.tv_sec = 0;
    itv.it_interval.tv_usec = 0;
    itv.it_value.tv_sec = 0;
    itv.it_value.tv_usec = 50000;
    if (setitimer(ITIMER_REAL, &itv, NULL) == -1) {
        bad("signals", "setitimer, errno", errno, 0);
        return;
    }
    for (i = 0; i < 5 && !seen_alrm; i++) {
        sigsuspend(&none);
    }
    sigprocmask(SIG_UNBLOCK, &set, NULL);
    signal(SIGALRM, SIG_DFL);
    signal(SIGHUP, SIG_DFL);
    if (!seen_hup || !seen_alrm) {
        bad("signals", "HUP seen, ALRM seen", (int) seen_hup, (int) seen_alrm);
        return;
    }
    printf("probe: note the sender of a signal: si_pid %s the process's own id\n",
           hup_pid == (sig_atomic_t) getpid() ? "is" : "is not");
    ok("signals");
}

/*
 * ngx_worker_process_init(): the limit on open files is raised, then group,
 * supplementary groups and user are changed, and the worker can then not
 * become root again.
 */
static void q_worker(const char *user)
{
    struct passwd *pw;
    struct rlimit rl;
    uid_t uid;
    gid_t gid;
    pid_t pid;
    int rc, i, n;

    pw = getpwnam(user);
    if (pw == NULL || pw->pw_uid == 0) {
        bad("worker", "no such user, or it is root", 0, 0);
        return;
    }
    uid = pw->pw_uid;
    gid = pw->pw_gid;
    if (getrlimit(RLIMIT_NOFILE, &rl) == -1) {
        bad("worker", "getrlimit, errno", errno, 0);
        return;
    }
    printf("probe: note open files: soft limit %lu, hard limit %lu\n",
           (unsigned long) rl.rlim_cur, (unsigned long) rl.rlim_max);
    fflush(stdout);
    pid = fork();
    if (pid == 0) {
        rl.rlim_cur = 256;
        rl.rlim_max = 256;
        if (setrlimit(RLIMIT_NOFILE, &rl) == -1) {
            _exit(31);
        }
        if (setgid(gid) == -1) {
            _exit(32);
        }
        if (initgroups(user, gid) == -1) {
            _exit(33);
        }
        if (setuid(uid) == -1) {
            _exit(34);
        }
        if (getuid() != uid || geteuid() != uid || getegid() != gid) {
            _exit(35);
        }
        if (setuid(0) != -1) {
            _exit(36);
        }
        for (n = 0, i = 0; i < 200; i++) {
            if (open("/dev/null", O_RDONLY) != -1) {
                n++;
            }
        }
        _exit(n == 200 ? 0 : 37);
    }
    rc = reap(pid);
    if (rc != 0) {
        bad("worker",
            "31 setrlimit, 32 setgid, 33 initgroups, 34 setuid, 35 ids, 36 root again, 37 fewer than 200 open files",
            rc, 0);
        return;
    }
    ok("worker");
}

/* ngx_user.c: auth_basic compares with what crypt() says. */
static void q_crypt(void)
{
    const char *v = crypt("documentation-only", "ex");

    if (v == NULL || strcmp(v, "exa7FMPCL1nxA") != 0) {
        printf("probe: FAIL crypt: [%s]\n", v == NULL ? "(null)" : v);
        return;
    }
    ok("crypt");
}

/* ngx_files.c: "include" with a pattern goes through glob(). */
static void q_glob(const char *dir)
{
    char pat[PATH_MAX];
    glob_t g;
    int rc;

    if (strlen(dir) + 40 > sizeof(pat)) {
        bad("glob", "a long directory name", (int) strlen(dir), 0);
        return;
    }
    strcpy(pat, dir);
    strcat(pat, "/probe-file-of-the-*-recipe.tmp");
    memset(&g, 0, sizeof(g));
    rc = glob(pat, 0, NULL, &g);
    if (rc != 0 || g.gl_pathc != 1) {
        bad("glob", "result, names", rc, (int) g.gl_pathc);
        return;
    }
    globfree(&g);
    ok("glob");
}

/*
 * ngx_errno.c copies every error text at the start of nginx. An empty text
 * and a malloc(0) that gives NULL would end it there; hpux.patch asks for
 * one byte more. Only to be known.
 */
static void q_texts(void)
{
    int i, empty = 0, none = 0;
    size_t zero = 0;
    char *msg;

    for (i = 0; i < 300; i++) {
        msg = strerror(i);
        if (msg == NULL) {
            none++;
        } else if (msg[0] == '\0') {
            empty++;
        }
    }
    msg = malloc(zero);
    printf("probe: note strerror() of 0 to 299: %d times NULL, %d times empty; malloc(0): %s\n",
           none, empty, msg == NULL ? "NULL" : "an address");
    free(msg);
}

int main(int argc, char **argv)
{
    char file[PATH_MAX];

    if (argc != 3 || strlen(argv[1]) + 80 > sizeof(file)) {
        fprintf(stderr, "usage: probe <scratch directory> <user>\n");
        return 2;
    }
    /*
     * q_signals() takes SIGALRM and the timer for itself, so it comes last;
     * the recipe has a time limit around the probe for that one.
     */
    alarm(60);
    printf("probe: note MAP_ANON in the headers: %s, CMSG_SPACE: %s, CMSG_LEN: %s\n",
           HAD_MAP_ANON, HAD_CMSG_SPACE, HAD_CMSG_LEN);
    printf("probe: note bytes: cmsghdr %d, msghdr %d, socklen_t %d, time_t %d, off_t %d\n",
           (int) sizeof(struct cmsghdr), (int) sizeof(struct msghdr),
           (int) sizeof(socklen_t), (int) sizeof(time_t), (int) sizeof(off_t));
#ifdef IOV_MAX
    printf("probe: note IOV_MAX %d\n", (int) IOV_MAX);
#else
    printf("probe: note IOV_MAX is not defined\n");
#endif
    q_texts();
    fflush(stdout);
    strcpy(file, argv[1]);
    strcat(file, "/probe-file-of-the-nginx-recipe.tmp");
    q_shared();
    q_offsets(file);
    q_channel(file);
    q_glob(argv[1]);
    q_sockets();
    q_worker(argv[2]);
    q_crypt();
    q_locks(file);          /* removes the file */
    q_signals();
    printf("probe: done\n");
    return 0;
}
