/*
 * Three functions that the libm of HP-UX 11.11 lacks and Redis calls. A long
 * double has 113 bits here, more than a long long.
 * With -DTEST: their test. Compile with -fno-builtin.
 */
#include <math.h>

float roundf(float x)
{
	double a = fabs(x), t = floor(a);	/* exact: every float is a double */

	if (x != x || a == 0 || t == a)
		return x;
	if (a - t >= 0.5)
		t += 1;
	return (float)(x < 0 ? -t : t);
}

long double ceill(long double x)
{
	long double h, r;
	long long i;

	if (x != x || x == 0)
		return x;
	if (x >= 4611686018427387904.0L || x <= -4611686018427387904.0L) {
		h = (long double)(double)x;	/* has no fraction any more */
		return h == x ? x : h + ceill(x - h);
	}
	i = (long long)x;
	r = (long double)i;
	return r < x ? r + 1 : r;
}

long long llroundl(long double x)
{
	long long i = (long long)x;
	long double r = x - (long double)i;

	return r >= 0.5L ? i + 1 : r <= -0.5L ? i - 1 : i;
}

#ifdef TEST
#include <stdio.h>

int main(void)
{
	static const struct { float x, y; } f[] = { { 0.5f, 1 }, { -0.5f, -1 },
		{ 0.49999997f, 0 }, { 1.5f, 2 }, { 2.5f, 3 }, { -2.5f, -3 },
		{ 2.4f, 2 }, { 8388607.5f, 8388608 }, { 16777216.0f, 16777216 },
		{ 1e30f, 1e30f }, { 0, 0 } };
	static const struct { long double x, y; } c[] = { { 0.1L, 1 }, { 1, 1 },
		{ 1.0000000000000000000000001L, 2 }, { -0.5L, 0 }, { -1.5L, -1 },
		{ 1000.5L, 1001 }, { 9007199254740993.25L, 9007199254740994.0L },
		{ 9223372036854775807.5L, 9223372036854775808.0L },
		{ 36893488147419103232.25L, 36893488147419103233.0L },
		{ -36893488147419103232.75L, -36893488147419103232.0L },
		{ 1e300L, 1e300L } };
	static const struct { long double x; long long y; } l[] = { { 0.5L, 1 },
		{ -0.5L, -1 }, { 2.5L, 3 }, { 2.49999999999999999999L, 2 },
		{ 9007199254740993.5L, 9007199254740994LL },
		{ 9223372036854775806.5L, 9223372036854775807LL }, { 0, 0 } };
	volatile float vf;
	volatile long double vl;
	int i, n = 0, bad = 0;

#define COUNT(a) (int)(sizeof(a) / sizeof(a[0]))
	for (i = 0; i < COUNT(f); i++, n++)
		if (vf = f[i].x, roundf(vf) != f[i].y)
			bad++, printf("roundf %g: %g\n", f[i].x, roundf(vf));
	for (i = 0; i < COUNT(c); i++, n++)
		if (vl = c[i].x, ceill(vl) != c[i].y)
			bad++, printf("ceill line %d: %g\n", i, (double)ceill(vl));
	for (i = 0; i < COUNT(l); i++, n++)
		if (vl = l[i].x, llroundl(vl) != l[i].y)
			bad++, printf("llroundl line %d\n", i);
	vl = 1e300L * 1e300L * 1e300L;
	vl = vl * vl * vl * vl * vl * vl * vl;	/* infinity */
	n += 2;
	if (ceill(vl) != vl)
		bad++, puts("ceill of infinity");
	vl = vl - vl;
	if (ceill(vl) == ceill(vl))
		bad++, puts("ceill of no number");
	printf("hpux-math: %d checks, %d bad\n", n, bad);
	return bad != 0;
}
#endif
