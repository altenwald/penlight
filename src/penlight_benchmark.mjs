// Native clock/environment boundary and observable result sink; no benchmark policy.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
const compiler=()=>{try{return execFileSync('gleam',['--version'],{encoding:'utf8'}).trim();}catch{return 'unknown';}};
import { List, Ok, Error as Err } from './gleam.mjs';
export let lastResult;
export function consume(value) {
  if(value && typeof value.then === 'function') throw Error('Benchmarks must be synchronous; Promise results are unsupported');
  lastResult=value;
}
export const available=()=> !process.env.NODE_V8_COVERAGE && !process.env.PENLIGHT_ACTIVE_COVERAGE;
export const timestamp=()=>new Date().toISOString();
export const metadata=()=>List.fromArray(Object.entries({target:'javascript',runtime:process.version,compiler:compiler(),logical_cpus:String(os.cpus().length),engine:process.versions.v8,os:os.platform(),os_release:os.release(),arch:os.arch(),cpu:os.cpus()[0]?.model??'unknown',clock:'performance.now',process_model:'single process; sequential cases'}));
export function save_new(p,text) {
  let fd;
  try { fs.mkdirSync(path.dirname(p),{recursive:true}); fd=fs.openSync(p,'wx'); fs.writeFileSync(fd,text); fs.closeSync(fd); return new Ok(undefined); }
  catch(e) { if(fd!==undefined) { try{fs.closeSync(fd);}catch{} try{fs.unlinkSync(p);}catch{} } return new Err(e.message); }
}
