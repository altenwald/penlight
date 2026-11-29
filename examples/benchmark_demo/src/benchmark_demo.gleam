import gleam/int
import gleam/list
import penlight/benchmark as bench

pub fn main() {
  let numbers = list.repeat(0, 1000) |> list.index_map(fn(_, i) { 1000 - i })
  bench.inputs(
    [
      bench.Input("descending-1000-v1", numbers),
      bench.Input("ascending-1000-v1", list.reverse(numbers)),
    ],
    [
      bench.Function("sort", fn(input) { list.sort(input, int.compare) }),
      bench.Function("reverse", list.reverse),
    ],
  )
  |> bench.run
}
