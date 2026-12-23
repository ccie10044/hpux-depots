/* HP-UX 11.11 compatibility for btop.

   The build force-includes this file in every source. It fills in the
   functions and constants that the 11.11 libc and headers lack.  */
#ifndef BTOP_HPUX_COMPAT_HPP
#define BTOP_HPUX_COMPAT_HPP
#ifdef __hpux

#include <sys/types.h>
#include <sys/param.h>
#include <sys/time.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#ifndef O_CLOEXEC
#define O_CLOEXEC 0
#endif
#ifndef HOST_NAME_MAX
#define HOST_NAME_MAX MAXHOSTNAMELEN
#endif
// 11.11 has CLOCK_REALTIME, CLOCK_VIRTUAL and CLOCK_PROFILE, and no monotonic clock.
#define CLOCK_MONOTONIC CLOCK_REALTIME

extern "C" int setresuid(uid_t, uid_t, uid_t);

inline int seteuid(uid_t uid) {
	return setresuid((uid_t)-1, uid, (uid_t)-1);
}

// putenv keeps the pointer, so the string is never freed.
inline int setenv(const char *name, const char *value, int overwrite) {
	if (not overwrite and getenv(name) != nullptr) return 0;
	const size_t len = strlen(name) + strlen(value) + 2;
	char *entry = static_cast<char *>(malloc(len));
	if (entry == nullptr) return -1;
	snprintf(entry, len, "%s=%s", name, value);
	return putenv(entry);
}

// Not atomic like the real pselect: a signal that lands between the mask
// change and select() is handled, and select() then waits out its timeout.
inline int pselect(int nfds, fd_set *rd, fd_set *wr, fd_set *ex,
		const struct timespec *timeout, const sigset_t *mask) {
	struct timeval tv;
	struct timeval *tvp = nullptr;
	if (timeout != nullptr) {
		tv.tv_sec = timeout->tv_sec;
		tv.tv_usec = timeout->tv_nsec / 1000;
		tvp = &tv;
	}
	sigset_t old;
	if (mask != nullptr) pthread_sigmask(SIG_SETMASK, mask, &old);
	const int rc = select(nfds, rd, wr, ex, tvp);
	const int saved = errno;
	if (mask != nullptr) pthread_sigmask(SIG_SETMASK, &old, nullptr);
	errno = saved;
	return rc;
}

inline int pthread_timedjoin_np(pthread_t thread, void **retval, const struct timespec *) {
	return pthread_join(thread, retval);
}

[[noreturn]] inline void quick_exit(int code) {
	_exit(code);
	__builtin_unreachable();  // <unistd.h> does not mark _exit() as noreturn
}

inline void setlinebuf(FILE *stream) {
	setvbuf(stream, nullptr, _IOLBF, 0);
}

// The C++ library was configured without the C99 math functions, because
// 11.11 has only some of them. round() is in libm and in <math.h>.
namespace std {
	using ::round;
}

#endif
#endif
