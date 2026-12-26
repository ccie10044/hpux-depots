/*
 * recipes/texinfo/probe.c: what the C programs of Texinfo 7.3 (info and
 * install-info) take for granted, asked of this host before configure.
 * recipes/texinfo/build.sh compiles it with the flags of the build (the
 * printf header of tools/hpuxc99.c without its iconv line, -D_PSTAT64, the
 * iconv.h of GNU libiconv), links it in the order the build links info
 * (the wide ncurses, GNU libiconv, the printf library) and runs it in the
 * scratch directory with LC_ALL=C and no TERM. Every answer is a line
 * "probe: ..." and the recipe stops when a line it waits for is not there.
 * Lines that begin "probe-note:" are for the log only.
 *
 *   probe <scratch directory>
 *
 * What is asked, and where info asks it:
 *
 *   terminal.c   the termcap calls, declared as that file declares them
 *                when configure finds no <termcap.h> (this host has none),
 *                with the four variables BC, UP, PC and ospeed defined
 *                here as it defines them. libncursesw.a defines them too:
 *                this file links only if HP's ld takes both.
 *   terminal.c   TIOCGWINSZ after <termios.h> and <sys/ioctl.h>: without
 *                it info never asks the terminal for its size, and a pane
 *                that is made smaller keeps its old picture.
 *   signals.c    a handler set with sigaction() and sa_flags 0, and
 *   session.c    a read() of one byte that is waiting when the signal
 *                comes: info waits for a key that way, and wants -1 and
 *                EINTR back so that it can draw the window again and read
 *                once more. (select() is used with a timeout only, after
 *                an ESC; it is asked here with a timeout as well.)
 *   scan.c       nl_langinfo(CODESET) after setlocale(), iconv_open() from
 *                "utf-8" to that name, the conversion of one character,
 *                and the call with a null input pointer that scan.c makes
 *                at the end of every node (the libc iconv of 11.11 ends a
 *                program there; GNU libiconv is linked for that and for
 *                the names).
 *   install-info.c  mkstemp() beside the dir file, and rename() onto the
 *                old one.
 */
#include <errno.h>
#include <fcntl.h>
#include <langinfo.h>
#include <locale.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <termios.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include <wchar.h>
#include <iconv.h>

/* As info/terminal.c of 7.3 has it, lines 38 to 52. */
#undef PC
char *BC, *UP;
char PC;      /* Pad character */
short ospeed; /* Terminal output baud rate */
extern int tgetnum (char *id);
extern int tgetflag (char *id);
extern int tgetent (char *bp, const char *name);
extern char *tgetstr (char *id, char **area);
extern char *tgoto (const char *cap, int col, int row);
extern int tputs (const char *str, int affcnt, int (*putc)(int));

static int failed;
static char outbuf[256];
static size_t outlen;

static int
keep_character (int c)
{
  if (outlen < sizeof (outbuf) - 1)
    outbuf[outlen++] = (char) c;
  return c;
}

/* The bytes of a string as hexadecimal numbers with blanks between them. */
static const char *
hex (const char *s, size_t n)
{
  static char buf[4][256];
  static int turn;
  char *b = buf[turn = (turn + 1) % 4];
  size_t i, at = 0;

  b[0] = '\0';
  for (i = 0; i < n && at + 4 < sizeof (buf[0]); i++)
    at += (size_t) sprintf (b + at, "%s%02x", i ? " " : "", (unsigned char) s[i]);
  return b;
}

static void
termcap_calls (void)
{
  char *term_buffer = malloc (2048);
  char *term_string_buffer = malloc (2048);
  char *buffer = term_string_buffer;
  char *cm, *ce, *cl, *up;
  int r;

  if (!term_buffer || !term_string_buffer)
    {
      printf ("probe: malloc failed\n");
      failed = 1;
      return;
    }
  r = tgetent (term_buffer, "vt100");
  printf ("probe: tgetent(vt100) = %d\n", r);
  if (r < 1)
    {
      failed = 1;
      return;
    }
  cm = tgetstr ("cm", &buffer);
  ce = tgetstr ("ce", &buffer);
  cl = tgetstr ("cl", &buffer);
  up = tgetstr ("up", &buffer);
  printf ("probe: vt100 has cm, ce, cl and up: %d\n",
          cm != NULL && ce != NULL && cl != NULL && up != NULL);
  printf ("probe-note: vt100 co = %d, li = %d\n", tgetnum ("co"), tgetnum ("li"));
  if (cm)
    {
      size_t pad = 0;

      outlen = 0;
      tputs (tgoto (cm, 5, 10), 1, keep_character);
      /* The description asks for five milliseconds after the move; a
         library that pads writes NUL characters behind the sequence. */
      while (outlen > 0 && outbuf[outlen - 1] == '\0')
        {
          outlen--;
          pad++;
        }
      printf ("probe: tputs(tgoto(cm, 5, 10)) wrote: %s\n", hex (outbuf, outlen));
      printf ("probe-note: and %lu pad character(s) behind it\n", (unsigned long) pad);
    }
  /* PC and BC, as terminal_initialize_terminal() sets them. */
  BC = tgetstr ("pc", &buffer);
  PC = BC ? *BC : 0;
  ospeed = 13;
  printf ("probe-note: tgetflag(am) = %d, pad character %d\n", tgetflag ("am"), PC);
  /* A name the database does not have: info takes 0 for "found", gets no
     cm from it and says that the terminal is not smart enough. */
  r = tgetent (term_buffer, "no-such-terminal-of-the-probe");
  printf ("probe-note: tgetent(a name that is not there) = %d\n", r);
  free (term_buffer);
  free (term_string_buffer);
}

