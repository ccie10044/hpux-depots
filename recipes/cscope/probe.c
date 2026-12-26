/*
 * recipes/cscope/probe.c: what the cscope recipe takes for granted about
 * HP-UX 11.11 and about the ncurses it links, one line per assumption.
 * build.sh compiles it with the flags of the build, before configure, and
 * compares the output with the lines it expects.
 *
 *   gcc -O2 -D_FILE_OFFSET_BITS=64 -I<K>/nc/include -I<ncurses>/include \
 *       probe.c -L<K>/nc/lib -lncurses
 *
 * <K>/nc is the directory configure gets as --with-ncurses: ncurses.h and
 * libncurses.a there are links to curses.h and libncursesw.a of the ncurses
 * depot, so this program also proves that the pair compiles and links
 * under the names cscope's configure writes into the Makefile.
 *
 *   probe           the six lines of main() on standard output
 *   probe window    on the terminal of a tmux pane whose size the recipe
 *                   changes: the lines of window() on standard error
 */
#include <sys/types.h>
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <signal.h>
#include <regex.h>
#include <unistd.h>
#include <ncurses.h>
#include <term.h>

/* Called through a pointer the compiler cannot see through: GCC 7 and
 * later work out the result of a printf call with constant arguments. */
static int (*volatile format)(char *, size_t, const char *, ...) = snprintf;

static volatile sig_atomic_t winch_seen;

/* main.c, sigwinch_handler(): "if(incurses == YES) ungetch(KEY_RESIZE);" */
static void
on_winch(int sig, siginfo_t *info, void *unused)
{
	(void) sig;
	(void) info;
	(void) unused;
	winch_seen = 1;
	ungetch(KEY_RESIZE);
}

/* main.c, entercurses() */
static void
enter(void)
{
	nonl();
	raw();
	noecho();
	clear();
}

/*
 * What cscope does about a change of the window size, with the calls of
 * cscope 15.9 in their order and without cscope.
 *
 * main.c installs a handler for SIGWINCH with sigaction(), SA_SIGINFO and
 * no SA_RESTART, before initscr(), so ncurses does not install its own;
 * the handler puts KEY_RESIZE into the input. input.c, mygetch(), asks
 * getch() again after a -1 with errno EINTR; a -1 with any other errno
 * goes back to main() as EOF, and cscope leaves. command.c answers
 * KEY_RESIZE with exitcurses(), initscr() (which does nothing the second
 * time), entercurses(), postmsg("") and display(), which puts the input
 * fields on the line LINES - FIELDS - 1. LINES and COLS change only when
 * ncurses asks the terminal for its size, at the first refresh() after
 * endwin(); that refresh() is the one in postmsg().
 *
 * One line on standard error at the start, one for every KEY_RESIZE with
 * the LINES and COLS display() would see, one at the end ("q" ends it).
 * The recipe wants every KEY_RESIZE line to have the new size.
 */
static int
window(void)
{
	struct sigaction sa;
	int c, e, rounds = 0;

	memset(&sa, 0, sizeof(sa));
	sa.sa_sigaction = on_winch;
	sigemptyset(&sa.sa_mask);
	sa.sa_flags = SA_SIGINFO;
	if (sigaction(SIGWINCH, &sa, NULL) != 0) {
		fprintf(stderr, "window: sigaction failed, errno %d\n", errno);
		return 1;
	}
	initscr();
	enter();
	keypad(stdscr, TRUE);
	fprintf(stderr, "window start: lines=%d cols=%d\n", LINES, COLS);
	for (;;) {
		/* input.c, mygetch() */
		refresh();
		c = -1;
		e = 0;
		while (c == -1) {
			c = getch();
			if (c == -1 && errno != EINTR) {
				e = errno;
				break;
			}
		}
		if (c == -1) {
			endwin();
			fprintf(stderr, "window getch: -1 with errno %d,"
			    " where cscope would leave\n", e);
			return 1;
		}
		if (c == KEY_RESIZE) {
			/* command.c, case KEY_RESIZE: exitcurses() ... */
			move(LINES - 1, 0);
			clrtoeol();
			refresh();
			endwin();
			initscr();
			enter();
			keypad(stdscr, TRUE);
			/* ... postmsg(""), which ends in refresh() ... */
			move(LINES - 2, 0);
			clrtoeol();
			refresh();
			/* ... and display(), which puts the input fields on
			 * the line LINES - FIELDS - 1 (FLDLINE). */
			rounds++;
			fprintf(stderr, "window resize: lines=%d cols=%d\n",
			    LINES, COLS);
			continue;
		}
		if (c == 'q')
			break;
	}
	endwin();
	fprintf(stderr, "window end: lines=%d cols=%d handler=%s resized=%s\n",
	    LINES, COLS, winch_seen ? "yes" : "no", rounds > 0 ? "yes" : "no");
	return 0;
}

