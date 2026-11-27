export function fail(message, expected, actual) {
  const error = new Error(message);
  error.penlightAssertion = true;
  error.expected = expected;
  error.actual = actual;
  throw error;
}
export function raises(action) {
  try { action(); } catch { return; }
  fail('Expected an exception', 'exception', 'returned normally');
}
export function raises_containing(action, text) {
  let caught;
  try { action(); } catch (error) { caught = { error }; }
  if (!caught) fail('Expected an exception', text, 'returned normally');
  const actual = String(caught.error?.message ?? caught.error);
  if (!actual.includes(text)) fail('Exception text mismatch', text, actual);
}
export function matches(actual, pattern) {
  if (!new RegExp(pattern, 'u').test(actual)) fail('String should match regex', pattern, actual);
}
