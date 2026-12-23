/*
 * Print the sizes pstat keeps for every process with a given name, in KB.
 * ps -o vsz on 11.11 adds up text, data and stack and leaves out mmap, which
 * is where GCC keeps its memory: cc1plus at 72 MB in ps was 418 MB resident.
 *
 *   gcc -O1 -o /build/tmp/pstat-sz /sd/xfer/tools/pstat-sz.c
 *   /build/tmp/pstat-sz cc1plus
 */
#define _PSTAT64
#include <sys/param.h>
#include <sys/pstat.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv)
{
	struct pst_status pst[32];
	const char *want = argc > 1 ? argv[1] : "cc1plus";
	long long kb = sysconf(_SC_PAGE_SIZE) / 1024;
	int n, i, idx = 0;

	while ((n = pstat_getproc(pst, sizeof(pst[0]), 32, idx)) > 0) {
		for (i = 0; i < n; i++)
			if (strcmp(pst[i].pst_ucomm, want) == 0)
				printf("pid=%lld rss=%lld data=%lld vdata=%lld text=%lld vtext=%lld stack=%lld mmap=%lld vmmap=%lld shm=%lld\n",
				    (long long)pst[i].pst_pid, pst[i].pst_rssize * kb,
				    pst[i].pst_dsize * kb, pst[i].pst_vdsize * kb,
				    pst[i].pst_tsize * kb, pst[i].pst_vtsize * kb,
				    pst[i].pst_ssize * kb, pst[i].pst_mmsize * kb,
				    pst[i].pst_vmmsize * kb, pst[i].pst_shmsize * kb);
		idx = pst[n - 1].pst_idx + 1;
	}
	return 0;
}
