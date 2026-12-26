/*
 * recipes/libxslt/probe.c: what libxslt 1.1.45 asks of HP-UX 11.11 and of
 * the libxml2 under it, tried before configure with the compiler, the
 * flags and the libraries of the build:
 *
 *   gcc -O2 -I<libxml2>/include/libxml2 probe.c \
 *       -L<archives> -lxml2 -liconv -lhpuxc99 -lm
 *   ./probe
 *
 * Every line starts with "probe: ". The recipe compares the lines whose
 * answer the build depends on and prints the rest for the log. The last
 * line is "probe: done"; a crash on the way leaves it out.
 *
 * Like the sources of libxslt, this file is compiled without the printf
 * header of tools/hpuxc99.h: what it prints goes to the libc.
 *
 * Each block names the place in the sources it copies.
 */
/* libxslt/libxslt.h sets these two before any system header. */
#ifndef _LARGEFILE_SOURCE
#define _LARGEFILE_SOURCE
#endif
#ifndef _FILE_OFFSET_BITS
#define _FILE_OFFSET_BITS 64
#endif

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <limits.h>
#include <float.h>
#include <math.h>
#include <errno.h>
#include <time.h>
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/time.h>

#include <libxml/xmlversion.h>
#include <libxml/parser.h>
#include <libxml/tree.h>
#include <libxml/xpath.h>
#include <libxml/xpathInternals.h>

/* Was NAN a macro of <math.h>? Asked before the stand-in below. */
#ifdef NAN
#define PROBE_NAN_MACRO "yes"
#else
#define PROBE_NAN_MACRO "no"
#endif
#ifdef INFINITY
#define PROBE_INF_MACRO "yes"
#else
#define PROBE_INF_MACRO "no"
#endif

/* recipes/libxslt/nan-hpux.patch puts these three lines into
 * libexslt/math.c and libexslt/date.c. */
#ifndef NAN
#define NAN (__builtin_nan(""))
#endif

/* Not constants, so that GCC computes nothing of this at compile time. */
static volatile double vzero = 0.0;
static volatile double vone = 1.0;
/* Forty bytes; see the snprintf() block in main(). */
static const char *volatile vprefix = "a-prefix-of-forty-bytes-0123456789abcdef";

/* exsltMathMin() of libexslt/math.c: "return(NAN);" from a function. */
static double
give_nan(void)
{
    return (NAN);
}

/*
 * XSLT_GET_VAR_STR of libxslt/xsltutils.c, the only place where libxslt
 * depends on what vsnprintf() returns: xsltTransformError() formats every
 * message with it. 150 bytes first; then the size C99 reports, or 100
 * bytes more when the libc says -1.
 */
static int first_return = 12345;

static char *
get_var_str(const char *msg, ...)
{
    int size, chars;
    char *str, *larger;
    va_list ap;

    str = (char *) malloc(150);
    if (str == NULL)
        return NULL;
    size = 150;
    while (size < 64000) {
        va_start(ap, msg);
        chars = vsnprintf(str, size, msg, ap);
        va_end(ap);
        if (first_return == 12345)
            first_return = chars;
        if ((chars > -1) && (chars < size))
            break;
        if (chars > -1)
            size += chars + 1;
        else
            size += 100;
        if ((larger = (char *) realloc(str, size)) == NULL) {
            free(str);
            return NULL;
        }
        str = larger;
    }
    return str;
}

static void
stamp(char *buf, size_t len, const struct tm *tm)
{
    if (tm == NULL) {
        snprintf(buf, len, "null");
        return;
    }
    snprintf(buf, len, "%04d-%02d-%02dT%02d:%02d:%02d", tm->tm_year + 1900,
             tm->tm_mon + 1, tm->tm_mday, tm->tm_hour, tm->tm_min,
             tm->tm_sec);
}

