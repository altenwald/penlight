import penlight
import penlight/should
import penlight_compare_demo as shop

pub fn main() {
  penlight.main()
}

pub fn cart_total_test() {
  should.equal(shop.total(3, 10), 30)
}

pub fn discount_positive_test() {
  should.greater_than(shop.discounted_price(100), 0)
}

/// Intentionally fails on Node: the demo foreign backend selects another policy.
pub fn discount_policy_test() {
  should.equal(shop.discounted_price(100), 90)
}
