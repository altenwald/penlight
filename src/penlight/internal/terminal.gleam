//// Shared console rendering and source explorer for both runtimes.

import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/result
import gleam/string
import penlight/internal/config.{type Config}
import penlight/internal/model as m
import penlight/internal/runtime as rt
import penlight/internal/value as v

pub fn paint(text: String, code: String, color: Bool) -> String {
  case color {
    True -> "\u{1b}[" <> code <> "m" <> text <> "\u{1b}[0m"
    False -> text
  }
}

pub fn test_result(t: v.Value, color: Bool) {
  let #(icon, code) = case v.str(t, "status") {
    "pass" -> #("✓", "38;5;120")
    _ -> #("✗", "38;5;203")
  }
  io.println(
    "  "
    <> paint(icon, code, color)
    <> " "
    <> v.str(t, "name")
    <> " "
    <> m.milliseconds(v.num(t, "ms"))
    <> " ms",
  )
  let d = v.get(t, "detail")
  case d {
    v.Null -> Nil
    _ -> {
      case v.str(d, "file") {
        "" -> Nil
        file ->
          io.println(
            "    "
            <> file
            <> ":"
            <> int.to_string(v.integer(v.get(d, "line")))
            <> "\n    "
            <> v.str(d, "snippet"),
          )
      }
      io.println("    " <> v.str(d, "message"))
      list.each(v.array(d, "values"), fn(x) {
        io.println(
          "    "
          <> paint(v.str(x, "label") <> ":", "36;1", color)
          <> " "
          <> v.str(x, "value"),
        )
      })
    }
  }
}

pub fn stats(module: v.Value) -> String {
  case module {
    v.Null -> "unavailable"
    _ -> {
      let #(h, t) = m.counts(module)
      m.decimal(m.percent(h, t))
      <> "% ("
      <> int.to_string(h)
      <> "/"
      <> int.to_string(t)
      <> ")"
    }
  }
}

pub fn summary(data: v.Value) -> String {
  let tests = v.array(data, "tests")
  let p = m.passed(tests)
  let #(h, t) = m.totals(v.array(data, "coverage"))
  int.to_string(p)
  <> " passed · "
  <> int.to_string(list.length(tests) - p)
  <> " failed · "
  <> int.to_string(v.integer(v.get(data, "duration")))
  <> " ms"
  <> case v.flag(data, "coverageEnabled") {
    True -> " · " <> m.decimal(m.percent(h, t)) <> "% coverage"
    False -> " · coverage disabled"
  }
}

pub fn suite(data: v.Value, c: Config) {
  case c.coverage {
    False -> Nil
    True -> {
      io.println("\n  COVERAGE · executable Gleam lines\n")
      list.each(v.array(data, "coverage"), fn(module) {
        let #(h, t) = m.counts(module)
        let pct = m.percent(h, t)
        let fill = float.round(pct /. 5.0)
        let code = case pct {
          x if x >=. 90.0 -> "38;5;120"
          x if x >=. 70.0 -> "38;5;221"
          _ -> "38;5;203"
        }
        io.println(
          "  "
          <> paint(
            string.repeat("█", fill) <> string.repeat("░", 20 - fill),
            code,
            c.color,
          )
          <> " "
          <> stats(module)
          <> " "
          <> v.str(module, "source"),
        )
        let missing =
          m.lines(module)
          |> list.filter(fn(p) { p.1 == 0 })
          |> list.map(fn(p) { int.to_string(p.0) })
        case missing {
          [] -> Nil
          _ -> io.println("    uncovered: " <> string.join(missing, ", "))
        }
      })
      case
        list.any(v.array(data, "tests"), fn(t) {
          v.flag(t, "incompleteCoverage")
        })
      {
        True ->
          io.println(
            "  Coverage excludes interrupted test processes; their partial counts could not be collected.",
          )
        False -> Nil
      }
    }
  }
  io.println("\n  " <> summary(data))
  let #(h, t) = m.totals(v.array(data, "coverage"))
  case m.percent(h, t) <. c.minimum {
    True ->
      io.println(
        "  Coverage is below the required "
        <> float.to_string(c.minimum)
        <> "%.",
      )
    False -> Nil
  }
}

pub const note =
  "OTP and V8 instrument different executable lines. Percentages use each backend’s own denominator. — means not instrumented; 0 means instrumented but not executed. Different counts are not automatically a behavioural difference."

