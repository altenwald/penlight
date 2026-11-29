//// Versioned benchmark archives, descriptive reports and historical comparisons.
//// Raw samples are authoritative; statistics are recomputed on load.

import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import penlight/benchmark/types.{
  type CaseResult, type Report, type Sample, type Settings, CaseResult,
  Comparison, Measurements, Report, Sample, Settings, Unit,
}
import penlight/internal/benchmark_engine as engine
import penlight/internal/benchmark_host as host
import penlight/internal/highlight as h
import penlight/internal/model
import penlight/internal/runtime as rt
import penlight/internal/value as v

pub fn stats(c: CaseResult) -> types.Statistics {
  let assert Ok(stats) =
    engine.statistics(engine.normalized(c.measurements.samples, c.operations))
  stats
}

fn num(n) {
  v.Float(n)
}

fn text(s) {
  v.Text(s)
}

fn obj(pairs) {
  v.Object(pairs)
}

fn samples(xs: List(Sample)) {
  v.Array(
    list.map(xs, fn(s) {
      obj([
        #("iterations", v.Int(s.iterations)),
        #("elapsed_ms", num(s.elapsed_ms)),
      ])
    }),
  )
}

fn settings_value(s: Settings) {
  obj([
    #("samples", v.Int(s.samples)),
    #("warmup_ms", num(s.warmup_ms)),
    #("sample_ms", num(s.sample_ms)),
    #("max_iterations", v.Int(s.max_iterations)),
    #("max_case_ms", num(s.max_case_ms)),
  ])
}

fn statistics_value(s: types.Statistics) {
  obj([
    #("mean_ns", num(s.mean)),
    #("median_ns", num(s.median)),
    #("min_ns", num(s.minimum)),
    #("max_ns", num(s.maximum)),
    #("stddev_ns", num(s.stddev)),
    #("cv_percent", num(s.cv_percent)),
    #("p95_sample_mean_ns", num(s.p95)),
    #("mad_ns", num(s.mad)),
  ])
}

/// Milliseconds, counts and all calibration/warmup/measurement batches are retained.
pub fn encode(report: Report) -> String {
  obj([
    #("schema", v.Int(1)),
    #("mode", text("benchmark")),
    #("method", text("fixed-batch-v1")),
    #("created_at", text(report.created_at)),
    #("label", text(report.label)),
    #("revision", text(report.revision)),
    #(
      "environment",
      obj(
        list.map(sorted_environment(report.environment), fn(p) {
          #(p.0, text(p.1))
        }),
      ),
    ),
    #("settings", settings_value(report.settings)),
    #(
      "cases",
      v.Array(
        list.map(report.cases, fn(c) {
          let s = stats(c)
          obj([
            #("name", text(c.name)),
            #("workload", text(c.workload)),
            #("operations", v.Int(c.operations)),
            #(
              "units",
              v.Array(
                list.map(c.units, fn(u) {
                  obj([
                    #("name", text(u.name)),
                    #("per_invocation", num(u.per_invocation)),
                    #(
                      "per_second",
                      num(
                        u.per_invocation
                        *. 1_000_000_000.0
                        /. s.median
                        /. int.to_float(c.operations),
                      ),
                    ),
                  ])
                }),
              ),
            ),
            #("iterations", v.Int(c.measurements.iterations)),
            #("pilot", samples(c.measurements.pilot)),
            #("calibration", samples(c.measurements.calibration)),
            #("warmup", samples(c.measurements.warmup)),
            #("samples", samples(c.measurements.samples)),
            #("statistics", statistics_value(s)),
            #("operations_per_second", num(1_000_000_000.0 /. s.median)),
          ])
        }),
      ),
    ),
  ])
  |> v.encode
}

fn required_string(data, key) {
  case v.get(data, key) {
    v.Text(s) -> Ok(s)
    _ -> Error("Expected string: " <> key)
  }
}

fn required_number(data, key) {
  let value = v.get(data, key)
  case v.is_number(value) && engine.finite(v.number(value)) {
    True -> Ok(v.number(value))
    False -> Error("Expected finite number: " <> key)
  }
}

fn required_int(data, key) {
  use n <- result.try(required_number(data, key))
  case
    n >=. 0.0 && n <=. 1_000_000_000.0 && int.to_float(float.truncate(n)) == n
  {
    True -> Ok(float.truncate(n))
    False -> Error("Expected bounded integer: " <> key)
  }
}

fn required_array(data, key) {
  case v.get(data, key) {
    v.Array(xs) -> Ok(xs)
    _ -> Error("Expected array: " <> key)
  }
}

fn guard(condition, message) {
  case condition {
    True -> Ok(Nil)
    False -> Error(message)
  }
}

