"""End-to-end checks against an independent consumer project (Python stdlib only)."""
import os, pathlib, subprocess, tempfile, re
from html import unescape
TARGET = os.environ.get("PENLIGHT_TARGET", "erlang")
ROOT = pathlib.Path(__file__).resolve().parents[2]
def run(cwd, args, expected=0, stdin=None):
    result = subprocess.run(['gleam', 'run', '--target', TARGET, '-m', 'penlight', '--', '--no-color','--coverage','--html','coverage/index.html', *args], cwd=cwd, text=True, input=stdin, capture_output=True)
    assert result.returncode == expected, (args, result.returncode, result.stdout, result.stderr)
    return result.stdout + result.stderr
with tempfile.TemporaryDirectory(prefix='penlight-integration-') as temp:
    p = pathlib.Path(temp)
    (p/'src').mkdir(); (p/'test').mkdir()
    (p/'gleam.toml').write_text(f'name = "fixture"\nversion = "0.1.0"\ntarget = "{TARGET}"\n[dependencies]\npenlight = {{ path = "{ROOT}" }}\n[javascript]\nsource_maps = true\n')
    (p/'src/fixture.gleam').write_text('pub fn branch(x: Bool) -> Int {\n  case x {\n    True -> 10\n    False -> 20\n  }\n}\n')
    (p/'test/fixture_test.gleam').write_text('''import fixture

pub fn branch_test() { assert fixture.branch(True) == 10 }
pub fn fail_test() { let actual = "<script>alert(1)</script>" assert actual == "expected" }
@external(erlang, "timer", "sleep")
@external(javascript, "./sleep.mjs", "sleep")
fn sleep(ms: Int) -> Nil
pub fn slow_test() { sleep(200) }
fn helper() { let actual = 1 assert actual == 2 }
pub fn helper_failure_test() { helper() }
pub fn panic_failure_test() { panic as "Native panic" }
pub fn guarded_test() {
  let x = 2
  case x { n if n > 1 -> { assert n == 2 } _ -> panic as "guard failed" }
}
''')
    (p/'test/sleep.mjs').write_text('export function sleep(ms) { const end = Date.now() + ms; while(Date.now() < end) {} }')
    def location(marker):
        number=next(i for i,line in enumerate((p/'test/fixture_test.gleam').read_text().splitlines(),1) if marker in line)
        return f'test/fixture_test.gleam:{number}'
    out=run(p,['--filter','branch_test'])
    assert '1 passed' in out and 'uncovered: 4' in out, out
    html=(p/'coverage/index.html').read_text()
    assert "class='line uncovered'" not in html
    module_html=(p/'coverage/index.html_files/module-1.html').read_text()
    assert "class='line uncovered'" in module_html and 'False -> 20' in unescape(re.sub('<[^>]+>', '', module_html))
    assert "class='syn-keyword'" in module_html and "class='syn-type'" in module_html and "class='syn-number'" in module_html
    assert (p/'coverage/index.html_files/report.css').exists()
    assert (p/'coverage/index.html_files/report.js').exists()
    passed_html=(p/'coverage/index.html_files/tests-1.html').read_text()
    assert "<div class='test pass'>" in passed_html and '<details' not in passed_html
    out=run(p,['--filter','fail_test'],1)
    html=(p/'coverage/index.html_files/tests-1.html').read_text()
    assert "<details class='test fail' open>" in html
    assert location('pub fn fail_test') in out
    assert location('pub fn fail_test') in html
    assert '_gleam_artefacts' not in html and 'penlight_ffi' not in html
    assert "class='assertion-value'" in html and "<dt>left</dt>" in html
    assert 'right:' in out and '&lt;script&gt;' in html and '<script>alert(1)</script>' not in html
    out=run(p,['--filter','slow_test','--timeout','10'],1)
    assert 'timed out after 10 ms' in out, out
    helper_out=run(p,['--filter','helper_failure_test'],1)
    assert location('fn helper()') in helper_out, helper_out
    panic_out=run(p,['--filter','panic_failure_test'],1)
    assert location('pub fn panic_failure_test') in panic_out and 'Native panic' in panic_out, panic_out
    run(p,['--filter','guarded_test'])
    run(p,['--filter','branch_test','--min-coverage','100'],1)
    run(p,['--filter','not_found'],2)
    run(p,['--timeout','-1'],2)
    run(p,['--unknown'],2)
    out=run(p,['--filter','branch_test','--tui'],stdin='1\nm\nb\nq\n')
    assert 'COVERAGE EXPLORER' in out and 'False -> 20' in out, out
    # Large test suites paginate; unrelated source bodies stay on their own pages.
    (p/'src/other.gleam').write_text('pub fn marker() { "UNIQUE_OTHER_SOURCE" }')
    test_file=p/'test/fixture_test.gleam'
    test_file.write_text(test_file.read_text()+"\n"+"\n".join(f'pub fn generated_{i}_test() {{ Nil }}' for i in range(205)))
    run(p,['--filter','generated_','--html','custom report.html'])
    assets=p/'custom report.html_files'
    assert len(list(assets.glob('tests-*.html')))==3
    assert (assets/'tests-1.html').read_text().count("<div class='test pass'")==100
    assert (assets/'tests-3.html').read_text().count("<div class='test pass'")==5
    assert 'UNIQUE_OTHER_SOURCE' not in (p/'custom report.html').read_text()
    assert 'UNIQUE_OTHER_SOURCE' not in (assets/'module-1.html').read_text()
    assert 'UNIQUE_OTHER_SOURCE' in (assets/'module-2.html').read_text()
    assert '../custom%20report.html' in (assets/'module-1.html').read_text()
    print('Integration scenarios passed: multipage structure, syntax highlighting, shared assets, pagination (205 tests), module isolation, custom paths; 8 runner scenarios passed: coverage, failure/escaping, timeout, threshold, empty selection, invalid timeout, unknown option, TUI navigation.')
