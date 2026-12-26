/*
 * recipes/tig/probe.c: what tig 2.6.1 takes for granted, asked of this
 * host before configure. recipes/tig/build.sh compiles it with the flags
 * of the build (the printf header of tools/hpuxc99.c, -D_REENTRANT, the
 * include directories of the build) together with the four compat files
 * of tig that this libc makes it use (compat/setenv.c, mkstemps.c,
 * strndup.c and wordexp.c), links it in the order the build links tig, and
 * runs it in the scratch directory. Every answer is a line "probe: ..."
 * and the recipe stops when a line it waits for is not there.
 *
 *   probe <scratch directory>
 *
 * With -DPROBE_READLINE the readline of the build is asked too.
 */
/* setenv, mkstemps, strndup and wordexp become tig's compat_ functions.
 * First, as include/tig/tig.h has it. */
#include "compat.h"

#include <errno.h>
#include <fcntl.h>
#include <langinfo.h>
#include <locale.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/select.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <iconv.h>

#ifdef PROBE_READLINE
#include <readline/readline.h>
#include <readline/history.h>
#endif

/* As include/tig/tig.h has it: after the system headers, before curses. */
#ifdef _XOPEN_SOURCE_EXTENDED
#undef _XOPEN_SOURCE_EXTENDED
#endif
#define _XOPEN_SOURCE_EXTENDED 1
#include <ncursesw/curses.h>

/* <term.h> would bring a macro for every capability name. */
extern int setupterm(const char *, int, int *);
extern int tgetent(char *, const char *);

extern char **environ;

static int failed;

/*
 * Every curses call in the src directory of tig 2.6.1, written as tig has
 * it (many are macros in <curses.h>). Never run: it is here so that a
 * function the static libncursesw.a does not have stops the link of the
 * probe, minutes before it would stop the link of tig.
 */
static void
curses_calls(const char *fmt, ...)
{
	WINDOW *w;
	MEVENT event;
	va_list args;
	char buf[8];
	int y, x;

	initscr();
	newterm(NULL, stdout, stdin);
	nonl();
	raw();
	noraw();
	cbreak();
	noecho();
	curs_set(0);
	leaveok(stdscr, false);
	start_color();
	has_colors();
	assume_default_colors(-1, -1);
	init_pair(1, COLOR_WHITE, COLOR_RED);
	w = newwin(1, 1, 0, 0);
	keypad(w, true);
	scrollok(w, false);
	wbkgdset(w, COLOR_PAIR(1) | A_BOLD | A_STANDOUT);
	keyok(KEY_MAX, false);
	set_tabsize(8);
	mousemask(ALL_MOUSE_EVENTS, NULL);
	mouseinterval(0);
	getmouse(&event);
	wtimeout(w, 0);
	nodelay(w, true);
	wgetch(w);
	wresize(w, 1, 1);
	mvwin(w, 0, 0);
	getmaxyx(stdscr, y, x);
	getyx(w, y, x);
	wmove(w, y, x);
	werase(w);
	wclear(w);
	wclrtoeol(w);
	waddch(w, ACS_VLINE);
	waddch(w, ACS_HLINE);
	waddstr(w, "x");
	waddnstr(w, "x", 1);
	mvwaddch(w, 0, 0, '|');
	mvwaddstr(w, 0, 0, "x");
	wattrset(w, A_BOLD);
	wattron(w, A_BOLD);
	wattroff(w, A_BOLD);
	wchgat(w, -1, 0, 1, NULL);
	mvwchgat(w, 0, 0, -1, 0, 1, NULL);
	wprintw(w, "%s", "x");
	mvwprintw(w, 0, 0, "%s", "x");
	va_start(args, fmt);
	vw_printw(w, fmt, args);
	va_end(args);
	mvwinnstr(w, 0, 0, buf, (int) sizeof(buf) - 1);
	wscrl(w, 1);
	touchwin(w);
	wnoutrefresh(w);
	wrefresh(w);
	wnoutrefresh(curscr);
	doupdate();
	refresh();
	keyname(KEY_F(1));
	delwin(w);
	endwin();
	(void) (LINES + COLS + KEY_RESIZE + KEY_MOUSE + BUTTON1_PRESSED);
}

#ifdef PROBE_READLINE
static char *
probe_generator(const char *text, int state)
{
	(void) text;
	(void) state;
	return NULL;
}

static char **
probe_completion(const char *text, int start, int end)
{
	(void) start;
	(void) end;
	rl_completion_suppress_append = 1;
	return rl_completion_matches(text, probe_generator);
}

static void
probe_display(void)
{
}