int
main(void)
{
    double nanv, pinf, ninf, d;
    char buf[128], buf2[128], longarg[401];
    char *str;
    xmlChar *xs;
    time_t secs;
    struct tm *tb;
    struct timeval tv;
    int i, rc;

    /*
     * The libxml2 the build takes. configure is given LIBXML_CFLAGS and
     * LIBXML_LIBS and then compares no version: the recipe does, with
     * these two numbers. xmlParserVersion is the one inside the archive.
     */
    LIBXML_TEST_VERSION
    printf("probe: libxml2 headers %d (%s), archive %s\n", LIBXML_VERSION,
           LIBXML_DOTTED_VERSION, xmlParserVersion);
    printf("probe: libxml2 has"
#ifdef LIBXML_XPATH_ENABLED
           " XPath"
#endif
#ifdef LIBXML_HTML_ENABLED
           " HTML"
#endif
#ifdef LIBXML_OUTPUT_ENABLED
           " Output"
#endif
#ifdef LIBXML_CATALOG_ENABLED
           " Catalog"
#endif
#ifdef LIBXML_XINCLUDE_ENABLED
           " XInclude"
#endif
#ifdef LIBXML_DEBUG_ENABLED
           " Debug"
#endif
#ifdef LIBXML_ICONV_ENABLED
           " Iconv"
#endif
#ifdef LIBXML_THREAD_ENABLED
           " Threads"
#endif
#ifdef LIBXML_MODULES_ENABLED
           " Modules"
#endif
           "\n");

    /* For the log: either way compiles, with the patch. */
    printf("probe: <math.h> has a NAN macro: %s, an INFINITY macro: %s\n",
           PROBE_NAN_MACRO, PROBE_INF_MACRO);

    /*
     * NaN and infinity as libxslt meets them. libexslt returns NAN and
     * tests with xmlXPathIsNaN(); numbers.c (format-number, xsl:number)
     * and the sort of xsltutils.c test with xmlXPathIsNaN() and
     * xmlXPathIsInf() of the libxml2 archive.
     */
    nanv = give_nan();
    pinf = vone / vzero;
    ninf = -vone / vzero;
    printf("probe: NAN isnan=%d self-equal=%d less-than-1=%d\n",
           xmlXPathIsNaN(nanv), nanv == nanv, nanv < vone);
    printf("probe: 0 div 0 isnan=%d, 1 isnan=%d\n",
           xmlXPathIsNaN(vzero / vzero), xmlXPathIsNaN(vone));
    printf("probe: isinf +inf=%d -inf=%d 1=%d nan=%d\n", xmlXPathIsInf(pinf),
           xmlXPathIsInf(ninf), xmlXPathIsInf(vone), xmlXPathIsInf(nanv));

    /*
     * string() of a number is libxml2's: xmlXPathFormatNumber() of
     * xpath.c. An integer inside the int range is printed with "%d",
     * anything above 1E9 (UPPER_DOUBLE) in scientific notation with
     * fifteen digits and the zeros trimmed. The smoke test expects these.
     */
    xs = xmlXPathCastNumberToString(8589934592.0 * vone);
    printf("probe: string(2**33)=%s\n", xs ? (const char *) xs : "null");
    xmlFree(xs);
    xs = xmlXPathCastNumberToString(1000000000.0 * vone);
    printf("probe: string(1e9)=%s\n", xs ? (const char *) xs : "null");
    xmlFree(xs);
    xs = xmlXPathCastNumberToString(vone + 0.5);
    printf("probe: string(1.5)=%s\n", xs ? (const char *) xs : "null");
    xmlFree(xs);
    xs = xmlXPathCastNumberToString(pinf);
    printf("probe: string(1 div 0)=%s\n", xs ? (const char *) xs : "null");
    xmlFree(xs);
    xs = xmlXPathCastNumberToString(ninf);
    printf("probe: string(-1 div 0)=%s\n", xs ? (const char *) xs : "null");
    xmlFree(xs);
    xs = xmlXPathCastNumberToString(nanv);
    printf("probe: string(NAN)=%s\n", xs ? (const char *) xs : "null");
    xmlFree(xs);

    /*
     * libm. numbers.c calls floor(), fmod(), pow() and fabs() for
     * format-number() and xsl:number; libexslt/math.c hands math:sqrt,
     * power, log, exp, sin, cos, tan, asin, acos, atan and atan2 straight
     * to the function of that name; date.c calls floor() and fmod().
     */
    printf("probe: floor(-1.5)=%g floor(1234567.5)=%.1f fabs(-0.5)=%g\n",
           floor(-1.5 * vone), floor(1234567.5 * vone), fabs(-0.5 * vone));
    printf("probe: fmod(1234567,10)=%g fmod(-7,3)=%g fmod(125,60)=%g\n",
           fmod(1234567.0 * vone, 10.0), fmod(-7.0 * vone, 3.0),
           fmod(125.0 * vone, 60.0));
    /* xsltFormatNumberConversion(): scale = pow(10.0, digits). */
    printf("probe: pow(10,0)=%g pow(10,1)=%g pow(10,2)=%g pow(2,10)=%g\n",
           pow(10.0, vzero), pow(10.0, vone), pow(10.0, 2.0 * vone),
           pow(2.0 * vone, 10.0));
    printf("probe: sqrt(16)=%g exp(0)=%g log(1)=%g\n", sqrt(16.0 * vone),
           exp(vzero), log(vone));
    printf("probe: sin(0)=%g cos(0)=%g tan(0)=%g\n", sin(vzero), cos(vzero),
           tan(vzero));
    printf("probe: asin(0)=%g acos(1)=%g atan(0)=%g atan2(0,1)=%g\n",
           asin(vzero), acos(vone), atan(vzero), atan2(vzero, vone));
    /*
     * The rounding of xsltFormatNumberConversion() for the two numbers
     * of the smoke test, as numbers.c does it: half a unit of the last
     * digit is added, the rest below that digit cut with fmod().
     */
    d = 1234567.5 * vone;
    d += .5 / pow(10.0, 2.0);
    d -= fmod(d, 1 / pow(10.0, 2.0));
    printf("probe: format-number 1234567.5 as #,##0.00: integer %.0f, fraction %.0f\n",
           floor(d), floor(pow(10.0, 2.0) * (d - floor(d)) + 0.5));
    d = 42.7 * vone;
    d += .5 / pow(10.0, 1.0);
    d -= fmod(d, 1 / pow(10.0, 1.0));
    printf("probe: format-number 42.7 as 0.0: integer %.0f, fraction %.0f\n",
           floor(d), floor(pow(10.0, 1.0) * (d - floor(d)) + 0.5));

    /*
     * Messages. For the log: what this libc's vsnprintf() returns for a
     * text that does not fit (C99: the length; 11.11: -1). Compared: the
     * loop of XSLT_GET_VAR_STR arrives at the whole text either way.
     */
    memset(longarg, 'x', 400);
    longarg[400] = '\0';
    str = get_var_str("xsl:element: The effective name '%s' is not a valid QName.\n",
                      longarg);
    printf("probe: vsnprintf() of a longer text into 150 bytes returned %d\n",
           first_return);
    i = str ? (int) strlen(str) : -1;
    if (i > 0 && str[i - 1] == '\n')
        str[i - 1] = '\0';
    printf("probe: XSLT_GET_VAR_STR: %d bytes, the end is [%s]\n", i,
           i > 21 ? str + i - 22 : "?");
    free(str);
    /* functions.c, generate-id(): snprintf(str, 30, "id%lu", id). */
    rc = snprintf(buf, 30, "id%lu", 4294967295UL);
    printf("probe: snprintf \"id%%lu\"=[%s]\n", buf);
    /* namespaces.c: snprintf(pref, 30, "%s_%d", prefix, counter). */
    rc = snprintf(buf, 30, "%s_%d", "ns", 7);
    printf("probe: snprintf \"%%s_%%d\"=[%s]\n", buf);
    /*
     * The same call with a prefix that does not fit: nothing in
     * namespaces.c looks at the return value, the 30 bytes are used as a
     * string. The return value is for the log (C99: 42; 11.11: -1); what
     * the build depends on is the zero byte at the end of the 30.
     */
    memset(buf, 'X', 63);
    buf[63] = '\0';
    rc = snprintf(buf, 30, "%s_%d", vprefix, 7);
    printf("probe: snprintf() of 42 bytes into 30 returned %d\n", rc);
    printf("probe: snprintf() of 42 bytes into 30 left a string of %d bytes\n",
           (int) strlen(buf));

    /*
     * Time. libexslt/date.c, exsltDateCurrent(): the build is configured
     * with ac_cv_func_gmtime_r=no and ac_cv_func_localtime_r=no (HP's
     * <time.h> declares the _r functions only under _REENTRANT), so it
     * calls gmtime() and localtime() and copies the struct. With
     * SOURCE_DATE_EPOCH it takes gmtime() for both. The zone is the
     * difference of the two, "Z" when there is none: the recipe runs
     * everything under TZ=UTC0.
     */
    secs = (time_t) strtol("1000000000", NULL, 10);
    tb = gmtime(&secs);
    stamp(buf, sizeof(buf), tb);
    tb = localtime(&secs);
    stamp(buf2, sizeof(buf2), tb);
    printf("probe: gmtime(1000000000)=%s\n", buf);
    printf("probe: localtime(1000000000)=%s under TZ=%s\n", buf2,
           getenv("TZ") ? getenv("TZ") : "(not set)");
    secs = time(NULL);
    printf("probe: time() is after 2026-01-01: %d\n", secs > 1767225600);

    /*
     * xsltutils.c, xsltTimestamp(), which --profile uses (WITH_PROFILER),
     * and xsltproc's own timer for --timing: gettimeofday(). The recipe
     * configures with ac_cv_func_clock_gettime=no: HP's <time.h> has
     * neither CLOCK_MONOTONIC nor CLOCK_HIGHRES, so clock_gettime() would
     * read the same clock.
     */
#ifdef CLOCK_MONOTONIC
    printf("probe: CLOCK_MONOTONIC is defined\n");
#else
    printf("probe: CLOCK_MONOTONIC is not defined\n");
#endif
    tv.tv_sec = 0;
    rc = gettimeofday(&tv, NULL);
    printf("probe: gettimeofday=%d %s\n", rc,
           tv.tv_sec > 1767225600 ? "after 2026-01-01" : "before 2026");

    /* For the log. */
    printf("probe: sizeof long=%d time_t=%d off_t=%d size_t=%d\n",
           (int) sizeof(long), (int) sizeof(time_t), (int) sizeof(off_t),
           (int) sizeof(size_t));
    printf("probe: DBL_MAX_10_EXP=%d RAND_MAX=%d\n", DBL_MAX_10_EXP,
           (int) RAND_MAX);

    xmlCleanupParser();
    printf("probe: done\n");
    return 0;
}
