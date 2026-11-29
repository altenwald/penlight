//// Comparison policy and orchestration, shared by Erlang and JavaScript.

import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/result
import penlight/internal/config.{type Config}
import penlight/internal/model as m
import penlight/internal/report
import penlight/internal/runtime as rt
import penlight/internal/terminal
import penlight/internal/value as v

fn diagnostic_key(t) {
  let d = v.get(t, "detail")
  list.map(["message", "kind", "operator", "values"], fn(k) { v.get(d, k) })
}

pub fn merge(runs: List(v.Value)) -> v.Value {
  let erlang = m.named(runs, "target", "erlang") |> v.get("data")
  let javascript = m.named(runs, "target", "javascript") |> v.get("data")
  let et = v.array(erlang, "tests")
  let jt = v.array(javascript, "tests")
  let tests =
    m.unique_names(list.append(et, jt), "name")
    |> list.map(fn(name) {
      let e = m.named(et, "name", name)
      let j = m.named(jt, "name", name)
      optional_object([
        #("name", v.Text(name)),
        #("erlang", e),
        #("javascript", j),
        #(
          "different",
          v.Bool(
            e == v.Null
            || j == v.Null
            || v.str(e, "status") != v.str(j, "status"),
          ),
        ),
        #(
          "diagnosticDifferent",
          v.Bool(
            v.str(e, "status") == "fail"
            && v.str(j, "status") == "fail"
            && diagnostic_key(e) != diagnostic_key(j),
          ),
        ),
      ])
    })
  let ec = v.array(erlang, "coverage")
  let jc = v.array(javascript, "coverage")
  let modules =
    m.unique_names(list.append(ec, jc), "source")
    |> list.map(fn(source) {
      let e = m.named(ec, "source", source)
      let j = m.named(jc, "source", source)
      let changed =
        e != v.Null && j != v.Null && v.str(e, "text") != v.str(j, "text")
      let lines =
        list.append(m.lines(e), m.lines(j))
        |> list.map(fn(p) { p.0 })
        |> list.unique
        |> list.sort(int.compare)
      let differences = case changed {
        True -> []
        False ->
          list.filter(lines, fn(n) {
            let a = m.line(e, n)
            let b = m.line(j, n)
            a != v.Null
            && b != v.Null
            && { v.integer(a) > 0 } != { v.integer(b) > 0 }
          })
      }
      let instrumentation = case changed {
        True -> []
        False ->
          list.filter(lines, fn(n) {
            { m.line(e, n) == v.Null } != { m.line(j, n) == v.Null }
          })
      }
      optional_object([
        #("source", v.Text(source)),
        #("erlang", e),
        #("javascript", j),
        #("sourceChanged", v.Bool(changed)),
        #("coverageDifferent", v.Array(list.map(differences, v.Int))),
        #("instrumentationDifferent", v.Array(list.map(instrumentation, v.Int))),
      ])
    })
  v.Object([
    #("schema", v.Int(2)),
    #("mode", v.Text("compare")),
    #(
      "package",
      v.Text(case v.str(erlang, "package"), v.str(javascript, "package") {
        "", "" -> "Comparison"
        "", s -> s
        s, _ -> s
      }),
    ),
    #("runs", v.Array(runs)),
    #("tests", v.Array(tests)),
    #("modules", v.Array(modules)),
    #(
      "differentTests",
      v.Int(list.count(tests, fn(t) { v.flag(t, "different") })),
    ),
    #(
      "diagnosticDifferences",
      v.Int(list.count(tests, fn(t) { v.flag(t, "diagnosticDifferent") })),
    ),
  ])
}

pub fn code(data: v.Value) -> Int {
  let runs = v.array(data, "runs")
  case list.any(runs, fn(r) { v.num(r, "code") >. 1.0 }) {
    True -> 2
    False ->
      case
        list.any(runs, fn(r) { v.num(r, "code") != 0.0 })
        || v.num(data, "differentTests") >. 0.0
      {
        True -> 1
        False -> 0
      }
  }
}

fn backend(
  target: String,
  directory: String,
  c: Config,
  done: fn(v.Value) -> Nil,
) {
  let directory = directory <> "/" <> target
  let path = directory <> "/results.json"
  rt.remove(path)
  let args = [
    "run",
    "--target",
    target,
    "-m",
    "penlight",
    "--",
    "--no-config",
    "--no-compare",
    case c.coverage {
      True -> "--coverage"
      False -> "--no-coverage"
    },
    "--json",
    path,
    "--timeout",
    int.to_string(c.timeout),
    "--min-coverage",
    float.to_string(c.minimum),
    "--filter",
    c.filter,
    case c.color {
      True -> "--color"
      False -> "--no-color"
    },
  ]
  let args =
    list.append(args, case c.html {
      "" -> ["--no-html"]
      _ -> ["--html", directory <> "/index.html"]
    })
  io.println("\n  ━━ " <> m.label(target) <> " ━━\n")
  use code, log <- rt.command(args)
  let decoded = rt.read(path) |> result.try(fn(s) { m.decode(s, target) })
  let #(data, error) = case decoded {
    Error(e) -> #(v.Null, v.Text(e))
    Ok(data) -> #(data, case code > 1 {
      True -> v.Text("The backend could not complete its report.")
      False -> v.Null
    })
  }
  done(
    v.Object([
      #("target", v.Text(target)),
      #(
        "code",
        v.Int(case error {
          v.Null -> code
          _ -> 2
        }),
      ),
      #("data", data),
      #("error", error),
      #("log", case error {
        v.Null -> v.Null
        _ -> v.Text(log)
      }),
    ]),
  )
}

pub fn run(c: Config, failed: fn(String) -> Nil) {
  let directory = case c.html {
    "" -> rt.temporary()
    path -> path <> "_files"
  }
  use erlang <- backend("erlang", directory, c)
  use javascript <- backend("javascript", directory, c)
  let data = merge([erlang, javascript])
  let written = case c.html {
    "" -> Ok(Nil)
    path -> report.write(path, data)
  }
  let written =
    written
    |> result.try(fn(_) {
      case c.json {
        "" -> Ok(Nil)
        path -> rt.write(path, v.encode(data))
      }
    })
  terminal.comparison(data)
  case c.html {
    "" -> Nil
    path -> io.println("  Comparison HTML → " <> path)
  }
  case c.tui {
    True -> terminal.browse(v.array(data, "modules"), True)
    False -> Nil
  }
  case c.html {
    "" -> rt.remove(directory)
    _ -> Nil
  }
  case written {
    Error(e) -> failed(e)
    Ok(_) -> rt.exit_code(code(data))
  }
}

fn optional_object(fields: List(#(String, v.Value))) {
  v.Object(list.filter(fields, fn(p) { p.1 != v.Null }))
}
