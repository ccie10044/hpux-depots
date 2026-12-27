/* recipes/picocom/hpux.h: what HP-UX 11.11 does another way than the systems
 * picocom 3.1 knows. Included in front of every file. */
#ifndef PICOCOM_HPUX_H
#define PICOCOM_HPUX_H
#include <termios.h>
/* RTS/CTS flow control is not a flag of c_cflag here but the RTSXOFF and
 * CTSXON of TCSETX, termiox(7). A bit that c_cflag does not use stands for
 * it, and never reaches the system. */
#ifndef CRTSCTS
#define CRTSCTS 0x40000000
#endif
void hpux_makeraw(struct termios *t);
int hpux_tcgetattr(int fd, struct termios *t);
int hpux_tcsetattr(int fd, int when, const struct termios *t);
/* The modem lines: TIOCMGET, TIOCMBIS and TIOCMBIC are in this header and not
 * in <sys/ioctl.h>, where picocom looks; their values come from modem.h. */
#include <sys/modem.h>
#include <sys/termio.h>
/* picocom.c calls it in uucp_lock(), above its definition. */
int pinfo(const char *format, ...);
#ifndef PICOCOM_HPUX_C
#define cfmakeraw hpux_makeraw
#define tcgetattr hpux_tcgetattr
#define tcsetattr hpux_tcsetattr
#endif
#endif
