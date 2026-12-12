import { describe, expect, it } from '@ohos/hypium';
import { clickWhenReady, findWhenReady } from './DriverHelpers';
import { Driver, ON, abilityDelegatorRegistry } from '@kit.TestKit';
import { common } from '@kit.AbilityKit';

async function uiContext(): Promise<common.UIAbilityContext> {
  const delegator = abilityDelegatorRegistry.getAbilityDelegator();
  try { return (await delegator.getCurrentTopAbility()).context; }
  catch (_) { /* Class-only execution may start before EntryAbility is on top. */ }
  const monitor: abilityDelegatorRegistry.AbilityMonitor = { abilityName: 'EntryAbility', moduleName: 'entry' };
  await delegator.addAbilityMonitor(monitor);
  try {
    await delegator.startAbility({ bundleName: 'cn.oicode.xiaoqiao', abilityName: 'EntryAbility' });
    return (await delegator.waitAbilityMonitor(monitor, 10000)).context;
  } finally { await delegator.removeAbilityMonitor(monitor); }
}

export default function spendingNatureFlowTest() {
  describe('SpendingNatureUI', () => {
    it('manages_custom_nature_and_selects_it_from_expense_editor', 0, async () => {
      const context = await uiContext();
      const driver = Driver.create();
      await findWhenReady(driver, ON.id('ledger-tab-4'), 10000);
      await clickWhenReady(driver, ON.id('ledger-tab-4'), 10000);
      const settingsScroll = await findWhenReady(driver, ON.id('settings-scroll'), 10000);
      const settings = await settingsScroll.scrollSearch(ON.id('settings-spending-natures'));
      await settings.click();
      await findWhenReady(driver, ON.id('spending-nature-page'), 5000);
      await findWhenReady(driver, ON.text('生存保障'), 5000);
      await findWhenReady(driver, ON.text('体验享受'), 5000);
      await findWhenReady(driver, ON.text('成长提升'), 5000);
      await findWhenReady(driver, ON.text('突发支出'), 5000);
      await findWhenReady(driver, ON.id('spending-nature-create'), 5000);
      expect(await driver.screenCap(context.filesDir + '/xiaoqiao-spending-natures.png')).assertTrue();
      await clickWhenReady(driver, ON.id('spending-nature-close'), 10000);
      await findWhenReady(driver, ON.id('settings-spending-natures'), 5000);
      await clickWhenReady(driver, ON.id('ledger-tab-0'), 10000);
      await clickWhenReady(driver, ON.id('ledger-add-expense'), 10000);
      const form = await findWhenReady(driver, ON.id('expense-form-scroll'), 5000);
      const growth = await form.scrollSearch(ON.id('expense-nature-nature-growth'));
      await growth.click();
      await driver.pressBack();
      await driver.delayMs(400);
      expect(await driver.screenCap(context.filesDir + '/xiaoqiao-spending-nature-editor.png')).assertTrue();
      await clickWhenReady(driver, ON.id('expense-close'), 10000);
      await findWhenReady(driver, ON.id('ledger-add-expense'), 5000);
    });
  });
}
