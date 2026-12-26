#!/opt/perl/bin/perl
# recipes/libxslt/mkfiles.pl: write the documents, the stylesheets and the
# wanted outputs of the smoke test of recipes/libxslt/build.sh.
#
#   perl mkfiles.pl <directory> [<libxml2 version as xsltproc prints it>]
#
# Writes each file below into the directory, byte for byte as given here,
# and prints the names, one a line, so that the recipe can remove them by
# name. A wanted output is <name>.want. Nothing here names a URL other than
# a namespace name, and every file is ASCII: a character outside it is
# written as a character reference in a stylesheet and as an octal escape
# in a wanted output.
#
# Where the wanted bytes come from:
# - Text results follow from the XSLT 1.0 and XPath 1.0 recommendations:
#   whitespace-only text of a stylesheet is stripped (XSLT 3.4), xsl:sort
#   is stable and keeps document order for equal keys (XSLT 10), a text
#   sort of "10", "100", "9" is in that order in any collation,
#   round(-2.5) is -2 (XPath 4.4: the nearest integer, the one closer to
#   positive infinity of two), and a stylesheet has higher import
#   precedence than what it imports (XSLT 2.6.2).
# - What the serializer adds is read from xsltSaveResultTo() in
#   libxslt/xsltutils.c (1.1.45): the XML declaration is
#   <?xml version="1.0"?> and a newline, with encoding="..." only when
#   xsl:output names one; a newline follows the last node unless
#   indent="no" was given (the test is "if (indent)", and indent is -1 when
#   xsl:output does not say); nothing is indented unless indent="yes".
#   method="text" writes the text nodes and nothing else. method="html"
#   calls htmlSetMetaEncoding(result, "UTF-8") when xsl:output names no
#   encoding, which in libxml2 2.15 (HTMLtree.c) puts <meta charset="UTF-8">
#   in front of the other children of html/head when that element exists
#   and holds no meta with an encoding, and does nothing when there is no
#   head; the HTML serializer writes an empty br and hr as <br> and <hr>,
#   no DOCTYPE unless xsl:output asks for one, and a newline after the
#   document.
# - A number from 2**31 - 1 up that XPath turns into a string is written
#   by libxml2 with an exponent (xmlXPathFormatNumber() in xpath.c: only
#   an integer between INT_MIN and INT_MAX, both excluded, is written as
#   one, and everything else from 1E9 up goes through "%e"),
#   which is not what XPath 1.0 asks for but is what every libxml2 does:
#   string(4294967296 * 2) is 8.589934592e+09. format-number() has its own
#   digit code in libxslt/numbers.c and writes 12,884,901,888.
# - date:day-in-week() counts Sunday as 1; 2026-12-25 is a Friday.
use strict;
use warnings;

my ($dir, $xmlnum) = @ARGV;
defined $dir && -d $dir or die "usage: mkfiles.pl <directory> [<libxml2 number>]\n";
$xmlnum = 'LIBXML' unless defined $xmlnum;

my $XSL = 'xmlns:xsl="http://www.w3.org/1999/XSL/Transform"';
my $HEAD = qq{<?xml version="1.0"?>\n<xsl:stylesheet version="1.0" $XSL>\n};
my $TAIL = qq{</xsl:stylesheet>\n};
my $long = 'n' . ('0123456789' x 30);     # 301 bytes, not a QName: see qname.xsl

my @files;

# An empty catalog: XML_CATALOG_FILES names it, so that libxml2 never looks
# for the one compiled in.
push @files, ['catalog.xml', <<'EOF'];
<?xml version="1.0"?>
<catalog xmlns="urn:oasis:names:tc:entity:xmlns:xml:catalog"/>
EOF

# The document of most tests. The identity transform must give it back
# byte for byte, so it is written the way the serializer writes.
push @files, ['doc.xml', <<'EOF'];
<?xml version="1.0"?>
<inventory>
  <item id="a3" qty="10" price="2.50"><name>pear</name></item>
  <item id="a1" qty="9" price="10.00"><name>apple</name></item>
  <item id="a2" qty="100" price="0.75"><name>banana</name></item>
  <item id="a4" qty="9" price="1.25"><name>cherry</name></item>
  <!-- a comment and a processing instruction -->
  <?keep this?>
  <note lang="en">5 &lt; 7 &amp; "quoted"</note>
</inventory>
EOF