static volatile sig_atomic_t handled;
static volatile sig_atomic_t timed_out;

static void
on_winch (int sig)
{
  (void) sig;
  handled++;
}

static void
on_alarm (int sig)
{
  (void) sig;
  timed_out = 1;
}

/* A read() that waits, a signal whose handler was set without SA_RESTART,
   and what the read gives back. The signal is SIGWINCH, the one a pane
   that changes its size sends, and it is sent by a child after a second.
   The whole of it under an alarm of its own. */
static void
interrupted_read (void)
{
  struct sigaction sa, old, sa_alarm, old_alarm;
  int fd[2];
  pid_t pid;
  ssize_t n;
  char c;
  int e, status;
  fd_set set;
  struct timeval tv;

  if (pipe (fd) != 0)
    {
      printf ("probe: pipe failed: %s\n", strerror (errno));
      failed = 1;
      return;
    }
  memset (&sa, 0, sizeof (sa));
  sa.sa_handler = on_winch;
  sa.sa_flags = 0;
  sigemptyset (&sa.sa_mask);
  sigaddset (&sa.sa_mask, SIGWINCH);
  sigaddset (&sa.sa_mask, SIGINT);
  sigaddset (&sa.sa_mask, SIGTERM);
  sigaddset (&sa.sa_mask, SIGUSR1);
  if (sigaction (SIGWINCH, &sa, &old) != 0)
    {
      printf ("probe: sigaction failed: %s\n", strerror (errno));
      failed = 1;
      return;
    }
  /* The limit of this test: a read that the system starts again after the
     handler would wait for ever. The alarm ends it, and the line says so. */
  memset (&sa_alarm, 0, sizeof (sa_alarm));
  sa_alarm.sa_handler = on_alarm;
  sa_alarm.sa_flags = 0;
  sigemptyset (&sa_alarm.sa_mask);
  sigaction (SIGALRM, &sa_alarm, &old_alarm);
  fflush (stdout);
  pid = fork ();
  if (pid < 0)
    {
      printf ("probe: fork failed: %s\n", strerror (errno));
      failed = 1;
      return;
    }
  if (pid == 0)
    {
      close (fd[0]);
      alarm (20);
      sleep (1);
      kill (getppid (), SIGWINCH);
      /* The write end stays open in the child until the parent has seen
         its read end: the read must not end because of end of file. */
      sleep (2);
      _exit (0);
    }
  alarm (10);
  errno = 0;
  n = read (fd[0], &c, 1);
  e = errno;
  alarm (0);
  sigaction (SIGALRM, &old_alarm, NULL);
  if (timed_out)
    {
      printf ("probe: read() waiting, SIGWINCH with a handler set without SA_RESTART: the read was started again and the alarm ended it after 10 seconds, handler ran %d time(s)\n",
              (int) handled);
      failed = 1;
    }
  else
    printf ("probe: read() waiting, SIGWINCH with a handler set without SA_RESTART: %ld, %s, handler ran %d time(s)\n",
            (long) n, n == -1 && e == EINTR ? "EINTR" : (n == -1 ? strerror (e) : "no error"),
            (int) handled);
  /* select() with a timeout and nothing to read: 0, after the time. */
  FD_ZERO (&set);
  FD_SET (fd[0], &set);
  tv.tv_sec = 0;
  tv.tv_usec = 200000;
  n = select (fd[0] + 1, &set, NULL, NULL, &tv);
  printf ("probe: select() with 0.2 s and nothing to read: %ld\n", (long) n);
  if (write (fd[1], "xyz", 3) == 3)
    {
      FD_ZERO (&set);
      FD_SET (fd[0], &set);
      tv.tv_sec = 5;
      tv.tv_usec = 0;
      n = select (fd[0] + 1, &set, NULL, NULL, &tv);
      printf ("probe: select() with three bytes to read: %ld\n", (long) n);
#ifdef FIONREAD
      {
        int avail = -1;
        int r = ioctl (fd[0], FIONREAD, &avail);
        printf ("probe-note: FIONREAD is defined; on a pipe with three bytes: %d, %d\n", r, avail);
      }
#else
      printf ("probe-note: FIONREAD is not defined: info reads one byte at a time\n");
#endif
    }
  kill (pid, SIGTERM);
  while (waitpid (pid, &status, 0) == -1 && errno == EINTR)
    ;
  sigaction (SIGWINCH, &old, NULL);
  close (fd[0]);
  close (fd[1]);
}

/* As scan.c: from the encoding an Info file names to the codeset of the
   locale. */
