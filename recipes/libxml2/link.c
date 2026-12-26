/*
 * recipes/libxml2/link.c: the smoke test's proof that a program can be
 * compiled against the staged headers and linked with lib/libxml2.a the
 * way xml2-config says. It parses a text held in memory and prints the
 * name of the root element and the version the headers carry.
 */
#include <stdio.h>
#include <string.h>
#include <libxml/parser.h>
#include <libxml/tree.h>

int
main(void)
{
    static const char text[] = "<greeting lang=\"en\">hello</greeting>";
    xmlDocPtr doc;
    xmlNodePtr root;

    LIBXML_TEST_VERSION
    doc = xmlReadMemory(text, (int) strlen(text), "text.xml", NULL,
                        XML_PARSE_NONET);
    if (doc == NULL)
        return 1;
    root = xmlDocGetRootElement(doc);
    if (root == NULL)
        return 2;
    printf("%s %s\n", (const char *) root->name, LIBXML_DOTTED_VERSION);
    xmlFreeDoc(doc);
    xmlCleanupParser();
    return 0;
}
