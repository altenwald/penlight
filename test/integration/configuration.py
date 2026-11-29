"""Configuration precedence and truly optional instrumentation/reports on both runtimes."""
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory(prefix='penlight-config-') as folder:
    p = Path(folder)
    (p/'src').mkdir(); (p/'test').mkdir()
    config = f'name = "config_fixture"\nversion = "0.1.0"\n[javascript]\nsource_maps = false\n[dependencies]\npenlight = {{ path = "{ROOT}" }}\n'
    (p/'gleam.toml').write_text(config)
    (p/'src/fixture.gleam').write_text('pub fn choose(flag) { case flag { True -> 1 False -> 2 } }')
    (p/'test/fixture_test.gleam').write_text('''import fixture
@external(erlang, "probe", "active")
@external(javascript, "./probe.mjs", "active")
fn active() -> Bool
pub fn plain_test() { assert !active() assert fixture.choose(True) == 1 }
pub fn covered_test() { assert active() assert fixture.choose(True) == 1 }
pub fn fail_test() { assert fixture.choose(True) == 9 as "native failure" }
''')
    (p/'test/probe.erl').write_text('-module(probe).\n-export([active/0]).\nactive() -> whereis(cover_server) =/= undefined.\n')
    (p/'test/probe.mjs').write_text("export function active() { return false; }\n")
    # Node profiler activation is checked separately at the worker boundary below.
    for target in ('erlang', 'javascript'):
        def run(args=(), code=0):
            r = subprocess.run(['gleam','run','--target',target,'-m','penlight','--','--no-color',*args],cwd=p,text=True,capture_output=True,timeout=120)
            assert r.returncode == code,(target,args,r.returncode,r.stdout,r.stderr)
            return r.stdout+r.stderr
        settings=p/'penlight.json'
        settings.unlink(missing_ok=True)
        out=run(['--filter','plain_test','--json','plain.json'])
        data=json.loads((p/'plain.json').read_text())
        assert data['coverageEnabled'] is False and data['coverage']==[]
        assert '100.0%' not in out and 'HTML →' not in out and not (p/'coverage').exists()
        out=run(['--filter','fail_test'],1)
        assert 'native failure' in out and 'left: 1' in out
        out=run(['--filter','plain_test','--html','tests.html'])
        html=(p/'tests.html').read_text()
        assert 'Coverage disabled' in html and '100.0%' not in html and "id='search'" not in html
        settings.write_text(json.dumps({'filter':'plain_test','html':'configured.html','json':'configured.json','timeout':2000}))
        run()
        assert (p/'configured.html').exists()
        (p/'configured.html').unlink()
        (p/'configured.json').unlink()
        run(['--no-html','--no-json'])
        assert not (p/'configured.html').exists() and not (p/'configured.json').exists()
        run(['--filter','fail_test','--no-html'],1)
        (p/'alternate.json').write_text('{"filter":"plain_test","coverage":false}')
        run(['--config','alternate.json','--no-html'])
        run(['--filter','fail_test','--config','alternate.json','--no-html'],1)
        run(['--config','missing.json','--no-config','--filter','plain_test'])
        settings.write_text('{"unknown":true}')
        run(code=2)
        run(['--help'])
        run(['--no-config','--filter','plain_test'])
        for bad in ('[]', '{', '{"coverage":"yes"}', '{"timeout":0}', '{"html":true}', '{"min_coverage":101}'):
            settings.write_text(bad); run(code=2)
        settings.unlink()
        run(['--config','missing.json'],2)
        run(['--timeout','1.5'],2)
        run(['--min-coverage','90','--filter','plain_test'],2)
        run(['--tui','--filter','plain_test'],2)
        (p/'gleam.toml').write_text(config.replace('source_maps = false','source_maps = true'))
        settings.write_text('{"coverage":true,"filter":"fail_test","html":"configured.html"}')
        out=run(['--no-coverage','--no-html','--filter','plain_test','--json','override.json'])
        assert json.loads((p/'override.json').read_text())['coverageEnabled'] is False
        # A coverage run uses the regular branch test (no instrumentation expectation).
        out=run(['--coverage','--no-html','--filter','fail_test','--json','covered.json'],1)
        data=json.loads((p/'covered.json').read_text())
        assert data['coverageEnabled'] is True and data['coverage']
        assert 'COVERAGE' in out and 'HTML →' not in out
        if target == 'erlang': run(['--coverage','--no-html','--filter','covered_test'])
        settings.unlink()
        (p/'gleam.toml').write_text(config)
        print(target,'configuration and console-only checks passed')
    # Prove disabled runs do not connect the V8 profiler, rather than hiding it.
    worker = p/'build/dev/javascript/penlight/penlight_worker.mjs'
    (p/'worker_guard.mjs').write_text("import { Session } from 'node:inspector/promises';\nSession.prototype.connect = function() { throw Error('profiler connected'); };\nawait import(" + json.dumps(worker.as_uri()) + ");")
    (p/'empty.mjs').write_text('export function sample_test() {}')
    node_check = """
import { fork } from 'node:child_process';
const [wrapper, module] = process.argv.slice(1);
for (const enabled of [false, true]) {
  const result = await new Promise((resolve, reject) => {
    const child = fork(wrapper, [], { execArgv: [], stdio: ['ignore','ignore','inherit','ipc'] });
    let message;
    child.on('message', m => message = m);
    child.on('error', reject);
    child.on('exit', () => resolve(message));
    child.send({mode: 'test', module, name: 'sample_test', coverage: enabled});
  });
  if (enabled ? !result?.infrastructureError?.includes('profiler connected') : result?.status !== 'pass') throw Error(JSON.stringify(result));
}
"""
    subprocess.run(['node','--input-type=module','-e',node_check,str(p/'worker_guard.mjs'),str(p/'empty.mjs')],check=True,timeout=30)
    # A configured compare must not recurse in its backend runs.
    settings.write_text('{"compare":true,"filter":"plain_test","json":"compare.json"}')
    out=run()
    model=json.loads((p/'compare.json').read_text())
    assert len(model['runs'])==2 and all(r['data']['coverageEnabled'] is False for r in model['runs'])
    assert '100.0%' not in out and 'HTML →' not in out
    assert not (p/'coverage').exists()
    out=run(['--html','comparison.html'])
    assert 'Coverage disabled' in (p/'comparison.html').read_text()
    assert '100.0%' not in (p/'comparison.html').read_text()
    run(['--no-compare'])
    assert json.loads((p/'compare.json').read_text())['target']=='javascript'
    print('Configured comparison without coverage or HTML passed')
