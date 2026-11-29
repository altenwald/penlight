"""Verify lexical contexts, escaping and source preservation in the HTML highlighter."""
from html.parser import HTMLParser
from pathlib import Path
import subprocess

class Source(HTMLParser):
    def __init__(self):
        super().__init__()
        self.text = []
        self.stack = []
        self.classes = []
    def handle_starttag(self, tag, attrs):
        assert tag == 'span', tag
        assert not self.stack, 'Nested token markup'
        self.stack.append(tag)
        self.classes.append(dict(attrs)['class'])
    def handle_endtag(self, tag):
        assert self.stack.pop() == tag
    def handle_data(self, data):
        self.text.append(data)

source = '''//// Unicode café, λ and <script> in a comment
pub fn greet() -> String {
  let text = "first line // not a comment
second line <script>& \\\"quoted\\\""
  // "not a string"
  let count = 0xff + 1_000
  text
}
'''
root = Path(__file__).resolve().parents[2]
for target in ['erlang', 'javascript']:
    output = subprocess.check_output(['gleam', 'run', '--target', target, '-m', 'highlight_probe'], cwd=root, text=True)
    parser = Source(); parser.feed(output)
    assert ''.join(parser.text) == source
    assert not parser.stack
    for line in output.split('\n'):
        single = Source(); single.feed(line); assert not single.stack
    assert output.count("class='syn-string'") == 2
    assert output.count("class='syn-comment'") == 2
    assert {'syn-keyword', 'syn-function', 'syn-type', 'syn-number'} <= set(parser.classes)
    assert '<script>' not in output
    print('Highlighter verified: multiline strings, escaped quotes, comments, Unicode, HTML safety, balanced spans, exact source preservation.')
