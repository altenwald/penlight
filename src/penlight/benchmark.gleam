//// Benchmarks on Erlang and Node. Measurement policy is entirely shared Gleam.

import gleam/list
import gleam/result
import gleam/string
import penlight/benchmark/types.{type Settings, type Unit, CaseResult, Report}
import penlight/internal/benchmark_cli as cli
import penlight/internal/benchmark_engine as engine
import penlight/internal/benchmark_host as host
import penlight/internal/runtime as rt
import penlight/testing

pub opaque type Case {
  Case(
    name: String,
    workload: String,
    operations: Int,
    units: List(Unit),
    prepare: fn() -> Prepared,
  )
}

type Prepared {
  Prepared(action: fn() -> Nil, cleanup: fn() -> Nil)
}

/// One invocation is one operation unless `operations` specifies a batch size.
/// Return the result to make it observable to the runtime. Callbacks must be synchronous.
pub fn new(name: String, action: fn() -> a) -> Case {
  with_setup(name, fn() { Nil }, fn(_) { action() }, fn(_) { Nil })
}

/// Setup runs once per case outside timing. Cleanup runs after sampling or failure.
/// For mutable inputs, reset them inside the callback or prepare immutable state.
pub fn with_setup(
  name: String,
  setup: fn() -> s,
  action: fn(s) -> a,
  cleanup: fn(s) -> Nil,
) -> Case {
  Case(name, "", 1, [], fn() {
    let state = setup()
    Prepared(fn() { host.consume(action(state)) }, fn() { cleanup(state) })
  })
}

/// Number of logical operations performed by each callback (e.g. items in a batch).
pub fn operations(c: Case, count: Int) -> Case {
  Case(..c, operations: count)
}

/// Stable workload identifier, changed when inputs or semantics change.
pub fn workload(c: Case, id: String) -> Case {
  Case(..c, workload: id)
}

/// Optional, caller-defined work units per invocation, e.g. Unit("records", 100.0).
/// No application-specific units are measured or inferred by the engine.
pub fn units(c: Case, units: List(Unit)) -> Case {
  Case(..c, units: units)
}

pub fn defaults() -> Settings {
  engine.defaults()
}

fn repeat(n, action) {
  case n {
    0 -> Nil
    _ -> {
      action()
      repeat(n - 1, action)
    }
  }
}

fn validate_case(c: Case) {
  case
    string.trim(c.name) == ""
    || c.operations < 1
    || c.operations > 1_000_000_000
    || !list.all(c.units, fn(u) {
      string.trim(u.name) != ""
      && u.per_invocation <=. 1.0e18
      && engine.finite(u.per_invocation)
      && u.per_invocation >. 0.0
    })
    || list.length(list.unique(list.map(c.units, fn(u) { u.name })))
    != list.length(c.units)
  {
    True -> Error("Invalid benchmark name, operation count or units")
    False -> Ok(Nil)
  }
}

fn measure_case(c: Case, settings: Settings) {
  use prepared <- result.try(
    testing.capture(c.prepare)
    |> result.map_error(fn(e) { c.name <> " setup: " <> e }),
  )
  let measured =
    engine.collect(settings, fn(n) {
      testing.capture(fn() {
        let start = rt.now()
        repeat(n, prepared.action)
        rt.now() -. start
      })
    })
  let cleaned = testing.capture(prepared.cleanup)
  host.consume(Nil)
  case measured, cleaned {
    Error(e), Error(cleanup) ->
      Error(c.name <> " measurement: " <> e <> "; cleanup: " <> cleanup)
    Error(e), _ -> Error(c.name <> " measurement: " <> e)
    _, Error(e) -> Error(c.name <> " cleanup: " <> e)
    Ok(measurements), Ok(_) ->
      Ok(CaseResult(c.name, c.workload, c.operations, c.units, measurements))
  }
}

/// Measure a suite without saving files. Coverage must be disabled.
/// Budgets are checked between batches; a non-returning callback cannot be interrupted.
pub fn measure(
  cases: List(Case),
  settings: Settings,
) -> Result(types.Report, String) {
  use _ <- result.try(engine.validate(settings))
  use _ <- result.try(validate_cases(cases))
  use _ <- result.try(case host.available() {
    True -> Ok(Nil)
    False ->
      Error(
        "Benchmarks cannot run with coverage enabled; launch a separate benchmark program",
      )
  })
  let environment = host.metadata()
  let created = host.timestamp()
  use results <- result.try(
    list.try_map(cases, fn(c) { measure_case(c, settings) }),
  )
  Ok(Report(created, "", "", environment, settings, results))
}

/// A labelled input for a scenario matrix, following the inputs × functions
/// convention used by Benchee and gleamy_bench. Keep labels stable and versioned.
pub type Input(a) {
  Input(name: String, value: a)
}

pub type Function(a, b) {
  Function(name: String, run: fn(a) -> b)
}

pub fn inputs(
  inputs: List(Input(a)),
  functions: List(Function(a, b)),
) -> List(Case) {
  list.flat_map(inputs, fn(input) {
    list.map(functions, fn(function) {
      new(function.name <> "/" <> input.name, fn() { function.run(input.value) })
      |> workload(input.name)
    })
  })
}

/// Run each case once, including setup and cleanup, without timing it.
pub fn check(cases: List(Case)) -> Result(Nil, String) {
  use _ <- result.try(validate_cases(cases))
  list.try_each(cases, fn(c) {
    use prepared <- result.try(testing.capture(c.prepare))
    let outcome = testing.capture(prepared.action)
    let cleanup = testing.capture(prepared.cleanup)
    host.consume(Nil)
    case outcome, cleanup {
      Error(e), Error(cleanup) ->
        Error(c.name <> ": " <> e <> "; cleanup: " <> cleanup)
      Error(e), _ -> Error(c.name <> ": " <> e)
      _, Error(e) -> Error(c.name <> " cleanup: " <> e)
      _, _ -> Ok(Nil)
    }
  })
}

/// Run a benchmark program using CLI options. No files are written by default.
pub fn run(cases: List(Case)) -> Nil {
  let selected = fn(filter) {
    list.filter(cases, fn(c) { string.contains(c.name, filter) })
  }
  cli.execute(
    fn(settings, filter) { measure(selected(filter), settings) },
    fn(filter) {
      let cases = selected(filter)
      case cases {
        [] -> Error("No benchmark scenarios matched")
        _ -> check(cases)
      }
    },
  )
}

/// Offline archive comparison entry point: `gleam run -m penlight/benchmark`.
pub fn main() -> Nil {
  cli.offline()
}

fn validate_cases(cases: List(Case)) {
  use _ <- result.try(list.try_each(cases, validate_case))
  use _ <- result.try(
    case
      cases == []
      || list.length(list.unique(list.map(cases, fn(c) { c.name })))
      != list.length(cases)
    {
      True -> Error("Benchmarks require non-empty, unique case names")
      False -> Ok(Nil)
    },
  )
  Ok(Nil)
}
