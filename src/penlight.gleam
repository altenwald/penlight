//// Run tests. Illuminate coverage.
//// Discover public zero-argument functions ending in `_test` under `test/`.
//// Run with `gleam run -m penlight -- --help`.

/// Run discovered tests in the terminal. Coverage and reports are opt-in.
/// Call this from the main function in `test/<package_name>_test.gleam`
/// to use Penlight with `gleam test`. Adding the dependency alone does not
/// change the test runner. Settings come from `penlight.json`, overridden by CLI
/// flags. Use `--coverage` to measure lines and `--html PATH` for a report.
/// JavaScript coverage requires source maps; ordinary tests do not.
@external(erlang, "penlight_ffi", "main")
@external(javascript, "./penlight_node.mjs", "main")
pub fn main() -> Nil
