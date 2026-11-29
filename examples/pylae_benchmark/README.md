# Pylae lexer/parser benchmark

This adapter uses the corpus from `pylae/benchmarks/src/pylae_bench.gleam`.
It expects sibling `penlight` and `pylae` checkouts; adjust the Pylae path in
`gleam.toml` if necessary. It does not modify Pylae's existing benchmark project.

```sh
# Run from this directory.
gleam run -- --check
gleam run -- --output runs/main.json --html runs/main.html --label main --revision "$(git -C ../../../pylae rev-parse HEAD)" --environment local-default
gleam run -- --baseline runs/main.json --output runs/change.json --html runs/change.html --environment local-default
```

One lexer callback processes the original 20-statement corpus, one parser callback
the original 10-statement corpus. Context, byte counts and token counts are prepared
before timing. Both callbacks assert successful results and return them to the sink.
Penlight reports per-statement time and statements/s; the lexer additionally reports
tokens/s and decimal MB/s. The work counts are declared by this example; Penlight
does not count tokens or statements. Corpus identity is versioned with `workload`;
update it when inputs or their interpretation change.

This example was verified on Erlang. The current Pylae lexer/parser require
Erlang-only externals and cannot compile for Node. The benchmark engine itself is
verified on Node with `../benchmark_demo` and consumer integration tests.

The older single aggregate measurement (20,000 repetitions) used a different
measurement method and cannot be treated as a Penlight schema-1 baseline.
