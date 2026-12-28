/* round_dec(x, k): x with k digits behind the point, as printf("%.*f") of the
   GNU C library gives them. The printf of HP-UX 11.11 makes 0.0 of 0.05 with
   one digit; the double is a little more than 0.05, so 0.1 is right. A long
   double holds x * 10^k without a rounding for k up to 16. recipes/newlisp
   puts this file into nl-math.c. */
static double round_dec(double x, int k)
{
	long double p = 1.0L, q, rest;
	double a = x < 0 ? -x : x;
	long long n;

	while (k-- > 0)
		p *= 10.0L;
	q = a * p;
	/* no digits to lose (or not a number) */
	if (!(q < 9007199254740992.0L))
		return x;
	n = (long long) q;
	rest = q - (long double) n;
	if (rest > 0.5L || (rest == 0.5L && (n & 1) != 0))
		n++;
	a = (double) ((long double) n / p);
	return x < 0 ? -a : a;
}
