//// Fixed observations rendered by both targets for the parity integration check.

import gleam/io
import gleam/list
import penlight/internal/compare
import penlight/internal/report
import penlight/internal/value as v

pub fn main() {
  let assert Ok(suite) =
    v.parse(
      "{\"schema\":2,\"target\":\"erlang\",\"package\":\"parity & λ\",\"duration\":10,\"coverageEnabled\":true,\"tests\":[{\"name\":\"a.failure_test\",\"status\":\"fail\",\"ms\":1.25,\"detail\":{\"message\":\"<bad>\",\"file\":\"test/a.gleam\",\"line\":1,\"snippet\":\"assert 1 == 2\",\"values\":[{\"label\":\"left\",\"value\":\"1\"}]}}],\"coverage\":[{\"source\":\"src/a.gleam\",\"text\":\"pub fn a() {\\n  \\\"café <&>\\\"\\n}\\n\",\"lines\":{\"1\":1,\"2\":0}}]}",
    )
  let runs = [
    v.Object([
      #("target", v.Text("erlang")),
      #("data", suite),
      #("code", v.Int(1)),
      #("error", v.Null),
    ]),
    v.Object([
      #("target", v.Text("javascript")),
      #("data", suite),
      #("code", v.Int(1)),
      #("error", v.Null),
    ]),
  ]
  let documents = [
    suite,
    compare.merge(runs),
    v.set(suite, "coverageEnabled", v.Bool(False))
      |> v.set("coverage", v.Array([])),
  ]
  let rendered =
    list.map(documents, fn(data) {
      v.Array(
        list.map(report.render(data, "report 'λ'.html"), fn(p) {
          v.Object([#("name", v.Text(p.0)), #("html", v.Text(p.1))])
        }),
      )
    })
  io.println(v.encode(v.Array(rendered)))
}
