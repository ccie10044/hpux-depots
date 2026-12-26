/*
 * recipes/libxml2/probe.c: what libxml2 2.15.4 asks of HP-UX 11.11, tried
 * before configure with the compiler, the flags and the libraries of the
 * build:
 *
 *   gcc -O2 -include hpuxc99-printf.h -I/opt/libiconv/include probe.c \
 *       -L/opt/libiconv/lib -liconv -lm -L<shim> -lhpuxc99
 *   ./probe <a file to map>
 *
 * Every line starts with "probe: ". The recipe compares the lines whose
 * answer the library depends on and prints the rest for the log. The last
 * line is "probe: done"; a crash on the way leaves it out.
 *
 * Each block names the place in the sources it copies.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <stddef.h>
#include <limits.h>
#include <float.h>
#include <math.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <time.h>
#include <stdint.h>
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/mman.h>
#include <iconv.h>

#ifndef MAP_FAILED
#define MAP_FAILED ((void *) -1)
#endif

/* Not constants, so that GCC computes nothing of this at compile time. */
static volatile double vzero = 0.0;
static volatile double vone = 1.0;

static double pnan, pinf, ninf;

/* xmlXPathIsNaN() and xmlXPathIsInf() of xpath.c, word for word. */
static int
is_nan(double val)
{
#ifdef isnan
    return isnan(val);
#else
    return !(val == val);
#endif
}

static int
is_inf(double val)
{
#ifdef isinf
    return isinf(val) ? (val > 0 ? 1 : -1) : 0;
#else
    if (val >= pinf)
        return 1;
    if (val <= -pinf)
        return -1;
    return 0;
#endif
}

/* xmlStrVASPrintf() of xmlstring.c measures with a buffer of one byte. */
static int
measure(const char *fmt, ...)
{
    char empty[1];
    va_list ap;
    int res;

    va_start(ap, fmt);
    res = vsnprintf(empty, 1, fmt, ap);
    va_end(ap);
    return res;
}

static void
hex(char *dst, const unsigned char *src, size_t len)
{
    size_t i;

    for (i = 0; i < len; i++)
        sprintf(dst + 2 * i, "%02x", src[i]);
    dst[2 * len] = 0;
}

/* One conversion the way xmlIconvConvert() of encoding.c calls iconv(). */
static void
convert(const char *to, const char *from, const char *in, size_t inlen)
{
    iconv_t cd;
    char out[32], text[80];
    char *ip = (char *) in, *op = out;
    size_t il = inlen, ol = sizeof(out), res;

    cd = iconv_open(to, from);
    if (cd == (iconv_t) -1) {
        printf("probe: iconv %s -> %s: iconv_open failed, errno %d\n",
               from, to, errno);
        return;
    }
    res = iconv(cd, (void *) &ip, &il, &op, &ol);
    if (res == (size_t) -1) {
        printf("probe: iconv %s -> %s: iconv failed, errno %d\n",
               from, to, errno);
    } else {
        hex(text, (unsigned char *) out, sizeof(out) - ol);
        printf("probe: iconv %s -> %s: %s\n", from, to, text);
    }
    iconv_close(cd);
}

