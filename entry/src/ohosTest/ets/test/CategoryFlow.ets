import { common } from '@kit.AbilityKit';
import { clickWhenReady, findWhenReady } from './DriverHelpers';
import { Driver, ON, abilityDelegatorRegistry } from '@kit.TestKit';
import { describe, expect, it } from '@ohos/hypium';

async function uiContext(): Promise<common.UIAbilityContext> {
  const delegator = abilityDelegatorRegistry.getAbilityDelegator();
  try { return (await delegator.getCurrentTopAbility()).context; }
  catch (_) { /* Class-only execution can start before EntryAbility is on top. */ }
  const monitor: abilityDelegatorRegistry.AbilityMonitor = { abilityName: 'EntryAbility', moduleName: 'entry' };
  await delegator.addAbilityMonitor(monitor);
  try {
    await delegator.startAbility({ bundleName: 'cn.oicode.xiaoqiao', abilityName: 'EntryAbility' });
    return (await delegator.waitAbilityMonitor(monitor, 10000)).context;
  } finally { await delegator.removeAbilityMonitor(monitor); }
}

export default function categoryFlowTest() {
  describe('CategoryUI', () => {
    it('shows_multi_level_category_management_and_editor', 0, async () => {
      const context = await uiContext();
      const driver = Driver.create();
      await findWhenReady(driver, ON.id('ledger-tab-4'), 10000);
      await clickWhenReady(driver, ON.id('ledger-tab-4'), 10000);
      const settingsScroll = await findWhenReady(driver, ON.id('settings-scroll'), 10000);
      await (await settingsScroll.scrollSearch(ON.id('settings-categories'))).click();
      await findWhenReady(driver, ON.id('category-management-page'), 5000);
      await findWhenReady(driver, ON.text('餐饮'), 5000);
      const childCount = await driver.waitForComponent(
        ON.text('5 个子分类').within(ON.id('category-row-expense-food')), 5000);
      expect(childCount !== null).assertTrue();
      await findWhenReady(driver, ON.text('交通'), 5000);
      expect(await driver.screenCap(context.filesDir + '/xiaoqiao-categories.png')).assertTrue();
      await clickWhenReady(driver, ON.id('category-create'), 10000);
      await findWhenReady(driver, ON.id('category-name'), 5000);
      await findWhenReady(driver, ON.id('category-parent'), 5000);
      await findWhenReady(driver, ON.id('category-icon-food'), 5000);
      expect(await driver.screenCap(context.filesDir + '/xiaoqiao-category-editor.png')).assertTrue();
      await driver.pressBack();
      await driver.delayMs(500);
      await clickWhenReady(driver, ON.id('category-close'), 10000);
      await findWhenReady(driver, ON.id('settings-categories'), 5000);
    });
  });
}
