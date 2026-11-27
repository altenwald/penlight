import penlight
import penlight/should
import penlight_demo

pub fn main() {
  penlight.main()
}

pub fn greeting_test() {
  should.equal(penlight_demo.greeting("Gleam"), "Hello, Gleam!")
}

pub fn empty_order_test() {
  should.equal(penlight_demo.total(0, 10), 0)
}

/// Intentionally wrong: three items at 10 cost 30, not 25.
/// This fixture demonstrates assertion diagnostics in the HTML report.
pub fn incorrect_total_test() {
  should.equal(penlight_demo.total(3, 10), 25)
}
