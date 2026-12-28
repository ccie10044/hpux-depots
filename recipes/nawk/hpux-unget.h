/*
 * hpux-unget.h: ungetc() without a limit, for nawk on HP-UX 11.11.
 *
 * With a regular expression in RS, nawk reads past the end of the match and
 * pushes those bytes back. HP's ungetc() takes back what is in the buffer, but
 * one byte only once the end of the file was met, and nawk then stops with
 * "unable to ungetc". In a UTF-8 locale it reads several bytes ahead, so every
 * file ended that way. The bytes are kept here instead, for each stream.
 *
 * awk.h includes this file last; lib.c defines HPUX_UNGET_STORE before that
 * and so holds the functions.
 */
#include <stdio.h>
#include <stdlib.h>

extern int hpux_npushed;	/* bytes kept, of all streams */
extern int hpux_popc(FILE *);
extern int hpux_pushc(int, FILE *);
extern void hpux_drop(FILE *);

#ifdef HPUX_UNGET_STORE
struct pushed {
	FILE *f;
	unsigned char *s;
	int n, size;
	struct pushed *next;
};
static struct pushed *hpux_pushed;
int hpux_npushed;

int hpux_popc(FILE *f)
{
	struct pushed *p;

	for (p = hpux_pushed; p != NULL; p = p->next)
		if (p->f == f && p->n > 0) {
			hpux_npushed--;
			return p->s[--p->n];
		}
	return getc(f);
}

int hpux_pushc(int c, FILE *f)
{
	struct pushed *p;

	for (p = hpux_pushed; p != NULL && p->f != f; p = p->next)
		;
	if (p == NULL) {
		if ((p = calloc(1, sizeof(*p))) == NULL)
			return EOF;
		p->f = f;
		p->next = hpux_pushed;
		hpux_pushed = p;
	}
	if (p->n == p->size) {
		unsigned char *s = realloc(p->s, p->size + 256);

		if (s == NULL)
			return EOF;
		p->s = s;
		p->size += 256;
	}
	p->s[p->n++] = c;
	hpux_npushed++;
	return (unsigned char) c;
}

/* The stream is closed: a new one may get the same address. */
void hpux_drop(FILE *f)
{
	struct pushed *p;

	for (p = hpux_pushed; p != NULL; p = p->next)
		if (p->f == f) {
			hpux_npushed -= p->n;
			p->n = 0;
		}
}
#endif

static inline int hpux_getc(FILE *f)
{
	return hpux_npushed > 0 ? hpux_popc(f) : getc(f);
}

#undef getc
#undef ungetc
#undef fclose
#undef pclose
#undef freopen
#define getc(f) hpux_getc(f)
#define ungetc(c, f) hpux_pushc(c, f)
#define fclose(f) (hpux_drop(f), fclose(f))
#define pclose(f) (hpux_drop(f), pclose(f))
#define freopen(name, mode, f) (hpux_drop(f), freopen(name, mode, f))
