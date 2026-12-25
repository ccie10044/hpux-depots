/* For jq on HP-UX 11.11: timegm(), which the libc does not have, and a
   strptime() that reads the date formats jq is used with. recipes/jq
   includes this file in src/builtin.c, after the headers of that file.
   Without timegm() jq puts TZ away with setenv(), which 11.11 does not have
   either: the first build stopped at "Unsatisfied symbols: setenv". */
#include <errno.h>

/* Days from 1970-01-01 to the given day of the Gregorian calendar; the
   month is 0 to 11. March counts as the first month of the year. */
static long hp_days_from_civil(long y, long m, long d)
{
	long era, yoe, doy, doe;

	if (m < 2)
		y--;
	era = (y >= 0 ? y : y - 399) / 400;
	yoe = y - era * 400;
	doy = (153 * (m >= 2 ? m - 2 : m + 10) + 2) / 5 + d - 1;
	doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
	return era * 146097 + doe - 719468;
}

/* timegm(): the fields of *tm, taken as UTC, to seconds since 1970, and *tm
   filled in again from the answer as mktime() does. The sum is made in a
   double, which holds it exactly, so a date outside the 32-bit time_t of
   11.11 is seen and answered with -1. */
static time_t hpux_timegm(struct tm *tm)
{
	long y, m;
	double t;
	time_t r;
	struct tm *g;

	y = tm->tm_year + 1900L;
	m = tm->tm_mon;
	y += m / 12;
	m %= 12;
	if (m < 0) {
		m += 12;
		y--;
	}
	t = (double)hp_days_from_civil(y, m, tm->tm_mday) * 86400.0 +
	    (double)tm->tm_hour * 3600.0 + (double)tm->tm_min * 60.0 +
	    (double)tm->tm_sec;
	if (t < -2147483648.0 || t > 2147483647.0) {
		errno = EOVERFLOW;
		return (time_t)-1;
	}
	r = (time_t)t;
	g = gmtime(&r);
	if (g != NULL)
		*tm = *g;
	return r;
}

/* strptime() for the C locale, with the conversions and the rules of the
   GNU C library, whose answers jq's manual and tests show. The strptime()
   of 11.11 does not read a letter that stands between two conversions, nor
   two numbers without a character between them: "%Y-%m-%dT%H:%M:%SZ", the
   format of jq's fromdate, and "%Y%m%d" both give NULL there.
   Not as in the GNU library: %Z reads a zone name here and nothing there,
   %z is read and checked but kept nowhere, since struct tm has no tm_gmtoff
   on 11.11. %E and %O before a conversion change nothing here; the GNU
   library reads %Ey, %OM and %OS in ways of its own. */
struct hp_ptime {
	int have_I, is_pm, century, want_century, week_no;
	int have_wday, want_xday, have_yday, have_mon, have_mday;
	int have_uweek, have_wweek;
};

static const char *const hp_day_name[7] = { "Sunday", "Monday", "Tuesday",
	"Wednesday", "Thursday", "Friday", "Saturday" };
static const char *const hp_mon_name[12] = { "January", "February", "March",
	"April", "May", "June", "July", "August", "September", "October",
	"November", "December" };
static const int hp_mon_yday[2][13] = {
	{ 0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334, 365 },
	{ 0, 31, 60, 91, 121, 152, 182, 213, 244, 274, 305, 335, 366 }
};

static int hp_leap(int tm_year)
{
	long y = tm_year + 1900L;

	return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
}

/* The digits at *rp, at most n of them, as a number from..to. */
static int hp_number(const char **rp, int from, int to, int n, int *val)
{
	const char *p = *rp;
	int v = 0;

	while (isspace((unsigned char)*p))
		p++;
	if (*p < '0' || *p > '9')
		return 0;
	do {
		v = v * 10 + (*p++ - '0');
	} while (--n > 0 && v * 10 <= to && *p >= '0' && *p <= '9');
	if (v < from || v > to)
		return 0;
	*rp = p;
	*val = v;
	return 1;
}

/* Whether s begins with the first n characters of w, in either case. */
static int hp_prefix(const char *s, const char *w, size_t n)
{
	size_t i;

	for (i = 0; i < n; i++)
		if (tolower((unsigned char)s[i]) != tolower((unsigned char)w[i]))
			return 0;
	return 1;
}

/* One of the names at *rp, in full or its first three letters. */
static int hp_name(const char **rp, const char *const *tab, int n)
{
	size_t len;
	int i;

	for (i = 0; i < n; i++) {
		len = strlen(tab[i]);
		if (hp_prefix(*rp, tab[i], len)) {
			*rp += len;
			return i;
		}
		if (hp_prefix(*rp, tab[i], 3)) {
			*rp += 3;
			return i;
		}
	}
	return -1;
}

