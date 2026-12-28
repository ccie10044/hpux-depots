/* cacheflush() of Gforth's arch/hppa/cache.c, written anew for HP-UX 11.11:
   GNU as wants the space register of fic, and the one in which the address
   lies has to be looked up (ldsid), as GCC does it for its trampolines.  */
#include <stddef.h>

void cacheflush(void *address, size_t size, size_t linewidth)
{
	size_t start = (size_t) address & -linewidth;
	size_t end = (size_t) address + size, p, space, saved;

	for (p = start; p < end; p += linewidth)
		asm volatile("fdc %%r0(%0)" : : "r" (p) : "memory");
	asm volatile("sync" : : : "memory");
	for (p = start; p < end; p += linewidth)
		asm volatile("mfsp %%sr0,%1\n\t"
			     "ldsid (%2),%0\n\t"
			     "mtsp %0,%%sr0\n\t"
			     "fic %%r0(%%sr0,%2)\n\t"
			     "mtsp %1,%%sr0"
			     : "=&r" (space), "=&r" (saved) : "r" (p) : "memory");
	/* The new code may run seven instructions after the sync. */
	asm volatile("sync\n\tnop\n\tnop\n\tnop\n\tnop\n\tnop\n\tnop\n\tnop" : : : "memory");
}