fn decode_settings(raw) {
  use samples <- result.try(required_int(raw, "samples"))
  use warmup <- result.try(required_number(raw, "warmup_ms"))
  use duration <- result.try(required_number(raw, "sample_ms"))
  use iterations <- result.try(required_int(raw, "max_iterations"))
  use budget <- result.try(required_number(raw, "max_case_ms"))
  let s = Settings(samples, warmup, duration, iterations, budget)
  use _ <- result.try(engine.validate(s))
  Ok(s)
}

fn decode_samples(raw, key, allow_zero, max_iterations) {
  use xs <- result.try(required_array(raw, key))
  use _ <- result.try(guard(
    list.length(xs) <= 10_000,
    "Too many stored batches",
  ))
  list.try_map(xs, fn(raw) {
    use iterations <- result.try(required_int(raw, "iterations"))
    use elapsed <- result.try(required_number(raw, "elapsed_ms"))
    use _ <- result.try(guard(
      iterations > 0
        && iterations <= max_iterations
        && elapsed <=. 3_600_000.0
        && case allow_zero {
        True -> elapsed >=. 0.0
        False -> elapsed >=. 1.0e-9
      },
      "Invalid stored batch",
    ))
    Ok(Sample(iterations, elapsed))
  })
}

fn decode_case(raw, s: Settings) {
  use name <- result.try(required_string(raw, "name"))
  use workload <- result.try(required_string(raw, "workload"))
  use operations <- result.try(required_int(raw, "operations"))
  use iterations <- result.try(required_int(raw, "iterations"))
  use raw_units <- result.try(required_array(raw, "units"))
  use units <- result.try(
    list.try_map(raw_units, fn(u) {
      use name <- result.try(required_string(u, "name"))
      use count <- result.try(required_number(u, "per_invocation"))
      use _ <- result.try(guard(
        string.trim(name) != "" && count >. 0.0 && count <=. 1.0e18,
        "Invalid throughput unit",
      ))
      Ok(Unit(name, count))
    }),
  )
  use pilot <- result.try(decode_samples(raw, "pilot", True, s.max_iterations))
  use calibration <- result.try(decode_samples(
    raw,
    "calibration",
    True,
    s.max_iterations,
  ))
  use warmup <- result.try(decode_samples(
    raw,
    "warmup",
    False,
    s.max_iterations,
  ))
  use measured <- result.try(decode_samples(
    raw,
    "samples",
    False,
    s.max_iterations,
  ))
  use _ <- result.try(guard(
    string.trim(name) != ""
      && operations > 0
      && iterations > 0
      && iterations <= s.max_iterations
      && pilot != []
      && calibration != []
      && list.length(measured) == s.samples
      && list.all(measured, fn(x) { x.iterations == iterations })
      && list.length(list.unique(list.map(units, fn(u) { u.name })))
      == list.length(units),
    "Invalid benchmark case or inconsistent sample count",
  ))
  let total = fn(xs: List(Sample)) {
    list.fold(xs, 0.0, fn(n, x) { n +. x.elapsed_ms })
  }
  let last = list.last(calibration) |> result.unwrap(Sample(0, 0.0))
  use _ <- result.try(guard(
    last.iterations == iterations
      && last.elapsed_ms >. 0.0
      && total(warmup) +. 0.000001 >=. s.warmup_ms
      && total(pilot) +. total(warmup) +. total(calibration) +. total(measured)
      <=. s.max_case_ms +. 0.001,
    "Inconsistent calibration, warmup or time budget",
  ))
  use _ <- result.try(
    engine.statistics(engine.normalized(measured, operations)),
  )
  Ok(CaseResult(
    name,
    workload,
    operations,
    units,
    Measurements(iterations, pilot, warmup, calibration, measured),
  ))
}