static int
probe_getc(FILE *stream)
{
	(void) stream;
	return EOF;
}

static void
probe_matches(char **matches, int num, int max)
{
	(void) matches;
	(void) num;
	(void) max;
}

/* Every readline name src/prompt.c uses. Never run, like curses_calls(). */
static void
readline_calls(void)
{
	HIST_ENTRY *entry;
	char *line;

	rl_readline_name = "tig";
	rl_basic_word_break_characters = " \t\n\"\\'`@$><=;|&{";
	rl_redisplay_function = probe_display;
	rl_getc_function = probe_getc;
	rl_attempted_completion_function = probe_completion;
	rl_completion_display_matches_hook = probe_matches;
	rl_change_environment = 0;
	rl_catch_sigwinch = 0;
	rl_deprep_term_function = NULL;
	rl_prep_term_function = NULL;
	rl_instream = stdin;
	rl_done = 1;
	line = readline("x");
	if (line && rl_line_buffer && rl_point <= rl_end)
		add_history(line);
	using_history();
	stifle_history(1);
	history_set_pos(history_length - history_base);
	entry = current_history();
	entry = previous_history();
	entry = remove_history(where_history());
	if (entry)
		free_history_entry(entry);
	entry = history_get(history_length);
}
#endif

/*
 * What a child sees of one name, started the way src/io.c starts git:
 * fork(), then execvp() with the environment the process has by then.
 * put, when not NULL, is given to putenv() in the child first, as
 * io_exec() does with the env array of a command. The answer is the
 * child's line "name=value" without the name, or "(not there)".
 */
static const char *
child_sees(const char *name, char *put)
{
	static char answer[256];
	char line[1024];
	int fds[2];
	pid_t pid;
	FILE *in;
	size_t n = strlen(name);
	int status = 0;

	strcpy(answer, "(not there)");
	if (pipe(fds) == -1)
		return "(pipe failed)";
	pid = fork();
	if (pid == -1)
		return "(fork failed)";
	if (pid == 0) {
		char *argv[] = { "env", NULL };

		if (put)
			putenv(put);
		dup2(fds[1], STDOUT_FILENO);
		close(fds[0]);
		close(fds[1]);
		execvp(argv[0], argv);
		_exit(errno);
	}
	close(fds[1]);
	in = fdopen(fds[0], "r");
	if (!in)
		return "(fdopen failed)";
	while (fgets(line, sizeof(line), in)) {
		size_t len = strlen(line);

		if (len && line[len - 1] == '\n')
			line[len - 1] = 0;
		if (!strncmp(line, name, n) && line[n] == '=')
			snprintf(answer, sizeof(answer), "[%s]", line + n + 1);
	}
	fclose(in);
	while (waitpid(pid, &status, 0) == -1 && errno == EINTR)
		;
	if (!WIFEXITED(status) || WEXITSTATUS(status))
		return "(env failed)";
	return answer;
}

/* need: tig cannot start without this one (the C locale of 11.11 is
 * roman8). The others are printed for the log. */
static void
probe_iconv(const char *to, int need)
{
	iconv_t cd = iconv_open(to, "UTF-8");

	if (cd == (iconv_t) -1) {
		printf("probe: iconv_open(%s, UTF-8) failed: %s\n", to, strerror(errno));
		if (need)
			failed = 1;
		return;
	}
	printf("probe: iconv_open(%s, UTF-8) ok\n", to);
	iconv_close(cd);
}

