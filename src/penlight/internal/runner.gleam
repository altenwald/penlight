//// Test selection, ordering, sequencing, timing and suite assembly in Gleam.

import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import penlight/internal/config.{type Config}
import penlight/internal/model
import penlight/internal/runtime as rt
import penlight/internal/terminal
import penlight/internal/value as v

/// Read the root package name, before the first TOML table. Gleam validates the
/// full manifest during compilation; no general TOML parser is needed here.
pub fn package(text: String) -> Result(String, String) {
  let lines =
    string.split(text, "\n")
    |> list.map(string.trim)
    |> list.take_while(fn(s) { !string.starts_with(s, "[") })
  use line <- result.try(
    list.find(lines, fn(line) {
      case string.split_once(line, "=") {
        Ok(#(key, _)) -> string.trim(key) == "name"
        Error(_) -> False
      }
    })
    |> result.map_error(fn(_) { "Cannot read package name from gleam.toml" }),
  )
  let assert Ok(#(_, raw)) = string.split_once(line, "=")
  let raw = string.trim(raw)
  case string.starts_with(raw, "\"") {
    False -> Error("Cannot read package name from gleam.toml")
    True ->
      case string.split_once(string.drop_start(raw, 1), "\"") {
        Ok(#(name, _)) if name != "" -> Ok(name)
        _ -> Error("Cannot read package name from gleam.toml")
      }
  }
}

pub fn selection(discovered: List(v.Value), filter: String) -> List(v.Value) {
  discovered
  |> list.filter(fn(t) {
    string.ends_with(v.str(t, "name"), "_test")
    && model.selected(v.str(t, "name"), filter)
  })
  |> list.sort(fn(a, b) { string.compare(v.str(a, "name"), v.str(b, "name")) })
}

pub fn run(c: Config, done: fn(v.Value) -> Nil, failed: fn(String) -> Nil) {
  case rt.read("gleam.toml") |> result.try(package) {
    Error(e) -> failed(e)
    Ok(pkg) -> {
      use session, discovered <-
        rt.prepare(pkg, c.coverage, int.max(5000, c.timeout), _, failed)
      let fail = fn(e) {
        rt.close(session)
        failed(e)
      }
      case v.parse(discovered) {
        Error(e) -> fail(e)
        Ok(raw) -> {
          let tests = selection(v.items(raw), c.filter)
          case tests {
            [] -> fail("No tests matched")
            _ -> {
              let start = rt.now()
              use results <- execute(tests, [], session, c, _, fail)
              let duration = float.round(rt.now() -. start)
              let coverage = rt.finish(session) |> result.try(v.parse)
              rt.close(session)
              case coverage {
                Error(e) -> failed(e)
                Ok(coverage) ->
                  done(
                    v.Object([
                      #("schema", v.Int(2)),
                      #("target", v.Text(rt.target)),
                      #("package", v.Text(pkg)),
                      #("duration", v.Int(duration)),
                      #("coverageEnabled", v.Bool(c.coverage)),
                      #("minCoverage", case c.coverage {
                        True -> v.Float(c.minimum)
                        False -> v.Null
                      }),
                      #("tests", v.Array(results)),
                      #("coverage", coverage),
                    ]),
                  )
              }
            }
          }
        }
      }
    }
  }
}

fn execute(tests, results, session, c: Config, done, failed) {
  case tests {
    [] -> done(list.reverse(results))
    [descriptor, ..rest] -> {
      use text <-
        rt.run_test(session, v.encode(descriptor), c.timeout, _, failed)
      case v.parse(text) {
        Error(e) -> failed(e)
        Ok(t) -> {
          let t = v.set(t, "detail", v.get(t, "detail"))
          terminal.test_result(t, c.color)
          execute(rest, [t, ..results], session, c, done, failed)
        }
      }
    }
  }
}
