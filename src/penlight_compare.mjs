import os from 'node:os';
import fs from 'node:fs';
import path from 'node:path';
import { spawn } from 'node:child_process';
import readline from 'node:readline';
import { assets } from './penlight_assets.mjs';
import { esc, highlight, diagnostic, percent } from './penlight_report.mjs';

const labels = { erlang: 'Erlang / OTP', javascript: 'Node.js / V8' };
function summary(data) {
  if (!data) return null;
  const counts = data.coverage.flatMap(m => Object.values(m.lines));
  const hit = counts.filter(c => c > 0).length;
  return { passed: data.tests.filter(t => t.status === 'pass').length, failed: data.tests.filter(t => t.status === 'fail').length,
    hit, total: counts.length, pct: data.coverageEnabled === false ? null : percent(hit, counts.length), duration: data.duration };
}
function diagnosticKey(t) {
  return t?.detail ? JSON.stringify([t.detail.message, t.detail.kind, t.detail.operator, t.detail.values]) : '';
}
export function merge(runs) {
  const [e, n] = runs.map(r => r.data);
  const tests = [...new Set([...(e?.tests ?? []), ...(n?.tests ?? [])].map(t => t.name))].sort().map(name => {
    const erlang = e?.tests.find(t => t.name === name), javascript = n?.tests.find(t => t.name === name);
    return { name, erlang, javascript, different: !erlang || !javascript || erlang.status !== javascript.status,
      diagnosticDifferent: erlang?.status === 'fail' && javascript?.status === 'fail' && diagnosticKey(erlang) !== diagnosticKey(javascript) };
  });
  const modules = [...new Set([...(e?.coverage ?? []), ...(n?.coverage ?? [])].map(m => m.source))].sort().map(source => {
    const erlang = e?.coverage.find(m => m.source === source), javascript = n?.coverage.find(m => m.source === source);
    const lines = [...new Set([...Object.keys(erlang?.lines ?? {}), ...Object.keys(javascript?.lines ?? {})])].map(Number).sort((a, b) => a - b);
    const sourceChanged = !!erlang && !!javascript && erlang.text !== javascript.text;
    const coverageDifferent = sourceChanged ? [] : lines.filter(l => erlang?.lines[l] !== undefined && javascript?.lines[l] !== undefined && (erlang.lines[l] > 0) !== (javascript.lines[l] > 0));
    const instrumentationDifferent = sourceChanged ? [] : lines.filter(l => (erlang?.lines[l] !== undefined) !== (javascript?.lines[l] !== undefined));
    return { source, erlang, javascript, sourceChanged, coverageDifferent, instrumentationDifferent };
  });
  return { schema: 2, mode: 'compare', package: e?.package ?? n?.package ?? 'Comparison', runs,
    tests, modules, differentTests: tests.filter(t => t.different).length,
    diagnosticDifferences: tests.filter(t => t.diagnosticDifferent).length };
}
async function backend(target, dir, o) {
  fs.mkdirSync(dir, { recursive: true });
  const jsonPath = path.join(dir, 'results.json');
  fs.rmSync(jsonPath, { force: true });
  const args = ['run', '--target', target, '-m', 'penlight', '--', '--no-config', '--no-compare', o.coverage ? '--coverage' : '--no-coverage', '--json', jsonPath,
    '--timeout', String(o.timeout), '--min-coverage', String(o.min), '--filter', o.filter];
  args.push(o.color ? '--color' : '--no-color');
  if (o.html) args.push('--html', path.join(dir, 'index.html'));
  else args.push('--no-html');
  console.log(`\n  ━━ ${labels[target]} ━━\n`);
  const { code, log } = await new Promise(resolve => {
    const proc = spawn('gleam', args, { stdio: ['ignore', 'pipe', 'pipe'] });
    let log = '';
    const append = (data, output) => { output.write(data); log = (log + data.toString()).slice(-65536); };
    proc.stdout.on('data', data => append(data, process.stdout));
    proc.stderr.on('data', data => append(data, process.stderr));
    proc.once('error', error => resolve({ code: 2, log: error.message }));
    proc.once('close', code => resolve({ code: code ?? 2, log }));
  });
  let data = null, error = null;
  try {
    if (!fs.existsSync(jsonPath)) throw Error('The backend did not produce results. Check its compilation/runtime log.');
    data = JSON.parse(fs.readFileSync(jsonPath, 'utf8'));
    if (data.schema !== 2 || data.target !== target || !Array.isArray(data.tests) || !Array.isArray(data.coverage)) throw Error('Invalid backend result schema');
  } catch (e) { error = e.message; data = null; }
  if (code > 1 && !error) error = 'The backend could not complete its report.';
  return { target, code: error ? 2 : code, data, error, log: error ? log : undefined };
}
const note = 'OTP and V8 instrument different executable lines. Percentages use each backend’s own denominator. — means not instrumented; 0 means instrumented but not executed. Different counts are not automatically a behavioural difference.';
const stats = m => {
  if (!m) return 'unavailable';
  const counts = Object.values(m.lines), hit = counts.filter(n => n > 0).length;
  return `${percent(hit, counts.length).toFixed(1)}% (${hit}/${counts.length})`;
};
function terminal(model) {
  console.log('\n  ✦ PENLIGHT · ERLANG / NODE COMPARISON\n');
  for (const r of model.runs) {
    const s = summary(r.data);
    console.log(`  ${labels[r.target]}: ${s ? `${s.passed} passed · ${s.failed} failed · ${s.pct === null ? 'coverage disabled' : `${s.pct.toFixed(1)}% (${s.hit}/${s.total} lines)`} · ${s.duration} ms` : 'unavailable'}`);
  }
  console.log(`\n  ${model.differentTests} tests with different outcomes or missing from one backend`);
  if (model.diagnosticDifferences) console.log(`  ${model.diagnosticDifferences} failed tests with different diagnostics`);
  for (const t of model.tests.filter(t => t.different)) console.log(`    ${t.name}: Erlang ${t.erlang?.status ?? 'missing'} / Node ${t.javascript?.status ?? 'missing'}`);
  if (!model.runs.some(r => r.data?.coverageEnabled)) return;
  console.log('\n  MODULE                           ERLANG                    NODE');
  for (const m of model.modules) console.log(`  ${m.source}\n    ${stats(m.erlang)}  /  ${stats(m.javascript)}${m.sourceChanged ? ' · source changed between runs' : ` · ${m.coverageDifferent.length} covered/uncovered differences · ${m.instrumentationDifferent.length} instrumentation differences`}`);
  console.log(`\n  ${note}\n`);
}
function shell(model, title, prefix, overview, body) {
  return `<!doctype html><html lang='en'><head><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'><title>${esc(title)} · Penlight comparison</title><link rel='stylesheet' href='${prefix}report.css'><script defer src='${prefix}report.js'></script><script defer src='${prefix}compare.js'></script></head><body><a class='skip' href='#top'>Skip to report</a><header class='topbar'><a class='brand' aria-label='Penlight overview' href='${overview}'><img src='${prefix}logo-header.png' alt='' width='112' height='48'><span class='brand-name'>penlight</span></a><span class='report-kind'>compare</span><button id='menu' aria-expanded='false' aria-controls='sidebar'>Menu</button></header><aside id='sidebar'><nav aria-label='Comparison navigation'><h2>Compare</h2><a href='${overview}'>Overview</a><a href='${prefix}tests-1.html'>Tests</a><a href='${overview}#modules'>Modules</a><h2>Full reports</h2>${model.runs.filter(r => r.data && !r.error).map(r => `<a href='${prefix}${r.target}/index.html'>${labels[r.target]}</a>`).join('')}</nav><footer>Generated by <a href='https://github.com/altenwald/penlight'>Penlight</a><br>Erlang + Node.js</footer></aside><main id='top'>${body}</main></body></html>`;
}
function status(t, unavailable = false) {
  if (!t) return `<span class='muted'>${unavailable ? 'unavailable' : 'missing'}</span>`;
  const label = `<span class='test-status ${t.status === 'pass' ? 'ok-status' : 'bad-status'}'>${t.status}</span> <small>${t.ms.toFixed(2)} ms</small>`;
  return t.status === 'pass' ? label : `<details class='test fail'><summary>${label}</summary>${diagnostic(t.detail)}</details>`;
}
export function writeComparison(output, model) {
  const dir = output + '_files', basename = encodeURIComponent(path.basename(output)).replaceAll("'", "%27"), prefix = basename + '_files/';
  fs.mkdirSync(dir, { recursive: true });
  for (const [name, bytes] of Object.entries(assets)) fs.writeFileSync(path.join(dir, name), Buffer.from(bytes, 'base64'));
  fs.appendFileSync(path.join(dir, 'report.css'), `\n.compare-table td:first-child{max-width:380px;overflow-wrap:anywhere}.compare-table small{color:var(--muted);white-space:nowrap}.ok-status{color:var(--green)}.bad-status{color:var(--red)}.difference{background:#fff2fc}.compare-note{font-size:14px;color:var(--muted)}.compare-count{display:inline-block;width:52px;flex-shrink:0;text-align:center;border-right:1px solid var(--rule)}.compare-count.hit{color:var(--green);background:#edf6ef}.compare-count.miss{color:var(--red);background:#fceef0}.compare-count.na{color:var(--muted)}.line.coverage-difference{background:#fff0e0}.line.instrumentation-difference{border-left:2px solid #cfa4ca}.line-head{font-weight:bold;color:var(--muted)}.only-differences .line:not(.coverage-difference):not(.instrumentation-difference):not(.line-head){display:none}.only-differences tr.test-match{display:none}.comparison-filter{display:block;margin-bottom:18px}.compare-table .diagnostic{margin:8px 0;min-width:180px}.compare-table .comparison{grid-template-columns:1fr}.backend-error{border-left:3px solid var(--red);padding:0 18px}.backend-error pre{white-space:pre-wrap;overflow-wrap:anywhere;font-size:13px}.run-summary td{min-width:90px}@media(max-width:760px){.compare-table{font-size:14px}.compare-count{width:40px}.compare-table th,.compare-table td{padding:8px}.compare-table code{font-size:14px}}`);
  fs.writeFileSync(path.join(dir, 'compare.js'), `document.querySelector('#differences')?.addEventListener('change',e=>document.body.classList.toggle('only-differences',e.target.checked));`);
  const write = (name, title, body) => fs.writeFileSync(path.join(dir, name), shell(model, title, '', '../' + basename, body));
  const pages = Math.max(1, Math.ceil(model.tests.length / 100));
  for (let i = 1; i <= pages; i++) {
    const pager = `<nav class='pager'>${i > 1 ? `<a href='tests-${i - 1}.html'>← Previous</a>` : '<span></span>'}<span>Page ${i} of ${pages}</span>${i < pages ? `<a href='tests-${i + 1}.html'>Next →</a>` : '<span></span>'}</nav>`;
    write(`tests-${i}.html`, 'Test comparison', `<h1>Tests</h1><p>${model.differentTests} different outcomes or missing tests; ${model.diagnosticDifferences} different failure diagnostics.</p><label class='comparison-filter'><input id='differences' type='checkbox'> Differences only</label>${pager}<div class='table-wrap'><table class='compare-table'><thead><tr><th>Test</th><th>Erlang</th><th>Node.js</th><th>Comparison</th></tr></thead><tbody>${model.tests.slice((i - 1) * 100, i * 100).map(t => `<tr class='${t.different || t.diagnosticDifferent ? 'difference' : 'test-match'}'><td><code>${esc(t.name)}</code></td><td>${status(t.erlang, !model.runs[0].data)}</td><td>${status(t.javascript, !model.runs[1].data)}</td><td>${t.different ? 'Different outcome' : t.diagnosticDifferent ? 'Same outcome; different diagnostic' : 'Same outcome'}</td></tr>`).join('')}</tbody></table></div>${pager}`);
  }
  const moduleRows = model.modules.map((m, i) => {
    const title = esc(m.source), file = `module-${i + 1}.html`;
    const header = `<h1>${title.replaceAll('/', '/<wbr>')}</h1><p>Erlang: ${stats(m.erlang)} · Node.js: ${stats(m.javascript)}</p><p class='compare-note'>${note}</p>`;
    let body;
    if (m.sourceChanged) body = `<p class='backend-error'>The source changed between runs. Line-by-line comparison is unavailable; inspect the individual backend reports.</p>`;
    else {
      const text = (m.erlang ?? m.javascript).text;
      body = `<label class='comparison-filter'><input id='differences' type='checkbox'> Coverage or instrumentation differences only</label><div class='code' tabindex='0' role='region' aria-label='Erlang and Node source coverage'><div class='line line-head'><span class='lineno'>Line</span><span class='compare-count'>OTP</span><span class='compare-count'>Node</span><code>Gleam source</code></div>${highlight(text).map((line, idx) => {
        const number = idx + 1, e = m.erlang?.lines[number], n = m.javascript?.lines[number];
        const state = value => value === undefined ? 'na' : value > 0 ? 'hit' : 'miss';
        const cls = m.coverageDifferent.includes(number) ? 'coverage-difference' : m.instrumentationDifferent.includes(number) ? 'instrumentation-difference' : '';
        return `<div class='line ${cls}'><a class='lineno' id='L${number}' href='#L${number}'>${number}</a><span class='compare-count ${state(e)}'>${e ?? '—'}</span><span class='compare-count ${state(n)}'>${n ?? '—'}</span><code>${line}</code></div>`;
      }).join('')}</div>`;
    }
    write(file, m.source, header + body);
    return `<tr><td><a href='${prefix}${file}'><code>${title}</code></a></td><td>${stats(m.erlang)}</td><td>${stats(m.javascript)}</td><td>${m.sourceChanged ? 'Source changed' : `${m.coverageDifferent.length} coverage / ${m.instrumentationDifferent.length} instrumentation`}</td></tr>`;
  }).join('');
  const runRows = model.runs.map(r => {
    const s = summary(r.data);
    return `<tr><td>${labels[r.target]}</td>${s ? `<td>${s.passed}</td><td>${s.failed}</td><td>${s.pct === null ? 'Coverage disabled' : `${s.pct.toFixed(1)}% <small>(${s.hit}/${s.total})</small>`}</td><td>${s.duration} ms</td><td>${r.error ? 'Report error' : r.code ? 'Failed' : 'Passed'}</td>` : `<td colspan='5'>Unavailable — compilation or runtime error</td>`}</tr>`;
  }).join('');
  const errors = model.runs.filter(r => r.error).map(r => `<section class='backend-error'><h2>${labels[r.target]}</h2><p>${esc(r.error)}</p><details><summary>Backend log</summary><pre>${esc(r.log ?? '')}</pre></details></section>`).join('');
  const partial = model.runs.some(r => r.data?.tests.some(t => t.incompleteCoverage)) ? '<p role="status">Coverage excludes interrupted Node test processes; their partial counts could not be collected.</p>' : '';
  const body = `<h1>${esc(model.package)}</h1><p>Erlang and Node.js comparison of the same test selection.</p><h2>Results</h2><div class='table-wrap'><table class='run-summary'><thead><tr><th>Backend</th><th>Passed</th><th>Failed</th><th>Coverage</th><th>Time</th><th>Run</th></tr></thead><tbody>${runRows}</tbody></table></div>${partial}<p><a href='${prefix}tests-1.html'>Compare ${model.tests.length} tests →</a> · ${model.differentTests} different outcomes</p><p class='compare-note'>Times are informational: Node includes isolated process startup; timing differences do not fail the comparison.</p>${errors}<h2 id='modules'>${model.runs.some(r => r.data?.coverageEnabled) ? 'Coverage by module' : 'Coverage disabled'}</h2><p class='compare-note'>${note}</p><div class='table-wrap'><table class='compare-table'><thead><tr><th>Module</th><th>Erlang</th><th>Node.js</th><th>Line differences</th></tr></thead><tbody>${moduleRows}</tbody></table></div>`;
  fs.writeFileSync(output, shell(model, 'Comparison', prefix, basename, body));
  fs.writeFileSync(path.join(dir, 'comparison.json'), JSON.stringify(model));
}
async function tui(model) {
  const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
  const lines = rl[Symbol.asyncIterator]();
  const ask = async prompt => { process.stdout.write(prompt); const r = await lines.next(); return r.done ? null : r.value.trim(); };
  try {
    while (true) {
      console.log('\n  ✦ COMPARISON EXPLORER · OTP / Node');
      model.modules.forEach((m, i) => console.log(`  [${i + 1}] ${m.source}`));
      const command = await ask('  Module number, q to quit › ');
      if (command === null || command === 'q') break;
      const m = model.modules[Number(command) - 1]; if (!m) continue;
      if (m.sourceChanged) { console.log('  Source changed between runs; inspect each backend report.'); continue; }
      let page = 0, differences = false;
      while (true) {
        const rows = (m.erlang ?? m.javascript).text.split('\n').map((text, i) => ({ text, line: i + 1 })).filter(r => !differences || m.coverageDifferent.includes(r.line) || m.instrumentationDifferent.includes(r.line));
        const pages = Math.max(1, Math.ceil(rows.length / 24)); page = Math.min(page, pages - 1);
        console.log(`\n  ${m.source} · ${page + 1}/${pages}\n  Line    OTP   Node │ Gleam source`);
        for (const r of rows.slice(page * 24, (page + 1) * 24)) console.log(`  ${String(r.line).padStart(4)} ${String(m.erlang?.lines[r.line] ?? '—').padStart(6)} ${String(m.javascript?.lines[r.line] ?? '—').padStart(6)} │ ${r.text}`);
        const c = await ask('  [n]ext [p]rev [d]ifferences [b]ack › ');
        if (c === null) return;
        if (c === 'b' || c === 'q') break;
        if (c === 'n') page = Math.min(page + 1, pages - 1);
        if (c === 'p') page = Math.max(0, page - 1);
        if (c === 'd') { differences = !differences; page = 0; }
      }
    }
  } finally { rl.close(); }
}
export async function compare(o) {
  const temporary = o.html ? null : fs.mkdtempSync(path.join(os.tmpdir(), 'penlight-compare-'));
  const output = o.html ? path.resolve(o.html) : null, dir = output ? output + '_files' : temporary;
  try {
    const runs = [];
    for (const target of ['erlang', 'javascript']) runs.push(await backend(target, path.join(dir, target), o));
    const model = merge(runs);
    if (output) writeComparison(output, model);
    if (o.json) { fs.mkdirSync(path.dirname(path.resolve(o.json)), { recursive: true }); fs.writeFileSync(o.json, JSON.stringify(model)); }
    terminal(model);
    if (output) console.log(`  Comparison HTML → ${o.html}\n`);
    if (o.tui) await tui(model);
    process.exitCode = runs.some(r => r.code > 1) ? 2 : runs.some(r => r.code !== 0) || model.differentTests > 0 ? 1 : 0;
  } finally { if (temporary) fs.rmSync(temporary, { recursive: true, force: true }); }
}
