/* A reply is checked as a whole before anything is copied out of it, because
   the code after this believes every length and every pointer in it. */

/* The name at *off: labels of 1 to 63 bytes without a zero byte, 255 bytes at
   most, pointers only backwards. *off moves behind it, not beyond end. */
static int name_ok(const unsigned char *pkt, int len, int *off, int end)
{
    int p = *off, limit = end, total = 0, jumped = 0;

    for (;;) {
	int n;

	if (p >= limit)
	    return 0;
	n = pkt[p];
	if (n == 0) {
	    if (!jumped)
		*off = p + 1;
	    return 1;
	}
	if ((n & 0xc0) == 0xc0) {
	    int to;

	    if (p + 1 >= limit)
		return 0;
	    to = (n & 0x3f) * 256 + pkt[p + 1];
	    if (to >= p || to < 12)
		return 0;
	    if (!jumped)
		*off = p + 2;
	    jumped = 1;
	    p = to;
	    limit = len;
	    continue;
	}
	if (n > 63 || p + 1 + n >= limit || (total += n + 1) > 254)
	    return 0;
	if (memchr(pkt + p + 1, 0, n) != NULL)
	    return 0;
	p += n + 1;
    }
}

static int packet_ok(const unsigned char *pkt, int len)
{
    int off = 12, i, n;

    /* one question, as in the packet that was sent */
    if (len < 12 || pkt[4] * 256 + pkt[5] != 1)
	return 0;
    if (!name_ok(pkt, len, &off, len) || off + 4 > len)
	return 0;
    off += 4;
    n = pkt[6] * 256 + pkt[7] + pkt[8] * 256 + pkt[9] + pkt[10] * 256 + pkt[11];
    for (i = 0; i < n; i++) {
	int type, size, end, p;

	if (!name_ok(pkt, len, &off, len) || off + 10 > len)
	    return 0;
	type = pkt[off] * 256 + pkt[off + 1];
	size = pkt[off + 8] * 256 + pkt[off + 9];
	p = off + 10;
	end = p + size;
	if (end > len)
	    return 0;
	switch (type) {
	case ns_t_a:
	    if (size != 4)
		return 0;
	    break;
	case ns_t_aaaa:
	    if (size != 16)
		return 0;
	    break;
	case ns_t_mx:
	    p += 2;
	    /* fall through */
	case ns_t_ns:
	case ns_t_cname:
	case ns_t_ptr:
	    if (!name_ok(pkt, len, &p, end))
		return 0;
	    break;
	case ns_t_soa:
	    if (!name_ok(pkt, len, &p, end) || !name_ok(pkt, len, &p, end) || p + 20 > end)
		return 0;
	    break;
	}
	off = end;
    }
    return 1;
}

/* The strings of a TXT or HINFO record, of size bytes. */
static char *text_strings(const char *data, int size)
{
    static char out[NS_MAXDNAME];
    int i = 0, o = 0;

    while (i < size) {
	int n = (unsigned char)data[i++];

	if (o > 0 && o < (int)sizeof(out) - 1)
	    out[o++] = ' ';
	for (; n > 0 && i < size; n--, i++)
	    if (o < (int)sizeof(out) - 1)
		out[o++] = data[i] >= 32 && data[i] < 127 ? data[i] : '?';
    }
    out[o] = 0;
    return out;
}

static int resource_size;	/* of the data that get_resource() is given */

static const char *type_name(int type)
{
    extern char *rr_types[256];

    return type >= 0 && type < 256 ? rr_types[type] : "unknown";
}
