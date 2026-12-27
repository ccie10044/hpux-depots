/* recipes/picocom/hpux.c: see hpux.h. */
#define PICOCOM_HPUX_C
#include "picocom-hpux.h"
#include <errno.h>
#include <sys/ioctl.h>
#include <sys/termiox.h>

#if (CSIZE | CSTOPB | CREAD | PARENB | PARODD | HUPCL | CLOCAL) & CRTSCTS
#error "the bit of CRTSCTS is a flag of c_cflag"
#endif

void hpux_makeraw(struct termios *t)
{
	t->c_iflag &= ~(IGNBRK | BRKINT | PARMRK | ISTRIP | INLCR | IGNCR | ICRNL | IXON);
	t->c_oflag &= ~OPOST;
	t->c_lflag &= ~(ECHO | ECHONL | ICANON | ISIG | IEXTEN);
	t->c_cflag &= ~(CSIZE | PARENB);
	t->c_cflag |= CS8;
}

/* A device without termiox (a pseudo-terminal) has no RTS/CTS. */
int hpux_tcgetattr(int fd, struct termios *t)
{
	struct termiox x;
	int e = errno;

	if (tcgetattr(fd, t) < 0)
		return -1;
	t->c_cflag &= ~CRTSCTS;
	if (ioctl(fd, TCGETX, &x) == 0) {
		if ((x.x_hflag & (RTSXOFF | CTSXON)) == (RTSXOFF | CTSXON))
			t->c_cflag |= CRTSCTS;
	} else {
		errno = e;
	}
	return 0;
}

int hpux_tcsetattr(int fd, int when, const struct termios *t)
{
	struct termios c = *t;
	struct termiox x;
	unsigned short h;
	int e = errno;

	c.c_cflag &= ~CRTSCTS;
	if (tcsetattr(fd, when, &c) < 0)
		return -1;
	if (ioctl(fd, TCGETX, &x) < 0) {
		errno = e;
		return 0;
	}
	h = x.x_hflag & ~(RTSXOFF | CTSXON);
	if (t->c_cflag & CRTSCTS)
		h |= RTSXOFF | CTSXON;
	if (h == x.x_hflag)
		return 0;
	x.x_hflag = h;
	return ioctl(fd, TCSETX, &x);
}