push @files, ['second-document-file.xml', <<'EOF'];
<?xml version="1.0"?>
<colors><c k="a1">red</c><c k="a2">yellow</c><c k="a3">green</c><c k="a4">dark red</c></colors>
EOF

push @files, ['chapters.xml', <<'EOF'];
<?xml version="1.0"?>
<book><ch><sec>a</sec><sec>b</sec></ch><ch><sec>c</sec><sec>d</sec><sec>e</sec></ch></book>
EOF

push @files, ['xi.xml', <<'EOF'];
<?xml version="1.0"?>
<wrap xmlns:xi="http://www.w3.org/2001/XInclude"><xi:include href="second-document-file.xml"/></wrap>
EOF

# 3. The identity transform.
push @files, ['identity.xsl', $HEAD . <<'EOF' . $TAIL];
<xsl:template match="@*|node()">
<xsl:copy><xsl:apply-templates select="@*|node()"/></xsl:copy>
</xsl:template>
EOF

# 3. Templates, modes, for-each, sort, if, choose, variable, value-of. The
# name is longer than the 14 characters HP's FILENAME_MAX gives.
push @files, ['a-long-stylesheet-name.xsl', $HEAD . <<'EOF' . $TAIL];
<xsl:output method="text"/>
<xsl:variable name="items" select="/inventory/item"/>
<xsl:variable name="total" select="sum($items/@qty)"/>
<xsl:template match="/">
<xsl:value-of select="concat('count=', count($items), ' total=', $total, '&#10;')"/>
<xsl:text>numeric:</xsl:text>
<xsl:for-each select="$items">
<xsl:sort select="@qty" data-type="number"/>
<xsl:sort select="name"/>
<xsl:apply-templates select="." mode="pair"/>
</xsl:for-each>
<xsl:text>&#10;descending:</xsl:text>
<xsl:for-each select="$items">
<xsl:sort select="@qty" data-type="number" order="descending"/>
<xsl:sort select="name" order="descending"/>
<xsl:apply-templates select="." mode="pair"/>
</xsl:for-each>
<xsl:text>&#10;text:</xsl:text>
<xsl:for-each select="$items">
<xsl:sort select="@qty" data-type="text"/>
<xsl:apply-templates select="." mode="pair"/>
</xsl:for-each>
<xsl:text>&#10;names:</xsl:text>
<xsl:apply-templates select="$items/name">
<xsl:sort select="."/>
</xsl:apply-templates>
<xsl:text>&#10;big:</xsl:text>
<xsl:for-each select="$items">
<xsl:if test="@qty &gt; 50"><xsl:text> </xsl:text><xsl:value-of select="name"/></xsl:if>
</xsl:for-each>
<xsl:text>&#10;class:</xsl:text>
<xsl:for-each select="$items">
<xsl:variable name="class">
<xsl:choose>
<xsl:when test="@qty &gt; 50">many</xsl:when>
<xsl:when test="@qty &gt;= 10">some</xsl:when>
<xsl:otherwise>few</xsl:otherwise>
</xsl:choose>
</xsl:variable>
<xsl:value-of select="concat(' ', name, '=', $class)"/>
</xsl:for-each>
<xsl:text>&#10;</xsl:text>
</xsl:template>
<xsl:template match="item" mode="pair">
<xsl:value-of select="concat(' ', name, '=', @qty)"/>
</xsl:template>
<xsl:template match="name">
<xsl:text> </xsl:text><xsl:value-of select="."/>
</xsl:template>
EOF
push @files, ['a-long-stylesheet-name.want', <<'EOF'];
count=4 total=128
numeric: apple=9 cherry=9 pear=10 banana=100
descending: banana=100 pear=10 cherry=9 apple=9
text: pear=10 banana=100 apple=9 cherry=9
names: apple banana cherry pear
big: banana
class: pear=some apple=few banana=many cherry=few
EOF

# xsl:sort with a language. This build has no locale support
# (xsltlocale.c: no strxfrm_l), so the order is that of the code points:
# every capital before every small letter. The test only asks for one of
# the two orders a processor may give, see build.sh.
push @files, ['sort-lang.xsl', $HEAD . <<'EOF' . $TAIL];
<xsl:output method="text"/>
<xsl:template match="/">
<xsl:for-each select="/colors/c">
<xsl:sort select="." lang="en"/>
<xsl:value-of select="concat(., ';')"/>
</xsl:for-each>
<xsl:text>&#10;</xsl:text>
</xsl:template>
EOF
push @files, ['sort-lang.xml', <<'EOF'];
<?xml version="1.0"?>
<colors><c>b</c><c>C</c><c>a</c><c>B</c></colors>
EOF

