import { abilityDelegatorRegistry, TestRunner } from '@kit.TestKit';
import { Hypium } from '@ohos/hypium';
import { util } from '@kit.ArkTS';

export default class OpenHarmonyTestRunner implements TestRunner {
  onPrepare(): void {}

  async onRun(): Promise<void> {
    // Set before any ability is launched: device automation never writes the user's ledger.
    AppStorage.setOrCreate('ledgerDatabaseName', 'xiaoqiao_app_test_ui_' + util.generateRandomUUID() + '.db');
    // Load UiTest after the framework has registered the ability delegator.
    const suite = await import('../test/List.test');
    const args = abilityDelegatorRegistry.getArguments();
    // UI 流程包含滑动、Sheet 与多级页面跳转，远超 hypium 默认 5 秒用例超时；
    // 未显式传参时统一放宽到 30 秒，避免用例被误杀后 RPC 泄漏污染后续用例。
    if (args?.parameters !== undefined && args.parameters['-s timeout'] === undefined) {
      args.parameters['-s timeout'] = '30000';
    }
    Hypium.hypiumTest(abilityDelegatorRegistry.getAbilityDelegator(), args, suite.default);
  }
}
