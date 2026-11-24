import { common } from '@kit.AbilityKit';
import { i18n } from '@kit.LocalizationKit';

export class I18nText {
  private static context: common.Context | undefined = undefined;

  static initialize(context: common.Context): void { I18nText.context = context; }

  static get(res: Resource): string {
    try { return I18nText.context?.resourceManager.getStringSync(res.id) ?? ''; } catch (_) { return ''; }
  }

  static isEnglish(): boolean {
    try {
      let language: string = i18n.System.getAppPreferredLanguage();
      if (language === 'default') { language = i18n.getSystemLanguage(); }
      return language.toLowerCase().startsWith('en');
    } catch (_) { return false; }
  }
}