int
main(int argc, char **argv)
{
    char work[28], small[4], buf[43];
    int size, n;
    double d;
    float f;

    setvbuf(stdout, NULL, _IONBF, 0);

    /* What <math.h> and <float.h> define: xpath.c and xmlschemastypes.c
       take NAN and INFINITY only when both are macros, isnan and isinf
       only when each is a macro. */
#ifdef NAN
    printf("probe: NAN is a macro\n");
#else
    printf("probe: NAN is not a macro\n");
#endif
#ifdef INFINITY
    printf("probe: INFINITY is a macro\n");
#else
    printf("probe: INFINITY is not a macro\n");
#endif
#ifdef isnan
    printf("probe: isnan is a macro\n");
#else
    printf("probe: isnan is not a macro\n");
#endif
#ifdef isinf
    printf("probe: isinf is a macro\n");
#else
    printf("probe: isinf is not a macro\n");
#endif
#ifdef signbit
    printf("probe: signbit is a macro\n");
#else
    printf("probe: signbit is not a macro\n");
#endif
    printf("probe: DBL_DIG=%d\n", (int) DBL_DIG);

    /* xmlInitXPathInternal() of xpath.c. */
#if defined(NAN) && defined(INFINITY)
    pnan = NAN;
    pinf = INFINITY;
    ninf = -INFINITY;
    printf("probe: values from NAN and INFINITY\n");
#else
    {
        double zero = vzero;
        pnan = 0.0 / zero;
        pinf = 1.0 / zero;
        ninf = -pinf;
    }
    printf("probe: values from 0.0 / zero and 1.0 / zero\n");
#endif
    printf("probe: isnan nan=%d 1=%d inf=%d\n",
           is_nan(pnan) != 0, is_nan(vone) != 0, is_nan(pinf) != 0);
    printf("probe: isinf +inf=%d -inf=%d 1=%d nan=%d\n",
           is_inf(pinf), is_inf(ninf), is_inf(vone), is_inf(pnan));
    /* What the XPath operators make at run time. */
    d = vone / vzero;
    printf("probe: 1 div 0 isinf=%d\n", is_inf(d));
    d = -vone / vzero;
    printf("probe: -1 div 0 isinf=%d\n", is_inf(d));
    d = vzero / vzero;
    printf("probe: 0 div 0 isnan=%d\n", is_nan(d) != 0);
    d = pinf - pinf;
    printf("probe: inf - inf isnan=%d\n", is_nan(d) != 0);
    d = pnan;
    printf("probe: nan == nan is %d, nan < 1 is %d, nan > 1 is %d\n",
           d == d, d < vone, d > vone);

    /* The libm functions of xpath.c: floor(), ceil(), fmod(), pow(),
       log10() and fabs(). */
    printf("probe: floor(-1.5)=%g ceil(1.2)=%g fabs(-0.5)=%g\n",
           floor(-1.5 * vone), ceil(1.2 * vone), fabs(-0.5 * vone));
    printf("probe: fmod(5.5,2)=%g fmod(-7,3)=%g\n",
           fmod(5.5 * vone, 2.0), fmod(-7.0 * vone, 3.0));
    printf("probe: pow(10,3)=%g pow(10,-2)=%g\n",
           pow(10.0, 3.0 * vone), pow(10.0, -2.0 * vone));
    printf("probe: (int)log10(123456)=%d (int)log10(0.333)=%d\n",
           (int) log10(123456.0 * vone), (int) log10(0.333 * vone));
    d = fmod(pinf, 2.0);
    printf("probe: fmod(inf,2) isnan=%d\n", is_nan(d) != 0);
    d = floor(pnan);
    printf("probe: floor(nan) isnan=%d\n", is_nan(d) != 0);

    /* doXPathDump() of xmllint.c prints a number with "%0g". */
    printf("probe: %%0g 3.75=%0g 1.25=%0g 2=%0g 1e10=%0g third=%0g\n",
           3.75 * vone, 1.25 * vone, 2.0 * vone, 1e10 * vone, vone / 3.0);

    /* xmlXPathFormatNumber() of xpath.c: "%0.*f" for string(1 div 3),
       where integer_place is 0 and fraction_place is DBL_DIG, and
       "%*.*e" for string(100000 * 100000). It walks back from the
       returned size. */
    size = snprintf(work, sizeof(work), "%0.*f", DBL_DIG, vone / 3.0);
    printf("probe: %%0.*f third=%s size=%d\n", work, size);
    /* integer_place = DBL_DIG + EXPONENT_DIGITS + 1, EXPONENT_DIGITS 5. */
    size = snprintf(work, sizeof(work), "%*.*e", DBL_DIG + 5 + 1,
                    DBL_DIG - 1, 1e10 * vone);
    printf("probe: %%*.*e 1e10=[%s] size=%d\n", work, size);

    /* The return value of snprintf(): xmlSchemaNewMinLengthFacet() of
       xmlschemastypes.c measures with a null buffer, and
       xmlSchemaValDecimalCompareWithInteger() counts digits with it. */
    n = snprintf(NULL, 0, "%+d.0", (int) vone);
    printf("probe: snprintf(NULL, 0, \"%%+d.0\", 1)=%d\n", n);
    n = snprintf(buf, sizeof(buf), "%+ld.0", (long) (0x7fffffff * vone));
    printf("probe: snprintf(buf, 43, \"%%+ld.0\", 2147483647)=%d [%s]\n", n, buf);
    n = snprintf(small, sizeof(small), "%s", "abcdefgh");
    printf("probe: snprintf(small, 4, \"abcdefgh\")=%d [%s]\n", n, small);
    printf("probe: vsnprintf(empty, 1, \"%%s:%%d\", \"file.xml\", 12)=%d\n",
           measure("%s:%d", "file.xml", 12));

    /* xmlschemastypes.c reads xs:float and xs:double with sscanf(). */
    f = 0;
    d = 0;
    n = sscanf("1.5e3", "%f", &f);
    printf("probe: sscanf %%f 1.5e3=%g (%d)\n", (double) f, n);
    n = sscanf("-2.25", "%lf", &d);
    printf("probe: sscanf %%lf -2.25=%g (%d)\n", d, n);

    /* <stdint.h> is GCC's own: libxml.h wants intptr_t, timsort.h
       uint64_t and a shift of 1ULL. */
    printf("probe: uint64_t=%d intptr_t=%d\n",
           (int) sizeof(uint64_t), (int) sizeof(intptr_t));
    printf("probe: long=%d size_t=%d off_t=%d time_t=%d\n",
           (int) sizeof(long), (int) sizeof(size_t), (int) sizeof(off_t),
           (int) sizeof(time_t));
    {
        uint64_t one = (uint64_t) vone;
        printf("probe: 1ULL << 40 >> 32 = %lu\n",
               (unsigned long) ((one << 40) >> 32));
    }

    /* xmlInitEncodingInternal() of encoding.c. */
    {
        unsigned short int tst = 0x1234;
        unsigned char *ptr = (unsigned char *) &tst;

        printf("probe: byte order=%s\n", *ptr == 0x12 ? "big" : "little");
    }

    /* getTime() of xmllint.c, for --timing. */
    {
        struct timeval tv;

        tv.tv_sec = 0;
        n = gettimeofday(&tv, NULL);
        printf("probe: gettimeofday=%d %s\n", n,
               tv.tv_sec > 1000000000 ? "after 2001" : "no time");
    }

    /* xmllint --memory: fstat() and mmap() with PROT_READ and MAP_SHARED.
       libxml.h sets _FILE_OFFSET_BITS to 64 for the library and so does
       this file's command line. */
    if (argc > 1) {
        struct stat info;
        int fd = open(argv[1], O_RDONLY);
        void *base;

        if (fd < 0 || fstat(fd, &info) < 0) {
            printf("probe: mmap: cannot open %s, errno %d\n", argv[1], errno);
        } else {
            base = mmap(NULL, info.st_size, PROT_READ, MAP_SHARED, fd, 0);
            if (base == (void *) MAP_FAILED) {
                printf("probe: mmap failed, errno %d\n", errno);
            } else {
                printf("probe: mmap ok, first bytes [%.2s]\n", (char *) base);
                munmap(base, info.st_size);
            }
            close(fd);
        }
    }

    /* iconv is GNU libiconv, linked from its archive. encoding.c opens a
       converter with iconv_open("UTF-8", name) and iconv_open(name,
       "UTF-8"). */
#ifdef _LIBICONV_VERSION
    printf("probe: iconv.h is GNU libiconv 0x%04x\n", (unsigned) _LIBICONV_VERSION);
#else
    printf("probe: iconv.h is not GNU libiconv\n");
#endif
    convert("UTF-8", "ISO-8859-15", "\xa4", 1);
    convert("UTF-8", "UCS-4BE", "\0\0\x20\xac", 4);
    convert("UTF-8", "UCS-4LE", "\xac\x20\0\0", 4);
    convert("UTF-8", "UCS-2", "\x20\xac", 2);
    convert("Shift_JIS", "UTF-8", "\xe6\x97\xa5\xe6\x9c\xac", 6);
    convert("EUC-JP", "UTF-8", "\xe6\x97\xa5", 3);
    convert("ISO-8859-2", "UTF-8", "\xc5\x81", 2);

    printf("probe: done\n");
    return 0;
}
