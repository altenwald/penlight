//// Operating-system primitives. All decisions and presentation live in Gleam.

@external(erlang, "penlight_runtime", "args")
@external(javascript, "../../penlight_runtime.mjs", "args")
pub fn args() -> List(String)

@external(erlang, "penlight_runtime", "color")
@external(javascript, "../../penlight_runtime.mjs", "color")
pub fn color() -> Bool

@external(erlang, "penlight_runtime", "read")
@external(javascript, "../../penlight_runtime.mjs", "read")
pub fn read(path: String) -> Result(String, String)

@external(erlang, "penlight_runtime", "write")
@external(javascript, "../../penlight_runtime.mjs", "write")
pub fn write(path: String, text: String) -> Result(Nil, String)

@external(erlang, "penlight_runtime", "exists")
@external(javascript, "../../penlight_runtime.mjs", "exists")
pub fn exists(path: String) -> Bool

@external(erlang, "penlight_runtime", "basename")
@external(javascript, "../../penlight_runtime.mjs", "basename")
pub fn basename(path: String) -> String

@external(erlang, "penlight_runtime", "exit_code")
@external(javascript, "../../penlight_runtime.mjs", "exit_code")
pub fn exit_code(code: Int) -> Nil

@external(erlang, "penlight_runtime", "input")
@external(javascript, "../../penlight_runtime.mjs", "input")
pub fn input(prompt: String) -> String

@external(erlang, "penlight_runtime", "temporary")
@external(javascript, "../../penlight_runtime.mjs", "temporary")
pub fn temporary() -> String

@external(erlang, "penlight_runtime", "remove")
@external(javascript, "../../penlight_runtime.mjs", "remove")
pub fn remove(path: String) -> Nil

@external(erlang, "penlight_runtime", "assets")
@external(javascript, "../../penlight_runtime.mjs", "assets")
pub fn assets(directory: String) -> Result(Nil, String)

@external(erlang, "penlight_runtime", "command")
@external(javascript, "../../penlight_runtime.mjs", "command")
pub fn command(args: List(String), done: fn(Int, String) -> Nil) -> Nil

/// An opaque handle to native instrumentation and compiled modules.
pub type Session

@external(erlang, "penlight_ffi", "prepare")
@external(javascript, "../../penlight_node.mjs", "prepare")
pub fn prepare(
  package: String,
  coverage: Bool,
  discovery_timeout: Int,
  ready: fn(Session, String) -> Nil,
  failed: fn(String) -> Nil,
) -> Nil

@external(erlang, "penlight_ffi", "run_test")
@external(javascript, "../../penlight_node.mjs", "run_test")
pub fn run_test(
  session: Session,
  descriptor: String,
  timeout: Int,
  done: fn(String) -> Nil,
  failed: fn(String) -> Nil,
) -> Nil

@external(erlang, "penlight_ffi", "finish")
@external(javascript, "../../penlight_node.mjs", "finish")
pub fn finish(session: Session) -> Result(String, String)

@external(erlang, "penlight_ffi", "close")
@external(javascript, "../../penlight_node.mjs", "close")
pub fn close(session: Session) -> Nil

@external(erlang, "penlight_runtime", "now")
@external(javascript, "../../penlight_runtime.mjs", "now")
pub fn now() -> Float

@target(erlang)
pub const target = "erlang"

@target(javascript)
pub const target = "javascript"
