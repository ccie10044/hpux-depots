/*
 * getopt_long() for HP-UX 11.11.
 *
 * It does what glibc's does when POSIXLY_CORRECT is set: options end at the
 * first argument that is not one, and the arguments are never moved. A long
 * option may be cut short as far as it stays unlike every other one, and
 * takes its argument as "--name=value" or, when the argument is required, as
 * the next word. A leading '+' in the option string is accepted and means
 * what is done anyway; a leading '-' and "W;" are not known here.
 *
 * tools/hpux-getopt-test.c runs the same calls through this file and through
 * the getopt_long() of the system it is built on; hpux-getopt-test.want is
 * what glibc 2.43 answered.
 */
#include <stdio.h>
#include <string.h>

#include "getopt.h"

/* What is left of an argument that holds several short options. */
static const char	*hpux_next = "";

static int
hpux_same(const struct option *a, const struct option *b)
{
	return (a->has_arg == b->has_arg && a->flag == b->flag &&
	    a->val == b->val);
}

int
getopt_long(int argc, char * const *argv, const char *optstring,
    const struct option *longopts, int *longindex)
{
	const struct option	*o, *found;
	const char		*arg, *eq, *spec;
	size_t			 len;
	int			 c, i, idx, quiet, colon, ambiguous;

	optarg = NULL;
	if (optind == 0) {		/* glibc: start over */
		optind = 1;
		hpux_next = "";
	}
	if (*optstring == '+' || *optstring == '-')
		optstring++;
	colon = (*optstring == ':');
	quiet = (colon || opterr == 0);

	if (*hpux_next == '\0') {
		if (optind >= argc)
			return (-1);
		arg = argv[optind];
		if (arg[0] != '-' || arg[1] == '\0')
			return (-1);		/* an operand, or "-" */
		if (arg[1] == '-' && arg[2] == '\0') {
			optind++;		/* "--" ends the options */
			return (-1);
		}
		if (arg[1] == '-' && longopts != NULL) {
			arg += 2;
			eq = strchr(arg, '=');
			len = (eq != NULL) ? (size_t)(eq - arg) : strlen(arg);
			found = NULL;
			idx = 0;
			ambiguous = 0;
			for (i = 0, o = longopts; o->name != NULL; o++, i++) {
				if (strncmp(o->name, arg, len) != 0)
					continue;
				if (strlen(o->name) == len) {
					found = o;	/* the whole name */
					idx = i;
					ambiguous = 0;
					break;
				}
				if (found == NULL) {
					found = o;
					idx = i;
				} else if (!hpux_same(found, o))
					ambiguous = 1;
			}
			optind++;
			if (ambiguous) {
				if (!quiet)
					fprintf(stderr,
					    "%s: option '--%.*s' is ambiguous\n",
					    argv[0], (int)len, arg);
				optopt = 0;
				return ('?');
			}
			if (found == NULL) {
				if (!quiet)
					fprintf(stderr,
					    "%s: unrecognized option '--%.*s'\n",
					    argv[0], (int)len, arg);
				optopt = 0;
				return ('?');
			}
			if (eq != NULL) {
				if (found->has_arg == no_argument) {
					if (!quiet)
						fprintf(stderr, "%s: option '--%s'"
						    " doesn't allow an argument\n",
						    argv[0], found->name);
					optopt = found->val;
					return ('?');
				}
				optarg = (char *)eq + 1;
			} else if (found->has_arg == required_argument) {
				if (optind >= argc) {
					if (!quiet)
						fprintf(stderr, "%s: option '--%s'"
						    " requires an argument\n",
						    argv[0], found->name);
					optopt = found->val;
					return (colon ? ':' : '?');
				}
				optarg = argv[optind++];
			}
			if (longindex != NULL)
				*longindex = idx;
			if (found->flag != NULL) {
				*found->flag = found->val;
				return (0);
			}
			return (found->val);
		}
		hpux_next = arg + 1;
	}

	/* A short option: the next character of this argument. */
	c = (unsigned char)*hpux_next++;
	spec = (c == ':' || c == ';') ? NULL : strchr(optstring, c);
	if (*hpux_next == '\0')
		optind++;		/* the argument is used up */
	if (spec == NULL) {
		if (!quiet)
			fprintf(stderr, "%s: invalid option -- '%c'\n",
			    argv[0], c);
		optopt = c;
		return ('?');
	}
	if (spec[1] == ':') {
		if (*hpux_next != '\0') {
			optarg = (char *)hpux_next;	/* -p5201 */
			hpux_next = "";
			optind++;
		} else if (spec[2] != ':') {
			if (optind >= argc) {
				if (!quiet)
					fprintf(stderr, "%s: option requires"
					    " an argument -- '%c'\n",
					    argv[0], c);
				optopt = c;
				return (colon ? ':' : '?');
			}
			optarg = argv[optind++];	/* -p 5201 */
		}
		/* An optional argument has to be attached: -d3. */
	}
	return (c);
}
