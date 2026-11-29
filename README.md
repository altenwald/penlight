<p align="center">
  <img src="https://raw.githubusercontent.com/altenwald/penlight/main/assets/logo.png" alt="Penlight Logo" width="160">
</p>

# Penlight

**Run tests. Illuminate coverage.**

A Gleam test and benchmark runner for Erlang/OTP and JavaScript on Node.js, with native Gleam assertions, optional line coverage, an interactive terminal explorer, HTML reports and historical benchmark comparisons.

## Installation

Install the published release from [Hex](https://hex.pm/packages/penlight):

```sh
gleam add --dev penlight
```

To try changes available on GitHub that have not yet been released on Hex,
replace the `penlight` entry in your existing `[dev_dependencies]` section with:

```toml
[dev_dependencies]
penlight = { git = "https://github.com/altenwald/penlight.git", ref = "main" }
```

Use a full commit SHA from GitHub instead of `main` to pin a specific revision.
Gleam downloads the repository automatically; no manual clone or adjacent
`../penlight` directory is needed. Run `gleam deps download` after changing the
dependency. See the [Gleam Git dependency reference](https://gleam.run/documentation/gleam-toml-reference/#git-dependencies).

In `test/<package_name>_test.gleam`, replace the existing runner's `main`
(for example, `gleeunit.main()`) with:

```gleam
import gleam/string
import penlight

pub fn main() { penlight.main() }

pub fn greeting_test() {
  assert string.contains("Hello, Gleam!", "Gleam")
}
```

Write public, zero-argument functions ending in `_test` under `test/`. Adding
the dependency alone does not replace the runner.

```sh
# Tests and diagnostics in the console, without coverage or report files:
gleam test
# Also works with a different test entry point:
gleam run -m penlight

# Measure coverage, still console-only:
gleam run -m penlight -- --coverage

# Add an HTML report containing tests and coverage:
gleam run -m penlight -- --coverage --html coverage/index.html

# An HTML test report without collecting coverage:
gleam run -m penlight -- --html tests.html
```

**Coverage, HTML and JSON are off by default.** Without coverage, Penlight does
not start OTP `cover` or the V8 profiler. JavaScript tests do not require source
maps unless coverage is enabled. The default run selects one target; `--compare`
runs both.

## Configuration and command-line overrides

An optional `penlight.json` in the current project directory sets defaults for
all entry points, including `gleam test`. It is JSON so both runtimes can read it
without an additional parser dependency. Paths are relative to the current
project directory, including when using a custom config path.

Precedence is **built-in defaults → configuration file → CLI options**. CLI
options override the file regardless of where `--config` occurs. For repeated
CLI options, the last value wins. The last `--config PATH` or `--no-config`
selects the file to read (or disables loading).

For example, enable coverage regularly but keep output in the console:

```json
{
  "coverage": true,
  "html": null,
  "timeout": 5000,
  "color": true
}
```

```sh
# Use the file's defaults:
gleam test
# Disable configured coverage and HTML for this run:
gleam run -m penlight -- --no-coverage --no-html
# Add HTML for this run only:
gleam run -m penlight -- --html coverage/index.html
# Use an explicit configuration file:
gleam run -m penlight -- --config ci/penlight.json
# Ignore configuration and enable coverage explicitly:
gleam run -m penlight -- --no-config --coverage
```

| JSON key | Default | CLI override |
|---|---|---|
| `coverage` | `false` | `--coverage`, `--no-coverage` |
| `html` | `null` | `--html PATH`, `--no-html` |
| `json` | `null` | `--json PATH`, `--no-json` |
| `filter` | `""` (all tests) | `--filter TEXT` |
| `timeout` | `5000` milliseconds | `--timeout MS` |
| `min_coverage` | `0` | `--min-coverage N` |
| `tui` | `false` | `--tui`, `--no-tui` |
| `compare` | `false` | `--compare`, `--no-compare` |
| `color` | Enabled unless `NO_COLOR` is set | `--color`, `--no-color` |

`html` and `json` accept a non-empty path string or `null`. Boolean options must
be JSON booleans. `timeout` must be a positive safe integer and `min_coverage`
must be between 0 and 100. Unknown keys, malformed files and invalid values
fail with exit status 2. A missing default `penlight.json` is fine; a missing
explicit `--config` file is an error. `--help` works even if configuration is
invalid, and `--no-config` bypasses it.

`--tui` and a positive `min_coverage` require coverage to be enabled; they do not
silently activate it. To override a file that configures these, use
`--no-coverage --no-tui --min-coverage 0`. Neither `--html` nor `--json` enables
coverage. `--no-html` and `--no-json` prevent writing reports; previously generated
files are left untouched and do not represent the new run.

## Runtime setup and coverage

Use Gleam 1.19+ (tested with 1.19.2). The verified Erlang runtime is OTP 29;
JavaScript uses Node.js 22+ (tested with 26.12.1). Only the runtime selected for
the run needs to be installed, unless using `--compare`.

### Erlang

```sh
gleam test --target erlang
gleam run --target erlang -m penlight -- --coverage
gleam run --target erlang -m penlight -- --coverage --tui
gleam run --target erlang -m penlight -- --coverage --html coverage/erlang.html
```

No Node.js installation or JavaScript source maps are needed.

### JavaScript / Node.js

Configure the consumer project's `gleam.toml` (merge existing sections):

```toml
target = "javascript"

[javascript]
runtime = "node"
# Required only when measuring coverage:
source_maps = true
```

```sh
gleam test --target javascript
gleam run --target javascript -m penlight -- --coverage
gleam run --target javascript -m penlight -- --coverage --tui
gleam run --target javascript -m penlight -- --coverage --filter greeting --min-coverage 80
gleam run --target javascript -m penlight -- --coverage --html coverage/node.html
```

Enable source maps in the **consumer project**; Penlight's settings do not enable
them for your code. Missing maps are an explicit error for coverage runs. Without
coverage, native assertion locations still come from the compiler; source maps,
when available, improve locations for foreign exceptions.

The Node backend requires no Erlang runtime, npm package or JavaScript test
framework. Each test runs in a fresh Node process and is terminated on timeout,
including synchronous infinite loops. Timeout includes process startup and
module loading. The runner awaits a Promise returned by an external test
function; `testing.capture` captures only synchronous exceptions.

When enabled, V8 ranges are mapped to executable Gleam source lines. Imports,
comments and generated function declarations do not count; unimported modules
and uncalled functions contribute uncovered lines. Mapping points on the same
line use their maximum count per test, then counts are summed across tests.
Interrupted processes cannot provide coverage; their partial counts are excluded.

## HTML and JSON reports

`--html PATH` writes a multipage report with test timings and native diagnostics.
Without coverage, it explicitly displays **Coverage disabled**, not 100%.
With `--coverage`, the overview also links to module pages with highlighted
Gleam source, execution counts and an uncovered-lines filter. Test results are
paginated at 100 tests per page.

Shared CSS, JavaScript, fonts and pages live beside the index in `PATH_files/`.
For `--html coverage/index.html`, keep `coverage/index.html_files/` beside the
index when sharing. Module pages load only the selected file; there are no CDN
requests or server requirements. Font licences are included. Both targets use
the same styling, inspired by Gleam HexDocs.

`--json PATH` exports structured results independently of HTML. Schema 2 includes
`coverageEnabled`; when disabled, `coverage` is `[]` and `minCoverage` is `null`.
An empty coverage list alone does not mean that measurement was disabled: an
instrumented project with no executable source lines can legitimately have one.

## Compare Erlang and Node

```sh
# Compare test outcomes in the console, without coverage or report files:
gleam run -m penlight -- --compare
# Include coverage, still console-only:
gleam run -m penlight -- --compare --coverage
# Save the combined HTML report and both individual reports:
gleam run -m penlight -- --compare --coverage --html coverage/index.html
# Optional explorer and JSON export:
gleam run -m penlight -- --compare --coverage --tui --json comparison.json
```

Both runtimes must be installed and tests must compile for both targets. Source
maps are required only when coverage is enabled. The same command works with
either default target.

Penlight passes the resolved settings to each backend without reloading config
or recursively comparing again. A failing backend does not prevent the other
from running. Comparison covers outcomes, missing tests, durations and failure
diagnostics; when coverage is enabled, it also compares module and line counts.

`0` means an instrumented but unexecuted line; `—` means not instrumented on that
backend. OTP and V8 have different executable-line denominators. Coverage and
timing differences alone do not fail a run. Test failures, missing tests or an
unmet coverage threshold return 1; compilation/runtime/report errors return 2.
A successful pair returns 0. If sources change between runs, that module's line
comparison is disabled.

With HTML enabled, `PATH_files/` contains `comparison.json`, `erlang/results.json`,
`javascript/results.json` and the individual HTML reports. Without HTML, backend
JSON files are temporary and cleaned up; only an explicitly requested `--json`
export is retained.

`--coverage --tui` browses modules in the terminal without needing HTML. Select a
module number, then use `n`/`p` for pages, `m` for uncovered lines (`d` for
coverage/instrumentation differences in comparison mode), `b` to return and `q`
to leave.

## Assertions

Write tests with Gleam's `assert` for boolean expressions and `let assert` for
pattern matching. No assertion module is required:

```gleam
import gleam/dict
import gleam/list
import gleam/string

pub fn assertions_test() {
  let items = [1, 2, 3]
  assert list.length(items) == 3
  assert list.contains(items, 2)
  assert string.starts_with("penlight", "pen")

  let values = dict.from_list([#("answer", 42)])
  let assert Ok(answer) = dict.get(values, "answer")
    as "The answer must be present"
  assert answer == 42 as "Unexpected answer"
}
```

Penlight renders the compiler's diagnostics in the terminal, HTML reports and
JSON exports:

- `assert left == right` (and other binary operators): **left** and **right**
  values, without assuming either side is the expected value.
- `assert predicate(arguments)`: the evaluated arguments, numbered from zero.
- `assert condition`: the boolean value when supplied by the compiler.
- `let assert Pattern = value`: the **unmatched** value.
- Custom messages supplied with `as`, the assertion's own file and line, and
  its full source expression, including multiline assertions.

Values are displayed using Gleam's inspection format. JSON diagnostics contain
`kind` (`assert` or `let_assert`), an optional `operator`, and a `values` array of
`{ "label": "left", "value": "42" }` entries. Values are strings so functions and
other runtime objects remain safe to export. Source snippets may be absent if
the source file cannot be read. Ordinary panics and foreign exceptions remain
test failures, with their messages and available locations.

### Complementary helpers

`penlight/testing` provides predicates and synchronous exception capture; it
does not replace native assertions:

```gleam
import gleam/string
import penlight/testing

pub fn helpers_test() {
  assert testing.close_to(0.1 +. 0.2, 0.3, 0.00001)
  assert testing.same_members([1, 2, 1], [2, 1, 1])

  let assert Error(message) = testing.capture(fn() { panic as "invalid input" })
  assert string.contains(message, "invalid input")
}
```

`close_to` uses an absolute tolerance; a negative tolerance returns `False`.
`same_members` ignores order but preserves duplicate counts and has quadratic
worst-case complexity. Both return `Bool`, allowing the compiler to retain the
arguments at the assertion site.

`capture` returns `Ok(value)` on normal return or `Error(message)` on a
synchronous exception. Gleam panic/assert messages are preserved; text from
foreign exceptions is runtime-specific. It does not catch asynchronous Promise
rejections, exceptions in other processes or timeouts. Keep only the operation
expected to fail inside the callback; perform assertions on its result outside.

### Migrating to Penlight 0.2.0 from 0.1.0

**Breaking changes:** coverage and reports are now opt-in; add `--coverage` and
`--html PATH` (or configure them) to retain the previous reporting behavior.

`penlight/should` has been removed. Remove its import and
replace its calls with native syntax and standard-library functions:

| Previous call | Replacement |
|---|---|
| `should.equal(actual, expected)` | `assert actual == expected` |
| `should.not_equal(actual, other)` | `assert actual != other` |
| `should.is_true(value)` / `should.is_false(value)` | `assert value` / `assert !value` |
| `should.ok(result)` / `should.error(result)` | `let assert Ok(value) = result` / `let assert Error(value) = result` |
| `should.some(option)` / `should.none(option)` | `let assert Some(value) = option` / `let assert None = option` |
| `should.greater_than(a, b)` / `at_least` / `less_than` / `at_most` | `assert a > b` / `>=` / `<` / `<=` |
| `should.in_range(n, low, high)` | `assert n >= low && n <= high` |
| `should.contains(text, part)` / `not_contains` | `assert string.contains(text, part)` / negate with `!` |
| `should.starts_with(text, prefix)` / `ends_with` | `assert string.starts_with(text, prefix)` / `string.ends_with` |
| `should.has_length(items, n)` | `assert list.length(items) == n` |
| `should.is_empty(items)` / `is_not_empty` | `assert items == []` / `assert items != []` |
| `should.includes(items, item)` / `excludes` | `assert list.contains(items, item)` / negate with `!` |
| `should.all(items, predicate)` / `any` | `assert list.all(items, predicate)` / `list.any` |
| `should.has_key(values, key)` | `assert dict.has_key(values, key)` |
| `should.has_entry(values, key, value)` | `assert dict.get(values, key) == Ok(value)` |
| `should.satisfies(value, predicate, message)` | `assert predicate(value) as message` |
| `should.check(condition, message, expected, actual)` | Assert the original comparison with `as message` to retain its operands |
| `should.fail(message)` | `panic as message` |
| `should.close_to(a, b, tolerance)` | `assert testing.close_to(a, b, tolerance)` |
| `should.same_members(a, b)` | `assert testing.same_members(a, b)` |
| `should.raises(action)` | `let assert Error(_) = testing.capture(action)` |
| `should.raises_containing(action, text)` | Capture with `let assert Error(message)`, then `assert string.contains(message, text)` |
| `should.matches(text, pattern)` | Use a regex library compatible with your target and assert its result |

Import the standard-library modules and `Option` constructors used by your tests.
The old regex helper is not retained: it silently selected different regex
engines on Erlang and Node.js. Choose your regex dependency explicitly.
JSON exports now use schema version `2`. Consumers must read the labelled `values` array instead of the previous
`expected` and `actual` fields. Existing public zero-argument `_test` functions
remain discoverable, including tests originally run by gleeunit.

## Benchmarks

`penlight/benchmark` measures synchronous callbacks on Erlang and Node.js. The
engine, statistics, reports and historical comparisons are shared Gleam. Run
benchmarks as their own program, with coverage disabled; test-runner durations
are not benchmark measurements.

```gleam
import gleam/int
import gleam/list
import penlight/benchmark as bench

pub fn main() {
  // Preparation is outside the timed callback.
  let input = [8, 3, 7, 1, 9, 2]
  bench.run([
    bench.new("sort", fn() { list.sort(input, int.compare) })
    |> bench.workload("six-integers-v1"),
  ])
}
```

Return the computed result: Penlight makes it observable through a small native
sink. Every callback invocation includes loop, call and sink overhead. No empty
loop estimate is subtracted. Very small operations should be interpreted with
that overhead in mind; compiler/JIT optimizations still apply.

For an input matrix, use `bench.inputs([bench.Input("small-v1", data), ...],
[bench.Function("sort", sort_function), ...])`. Every input × function pair becomes
a named scenario with its own calibration and samples. The input label becomes
the workload identifier; change it when the input data changes. See
[`examples/benchmark_demo`](examples/benchmark_demo).

For resources, `bench.with_setup(name, setup, action, cleanup)` prepares a value
once per scenario and passes it to each invocation. Setup and cleanup are outside
timing. Cleanup is attempted after measurement failures as well as success. If
setup itself throws, it is responsible for releasing partially acquired resources.
Mutable state persists between invocations: reset it in the callback if that is
part of the operation, or benchmark immutable inputs. There are no hidden
per-invocation setup hooks.

### Measurement and statistics

Each scenario runs a pilot calibration, warmup, post-warmup calibration, then
fixed-size measured batches. Calibration doubles the number of invocations until
the target batch duration or iteration limit is reached. The final calibration
accounts for code that becomes faster during warmup. Calibration and warmup
observations are retained separately and excluded from reported statistics.

Defaults are **30 samples**, **1000 ms warmup**, **50 ms target batch duration**,
**10 million maximum invocations per batch**, and a **30-second timed-work budget
per scenario**. The budget is checked between batches and excludes setup,
metadata collection and formatting; one slow batch can overrun it. A synchronous
callback that never returns cannot be interrupted by this engine. Use a process
supervisor or shell timeout for an external wall-clock limit.

Reports show median/mean time per operation, operations/s from the median, sample
standard deviation (`n - 1`), coefficient of variation, min/max, median absolute
deviation and p95 using the nearest-rank method. **p95 is a percentile of batch
means, not individual request latencies.** All samples are retained, including GC
and other outliers. CV above 10% and unusually short batches produce descriptive
warnings, not test failures. These statistics do not establish significance or
independence of samples.

The standard metrics are time per operation, operations/s and variability. One
callback invocation is one operation by default. If a callback processes a batch,
use `bench.operations(case, count)` to declare its number of logical operations.

Additional work units are optional and defined by the application. For example,
`bench.units(case, [Unit("records", 100.0)])` reports records/s for a callback that
processes 100 records (import `Unit` from `penlight/benchmark/types`). Other
benchmarks might declare messages, images, requests or bytes. Penlight does not
infer these amounts or impose domain-specific metrics; a benchmark without units
reports only the standard metrics.

Unit amounts are **per callback invocation**, not per logical operation. The
`bytes` unit also displays MB/s using 1 MB = 1,000,000 bytes. Change the workload
identifier when inputs, operation semantics or validation change.

### Run, save and compare

```sh
# Validate callbacks, setup and cleanup once; no measurements or files.
gleam run -m my_bench -- --check

# A baseline, saved under a deliberate name.
gleam run -m my_bench -- --output benchmarks/main.json \
  --html benchmarks/main.html --label main --revision "$(git rev-parse HEAD)" \
  --environment workstation-a-default-build

# A later run, compared to that baseline without overwriting it.
gleam run -m my_bench -- --baseline benchmarks/main.json \
  --output benchmarks/change.json --html benchmarks/change.html \
  --label change --revision "$(git rev-parse HEAD)" \
  --environment workstation-a-default-build

# Compare saved runs without executing benchmark callbacks again.
gleam run -m penlight/benchmark -- \
  --compare benchmarks/main.json benchmarks/change.json --html benchmarks/diff.html
```

Use `--target javascript` before `--` to run on Node. Other options include
`--filter TEXT`, `--samples N`, `--warmup-ms N`, `--sample-ms N`,
`--max-iterations N` and `--max-case-ms N`; `--help` lists them. Invalid options or
archive/file errors exit 2; scenario/measurement errors exit 1. Timing differences
do not change the exit code. By default there is only console output.

JSON and HTML output paths must be new files. Saved baselines are immutable by
this API: choose a fresh filename for each run, and retain both sides of a
comparison. Archives use independent **benchmark schema 1**, not test-result
schema 2. They store raw batch durations and invocation counts for every phase,
settings, units, workload identifiers, descriptive statistics, UTC timestamp,
labels/revisions and runtime/OS/architecture/CPU/compiler metadata. Inputs and
executable callbacks are not serialized. Loaders validate the schema and samples
and recompute statistics from raw observations.

The comparison reports current/baseline median ratios and percentage changes;
positive percentages mean slower. Changed settings, environment, workload,
operation counts or units are marked **incompatible**, without a performance
verdict. Missing scenarios are shown as new/removed. A workload identifier is
required for historical comparison. Cross-target archives can be inspected together,
but Erlang and Node results are not labelled equivalent environments.

Use the environment label to identify the machine and build settings that native
metadata cannot establish. Matching metadata alone does not guarantee identical
power settings, background load or scheduling. Repeat complete runs on an idle
machine, keep the same corpus and configuration, and examine variability before
drawing conclusions. Cases execute sequentially in the same process; this initial
engine does not launch independent process replicas, force GC, measure memory or
BEAM reductions, or provide statistical significance tests or CI regression gates.

The programmatic API exposes `bench.measure(cases, settings)` and
`bench.check(cases)`. `bench.defaults()` returns a `Settings` record from
`penlight/benchmark/types`. `penlight/benchmark/report` exposes encoding, loading,
exclusive saving, comparison, console text and standalone HTML rendering.

### Pylae and design references

[`examples/pylae_benchmark`](examples/pylae_benchmark) adapts the existing SQL lexer
and parser corpora from Pylae, preserves successful-result checks, and prepares
the lexer context and throughput counts outside measurement. It references a
sibling Pylae checkout without changing that repository. The current Pylae lexer
and parser depend on Erlang-only externals, so this example is **Erlang-only**;
Penlight's engine and the standalone input-matrix example run on both targets.

The design borrows conventions, not implementations:

- [Benchee](https://github.com/bencheeorg/benchee): named scenarios, input matrices,
  lifecycle hooks, separate collection/formatting, and saved runs.
- [Gleamy Bench](https://hex.pm/packages/gleamy_bench/0.5.0/files/README.md): a Gleam
  input × function API. [Glychee](https://hexdocs.pm/glychee/) illustrates a Benchee
  wrapper; Penlight keeps its engine in Gleam for both targets.
- [Bmark](https://bmark.hexdocs.pm/Bmark.html): a separate command to compare saved runs.
- [Criterion.rs](https://bheisler.github.io/criterion.rs/book/user_guide/command_line_options.html):
  explicit baselines and a correctness-only benchmark mode.
- [BenchmarkDotNet](https://benchmarkdotnet.org/articles/guides/how-it-works.html):
  explicit pilot, warmup and workload phases.
- [pyperf](https://pyperf.readthedocs.io/en/latest/api.html): raw measurements and
  environment metadata in persistent result files.

## Execution and coverage semantics

- Tests run sequentially in separate monitored Erlang processes or Node child processes, with a per-test timeout (default 5000 ms). A failure does not stop subsequent tests.
- Discovery uses source files under the current project's `test/` and exported `_test` functions. Framework-specific generators and fixtures are not interpreted.
- When enabled, coverage instruments only the current project's `src/**/*.gleam`, including modules not called by any test. Dependencies, tests and foreign implementations are excluded.
- OTP `cover` and mapped V8 coverage measure executable **lines**, not branch coverage. Non-executable lines do not enter the denominator. A module without executable lines reports 100%.
- Self-coverage now includes the shared Gleam runner and report modules. Earlier versions excluded this logic because it was implemented in FFI; percentages before and after the migration have different denominators. Consumer integration checks run separately from the unit-suite coverage measurement.
- Coverage retains compiler source annotations. Generated/inlined FFI wrappers may appear uncovered even when the underlying foreign function executes.
- Gleam 1.19 abstract artifacts are compiled with debug information for OTP instrumentation. Older BEAM artifact layouts have a fallback, but are not yet verified.
- Test output is streamed to the terminal. Child processes spawned by tests are the test author's responsibility; use cleanup for background work. This is process isolation, not a security sandbox.
- Exit status: **0** success, **1** test failure/timeout or unmet coverage threshold, **2** configuration, compilation, discovery or report error. An empty test selection is an error.
- When requested, HTML is generated even when tests fail or coverage misses the threshold. Report write errors fail the command.

## Architecture

Penlight's runner and presentation logic are written in Gleam and compiled for
both targets. `src/penlight.gleam` coordinates the modules under
`src/penlight/internal/`:

- `config`: configuration files, CLI overrides and validation.
- `runner`: package selection, test filtering and ordering, sequential execution,
  timing and suite assembly.
- `value` and `model`: JSON encoding/decoding, result interpretation, statistics
  and exit policy.
- `report` and `highlight`: HTML pages, pagination, escaping and source highlighting.
- `terminal`: console diagnostics, coverage summaries and both interactive explorers.
- `compare`: launching both targets, validating their results and comparing test
  outcomes, diagnostics, source and instrumentation.

`runtime.gleam` defines the boundary with the host. FFI is limited to files,
processes, clocks, terminal input and runtime-specific test operations. The OTP
adapter loads compiled modules, isolates tests in monitored processes and reads
`cover` data. The Node adapter isolates tests in child processes and maps V8
coverage and stack traces through source maps. Native assertion metadata and
runtime values are extracted by the respective diagnostic adapters; their
presentation is shared Gleam.

Comparison runs in whichever runtime invoked Penlight. It launches each target
once and applies the same Gleam comparison policy; the Erlang entry point does
not delegate coordination to JavaScript. Both runtimes are required for comparison.
Generated asset bundles contain only static bytes. Browser JavaScript handles
report interactions, not report generation or runner logic.

The CLI, optional `penlight.json` settings and schema-2 JSON exports retain their
existing contracts. Coverage remains opt-in, independently of HTML and JSON.

## Develop

Verified with Gleam 1.19.2, Erlang/OTP 29 and Node.js 26.12.1.

```sh
gleam format --check
gleam build --warnings-as-errors
gleam test
python3 test/integration/run.py
python3 test/integration/assertions.py
python3 test/integration/configuration.py
gleam test --target javascript
PENLIGHT_TARGET=javascript python3 test/integration/run.py
python3 test/integration/node_coverage.py
python3 test/integration/compare.py
python3 test/integration/highlight.py
python3 test/integration/parity.py
python3 test/integration/benchmarks.py
```

Static report CSS, browser scripts, fonts and images live in `assets/report/`. After changing them, regenerate the asset bundles for both runtimes:

```sh
python3 scripts/export_report_assets.py
```

Integration checks create an independent consumer project and verify uncovered source lines, native assertion diagnostics, escaped HTML, syntax highlighting, shared assets, module isolation, pagination with 205 tests, custom paths, timeouts, coverage thresholds, invalid arguments, empty selections, and TUI navigation.

The Gleam dependencies are `gleam_stdlib` and `gleam_json`. Reports require no npm packages or external services. The parity check renders fixed observations on both targets and compares every HTML page byte for byte.

## Preview a failed test

`examples/report_demo` contains two passing tests and one deliberately incorrect
expectation (25 instead of 30). It is separate from Penlight's own test suite.

```sh
cd examples/report_demo
gleam run -m penlight -- --coverage --html coverage/index.html
# Or the same example on Node.js:
gleam run --target javascript -m penlight -- --coverage --html coverage/index.html
```

The command exits with status 1 and generates `coverage/index.html`. Passed tests
are plain rows. Failed tests expose an expandable diagnostic, open by default.

`examples/compare_demo` intentionally chooses different discount policies in the
foreign backends. Run `gleam run -m penlight -- --compare --coverage` there to see a Node-only
failure and different covered branches, while the other tests pass on both.

## Coverage in GitHub Actions

The workflow in `.github/workflows/test.yml` runs on pushes to `main` or
`master`, pull requests, and manual runs via **Actions → test → Run workflow**.
A pull request is not required.

CI explicitly enables `--coverage --html coverage/index.html` and compares Erlang and Node.js. Its **Summary** shows passing/failing tests,
line coverage for each target, and coverage by module.

**[Browse the coverage report and test results](https://altenwald.github.io/penlight/)**

Pushes and manual runs on `main` publish the report to GitHub Pages. The website
includes both targets, source highlighting, failure diagnostics, full test output,
the tested commit, and a link to the Actions run. No download or PR is required.
The site shows the latest deployed main run. Pull requests generate an Actions
summary but do not replace the public site.

Available reports are published even when tests fail. If setup fails before a
report can be generated, the previous site remains available; check its commit
and Actions link for freshness.

## Publishing

Before publishing a new release, update the version in `gleam.toml` and ensure
`https://github.com/altenwald/penlight` contains the release sources and
`assets/logo.png` on its `main` branch. The README uses the hosted logo so it
also renders on HexDocs.

```sh
gleam format --check
gleam build --warnings-as-errors
gleam test
gleam test --target javascript
gleam docs build
gleam export hex-tarball
# Review the archive, then authenticate with your Hex account and publish:
gleam publish
```

The exported archive is a local packaging check, not an upload. The release
requires Gleam 1.19+, Erlang/OTP 29 for the verified Erlang backend, and Node.js
22+ for JavaScript. Only the runtimes you run need to be installed.

## License

Copyright 2026 Manuel Rubio. Licensed under Apache-2.0; see [LICENSE](LICENSE).
Bundled Karla and Ubuntu fonts retain their own licences in `licences/`, also
included in generated reports.
