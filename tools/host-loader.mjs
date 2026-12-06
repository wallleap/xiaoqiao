/**
 * Lightweight loader for production .ets modules in host test suites: transpiles with the TypeScript
 * compiler from host-env.mjs and executes the CommonJS output. System kits resolve to the HOST_KITS
 * stand-ins, `$r` to hostResource; any other non-relative import throws, so suites that accidentally
 * reach RDB, window or file APIs fail loudly instead of silently testing a stub.
 */
import { TYPESCRIPT_PATH, HOST_KITS, hostResource } from './host-env.mjs';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import { resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const ts = createRequire(import.meta.url)(TYPESCRIPT_PATH);

/** Production module root: loadEts resolves absolute paths, pass entries as ETS_BASE + '/core/money/Money.ets'. */
export const ETS_BASE = resolve(root, 'entry/src/main/ets');

/** Transpile-and-execute loader with a per-suite module cache (one instance per process is enough). */
export function createLoader(extraKits = {}) {
  const kits = { ...HOST_KITS, ...extraKits };
  const cache = new Map();
  function load(path) {
    path = resolve(path);
    if (cache.has(path)) return cache.get(path).exports;
    const module = { exports: {} };
    cache.set(path, module);
    const source = readFileSync(path, 'utf8');
    const output = ts.transpileModule(source, {
      compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS },
      reportDiagnostics: true,
    });
    const errors = (output.diagnostics ?? []).filter(d => d.category === ts.DiagnosticCategory.Error);
    assert.equal(errors.length, 0, ts.formatDiagnosticsWithColorAndContext(errors,
      { getCurrentDirectory: () => root, getCanonicalFileName: f => f, getNewLine: () => '\n' }));
    vm.runInThisContext(`(function(require,module,exports,$r){${output.outputText}\n})`, { filename: path })((id) => {
      if (id in kits) return kits[id];
      assert.ok(id.startsWith('.'), `Native/external import forbidden in host suite: ${id}`);
      return load(resolve(dirname(path), id + '.ets'));
    }, module, module.exports, hostResource);
    return module.exports;
  }
  return load;
}
