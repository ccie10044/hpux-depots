/*
 * Print what getopt_long() answers for the arguments given, call by call.
 * Built twice by tools/hpux-getopt.sh on a system that has a getopt_long()
 * of its own: once with tools/hpux-getopt.c and once with the system's, and
 * the two have to print the same. On HP-UX it is built with hpux-getopt.c
 * only, and what it prints is compared with hpux-getopt-test.want.
 * GETOPT_FIRST in the environment is a sign to put before the option string.
 *
 * Error messages go to standard error and are not compared: their wording
 * belongs to each implementation.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <getopt.h>

static int	flagvar;

static const struct option longopts[] = {
	{ "port",	required_argument,	NULL,		'p' },
	{ "format",	required_argument,	NULL,		'f' },
	{ "daemon",	no_argument,		NULL,		'D' },
	{ "one-off",	no_argument,		NULL,		'1' },
	{ "verbose",	no_argument,		NULL,		'V' },
	{ "client",	required_argument,	NULL,		'c' },
	{ "udp",	no_argument,		NULL,		'u' },
	{ "bitrate",	required_argument,	NULL,		'b' },
	{ "debug",	optional_argument,	NULL,		'd' },
	{ "help",	no_argument,		NULL,		'h' },
	{ "timestamps",	optional_argument,	NULL,		300 },
	{ "bidir",	no_argument,		NULL,		301 },
	{ "bind-dev",	required_argument,	NULL,		302 },
	{ "flagopt",	no_argument,		&flagvar,	7 },
	{ "pre",	no_argument,		NULL,		303 },
	{ "prefix",	no_argument,		NULL,		304 },
	{ "same-a",	no_argument,		NULL,		305 },
	{ "same-b",	no_argument,		NULL,		305 },
	{ NULL,		0,			NULL,		0 }
};

int
main(int argc, char **argv)
{
	char	opts[40];
	const char *first;
	int	r, idx, n;

	first = getenv("GETOPT_FIRST");
	sprintf(opts, "%.1s%s", first != NULL ? first : "", "p:f:D1Vc:ub:d::h");

	for (n = 0; n < 40; n++) {
		idx = -1;
		r = getopt_long(argc, argv, opts, longopts, &idx);
		if (r == -1)
			break;
		if (r > ' ' && r < 127)
			printf("r=%c", r);
		else
			printf("r=%d", r);
		printf(" arg=%s ind=%d idx=%d flag=%d",
		    optarg != NULL ? optarg : "(null)", optind, idx, flagvar);
		if (r == '?' || r == ':') {
			if (optopt > ' ' && optopt < 127)
				printf(" opt=%c", optopt);
			else
				printf(" opt=%d", optopt);
		}
		printf(" next=%s\n", optind < argc ? argv[optind] : "(none)");
	}
	printf("end ind=%d words:", optind);
	for (n = 1; n < argc; n++)
		printf(" %s", argv[n]);
	printf("\n");
	return (0);
}
