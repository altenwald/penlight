//// A single lexical highlighter for both report backends.

import gleam/list
import gleam/string

pub fn escape(text: String) -> String {
  text
  |> string.replace("&", "&amp;")
  |> string.replace("<", "&lt;")
  |> string.replace(">", "&gt;")
  |> string.replace("\"", "&quot;")
  |> string.replace("'", "&#39;")
}

pub fn render(text: String) -> String {
  scan(string.to_graphemes(text), []) |> list.reverse |> string.concat
}

pub fn lines(text: String) -> List(String) {
  string.split(render(text), "\n")
}

fn letter(c) {
  string.contains("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ", c)
  || c == "_"
}

fn digit(c) {
  string.contains("0123456789", c)
}

fn take(chars, predicate, acc) {
  case chars {
    [c, ..rest] ->
      case predicate(c) {
        True -> take(rest, predicate, [c, ..acc])
        False -> #(list.reverse(acc) |> string.concat, chars)
      }
    [] -> #(list.reverse(acc) |> string.concat, [])
  }
}

fn quoted(chars, acc) {
  case chars {
    ["\\", c, ..rest] -> quoted(rest, [c, "\\", ..acc])
    ["\"", ..rest] -> #(list.reverse(["\"", ..acc]) |> string.concat, rest)
    [c, ..rest] -> quoted(rest, [c, ..acc])
    [] -> #(list.reverse(acc) |> string.concat, [])
  }
}

fn span(text, cls) {
  case cls {
    "" -> escape(text)
    _ ->
      text
      |> string.split("\n")
      |> list.map(fn(line) {
        "<span class='syn-" <> cls <> "'>" <> escape(line) <> "</span>"
      })
      |> string.join("\n")
  }
}

fn scan(chars, acc) {
  case chars {
    [] -> acc
    ["/", "/", ..rest] -> {
      let #(s, rest) = take(rest, fn(c) { c != "\n" }, [])
      scan(rest, [span("//" <> s, "comment"), ..acc])
    }
    ["\"", ..rest] -> {
      let #(s, rest) = quoted(rest, ["\""])
      scan(rest, [span(s, "string"), ..acc])
    }
    ["@", ..rest] -> {
      let #(s, rest) = take(rest, letter, [])
      scan(rest, [span("@" <> s, "attribute"), ..acc])
    }
    [c, ..rest] ->
      case digit(c), letter(c) {
        True, _ -> {
          let #(s, rest) =
            take(rest, fn(x) { digit(x) || letter(x) || x == "." }, [])
          scan(rest, [span(c <> s, "number"), ..acc])
        }
        _, True -> {
          let #(s, rest) = take(rest, fn(x) { letter(x) || digit(x) }, [])
          let token = c <> s
          let cls = case
            list.contains(
              [
                "as",
                "assert",
                "case",
                "const",
                "echo",
                "fn",
                "if",
                "import",
                "let",
                "opaque",
                "panic",
                "pub",
                "todo",
                "type",
                "use",
              ],
              token,
            )
          {
            True -> "keyword"
            False ->
              case string.contains("ABCDEFGHIJKLMNOPQRSTUVWXYZ", c) {
                True -> "type"
                False ->
                  case
                    list.drop_while(rest, fn(x) {
                      x == " " || x == "\n" || x == "\t"
                    })
                  {
                    ["(", ..] -> "function"
                    _ -> ""
                  }
              }
          }
          scan(rest, [span(token, cls), ..acc])
        }
        _, _ -> scan(rest, [escape(c), ..acc])
      }
  }
}
