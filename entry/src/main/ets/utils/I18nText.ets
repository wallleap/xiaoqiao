import { common } from '@kit.AbilityKit';
import { i18n } from '@kit.LocalizationKit';

export class I18nText {
  private static context: common.Context | undefined = undefined;

  static initialize(context: common.Context): void { I18nText.context = context; }

  /** 资源上下文仅在 EntryAbility.onCreate 后可用；测试运行器等场景返回 false。 */
  static available(): boolean { return I18nText.context !== undefined; }

  static get(res: Resource): string {
    // 优先传完整 Resource 对象：ohosTest 测试包的 $r id 与主模块资源表不一致，
    // 裸 id 会查空；带 bundleName/moduleName 的对象可跨模块解析。
    const manager = I18nText.context?.resourceManager;
    if (manager === undefined) { return ''; }
    try { return manager.getStringSync(res); } catch (_) {
      try { return manager.getStringSync(res.id) ?? ''; } catch (_) { return ''; }
    }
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
      if (tag === 'default' || tag.length === 0) { tag = i18n.System.getSystemLanguage(); }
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
    return I18nText.currentTag().toLowerCase().startsWith('en');
  }
}
