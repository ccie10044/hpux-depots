/* What parallel.c asks and HP-UX 11.11 answers through pstat(2) only. */
#include <sys/param.h>
#include <sys/pstat.h>
#define _SC_NPROCESSORS_ONLN 0
#define sysconf(what) hpux_cpus()
static long hpux_cpus(void)
{
	struct pst_dynamic d;

	return pstat_getdynamic(&d, sizeof d, 1, 0) == 1 ? d.psd_proc_cnt : 1;
}
static int getloadavg(double *load, int n)
{
	struct pst_dynamic d;

	if (pstat_getdynamic(&d, sizeof d, 1, 0) != 1)
		return -1;
	load[0] = d.psd_avg_1_min;
	return 1;
}
