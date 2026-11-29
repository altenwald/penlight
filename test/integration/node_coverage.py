"""Verify V8 coverage against original Gleam lines, including untouched modules."""
from pathlib import Path
import re
import subprocess
import tempfile
ROOT=Path(__file__).resolve().parents[2]
def run(p, name, expected=0):
    r=subprocess.run(['gleam','run','--target','javascript','-m','penlight','--','--no-color','--coverage','--html','coverage/index.html','--filter',name],cwd=p,text=True,capture_output=True)
    assert r.returncode==expected,(r.stdout,r.stderr)
    return r.stdout+r.stderr

def counts(p, module=1):
    html=(p/f'coverage/index.html_files/module-{module}.html').read_text()
    return {int(line):int(count) for line,count in re.findall(r"class='lineno'[^>]*>(\d+)</a><span class='count'>(\d+)</span>",html)}

with tempfile.TemporaryDirectory(prefix='penlight-node-maps-') as folder:
    p=Path(folder);(p/'src/deep').mkdir(parents=True);(p/'test/deep').mkdir(parents=True)
    config=f'name = "mapping_fixture"\nversion = "0.1.0"\ntarget = "javascript"\n[javascript]\nsource_maps = true\n[dependencies]\npenlight = {{ path = "{ROOT}" }}\n'
    (p/'gleam.toml').write_text(config)
    source='''//// Unicode λ, café, and a comment that must not count as code.
pub fn choose(flag: Bool) -> Int {
  case flag {
    True -> 10
    False -> 20
  }
}
pub fn untouched() -> Int {
  999
}
pub fn twice() -> Int {
  let a = choose(True)
  let b = choose(True)
  a + b
}
'''
    (p/'src/deep/math.gleam').write_text(source)
    (p/'src/unused.gleam').write_text('pub fn ignored() -> Int {\n  42\n}\n')
    (p/'test/deep/math_test.gleam').write_text('''import deep/math

pub fn single_test() { assert math.choose(True) == 10 }
pub fn twice_test() { assert math.twice() == 20 }
pub fn bad_test() { assert math.choose(True) == 99 }
''')
    out=run(p,'single_test'); c=counts(p)
    assert c[4]==1 and c[5]==0 and c[9]==0,c
    assert 1 not in c and 2 not in c and 6 not in c and 7 not in c,c
    assert counts(p,2)=={2:0},counts(p,2)
    out=run(p,'twice_test'); c=counts(p)
    assert c[4]==2 and c[5]==0,c
    assert c[12]==1 and c[13]==1 and c[14]==1,c
    out=run(p,'bad_test',1)
    assert 'test/deep/math_test.gleam:5' in out and 'right: 99' in out and 'left: 10' in out,out
    assert (p/'src/deep/math.gleam').read_text()==source
    (p/'gleam.toml').write_text(config.replace('source_maps = true','source_maps = false'))
    out=run(p,'single_test',2)
    assert 'source_maps = true' in out,out
    print('Node mapping checks passed: nested modules, exact Gleam line counts, uncalled branches/functions/modules, repeated calls, comments excluded, Unicode, error call sites, missing-map error, source unchanged.')
