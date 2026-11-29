//// Adapter for the existing Pylae SQL corpora. Requires the sibling Pylae checkout.
//// Corpus and successful-result checks follow pylae/benchmarks/src/pylae_bench.gleam.

import gleam/int
import gleam/list
import gleam/string
import penlight/benchmark as bench
import penlight/benchmark/types.{Unit}
import pylae/sql/lexer
import pylae/sql/parser

pub fn corpus() -> List(String) {
  [
    "SELECT 1",
    "SELECT id, email FROM users WHERE id = 42",
    "SELECT * FROM orders WHERE customer_id = 7 AND status = 'paid' ORDER BY created_at DESC LIMIT 10",
    "INSERT INTO users (name, email) VALUES ('Ana', 'ana@example.com')",
    "INSERT INTO events (kind, payload) VALUES ('a', 'one'), ('b', 'two'), ('c', 'three')",
    "UPDATE accounts SET balance = balance - 10 WHERE id = 3",
    "DELETE FROM sessions WHERE expires_at < NOW()",
    "SELECT u.id, COUNT(*) FROM users u INNER JOIN orders o ON o.user_id = u.id GROUP BY u.id HAVING COUNT(*) > 5 ORDER BY 2 DESC LIMIT 20",
    "SELECT * FROM t WHERE id IN (1, 2, 3, 4, 5, 6, 7, 8, 9, 10)",
    "SELECT CASE WHEN score > 90 THEN 'A' WHEN score > 80 THEN 'B' ELSE 'C' END FROM exams",
    "CREATE TABLE users (id INT PRIMARY KEY, email VARCHAR(255) NOT NULL UNIQUE, created_at TEXT)",
    "SELECT payload->>'$.name' AS name FROM docs WHERE JSON_EXTRACT(payload, '$.age') > 18",
    "SELECT * FROM a WHERE b BETWEEN 10 AND 20 AND c LIKE 'foo%'",
    "SET @total = 0",
    "SHOW TABLES",
    "SELECT * FROM t1 UNION ALL SELECT * FROM t2",
    "BEGIN",
    "COMMIT",
    "SELECT `select`, `from` FROM `table` WHERE `where` = 1",
    "SELECT * FROM metrics WHERE (tenant_id = 1 AND kind = 'request') OR (tenant_id = 2 AND kind = 'error') ORDER BY ts DESC LIMIT 100",
  ]
}

pub fn parse_corpus() -> List(String) {
  [
    "SELECT 1",
    "SELECT id, email FROM users WHERE id = 42",
    "SELECT * FROM orders WHERE customer_id = 7 AND status = 'paid' ORDER BY created_at DESC LIMIT 10",
    "INSERT INTO users (name, email) VALUES ('Ana', 'ana@example.com')",
    "UPDATE accounts SET balance = balance - 10 WHERE id = 3",
    "DELETE FROM sessions WHERE expires_at < 100",
    "CREATE TABLE metrics (id INT PRIMARY KEY, name VARCHAR(255) NOT NULL)",
    "BEGIN",
    "SELECT COUNT(*) FROM events WHERE kind = 'request' AND ts BETWEEN 100 AND 200",
    "SELECT u.id, u.email FROM users u WHERE u.id IN (1, 2, 3) AND u.email LIKE '%@example.com'",
  ]
}

pub fn main() {
  let context = lexer.context(lexer.mysql())
  let statements = corpus()
  let parsing = parse_corpus()
  let bytes = list.fold(statements, 0, fn(n, s) { n + string.byte_size(s) })
  let tokens =
    list.fold(statements, 0, fn(n, s) {
      let assert Ok(tokens) = lexer.lex(s)
      n + list.length(tokens)
    })
  let lexer_case =
    bench.new("lexer", fn() {
      list.map(statements, fn(sql) {
        let assert Ok(tokens) = lexer.lex_with_context(sql, context)
        tokens
      })
    })
    |> bench.workload("pylae-mysql-oltp-20-v1")
    |> bench.operations(list.length(statements))
    |> bench.units([
      Unit("bytes", int.to_float(bytes)),
      Unit("tokens", int.to_float(tokens)),
      Unit("statements", int.to_float(list.length(statements))),
    ])
  let parser_case =
    bench.new("parser", fn() {
      list.map(parsing, fn(sql) {
        let assert Ok(ast) = parser.parse(sql, context)
        ast
      })
    })
    |> bench.workload("pylae-mysql-parser-10-v1")
    |> bench.operations(list.length(parsing))
    |> bench.units([Unit("statements", int.to_float(list.length(parsing)))])
  bench.run([lexer_case, parser_case])
}
