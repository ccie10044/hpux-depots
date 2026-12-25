/*
 * getopt_long() for HP-UX 11.11, whose libc has getopt() only and no
 * <getopt.h>. tools/hpux-getopt.sh puts this file in <dir>/include/getopt.h.
 */
#ifndef HPUX_GETOPT_H
#define HPUX_GETOPT_H

#ifdef __cplusplus
extern "C" {
#endif

/* The variables of the libc getopt(): the two functions share them. */
extern char	*optarg;
extern int	 optind, opterr, optopt;

#define no_argument		0
#define required_argument	1
#define optional_argument	2

struct option {
	const char	*name;
	int		 has_arg;
	int		*flag;
	int		 val;
};

int	getopt_long(int, char * const *, const char *,
	    const struct option *, int *);

#ifdef __cplusplus
}
#endif

#endif
