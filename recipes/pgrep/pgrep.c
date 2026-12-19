/*
 * pgrep / pkill for HP-UX 11.11. Walks processes with pstat_getproc().
 * 11.11 has no pgrep(1); 11.31 added the HP binary later.
 */
#define _PSTAT64
#include <sys/pstat.h>

#include <regex.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define MAXPROC 4096

struct proc {
	long pid;
	long start;
	char ucomm[PST_UCOMMLEN + 1];
	char cmd[PST_CLEN + 1];
};

static const char *prog;
static int pkill_mode;
static int opt_f, opt_l, opt_n, opt_o, opt_x;
static const char *delim = "\n";
static int signo = SIGTERM;
static regex_t re;
static int have_re;

static void
usage(void)
{
	if (pkill_mode)
		fprintf(stderr, "usage: %s [-fnox] [-signal] pattern\n", prog);
	else
		fprintf(stderr, "usage: %s [-flnox] [-d delim] pattern\n", prog);
	exit(2);
}

static int
signame(const char *s)
{
	if (s[0] >= '0' && s[0] <= '9')
		return atoi(s);
	if (!strcmp(s, "HUP")) return SIGHUP;
	if (!strcmp(s, "INT")) return SIGINT;
	if (!strcmp(s, "QUIT")) return SIGQUIT;
	if (!strcmp(s, "KILL")) return SIGKILL;
	if (!strcmp(s, "TERM")) return SIGTERM;
	if (!strcmp(s, "USR1")) return SIGUSR1;
	if (!strcmp(s, "USR2")) return SIGUSR2;
	return -1;
}

static int
collect(struct proc *out, int max)
{
	struct pst_status pst[10];
	int idx = 0, n = 0, count, i;

	while (n < max && (count = pstat_getproc(pst, sizeof pst[0], 10, idx)) > 0) {
		for (i = 0; i < count && n < max; i++) {
			out[n].pid = pst[i].pst_pid;
			out[n].start = pst[i].pst_start;
			memset(out[n].ucomm, 0, sizeof out[n].ucomm);
			memset(out[n].cmd, 0, sizeof out[n].cmd);
			strncpy(out[n].ucomm, pst[i].pst_ucomm, PST_UCOMMLEN);
			strncpy(out[n].cmd, pst[i].pst_cmd, PST_CLEN);
			n++;
		}
		idx = pst[count - 1].pst_idx + 1;
	}
	if (count < 0) {
		perror("pstat_getproc");
		exit(3);
	}
	return n;
}

static int
match_one(const struct proc *p, const char *pat)
{
	const char *hay = opt_f ? p->cmd : p->ucomm;

	if (hay[0] == '\0')
		hay = p->ucomm;
	if (opt_x)
		return strcmp(hay, pat) == 0;
	return regexec(&re, hay, 0, NULL, 0) == 0;
}

int
main(int argc, char **argv)
{
	struct proc procs[MAXPROC];
	int n, i, hits = 0, best = -1;
	long self = (long)getpid();
	const char *pat;
	char *base;

	prog = argv[0];
	base = strrchr(argv[0], '/');
	if (base)
		prog = base + 1;
	pkill_mode = (strcmp(prog, "pkill") == 0);

	while (argc > 1 && argv[1][0] == '-' && argv[1][1] != '\0') {
		char *o = argv[1] + 1;
		if (pkill_mode && signame(o) >= 0) {
			signo = signame(o);
			argv++;
			argc--;
			continue;
		}
		while (*o) {
			switch (*o) {
			case 'f': opt_f = 1; break;
			case 'l':
				if (pkill_mode) usage();
				opt_l = 1;
				break;
			case 'n': opt_n = 1; break;
			case 'o': opt_o = 1; break;
			case 'x': opt_x = 1; break;
			case 'd':
				if (pkill_mode || o[1] != '\0' || argc < 3)
					usage();
				delim = argv[2];
				argv++;
				argc--;
				break;
			default:
				usage();
			}
			o++;
		}
		argv++;
		argc--;
	}
	if (argc != 2)
		usage();
	pat = argv[1];
	if (opt_n && opt_o)
		usage();
	if (!opt_x) {
		if (regcomp(&re, pat, REG_EXTENDED | REG_NOSUB) != 0) {
			fprintf(stderr, "%s: bad pattern\n", prog);
			return 2;
		}
		have_re = 1;
	}

	n = collect(procs, MAXPROC);
	for (i = 0; i < n; i++) {
		if (procs[i].pid == self)
			continue;
		if (!match_one(&procs[i], pat))
			continue;
		if (opt_n || opt_o) {
			if (best < 0)
				best = i;
			else if (opt_n && (procs[i].start > procs[best].start ||
			    (procs[i].start == procs[best].start && procs[i].pid > procs[best].pid)))
				best = i;
			else if (opt_o && (procs[i].start < procs[best].start ||
			    (procs[i].start == procs[best].start && procs[i].pid < procs[best].pid)))
				best = i;
			continue;
		}
		if (pkill_mode) {
			if (kill((pid_t)procs[i].pid, signo) == 0)
				hits++;
		} else {
			if (hits)
				fputs(delim, stdout);
			if (opt_l)
				printf("%ld %s", procs[i].pid, opt_f ? procs[i].cmd : procs[i].ucomm);
			else
				printf("%ld", procs[i].pid);
			hits++;
		}
	}
	if ((opt_n || opt_o) && best >= 0) {
		if (pkill_mode) {
			if (kill((pid_t)procs[best].pid, signo) == 0)
				hits++;
		} else {
			if (opt_l)
				printf("%ld %s", procs[best].pid, opt_f ? procs[best].cmd : procs[best].ucomm);
			else
				printf("%ld", procs[best].pid);
			hits++;
		}
	}
	if (!pkill_mode && hits)
		putchar('\n');
	if (have_re)
		regfree(&re);
	return hits ? 0 : 1;
}