int
main(int argc, char **argv)
{
	char buf[16];
	regex_t anchored, partial;
	int err = 0;
	int n;
	char *cup;
	const char *version;

	if (argc > 1 && strcmp(argv[1], "window") == 0)
		return window();

	/* 1. The offsets of the cross-reference are long (build.c: "static
	 * long traileroffset", crossref.c: "long dboffset"): a database ends
	 * at 2 GB whatever off_t is. configure sets _FILE_OFFSET_BITS. */
	printf("long=%d off_t=%d\n", (int) sizeof(long), (int) sizeof(off_t));

	/* 2. Why the recipe tells configure that snprintf is not the C99
	 * one: the libc function returns -1 for a result that did not fit,
	 * and cscope's own snprintf.c (rpl_snprintf) is built in its place. */
	memset(buf, 0, sizeof(buf));
	n = format(buf, 4, "%s", "abcdefgh");
	printf("libc snprintf of 8 characters into 4 bytes returns %d\n", n);

	/* 3. find.c compiles "^symbol$" and the name given to "Find this
	 * file" with regcomp(REG_EXTENDED | REG_NOSUB). */
	if (regcomp(&anchored, "^cst_total$", REG_EXTENDED | REG_NOSUB) != 0 ||
	    regcomp(&partial, "_source", REG_EXTENDED | REG_NOSUB) != 0) {
		printf("regcomp failed\n");
		return 1;
	}
	printf("regcomp anchored=%d longer=%d partial=%d\n",
	    regexec(&anchored, "cst_total", (size_t) 0, NULL, 0) == 0,
	    regexec(&anchored, "cst_totals", (size_t) 0, NULL, 0) == 0,
	    regexec(&partial, "cst_beta_source.c", (size_t) 0, NULL, 0) == 0);

	/* 4. main.c installs its window-size handler with sigaction() and
	 * SA_SIGINFO, and only when curses has KEY_RESIZE. */
#if defined(SIGWINCH) && defined(SA_SIGINFO) && defined(KEY_RESIZE)
	printf("SIGWINCH SA_SIGINFO KEY_RESIZE: defined\n");
#else
	printf("SIGWINCH SA_SIGINFO KEY_RESIZE: one is missing\n");
#endif

	/* 5. The linked ncurses finds the terminfo entry the screen check
	 * runs with, in the directory compiled into it. */
	if (setupterm("vt100", 1, &err) != OK) {
		printf("setupterm vt100 failed, error %d\n", err);
		return 1;
	}
	cup = tigetstr("cup");
	printf("vt100 from terminfo: cols=%d lines=%d cup=%s\n",
	    tigetnum("cols"), tigetnum("lines"),
	    (cup != NULL && cup != (char *) -1) ? "yes" : "no");

	/* 6. The library behind -lncurses is ncurses 6. */
	version = curses_version();
	printf("curses: %s\n",
	    strncmp(version, "ncurses 6.", 10) == 0 ? "ncurses 6" : version);
	return 0;
}
