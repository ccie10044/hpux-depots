/*
 * recipes/logrotate/lockhold.c: hold the lock of a logrotate state file
 * while one command runs.
 *
 *   lockhold <lock file> <program> [argument ...]
 *
 * hpux.patch takes the state lock of logrotate with fcntl() on the file
 * "<state file>.lock" (HP-UX 11.11 has no flock()). This program takes the
 * same lock the same way, a write lock on the whole file with F_SETLK,
 * starts the program as a child, waits for it and ends with the child's
 * exit status. A record lock is not passed on by fork(), so the child,
 * the logrotate of the smoke test, meets a lock that another process
 * holds: logrotate.c answers "state file ... is already locked" and
 * exit(3).
 *
 * The lock file has to exist: logrotate made it in an earlier run. Nothing
 * is created, nothing is written. build.sh starts this program through
 * run.pl, whose alarm stays across the exec and ends it if the child never
 * ends; the child is started through run.pl too, with a shorter alarm of
 * its own, so no process is left behind.
 *
 * Exit status: the child's, or 90 (usage), 91 (no lock file), 92 (the lock
 * is taken), 93 (fork), 94 (exec, from the child), 95 (the child was ended
 * by a signal).
 */
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv)
{
	struct flock fl;
	struct stat sb;
	pid_t pid;
	int fd, st;

	if (argc < 3) {
		fprintf(stderr, "usage: lockhold <lock file> <program> [argument ...]\n");
		return 90;
	}
	fd = open(argv[1], O_WRONLY);
	if (fd == -1 || fstat(fd, &sb) == -1 || !S_ISREG(sb.st_mode)) {
		fprintf(stderr, "lockhold: %s: %s\n", argv[1],
		    fd == -1 ? strerror(errno) : "not a regular file");
		return 91;
	}
	memset(&fl, 0, sizeof fl);
	fl.l_type = F_WRLCK;
	fl.l_whence = SEEK_SET;
	fl.l_start = 0;
	fl.l_len = 0;
	if (fcntl(fd, F_SETLK, &fl) == -1) {
		fprintf(stderr, "lockhold: lock on %s: %s\n", argv[1], strerror(errno));
		return 92;
	}
	pid = fork();
	if (pid == -1) {
		fprintf(stderr, "lockhold: fork: %s\n", strerror(errno));
		return 93;
	}
	if (pid == 0) {
		/* The child holds no lock; closing its copy of the descriptor
		 * gives nothing back in the parent. */
		close(fd);
		execv(argv[2], argv + 2);
		fprintf(stderr, "lockhold: exec %s: %s\n", argv[2], strerror(errno));
		_exit(94);
	}
	st = 0;
	while (waitpid(pid, &st, 0) == -1) {
		if (errno != EINTR) {
			fprintf(stderr, "lockhold: waitpid: %s\n", strerror(errno));
			return 95;
		}
	}
	if (WIFEXITED(st))
		return WEXITSTATUS(st);
	fprintf(stderr, "lockhold: the child was ended by signal %d\n", WTERMSIG(st));
	return 95;
}
