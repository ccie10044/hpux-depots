#!/usr/bin/env python3
"""zones.py table: the lines of the table in zones.c, from the zoneinfo of this machine.
zones.py times: the hours round each change of 2027 in ten zones, as Python has them."""
import datetime, os, re, sys, zoneinfo

ROOT = '/usr/share/zoneinfo'


def table():
    for d, ds, fs in os.walk(ROOT):
        if d == ROOT:
            ds[:] = [x for x in ds if x not in ('posix', 'right', 'Etc')]
            continue
        for f in fs:
            with open(os.path.join(d, f), 'rb') as h:
                b = h.read()
            if b[:4] != b'TZif':
                continue
            new = iter(('XST', 'XDT'))
            rule = re.sub('<[^>]*>', lambda m: next(new), b.rstrip(b'\n').rsplit(b'\n', 1)[1].decode())
            yield '\t{ "%s", "%s" },' % (os.path.relpath(os.path.join(d, f), ROOT), rule)


def times():
    utc = datetime.timezone.utc
    start = int(datetime.datetime(2027, 1, 1, tzinfo=utc).timestamp())
    for n in ('Europe/Berlin', 'America/New_York', 'America/Chicago', 'Asia/Jerusalem', 'America/Nuuk',
              'Australia/Adelaide', 'America/St_Johns', 'Asia/Kolkata', 'Australia/Lord_Howe', 'Asia/Tokyo'):
        z = zoneinfo.ZoneInfo(n)
        at = lambda t: datetime.datetime.fromtimestamp(t, z)
        want = {start}
        for t in range(start, start + 364 * 86400, 3600):
            if at(t).utcoffset() != at(t + 3600).utcoffset():
                want.update(range(t - 7200, t + 14400, 1800))
        for t in sorted(want):
            x = at(t)
            if x.replace(fold=0).utcoffset() == x.replace(fold=1).utcoffset():
                yield '%s %d %d %d %d %d %d' % (n, x.year, x.month, x.day, x.hour, x.minute, t)


print('\n'.join(sorted(table()) if sys.argv[1] == 'table' else times()))
