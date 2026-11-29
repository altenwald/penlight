//// Calibration, warmup, sampling and statistics. No platform dependencies.

import gleam/float
import gleam/int
import gleam/list
import gleam/result
import penlight/benchmark/types.{
  type Sample, type Settings, Measurements, Sample, Statistics,
}

pub fn defaults() -> Settings {
  types.Settings(30, 1000.0, 50.0, 10_000_000, 30_000.0)
}

pub fn finite(n: Float) -> Bool {
  n -. n == 0.0
}

pub fn validate(s: Settings) -> Result(Nil, String) {
  case
    s.samples >= 2
    && s.samples <= 10_000
    && finite(s.warmup_ms)
    && s.warmup_ms >=. 0.0
    && s.warmup_ms <=. 60_000.0
    && finite(s.sample_ms)
    && s.sample_ms >. 0.0
    && s.sample_ms <=. 60_000.0
    && s.max_iterations >= 1
    && s.max_iterations <= 1_000_000_000
    && finite(s.max_case_ms)
    && s.max_case_ms >. 0.0
    && s.max_case_ms <=. 3_600_000.0
  {
    True -> Ok(Nil)
    False ->
      Error(
        "Invalid benchmark settings: samples 2..10000, warmup 0..60000 ms, sample duration (0,60000] ms, iterations 1..1000000000, budget (0,3600000] ms",
      )
  }
}

fn batch(iterations, remaining, measure) {
  use elapsed <- result.try(measure(iterations))
  case finite(elapsed) && elapsed >=. 0.0 && elapsed <=. remaining {
    True -> Ok(Sample(iterations, elapsed))
    False ->
      Error(
        "Invalid clock reading or per-case time budget exceeded (checked between batches)",
      )
  }
}

pub fn collect(
  s: Settings,
  measure: fn(Int) -> Result(Float, String),
) -> Result(types.Measurements, String) {
  use _ <- result.try(validate(s))
  use #(iterations, pilot, remaining) <- result.try(calibrate(
    s,
    1,
    s.max_case_ms,
    [],
    measure,
  ))
  use #(warmup, remaining) <- result.try(warm(
    iterations,
    s.warmup_ms,
    remaining,
    [],
    measure,
    10_000,
  ))
  use #(iterations, calibration, remaining) <- result.try(calibrate(
    s,
    iterations,
    remaining,
    [],
    measure,
  ))
  use samples <- result.try(sample(
    s.samples,
    iterations,
    remaining,
    [],
    measure,
  ))
  Ok(Measurements(iterations, pilot, warmup, calibration, samples))
}

fn calibrate(s: Settings, iterations, remaining, acc, measure) {
  use reading <- result.try(batch(iterations, remaining, measure))
  let acc = [reading, ..acc]
  let remaining = remaining -. reading.elapsed_ms
  case reading.elapsed_ms >=. s.sample_ms || iterations == s.max_iterations {
    True ->
      case reading.elapsed_ms >. 0.0 {
        True -> Ok(#(iterations, list.reverse(acc), remaining))
        False ->
          Error(
            "Clock resolution is insufficient at max_iterations; increase the batch limit or benchmark more work",
          )
      }
    False ->
      calibrate(
        s,
        int.min(iterations * 2, s.max_iterations),
        remaining,
        acc,
        measure,
      )
  }
}

fn warm(iterations, needed, remaining, acc, measure, limit) {
  case needed <=. 0.0 {
    True -> Ok(#(list.reverse(acc), remaining))
    False -> {
      use _ <- result.try(case limit <= 0 {
        True -> Error("Warmup batch limit exceeded; increase sample duration")
        False -> Ok(Nil)
      })
      use reading <- result.try(batch(iterations, remaining, measure))
      case reading.elapsed_ms >. 0.0 {
        False -> Error("Zero-duration warmup batch; increase sample duration")
        True ->
          warm(
            iterations,
            needed -. reading.elapsed_ms,
            remaining -. reading.elapsed_ms,
            [reading, ..acc],
            measure,
            limit - 1,
          )
      }
    }
  }
}

fn sample(count, iterations, remaining, acc, measure) {
  case count {
    0 -> Ok(list.reverse(acc))
    _ -> {
      use reading <- result.try(batch(iterations, remaining, measure))
      case reading.elapsed_ms >. 0.0 {
        False ->
          Error("Zero-duration measurement batch; increase sample duration")
        True ->
          sample(
            count - 1,
            iterations,
            remaining -. reading.elapsed_ms,
            [reading, ..acc],
            measure,
          )
      }
    }
  }
}

fn median(sorted: List(Float)) -> Float {
  let n = list.length(sorted)
  let upper = sorted |> list.drop(n / 2) |> list.first |> result.unwrap(0.0)
  case n % 2 {
    1 -> upper
    _ -> {
      let lower =
        sorted |> list.drop(n / 2 - 1) |> list.first |> result.unwrap(0.0)
      { lower +. upper } /. 2.0
    }
  }
}

pub fn statistics(values: List(Float)) -> Result(types.Statistics, String) {
  case values == [] || !list.all(values, fn(n) { finite(n) && n >. 0.0 }) {
    True -> Error("Statistics require positive finite samples")
    False -> {
      let sorted = list.sort(values, float.compare)
      let count = list.length(values)
      let mean =
        list.fold(values, 0.0, fn(a, b) { a +. b }) /. int.to_float(count)
      let variance =
        list.fold(values, 0.0, fn(a, b) { a +. { b -. mean } *. { b -. mean } })
        /. int.to_float(int.max(1, count - 1))
      let deviation = float.square_root(variance) |> result.unwrap(0.0)
      let med = median(sorted)
      let mad =
        list.map(values, fn(n) { float.absolute_value(n -. med) })
        |> list.sort(float.compare)
        |> median
      let p95 =
        sorted
        |> list.drop({ 95 * count + 99 } / 100 - 1)
        |> list.first
        |> result.unwrap(0.0)
      Ok(Statistics(
        mean,
        med,
        list.first(sorted) |> result.unwrap(0.0),
        list.last(sorted) |> result.unwrap(0.0),
        deviation,
        deviation /. mean *. 100.0,
        p95,
        mad,
      ))
    }
  }
}

pub fn normalized(samples: List(Sample), operations: Int) -> List(Float) {
  list.map(samples, fn(s) {
    s.elapsed_ms
    *. 1_000_000.0
    /. int.to_float(s.iterations)
    /. int.to_float(operations)
  })
}
