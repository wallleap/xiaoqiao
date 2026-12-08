import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Diag } from '../Diag';

const STORE_NAME = 'app_installment_budget';
const KEY_BY_PERIOD = 'by_period';

/** 分期金额是否按还款周期计入预算；默认关闭，保持原始消费一次性计入。 */
export class InstallmentBudgetSettings {
  private static current: boolean = false;

  static initialize(context: common.Context): void {
    try {
      const store = preferences.getPreferencesSync(context, { name: STORE_NAME });
      InstallmentBudgetSettings.current = store.getSync(KEY_BY_PERIOD, false) as boolean;
    } catch (error) {
      Diag.error('InstallmentBudgetSettings.initialize', error);
      InstallmentBudgetSettings.current = false;
    }
  }

  static enabled(): boolean { return InstallmentBudgetSettings.current; }

  static apply(context: common.Context, enabled: boolean): void {
    InstallmentBudgetSettings.current = enabled;
    try {
      const store = preferences.getPreferencesSync(context, { name: STORE_NAME });
      store.putSync(KEY_BY_PERIOD, enabled);
      store.flushSync();
    } catch (error) {
      Diag.error('InstallmentBudgetSettings.apply', error);
    }
  }
}
