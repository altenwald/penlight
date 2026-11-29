import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { SourceMap } from 'node:module';

const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
function vlq(segment) {
  const values = []; let value = 0, shift = 0;
  for (const char of segment) {
    const digit = alphabet.indexOf(char);
    if (digit < 0) throw Error('Invalid source-map VLQ digit');
    value += (digit & 31) * 2 ** shift;
    if (digit & 32) shift += 5;
    else { values.push(value & 1 ? -Math.floor(value / 2) : value / 2); value = 0; shift = 0; }
  }
  if (shift) throw Error('Truncated source-map segment');
  return values;
}
export function readModule(root, compiledRoot, source, required = true) {
  const relative = source.replace(/^(src|test)\//, '').replace(/\.gleam$/, '.mjs');
  const compiled = path.join(compiledRoot, relative);
  if (!required) {
    const text = fs.readFileSync(path.join(root, source), 'utf8');
    let map = null;
    try {
      if (/^\/\/# sourceMappingURL=/m.test(fs.readFileSync(compiled, 'utf8'))) map = new SourceMap(JSON.parse(fs.readFileSync(compiled + '.map', 'utf8')));
    } catch { /* Maps are optional without coverage. */ }
    return { source, compiled, text, map, entries: [], lines: {} };
  }
  if (!fs.existsSync(compiled + '.map')) throw Error(`Missing source map for ${source}. Set [javascript] source_maps = true in gleam.toml and rebuild.`);
  const map = JSON.parse(fs.readFileSync(compiled + '.map', 'utf8'));
  if (map.sources.length !== 1) throw Error(`Unsupported source map for ${source}: expected one original Gleam source`);
  const text = fs.readFileSync(path.join(root, source), 'utf8');
  const js = fs.readFileSync(compiled, 'utf8');
  if (!/^\/\/# sourceMappingURL=/m.test(js)) throw Error(`Source maps are not enabled for ${source}. Set [javascript] source_maps = true and rebuild.`);
  const jsLines = js.split('\n');
  const entries = []; let src = 0, originalLine = 0, originalColumn = 0, offset = 0;
  map.mappings.split(';').forEach((row, generatedLine) => {
    let column = 0;
    for (const segment of row.split(',')) {
      if (!segment) continue;
      const fields = vlq(segment); column += fields[0];
      if (fields.length < 4) continue;
      src += fields[1]; originalLine += fields[2]; originalColumn += fields[3];
      const generated = jsLines[generatedLine]?.trim() ?? '';
      // Declarations, braces and imports are not executable source expressions.
      if (src === 0 && generated && !/^(?:\/[/*]|\*|import\b|export\s+(?:function|class)\b|(?:async\s+)?function\b|class\b|[{}\]);,]+\s*$|}\s*else\b)/.test(generated)) {
        entries.push({ offset: offset + column, line: originalLine + 1 });
      }
    }
    offset += (jsLines[generatedLine]?.length ?? 0) + 1;
  });
  return { source, text, compiled, map: new SourceMap(map), entries,
    lines: Object.fromEntries(entries.map(e => [e.line, 0])) };
}
export function addCoverage(modules, reports) {
  const byPath = new Map(modules.map(m => [m.compiled, m]));
  for (const script of reports) {
    if (!script.url.startsWith('file:')) continue;
    const module = byPath.get(fileURLToPath(script.url)); if (!module) continue;
    const ranges = script.functions.flatMap(fn => fn.ranges).sort((a, b) => (a.endOffset - a.startOffset) - (b.endOffset - b.startOffset));
    const counts = {};
    for (const entry of module.entries) {
      const range = ranges.find(r => r.startOffset <= entry.offset && entry.offset < r.endOffset);
      counts[entry.line] = Math.max(counts[entry.line] ?? 0, range?.count ?? 0);
    }
    for (const [line, count] of Object.entries(counts)) module.lines[line] += count;
  }
}
export function diagnostic(failure, tests) {
  const { stack, ...detail } = failure;
  if (detail.file) return detail;
  const locations = [];
  for (const frame of (failure.stack ?? '').split('\n')) {
    const match = frame.match(/(?:\(|\s)((?:file:\/\/\/|\/|[A-Za-z]:[\\/]).*?\.mjs):(\d+):(\d+)\)?$/);
    if (!match) continue;
    const compiled = match[1].startsWith('file:') ? fileURLToPath(match[1]) : match[1];
    const module = tests.find(m => m.compiled === compiled); if (!module) continue;
    if (!module.map) continue;
    const entry = module.map.findEntry(Number(match[2]) - 1, Number(match[3]) - 1);
    if (entry.originalLine !== undefined) locations.push({ module, line: entry.originalLine + 1 });
  }
  // The outer test call site is the actionable location, including helper calls.
  const location = locations.at(-1);
  if (location) Object.assign(detail, { file: location.module.source, line: location.line,
    snippet: location.module.text.split('\n')[location.line - 1] ?? '' });
  return detail;
}
