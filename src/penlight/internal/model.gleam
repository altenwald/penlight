//// Shared result interpretation and statistics. Runtime adapters only observe.

import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import penlight/internal/value as v

pub fn decode(text: String, target: String) -> Result(v.Value, String) {
  use data <- result.try(v.parse(text))
  case v.get(data, "schema"), v.get(data, "tests"), v.get(data, "coverage") {
    v.Int(2), v.Array(_), v.Array(_) ->
      case v.str(data, "target") == target {
        True -> Ok(data)
        False -> Error("Invalid backend target")
      }
    _, _, _ -> Error("Invalid backend result schema")
  }
}

pub fn counts(module: v.Value) -> #(Int, Int) {
  let values =
    v.get(module, "lines") |> v.fields |> list.map(fn(p) { v.integer(p.1) })
  #(list.count(values, fn(n) { n > 0 }), list.length(values))
}

pub fn totals(modules: List(v.Value)) -> #(Int, Int) {
  list.fold(modules, #(0, 0), fn(acc, module) {
    let #(h, t) = counts(module)
    #(acc.0 + h, acc.1 + t)
  })
}

pub fn percent(hit: Int, total: Int) -> Float {
  case total {
    0 -> 100.0
    _ -> int.to_float(hit) *. 100.0 /. int.to_float(total)
  }
}

pub fn decimal(n: Float) -> String {
  let rounded = float.round(n *. 10.0)
  int.to_string(rounded / 10)
  <> "."
  <> int.to_string(int.absolute_value(rounded % 10))
}

pub fn passed(tests: List(v.Value)) -> Int {
  list.count(tests, fn(t) { v.str(t, "status") == "pass" })
}

pub fn code(data: v.Value, minimum: Float) -> Int {
  let tests = v.array(data, "tests")
  let #(hit, total) = totals(v.array(data, "coverage"))
  case passed(tests) != list.length(tests) || percent(hit, total) <. minimum {
    True -> 1
    False -> 0
  }
}

pub fn label(target: String) -> String {
  case target {
    "erlang" -> "Erlang / OTP"
    "javascript" -> "Node.js / V8"
    _ -> target
  }
}

pub fn selected(name: String, filter: String) -> Bool {
  string.contains(name, filter)
}

pub fn lines(module: v.Value) -> List(#(Int, Int)) {
  v.get(module, "lines")
  |> v.fields
  |> list.map(fn(p) { #(int.parse(p.0) |> result.unwrap(0), v.integer(p.1)) })
  |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
}

pub fn line(module: v.Value, number: Int) -> v.Value {
  v.get(v.get(module, "lines"), int.to_string(number))
}

pub fn unique_names(values: List(v.Value), field: String) -> List(String) {
  values
  |> list.map(fn(x) { v.str(x, field) })
  |> list.unique
  |> list.sort(string.compare)
}

pub fn named(values: List(v.Value), key: String, name: String) -> v.Value {
  list.find(values, fn(x) { v.str(x, key) == name }) |> result.unwrap(v.Null)
}

/// Test duration retains two decimal places on both targets.
pub fn milliseconds(n: Float) -> String {
  let rounded = float.round(n *. 100.0)
  int.to_string(rounded / 100)
  <> "."
  <> string.pad_start(int.to_string(int.absolute_value(rounded % 100)), 2, "0")
}
