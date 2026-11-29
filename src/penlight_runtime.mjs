// Platform I/O only; no report rendering, configuration or result policy.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { Ok, Error as Err, List } from './gleam.mjs';
import { assets as files } from './penlight_assets.mjs';
export const args = () => List.fromArray(process.argv.slice(2));
export const color = () => !('NO_COLOR' in process.env);
export const read = p => { try { return new Ok(fs.readFileSync(p, 'utf8')); } catch(e) { return new Err(e.message); } };
export const write = (p,s) => { try { fs.mkdirSync(path.dirname(p),{recursive:true}); fs.writeFileSync(p,s); return new Ok(undefined); } catch(e) { return new Err(e.message); } };
export const exists = p => fs.existsSync(p);
export const basename = p => path.basename(p);
export const exit_code = c => { process.exitCode=c; };
export function input(prompt) {
  process.stdout.write(prompt); const bytes=[]; const b=Buffer.alloc(1);
  while (true) { let n; try { n=fs.readSync(0,b,0,1,null); } catch { return 'q'; } if (!n) return bytes.length ? Buffer.from(bytes).toString('utf8').trim() : 'q'; if(b[0]===10) return Buffer.from(bytes).toString('utf8').trim(); bytes.push(b[0]); }
}
export const temporary = () => fs.mkdtempSync(path.join(os.tmpdir(),'penlight-compare-'));
export const remove = p => { fs.rmSync(p,{recursive:true,force:true}); };
export function assets(dir) { try { fs.mkdirSync(dir,{recursive:true}); for(const [name,b] of Object.entries(files)) fs.writeFileSync(path.join(dir,name),Buffer.from(b,'base64')); return new Ok(undefined); } catch(e) { return new Err(e.message); } }
export function command(args, done) {
  const proc=spawn('gleam',args.toArray(),{stdio:['ignore','pipe','pipe']}); let log='', finished=false;
  const finish=(code)=>{ if(!finished){finished=true;done(code,log);} };
  const append=b=>{process.stdout.write(b);log=(log+b.toString()).slice(-65536);};
  proc.stdout.on('data',append);proc.stderr.on('data',append);
  proc.once('error',e=>{log+=e.message;finish(2);});proc.once('close',code=>finish(code??2));
}

export const now = () => performance.now();