static void hp_set_wday(struct tm *tm)
{
	long d = hp_days_from_civil(tm->tm_year + 1900L, tm->tm_mon, tm->tm_mday);

	tm->tm_wday = (int)(((d + 4) % 7 + 7) % 7);
}

/* The month and the day of the month from the day of the year. */
static void hp_from_yday(struct tm *tm, struct hp_ptime *s)
{
	int l = hp_leap(tm->tm_year), m = 0;

	while (m < 12 && hp_mon_yday[l][m] <= tm->tm_yday)
		m++;
	if (m == 0)
		m = 1;
	if (!s->have_mon)
		tm->tm_mon = m - 1;
	if (!s->have_mday)
		tm->tm_mday = tm->tm_yday - hp_mon_yday[l][m - 1] + 1;
}

static const char *hp_parse(const char *rp, const char *fmt, struct tm *tm,
    struct hp_ptime *s)
{
	int val, neg, n, c;
	time_t secs;
	struct tm *lt;
	const char *sub;

	while (*fmt != '\0') {
		if (isspace((unsigned char)*fmt)) {
			while (isspace((unsigned char)*rp))
				rp++;
			fmt++;
			continue;
		}
		if (*fmt != '%') {
			if (*fmt++ != *rp++)
				return NULL;
			continue;
		}
		fmt++;
		/* The flags of strftime() mean nothing here. */
		while (*fmt == '-' || *fmt == '_' || *fmt == '0' ||
		    *fmt == '^' || *fmt == '#')
			fmt++;
		c = (unsigned char)*fmt++;
		if (c == 'E') {
			if (*fmt == '\0' || strchr("cCyYxX", *fmt) == NULL)
				return NULL;
			c = (unsigned char)*fmt++;
		} else if (c == 'O') {
			if (*fmt == '\0' || strchr("bBhdeHImMSUVWwy", *fmt) == NULL)
				return NULL;
			c = (unsigned char)*fmt++;
		}
		sub = NULL;
		switch (c) {
		case '%':
			if (*rp++ != '%')
				return NULL;
			break;
		case 'a':
		case 'A':
			if ((val = hp_name(&rp, hp_day_name, 7)) < 0)
				return NULL;
			tm->tm_wday = val;
			s->have_wday = 1;
			break;
		case 'b':
		case 'B':
		case 'h':
			if ((val = hp_name(&rp, hp_mon_name, 12)) < 0)
				return NULL;
			tm->tm_mon = val;
			s->have_mon = 1;
			s->want_xday = 1;
			break;
		case 'c':
			sub = "%a %b %e %H:%M:%S %Y";
			s->want_xday = 1;
			break;
		case 'C':
			if (!hp_number(&rp, 0, 99, 2, &val))
				return NULL;
			s->century = val;
			s->want_xday = 1;
			break;
		case 'd':
		case 'e':
			if (!hp_number(&rp, 1, 31, 2, &val))
				return NULL;
			tm->tm_mday = val;
			s->have_mday = 1;
			s->want_xday = 1;
			break;
		case 'F':
			sub = "%Y-%m-%d";
			s->want_xday = 1;
			break;
		case 'x':
		case 'D':
			sub = "%m/%d/%y";
			s->want_xday = 1;
			break;
		case 'k':
		case 'H':
			if (!hp_number(&rp, 0, 23, 2, &val))
				return NULL;
			tm->tm_hour = val;
			s->have_I = 0;
			break;
		case 'l':
		case 'I':
			if (!hp_number(&rp, 1, 12, 2, &val))
				return NULL;
			tm->tm_hour = val % 12;
			s->have_I = 1;
			break;
		case 'j':
			if (!hp_number(&rp, 1, 366, 3, &val))
				return NULL;
			tm->tm_yday = val - 1;
			s->have_yday = 1;
			break;
		case 'm':
			if (!hp_number(&rp, 1, 12, 2, &val))
				return NULL;
			tm->tm_mon = val - 1;
			s->have_mon = 1;
			s->want_xday = 1;
			break;
		case 'M':
			if (!hp_number(&rp, 0, 59, 2, &val))
				return NULL;
			tm->tm_min = val;
			break;
		case 'n':
		case 't':
			while (isspace((unsigned char)*rp))
				rp++;
			break;
		case 'p':
			if (hp_prefix(rp, "AM", 2))
				s->is_pm = 0;
			else if (hp_prefix(rp, "PM", 2))
				s->is_pm = 1;
			else
				return NULL;
			rp += 2;
			break;
		case 'r':
			sub = "%I:%M:%S %p";
			break;
		case 'R':
			sub = "%H:%M";
			break;
		case 's':
			if (*rp < '0' || *rp > '9')
				return NULL;
			secs = 0;
			do {
				secs = secs * 10 + (*rp++ - '0');
			} while (*rp >= '0' && *rp <= '9');
			if ((lt = localtime(&secs)) == NULL)
				return NULL;
			*tm = *lt;
			break;
		case 'S':
			if (!hp_number(&rp, 0, 61, 2, &val))
				return NULL;
			tm->tm_sec = val;
			break;
		case 'X':
		case 'T':
			sub = "%H:%M:%S";
			break;
		case 'u':
			if (!hp_number(&rp, 1, 7, 1, &val))
				return NULL;
			tm->tm_wday = val % 7;
			s->have_wday = 1;
			break;
		case 'g':
			if (!hp_number(&rp, 0, 99, 2, &val))
				return NULL;
			break;
		case 'G':
			if (*rp < '0' || *rp > '9')
				return NULL;
			while (*rp >= '0' && *rp <= '9')
				rp++;
			break;
		case 'U':
		case 'W':
			if (!hp_number(&rp, 0, 53, 2, &val))
				return NULL;
			s->week_no = val;
			if (c == 'U')
				s->have_uweek = 1;
			else
				s->have_wweek = 1;
			break;
		case 'V':
			if (!hp_number(&rp, 0, 53, 2, &val))
				return NULL;
			break;
		case 'w':
			if (!hp_number(&rp, 0, 6, 1, &val))
				return NULL;
			tm->tm_wday = val;
			s->have_wday = 1;
			break;
		case 'y':
			if (!hp_number(&rp, 0, 99, 2, &val))
				return NULL;
			tm->tm_year = val >= 69 ? val : val + 100;
			s->want_century = 1;
			s->want_xday = 1;
			break;
		case 'Y':
			if (!hp_number(&rp, 0, 9999, 4, &val))
				return NULL;
			tm->tm_year = val - 1900;
			s->want_century = 0;
			s->want_xday = 1;
			break;
		case 'Z':
			while (isalpha((unsigned char)*rp))
				rp++;
			break;
		case 'z':
			while (isspace((unsigned char)*rp))
				rp++;
			if (*rp == 'Z') {
				rp++;
				break;
			}
			if (*rp != '+' && *rp != '-')
				return NULL;
			neg = *rp++ == '-';
			(void)neg;
			val = 0;
			n = 0;
			while (n < 4 && *rp >= '0' && *rp <= '9') {
				val = val * 10 + (*rp++ - '0');
				n++;
				if (*rp == ':' && n == 2 && rp[1] >= '0' && rp[1] <= '9')
					rp++;
			}
			if (n == 2)
				val *= 100;
			else if (n != 4 || val % 100 >= 60)
				return NULL;
			break;
		default:
			return NULL;
		}
		if (sub != NULL && (rp = hp_parse(rp, sub, tm, s)) == NULL)
			return NULL;
	}
	return rp;
}

