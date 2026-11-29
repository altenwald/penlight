import gleam/io
import penlight/internal/highlight

pub fn main() {
  io.print(highlight.render(
    "//// Unicode café, λ and <script> in a comment\npub fn greet() -> String {\n  let text = \"first line // not a comment\nsecond line <script>& \\\"quoted\\\"\"\n  // \"not a string\"\n  let count = 0xff + 1_000\n  text\n}\n",
  ))
}
