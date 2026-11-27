@external(erlang, "discount_backend", "standard_policy")
@external(javascript, "./discount_backend.mjs", "standard_policy")
fn standard_policy() -> Bool

pub fn total(quantity: Int, unit_price: Int) -> Int {
  quantity * unit_price
}

/// The foreign backends intentionally disagree to demonstrate comparison.
pub fn discounted_price(price: Int) -> Int {
  case standard_policy() {
    True -> price - 10
    False -> price - 20
  }
}