/// Read only schema-1 fixed-batch archives. No executable functions are stored.
pub fn decode(contents: String) -> Result(Report, String) {
  use raw <- result.try(v.parse(contents))
  use _ <- result.try(guard(
    v.get(raw, "schema") == v.Int(1)
      && v.str(raw, "mode") == "benchmark"
      && v.str(raw, "method") == "fixed-batch-v1",
    "Unsupported benchmark archive schema or method",
  ))
  use created <- result.try(required_string(raw, "created_at"))
  use label <- result.try(required_string(raw, "label"))
  use revision <- result.try(required_string(raw, "revision"))
  use settings <- result.try(decode_settings(v.get(raw, "settings")))
  use environment <- result.try(case v.get(raw, "environment") {
    v.Object(pairs) ->
      list.try_map(pairs, fn(p) {
        case p.1 {
          v.Text(s) -> Ok(#(p.0, s))
          _ -> Error("Invalid environment metadata")
        }
      })
    _ -> Error("Missing environment metadata")
  })
  use _ <- result.try(guard(
    list.all(
      [
        "target",
        "runtime",
        "engine",
        "os",
        "os_release",
        "arch",
        "cpu",
        "clock",
        "process_model",
      ],
      fn(k) {
        case list.key_find(environment, k) {
          Ok(s) -> s != ""
          Error(_) -> False
        }
      },
    ),
    "Missing environment compatibility fields",
  ))
  use cases <- result.try(required_array(raw, "cases"))
  use cases <- result.try(
    list.try_map(cases, fn(c) { decode_case(c, settings) }),
  )
  use _ <- result.try(guard(
    cases != []
      && list.length(list.unique(list.map(cases, fn(c) { c.name })))
      == list.length(cases),
    "Empty or duplicate benchmark names",
  ))
  Ok(Report(created, label, revision, environment, settings, cases))
}

pub fn load(path: String) -> Result(Report, String) {
  rt.read(path) |> result.try(decode)
}

/// Exclusive create: previous measurements are never silently overwritten.
pub fn save(path: String, report: Report) -> Result(Nil, String) {
  host.save_new(path, encode(report))
}

fn find(cases: List(CaseResult), name) {
  list.find(cases, fn(c) { c.name == name })
}

fn sorted_environment(env: List(#(String, String))) {
  list.sort(env, fn(a, b) { string.compare(a.0, b.0) })
}

fn sorted_units(units: List(types.Unit)) {
  list.sort(units, fn(a, b) { string.compare(a.name, b.name) })
}

/// Positive delta means slower. Differences are descriptive, not significance tests.
/// Changed runtime, machine metadata, settings or workload make a pair incomparable.
pub fn compare(baseline: Report, current: Report) -> List(types.Comparison) {
  let environment =
    sorted_environment(baseline.environment)
    != sorted_environment(current.environment)
  let settings = baseline.settings != current.settings
  list.append(baseline.cases, current.cases)
  |> list.map(fn(c) { c.name })
  |> list.unique
  |> list.sort(string.compare)
  |> list.map(fn(name) {
    case find(baseline.cases, name), find(current.cases, name) {
      Error(_), _ -> Comparison(name, "new", [], 0.0, 0.0, 0.0, 0.0, False)
      _, Error(_) -> Comparison(name, "removed", [], 0.0, 0.0, 0.0, 0.0, False)
      Ok(old), Ok(now) -> {
        let reasons =
          [
            #(environment, "environment differs"),
            #(settings, "measurement settings differ"),
            #(old.workload != now.workload, "workload differs"),
            #(
              old.workload == "" || now.workload == "",
              "workload identifier missing",
            ),
            #(old.operations != now.operations, "operation count differs"),
            #(
              sorted_units(old.units) != sorted_units(now.units),
              "throughput units differ",
            ),
          ]
          |> list.filter(fn(p) { p.0 })
          |> list.map(fn(p) { p.1 })
        let a = stats(old)
        let b = stats(now)
        case reasons {
          [] ->
            Comparison(
              name,
              "comparable",
              [],
              a.median,
              b.median,
              b.median /. a.median,
              { b.median /. a.median -. 1.0 } *. 100.0,
              a.cv_percent >. 10.0 || b.cv_percent >. 10.0,
            )
          _ ->
            Comparison(
              name,
              "incompatible",
              reasons,
              a.median,
              b.median,
              0.0,
              0.0,
              False,
            )
        }
      }
    }
  })
}

fn decimal(n) {
  model.decimal(n)
}

fn time(ns) {
  case ns {
    n if n >=. 1_000_000_000.0 -> decimal(n /. 1_000_000_000.0) <> " s"
    n if n >=. 1_000_000.0 -> decimal(n /. 1_000_000.0) <> " ms"
    n if n >=. 1000.0 -> decimal(n /. 1000.0) <> " µs"
    n -> decimal(n) <> " ns"
  }
}

fn warnings(c: CaseResult, s: Settings) {
  let stat = stats(c)
  [
    #(
      stat.cv_percent >. 10.0,
      "High sample variability (CV > 10%); repeat on an idle machine.",
    ),
    #(
      list.any(c.measurements.samples, fn(x) {
        x.elapsed_ms <. s.sample_ms *. 0.5
      }),
      "Some batches are shorter than half the target duration; increase max_iterations or sample duration.",
    ),
    #(
      c.workload == "",
      "No workload identifier: historical comparison will be incompatible.",
    ),
  ]
  |> list.filter(fn(p) { p.0 })
  |> list.map(fn(p) { p.1 })
}

