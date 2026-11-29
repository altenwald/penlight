import gleam/int
import gleam/list
import gleam/string
import penlight/internal/compare
import penlight/internal/config
import penlight/internal/highlight
import penlight/internal/model
import penlight/internal/report
import penlight/internal/runner
import penlight/internal/value as v

pub fn configuration_precedence_test() {
  let assert Ok(settings) =
    config.parse(
      ["--no-coverage", "--no-html"],
      "{\"coverage\":true,\"html\":\"report.html\"}",
      True,
    )
  assert !settings.coverage
  assert settings.html == ""
  let assert Error(_) = config.parse([], "{\"timeout\":0}", True)
  let assert Error(_) = config.parse([], "{\"unknown\":true}", True)
}

pub fn json_roundtrip_test() {
  let assert Ok(value) = v.parse("{\"a\":[1,true,null,\"λ\"]}")
  assert v.parse(v.encode(value)) == Ok(value)
}

pub fn highlight_test() {
  let html = highlight.render("pub fn hello() { \"<script>\" }")
  assert string.contains(html, "syn-keyword")
  assert string.contains(html, "&lt;script&gt;")
  assert !string.contains(html, "<script>")
}

pub fn configuration_selection_test() {
  assert config.file(["--html", "report", "--config", "first", "--no-config"])
    == Ok(#("", False))
  assert config.file(["--no-config", "--filter", "name", "--config", "second"])
    == Ok(#("second", True))
  let assert Error(_) = config.file(["--config"])
  let assert Error(_) = config.file(["--config", "--coverage"])
  let assert Error(_) = config.file(["--config", ""])
}

pub fn configuration_flags_test() {
  let assert Ok(c) =
    config.parse(
      [
        "--coverage",
        "--compare",
        "--tui",
        "--color",
        "--html",
        "x",
        "--json",
        "y",
        "--filter",
        "λ",
        "--timeout",
        "10",
        "--min-coverage",
        "0.0000001",
      ],
      "{}",
      False,
    )
  assert c.coverage && c.compare && c.tui && c.color
  assert c.timeout == 10 && c.minimum == 0.0000001
  assert c.html == "x" && c.json == "y" && c.filter == "λ"
  let assert Ok(c) =
    config.parse(
      ["--no-compare", "--no-tui", "--no-color", "--no-json", "--no-config"],
      "{\"compare\":true,\"tui\":true,\"color\":true,\"json\":\"x\",\"coverage\":true}",
      True,
    )
  assert !c.compare && !c.tui && !c.color && c.json == ""
  let assert Ok(c) =
    config.parse(
      ["--config", "elsewhere", "--"],
      "{\"html\":null,\"json\":null,\"filter\":\"a\",\"timeout\":12.0,\"min_coverage\":0}",
      True,
    )
  assert c.html == "" && c.json == "" && c.timeout == 12
}

pub fn configuration_rejects_invalid_test() {
  list.each(
    [
      "[]",
      "false",
      "null",
      "bad",
      "{\"timeout\":1.5}",
      "{\"timeout\":9007199254740992}",
      "{\"timeout\":true}",
      "{\"min_coverage\":-1}",
      "{\"min_coverage\":101}",
      "{\"min_coverage\":\"1\"}",
      "{\"coverage\":1}",
      "{\"html\":\"\"}",
      "{\"json\":false}",
    ],
    fn(text) {
      let assert Error(_) = config.parse([], text, False)
    },
  )
  list.each(
    [
      ["--timeout"],
      ["--unknown"],
      ["--html", "--color"],
      ["--timeout", "x"],
      ["--timeout", "-1"],
      ["--min-coverage", "1"],
      ["--tui"],
    ],
    fn(args) {
      let assert Error(_) = config.parse(args, "{}", True)
    },
  )
}

pub fn package_and_selection_test() {
  assert runner.package(
      "# name = ignored\nname = \"my_package\" # comment\n[dependencies]\n",
    )
    == Ok("my_package")
  list.each(
    [
      "name = false",
      "name = \"\"",
      "[dependencies]\nname = \"wrong\"",
      "name = \"unterminated",
      "",
    ],
    fn(text) {
      let assert Error(_) = runner.package(text)
    },
  )
  let tests = [
    obj([#("name", v.Text("z.z_test"))]),
    obj([#("name", v.Text("a.helper"))]),
    obj([#("name", v.Text("a.a_test"))]),
  ]
  assert runner.selection(tests, "") |> list.map(fn(t) { v.str(t, "name") })
    == ["a.a_test", "z.z_test"]
  assert runner.selection(tests, "z.") |> list.length == 1
}

pub fn statistics_and_exit_test() {
  let module = coverage("src/a.gleam", "source", [#(1, 1), #(2, 0), #(3, 4)])
  assert model.counts(module) == #(2, 3)
  assert model.totals([module, module]) == #(4, 6)
  assert model.percent(0, 0) == 100.0
  assert model.decimal(66.666) == "66.7"
  assert model.lines(module) == [#(1, 1), #(2, 0), #(3, 4)]
  assert model.line(module, 4) == v.Null
  let data = suite("erlang", [passing("one")], [module])
  assert model.code(data, 0.0) == 0
  assert model.code(data, 100.0) == 1
  assert model.code(suite("erlang", [failing("one", "bad")], []), 0.0) == 1
  let assert Ok(_) = model.decode(v.encode(data), "erlang")
  let assert Error(_) = model.decode(v.encode(data), "javascript")
  let assert Error(_) = model.decode("{}", "erlang")
  let assert Error(_) = model.decode("not json", "erlang")
}

pub fn comparison_outcomes_test() {
  let e =
    suite(
      "erlang",
      [passing("same"), failing("bad", "first"), passing("only_e")],
      [],
    )
  let j =
    suite(
      "javascript",
      [passing("same"), failing("bad", "second"), passing("only_j")],
      [],
    )
  let data = compare.merge([run("erlang", e, 1), run("javascript", j, 1)])
  assert v.integer(v.get(data, "differentTests")) == 2
  assert v.integer(v.get(data, "diagnosticDifferences")) == 1
  assert compare.code(data) == 1
  let missing = model.named(v.array(data, "tests"), "name", "only_j")
  assert v.get(missing, "erlang") == v.Null
  assert !list.any(v.fields(missing), fn(p) { p.0 == "erlang" })
  let equal =
    compare.merge([
      run("erlang", suite("erlang", [passing("same")], []), 0),
      run("javascript", suite("javascript", [passing("same")], []), 0),
    ])
  assert compare.code(equal) == 0
  let unavailable =
    compare.merge([run("erlang", v.Null, 2), run("javascript", j, 1)])
  assert compare.code(unavailable) == 2
  assert v.str(unavailable, "package") == "<fixture>"
  assert v.str(compare.merge([]), "package") == "Comparison"
}

pub fn comparison_coverage_test() {
  let e = coverage("src/a.gleam", "a", [#(1, 1), #(2, 0), #(3, 1)])
  let j = coverage("src/a.gleam", "a", [#(1, 0), #(2, 0), #(4, 0)])
  let data =
    compare.merge([
      run("erlang", suite("erlang", [], [e]), 0),
      run("javascript", suite("javascript", [], [j]), 0),
    ])
  let assert [module] = v.array(data, "modules")
  assert v.array(module, "coverageDifferent") == [v.Int(1)]
  assert v.array(module, "instrumentationDifferent") == [v.Int(3), v.Int(4)]
  let changed =
    compare.merge([
      run("erlang", suite("erlang", [], [e]), 0),
      run(
        "javascript",
        suite("javascript", [], [v.set(j, "text", v.Text("different"))]),
        0,
      ),
    ])
  let assert [module] = v.array(changed, "modules")
  assert v.flag(module, "sourceChanged")
  assert v.array(module, "coverageDifferent") == []
    && v.array(module, "instrumentationDifferent") == []
}

pub fn report_pagination_and_escaping_test() {
  let tests = list.repeat(passing("<test>"), 205)
  let data =
    suite("erlang", tests, [
      coverage("src/<a>.gleam", "pub fn a() {\n  1\n}\n", [#(1, 1), #(2, 0)]),
    ])
  let pages = report.render(data, "custom report's.html")
  assert list.length(pages) == 5
  let assert Ok(third) = list.key_find(pages, "tests-3.html")
  assert string.split(third, "<div class='test pass'>") |> list.length == 6
  assert string.contains(third, "&lt;test&gt;")
    && !string.contains(third, "<test>")
  let assert Ok(module) = list.key_find(pages, "module-1.html")
  assert string.contains(module, "../custom%20report%27s.html")
  assert string.contains(module, "class='line uncovered'")
  assert string.contains(module, "class='line neutral'")
  assert string.contains(module, "&lt;a&gt;")
  let assert Ok(overview) = list.key_find(pages, "")
  assert !string.contains(overview, "class='line uncovered'")
  let disabled =
    v.set(data, "coverageEnabled", v.Bool(False))
    |> v.set("coverage", v.Array([]))
  let assert Ok(html) = list.key_find(report.render(disabled, "index.html"), "")
  assert string.contains(html, "Coverage disabled")
    && !string.contains(html, "100.0%")
    && !string.contains(html, "id='search'")
}

pub fn report_failure_and_comparison_test() {
  let detail =
    obj([
      #("message", v.Text("<bad>")),
      #("file", v.Text("test/a.gleam")),
      #("line", v.Int(4)),
      #("snippet", v.Text("assert a == \"<bad>\"")),
      #(
        "values",
        v.Array([obj([#("label", v.Text("left")), #("value", v.Text("<&>"))])]),
      ),
    ])
  let failure = failing("bad", "bad") |> v.set("detail", detail)
  let html = report.diagnostic(detail)
  assert string.contains(html, "&lt;bad&gt;")
    && string.contains(html, "&lt;&amp;&gt;")
  assert string.contains(html, "test/a.gleam:4")
  let e =
    suite("erlang", [failure, passing("same")], [
      coverage("src/a.gleam", "a\nb\nc", [#(1, 1), #(2, 0)]),
    ])
  let j =
    suite("javascript", [passing("bad"), passing("same")], [
      coverage("src/a.gleam", "a\nb\nc", [#(1, 0), #(3, 1)]),
    ])
  let data = compare.merge([run("erlang", e, 1), run("javascript", j, 0)])
  let pages = report.render(data, "index.html")
  let assert Ok(html) = list.key_find(pages, "tests-1.html")
  assert string.contains(html, "Different outcome")
    && string.contains(html, "Same outcome")
  let assert Ok(html) = list.key_find(pages, "module-1.html")
  assert string.contains(html, "coverage-difference")
    && string.contains(html, "instrumentation-difference")
  let assert Ok(html) = list.key_find(pages, "")
  assert string.contains(html, "erlang/index.html")
    && string.contains(html, "javascript/index.html")
  let bad =
    run("javascript", v.Null, 2)
    |> v.set("error", v.Text("<error>"))
    |> v.set("log", v.Text("<log>"))
  let assert Ok(html) =
    list.key_find(
      report.render(compare.merge([run("erlang", e, 1), bad]), "index.html"),
      "",
    )
  assert string.contains(html, "Unavailable")
    && string.contains(html, "&lt;error&gt;")
    && string.contains(html, "&lt;log&gt;")
}

fn obj(fields) {
  v.Object(fields)
}

fn passing(name) {
  obj([
    #("name", v.Text(name)),
    #("status", v.Text("pass")),
    #("ms", v.Float(1.25)),
    #("detail", v.Null),
  ])
}

fn failing(name, message) {
  passing(name)
  |> v.set("status", v.Text("fail"))
  |> v.set("detail", obj([#("message", v.Text(message))]))
}

fn coverage(source, text, lines: List(#(Int, Int))) {
  obj([
    #("source", v.Text(source)),
    #("text", v.Text(text)),
    #(
      "lines",
      obj(list.map(lines, fn(p) { #(int.to_string(p.0), v.Int(p.1)) })),
    ),
  ])
}

fn suite(target, tests, modules) {
  obj([
    #("schema", v.Int(2)),
    #("target", v.Text(target)),
    #("package", v.Text("<fixture>")),
    #("duration", v.Int(10)),
    #("coverageEnabled", v.Bool(True)),
    #("tests", v.Array(tests)),
    #("coverage", v.Array(modules)),
  ])
}

fn run(target, data, code) {
  obj([
    #("target", v.Text(target)),
    #("data", data),
    #("code", v.Int(code)),
    #("error", v.Null),
  ])
}
