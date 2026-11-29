import penlight

import penlight_compare_demo as shop

pub fn main() {
  penlight.main()
}

pub fn cart_total_test() {
  assert shop.total(3, 10) == 30
}

pub fn discount_positive_test() {
  assert shop.discounted_price(100) > 0
}

/// Intentionally fails on Node: the demo foreign backend selects another policy.
pub fn discount_policy_test() {
  assert shop.discounted_price(100) == 90
}
