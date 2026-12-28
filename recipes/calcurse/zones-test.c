/* zones-test < zones-times.txt: hpux_zone_time() against the times of Python. */
#include <stdio.h>
#include <time.h>

int hpux_zone_time(const char *, int, int, int, int, int, time_t *);

int main(void)
{
	char n[100];
	int y, m, d, h, mi, bad = 0, all = 0;
	long want;
	time_t t;

	while (scanf("%99s %d %d %d %d %d %ld", n, &y, &m, &d, &h, &mi, &want) == 7) {
		all++;
		if (!hpux_zone_time(n, y, m, d, h, mi, &t) || t != want) {
			bad++;
			printf("%s %d-%d-%d %d:%d: %ld, not %ld\n", n, y, m, d, h, mi, (long)t, want);
		}
	}
	if (hpux_zone_time("Europe/Nowhere", 2027, 1, 1, 0, 0, &t))
		bad++;
	printf("zones: %d times, %d differ\n", all, bad);
	return bad != 0 || all < 100;
}