int
main(int argc, char **argv)
{
	static char put[] = "TIG_PROBE_PUT=from-putenv";
	char buf[64];
	char small[4];
	char path[1024];
	struct stat st;
	struct timeval tv;
	struct tm tm;
	time_t when = 1767323045;
	const char *codeset;
	wordexp_t we;
	char *copy;
	int err = 0;
	int fd, n;

	if (argc != 2) {
		fprintf(stderr, "usage: probe <scratch directory>\n");
		return 2;
	}
	if (argc > 100)
		curses_calls("%s", "x");
#ifdef PROBE_READLINE
	if (argc > 100)
		readline_calls();
#endif
	setvbuf(stdout, NULL, _IOLBF, 0);

	printf("probe: sizeof long=%d size_t=%d time_t=%d pid_t=%d\n",
	       (int) sizeof(long), (int) sizeof(size_t), (int) sizeof(time_t),
	       (int) sizeof(pid_t));

	/* printf through tools/hpuxc99.c: the formats and the return values
	 * tig relies on (options.c "%s:%zu: %s", search.c "Line %zu matches",
	 * FORMAT_BUFFER() in include/tig/string.h, io_fprintf() in io.c). */
	n = snprintf(buf, sizeof(buf), "%s:%zu: %s", "tigrc", (size_t) 2, "text");
	printf("probe: snprintf \"%%s:%%zu: %%s\" = %d [%s]\n", n, buf);
	n = snprintf(buf, sizeof(buf), "Line %zu matches '%s' (%zu of %zu)",
		     (size_t) 3, "First", (size_t) 1, (size_t) 1);
	printf("probe: snprintf search message = %d [%s]\n", n, buf);
	n = snprintf(NULL, 0, "%s %lu", "abc", 12345UL);
	printf("probe: snprintf(NULL, 0) = %d\n", n);
	n = snprintf(small, sizeof(small), "%s", "abcdefgh");
	printf("probe: snprintf(small, 4, \"abcdefgh\") = %d [%s]\n", n, small);
	n = snprintf(buf, sizeof(buf), "%lld %s", 42LL, "seconds");
	printf("probe: snprintf \"%%lld %%s\" = %d [%s]\n", n, buf);

	/* Dates: gmtime_r() and strftime() with the two formats of
	 * mkdate() in src/util.c, and gettimeofday(). */
	memset(&tm, 0, sizeof(tm));
	gmtime_r(&when, &tm);
	if (!strftime(buf, sizeof(buf), "%Y-%m-%d %H:%M", &tm))
		strcpy(buf, "(strftime failed)");
	printf("probe: gmtime_r and strftime: %s\n", buf);
	localtime_r(&when, &tm);
	if (!strftime(buf, sizeof(buf), "%Y-%m-%d %H:%M", &tm))
		strcpy(buf, "(strftime failed)");
	printf("probe: localtime_r and strftime: %s\n", buf);
	n = gettimeofday(&tv, NULL);
	printf("probe: gettimeofday=%d after 2025: %d\n", n, tv.tv_sec > 1735689600);

	/* compat/setenv.c, as a child started with execvp() sees it. */
	printf("probe: before setenv: child sees %s\n", child_sees("TIG_PROBE_VAR", NULL));
	n = setenv("TIG_PROBE_VAR", "one", 1);
	printf("probe: setenv set (%d): child sees %s\n", n, child_sees("TIG_PROBE_VAR", NULL));
	printf("probe: getenv after setenv: %s\n", getenv("TIG_PROBE_VAR") ? getenv("TIG_PROBE_VAR") : "(null)");
	n = setenv("TIG_PROBE_VAR", "a-longer-value", 1);
	printf("probe: setenv reset, longer (%d): child sees %s\n", n, child_sees("TIG_PROBE_VAR", NULL));
	n = setenv("TIG_PROBE_VAR", "b", 1);
	printf("probe: setenv reset, shorter (%d): child sees %s\n", n, child_sees("TIG_PROBE_VAR", NULL));
	n = setenv("TIG_PROBE_VAR", "kept", 0);
	printf("probe: setenv without replace (%d): child sees %s\n", n, child_sees("TIG_PROBE_VAR", NULL));
	/* tig has no unsetenv() (compat_unsetenv() is under "#if 0"): where it
	 * wants GIT_PREFIX gone it sets it to the empty text. */
	n = setenv("TIG_PROBE_VAR", "", 1);
	printf("probe: setenv to the empty text, tig's unset (%d): child sees %s\n", n, child_sees("TIG_PROBE_VAR", NULL));
	/* io_exec() calls putenv() in the child after such a setenv(). */
	n = setenv("TIG_PROBE_VAR", "two", 1);
	printf("probe: putenv in the child after setenv (%d): child sees %s", n, child_sees("TIG_PROBE_PUT", put));
	printf(" and %s\n", child_sees("TIG_PROBE_VAR", put));
	/* A name of the first environment, changed. */
	n = setenv("HOME", argv[1], 1);
	snprintf(path, sizeof(path), "[%s]", argv[1]);
	printf("probe: setenv of HOME (%d): %s\n", n,
	       !strcmp(child_sees("HOME", NULL), path) ? "child sees the new one" : "child does not see the new one");

	/* compat/wordexp.c: a leading ~ is $HOME. */
	if (wordexp("~/.tigrc", &we, WRDE_NOCMD)) {
		printf("probe: wordexp failed\n");
		failed = 1;
	} else {
		snprintf(path, sizeof(path), "%s/.tigrc", argv[1]);
		printf("probe: wordexp(\"~/.tigrc\") is $HOME/.tigrc: %d\n", !strcmp(we.we_wordv[0], path));
		wordfree(&we);
	}

	/* compat/strndup.c and compat/mkstemps.c. */
	copy = strndup("abcdef", 3);
	printf("probe: strndup = [%s]\n", copy ? copy : "(null)");
	snprintf(path, sizeof(path), "%s/probe-mkstemps-XXXXXX.txt", argv[1]);
	fd = mkstemps(path, 4);
	if (fd == -1) {
		printf("probe: mkstemps failed: %s\n", strerror(errno));
		failed = 1;
	} else {
		n = (int) strlen(path);
		printf("probe: mkstemps made a file that ends in .txt: %d\n",
		       !strcmp(path + n - 4, ".txt") && !strstr(path, "XXXXXX") && !fstat(fd, &st));
		close(fd);
		unlink(path);
	}

	/* The curses of the build. */
	printf("probe: curses.h is ncurses %s patch %d\n", NCURSES_VERSION, (int) NCURSES_VERSION_PATCH);
	printf("probe: sizeof cchar_t=%d wint_t=%d chtype=%d\n", (int) sizeof(cchar_t),
	       (int) sizeof(wint_t), (int) sizeof(chtype));
	{
		static const char *const terms[] = { "screen", "vt100", "xterm", "hpterm", "dumb", "tmux", "tmux-256color", NULL };
		char tcbuf[4096];
		int i;

		for (i = 0; terms[i]; i++) {
			int rc = setupterm(terms[i], STDOUT_FILENO, &err);

			printf("probe: setupterm(%s) = %d, %d\n", terms[i], rc, err);
		}
		/* The termcap call readline makes. 1 is "found", which is what the
		 * readline of recipes/readline was built for. */
		printf("probe: tgetent(vt100) = %d\n", tgetent(tcbuf, "vt100"));
	}

	/* The iconv of the build, and what src/tig.c opens at its start. */
#ifdef _LIBICONV_VERSION
	printf("probe: iconv.h is GNU libiconv 0x%x\n", (unsigned int) _LIBICONV_VERSION);
#else
	printf("probe: iconv.h is not GNU libiconv\n");
	failed = 1;
#endif
	probe_iconv("roman8//TRANSLIT", 1);
	probe_iconv("utf8//TRANSLIT", 0);
	probe_iconv("iso88591//TRANSLIT", 0);
	probe_iconv("iso885915//TRANSLIT", 0);
	{
		iconv_t cd = iconv_open("roman8//TRANSLIT", "UTF-8");
		char in[] = "caf\303\251";
		char out[16];
		char *inp = in, *outp = out;
		size_t inleft = strlen(in), outleft = sizeof(out);
		size_t i;

		if (cd != (iconv_t) -1 && iconv(cd, &inp, &inleft, &outp, &outleft) != (size_t) -1) {
			printf("probe: UTF-8 63 61 66 c3 a9 as roman8:");
			for (i = 0; i < sizeof(out) - outleft; i++)
				printf(" %02x", (unsigned char) out[i]);
			printf("\n");
		} else {
			printf("probe: iconv to roman8 failed: %s\n", strerror(errno));
			failed = 1;
		}
		if (cd != (iconv_t) -1)
			iconv_close(cd);
	}
	codeset = "UTF-8";
	if (setlocale(LC_ALL, ""))
		codeset = nl_langinfo(CODESET);
	printf("probe: the codeset of this locale is [%s]\n", codeset ? codeset : "(null)");
	if (codeset && strcmp(codeset, "UTF-8")) {
		iconv_t cd;

		snprintf(buf, sizeof(buf), "%s%s", codeset, "//TRANSLIT");
		cd = iconv_open(buf, "UTF-8");
		printf("probe: iconv_open for the codeset of this locale: %s\n",
		       cd == (iconv_t) -1 ? "failed" : "ok");
		if (cd == (iconv_t) -1)
			failed = 1;
		else
			iconv_close(cd);
	} else {
		printf("probe: iconv_open for the codeset of this locale: not needed\n");
	}

#ifdef PROBE_READLINE
	printf("probe: readline %s, 0x%04x\n", rl_library_version, (unsigned int) rl_readline_version);
	{
		HIST_ENTRY *entry;

		snprintf(path, sizeof(path), "%s/probe-history", argv[1]);
		using_history();
		add_history("probe-word");
		n = write_history(path);
		clear_history();
		err = read_history(path);
		entry = history_get(history_length);
		printf("probe: history written (%d) and read back (%d): %s\n", n, err,
		       entry && entry->line ? entry->line : "(nothing)");
		unlink(path);
	}
#endif

	printf("probe: %s\n", failed ? "FAILED" : "done");
	return failed;
}
