import { Ok, Error as GleamError } from './gleam.mjs';
export function capture(action) {
  try { return new Ok(action()); }
  catch (error) { return new GleamError(String(error?.message ?? error)); }
}
