/*
 * recipes/monplugins/sleeper.c: the process check_procs counts in the smoke
 * test. The recipe compiles it as "mpsleeptest" (11 characters: the libc
 * and ps know 14 of a command name), starts one, and stops it by its
 * process id.
 *
 * It waits for the number of seconds of its argument, 300 without one, and
 * ends by itself then. alarm() is set as well, by run.pl before the exec.
 */
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

int main(int argc, char **argv)
{
	unsigned int left = 300;

	if (argc > 1 && atoi(argv[1]) > 0)
		left = (unsigned int)atoi(argv[1]);
	puts("sleeping");
	fflush(stdout);
	while (left > 0)
		left = sleep(left);
	return 0;
}
