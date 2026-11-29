# Changelog

## 0.0.1

First spike. Not published (`publish_to: none`).

- Package skeleton: `SqlTok` and `SqlSyn` alphabets, `SqlGreen` and `SqlRed`
  typedefs, the typed AST in `lib/src/ast.dart`.
- Character-level lexer with Spark's whitespace set, `--` and `/* */` comments,
  contextual keywords, unquoted and backtick-quoted identifiers, single-quoted
  and raw strings, and integer, decimal, and exponent numbers.
- Expression grammar: 12 precedence levels, predicates (`IS [NOT] NULL`,
  `[NOT] BETWEEN`, `[NOT] IN`, `[NOT] LIKE`), searched `CASE`, `CAST` and `::`,
  function calls with `DISTINCT`, `*`, and `OVER (...)`.
- Statement grammar: SELECT with DISTINCT, FROM (table or subquery), WHERE,
  GROUP BY, HAVING, ORDER BY, LIMIT, optional trailing semicolon.
- Lossless green trees with leading-trivia lexemes, a typed AST lowered from the
  tree, and recovery through `expectToken` plus a keyword-bounded skip.
- 43-query corpus from Apache Spark's SQL test inputs, 157 tests, and the
  measurements in `SPIKE.md`.
