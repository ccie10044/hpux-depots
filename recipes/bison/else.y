%token IF THEN ELSE EXPR OTHER
%%
stmt: IF EXPR THEN stmt
    | IF EXPR THEN stmt ELSE stmt
    | OTHER
    ;
