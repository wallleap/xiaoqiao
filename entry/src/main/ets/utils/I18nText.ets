import { common } from '@kit.AbilityKit';
import { i18n } from '@kit.LocalizationKit';

export class I18nText {
  private static context: common.Context | undefined = undefined;

  static initialize(context: common.Context): void { I18nText.context = context; }

  static get(res: Resource): string {
    try { return I18nText.context?.resourceManager.getStringSync(res.id) ?? ''; } catch (_) { return ''; }
  }

  /** 按位置替换 %1$s／%1$d 形式占位符；不依赖 SDK 变参重载行为。 */
  static format(res: Resource, ...args: Array<string | number>): string {
    let text = I18nText.get(res);
    args.forEach((arg: string | number, index: number) => {
      const token = String(arg);
      text = text.replaceAll(`%${index + 1}$s`, token).replaceAll(`%${index + 1}$d`, token);
    });
    return text;
  }

  static isEnglish(): boolean {
    try {
      let language: string = i18n.System.getAppPreferredLanguage();
      if (language === 'default') { language = i18n.getSystemLanguage(); }
      return language.toLowerCase().startsWith('en');
    } catch (_) { return false; }
  }
}
