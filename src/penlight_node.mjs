// Node-specific compilation, isolation, V8 instrumentation and source maps.
import fs from 'node:fs';
import path from 'node:path';
import { fork, spawnSync } from 'node:child_process';
import { readModule, addCoverage, diagnostic } from './penlight_maps.mjs';
import { Ok } from './gleam.mjs';
function sources(directory) {
  if (!fs.existsSync(directory)) return [];
  return fs.readdirSync(directory, { withFileTypes: true }).flatMap(e => e.isDirectory() ? sources(path.join(directory, e.name)) : e.isFile() && e.name.endsWith('.gleam') ? [path.join(directory, e.name).split(path.sep).join('/')] : []).sort();
}
function child(task, timeout) {
  return new Promise((resolve, reject) => {
    const proc = fork(new URL('./penlight_worker.mjs', import.meta.url), [], { execArgv: [], stdio: ['ignore', 'inherit', 'inherit', 'ipc'], serialization: 'advanced' });
    let message, expired = false;
    const start = performance.now();
    const timer = setTimeout(() => { expired = true; proc.kill('SIGKILL'); }, timeout);
    proc.on('message', m => { message = m; });
    proc.once('error', e => { clearTimeout(timer); reject(e); });
    proc.once('exit', (code, signal) => {
      clearTimeout(timer);
      if (expired) resolve({ status: 'fail', detail: { message: `Test timed out after ${timeout} ms` }, ms: performance.now() - start, coverage: [], ...(task.coverage ? { incompleteCoverage: true } : {}) });
      else if (message?.infrastructureError) reject(Error(message.infrastructureError));
      else if (message) resolve(message);
      else if (task.mode === 'discover') reject(Error(`Test discovery exited unexpectedly (${signal ?? code})`));
      else resolve({ status: 'fail', detail: { message: `Test process exited unexpectedly (${signal ?? code})` }, ms: performance.now() - start, coverage: [], ...(task.coverage ? { incompleteCoverage: true } : {}) });
    });
    proc.send(task);
  });
}

async function prepareRuntime(pkg, enabled, discoveryTimeout, ready) {
  const build = spawnSync('gleam', ['build', '--target', 'javascript'], { stdio: 'inherit' });
  if (build.error || build.status !== 0) throw Error('Project compilation failed');
  const root = process.cwd(), base = path.join(root, 'build/dev/javascript', pkg);
  const modules = enabled ? sources('src').map(s => readModule(root, base, s)) : [];
  const testModules = sources('test').map(s => readModule(root, base, s, enabled));
  const tests = [];
  for (const m of testModules) {
    const discovered = await child({ mode: 'discover', module: m.compiled }, discoveryTimeout);
    if (!discovered.names) throw Error(`Test discovery timed out: ${m.source}`);
    for (const name of discovered.names) {
      const label = m.source.replace(/^test\//, '').replace(/\.gleam$/, '').replaceAll('/', '@') + '.' + name;
      tests.push({ module: m.compiled, function: name, name: label });
    }
  }
  ready({ enabled, modules, testModules }, JSON.stringify(tests));
}
export function prepare(pkg, enabled, discoveryTimeout, ready, failed) {
  prepareRuntime(pkg, enabled, discoveryTimeout, ready).catch(e => failed(e.message));
}
export function run_test(session, descriptor, timeout, done, failed) {
  const test=JSON.parse(descriptor);
  child({mode:'test',module:test.module,name:test.function,coverage:session.enabled},timeout).then(result=>{
    if(session.enabled) addCoverage(session.modules,result.coverage);
    if(result.detail) result.detail=diagnostic(result.detail,session.testModules);
    const {coverage,...observation}=result;
    done(JSON.stringify({...observation,name:test.name}));
  }).catch(e=>failed(e.message));
}
export function finish(session) { return new Ok(JSON.stringify(session.modules.map(({source,text,lines})=>({source,text,lines})))); }
export function close(_session) {}
