//// One configuration policy for both runtimes. No I/O or platform conditionals.

import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import penlight/internal/value as v

pub type Config {
  Config(
    coverage: Bool,
    html: String,
    json: String,
    filter: String,
    timeout: Int,
    minimum: Float,
    color: Bool,
    tui: Bool,
    compare: Bool,
  )
}

pub fn defaults(color: Bool) -> Config {
  Config(False, "", "", "", 5000, 0.0, color, False, False)
}

pub fn file(args: List(String)) -> Result(#(String, Bool), String) {
  file_loop(args, #("penlight.json", False))
}

fn file_loop(args, selected) {
  case args {
    [] -> Ok(selected)
    ["--config", path, ..rest] ->
      case path == "" || string.starts_with(path, "--") {
        True -> Error("Missing value for --config")
        False -> file_loop(rest, #(path, True))
      }
    ["--config"] -> Error("Missing value for --config")
    ["--no-config", ..rest] -> file_loop(rest, #("", False))
    [key, _, ..rest]
      if key == "--filter"
      || key == "--timeout"
      || key == "--min-coverage"
      || key == "--html"
      || key == "--json"
    -> file_loop(rest, selected)
    [_, ..rest] -> file_loop(rest, selected)
  }
}

pub fn parse(
  args: List(String),
  contents: String,
  color: Bool,
) -> Result(Config, String) {
  use data <- result.try(v.parse(contents))
  use entries <- result.try(case data {
    v.Object(xs) -> Ok(xs)
    _ -> Error("Penlight config must be an object")
  })
  use base <- result.try(
    list.try_fold(entries, defaults(color), fn(c, pair) {
      set(c, pair.0, pair.1)
    }),
  )
  use c <- result.try(flags(args, base))
  case !c.coverage && { c.minimum >. 0.0 || c.tui } {
    True ->
      Error(
        "--min-coverage and --tui require --coverage (use --min-coverage 0 / --no-tui to override config)",
      )
    False -> Ok(c)
  }
}

fn set(c: Config, key: String, value: v.Value) -> Result(Config, String) {
  case key, value {
    "coverage", v.Bool(b) -> Ok(Config(..c, coverage: b))
    "compare", v.Bool(b) -> Ok(Config(..c, compare: b))
    "tui", v.Bool(b) -> Ok(Config(..c, tui: b))
    "color", v.Bool(b) -> Ok(Config(..c, color: b))
    "html", v.Null -> Ok(Config(..c, html: ""))
    "json", v.Null -> Ok(Config(..c, json: ""))
    "html", v.Text(s) if s != "" -> Ok(Config(..c, html: s))
    "json", v.Text(s) if s != "" -> Ok(Config(..c, json: s))
    "filter", v.Text(s) -> Ok(Config(..c, filter: s))
    "timeout", _ -> {
      let n = v.number(value)
      case
        v.is_number(value)
        && n >. 0.0
        && n <=. 9_007_199_254_740_991.0
        && int.to_float(float.round(n)) == n
      {
        True -> Ok(Config(..c, timeout: v.integer(value)))
        False -> Error("Invalid configuration option: timeout")
      }
    }
    "min_coverage", _ -> {
      let n = v.number(value)
      case v.is_number(value) && n >=. 0.0 && n <=. 100.0 {
        True -> Ok(Config(..c, minimum: n))
        False -> Error("Invalid configuration option: min_coverage")
      }
    }
    _, _ -> Error("Invalid configuration option: " <> key)
  }
}

fn flags(args: List(String), c: Config) -> Result(Config, String) {
  case args {
    [] -> Ok(c)
    ["--", ..rest] | ["--no-config", ..rest] -> flags(rest, c)
    ["--config", _, ..rest] -> flags(rest, c)
    ["--coverage", ..rest] -> flags(rest, Config(..c, coverage: True))
    ["--no-coverage", ..rest] -> flags(rest, Config(..c, coverage: False))
    ["--compare", ..rest] -> flags(rest, Config(..c, compare: True))
    ["--no-compare", ..rest] -> flags(rest, Config(..c, compare: False))
    ["--tui", ..rest] -> flags(rest, Config(..c, tui: True))
    ["--no-tui", ..rest] -> flags(rest, Config(..c, tui: False))
    ["--color", ..rest] -> flags(rest, Config(..c, color: True))
    ["--no-color", ..rest] -> flags(rest, Config(..c, color: False))
    ["--no-html", ..rest] -> flags(rest, Config(..c, html: ""))
    ["--no-json", ..rest] -> flags(rest, Config(..c, json: ""))
    [key, raw, ..rest]
      if key == "--filter"
      || key == "--timeout"
      || key == "--min-coverage"
      || key == "--html"
      || key == "--json"
    -> {
      use _ <- result.try(case string.starts_with(raw, "--") {
        True -> Error("Missing value for " <> key)
        False -> Ok(Nil)
      })
      use value <- result.try(case key {
        "--timeout" | "--min-coverage" -> v.parse(raw)
        _ -> Ok(v.Text(raw))
      })
      let key = key |> string.drop_start(2) |> string.replace("-", "_")
      use next <- result.try(set(c, key, value))
      flags(rest, next)
    }
    [key, ..] -> Error("Invalid option: " <> key)
  }
}

pub const help =
  "Penlight · Run tests. Illuminate coverage.\nUsage: gleam run -m penlight -- [options]\n  --coverage / --no-coverage  Measure coverage (default off)\n  --html PATH / --no-html    HTML report (default off)\n  --json PATH / --no-json    JSON export (default off)\n  --config PATH             Settings (default optional penlight.json)\n  --no-config               Ignore settings files\n  --compare / --no-compare  Compare Erlang and Node.js\n  --filter TEXT             Select test names\n  --timeout MS              Per-test timeout (default 5000)\n  --min-coverage N          Minimum percentage (requires --coverage)\n  --tui / --no-tui          Source explorer (requires --coverage)\n  --color / --no-color      ANSI colors (default honors NO_COLOR)\n  --help                    Show this help\n"
