import gleam/list
import gleam/string
import penlight/benchmark
import penlight/benchmark/report
import penlight/benchmark/types.{CaseResult, Measurements, Report, Sample, Unit}
import penlight/internal/benchmark_cli as cli
import penlight/internal/value as v

pub fn fixture() {
  let settings =
    types.Settings(..benchmark.defaults(), warmup_ms: 2.0, sample_ms: 4.0)
  Report(
    "2026-01-01T00:00:00Z",
    "reference",
    "abc",
    list.map(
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
      fn(k) { #(k, k) },
    ),
    settings,
    [
      CaseResult(
        "transform",
        "batch-v1",
        10,
        [Unit("records", 100.0)],
        Measurements(
          2,
          [Sample(1, 1.0)],
          [Sample(2, 2.0)],
          [Sample(2, 4.0)],
          list.repeat(Sample(2, 4.0), settings.samples),
        ),
      ),
    ],
  )
}

pub fn benchmark_archive_roundtrip_test() {
  let original = fixture()
  let assert Ok(decoded) = report.decode(report.encode(original))
  assert decoded.cases == original.cases
    && decoded.settings == original.settings
  let assert [case_result] = decoded.cases
  assert report.stats(case_result).median == 200_000.0
  let assert Ok(raw) = v.parse(report.encode(original))
  let assert [encoded_case] = v.array(raw, "cases")
  let assert [unit] = v.array(encoded_case, "units")
  assert v.num(unit, "per_second") == 50_000.0
  let assert Error(_) = report.decode(v.encode(v.set(raw, "schema", v.Int(99))))
  let assert Error(_) =
    report.decode(v.encode(v.set(raw, "cases", v.Array([]))))
  let assert Error(_) =
    report.decode(v.encode(v.set(raw, "environment", v.Object([]))))
  let assert Error(_) = report.decode("invalid")
}

pub fn benchmark_historical_comparison_test() {
  let old = fixture()
  let assert [c] = old.cases
  let faster =
    CaseResult(
      ..c,
      measurements: Measurements(
        ..c.measurements,
        samples: list.repeat(Sample(2, 2.0), old.settings.samples),
      ),
    )
  let current = Report(..old, label: "new", revision: "def", cases: [faster])
  let assert [compared] = report.compare(old, current)
  assert compared.status == "comparable"
    && compared.ratio == 0.5
    && compared.delta_percent == -50.0
  let mismatch =
    Report(..current, environment: [
      #("identity", "other"),
      ..current.environment
    ])
  let assert [compared] = report.compare(old, mismatch)
  assert compared.status == "incompatible"
    && compared.reasons == ["environment differs"]
  let renamed = Report(..current, cases: [CaseResult(..faster, name: "new")])
  assert report.compare(old, renamed) |> list.map(fn(c) { c.status })
    == ["new", "removed"]
  let changed =
    Report(..current, cases: [CaseResult(..faster, workload: "batch-v2")])
  let assert [compared] = report.compare(old, changed)
  assert compared.status == "incompatible"
    && compared.reasons == ["workload differs"]
}

pub fn benchmark_reports_test() {
  let original = fixture()
  let assert [c] = original.cases
  let original =
    Report(..original, label: "<script>", cases: [
      CaseResult(..c, name: "<transform>"),
    ])
  let html = report.html(original, report.compare(original, original))
  assert string.contains(html, "&lt;script&gt;")
    && !string.contains(html, "<script>")
  assert string.contains(html, "Raw observations")
    && string.contains(html, "Historical comparison")
  let output = report.terminal(original)
  assert string.contains(output, "records/s: 50000.0")
  assert string.contains(output, "5000.0 ops/s")
  let assert Ok(raw) = v.parse(report.encode(original))
  let assert [case_value] = v.array(raw, "cases")
  let corrupted =
    v.set(
      case_value,
      "samples",
      v.Array([v.Object([#("iterations", v.Int(0)), #("elapsed_ms", v.Int(1))])]),
    )
  let assert Error(_) =
    report.decode(v.encode(v.set(raw, "cases", v.Array([corrupted]))))
}

pub fn benchmark_cli_test() {
  let assert Ok(options) =
    cli.parse([
      "--samples",
      "5",
      "--warmup-ms",
      "0",
      "--sample-ms",
      "2",
      "--output",
      "new.json",
      "--baseline",
      "old.json",
      "--environment",
      "machine-a",
      "--label",
      "feature",
      "--revision",
      "abc",
    ])
  assert options.settings.samples == 5 && options.settings.warmup_ms == 0.0
  assert options.output == "new.json" && options.baseline == "old.json"
  list.each(
    [
      ["--unknown"],
      ["--samples", "1"],
      ["--samples", "2.5"],
      ["--output"],
      ["--check", "--output", "x"],
      ["--html", "--check"],
    ],
    fn(args) {
      let assert Error(_) = cli.parse(args)
    },
  )
}

pub fn benchmark_rejects_inconsistent_phases_test() {
  let assert Ok(raw) = v.parse(report.encode(fixture()))
  let assert [c] = v.array(raw, "cases")
  list.each(
    [
      v.set(c, "pilot", v.Array([])),
      v.set(c, "warmup", v.Array([])),
      v.set(
        c,
        "calibration",
        v.Array([
          v.Object([#("iterations", v.Int(999)), #("elapsed_ms", v.Int(4))]),
        ]),
      ),
    ],
    fn(bad) {
      let assert Error(_) =
        report.decode(v.encode(v.set(raw, "cases", v.Array([bad]))))
    },
  )
}
