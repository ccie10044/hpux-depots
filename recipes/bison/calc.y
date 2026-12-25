%{
#include <stdio.h>
#include <ctype.h>
#include <stdlib.h>
int yylex (void);
void yyerror (char const *);
%}
%define api.value.type {long}
%define parse.error detailed
%token NUM "number"
%left '-' '+'
%left '*' '/'
%precedence NEG
%right '^'
%%
input: %empty | input line ;
line: '\n'
    | exp '\n'   { printf ("%ld\n", $1); }
    | error '\n' { yyerrok; }
    ;
exp: NUM
   | exp '+' exp { $$ = $1 + $3; }
   | exp '-' exp { $$ = $1 - $3; }
   | exp '*' exp { $$ = $1 * $3; }
   | exp '/' exp { if ($3 == 0) { yyerror ("division by zero"); YYERROR; } $$ = $1 / $3; }
   | '-' exp %prec NEG { $$ = -$2; }
   | exp '^' exp { long r = 1, i; for (i = 0; i < $3; i++) r *= $1; $$ = r; }
   | '(' exp ')' { $$ = $2; }
   ;
%%
int
yylex (void)
{
  int c;
  while ((c = getchar ()) == ' ' || c == '\t')
    continue;
  if (isdigit (c))
    {
      long v = 0;
      do
        {
          v = v * 10 + (c - '0');
          c = getchar ();
        }
      while (isdigit (c));
      ungetc (c, stdin);
      yylval = v;
      return NUM;
    }
  if (c == EOF)
    return YYEOF;
  return c;
}
void
yyerror (char const *s)
{
  fprintf (stderr, "%s\n", s);
}
int
main (void)
{
  return yyparse ();
}
