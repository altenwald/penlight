import fs from 'node:fs';
import path from 'node:path';
import { fork, spawnSync } from 'node:child_process';
import readline from 'node:readline';
import { readModule, addCoverage, diagnostic } from './penlight_maps.mjs';
import { writeReport, percent } from './penlight_report.mjs';

const help = `Penlight · Run tests. Illuminate coverage.
Usage: gleam run --target javascript -m penlight -- [options]
  --compare           Run Erlang and Node.js and compare reports
  --json PATH         Export structured results
  --filter TEXT       Match module/function names
  --timeout MS        Per-test timeout (default 5000)
  --min-coverage N    Fail below this percentage (0–100)
  --html PATH         HTML report (default coverage/index.html)
  --tui               Browse source coverage interactively
  --no-color          Plain terminal output; honors NO_COLOR
  --help              Show this help
Requires [javascript] source_maps = true in gleam.toml.
`;
function options(args) {
  const o = { filter: '', timeout: 5000, min: 0, html: 'coverage/index.html', color: !('NO_COLOR' in process.env), tui: false, compare: false, json: null };
  for (let i = 0; i < args.length; i++) {
    const arg = args[i];
    if (arg === '--') continue;
    if (arg === '--help') return null;
    if (arg === '--no-color') { o.color = false; continue; }
    if (arg === '--compare') { o.compare = true; continue; }
    if (arg === '--tui') { o.tui = true; continue; }
    if (!['--filter', '--timeout', '--min-coverage', '--html', '--json'].includes(arg)) throw Error(`Unknown option: ${arg}`);
    const value = args[++i]; if (value === undefined) throw Error(`Missing value for ${arg}`);
    if (arg === '--json') { if (!value) throw Error('JSON path must not be empty'); o.json = value; }
    if (arg === '--filter') o.filter = value;
    if (arg === '--html') { if (!value) throw Error('HTML path must not be empty'); o.html = value; }
    if (arg === '--timeout') { o.timeout = Number(value); if (!Number.isSafeInteger(o.timeout) || o.timeout <= 0) throw Error('Timeout must be a positive integer'); }
    if (arg === '--min-coverage') { o.min = Number(value); if (!value || !Number.isFinite(o.min) || o.min < 0 || o.min > 100) throw Error('Coverage threshold must be between 0 and 100'); }
  }
  return o;
}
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
      if (expired) resolve({ status: 'fail', detail: { message: `Test timed out after ${timeout} ms` }, ms: performance.now() - start, coverage: [], incompleteCoverage: true });
      else if (message?.infrastructureError) reject(Error(message.infrastructureError));
      else if (message) resolve(message);
      else if (task.mode === 'discover') reject(Error(`Test discovery exited unexpectedly (${signal ?? code})`));
      else resolve({ status: 'fail', detail: { message: `Test process exited unexpectedly (${signal ?? code})` }, ms: performance.now() - start, coverage: [], incompleteCoverage: true });
    });
    proc.send(task);
  });
}
function paint(code, text, o) { return o.color ? `\x1b[${code}m${text}\x1b[0m` : text; }
function printDiagnostic(d, o) {
  if (d.file) console.log(`    ${d.file}:${d.line}\n    ${d.line} │ ${d.snippet}`);
  console.log(`    ${d.message}`);
  if ('expected' in d) console.log(`    ${paint('32;1', 'expected:', o)} ${d.expected}\n    ${paint('31;1', '  actual:', o)} ${d.actual}`);
}
function terminal(modules, o) {
  console.log('\n  COVERAGE  ·  executable Gleam lines\n');
  for (const m of modules) {
    const counts = Object.values(m.lines), hit = counts.filter(c => c > 0).length;
    const pct = percent(hit, counts.length), fill = Math.round(pct / 5);
    console.log(`  ${paint(pct >= 90 ? '38;5;120' : pct >= 70 ? '38;5;221' : '38;5;203', '█'.repeat(fill) + '░'.repeat(20 - fill), o)} ${pct.toFixed(1).padStart(5)}%  ${hit}/${counts.length}  ${m.source}`);
    const missing = Object.entries(m.lines).filter(([, n]) => n === 0).map(([n]) => n);
    if (missing.length) console.log(`    uncovered: ${missing.join(', ')}`);
  }
}
async function tui(modules) {
  const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
  const input = rl[Symbol.asyncIterator]();
  const ask = async prompt => { process.stdout.write(prompt); const next = await input.next(); return next.done ? null : next.value.trim(); };
  try {
    while (true) {
      console.log('\n  ✦ COVERAGE EXPLORER');
      modules.forEach((m, i) => console.log(`  [${i + 1}] ${m.source}`));
      const choice = await ask('  File number, q to quit › ');
      if (choice === null || choice === 'q') break;
      const selected = Number(choice) - 1;
      if (!Number.isInteger(selected) || !modules[selected]) continue;
      const m = modules[selected]; let page = 0, missing = false;
      while (true) {
        const rows = m.text.split('\n').map((text, i) => ({ text, line: i + 1 })).filter(r => !missing || m.lines[r.line] === 0);
        const pages = Math.max(1, Math.ceil(rows.length / 24)); page = Math.min(page, pages - 1);
        console.log(`\n  ━━ ${m.source} · page ${page + 1}/${pages} · ${missing ? 'uncovered' : 'all lines'} ━━`);
        for (const r of rows.slice(page * 24, (page + 1) * 24)) {
          const count = m.lines[r.line]; console.log(`  ${count === undefined ? '·' : count > 0 ? '✓' : '✗'} ${String(r.line).padStart(4)} ${String(count ?? '—').padStart(6)} │ ${r.text}`);
        }
        const command = await ask('  [n]ext [p]rev [m]issing [b]ack › ');
        if (command === null) return;
        if (command === 'b' || command === 'q') break;
        if (command === 'n') page = Math.min(page + 1, pages - 1);
        if (command === 'p') page = Math.max(0, page - 1);
        if (command === 'm') { missing = !missing; page = 0; }
      }
    }
  } finally { rl.close(); }
}
async function run() {
  const o = options(process.argv.slice(2)); if (!o) { console.log(help); return; }
  if (o.compare) { const { compare } = await import('./penlight_compare.mjs'); await compare(o); return; }
  const config = fs.readFileSync('gleam.toml', 'utf8');
  const pkg = config.match(/^name\s*=\s*"([^"]+)"/m)?.[1]; if (!pkg) throw Error('Cannot read package name from gleam.toml');
  const build = spawnSync('gleam', ['build', '--target', 'javascript'], { stdio: 'inherit' });
  if (build.error || build.status !== 0) throw Error('Project compilation failed');
  const root = process.cwd(), base = path.join(root, 'build/dev/javascript', pkg);
  const modules = sources('src').map(s => readModule(root, base, s));
  const testModules = sources('test').map(s => readModule(root, base, s));
  const tests = [];
  for (const m of testModules) {
    const discovered = await child({ mode: 'discover', module: m.compiled }, Math.max(5000, o.timeout));
    if (!discovered.names) throw Error(`Test discovery timed out: ${m.source}`);
    for (const name of discovered.names) {
      const label = m.source.replace(/^test\//, '').replace(/\.gleam$/, '').replaceAll('/', '@') + '.' + name;
      if (label.includes(o.filter)) tests.push({ module: m.compiled, function: name, name: label });
    }
  }
  tests.sort((a, b) => a.name.localeCompare(b.name));
  if (!tests.length) throw Error('No tests matched');
  console.log(`\n${paint('1;38;5;221', '  ✦ PENLIGHT', o)}\n  Run tests. Illuminate coverage.\n`);
  const start = performance.now(), results = [];
  for (const test of tests) {
    const result = await child({ mode: 'test', module: test.module, name: test.function }, o.timeout);
    addCoverage(modules, result.coverage);
    if (result.detail) result.detail = diagnostic(result.detail, testModules);
    results.push({ ...result, name: test.name });
    console.log(`  ${paint(result.status === 'pass' ? '38;5;120' : '38;5;203', result.status === 'pass' ? '✓' : '✗', o)} ${test.name} ${result.ms.toFixed(2)} ms`);
    if (result.detail) printDiagnostic(result.detail, o);
  }
  const duration = Math.round(performance.now() - start);
  if (o.json) {
    fs.mkdirSync(path.dirname(path.resolve(o.json)), { recursive: true });
    fs.writeFileSync(o.json, JSON.stringify({ schema: 1, target: 'javascript', package: pkg, duration, minCoverage: o.min,
      tests: results.map(({ coverage, ...test }) => test), coverage: modules.map(({ source, text, lines }) => ({ source, text, lines })) }));
  }
  terminal(modules, o);
  if (results.some(r => r.incompleteCoverage)) console.log("  Coverage excludes interrupted test processes; their partial counts could not be collected.");
  const { hit, total } = writeReport(path.resolve(o.html), pkg, results, modules, duration);
  const passed = results.filter(t => t.status === 'pass').length, pct = percent(hit, total);
  console.log(`\n  ${passed} passed · ${results.length - passed} failed · ${duration} ms · ${pct.toFixed(1)}% coverage\n  HTML → ${o.html}\n`);
  if (o.tui) await tui(modules);
  if (passed !== results.length || pct < o.min) {
    if (pct < o.min) console.log(`  Coverage is below the required ${o.min}%.`);
    process.exitCode = 1;
  }
}
export function main() {
  run().catch(error => { console.error(`Penlight could not complete: ${error.message}`); process.exitCode = 2; });
}
