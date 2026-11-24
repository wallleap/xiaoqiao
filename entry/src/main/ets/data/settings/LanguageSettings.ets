import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { i18n } from '@kit.LocalizationKit';
import { Diag } from '../Diag';

export enum AppLanguageMode {
  SYSTEM = 0,
  CHINESE = 1,
  ENGLISH = 2
}

const STORE_NAME = 'app_language';
const KEY_LANGUAGE = 'preferred_language';

/** Persisted application language; the saved mode is applied to the whole application. */
export class LanguageSettings {
  private static store: preferences.Preferences | undefined = undefined;
  private static current: AppLanguageMode = AppLanguageMode.SYSTEM;

  static initialize(context: common.Context): void {
    if (LanguageSettings.store !== undefined) { return; }
    try {
      const store = preferences.getPreferencesSync(context, { name: STORE_NAME });
      LanguageSettings.store = store;
      LanguageSettings.current = LanguageSettings.parse(store.getSync(KEY_LANGUAGE, 'system') as string);
    } catch (_) {
      LanguageSettings.store = undefined;
      LanguageSettings.current = AppLanguageMode.SYSTEM;
    }
    LanguageSettings.applyPreferredLanguage();
  }

  static mode(): AppLanguageMode { return LanguageSettings.current; }

  static apply(context: common.Context, mode: AppLanguageMode): void {
    LanguageSettings.current = mode;
    try {
      LanguageSettings.store?.putSync(KEY_LANGUAGE, LanguageSettings.value(mode));
      LanguageSettings.store?.flushSync();
    } catch (_) { /* Keep the in-memory choice even when persistence is unavailable. */ }
    LanguageSettings.applyPreferredLanguage();
  }

  private static applyPreferredLanguage(): void {
    try {
      i18n.System.setAppPreferredLanguage(LanguageSettings.languageTag(LanguageSettings.current));
    } catch (error) {
      Diag.error('LanguageSettings.applyPreferredLanguage', error);
    }
  }

  private static parse(value: string): AppLanguageMode {
    if (value === 'zh-Hans') { return AppLanguageMode.CHINESE; }
    if (value === 'en-US') { return AppLanguageMode.ENGLISH; }
    return AppLanguageMode.SYSTEM;
  }

  private static value(mode: AppLanguageMode): string {
    return mode === AppLanguageMode.CHINESE ? 'zh-Hans' : mode === AppLanguageMode.ENGLISH ? 'en-US' : 'system';
  }

  /**
   * 平台的 'default' 标签仅在应用重启后生效（具体语言标签则立即生效）。
   * 跟随系统时解析当前系统语言并直接设置对应标签，保证切换立即生效；
   * 每次启动 initialize 都会重新解析，冷启动同样跟随系统。
   */
  private static languageTag(mode: AppLanguageMode): string {
    if (mode === AppLanguageMode.CHINESE) { return 'zh-Hans'; }
    if (mode === AppLanguageMode.ENGLISH) { return 'en-US'; }
    try {
      const system = i18n.getSystemLanguage().toLowerCase();
      if (system.startsWith('zh')) { return 'zh-Hans'; }
      if (system.startsWith('en')) { return 'en-US'; }
    } catch (_) { /* Fall through to the platform default tag. */ }
    return 'default';
  }
}