static void
conversion (const char *locale)
{
  const char *codeset;
  const char *tag;
  iconv_t cd;
  char in[] = "caf\xc3\xa9";
  char out[32];
  char *ip = in, *op = out;
  size_t il = 5, ol = sizeof (out);
  size_t r;

  if (!setlocale (LC_ALL, locale))
    {
      printf ("probe: setlocale(%s) failed\n", locale);
      failed = 1;
      return;
    }
  codeset = nl_langinfo (CODESET);
  printf ("probe: locale %s: nl_langinfo(CODESET) = %s\n", locale, codeset);
  /* In the C locale the conversion has to be there: the recipe compares
     what info prints for a UTF-8 manual with these bytes. In a UTF-8
     locale it does not matter to info whether GNU libiconv knows the name
     HP-UX gives the codeset ("utf8"): scan.c converts nothing when
     iconv_open() fails, and a conversion from UTF-8 to UTF-8 changes
     nothing either. Those lines are notes. */
  tag = strcmp (locale, "C") == 0 ? "probe" : "probe-note";
  cd = iconv_open (codeset, "utf-8");
  if (cd == (iconv_t) -1)
    {
      printf ("%s: locale %s: iconv_open(%s, utf-8) failed: %s\n", tag, locale, codeset, strerror (errno));
      if (strcmp (locale, "C") == 0)
        failed = 1;
    }
  else
    {
      r = iconv (cd, &ip, &il, &op, &ol);
      printf ("%s: locale %s: utf-8 63 61 66 c3 a9 becomes: %s (%ld, %lu left)\n",
              tag, locale, hex (out, sizeof (out) - ol), (long) r, (unsigned long) il);
      /* scan.c, copy_converting(): "iconv (cd, NULL, NULL, &outptr, &left)". */
      op = out;
      ol = sizeof (out);
      r = iconv (cd, NULL, NULL, &op, &ol);
      printf ("%s: locale %s: iconv() with a null input pointer: %ld\n", tag, locale, (long) r);
      iconv_close (cd);
    }
  if (strcmp (locale, "C") != 0)
    {
      mbstate_t st;
      wchar_t wc = 0;
      size_t n;

      memset (&st, 0, sizeof (st));
      n = mbrtowc (&wc, "\xc3\xa9", 2, &st);
      printf ("probe-note: locale %s: mbrtowc(c3 a9) = %ld, the wide character is 0x%04lx, wcwidth %d\n",
              locale, (long) n, (unsigned long) wc, wcwidth (wc));
    }
  setlocale (LC_ALL, "C");
}

/* As install-info.c, output_dirfile(): a temporary file beside the dir
   file, made with mkstemp(), written, and renamed onto the old file. */
static void
replace_file (const char *dir)
{
  char old[1100], tmp[1100], line[64];
  FILE *f;
  int fd;

  sprintf (old, "%s/probe-directory-file", dir);
  sprintf (tmp, "%s/probe-directory-file-XXXXXX", dir);
  f = fopen (old, "w");
  if (!f)
    {
      printf ("probe: cannot write %s: %s\n", old, strerror (errno));
      failed = 1;
      return;
    }
  fputs ("old\n", f);
  fclose (f);
  fd = mkstemp (tmp);
  if (fd < 0)
    {
      printf ("probe: mkstemp failed: %s\n", strerror (errno));
      failed = 1;
      unlink (old);
      return;
    }
  if (write (fd, "new\n", 4) != 4)
    failed = 1;
  close (fd);
  if (rename (tmp, old) != 0)
    {
      printf ("probe: rename onto a file that is there failed: %s\n", strerror (errno));
      failed = 1;
      unlink (tmp);
      unlink (old);
      return;
    }
  line[0] = '\0';
  f = fopen (old, "r");
  if (f)
    {
      if (!fgets (line, sizeof (line), f))
        line[0] = '\0';
      fclose (f);
    }
  line[strcspn (line, "\n")] = '\0';
  printf ("probe: mkstemp, write and rename onto the old file: the file says %s\n", line);
  unlink (old);
}

int
main (int argc, char **argv)
{
  char small[4];
  char text[64];
  int n;

  if (argc != 2)
    {
      fprintf (stderr, "usage: probe <scratch directory>\n");
      return 2;
    }
  /* The printf of the build (tools/hpuxc99.c behind the forced header). */
  n = snprintf (small, sizeof (small), "%s", "abcdefgh");
  printf ("probe: snprintf(small, 4, \"abcdefgh\") = %d [%s]\n", n, small);
  n = snprintf (text, sizeof (text), "%zu nodes", (size_t) 4);
  printf ("probe: snprintf \"%%zu nodes\" = %d [%s]\n", n, text);
#ifdef TIOCGWINSZ
  printf ("probe: TIOCGWINSZ is defined after <termios.h> and <sys/ioctl.h>\n");
#else
  printf ("probe: TIOCGWINSZ is NOT defined after <termios.h> and <sys/ioctl.h>\n");
  failed = 1;
#endif
  termcap_calls ();
  interrupted_read ();
  conversion ("C");
  conversion ("C.utf8");
  replace_file (argv[1]);
  printf ("probe: done\n");
  return failed ? 1 : 0;
}
