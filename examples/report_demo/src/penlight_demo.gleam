/// Calculate a line item's total price.
pub fn total(quantity: Int, unit_price: Int) -> Int {
  quantity * unit_price
}

pub fn greeting(name: String) -> String {
  "Hello, " <> name <> "!"
}
