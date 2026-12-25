%language "c++"
%require "3.2"
%define api.value.type variant
%define api.token.constructor
%code {
  #include <iostream>
  namespace yy { parser::symbol_type yylex (); }
}
%token <int> NUM
%token PLUS "+"
%token END 0
%type <int> exp
%%
result: exp { std::cout << $1 << '\n'; } ;
exp: NUM { $$ = $1; }
   | exp "+" NUM { $$ = $1 + $3; }
   ;
%%
namespace yy
{
  parser::symbol_type
  yylex ()
  {
    static int i = 0;
    switch (i++)
      {
      case 0: return parser::make_NUM (40);
      case 1: return parser::make_PLUS ();
      case 2: return parser::make_NUM (2);
      default: return parser::make_END ();
      }
  }
  void
  parser::error (const std::string &m)
  {
    std::cerr << m << '\n';
  }
}
int
main ()
{
  yy::parser p;
  return p.parse ();
}
