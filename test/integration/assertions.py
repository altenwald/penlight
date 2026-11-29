"""Native compiler diagnostics must survive terminal, HTML and JSON on both targets."""
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
SOURCE = '''import gleam/string
//// Unicode before compiler byte spans: café λ 🌟.
fn identity(value) { value }
fn helper() {
  let actual = identity("<script>bad</script>")
  let expected = "wanted"
  assert actual == expected as "Custom <message>"
}
pub fn equality_test() { helper() }
pub fn comparison_test() { let n = identity(3) assert n > 10 }
pub fn call_test() {
  let text = "café"
  assert string.contains(text, "missing")
}
pub fn boolean_test() { let flag = identity(False) assert flag }
pub fn pattern_test() {
  let result = identity(Error("<bad>"))
  let assert Ok(value) = result as "Expected success"
  value
}
pub fn multiline_test() {
  let left = identity([1, 2])
  assert left == [
    1,
    3,
  ]
}
pub fn panic_test() { panic as "plain panic" }
pub fn function_test() { let f = identity(fn(x) { x }) assert f == fn(x) { x } }
pub fn passing_test() {
  let assert Ok(value) = identity(Ok(42))
  assert value == 42
}
'''
with tempfile.TemporaryDirectory(prefix="penlight-assertions-") as folder:
    p = Path(folder)
    (p / 'src').mkdir(); (p / 'test').mkdir()
    (p / 'gleam.toml').write_text(f'name = "assertions_fixture"\nversion = "0.1.0"\n[javascript]\nsource_maps = true\n[dependencies]\npenlight = {{ path = "{ROOT}" }}\n')
    (p / 'src/fixture.gleam').write_text('pub fn value() { 1 }')
    (p / 'test/native_test.gleam').write_text(SOURCE)
    for target in ('erlang', 'javascript'):
        r = subprocess.run(['gleam', 'run', '--target', target, '-m', 'penlight', '--', '--no-color', '--coverage', '--html', 'coverage/index.html', '--json', 'results.json'], cwd=p, text=True, capture_output=True, timeout=120)
        assert r.returncode == 1, (target, r.stdout, r.stderr)
        assert (p / 'results.json').exists(), (r.stdout, r.stderr)
        data = json.loads((p / 'results.json').read_text())
        assert data['schema'] == 2
        tests = {t['name'].split('.')[-1]: t for t in data['tests']}
        assert tests['passing_test']['status'] == 'pass'
        def detail(name): return tests[name + '_test']['detail']
        def values(name): return {v['label']: v['value'] for v in detail(name)['values']}
        eq = detail('equality')
        assert eq['kind'] == 'assert' and eq['operator'] == '=='
        assert eq['line'] == SOURCE.splitlines().index('  assert actual == expected as "Custom <message>"') + 1
        assert eq['snippet'] == 'assert actual == expected', eq
        assert values('equality') == {'left': '"<script>bad</script>"', 'right': '"wanted"'}
        assert values('comparison') == {'left': '3', 'right': '10'}
        assert values('call') == {'argument 0': '"café"', 'argument 1': '"missing"'}
        assert values('boolean') == {'value': 'False'}
        assert detail('pattern')['kind'] == 'let_assert'
        assert values('pattern') == {'unmatched': 'Error("<bad>")'}
        assert '\n' in detail('multiline')['snippet'] and '3,' in detail('multiline')['snippet']
        assert 'values' in detail('function')  # Functions must be printable/JSON-safe.
        assert detail('panic')['message'] == 'plain panic'
        html = (p / 'coverage/index.html_files/tests-1.html').read_text()
        for text in ('left:', 'right:', 'argument 0:', 'unmatched:', 'Custom <message>', 'Expected success'):
            assert text in r.stdout, (target, text, r.stdout)
        for text in ('&lt;script&gt;', '&lt;message&gt;', 'argument 0', 'unmatched'):
            assert text in html, (target, text)
        assert '<script>bad</script>' not in html
        print(target, 'native assertion diagnostics passed')
