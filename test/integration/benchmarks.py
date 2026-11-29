"""Benchmark protocol checks without machine-specific speed thresholds."""
import json
import math
import statistics
import subprocess
import tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
for target in ('erlang','javascript'):
    with tempfile.TemporaryDirectory(prefix='penlight-bench-') as temp:
        p=Path(temp);(p/'src').mkdir();(p/'test').mkdir()
        (p/'gleam.toml').write_text(f'name = "bench_fixture"\nversion = "0.1.0"\n[javascript]\nsource_maps = true\n[dependencies]\npenlight = {{ path = "{ROOT}" }}\ngleam_stdlib = ">= 1.0.0 and < 2.0.0"\n')
        (p/'src/probe.erl').write_text('-module(probe).\n-export([mark/1]).\nmark(S) -> ok=file:write_file("events",[S,"\\n"],[append]),nil.\n')
        (p/'src/probe.mjs').write_text("import fs from 'node:fs'; export const mark=s=>{fs.appendFileSync('events',s+'\\n');};")
        (p/'src/bench_fixture.gleam').write_text('''import gleam/list
import penlight/benchmark as bench
import penlight/benchmark/types.{Unit}
@external(erlang,"probe","mark")
@external(javascript,"./probe.mjs","mark")
fn mark(text: String) -> Nil
pub fn main() {
  bench.run([bench.with_setup("corpus",fn(){mark("setup") [1,2,3]},fn(input){mark("work") list.reverse(input)},fn(_){mark("cleanup")}) |> bench.operations(3) |> bench.units([Unit("bytes",30.0)]) |> bench.workload("corpus-v1")])
}
''')
        def run(args=(),code=0,module='bench_fixture'):
            r=subprocess.run(['gleam','run','--target',target,'-m',module,'--',*args],cwd=p,text=True,capture_output=True,timeout=120)
            assert r.returncode==code,(args,r.returncode,r.stdout,r.stderr)
            return r.stdout+r.stderr
        options=['--samples','3','--warmup-ms','1','--sample-ms','1','--max-case-ms','5000','--environment','integration']
        run(['--check'])
        assert (p/'events').read_text().splitlines()==['setup','work','cleanup']
        (p/'events').unlink()
        run([*options,'--output','baseline.json','--html','baseline.html','--label','<baseline>'])
        baseline=(p/'baseline.json').read_bytes();data=json.loads(baseline)
        assert data['schema']==1 and data['mode']=='benchmark'
        assert data['environment']['target']==target
        c=data['cases'][0];assert len(c['samples'])==3
        batches=c['pilot']+c['warmup']+c['calibration']+c['samples']
        events=(p/'events').read_text().splitlines()
        assert events[0]=='setup' and events[-1]=='cleanup'
        assert events.count('setup')==events.count('cleanup')==1
        assert events.count('work')==sum(s['iterations'] for s in batches)
        normalized=[s['elapsed_ms']*1e6/s['iterations']/3 for s in c['samples']]
        assert math.isclose(c['statistics']['median_ns'],statistics.median(normalized),rel_tol=1e-10)
        assert math.isclose(c['statistics']['mean_ns'],statistics.mean(normalized),rel_tol=1e-10)
        assert math.isclose(c['operations_per_second'],1e9/statistics.median(normalized),rel_tol=1e-10)
        html=(p/'baseline.html').read_text();assert '&lt;baseline&gt;' in html and '<baseline>' not in html and 'Raw observations' in html
        before=(p/'events').read_bytes()
        run([*options,'--output','baseline.json'],code=2)
        assert (p/'baseline.json').read_bytes()==baseline and (p/'events').read_bytes()==before
        out=run([*options,'--baseline','baseline.json','--output','current.json','--label','new'])
        assert 'Historical comparison' in out and 'incompatible' not in out
        assert (p/'baseline.json').read_bytes()==baseline
        before=(p/'events').read_bytes()
        out=run(['--compare','baseline.json','current.json','--html','comparison.html'],module='penlight/benchmark')
        assert 'Historical comparison' in out and (p/'events').read_bytes()==before
        modified=json.loads(baseline);modified['environment']['runtime']='different'
        (p/'other.json').write_text(json.dumps(modified))
        assert 'incompatible' in run(['--compare','baseline.json','other.json'],module='penlight/benchmark')
        modified=json.loads(baseline);modified['cases'][0]['samples'][0]['iterations']=0
        (p/'invalid.json').write_text(json.dumps(modified))
        run(['--compare','invalid.json','current.json'],module='penlight/benchmark',code=2)
        run(['--samples','1'],code=2)
        run(['--check','--output','should-not-exist.json'],code=2)
        assert not (p/'should-not-exist.json').exists()
        (p/'src/failed.gleam').write_text('''import penlight/benchmark as bench
@external(erlang,"probe","mark")
@external(javascript,"./probe.mjs","mark")
fn mark(text: String) -> Nil
pub fn main() { bench.run([bench.with_setup("failure",fn(){mark("setup") Nil},fn(_){mark("fail") panic as "broken callback"},fn(_){mark("cleanup")})]) }
''')
        (p/'events').unlink()
        assert 'broken callback' in run(options,code=1,module='failed')
        assert (p/'events').read_text().splitlines()==['setup','fail','cleanup']
        if target=='javascript':
            (p/'src/async_probe.mjs').write_text("export const value=()=>Promise.resolve(1);")
            (p/'src/async_bench.gleam').write_text('''import penlight/benchmark as bench
@external(javascript,"./async_probe.mjs","value")
fn value() -> Int
pub fn main() { bench.run([bench.new("async",value)]) }
''')
            assert 'must be synchronous' in run(options,code=1,module='async_bench')
        (p/'test/coverage_test.gleam').write_text('''import gleam/string
import penlight/benchmark as bench
pub fn blocked_test() {
  let assert Error(message)=bench.measure([bench.new("blocked",fn(){1})],bench.defaults())
  assert string.contains(message,"coverage")
}
''')
        run(['--coverage','--filter','blocked_test','--no-color'],module='penlight')
        print(target,'benchmarks passed: setup/cleanup, raw batches, normalization, JSON/HTML, immutable baselines, offline comparison, compatibility, errors, coverage isolation')
