import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Diag } from '../Diag';

const STORE_NAME = 'app_week_start';
const KEY_WEEK_START = 'week_start_day';

/** 一周起始日，1=周一 … 7=周日；默认周一。 */
export class WeekStartSettings {
  private static current: number = 1;

  static initialize(context: common.Context): void {
    try {
      const store = preferences.getPreferencesSync(context, { name: STORE_NAME });
      const saved = store.getSync(KEY_WEEK_START, 1) as number;
      WeekStartSettings.current = saved >= 1 && saved <= 7 ? saved : 1;
    } catch (error) {
      Diag.error('WeekStartSettings.initialize', error);
      WeekStartSettings.current = 1;
    }
  }

  static day(): number { return WeekStartSettings.current; }

  static apply(context: common.Context, day: number): void {
    if (day < 1 || day > 7) { return; }
    WeekStartSettings.current = day;
    try {
      const store = preferences.getPreferencesSync(context, { name: STORE_NAME });
      store.putSync(KEY_WEEK_START, day);
      store.flushSync();
    } catch (error) {
      Diag.error('WeekStartSettings.apply', error);
    }
  }
}
