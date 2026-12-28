# pty.pl: tests/ptwrap.c of yash with a pseudo-terminal of HP-UX, from stdin to stdout.
undef $/;
$_ = <STDIN>;
s{(    if \(slave_fd != STDIN_FILENO\)\n        errno_exit\("cannot open slave pseudo-terminal at stdin"\);\n)}{$1    /* On HP-UX a slave is a terminal, and the controlling one, only with these. */
    if (ioctl(slave_fd, I_PUSH, "ptem") < 0 || ioctl(slave_fd, I_PUSH, "ldterm") < 0)
        errno_exit("cannot push the terminal modules");
    struct termios t;
    if (tcgetattr(slave_fd, &t) < 0)
        errno_exit("tcgetattr");
    t.c_iflag = ICRNL | IXON;
    t.c_oflag = OPOST | ONLCR;
    t.c_lflag = ISIG | ICANON | ECHO | ECHOE | ECHOK;
    t.c_cflag = CS8 | CREAD | B38400;
    t.c_cc[VINTR] = 3; t.c_cc[VQUIT] = 28; t.c_cc[VERASE] = 127;
    t.c_cc[VKILL] = 21; t.c_cc[VEOF] = 4; t.c_cc[VSUSP] = 26;
    if (tcsetattr(slave_fd, TCSANOW, &t) < 0)
        errno_exit("tcsetattr");
} or die "ptwrap.c: no place\n";
s{#include <sys/wait.h>\n}{#include <sys/wait.h>\n#include <stropts.h>\n} or die "ptwrap.c: no include\n";
print;
