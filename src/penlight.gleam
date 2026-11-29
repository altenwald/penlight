//// Penlight's portable runner. Runtime adapters supply observations; Gleam owns
//// configuration, reporting, comparison, terminal output and exit policy.

import gleam/io
import gleam/list
import gleam/result
import penlight/internal/compare
import penlight/internal/config
import penlight/internal/model
import penlight/internal/report
import penlight/internal/runner
import penlight/internal/runtime as rt
import penlight/internal/terminal
import penlight/internal/value as v

fn failed(message: String) {
  io.println("Penlight could not complete: " <> message)
  rt.exit_code(2)
}

fn options(args) {
  use #(path, explicit) <- result.try(config.file(args))
  use contents <- result.try(case path {
    "" -> Ok("{}")
    _ ->
      case !explicit && !rt.exists(path) {
        True -> Ok("{}")
        False -> rt.read(path)
      }
  })
  config.parse(args, contents, rt.color())
}

pub fn main() {
  let args = rt.args()
  case list.contains(args, "--help") {
    True -> io.println(config.help)
    False ->
      case options(args) {
        Error(e) -> failed(e)
        Ok(c) ->
          case c.compare {
            True -> compare.run(c, failed)
            False -> {
              io.println(
                "\n"
                <> terminal.paint("  ✦ PENLIGHT", "1;38;5;221", c.color)
                <> "\n  Run tests. Illuminate coverage.\n",
              )
              runner.run(
                c,
                fn(data) {
                  let written = case c.json {
                    "" -> Ok(Nil)
                    path -> rt.write(path, v.encode(data))
                  }
                  let written =
                    written
                    |> result.try(fn(_) {
                      case c.html {
                        "" -> Ok(Nil)
                        path -> report.write(path, data)
                      }
                    })
                  terminal.suite(data, c)
                  case c.html {
                    "" -> Nil
                    path -> io.println("  HTML → " <> path)
                  }
                  case c.tui {
                    True -> terminal.browse(v.array(data, "coverage"), False)
                    False -> Nil
                  }
                  case written {
                    Error(e) -> failed(e)
                    Ok(_) -> rt.exit_code(model.code(data, c.minimum))
                  }
                },
                failed,
              )
            }
          }
      }
  }
}
