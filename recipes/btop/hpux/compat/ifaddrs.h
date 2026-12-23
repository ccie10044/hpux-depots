/* HP-UX 11.11 has no <ifaddrs.h>. This declares the part of the interface
   that btop uses. The functions are in src/hpux/btop_collect.cpp.

   The member names stop at ifa_addr on purpose: <net/if.h> on HP-UX defines
   ifa_dstaddr and ifa_broadaddr as macros.  */
#ifndef BTOP_HPUX_IFADDRS_H
#define BTOP_HPUX_IFADDRS_H

#include <sys/types.h>
#include <sys/socket.h>

struct ifaddrs {
	struct ifaddrs *ifa_next;
	char *ifa_name;
	unsigned int ifa_flags;
	struct sockaddr *ifa_addr;
};

int getifaddrs(struct ifaddrs **ifap);
void freeifaddrs(struct ifaddrs *ifa);

#endif