static char *hpux_strptime(const char *buf, const char *fmt, struct tm *tm)
{
	struct hp_ptime s;
	const char *rp;
	int wday, mday, mon, off;

	memset(&s, 0, sizeof s);
	s.century = -1;
	if ((rp = hp_parse(buf, fmt, tm, &s)) == NULL)
		return NULL;
	if (s.have_I && s.is_pm)
		tm->tm_hour += 12;
	if (s.century != -1) {
		if (s.want_century)
			tm->tm_year = tm->tm_year % 100 + (s.century - 19) * 100;
		else
			tm->tm_year = (s.century - 19) * 100;
	}
	/* The day of the week and of the year, when a date was read. */
	if (s.want_xday && !s.have_wday) {
		if (!(s.have_mon && s.have_mday) && s.have_yday) {
			hp_from_yday(tm, &s);
			s.have_mon = 1;
			s.have_mday = 1;
		}
		if (s.have_mon || (unsigned)tm->tm_mon <= 11)
			hp_set_wday(tm);
	}
	if (s.want_xday && !s.have_yday &&
	    (s.have_mon || (unsigned)tm->tm_mon <= 11))
		tm->tm_yday = hp_mon_yday[hp_leap(tm->tm_year)][tm->tm_mon] +
		    tm->tm_mday - 1;
	/* A week of the year and a day of the week make a date. */
	if ((s.have_uweek || s.have_wweek) && s.have_wday) {
		wday = tm->tm_wday;
		mday = tm->tm_mday;
		mon = tm->tm_mon;
		off = s.have_uweek ? 0 : 1;
		tm->tm_mday = 1;
		tm->tm_mon = 0;
		hp_set_wday(tm);
		if (s.have_mday)
			tm->tm_mday = mday;
		if (s.have_mon)
			tm->tm_mon = mon;
		if (!s.have_yday)
			tm->tm_yday = (7 - (tm->tm_wday - off)) % 7 +
			    (s.week_no - 1) * 7 + (wday - off + 7) % 7;
		if (!s.have_mday || !s.have_mon)
			hp_from_yday(tm, &s);
		tm->tm_wday = wday;
	}
	return (char *)rp;
}

#define HAVE_TIMEGM 1
#define timegm hpux_timegm
#define strptime hpux_strptime
