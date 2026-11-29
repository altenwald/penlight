"""Compare the same suite on OTP and Node, including divergent behaviours."""
from pathlib import Path
import json, subprocess, tempfile
ROOT=Path(__file__).resolve().parents[2]
def run(p,args=(),code=0,stdin=None,target='erlang'):
    result=subprocess.run(['gleam','run','--target',target,'-m','penlight','--','--compare','--no-color','--coverage','--html','coverage/index.html',*args],cwd=p,input=stdin,text=True,capture_output=True,timeout=120)
    assert result.returncode==code,(result.returncode,result.stdout,result.stderr)
    return result.stdout+result.stderr
with tempfile.TemporaryDirectory(prefix='penlight-compare-') as temp:
    p=Path(temp);(p/'src').mkdir();(p/'test').mkdir()
    (p/'gleam.toml').write_text(f'name = "compare_fixture"\nversion = "0.1.0"\n[javascript]\nsource_maps = true\n[dependencies]\npenlight = {{ path = "{ROOT}" }}\n')
    (p/'src/compare_fixture.gleam').write_text('''@external(erlang, "backend", "flag")
@external(javascript, "./backend.mjs", "flag")
pub fn flag() -> Bool
pub fn choice(flag: Bool) -> Int {
  case flag {
    True -> 10
    False -> 20
  }
}
''')
    (p/'src/backend.erl').write_text('-module(backend).\n-export([flag/0]).\nflag() -> true.\n')
    (p/'src/backend.mjs').write_text('export const flag = () => false;\n')
    (p/'test/compare_fixture_test.gleam').write_text('''import compare_fixture

pub fn same_test() { assert compare_fixture.choice(True) == 10 }
pub fn different_test() { assert compare_fixture.flag() }
pub fn same_failure_test() { let actual = 1 assert actual == 2 }
pub fn diagnostic_difference_test() { assert compare_fixture.choice(compare_fixture.flag()) == 99 }
pub fn coverage_test() { assert compare_fixture.choice(compare_fixture.flag()) > 0 }
''')
    def model():return json.loads((p/'coverage/index.html_files/comparison.json').read_text())
    out=run(p,['--filter','same_test']);m=model()
    assert m['differentTests']==0 and all(r['code']==0 for r in m['runs'])
    assert "class='compare-count" in (p/'coverage/index.html_files/module-1.html').read_text()
    assert '<details' not in (p/'coverage/index.html_files/tests-1.html').read_text()
    out=run(p,['--filter','different_test'],1);m=model()
    assert m['differentTests']==1 and [r['code'] for r in m['runs']]==[0,1]
    assert m['tests'][0]['erlang']['status']=='pass' and m['tests'][0]['javascript']['status']=='fail'
    assert 'test/compare_fixture_test.gleam:4' in (p/'coverage/index.html_files/tests-1.html').read_text()
    out=run(p,['--filter','same_failure_test'],1);m=model()
    assert m['differentTests']==0 and all(r['code']==1 for r in m['runs'])
    out=run(p,['--filter','diagnostic_difference_test'],1);m=model()
    assert m['diagnosticDifferences']==1 and m['differentTests']==0,m
    out=run(p,['--filter','coverage_test']);m=model()
    assert m['differentTests']==0 and set(m['modules'][0]['coverageDifferent'])=={6,7},m['modules']
    run(p,['--filter','same_test','--min-coverage','0.0000001'])
    out=run(p,['--filter','same_test','--min-coverage','100'],1)
    assert all(r['code']==1 for r in model()['runs'])
    # The Erlang entry point forwards terminal input to the Node coordinator.
    out=run(p,['--filter','same_test','--tui'],stdin='1\nd\nb\nq\n')
    assert 'COMPARISON EXPLORER' in out and 'True -> 10' in out,out
    # The Node entry point and custom report paths use the same orchestration.
    run(p,['--filter','same_test','--html','custom report.html','--json','combined.json'],target='javascript')
    assert json.loads((p/'combined.json').read_text())['mode']=='compare'
    assert '../custom%20report.html' in (p/'custom report.html_files/module-1.html').read_text()
    tests=p/'test/compare_fixture_test.gleam'
    tests.write_text(tests.read_text()+'\n@target(javascript)\npub fn node_only_test() { Nil }\n')
    run(p,code=1)
    exclusive=next(t for t in model()['tests'] if t['name'].endswith('node_only_test'))
    assert 'erlang' not in exclusive and exclusive['javascript']['status']=='pass' and exclusive['different']
    # A failed backend must not prevent the other run or reuse old results.
    config=p/'gleam.toml';config.write_text(config.read_text().replace('source_maps = true','source_maps = false'))
    out=run(p,['--filter','same_test'],2);m=model()
    assert m['runs'][0]['code']==0 and m['runs'][1]['code']==2 and m['runs'][1]['data'] is None
    assert 'Unavailable' in (p/'coverage/index.html').read_text()
    print('Comparison verified: both entry points, equal/divergent outcomes, both failing, different coverage, thresholds, TUI input, custom paths, JSON export, backend failure without stale results.')
