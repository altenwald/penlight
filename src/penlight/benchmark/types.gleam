//// Portable benchmark data. Durations are milliseconds unless named otherwise.

pub type Settings {
  Settings(
    samples: Int,
    warmup_ms: Float,
    sample_ms: Float,
    max_iterations: Int,
    max_case_ms: Float,
  )
}

/// One timed batch. An iteration invokes the callback exactly once.
pub type Sample {
  Sample(iterations: Int, elapsed_ms: Float)
}

pub type Measurements {
  Measurements(
    iterations: Int,
    pilot: List(Sample),
    warmup: List(Sample),
    calibration: List(Sample),
    samples: List(Sample),
  )
}

/// Descriptive statistics of sample means (not individual-operation latencies).
pub type Statistics {
  Statistics(
    mean: Float,
    median: Float,
    minimum: Float,
    maximum: Float,
    stddev: Float,
    cv_percent: Float,
    p95: Float,
    mad: Float,
  )
}

/// Amount of a named unit processed by one callback invocation.
pub type Unit {
  Unit(name: String, per_invocation: Float)
}

pub type CaseResult {
  CaseResult(
    name: String,
    workload: String,
    operations: Int,
    units: List(Unit),
    measurements: Measurements,
  )
}

pub type Report {
  Report(
    created_at: String,
    label: String,
    revision: String,
    environment: List(#(String, String)),
    settings: Settings,
    cases: List(CaseResult),
  )
}

pub type Comparison {
  Comparison(
    name: String,
    status: String,
    reasons: List(String),
    baseline_ns: Float,
    current_ns: Float,
    ratio: Float,
    delta_percent: Float,
    noisy: Bool,
  )
}
