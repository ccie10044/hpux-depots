# packet-check.pl dnstracer.c > new.c: puts packet-check.h to use, and closes
# the other places where a length was believed. Stops if a place is not found.
use strict;
local $/;
my $s = <>;
sub put { my ($n, $what, $r) = @_; $n == $r or die "packet-check.pl: $what: $n places, not $r\n"; }
put(scalar($s =~ s/(\nchar \*\ngetname\(struct dnssession)/\n#include "packet-check.h"\n$1/), 'include', 1);
put(scalar($s =~ s/(    if \(getshort\(buffer\) != session->send_header->identification\))/    if (len < 12)\n\treturn 5;\n$1/), 'short packet', 1);
put(scalar($s =~ s/(\n    session->recv_len = len;\n)/\n    if (!packet_ok((unsigned char *)buffer, len)) {\n\tprintf("Malformed reply ");\n\treturn 5;\n    }\n$1/), 'packet_ok', 1);
put(scalar($s =~ s/case ns_t_(txt|hinfo):\n\tstrcpy\(retval, printablename\(getname\(session, &buffer\), dots\)\);\n\treturn retval;/case ns_t_$1:\n\treturn text_strings(buffer, resource_size);/g), 'text', 2);
put(scalar($s =~ s/(    RR->data_string = strdup\(get_resource)/    resource_size = RR->datalength;\n$1/), 'size 1', 1);
put(scalar($s =~ s/(    printf\("- Resource data: )/    resource_size = rr->datalength;\n$1/), 'size 2', 1);
put(scalar($s =~ s/rr_types\[(answer->type|global_querytype)\]/type_name($1)/g), 'type names', 2);
# control characters of a name do not reach the terminal
put(scalar($s =~ s/(\n    if \(withdots == 0\)\n\treturn hostname;\n    else\n)/\n    for (p = hostname; *p != 0; p++)\n\tif (*p < 32 || *p > 126)\n\t    *p = '?';\n$1/), 'printable', 1);
# only an address is an address
put(scalar($s =~ s/if \(strcmp\(printablename\(rradd->domainname, 1\),/if ((rradd->type == ns_t_a || rradd->type == ns_t_aaaa) &&\n\t\t    strcmp(printablename(rradd->domainname, 1),/g), 'addresses', 2);
# the list of servers being asked: the search never moved on
put(scalar($s =~ s/(\t    prev->next = busy->next;\n\t    free\(busy\);\n\t    return;\n\t\}\n)/$1\tprev = busy;\n\tbusy = busy->next;\n/), 'remove_busy', 1);
# each level adds six characters to a line of 1024
put(scalar($s =~ s/(    if \(server_ip\[0\] == 0\) \{)/    if (depth > 100) {\n\tprintf("(too deep)");\n\treturn 1;\n    }\n\n$1/), 'depth', 1);
# CVE-2017-9430: the name on the command line
put(scalar($s =~ s/(\n    \/\/ check for a trailing dot\n)/\n    {\n\tconst char *l = argv[0];\n\n\tif (*l == 0 || strlen(l) > 254)\n\t    l = NULL;\n\twhile (l != NULL && *l != 0) {\n\t    size_t n = strcspn(l, ".");\n\n\t    if (n > 63 || (n == 0 && argv[0][1] != 0))\n\t\tl = NULL;\n\t    else\n\t\tl += n + (l[n] == '.');\n\t}\n\tif (l == NULL) {\n\t    fprintf(stderr, "dnstracer: not a name: %.80s\\n", argv[0]);\n\t    return 1;\n\t}\n    }\n$1/), 'name', 1);
print $s;
