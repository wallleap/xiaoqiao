#!/usr/bin/env node
/**
 * Runs every host check: tools/verify-*.mjs (production ArkTS logic via the TypeScript transpiler) and
 * docs/database/verify_*.py (generated migrations on in-memory SQLite). No device, network or user data.
 *
 *   node tools/run-host-checks.mjs            # all checks
 *   node tools/run-host-checks.mjs book p0    # only checks whose path contains "book" or "p0"
 *
 * Tool paths come from tools/host-env.mjs (XQ_TYPESCRIPT_PATH / XQ_SDK_ROOT). Exits 1 if any check fails.
 */
import { readdirSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import path from 'node:path';

const root = path.resolve(import.meta.dirname, '..');
const dbDir = path.join(root, 'docs/database');
const filters = process.argv.slice(2);
const list = (dir, pattern) => readdirSync(dir).filter(name => pattern.test(name)).sort();
const checks = [
  ...list(path.join(root, 'tools'), /^verify-.*\.mjs$/).map(name =>
    ({ name: 'tools/' + name, command: process.execPath, args: ['tools/' + name], cwd: root })),
  // unittest also runs files without a __main__ guard; cwd keeps the validators' sibling imports working.
  ...list(dbDir, /^verify_.*\.py$/).map(name =>
    ({ name: 'docs/database/' + name, command: 'python3', args: ['-m', 'unittest', '-q', name.slice(0, -3)], cwd: dbDir })),
].filter(check => filters.length === 0 || filters.some(filter => check.name.includes(filter)));

if (checks.length === 0) {
  console.error(`No host checks match: ${filters.join(' ')}`);
  process.exit(1);
}
const failures = [];
const started = Date.now();
for (const check of checks) {
  const begin = Date.now();
  const result = spawnSync(check.command, check.args, { cwd: check.cwd, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
  const seconds = ((Date.now() - begin) / 1000).toFixed(1);
  if (result.status === 0) {
    console.log(`PASS ${check.name} (${seconds}s)`);
    continue;
  }
  failures.push(check.name);
  const output = `${result.stdout ?? ''}${result.stderr ?? ''}${result.error ? String(result.error) : ''}`.trimEnd().split('\n');
  console.log(`FAIL ${check.name} (${seconds}s, exit ${result.status ?? result.signal})`);
  console.log(output.slice(-40).map(line => '    ' + line).join('\n'));
  if (process.env.GITHUB_ACTIONS === 'true') console.log(`::error file=${check.name}::host check failed`);
}
const total = ((Date.now() - started) / 1000).toFixed(1);
console.log(`\n${checks.length - failures.length}/${checks.length} host checks passed in ${total}s.`);
if (failures.length > 0) {
  console.log('Failed:\n' + failures.map(name => '  ' + name).join('\n'));
  process.exit(1);
}