pub fn terminal(report: Report) -> String {
  "PENLIGHT BENCHMARK · "
  <> report.label
  <> "\n"
  <> string.join(
    list.map(sorted_environment(report.environment), fn(p) { p.0 <> "=" <> p.1 }),
    " · ",
  )
  <> "\nWarmup "
  <> decimal(report.settings.warmup_ms)
  <> " ms; target batch "
  <> decimal(report.settings.sample_ms)
  <> " ms; timed-work budget "
  <> decimal(report.settings.max_case_ms)
  <> " ms/scenario"
  <> "\nMedian time/op · ops/s · CV · p95 sample mean\n"
  <> string.join(
    list.map(report.cases, fn(c) {
      let s = stats(c)
      c.name
      <> "  "
      <> time(s.median)
      <> "  "
      <> decimal(1_000_000_000.0 /. s.median)
      <> " ops/s  CV "
      <> decimal(s.cv_percent)
      <> "%  p95 "
      <> time(s.p95)
      <> "\n  "
      <> int.to_string(list.length(c.measurements.samples))
      <> " samples × "
      <> int.to_string(c.measurements.iterations)
      <> " invocations; "
      <> int.to_string(c.operations)
      <> " operations/invocation; mean "
      <> time(s.mean)
      <> ", SD "
      <> time(s.stddev)
      <> ", min "
      <> time(s.minimum)
      <> ", max "
      <> time(s.maximum)
      <> "\n"
      <> string.join(
        list.map(c.units, fn(u) {
          "  "
          <> u.name
          <> "/s: "
          <> decimal(
            u.per_invocation
            *. 1_000_000_000.0
            /. s.median
            /. int.to_float(c.operations),
          )
          <> case u.name {
            "bytes" ->
              " ("
              <> decimal(
                u.per_invocation
                *. 1000.0
                /. s.median
                /. int.to_float(c.operations),
              )
              <> " MB/s, decimal)"
            _ -> ""
          }
        }),
        "\n",
      )
      <> "\n"
      <> string.join(warnings(c, report.settings), "\n")
    }),
    "\n",
  )
  <> "\nSamples are batch means, not individual latency percentiles. Loop and result-sink overhead are included.\n"
}

pub fn comparison_terminal(comparisons: List(types.Comparison)) -> String {
  "Historical comparison (current / baseline; positive delta = slower)\n"
  <> string.join(
    list.map(comparisons, fn(c) {
      c.name
      <> ": "
      <> case c.status {
        "comparable" ->
          time(c.baseline_ns)
          <> " → "
          <> time(c.current_ns)
          <> " · "
          <> decimal(c.delta_percent)
          <> "% · "
          <> float.to_string(c.ratio)
          <> "x"
          <> case c.noisy {
            True -> " · high variability"
            False -> ""
          }
        _ -> c.status <> " " <> string.join(c.reasons, ", ")
      }
    }),
    "\n",
  )
  <> "\nDescriptive differences only; no automatic regression verdict or significance claim.\n"
}

/// Standalone HTML, including raw batch observations and historical comparisons.
pub fn html(report: Report, comparisons: List(types.Comparison)) -> String {
  let esc = h.escape
  "<!doctype html><html lang='en'><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'><title>Penlight benchmarks</title><style>body{font:16px system-ui;max-width:1100px;margin:40px auto;padding:0 20px;color:#222}table{border-collapse:collapse;width:100%}th,td{text-align:left;padding:10px;border-bottom:1px solid #ddd}pre{white-space:pre-wrap;overflow-wrap:anywhere;background:#f6f5f9;padding:16px}details{margin:16px 0}small{color:#555}</style><h1>Penlight benchmarks</h1><p>"
  <> esc(report.created_at <> " · " <> report.label <> " · " <> report.revision)
  <> "</p><pre>"
  <> esc(terminal(report))
  <> "</pre>"
  <> case comparisons {
    [] -> ""
    _ ->
      "<h2>Historical comparison</h2><pre>"
      <> esc(comparison_terminal(comparisons))
      <> "</pre>"
  }
  <> "<h2>Raw observations</h2>"
  <> string.join(
    list.map(report.cases, fn(c) {
      "<details><summary>"
      <> esc(c.name)
      <> " · "
      <> esc(c.workload)
      <> "</summary><table><thead><tr><th>Phase</th><th>Invocations</th><th>Elapsed ms</th></tr></thead><tbody>"
      <> string.join(
        list.map(
          [
            #("pilot", c.measurements.pilot),
            #("warmup", c.measurements.warmup),
            #("calibration", c.measurements.calibration),
            #("sample", c.measurements.samples),
          ],
          fn(phase) {
            string.join(
              list.map(phase.1, fn(s) {
                "<tr><td>"
                <> phase.0
                <> "</td><td>"
                <> int.to_string(s.iterations)
                <> "</td><td>"
                <> float.to_string(s.elapsed_ms)
                <> "</td></tr>"
              }),
              "",
            )
          },
        ),
        "",
      )
      <> "</tbody></table></details>"
    }),
    "",
  )
  <> "<p>All observations retained. p95 describes sample means, not individual request latency. Compare repeated runs under matching conditions.</p></html>"
}
