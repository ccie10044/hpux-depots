/*
 * Force-included (gcc -include) into every source file of a package that
 * prints with the C99 length modifiers. It sends the package's printf calls
 * to tools/hpuxc99.c, its iconv calls to tools/hpuxc99-iconv.c and its fflush
 * calls to tools/hpux-fflush.c, and so
 * must not include anything itself: the package's own config.h has to come
 * before any system header.
 */
#define printf		hpux_printf
#define fprintf		hpux_fprintf
#define sprintf		hpux_sprintf
#define snprintf	hpux_snprintf
#define vprintf		hpux_vprintf
#define vfprintf	hpux_vfprintf
#define vsprintf	hpux_vsprintf
#define vsnprintf	hpux_vsnprintf
#define iconv		hpux_iconv
#define fflush		hpux_fflush
