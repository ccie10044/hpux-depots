/* A converter of libast used, closed and used again, which resets it. */
#include <ast.h>
#include <iconv.h>

int
main(void)
{
	int	i;

	for (i = 0; i < 2; i++) {
		char	in[] = "\316\261", out[8], *ip = in, *op = out;
		size_t	a = 2, b = sizeof(out), r;
		iconv_t	c = iconv_open("eucJP", "utf8");

		r = iconv(c, &ip, &a, &op, &b);
		sfprintf(sfstdout, "%d%s:%d ", i + 1, r == (size_t)-1 ? " failed" : "", (int)a);
		sfsync(sfstdout);
		iconv_close(c);
	}
	return (0);
}
