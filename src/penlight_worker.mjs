import { nativeDiagnostic, nativeLocation } from './penlight_diagnostic.mjs';
import { pathToFileURL } from 'node:url';
Error.stackTraceLimit = 100;
process.once('message', async ({ mode, module, name, coverage: enabled = false }) => {
  let session;
  try {
    if (mode === 'discover') {
      const exports = await import(pathToFileURL(module).href);
      process.send({ names: Object.keys(exports).filter(n => typeof exports[n] === 'function' && exports[n].length === 0) }, () => process.exit(0));
      return;
    }
    if (enabled) {
      process.env.PENLIGHT_ACTIVE_COVERAGE = "1";
      const { Session } = await import('node:inspector/promises');
      session = new Session(); session.connect();
      await session.post('Profiler.enable');
      await session.post('Profiler.startPreciseCoverage', { callCount: true, detailed: true });
    }
    const start = performance.now();
    let failure;
    try {
      const exports = await import(pathToFileURL(module).href);
      await exports[name]();
    } catch (error) {
      failure = { message: String(error?.message ?? error), stack: String(error?.stack ?? ''),
        ...nativeDiagnostic(error), ...nativeLocation(error) };
    }
    const ms = performance.now() - start;
    let coverage = [];
    if (session) {
      ({ result: coverage } = await session.post('Profiler.takePreciseCoverage'));
      await session.post('Profiler.stopPreciseCoverage'); session.disconnect();
    }
    process.send({ status: failure ? 'fail' : 'pass', detail: failure, ms, coverage }, () => process.exit(0));
  } catch (error) {
    session?.disconnect();
    process.send({ infrastructureError: String(error?.stack ?? error) }, () => process.exit(2));
  }
});
