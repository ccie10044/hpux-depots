/*
 * For testbound only, never for a program of the package: numbers that anyone
 * can foretell. testbound is started 483 times, and each start would take a key
 * from prngd, which has nothing left for the logins of the machine then. That
 * goes for OpenSSL as well: its generator is replaced before main().
 */
#include <stddef.h>
#include <openssl/rand.h>

static unsigned int state = 1;

unsigned int arc4random(void)
{
	/* xorshift32 */
	state ^= state << 13;
	state ^= state >> 17;
	state ^= state << 5;
	return state;
}

void arc4random_buf(void *buf, size_t n)
{
	unsigned char *p = buf;

	while (n-- > 0)
		*p++ = arc4random() >> 11;
}

unsigned int arc4random_uniform(unsigned int max)
{
	return max < 2 ? 0 : arc4random() % max;
}

static int bytes(unsigned char *buf, int n)
{
	arc4random_buf(buf, n);
	return 1;
}

static int status(void)
{
	return 1;
}

static const RAND_METHOD method = { NULL, bytes, NULL, NULL, bytes, status };

static void __attribute__((constructor)) foretell(void)
{
	RAND_set_rand_method(&method);
}