# 4. Parameters from the command line.
push @files, ['params.xsl', $HEAD . <<'EOF' . $TAIL];
<xsl:output method="text"/>
<xsl:param name="who" select="'nobody'"/>
<xsl:param name="n" select="0"/>
<xsl:template match="/">
<xsl:value-of select="concat('who=[', $who, '] n+1=', $n + 1, '&#10;')"/>
</xsl:template>
EOF
push @files, ['params-0.want', "who=[nobody] n+1=1\n"];
push @files, ['params-1.want', "who=[it's here] n+1=43\n"];
push @files, ['params-2.want', "who=[say \"hi\"] n+1=5\n"];

# 5. The output methods.
my $r = q{<xsl:template match="/"><r a="1"><e/><t>x &lt; y &amp; z</t></r></xsl:template>} . "\n";
push @files, ['out-xml.xsl', $HEAD . qq{<xsl:output method="xml" indent="no"/>\n} . $r . $TAIL];
push @files, ['out-xml.want', qq{<?xml version="1.0"?>\n<r a="1"><e/><t>x &lt; y &amp; z</t></r>}];
push @files, ['out-nodecl.xsl', $HEAD . qq{<xsl:output method="xml" omit-xml-declaration="yes"/>\n} . $r . $TAIL];
push @files, ['out-nodecl.want', qq{<r a="1"><e/><t>x &lt; y &amp; z</t></r>\n}];
# ISO-8859-1 is libxml2's own code; what the encoding does not have is
# written as a character reference. KOI8-R is GNU libiconv's.
my $enc = q{<xsl:template match="/"><r>&#xE9;&#x416;</r></xsl:template>} . "\n";
push @files, ['out-latin1.xsl', $HEAD . qq{<xsl:output method="xml" encoding="ISO-8859-1"/>\n} . $enc . $TAIL];
push @files, ['out-latin1.want', qq{<?xml version="1.0" encoding="ISO-8859-1"?>\n<r>\351&#1046;</r>\n}];
push @files, ['out-koi8.xsl', $HEAD . qq{<xsl:output method="xml" encoding="KOI8-R"/>\n} . $enc . $TAIL];
push @files, ['out-koi8.want', qq{<?xml version="1.0" encoding="KOI8-R"?>\n<r>&#233;\366</r>\n}];
push @files, ['out-html.xsl', $HEAD . <<'EOF' . $TAIL];
<xsl:output method="html" indent="no"/>
<xsl:template match="/"><html><body><p>one<br/>two</p><hr/><p>a &amp; b &lt; c</p></body></html></xsl:template>
EOF
push @files, ['out-html.want', qq{<html><body><p>one<br>two</p><hr><p>a &amp; b &lt; c</p></body></html>\n}];
push @files, ['out-head.xsl', $HEAD . <<'EOF' . $TAIL];
<xsl:output method="html" indent="no"/>
<xsl:template match="/"><html><head><title>T</title></head><body><p>x</p></body></html></xsl:template>
EOF
push @files, ['out-head.want', qq{<html><head><meta charset="UTF-8"><title>T</title></head><body><p>x</p></body></html>\n}];
push @files, ['out-text.xsl', $HEAD . <<'EOF' . $TAIL];
<xsl:output method="text"/>
<xsl:template match="/"><xsl:text>a &lt; b &amp; c&#10;</xsl:text><xsl:value-of select="/inventory/note"/><xsl:text>&#10;</xsl:text></xsl:template>
EOF
push @files, ['out-text.want', qq{a < b & c\n5 < 7 & "quoted"\n}];

# 6. Numbers.
push @files, ['numbers.xsl', $HEAD . <<'EOF' . $TAIL];
<xsl:output method="text"/>
<xsl:decimal-format name="eu" decimal-separator="," grouping-separator="."/>
<xsl:template name="line">
<xsl:param name="what"/>
<xsl:param name="is"/>
<xsl:value-of select="concat($what, ' = ', $is, '&#10;')"/>
</xsl:template>
<xsl:template match="/">
<xsl:call-template name="line"><xsl:with-param name="what">grouped</xsl:with-param><xsl:with-param name="is" select="format-number(1234567.5, '#,##0.00')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">negative</xsl:with-param><xsl:with-param name="is" select="format-number(-42.7, '0.0')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">negative pattern</xsl:with-param><xsl:with-param name="is" select="format-number(-1234.5, '#,##0.00;(#,##0.00)')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">percent</xsl:with-param><xsl:with-param name="is" select="format-number(0.25, '0%')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">zeros</xsl:with-param><xsl:with-param name="is" select="format-number(7, '000')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">decimal-format</xsl:with-param><xsl:with-param name="is" select="format-number(1234567.5, '#.##0,00', 'eu')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">3 * 2**32 formatted</xsl:with-param><xsl:with-param name="is" select="format-number(4294967296 * 3, '#,##0')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">2 * 2**32 as a string</xsl:with-param><xsl:with-param name="is" select="string(4294967296 * 2)"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">2**31 - 2</xsl:with-param><xsl:with-param name="is" select="2147483647 - 1"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">1 div 0</xsl:with-param><xsl:with-param name="is" select="1 div 0"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">-1 div 0</xsl:with-param><xsl:with-param name="is" select="-1 div 0"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">0 div 0</xsl:with-param><xsl:with-param name="is" select="0 div 0"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">infinity formatted</xsl:with-param><xsl:with-param name="is" select="format-number(1 div 0, '0')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">not a number formatted</xsl:with-param><xsl:with-param name="is" select="format-number(0 div 0, '0')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">number('abc')</xsl:with-param><xsl:with-param name="is" select="number('abc')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">sum of qty</xsl:with-param><xsl:with-param name="is" select="sum(/inventory/item/@qty)"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">sum of price</xsl:with-param><xsl:with-param name="is" select="sum(/inventory/item/@price)"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">round</xsl:with-param><xsl:with-param name="is" select="concat(round(2.5), ' ', round(-2.5), ' ', round(2.4), ' ', round(-2.6))"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">floor and ceiling</xsl:with-param><xsl:with-param name="is" select="concat(floor(-1.5), ' ', ceiling(-1.5), ' ', floor(1.5), ' ', ceiling(1.5))"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">mod and div</xsl:with-param><xsl:with-param name="is" select="concat(7 mod 3, ' ', -7 mod 3, ' ', 7 div 2, ' ', 1 div 8)"/></xsl:call-template>
</xsl:template>
EOF
push @files, ['numbers.want', <<'EOF'];
grouped = 1,234,567.50
negative = -42.7
negative pattern = (1,234.50)
percent = 25%
zeros = 007
decimal-format = 1.234.567,50
3 * 2**32 formatted = 12,884,901,888
2 * 2**32 as a string = 8.589934592e+09
2**31 - 2 = 2147483646
1 div 0 = Infinity
-1 div 0 = -Infinity
0 div 0 = NaN
infinity formatted = Infinity
not a number formatted = NaN
number('abc') = NaN
sum of qty = 128
sum of price = 14.5
round = 3 -2 2 -3
floor and ceiling = -2 -1 1 2
mod and div = 1 -1 3.5 0.125
EOF

# 6. xsl:number.
push @files, ['numbering.xsl', $HEAD . <<'EOF' . $TAIL];
<xsl:output method="text"/>
<xsl:template match="/">
<xsl:for-each select="//sec">
<xsl:number level="any" count="sec" format="1."/>
<xsl:text> </xsl:text>
<xsl:number level="any" count="sec" format="i"/>
<xsl:text> </xsl:text>
<xsl:number level="any" count="sec" format="A"/>
<xsl:text> </xsl:text>
<xsl:number level="any" count="sec" format="01"/>
<xsl:text> </xsl:text>
<xsl:number level="multiple" count="ch|sec" format="1.1"/>
<xsl:text> </xsl:text>
<xsl:number/>
<xsl:text> </xsl:text>
<xsl:value-of select="."/>
<xsl:text>&#10;</xsl:text>
</xsl:for-each>
<xsl:number value="1999" format="I"/>
<xsl:text> </xsl:text>
<xsl:number value="1234567" grouping-separator="," grouping-size="3"/>
<xsl:text>&#10;</xsl:text>
</xsl:template>
EOF
push @files, ['numbering.want', <<'EOF'];
1. i A 01 1.1 1 a
2. ii B 02 1.2 2 b
3. iii C 03 2.1 1 c
4. iv D 04 2.2 2 d
5. v E 05 2.3 3 e
MCMXCIX 1,234,567
EOF

# 7. document(), xsl:import, xsl:include, xsl:key, xsl:apply-imports.
push @files, ['imported.xsl', $HEAD . <<'EOF' . $TAIL];
<xsl:variable name="where" select="'imported'"/>
<xsl:template name="greet">
<xsl:param name="to"/>
<xsl:value-of select="concat('imported greets ', $to, '&#10;')"/>
</xsl:template>
<xsl:template match="note"><xsl:text>imported note</xsl:text></xsl:template>
EOF
push @files, ['included.xsl', $HEAD . <<'EOF' . $TAIL];
<xsl:template name="count">
<xsl:value-of select="concat('included counts ', count(//item), '&#10;')"/>
</xsl:template>
EOF
push @files, ['main.xsl', $HEAD . <<'EOF' . $TAIL];
<xsl:import href="imported.xsl"/>
<xsl:include href="included.xsl"/>
<xsl:output method="text"/>
<xsl:key name="by-id" match="item" use="@id"/>
<xsl:variable name="where" select="'main'"/>
<xsl:variable name="colors" select="document('second-document-file.xml')/colors"/>
<xsl:template match="/">
<xsl:for-each select="inventory/item">
<xsl:sort select="@id"/>
<xsl:variable name="id" select="@id"/>
<xsl:value-of select="concat(name, ' is ', $colors/c[@k = $id], '&#10;')"/>
</xsl:for-each>
<xsl:call-template name="greet"><xsl:with-param name="to" select="'main'"/></xsl:call-template>
<xsl:call-template name="count"/>
<xsl:value-of select="concat('variable from ', $where, '&#10;')"/>
<xsl:value-of select="concat('key a2 is ', key('by-id', 'a2')/name, '&#10;')"/>
<xsl:apply-templates select="inventory/note"/>
</xsl:template>
<xsl:template match="note"><xsl:text>main note (</xsl:text><xsl:apply-imports/><xsl:text>)&#10;</xsl:text></xsl:template>
EOF
push @files, ['main.want', <<'EOF'];
apple is red
banana is yellow
pear is green
cherry is dark red
imported greets main
included counts 4
variable from main
key a2 is banana
main note (imported note)
EOF
# XInclude, done by libxml2 when xsltproc is given --xinclude.
push @files, ['count-c.xsl', $HEAD . <<'EOF' . $TAIL];
<xsl:output method="text"/>
<xsl:template match="/"><xsl:value-of select="concat(count(//c), ' ', name(/*/*), '&#10;')"/></xsl:template>
EOF
push @files, ['xi-on.want', "4 colors\n"];
push @files, ['xi-off.want', "0 xi:include\n"];

# 8. EXSLT.
my $EX = qq{<?xml version="1.0"?>\n<xsl:stylesheet version="1.0" $XSL\n}
    . qq{  xmlns:exsl="http://exslt.org/common" xmlns:str="http://exslt.org/strings"\n}
    . qq{  xmlns:math="http://exslt.org/math" xmlns:set="http://exslt.org/sets"\n}
    . qq{  xmlns:date="http://exslt.org/dates-and-times" xmlns:func="http://exslt.org/functions"\n}
    . qq{  xmlns:crypto="http://exslt.org/crypto" xmlns:my="urn:x-test:functions"\n}
    . qq{  extension-element-prefixes="exsl func">\n};
push @files, ['exslt.xsl', $EX . <<'EOF' . $TAIL];
<xsl:output method="text"/>
<xsl:variable name="tree"><v>3</v><v>1</v><v>2</v><v>3</v></xsl:variable>
<func:function name="my:twice">
<xsl:param name="x"/>
<func:result select="$x * 2"/>
</func:function>
<xsl:template name="line">
<xsl:param name="what"/>
<xsl:param name="is"/>
<xsl:value-of select="concat($what, ' = ', $is, '&#10;')"/>
</xsl:template>
<xsl:template match="/">
<xsl:variable name="v" select="exsl:node-set($tree)/v"/>
<xsl:call-template name="line"><xsl:with-param name="what">exsl:node-set</xsl:with-param><xsl:with-param name="is" select="concat(count($v), ' ', sum($v))"/></xsl:call-template>
<xsl:text>str:tokenize =</xsl:text>
<xsl:for-each select="str:tokenize('a,b;c', ',;')"><xsl:value-of select="concat(' [', ., ']')"/></xsl:for-each>
<xsl:text>&#10;</xsl:text>
<xsl:call-template name="line"><xsl:with-param name="what">str:replace</xsl:with-param><xsl:with-param name="is" select="str:replace('one two one', 'one', '1')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">str:padding</xsl:with-param><xsl:with-param name="is" select="str:padding(5, 'ab')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">str:concat</xsl:with-param><xsl:with-param name="is" select="str:concat($v)"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">math:max math:min</xsl:with-param><xsl:with-param name="is" select="concat(math:max($v), ' ', math:min($v))"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">math:power math:sqrt math:abs</xsl:with-param><xsl:with-param name="is" select="concat(math:power(2, 10), ' ', math:sqrt(16), ' ', math:abs(-3))"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">math:max of nothing</xsl:with-param><xsl:with-param name="is" select="math:max(/nothing)"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">set:distinct</xsl:with-param><xsl:with-param name="is" select="count(set:distinct($v))"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">date:year</xsl:with-param><xsl:with-param name="is" select="date:year('2026-12-25')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">date:month-in-year date:day-in-month</xsl:with-param><xsl:with-param name="is" select="concat(date:month-in-year('2026-12-25'), ' ', date:day-in-month('2026-12-25'))"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">date:day-in-week date:day-name</xsl:with-param><xsl:with-param name="is" select="concat(date:day-in-week('2026-12-25'), ' ', date:day-name('2026-12-25'))"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">date:leap-year</xsl:with-param><xsl:with-param name="is" select="concat(date:leap-year('2028-01-01'), ' ', date:leap-year('2026-01-01'))"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">date:seconds</xsl:with-param><xsl:with-param name="is" select="date:seconds('2001-09-09T01:46:40Z')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">date:add</xsl:with-param><xsl:with-param name="is" select="date:add('2026-12-25', 'P7D')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">date:difference</xsl:with-param><xsl:with-param name="is" select="date:difference('2026-12-25', '2027-01-01')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">date:year of no date</xsl:with-param><xsl:with-param name="is" select="date:year('no date')"/></xsl:call-template>
<xsl:call-template name="line"><xsl:with-param name="what">func:function</xsl:with-param><xsl:with-param name="is" select="my:twice(21)"/></xsl:call-template>
<exsl:document href="made-by-libxslt/written-by-exsl-document.txt" method="text"><xsl:value-of select="concat('a second output, ', count(//item), ' items&#10;')"/></exsl:document>
</xsl:template>
EOF
push @files, ['exslt.want', <<'EOF'];
exsl:node-set = 4 9
str:tokenize = [a] [b] [c]
str:replace = 1 two 1
str:padding = ababa
str:concat = 3123
math:max math:min = 3 1
math:power math:sqrt math:abs = 1024 4 3
math:max of nothing = NaN
set:distinct = 3
date:year = 2026
date:month-in-year date:day-in-month = 12 25
date:day-in-week date:day-name = 6 Friday
date:leap-year = true false
date:seconds = 1000000000
date:add = 2027-01-01
date:difference = P7D
date:year of no date = NaN
func:function = 42
EOF
# exsl:document writes made-by-libxslt/written-by-exsl-document.txt and
# makes the directory for it (xsltCheckWrite() in libxslt/security.c), the
# way the DocBook stylesheets write their chunks.
push @files, ['exsl-document.want', "a second output, 4 items\n"];
# The time of now: SOURCE_DATE_EPOCH pins it (libexslt/date.c).
push @files, ['now.xsl', $EX . <<'EOF' . $TAIL];
<xsl:output method="text"/>
<xsl:template match="/"><xsl:value-of select="concat(date:date-time(), '&#10;')"/></xsl:template>
EOF
push @files, ['now.want', "2001-09-09T01:46:40Z\n"];
# The crypto functions are not in a build without libgcrypt.
push @files, ['crypto.xsl', $EX . <<'EOF' . $TAIL];
<xsl:output method="text"/>
<xsl:template match="/">
<xsl:value-of select="concat('md4 ', function-available('crypto:md4'), '&#10;')"/>
<xsl:value-of select="concat('md5 ', function-available('crypto:md5'), '&#10;')"/>
<xsl:value-of select="concat('sha1 ', function-available('crypto:sha1'), '&#10;')"/>
<xsl:value-of select="concat('rc4_encrypt ', function-available('crypto:rc4_encrypt'), '&#10;')"/>
<xsl:value-of select="concat('rc4_decrypt ', function-available('crypto:rc4_decrypt'), '&#10;')"/>
<xsl:value-of select="concat('exsl:node-set ', function-available('exsl:node-set'), '&#10;')"/>
<xsl:value-of select="concat('exsl:document ', element-available('exsl:document'), '&#10;')"/>
</xsl:template>
EOF
push @files, ['crypto.want', <<'EOF'];
md4 false
md5 false
sha1 false
rc4_encrypt false
rc4_decrypt false
exsl:node-set true
exsl:document true
EOF
push @files, ['crypto-call.xsl', $EX . <<'EOF' . $TAIL];
<xsl:output method="text"/>
<xsl:template match="/"><xsl:value-of select="crypto:md5('abc')"/><xsl:text>not reached&#10;</xsl:text></xsl:template>
EOF

# 9. Errors.
push @files, ['message.xsl', $HEAD . <<'EOF' . $TAIL];
<xsl:output method="text"/>
<xsl:template match="/">
<xsl:text>before&#10;</xsl:text>
<xsl:message>a note: <xsl:value-of select="count(//item)"/> items</xsl:message>
<xsl:message terminate="yes">stop here: <xsl:value-of select="//item[1]/name"/></xsl:message>
<xsl:text>after&#10;</xsl:text>
</xsl:template>
EOF
# What xsltproc writes to stderr for message.xsl: the two messages, and
# its own line when a transformation gave no result tree (xsltproc.c).
push @files, ['message.want', "a note: 4 items\nstop here: pear\nno result for doc.xml\n"];
push @files, ['note.xsl', $HEAD . <<'EOF' . $TAIL];
<xsl:output method="text"/>
<xsl:template match="/">
<xsl:message>a note: <xsl:value-of select="count(//item)"/> items</xsl:message>
<xsl:text>went on&#10;</xsl:text>
</xsl:template>
EOF
push @files, ['note.want', "went on\n"];
# Not well-formed: the end tag of xsl:template is missing.
push @files, ['bad.xsl', $HEAD . qq{<xsl:template match="/"><xsl:text>x</xsl:text>\n} . $TAIL];
# Well-formed and not a stylesheet libxslt compiles: xsl:value-of has no
# select attribute.
push @files, ['invalid.xsl', $HEAD . qq{<xsl:template match="/"><xsl:value-of/></xsl:template>\n} . $TAIL];
push @files, ['bad-doc.xml', qq{<?xml version="1.0"?>\n<a><b></a>\n}];
# An error at run time whose message is longer than the 150 bytes
# xsltTransformError() starts with (XSLT_GET_VAR_STR in xsltutils.c): the
# name is 301 bytes and starts with a letter, and is no QName because of
# the space in front of it.
push @files, ['qname.xsl', $HEAD . <<"EOF" . $TAIL];
<xsl:output method="xml" omit-xml-declaration="yes"/>
<xsl:variable name="n" select="' $long'"/>
<xsl:template match="/"><r><xsl:element name="{\$n}"/></r></xsl:template>
EOF
push @files, ['qname.want', "xsl:element: The effective name ' $long' is not a valid QName.\n"];

# 1. What xsltproc --version prints (xsltproc.c, main()): the numbers are
# LIBXSLT_VERSION 10145 and LIBEXSLT_VERSION 825 of this release and the
# number of the libxml2 it was built with, four times.
push @files, ['version.want',
    "Using libxml $xmlnum, libxslt 10145 and libexslt 825\n"
  . "xsltproc was compiled against libxml $xmlnum, libxslt 10145 and libexslt 825\n"
  . "libxslt 10145 was compiled against libxml $xmlnum\n"
  . "libexslt 825 was compiled against libxml $xmlnum\n"];

for my $f (@files) {
    my ($name, $text) = @$f;
    $name =~ /^[A-Za-z0-9][A-Za-z0-9._-]*$/ or die "mkfiles.pl: bad name $name\n";
    open my $h, '>', "$dir/$name" or die "mkfiles.pl: $dir/$name: $!\n";
    binmode $h;
    print $h $text or die "mkfiles.pl: $dir/$name: $!\n";
    close $h or die "mkfiles.pl: $dir/$name: $!\n";
    print "$name\n";
}
