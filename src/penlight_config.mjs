import fs from 'node:fs';

const defaults = { coverage: false, filter: '', timeout: 5000, min: 0, html: null,
  color: !('NO_COLOR' in process.env), tui: false, compare: false, json: null };
const keys = { coverage: 'coverage', filter: 'filter', timeout: 'timeout', min_coverage: 'min',
  html: 'html', color: 'color', tui: 'tui', compare: 'compare', json: 'json' };
function valid(key, value) {
  if (['coverage', 'color', 'tui', 'compare'].includes(key)) return typeof value === 'boolean';
  if (key === 'filter') return typeof value === 'string';
  if (['html', 'json'].includes(key)) return value === null || (typeof value === 'string' && value.length > 0);
  if (key === 'timeout') return Number.isSafeInteger(value) && value > 0;
  if (key === 'min_coverage') return typeof value === 'number' && Number.isFinite(value) && value >= 0 && value <= 100;
  return false;
}
export function options(args) {
  if (args.includes('--help')) return null;
  let file = 'penlight.json', explicit = false;
  // Config selection is independent of flag order; other options always override it.
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--config') { file = args[++i]; explicit = true; if (!file || file.startsWith('--')) throw Error('Missing value for --config'); }
    else if (args[i] === '--no-config') { file = null; explicit = false; }
    else if (['--filter','--timeout','--min-coverage','--html','--json'].includes(args[i])) i++;
  }
  const o = { ...defaults };
  if (file !== null) {
    let text;
    try { text = fs.readFileSync(file, 'utf8'); }
    catch (e) { if (e.code !== 'ENOENT' || explicit) throw Error(`Cannot read config ${file}: ${e.message}`); }
    if (text !== undefined) {
      let data;
      try { data = JSON.parse(text); } catch { throw Error(`Invalid JSON in ${file}`); }
      if (!data || Array.isArray(data) || typeof data !== 'object') throw Error('Penlight config must be an object');
      for (const [key, value] of Object.entries(data)) {
        if (!Object.hasOwn(keys, key) || !valid(key, value)) throw Error(`Invalid configuration option: ${key}`);
        o[keys[key]] = value;
      }
    }
  }
  for (let i = 0; i < args.length; i++) {
    const arg = args[i];
    if (arg === '--' || arg === '--no-config') continue;
    if (arg === '--config') { i++; continue; }
    const flag = arg.replace(/^--(?:no-)?/, '');
    if (['coverage','color','compare','tui'].includes(flag) && arg.startsWith('--')) { o[flag] = !arg.startsWith('--no-'); continue; }
    if (arg === '--no-html' || arg === '--no-json') { o[flag] = null; continue; }
    const key = arg.slice(2).replaceAll('-', '_');
    if (!['--filter','--timeout','--min-coverage','--html','--json'].includes(arg)) throw Error(`Unknown option: ${arg}`);
    const raw = args[++i];
    if (raw === undefined || raw.startsWith('--')) throw Error(`Missing value for ${arg}`);
    let value = raw;
    if (['timeout','min_coverage'].includes(key)) {
      try { value = JSON.parse(raw); } catch { throw Error(`Invalid value for ${arg}`); }
    }
    if (!valid(key, value)) throw Error(`Invalid value for ${arg}`);
    o[keys[key]] = value;
  }
  if (!o.coverage && (o.min > 0 || o.tui)) throw Error('--min-coverage and --tui require --coverage (use --min-coverage 0 / --no-tui to override config)');
  return o;
}
