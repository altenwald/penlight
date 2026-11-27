import gleam/dict
import gleam/option.{None, Some}
import penlight
import penlight/should as expect

pub fn main() {
  penlight.main()
}

pub fn equality_test() {
  expect.equal([1, 2], [1, 2])
  expect.not_equal(1, 2)
  expect.is_true(True)
  expect.is_false(False)
}

pub fn result_test() {
  expect.equal(expect.ok(Ok(42)), 42)
  expect.equal(expect.error(Error("bad")), "bad")
}

pub fn string_test() {
  expect.contains("penlight", "light")
  expect.not_contains("penlight", "dark")
  expect.starts_with("penlight", "pen")
  expect.ends_with("penlight", "light")
}

pub fn collections_test() {
  expect.has_length([1, 2], 2)
  expect.is_empty([])
  expect.is_not_empty([1])
  expect.includes([1, 2], 2)
  expect.excludes([1, 2], 3)
  expect.all([1, 2], fn(x) { x > 0 })
  expect.any([1, 2], fn(x) { x == 2 })
}

pub fn numeric_test() {
  expect.close_to(0.1 +. 0.2, 0.3, 0.00001)
  expect.greater_than(2, 1)
  expect.at_least(2, 2)
  expect.less_than(1, 2)
  expect.at_most(2, 2)
}

pub fn diagnostics_test() {
  expect.raises(fn() { expect.equal(1, 2) })
  expect.raises_containing(
    fn() { expect.equal(1, 2) },
    "Values should be equal",
  )
  expect.raises(fn() { expect.ok(Error("bad")) })
  expect.raises(fn() { expect.error(Ok(1)) })
  expect.raises(fn() { expect.close_to(1.0, 1.0, -1.0) })
  expect.raises(fn() { expect.fail("intentional") })
  expect.satisfies(2, fn(x) { x > 0 }, "positive")
}

pub fn unordered_collections_test() {
  expect.same_members([1, 2, 1], [2, 1, 1])
  expect.raises(fn() { expect.same_members([1, 1], [1, 2]) })
  expect.raises(fn() { expect.same_members([], [1]) })
  expect.raises(fn() { expect.same_members([1], []) })
  expect.in_range(2, 1, 3)
  expect.raises(fn() { expect.in_range(4, 1, 3) })
  expect.matches("penlight-42", "^penlight-[0-9]+$")
  expect.raises(fn() { expect.matches("dark", "^light$") })
}

pub fn assertion_failures_test() {
  expect.raises(fn() { expect.not_equal(1, 1) })
  expect.raises(fn() { expect.is_true(False) })
  expect.raises(fn() { expect.is_false(True) })
  expect.raises(fn() { expect.contains("abc", "z") })
  expect.raises(fn() { expect.not_contains("abc", "a") })
  expect.raises(fn() { expect.starts_with("abc", "z") })
  expect.raises(fn() { expect.ends_with("abc", "z") })
  expect.raises(fn() { expect.has_length([1], 2) })
  expect.raises(fn() { expect.is_empty([1]) })
  expect.raises(fn() { expect.is_not_empty([]) })
  expect.raises(fn() { expect.includes([1], 2) })
  expect.raises(fn() { expect.excludes([1], 1) })
  expect.raises(fn() { expect.all([1, -1], fn(x) { x > 0 }) })
  expect.raises(fn() { expect.any([], fn(x: Int) { x > 0 }) })
  expect.raises(fn() { expect.close_to(1.0, 2.0, 0.1) })
  expect.raises(fn() { expect.greater_than(1, 1) })
  expect.raises(fn() { expect.at_least(0, 1) })
  expect.raises(fn() { expect.less_than(1, 1) })
  expect.raises(fn() { expect.at_most(2, 1) })
  expect.raises(fn() { expect.raises(fn() { Nil }) })
  expect.raises(fn() { expect.raises_containing(fn() { Nil }, "x") })
  expect.raises(fn() {
    expect.raises_containing(fn() { expect.fail("x") }, "absent")
  })
}

pub fn options_and_dicts_test() {
  expect.equal(expect.some(Some(1)), 1)
  expect.none(None)
  expect.raises(fn() { expect.some(None) })
  expect.raises(fn() { expect.none(Some(1)) })
  let values = dict.from_list([#("a", 1)])
  expect.has_key(values, "a")
  expect.has_entry(values, "a", 1)
  expect.raises(fn() { expect.has_key(values, "b") })
  expect.raises(fn() { expect.has_entry(values, "a", 2) })
}
