//// Helpers for use with Gleam's `assert` and `let assert` syntax.
//// Predicates return booleans; they never raise their own assertion failures.

import gleam/float

/// Whether two floats differ by at most the absolute tolerance.
/// A negative tolerance returns `False`.
pub fn close_to(actual: Float, expected: Float, tolerance: Float) -> Bool {
  tolerance >=. 0.0 && float.absolute_value(actual -. expected) <=. tolerance
}

/// Compare lists without considering order, preserving duplicate counts.
/// Uses equality and takes quadratic time in the worst case.
pub fn same_members(actual: List(a), expected: List(a)) -> Bool {
  case actual {
    [] -> expected == []
    [first, ..rest] ->
      case remove_first(expected, first) {
        Ok(remaining) -> same_members(rest, remaining)
        Error(Nil) -> False
      }
  }
}

fn remove_first(items: List(a), value: a) -> Result(List(a), Nil) {
  case items {
    [] -> Error(Nil)
    [first, ..rest] if first == value -> Ok(rest)
    [first, ..rest] ->
      case remove_first(rest, value) {
        Ok(remaining) -> Ok([first, ..remaining])
        Error(Nil) -> Error(Nil)
      }
  }
}

/// Run a synchronous action, returning its value or the exception message.
/// Use `let assert Error(message) = testing.capture(action)` to expect a panic,
/// then `assert` on the message if needed. Gleam panic/assert messages are
/// preserved; foreign exception text is runtime-specific. Does not catch
/// failures in other processes, asynchronous Promise rejections or timeouts.
@external(erlang, "penlight_testing", "capture")
@external(javascript, "../penlight_testing.mjs", "capture")
pub fn capture(action: fn() -> a) -> Result(a, String)
