//// Composable, typed assertions with expected/actual diagnostics.

import gleam/dict.{type Dict}
import gleam/float
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string

@external(erlang, "penlight_ffi", "fail")
@external(javascript, "../penlight_assert.mjs", "fail")
fn failure(message: String, expected: String, actual: String) -> a

pub fn fail(message: String) -> a {
  failure(message, "success", "failure")
}

pub fn equal(actual: a, expected: a) -> Nil {
  check(
    actual == expected,
    "Values should be equal",
    string.inspect(expected),
    string.inspect(actual),
  )
}

pub fn not_equal(actual: a, unexpected: a) -> Nil {
  check(
    actual != unexpected,
    "Values should differ",
    "not " <> string.inspect(unexpected),
    string.inspect(actual),
  )
}

pub fn check(
  condition: Bool,
  message: String,
  expected: String,
  actual: String,
) -> Nil {
  case condition {
    True -> Nil
    False -> failure(message, expected, actual)
  }
}

pub fn is_true(actual: Bool) -> Nil {
  equal(actual, True)
}

pub fn is_false(actual: Bool) -> Nil {
  equal(actual, False)
}

pub fn ok(actual: Result(a, e)) -> a {
  case actual {
    Ok(value) -> value
    Error(e) -> failure("Expected Ok", "Ok(_)", string.inspect(e))
  }
}

pub fn error(actual: Result(a, e)) -> e {
  case actual {
    Error(e) -> e
    Ok(value) -> failure("Expected Error", "Error(_)", string.inspect(value))
  }
}

pub fn satisfies(actual: a, predicate: fn(a) -> Bool, message: String) -> Nil {
  check(predicate(actual), message, "predicate to hold", string.inspect(actual))
}

pub fn close_to(actual: Float, expected: Float, tolerance: Float) -> Nil {
  check(
    tolerance >=. 0.0 && float.absolute_value(actual -. expected) <=. tolerance,
    "Floats should be within tolerance",
    string.inspect(expected) <> " ± " <> string.inspect(tolerance),
    string.inspect(actual),
  )
}

pub fn contains(actual: String, expected: String) -> Nil {
  check(
    string.contains(actual, expected),
    "String should contain text",
    expected,
    actual,
  )
}

pub fn not_contains(actual: String, unexpected: String) -> Nil {
  check(
    !string.contains(actual, unexpected),
    "String should not contain text",
    "not " <> unexpected,
    actual,
  )
}

pub fn starts_with(actual: String, prefix: String) -> Nil {
  check(
    string.starts_with(actual, prefix),
    "String should start with prefix",
    prefix,
    actual,
  )
}

pub fn ends_with(actual: String, suffix: String) -> Nil {
  check(
    string.ends_with(actual, suffix),
    "String should end with suffix",
    suffix,
    actual,
  )
}

pub fn has_length(actual: List(a), expected: Int) -> Nil {
  equal(list.length(actual), expected)
}

pub fn is_empty(actual: List(a)) -> Nil {
  equal(actual, [])
}

pub fn is_not_empty(actual: List(a)) -> Nil {
  not_equal(actual, [])
}

pub fn includes(actual: List(a), expected: a) -> Nil {
  check(
    list.contains(actual, expected),
    "List should include value",
    string.inspect(expected),
    string.inspect(actual),
  )
}

pub fn excludes(actual: List(a), unexpected: a) -> Nil {
  check(
    !list.contains(actual, unexpected),
    "List should exclude value",
    "not " <> string.inspect(unexpected),
    string.inspect(actual),
  )
}

pub fn all(actual: List(a), predicate: fn(a) -> Bool) -> Nil {
  list.each(actual, fn(item) {
    satisfies(item, predicate, "Every item should satisfy predicate")
  })
}

pub fn any(actual: List(a), predicate: fn(a) -> Bool) -> Nil {
  check(
    list.any(actual, predicate),
    "An item should satisfy predicate",
    "at least one matching item",
    string.inspect(actual),
  )
}

@external(erlang, "penlight_ffi", "raises")
@external(javascript, "../penlight_assert.mjs", "raises")
pub fn raises(action: fn() -> a) -> Nil

@external(erlang, "penlight_ffi", "raises_containing")
@external(javascript, "../penlight_assert.mjs", "raises_containing")
pub fn raises_containing(action: fn() -> a, text: String) -> Nil

pub fn greater_than(actual: Int, expected: Int) -> Nil {
  check(
    actual > expected,
    "Expected greater than",
    string.inspect(expected),
    string.inspect(actual),
  )
}

pub fn at_least(actual: Int, expected: Int) -> Nil {
  check(
    actual >= expected,
    "Expected at least",
    string.inspect(expected),
    string.inspect(actual),
  )
}

pub fn less_than(actual: Int, expected: Int) -> Nil {
  check(
    actual < expected,
    "Expected less than",
    string.inspect(expected),
    string.inspect(actual),
  )
}

pub fn at_most(actual: Int, expected: Int) -> Nil {
  check(
    actual <= expected,
    "Expected at most",
    string.inspect(expected),
    string.inspect(actual),
  )
}

/// Compare lists without considering order, preserving duplicate counts.
pub fn same_members(actual: List(a), expected: List(a)) -> Nil {
  check(
    multiset_equal(actual, expected),
    "Lists should have the same members",
    string.inspect(expected),
    string.inspect(actual),
  )
}

fn multiset_equal(actual: List(a), expected: List(a)) -> Bool {
  case actual {
    [] -> expected == []
    [first, ..rest] ->
      case remove_first(expected, first) {
        Ok(remaining) -> multiset_equal(rest, remaining)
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

/// Assert an inclusive integer range.
pub fn in_range(actual: Int, minimum: Int, maximum: Int) -> Nil {
  check(
    actual >= minimum && actual <= maximum,
    "Value should be in range",
    string.inspect(minimum) <> ".." <> string.inspect(maximum),
    string.inspect(actual),
  )
}

/// Match text using the target runtime’s regular expressions (Erlang or JavaScript). Invalid patterns fail explicitly.
@external(erlang, "penlight_ffi", "matches")
@external(javascript, "../penlight_assert.mjs", "matches")
pub fn matches(actual: String, pattern: String) -> Nil

/// Unwrap an option, failing when absent.
pub fn some(actual: Option(a)) -> a {
  case actual {
    Some(value) -> value
    None -> failure("Expected Some", "Some(_)", "None")
  }
}

pub fn none(actual: Option(a)) -> Nil {
  case actual {
    None -> Nil
    Some(value) -> failure("Expected None", "None", string.inspect(value))
  }
}

pub fn has_key(actual: Dict(k, v), key: k) -> Nil {
  check(
    dict.has_key(actual, key),
    "Dictionary should contain key",
    string.inspect(key),
    string.inspect(actual),
  )
}

pub fn has_entry(actual: Dict(k, v), key: k, value: v) -> Nil {
  equal(dict.get(actual, key), Ok(value))
}
