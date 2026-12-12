/**
 * Shared by tools/verify-*.mjs: host tooling paths (local DevEco Studio by default, CI sets XQ_TYPESCRIPT_PATH /
 * XQ_SDK_ROOT) and the small host stand-ins for kits, `$r` and I18nText that production modules reach.
 */
import { existsSync, readFileSync, readdirSync } from 'node:fs';

/** Recursively lists .ets files under dir, sorted; portable replacement for `rg --files` (not present on CI). */
export function listEtsFiles(dir) {
  const out = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const path = `${dir}/${entry.name}`;
    if (entry.isDirectory()) out.push(...listEtsFiles(path));
    else if (entry.name.endsWith('.ets')) out.push(path);
  }
  return out.sort();
}
const DEVECO = '/Applications/DevEco-Studio.app/Contents';
export const TYPESCRIPT_PATH = process.env.XQ_TYPESCRIPT_PATH ?? `${DEVECO}/tools/hvigor/hvigor/node_modules/typescript/lib/typescript.js`;
export const SDK_ROOT = process.env.XQ_SDK_ROOT ?? `${DEVECO}/sdk/default`;
/** Minimal stand-ins for system kits reached through pure modules (e.g. I18nText); not an emulation of HarmonyOS. */
export const HOST_KITS = {
  '@kit.LocalizationKit': { i18n: { System: { getAppPreferredLanguage: () => 'zh-Hans', getSystemLanguage: () => 'zh-Hans' } } },
  // Host checks exercise the current API 26 branch unless a script supplies its own deviceInfo.
  '@kit.BasicServicesKit': { deviceInfo: { apiAvailable: () => true, sdkApiVersion: 26 } },
  // Diag logs through hilog; set XQ_HOST_DIAG=1 to see what production code logged while tracing a failure.
  '@kit.PerformanceAnalysisKit': { hilog: { error: (_domain, _tag, _format, ...args) => {
    if (process.env.XQ_HOST_DIAG === '1') console.error('[hilog]', ...args);
  }, warn() {}, info() {}, debug() {} } },
};
/** Host replacement for the ArkTS `$r` compiler intrinsic: keeps the resource key as id. */
export const hostResource = key => ({ id: String(key).replace(/^app\.\w+\./, ''), bundleName: '', moduleName: '', params: [] });
const baseStrings = new Map(JSON.parse(readFileSync(new URL('../entry/src/main/resources/base/element/string.json', import.meta.url), 'utf8'))
  .string.map(({ name, value }) => [name, value]));
/** Resolves a hostResource against the base (zh-Hans) string table, like I18nText.get on device. */
export const hostText = res => baseStrings.get(typeof res === 'string' ? res.replace(/^app\.\w+\./, '') : res?.id) ?? '';
/** `$r('app.string.*')` source references whose base text equals `text`, for checks written against literal UI copy. */
export const resourceRefs = text => [...baseStrings].filter(([, value]) => value === text).map(([name]) => `$r('app.string.${name}')`);
/** Drop-in for I18nText in extracted method sandboxes: same get/format contract, base string table. */
export const hostI18nText = {
  get: hostText,
  format: (res, ...args) => args.reduce((text, arg, i) =>
    text.replaceAll(`%${i + 1}$s`, String(arg)).replaceAll(`%${i + 1}$d`, String(arg)), hostText(res)),
};
/** Context for the real I18nText.initialize, so production modules resolve strings from the base table.
 *  Accepts both a bare id (legacy call shape) and the full Resource object (production call shape). */
export const hostContext = { resourceManager: { getStringSync: value => typeof value === 'object' && value !== null ? hostText(value) : hostText({ id: value }) } };
for (const [name, path] of [['XQ_TYPESCRIPT_PATH', TYPESCRIPT_PATH], ['XQ_SDK_ROOT', SDK_ROOT]]) {
  if (!existsSync(path)) throw new Error(`Host tooling not found at ${path}; set ${name}`);
}
