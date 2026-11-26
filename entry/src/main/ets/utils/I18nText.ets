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

  private static currentTag(): string {
    try {
      let tag: string = i18n.System.getAppPreferredLanguage();
      if (tag === 'default' || tag.length === 0) { tag = i18n.getSystemLanguage(); }
      return tag;
    } catch (_) { return 'zh-Hans'; }
  }

  private static formatTitle(year: number, month: number, day: number,
    options: Intl.DateTimeFormatOptions, fallback: string): string {
    try {
      return new Intl.DateTimeFormat(I18nText.currentTag(), options).format(new Date(year, month - 1, day));
    } catch (_) { return fallback; }
  }

  /** 年月标题：中文“2026年11月”，英文“Nov 2026”。 */
  static monthTitle(year: number, month: number): string {
    return I18nText.formatTitle(year, month, 1, { year: 'numeric', month: 'short' }, `${year}/${month}`);
  }

  /** 年份标题：中文“2026年”，英文“2026”。 */
  static yearTitle(year: number): string {
    return I18nText.formatTitle(year, 1, 1, { year: 'numeric' }, `${year}`);
  }

  /** 月份标题：中文“11月”，英文“Nov”。 */
  static monthOnlyTitle(month: number): string {
    return I18nText.formatTitle(2026, month, 1, { month: 'short' }, `${month}`);
  }

  /** 账目日期分组标题。本地日历年内显示月日，跨年时显示完整日期。 */
  static ledgerDayTitle(date: string, currentYear: number = new Date().getFullYear()): string {
    const parts = /^(\d{4})-(\d{2})-(\d{2})$/.exec(date);
    if (parts === null) { return date; }
    const year = Number(parts[1]);
    const month = Number(parts[2]);
    const day = Number(parts[3]);
    if (year === currentYear) {
      return I18nText.formatTitle(year, month, day, { month: 'short', day: 'numeric' }, `${month}/${day}`);
    }
    return I18nText.formatTitle(year, month, day, { year: 'numeric', month: 'short', day: 'numeric' }, `${year}/${month}/${day}`);
  }

  static isEnglish(): boolean {
    try {
      let language: string = i18n.System.getAppPreferredLanguage();
      if (language === 'default') { language = i18n.getSystemLanguage(); }
      return language.toLowerCase().startsWith('en');
    } catch (_) { return false; }
  }
}
