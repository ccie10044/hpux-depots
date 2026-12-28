/* peer.c <name file> <log file>: the device at the other end of the line, for
 * the test of picocom. Opens a pseudo-terminal, writes the name of its slave
 * to the first file, logs every byte that comes in and answers a line "x"
 * with "sw1#ok x". Ends at the line "bye", or after two minutes. */
#define _XOPEN_SOURCE 600
#define _XOPEN_SOURCE_EXTENDED 1
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#ifdef __hpux
#include <stropts.h>
#endif

int main(int argc, char **argv)
{
	char line[256], out[300], c, *name;
	size_t n = 0;
	int m, s;
	FILE *f, *log;

	if (argc != 3 || (log = fopen(argv[2], "w")) == NULL)
		return 2;
	alarm(120);
	m = open("/dev/ptmx", O_RDWR | O_NOCTTY);
	if (m < 0 || grantpt(m) < 0 || unlockpt(m) < 0 || (name = ptsname(m)) == NULL) {
		perror("peer: no pseudo-terminal");
		return 1;
	}
	/* Held open, so that the master sees no hangup between two callers. */
	s = open(name, O_RDWR | O_NOCTTY);
	if (s < 0 || (f = fopen(argv[1], "w")) == NULL) {
		perror(name);
		return 1;
	}
#ifdef __hpux
	/* Without them the slave is no terminal, and the first tcsetattr() of
	 * a caller waits for ever. */
	if (ioctl(s, I_PUSH, "ptem") < 0 || ioctl(s, I_PUSH, "ldterm") < 0) {
		perror("peer: I_PUSH");
		return 1;
	}
#endif
	fprintf(f, "%s\n", name);
	fclose(f);
	while (read(m, &c, 1) == 1) {
		fputc(c, log);
		fflush(log);
		if (c != '\r' && c != '\n') {
			if (n < sizeof(line) - 1)
				line[n++] = c;
			continue;
		}
		line[n] = '\0';
		n = 0;
		if (strcmp(line, "bye") == 0)
			return 0;
		if (line[0] == '\0')
			continue;
		sprintf(out, "sw1#ok %s\r\n", line);
		if (write(m, out, strlen(out)) < 0)
			return 1;
	}
	perror("peer: read");
	return 1;
}