pub fn comparison(data: v.Value) {
  io.println("\n  ✦ PENLIGHT · ERLANG / NODE COMPARISON\n")
  list.each(v.array(data, "runs"), fn(r) {
    io.println(
      "  "
      <> m.label(v.str(r, "target"))
      <> ": "
      <> case v.get(r, "data") {
        v.Null -> "unavailable"
        d -> summary(d)
      },
    )
  })
  io.println(
    "\n  "
    <> int.to_string(v.integer(v.get(data, "differentTests")))
    <> " tests with different outcomes or missing from one backend",
  )
  io.println(
    "  "
    <> int.to_string(v.integer(v.get(data, "diagnosticDifferences")))
    <> " failed tests with different diagnostics",
  )
  list.each(
    v.array(data, "tests") |> list.filter(fn(t) { v.flag(t, "different") }),
    fn(t) {
      io.println(
        "    "
        <> v.str(t, "name")
        <> ": Erlang "
        <> v.str(v.get(t, "erlang"), "status")
        <> " / Node "
        <> v.str(v.get(t, "javascript"), "status"),
      )
    },
  )
  list.each(v.array(data, "modules"), fn(module) {
    io.println(
      "  "
      <> v.str(module, "source")
      <> "\n    "
      <> stats(v.get(module, "erlang"))
      <> " / "
      <> stats(v.get(module, "javascript")),
    )
  })
  case v.array(data, "modules") {
    [] -> Nil
    _ -> io.println(note)
  }
}

pub fn browse(modules: List(v.Value), compare: Bool) {
  io.println(
    "\n  ✦ "
    <> case compare {
      True -> "COMPARISON EXPLORER · OTP / Node"
      False -> "COVERAGE EXPLORER"
    },
  )
  list.index_map(modules, fn(module, i) {
    io.println("  [" <> int.to_string(i + 1) <> "] " <> v.str(module, "source"))
  })
  case rt.input("  Module number, q to quit › ") {
    "q" -> Nil
    text -> {
      let index = int.parse(text) |> result.unwrap(0)
      case
        case index > 0 {
          True -> list.first(list.drop(modules, index - 1))
          False -> Error(Nil)
        }
      {
        Error(_) -> Nil
        Ok(module) -> {
          case v.flag(module, "sourceChanged") {
            True ->
              io.println(
                "  Source changed between runs; inspect each backend report.",
              )
            False -> show(module, compare, 0, False)
          }
        }
      }
      browse(modules, compare)
    }
  }
}

fn show(module, compare, page, filtered) {
  let source = case compare {
    False -> module
    True ->
      case v.get(module, "erlang") {
        v.Null -> v.get(module, "javascript")
        x -> x
      }
  }
  let rows =
    string.split(v.str(source, "text"), "\n")
    |> list.index_map(fn(text, i) { #(i + 1, text) })
    |> list.filter(fn(row) {
      !filtered
      || case compare {
        True ->
          list.contains(v.array(module, "coverageDifferent"), v.Int(row.0))
          || list.contains(
            v.array(module, "instrumentationDifferent"),
            v.Int(row.0),
          )
        False -> m.line(module, row.0) == v.Int(0)
      }
    })
  let pages = int.max(1, { list.length(rows) + 23 } / 24)
  let page = int.clamp(page, 0, pages - 1)
  io.println(
    "\n  "
    <> v.str(module, "source")
    <> " · page "
    <> int.to_string(page + 1)
    <> "/"
    <> int.to_string(pages),
  )
  rows
  |> list.drop(page * 24)
  |> list.take(24)
  |> list.each(fn(row) {
    let counts = case compare {
      True ->
        count(m.line(v.get(module, "erlang"), row.0))
        <> " "
        <> count(m.line(v.get(module, "javascript"), row.0))
      False -> count(m.line(module, row.0))
    }
    io.println(
      "  "
      <> string.pad_start(int.to_string(row.0), 4, " ")
      <> " "
      <> counts
      <> " │ "
      <> row.1,
    )
  })
  case rt.input("  [n]ext [p]rev [m]issing/[d]ifferences [b]ack › ") {
    "q" | "b" -> Nil
    "n" -> show(module, compare, page + 1, filtered)
    "p" -> show(module, compare, page - 1, filtered)
    "m" | "d" -> show(module, compare, 0, !filtered)
    _ -> show(module, compare, page, filtered)
  }
}

fn count(value) {
  case value {
    v.Null -> "     —"
    _ -> string.pad_start(int.to_string(v.integer(value)), 6, " ")
  }
}
