//// Only native capabilities needed by the portable benchmark engine.

@external(erlang, "penlight_benchmark", "consume")
@external(javascript, "../../penlight_benchmark.mjs", "consume")
pub fn consume(value: a) -> Nil

@external(erlang, "penlight_benchmark", "available")
@external(javascript, "../../penlight_benchmark.mjs", "available")
pub fn available() -> Bool

@external(erlang, "penlight_benchmark", "metadata")
@external(javascript, "../../penlight_benchmark.mjs", "metadata")
pub fn metadata() -> List(#(String, String))

@external(erlang, "penlight_benchmark", "timestamp")
@external(javascript, "../../penlight_benchmark.mjs", "timestamp")
pub fn timestamp() -> String

@external(erlang, "penlight_benchmark", "save_new")
@external(javascript, "../../penlight_benchmark.mjs", "save_new")
pub fn save_new(path: String, contents: String) -> Result(Nil, String)
