//// Benchmark CLI and archive comparison. No measurement happens while formatting.

import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/result
import gleam/string
import penlight/benchmark/report
import penlight/benchmark/types.{type Report, type Settings, Report, Settings}
import penlight/internal/benchmark_engine as engine
import penlight/internal/benchmark_host as host
import penlight/internal/runtime as rt

pub type Options {
  Options(
    settings: Settings,
    filter: String,
    output: String,
    html: String,
    baseline: String,
    label: String,
    revision: String,
    environment: String,
    check: Bool,
  )
}

pub fn parse(args: List(String)) -> Result(Options, String) {
  use options <- result.try(flags(
    args,
    Options(engine.defaults(), "", "", "", "", "", "", "", False),
  ))
  use _ <- result.try(engine.validate(options.settings))
  case
    options.check
    && { options.output != "" || options.html != "" || options.baseline != "" }
  {
    True ->
      Error(
        "--check does not measure or write reports; remove --output, --html and --baseline",
      )
    False -> Ok(options)
  }
}

fn flags(args, o: Options) {
  case args {
    [] -> Ok(o)
    ["--check", ..rest] -> flags(rest, Options(..o, check: True))
    ["--", ..rest] -> flags(rest, o)
    [key, value, ..rest] -> {
      use _ <- result.try(case value == "" || string.starts_with(value, "--") {
        True -> Error("Missing value for " <> key)
        False -> Ok(Nil)
      })
      use updated <- result.try(case key {
        "--filter" -> Ok(Options(..o, filter: value))
        "--output" -> Ok(Options(..o, output: value))
        "--html" -> Ok(Options(..o, html: value))
        "--baseline" -> Ok(Options(..o, baseline: value))
        "--label" -> Ok(Options(..o, label: value))
        "--revision" -> Ok(Options(..o, revision: value))
        "--environment" -> Ok(Options(..o, environment: value))
        "--samples" | "--max-iterations" -> {
          use n <- result.try(
            int.parse(value)
            |> result.map_error(fn(_) { "Invalid integer for " <> key }),
          )
          Ok(
            Options(..o, settings: case key {
              "--samples" -> Settings(..o.settings, samples: n)
              _ -> Settings(..o.settings, max_iterations: n)
            }),
          )
        }
        "--warmup-ms" | "--sample-ms" | "--max-case-ms" -> {
          use n <- result.try(
            case int.parse(value) {
              Ok(n) -> Ok(int.to_float(n))
              Error(_) -> float.parse(value)
            }
            |> result.map_error(fn(_) { "Invalid duration for " <> key }),
          )
          Ok(
            Options(..o, settings: case key {
              "--warmup-ms" -> Settings(..o.settings, warmup_ms: n)
              "--sample-ms" -> Settings(..o.settings, sample_ms: n)
              _ -> Settings(..o.settings, max_case_ms: n)
            }),
          )
        }
        _ -> Error("Unknown benchmark option: " <> key)
      })
      flags(rest, updated)
    }
    [key] -> Error("Unknown option or missing value: " <> key)
  }
}

pub const help =
  "Penlight benchmarks\nRun your benchmark module with gleam run -m my_bench -- [options]\n  --samples N             Measurement batches (default 30, minimum 2)\n  --warmup-ms N           Warmup duration (default 1000)\n  --sample-ms N           Target batch duration (default 50)\n  --max-iterations N      Batch invocation limit (default 10000000)\n  --max-case-ms N         Timed-work budget, checked between batches (default 30000)\n  --filter TEXT           Select scenario names\n  --check                 Execute each scenario once without measurement\n  --output PATH           Save a new JSON archive; never overwrite\n  --html PATH             Save a standalone HTML report; never overwrite\n  --baseline PATH         Compare with a saved archive without modifying it\n  --label TEXT            Human-readable run label\n  --revision TEXT         Source revision, e.g. git commit\n  --environment TEXT      Machine/build identity for compatibility checks\n  --help                  Show this help\nOffline: gleam run -m penlight/benchmark -- --compare OLD.json NEW.json [--html PATH]\n"

fn fail(message, code) {
  io.println("Benchmark error: " <> message)
  rt.exit_code(code)
}

fn absent(path) {
  case path == "" || !rt.exists(path) {
    True -> Ok(Nil)
    False ->
      Error("Output already exists: " <> path <> "; choose a new archive name")
  }
}

fn write_outputs(o: Options, data: Report, comparison) {
  use _ <- result.try(case o.output {
    "" -> Ok(Nil)
    path -> report.save(path, data)
  })
  case o.html {
    "" -> Ok(Nil)
    path -> host.save_new(path, report.html(data, comparison))
  }
}

pub fn execute(
  measure: fn(Settings, String) -> Result(Report, String),
  check: fn(String) -> Result(Nil, String),
) {
  let args = rt.args()
  case list.contains(args, "--help") {
    True -> io.println(help)
    False ->
      case parse(args) {
        Error(e) -> fail(e, 2)
        Ok(o) -> {
          let preflight =
            absent(o.output)
            |> result.try(fn(_) { absent(o.html) })
            |> result.try(fn(_) {
              case o.baseline {
                "" -> Ok([])
                path -> report.load(path) |> result.map(fn(b) { [b] })
              }
            })
          case preflight {
            Error(e) -> fail(e, 2)
            Ok(baseline) ->
              case o.check {
                True ->
                  case check(o.filter) {
                    Ok(_) ->
                      io.println(
                        "Benchmark scenarios checked successfully (not measured).",
                      )
                    Error(e) -> fail(e, 1)
                  }
                False -> {
                  io.println(
                    "Penlight: calibrating, warming up and measuring benchmarks…",
                  )
                  case measure(o.settings, o.filter) {
                    Error(e) -> fail(e, 1)
                    Ok(data) -> {
                      let data =
                        Report(
                          ..data,
                          label: o.label,
                          revision: o.revision,
                          environment: [
                            #("identity", o.environment),
                            ..data.environment
                          ],
                        )
                      let comparison = case baseline {
                        [] -> []
                        [old, ..] -> report.compare(old, data)
                      }
                      io.println(report.terminal(data))
                      case comparison {
                        [] -> Nil
                        _ -> io.println(report.comparison_terminal(comparison))
                      }
                      case write_outputs(o, data, comparison) {
                        Error(e) -> fail(e, 2)
                        Ok(_) -> Nil
                      }
                    }
                  }
                }
              }
          }
        }
      }
  }
}

pub fn offline() {
  let args = rt.args()
  case args {
    ["--compare", old, new] -> offline_compare(old, new, "")
    ["--compare", old, new, "--html", path] -> offline_compare(old, new, path)
    [] | ["--help"] -> io.println(help)
    _ -> fail("Expected --compare OLD.json NEW.json [--html PATH]", 2)
  }
}

fn offline_compare(old, new, path) {
  let loaded = {
    use _ <- result.try(absent(path))
    use baseline <- result.try(report.load(old))
    use current <- result.try(report.load(new))
    Ok(#(baseline, current))
  }
  case loaded {
    Error(e) -> fail(e, 2)
    Ok(#(baseline, current)) -> {
      let comparison = report.compare(baseline, current)
      io.println(report.comparison_terminal(comparison))
      case path {
        "" -> Nil
        _ ->
          case host.save_new(path, report.html(current, comparison)) {
            Ok(_) -> Nil
            Error(e) -> fail(e, 2)
          }
      }
    }
  }
}
