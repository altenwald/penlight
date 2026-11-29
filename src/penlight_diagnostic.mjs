import fs from 'node:fs';
import { inspect } from '../gleam_stdlib/gleam/string.mjs';

// Convert runtime values before IPC: functions and Gleam values are not JSON data.
export function nativeDiagnostic(error) {
  if (!['assert', 'let_assert'].includes(error?.gleam_error)) return {};
  const values = [];
  const add = (label, value) => values.push({ label, value: inspect(value) });
  if (error.gleam_error === 'let_assert') add('unmatched', error.value);
  else if (error.kind === 'binary_operator') {
    add('left', error.left.value); add('right', error.right.value);
  } else if (error.kind === 'function_call') {
    error.arguments.forEach((arg, i) => add(`argument ${i}`, arg.value));
  } else if (error.expression) add('value', error.expression.value);
  return { kind: error.gleam_error, values,
    ...(error.operator ? { operator: error.operator } : {}) };
}

export function nativeLocation(error) {
  if (!error?.gleam_error || typeof error.file !== 'string' || !Number.isInteger(error.line) || error.line <= 0) return {};
  let snippet = '';
  try {
    const bytes = fs.readFileSync(error.file);
    const { start, end } = error;
    snippet = Number.isInteger(start) && Number.isInteger(end) && start >= 0 && end >= start && end <= bytes.length
      ? bytes.subarray(start, end).toString('utf8')
      : bytes.toString('utf8').split('\n')[error.line - 1] ?? '';
  } catch { /* Retain the compiler's location when sources are unavailable. */ }
  return { file: error.file, line: error.line, snippet };
}
