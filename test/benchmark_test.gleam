import gleam/int
import gleam/list
import gleam/string
import penlight/benchmark
import penlight/benchmark/types.{Sample, Settings}
import penlight/internal/benchmark_engine as engine
import penlight/testing

pub fn benchmark_statistics_test() {
  let assert Ok(stats) = engine.statistics([1.0, 2.0, 3.0, 4.0, 5.0])
  assert stats.mean == 3.0 && stats.median == 3.0
  assert stats.minimum == 1.0 && stats.maximum == 5.0 && stats.p95 == 5.0
  assert stats.mad == 1.0
  assert testing.close_to(stats.stddev, 1.5811388300841898, 0.000001)
  let assert Error(_) = engine.statistics([])
  let assert Error(_) = engine.statistics([0.0])
}

pub fn benchmark_calibration_and_sampling_test() {
  let settings =
    Settings(
      ..benchmark.defaults(),
      samples: 5,
      warmup_ms: 10.0,
      sample_ms: 4.0,
      max_case_ms: 1000.0,
    )
  let assert Ok(data) =
    engine.collect(settings, fn(iterations) {
      Ok(0.5 *. int.to_float(iterations))
    })
  assert data.iterations == 8
  assert list.length(data.samples) == 5
  assert list.all(data.samples, fn(s) { s == Sample(8, 4.0) })
  assert list.length(data.pilot) == 4
  assert list.length(data.calibration) == 1
  assert list.length(data.warmup) == 3
}

pub fn benchmark_bounds_and_errors_test() {
  let defaults = benchmark.defaults()
  let assert Error(_) = engine.validate(Settings(..defaults, samples: 1))
  let assert Error(_) = engine.validate(Settings(..defaults, warmup_ms: -1.0))
  let assert Error(_) =
    engine.collect(Settings(..defaults, max_iterations: 4), fn(_) { Ok(0.0) })
  let assert Error(_) =
    engine.collect(defaults, fn(_) { Error("callback failed") })
  let assert Error(_) =
    engine.collect(Settings(..defaults, max_case_ms: 1.0), fn(_) { Ok(2.0) })
}

pub fn benchmark_zero_warmup_and_cap_test() {
  let s =
    Settings(
      samples: 2,
      warmup_ms: 0.0,
      sample_ms: 100.0,
      max_iterations: 2,
      max_case_ms: 1000.0,
    )
  let assert Ok(data) = engine.collect(s, fn(n) { Ok(int.to_float(n)) })
  assert data.iterations == 2 && data.warmup == []
  assert data.calibration == [Sample(2, 2.0)]
  assert list.length(data.samples) == 2
  let assert Error(_) = engine.collect(s, fn(_) { Ok(-1.0) })
}

pub fn benchmark_invalid_scenarios_test() {
  let s = benchmark.defaults()
  let assert Error(_) = benchmark.measure([], s)
  let assert Error(_) =
    benchmark.measure(
      [benchmark.new("same", fn() { 1 }), benchmark.new("same", fn() { 2 })],
      s,
    )
  let assert Error(_) = benchmark.measure([benchmark.new("", fn() { 1 })], s)
  let assert Error(_) =
    benchmark.measure(
      [benchmark.new("x", fn() { 1 }) |> benchmark.operations(0)],
      s,
    )
  let assert Error(_) =
    benchmark.measure(
      [
        benchmark.new("x", fn() { 1 })
        |> benchmark.units([types.Unit("bytes", -1.0)]),
      ],
      s,
    )
}

pub fn benchmark_inputs_and_check_test() {
  let cases =
    benchmark.inputs(
      [benchmark.Input("small-v1", [1]), benchmark.Input("big-v1", [1, 2, 3])],
      [
        benchmark.Function("length", list.length),
        benchmark.Function("reverse-length", fn(xs) {
          list.length(list.reverse(xs))
        }),
      ],
    )
  assert list.length(cases) == 4
  assert benchmark.check(cases) == Ok(Nil)
  let assert Error(message) =
    benchmark.check([benchmark.new("bad", fn() { panic as "failure" })])
  assert string.contains(message, "failure")
  let assert Error(message) =
    benchmark.check([
      benchmark.with_setup("bad cleanup", fn() { 1 }, fn(n) { n }, fn(_) {
        panic as "cleanup failure"
      }),
    ])
  assert string.contains(message, "cleanup failure")
}
