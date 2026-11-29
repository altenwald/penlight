import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import penlight
import penlight/testing

pub fn main() {
  penlight.main()
}

fn identity(value) {
  value
}

pub fn equality_test() {
  let actual = identity([1, 2])
  assert actual == [1, 2]
  assert actual != []
}

pub fn result_test() {
  let assert Ok(value) = identity(Ok(42))
  assert value == 42
  let assert Error(message) = identity(Error("bad"))
  assert message == "bad"
}

pub fn string_test() {
  assert string.contains("penlight", "light")
  assert !string.contains("penlight", "dark")
  assert string.starts_with("penlight", "pen")
  assert string.ends_with("penlight", "light")
}

pub fn collections_test() {
  let items = identity([1, 2])
  assert list.length(items) == 2
  assert list.contains(items, 2)
  assert !list.contains(items, 3)
  assert list.all(items, fn(x) { x > 0 })
  assert list.any(items, fn(x) { x == 2 })
}

pub fn numeric_test() {
  assert testing.close_to(0.1 +. 0.2, 0.3, 0.00001)
  assert testing.close_to(1.0, 1.0, 0.0)
  assert !testing.close_to(1.0, 2.0, 0.1)
  assert !testing.close_to(1.0, 1.0, -1.0)
}

pub fn unordered_collections_test() {
  assert testing.same_members([1, 2, 1], [2, 1, 1])
  assert testing.same_members([], [])
  assert !testing.same_members([1, 1], [1, 2])
  assert !testing.same_members([], [1])
  assert !testing.same_members([1], [])
  assert !testing.same_members([3], [1, 2])
}

pub fn capture_test() {
  let assert Ok(value) = testing.capture(fn() { 42 })
  assert value == 42
  let assert Error(message) = testing.capture(fn() { panic as "intentional" })
  assert message == "intentional"
  let assert Error(message) =
    testing.capture(fn() {
      assert identity(1) == 2 as "not equal"
    })
  assert message == "not equal"
  let assert Error(_) =
    testing.capture(fn() {
      let assert Ok(_) = identity(Error("bad"))
    })
}

pub fn options_and_dicts_test() {
  let assert Some(value) = identity(Some(1))
  assert value == 1
  let assert None = identity(None)
  let values = dict.from_list([#("a", 1)])
  assert dict.has_key(values, "a")
  assert dict.get(values, "a") == Ok(1)
}
