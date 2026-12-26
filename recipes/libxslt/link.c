/*
 * recipes/libxslt/link.c: the smoke test's proof that a program can be
 * compiled against the staged headers and linked with lib/libexslt.a and
 * lib/libxslt.a through the directories and in the order README.hpux
 * gives. It applies a stylesheet held in memory to a document held in
 * memory: a numeric sort from libxslt and math:max() from libexslt, so
 * that both archives are in the link. It prints the result and the
 * versions the headers carry:
 *
 *   9 10 100 max 100 | libxslt 1.1.45 libexslt 0.8.25 libxml2 2.15.4
 *
 * Nothing is read from a file and nothing is written to one.
 */
#include <stdio.h>
#include <string.h>
#include <libxml/parser.h>
#include <libxml/tree.h>
#include <libxslt/xslt.h>
#include <libxslt/xsltInternals.h>
#include <libxslt/transform.h>
#include <libxslt/xsltutils.h>
#include <libexslt/exslt.h>
#include <libexslt/exsltconfig.h>

int
main(void)
{
    static const char sheet[] =
        "<xsl:stylesheet version=\"1.0\""
        " xmlns:xsl=\"http://www.w3.org/1999/XSL/Transform\""
        " xmlns:math=\"http://exslt.org/math\""
        " exclude-result-prefixes=\"math\">"
        "<xsl:output method=\"text\"/>"
        "<xsl:template match=\"/\">"
        "<xsl:for-each select=\"list/n\">"
        "<xsl:sort select=\".\" data-type=\"number\"/>"
        "<xsl:value-of select=\".\"/><xsl:text> </xsl:text>"
        "</xsl:for-each>"
        "<xsl:text>max </xsl:text>"
        "<xsl:value-of select=\"math:max(list/n)\"/>"
        "</xsl:template>"
        "</xsl:stylesheet>";
    static const char text[] = "<list><n>10</n><n>9</n><n>100</n></list>";
    xmlDocPtr sdoc, doc, res;
    xsltStylesheetPtr style;
    xmlChar *out = NULL;
    int len = 0;

    xmlInitParser();
    LIBXML_TEST_VERSION
    exsltRegisterAll();
    sdoc = xmlReadMemory(sheet, (int) strlen(sheet), "sheet.xsl", NULL,
                         XML_PARSE_NONET);
    if (sdoc == NULL)
        return 1;
    /* The stylesheet owns sdoc from here on. */
    style = xsltParseStylesheetDoc(sdoc);
    if (style == NULL) {
        xmlFreeDoc(sdoc);
        return 2;
    }
    doc = xmlReadMemory(text, (int) strlen(text), "text.xml", NULL,
                        XML_PARSE_NONET);
    if (doc == NULL)
        return 3;
    res = xsltApplyStylesheet(style, doc, NULL);
    if (res == NULL)
        return 4;
    if (xsltSaveResultToString(&out, &len, res, style) < 0 || out == NULL)
        return 5;
    printf("%s | libxslt %s libexslt %s libxml2 %s\n", (const char *) out,
           LIBXSLT_DOTTED_VERSION, LIBEXSLT_DOTTED_VERSION,
           LIBXML_DOTTED_VERSION);
    xmlFree(out);
    xmlFreeDoc(res);
    xmlFreeDoc(doc);
    xsltFreeStylesheet(style);
    xsltCleanupGlobals();
    xmlCleanupParser();
    return 0;
}
