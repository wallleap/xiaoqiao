import { describe, it, expect } from '@ohos/hypium';
import { clickWhenReady, appearsWhenReady, findWhenReady } from './DriverHelpers';
import { Driver, ON, On, Component, abilityDelegatorRegistry } from '@kit.TestKit';
import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { LedgerWorkspace } from '../../../main/ets/data/rdb/LedgerWorkspace';
import { Money } from '../../../main/ets/core/money/Money';
import { I18nText } from '../../../main/ets/utils/I18nText';
import { previewEntries } from '../../../main/ets/presentation/ledger/LedgerOverview';

async function waitForAbsence(driver: Driver, selector: On): Promise<void> {
  for (let attempt = 0; attempt < 20; attempt++) {
    if (await driver.findComponent(selector) === null) {
      return;
    }
    await driver.delayMs(50);
  }
  throw new Error('EXPECTED_UI_ELEMENT_TO_DISAPPEAR');
}

async function checkSearch(driver: Driver, context: common.UIAbilityContext): Promise<void> {
  const name = AppStorage.get<string>('ledgerDatabaseName');
  if (name === undefined) { throw new Error('MISSING_TEST_LEDGER'); }
  const workspace = await LedgerWorkspace.open(context, name);
  const date = new Date();
  const localDate = String(date.getFullYear()) + '-' + String(date.getMonth() + 1).padStart(2, '0') +
    '-' + String(date.getDate()).padStart(2, '0');
  const amount = Money.parse('4', workspace.currency);
  const zero = Money.parse('0', workspace.currency);
  await workspace.saveExpense({ id: 'home-search-metro', bookId: workspace.bookId(), categoryId: 'expense-transport',
    gross: amount, discount: zero, bookPaid: amount, includeInAssets: false, includeInBudget: false,
    note: '地铁验收', occurredAtMs: date.getTime(), localDate: localDate,
    timezone: Intl.DateTimeFormat().resolvedOptions().timeZone, offsetMinutes: -date.getTimezoneOffset() });

  await clickWhenReady(driver, ON.id('ledger-search-action'), 10000, 'G:search-action');
  const input = await findWhenReady(driver, ON.id('ledger-search-input'), 5000, 'H:search-input');
  await input.inputText('地铁');
  // 搜索结果行标题按“分类 (备注)”呈现，与首页账目行同一规则。
  expect(await appearsWhenReady(driver, ON.text('交通 (地铁验收)'), 8000)).assertTrue();
  await input.inputText('不存在的账目');
  expect(await appearsWhenReady(driver, ON.text('没有找到相关账单'), 8000)).assertTrue();
  expect(await driver.findComponent(ON.text('地铁验收'))).assertNull();
  await driver.pressBack();
  if (await driver.findComponent(ON.id('ledger-search-input')) !== null) { await driver.pressBack(); }
  await waitForAbsence(driver, ON.id('ledger-search-input'));
  // 搜索夹具写完即删：全量套件共享同一账本，残留条目会让依赖空首页的用例失败。
  await workspace.deleteEntry('home-search-metro');
}

export default function ledgerHomeTest() {
  describe('LedgerHomeUI', () => {
    it('empty_preview_and_filter', 0, async () => {
      const delegator = abilityDelegatorRegistry.getAbilityDelegator();
      await delegator.startAbility({ bundleName: 'cn.oicode.xiaoqiao', abilityName: 'EntryAbility' });
      const driver = Driver.create();
      await findWhenReady(driver, ON.text('日常账本'), 10000, 'A:home-title');
      const ability = await delegator.getCurrentTopAbility();
      I18nText.initialize(ability.context);
      AppStorage.setOrCreate('ledgerPreview', false);
      try {
        await findWhenReady(driver, ON.text('开始记第一笔账'), 5000, 'B:empty-cta');
        const illustration = await findWhenReady(driver, ON.id('ledger-empty-illustration'), 5000);
        const illustrationBounds = await illustration.getBounds();
        const illustrationWidth = illustrationBounds.right - illustrationBounds.left;
        const illustrationHeight = illustrationBounds.bottom - illustrationBounds.top;
        expect(illustrationWidth > 300).assertTrue();
        // The empty-state mascot uses a 6:5 canvas (160 × 133⅓ vp).
        expect(Math.abs(illustrationWidth * 5 / 6 - illustrationHeight) <= 2).assertTrue();
        expect(await driver.screenCap(ability.context.filesDir + '/xiaoqiao-home-empty.png')).assertTrue();
        // Short content accepts a drag and springs back without moving the fixed navigation.
        const emptyScroll = await driver.findComponent(ON.id('ledger-scroll'));
        const emptyViewport = await emptyScroll.getBounds();
        const emptyNav = await driver.findComponent(ON.id('ledger-book-selector'));
        const emptyTab = await driver.findComponent(ON.id('ledger-tab-0'));
        const emptyNavBefore = await emptyNav.getBounds();
        const emptyTabBefore = await emptyTab.getBounds();
        // The month selector lives in the HDS title, with the summary below it.
        const titleFrame = await (await driver.findComponent(ON.id('ledger-navigation-title'))).getBounds();
        const initialSummary = await (await driver.findComponent(ON.id('ledger-summary'))).getBounds();
        const initialFilters = await (await driver.findComponent(ON.id('ledger-filter-placeholder'))).getBounds();
        expect(Math.abs(initialFilters.top - initialSummary.bottom - 24 * (titleFrame.bottom - titleFrame.top) / 56) <= 2).assertTrue();
        const month = await (await driver.findComponent(ON.id('ledger-month-selector'))).getBounds();
        expect(month.top >= titleFrame.top && month.bottom <= titleFrame.bottom).assertTrue();
        expect(initialSummary.top >= titleFrame.bottom).assertTrue();
        const firstEntryAction = await driver.findComponent(ON.text('开始记第一笔账'));
        expect((await firstEntryAction.getBounds()).bottom < emptyTabBefore.top).assertTrue();
        const emptyCenter = Math.round((emptyViewport.left + emptyViewport.right) / 2);
        await driver.swipe(emptyCenter, emptyViewport.top + 900, emptyCenter, emptyViewport.top + 1500, 600);
        await driver.delayMs(600);
        // Wait for the short-content spring to settle.
        // 滑动后重新查找组件：HDS 导航重组会让滑动前获取的句柄失效，复用旧句柄会让 RPC 永久挂起。
        expect((await (await driver.findComponent(ON.id('ledger-book-selector'))).getBounds()).top).assertEqual(emptyNavBefore.top);
        expect((await (await driver.findComponent(ON.id('ledger-tab-0'))).getBounds()).top).assertEqual(emptyTabBefore.top);
        const statistics = await driver.findComponent(ON.id('ledger-tab-1'));
        await statistics.click();
        // HdsTabs 转场期间 uitest 对重组中节点的 RPC 会永久挂起，先让转场落地再查找。
        await driver.delayMs(1200);
        await findWhenReady(driver, ON.id('statistics-page'), 5000, 'C:stats-page');
        await findWhenReady(driver, ON.text('暂无收支数据'), 5000, 'D:stats-empty');
        expect(await driver.screenCap(ability.context.filesDir + '/xiaoqiao-statistics-empty.png')).assertTrue();
        await clickWhenReady(driver, ON.id('ledger-tab-0'), 10000);
        await findWhenReady(driver, ON.text('日常账本'), 5000, 'E:home-back');
        AppStorage.setOrCreate('ledgerPreview', true);
        let lunchCard: Component | undefined;
        try {
          lunchCard = await findWhenReady(driver, ON.id('preview-lunch'), 5000, 'F:preview-row');
        } catch (e) {
          await driver.screenCap(ability.context.filesDir + '/xq-preview-timeout.png');
          throw new Error('PREVIEW_ROW_TIMEOUT');
        }
        expect(await appearsWhenReady(driver, ON.text('餐饮').within(ON.id('preview-lunch')), 5000)).assertTrue();
        expect(await appearsWhenReady(driver, ON.text('交通').within(ON.id('preview-metro')), 5000)).assertTrue();
        let lunchSubtitle: Component | undefined;
        try {
          lunchSubtitle = await findWhenReady(driver, ON.id('ledger-entry-subtitle-preview-lunch'), 5000);
        } catch (e) {
          await driver.screenCap(ability.context.filesDir + '/xq-subtitle-timeout.png');
          throw new Error('SUBTITLE_TIMEOUT');
        }
        expect(await lunchSubtitle.getText()).assertEqual('12:30');
        expect(await (await findWhenReady(driver, ON.id('ledger-original-preview-lunch'), 5000)).getText()).assertEqual('¥30.00');
        expect(await (await driver.findComponent(ON.id('ledger-discount-value-preview-lunch'))).getText()).assertEqual('优惠 2.00');
        expect(await driver.findComponent(ON.id('ledger-discount-preview-metro'))).assertNull();
        expect(await driver.findComponent(ON.text('今天'))).assertNull();
        expect(await (await driver.findComponent(ON.id('ledger-day-expense-2026-10-28'))).getText()).assertEqual('支 32.00');
        expect(await (await driver.findComponent(ON.id('ledger-day-income-2026-10-25'))).getText()).assertEqual('收 8,600.00');
        expect(await driver.findComponent(ON.text('12:30 · 餐饮 · 微信零钱'))).assertNull();
        const categoryDisc = await (await driver.findComponent(ON.id('ledger-category-disc-preview-lunch'))).getBounds();
        const categoryGlyph = await (await driver.findComponent(ON.id('ledger-category-glyph-preview-lunch'))).getBounds();
        expect(categoryGlyph.right - categoryGlyph.left < (categoryDisc.right - categoryDisc.left) * 0.7).assertTrue();
        expect(Math.abs((categoryGlyph.left + categoryGlyph.right) - (categoryDisc.left + categoryDisc.right)) <= 2).assertTrue();
        expect(Math.abs((categoryGlyph.top + categoryGlyph.bottom) - (categoryDisc.top + categoryDisc.bottom)) <= 2).assertTrue();
        const cardBounds = await lunchCard.getBounds();
        expect(cardBounds.right - cardBounds.left > 400).assertTrue();
        const lunchTitle = await findWhenReady(driver, ON.text('餐饮').within(ON.id('preview-lunch')), 5000);
        const titleBounds = await lunchTitle.getBounds();
        const images = await driver.findComponents(ON.type('Image'));
        let categoryImageFound = false;
        for (const image of images) {
          const iconBounds = await image.getBounds();
          if (iconBounds.left >= cardBounds.left && iconBounds.right <= cardBounds.right &&
            iconBounds.top >= cardBounds.top && iconBounds.bottom <= cardBounds.bottom) {
            expect(titleBounds.left - iconBounds.right > (iconBounds.right - iconBounds.left) * 0.2).assertTrue();
            categoryImageFound = true;
            break;
          }
        }
        expect(categoryImageFound).assertTrue();
        const lunchAmount = await driver.findComponent(ON.text('28.00'));
        const amountBounds = await lunchAmount.getBounds();
        expect(cardBounds.right - amountBounds.right > (cardBounds.right - cardBounds.left) * 0.02).assertTrue();
        expect(await driver.screenCap(ability.context.filesDir + '/xiaoqiao-home-preview.png')).assertTrue();
        const filterButtonBefore = await (await driver.findComponent(ON.id('ledger-filter-action'))).getBounds();
        const filterPlaceholder = await (await driver.findComponent(ON.id('ledger-filter-placeholder'))).getBounds();
        expect(Math.abs(filterButtonBefore.right - filterPlaceholder.right) <= 2).assertTrue();
        // The title changes content, while the HDS title frame and bottom tabs stay fixed.
        const tab = await driver.findComponent(ON.id('ledger-tab-0'));
        const navigationBefore = await (await driver.findComponent(ON.id('ledger-navigation-title'))).getBounds();
        const tabBefore = await tab.getBounds();
        const summaryBefore = await (await driver.findComponent(ON.id('ledger-summary'))).getBounds();
        AppStorage.setOrCreate('ledgerScrollPreview', true);
        const scroll = await driver.findComponent(ON.id('ledger-scroll'));
        const viewport = await scroll.getBounds();
        const center = Math.round((viewport.left + viewport.right) / 2);
        await driver.swipe(center, viewport.bottom - 400, center, viewport.top + 400, 1200);
        const movedSummary = await driver.findComponent(ON.id('ledger-summary'));
        if (movedSummary !== null) {
          expect((await movedSummary.getBounds()).top < summaryBefore.top - 100).assertTrue();
        }
        await driver.delayMs(300); // Capture the native gradient blur after the first scroll settles.
        expect(await driver.screenCap(ability.context.filesDir + '/xiaoqiao-home-gradient-header.png')).assertTrue();
        const pinned = await (await driver.findComponent(ON.id('ledger-navigation-filters'))).getBounds();
        expect(Math.abs(pinned.top - navigationBefore.top) <= 2).assertTrue();
        expect(Math.abs(pinned.bottom - navigationBefore.bottom) <= 2).assertTrue();
        expect(await driver.findComponent(ON.id('ledger-book-selector'))).assertNull();
        expect(await driver.findComponent(ON.id('ledger-search-action'))).assertNull();
        expect((await driver.findComponents(ON.id('ledger-filters'))).length).assertEqual(1);
        expect(Math.abs((await (await driver.findComponent(ON.id('ledger-filter-action'))).getBounds()).right -
          filterButtonBefore.right) <= 2).assertTrue();
        ability.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
        await driver.delayMs(400);
        expect(await driver.screenCap(ability.context.filesDir + '/xiaoqiao-home-filter-dark.png')).assertTrue();
        ability.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
        await driver.delayMs(400);
        expect(await driver.screenCap(ability.context.filesDir + '/xiaoqiao-home-filter-light.png')).assertTrue();
        let tail: Component | null = null;
        for (let attempt = 0; attempt < 12; attempt++) {
          tail = await driver.findComponent(ON.id('preview-scroll-tail'));
          if (tail !== null) {
            const bounds = await tail.getBounds();
            if (bounds.bottom < tabBefore.top && bounds.top > navigationBefore.bottom) { break; }
          }
          await driver.swipe(center, tabBefore.top - 120, center, navigationBefore.bottom + 180, 2200);
        }
        expect(await driver.screenCap(ability.context.filesDir + '/xiaoqiao-home-scroll-diagnostic.png')).assertTrue();
        if (tail === null) { throw new Error('SCROLL_TAIL_NOT_VISIBLE'); }
        const tailBounds = await tail.getBounds();
        const navigationAfter = await (await driver.findComponent(ON.id('ledger-navigation-title'))).getBounds();
        const tabAfter = await (await driver.findComponent(ON.id('ledger-tab-0'))).getBounds();
        expect(navigationAfter.top).assertEqual(navigationBefore.top);
        expect(navigationAfter.bottom).assertEqual(navigationBefore.bottom);
        expect(tabAfter.top).assertEqual(tabBefore.top);
        expect(tabAfter.bottom).assertEqual(tabBefore.bottom);
        expect(tailBounds.top > navigationAfter.bottom).assertTrue();
        expect(tailBounds.bottom < tabAfter.top).assertTrue();
        expect(Math.abs((await (await driver.findComponent(ON.id('ledger-navigation-filters'))).getBounds()).top - pinned.top) <= 2).assertTrue();
        // The fallback keeps the same native sticky geometry on systems without API 26 materials.
        AppStorage.setOrCreate('ledgerForceLegacyMaterials', true);
        await findWhenReady(driver, ON.id('ledger-filter-surface-legacy'), 5000);
        expect(Math.abs((await (await driver.findComponent(ON.id('ledger-navigation-filters'))).getBounds()).top - pinned.top) <= 2).assertTrue();
        const pinnedFilter = await driver.findComponent(ON.id('ledger-filter-action'));
        await pinnedFilter.click();
        await findWhenReady(driver, ON.text('筛选账目'), 5000);
        await driver.pressBack();
        await waitForAbsence(driver, ON.text('筛选账目'));
        AppStorage.setOrCreate('ledgerForceLegacyMaterials', false);
        await driver.delayMs(600); // The previous HDS sheet's visual exit outlasts accessibility detachment.
        expect(await driver.screenCap(ability.context.filesDir + '/xiaoqiao-home-scrolled.png')).assertTrue();
        // Reproduce switching to an empty kind while already docked: the wallet has expenses but no income.
        await clickWhenReady(driver, ON.id('ledger-filter-action'), 10000);
        await findWhenReady(driver, ON.text('资金账户'), 5000);
        await clickWhenReady(driver, ON.text('微信零钱'), 10000);
        await clickWhenReady(driver, ON.text('完成'), 10000);
        await waitForAbsence(driver, ON.text('资金账户'));
        await driver.delayMs(600);
        await clickWhenReady(driver, ON.text('收入').within(ON.id('ledger-filters')), 10000);
        await findWhenReady(driver, ON.text('没有符合条件的账目'), 5000);
        await driver.delayMs(400); // Wait for the list's content-size clamp and HDS title update.
        const emptyPinned = await (await findWhenReady(driver, ON.id('ledger-navigation-filters'), 5000)).getBounds();
        expect(emptyPinned.top).assertEqual(pinned.top);
        expect(emptyPinned.bottom).assertEqual(pinned.bottom);
        expect(await driver.findComponent(ON.id('ledger-book-selector'))).assertNull();
        expect((await driver.findComponents(ON.id('ledger-filters'))).length).assertEqual(1);
        expect(await driver.screenCap(ability.context.filesDir + '/xiaoqiao-home-pinned-empty.png')).assertTrue();
        await driver.swipe(center, emptyPinned.bottom + 100, center, tabBefore.top - 120, 1200);
        await driver.delayMs(600);
        await waitForAbsence(driver, ON.id('ledger-navigation-filters'));
        await findWhenReady(driver, ON.id('ledger-book-selector'), 5000);
        await driver.swipe(center, tabBefore.top - 120, center, navigationBefore.bottom + 180, 1200);
        await findWhenReady(driver, ON.id('ledger-navigation-filters'), 5000);
        await clickWhenReady(driver, ON.text('全部').within(ON.id('ledger-filters')), 10000);
        await findWhenReady(driver, ON.id('preview-lunch'), 5000);
        expect(await driver.findComponent(ON.id('ledger-navigation-filters')) !== null).assertTrue();
        await clickWhenReady(driver, ON.id('ledger-filter-action'), 10000);
        await findWhenReady(driver, ON.text('重置'), 5000);
        await clickWhenReady(driver, ON.text('重置'), 10000);
        await clickWhenReady(driver, ON.text('完成'), 10000);
        await waitForAbsence(driver, ON.text('资金账户'));
        for (let attempt = 0; attempt < 12; attempt++) {
          const summary = await driver.findComponent(ON.id('ledger-summary'));
          if (summary !== null && (await summary.getBounds()).top >= summaryBefore.top - 2) { break; }
          // Start the gesture below the fixed title row.
          await driver.swipe(center, Math.max(navigationBefore.bottom + 180, pinned.bottom + 100),
            center, tabBefore.top - 120, 2200);
        }
        const restoredSummary = await findWhenReady(driver, ON.id('ledger-summary'), 5000);
        expect((await restoredSummary.getBounds()).top >= summaryBefore.top - 2).assertTrue();
        await waitForAbsence(driver, ON.id('ledger-navigation-filters'));
        await findWhenReady(driver, ON.id('ledger-book-selector'), 5000);
        await findWhenReady(driver, ON.id('ledger-search-action'), 5000);
        expect((await driver.findComponents(ON.id('ledger-filters'))).length).assertEqual(1);
        AppStorage.setOrCreate('ledgerScrollPreview', false);
        await findWhenReady(driver, ON.text('本月预算剩余'), 5000);
        const amount = await driver.findComponent(ON.text('514.00'));
        await amount.click();
        await findWhenReady(driver, ON.text('完整金额'), 5000);
        const dismissAmount = await driver.findComponent(ON.text('知道了'));
        await dismissAmount.click();
        await waitForAbsence(driver, ON.text('完整金额'));
        expect(await driver.findComponent(ON.text('最近账目'))).assertNull();
        const expense = await driver.findComponent(ON.text('支出').within(ON.id('ledger-filters')));
        await expense.click();
        await waitForAbsence(driver, ON.id('preview-salary'));
        await findWhenReady(driver, ON.id('preview-lunch'), 5000);
        const income = await driver.findComponent(ON.text('收入').within(ON.id('ledger-filters')));
        await income.click();
        await findWhenReady(driver, ON.id('preview-salary'), 5000);
        await waitForAbsence(driver, ON.id('preview-lunch'));
        expect(await driver.findComponent(ON.id('preview-lunch'))).assertNull();
        // Repeated changes must resolve to the last selected kind, without stale exiting pages.
        for (const label of ['支出', '收入', '支出', '全部']) {
          await clickWhenReady(driver, ON.text(label).within(ON.id('ledger-filters')), 10000);
        }
        await driver.delayMs(650);
        await findWhenReady(driver, ON.id('ledger-record-page-0'), 5000);
        expect(await driver.findComponent(ON.id('ledger-record-page-1'))).assertNull();
        expect(await driver.findComponent(ON.id('ledger-record-page-2'))).assertNull();
        await findWhenReady(driver, ON.id('preview-lunch'), 5000);
        await findWhenReady(driver, ON.id('preview-salary'), 5000);
        const filter = await driver.findComponent(ON.id('ledger-filter-action'));
        await filter.click();
        await findWhenReady(driver, ON.text('资金账户'), 5000);
        const account = await driver.findComponent(ON.text('日常储蓄卡'));
        await account.click();
        const done = await driver.findComponent(ON.text('完成'));
        await driver.delayMs(600); // Let the radio selection and sheet spring settle before the visual capture.
        expect(await driver.screenCap(ability.context.filesDir + '/xiaoqiao-home-filter-sheet.png')).assertTrue();
        await done.click();
        await waitForAbsence(driver, ON.text('资金账户'));
        await findWhenReady(driver, ON.text('账户：日常储蓄卡'), 5000);
        await waitForAbsence(driver, ON.id('preview-lunch'));
        expect(await driver.findComponent(ON.id('preview-lunch'))).assertNull();
        await findWhenReady(driver, ON.id('preview-salary'), 5000);
        await driver.delayMs(600); // Accessibility detaches the sheet before its visual exit animation completes.
        expect(await driver.screenCap(ability.context.filesDir + '/xiaoqiao-home-filter.png')).assertTrue();
        const books = await driver.findComponent(ON.id('ledger-book-selector'));
        await books.click();
        await findWhenReady(driver, ON.text('选择账本'), 5000);
        await findWhenReady(driver, ON.id('ledger-book-new'), 5000);
        expect(await driver.screenCap(ability.context.filesDir + '/xiaoqiao-books-preview.png')).assertTrue();
        await driver.pressBack();
        // Restore committed filters before the next test uses the real isolated ledger.
        await driver.delayMs(600);
        await clickWhenReady(driver, ON.id('ledger-filter-action'), 10000);
        await findWhenReady(driver, ON.text('重置'), 5000);
        await clickWhenReady(driver, ON.text('重置'), 10000);
        await clickWhenReady(driver, ON.text('完成'), 10000);
        await waitForAbsence(driver, ON.text('资金账户'));
      } finally {
        ability.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
        AppStorage.setOrCreate('ledgerForceLegacyMaterials', false);
        AppStorage.setOrCreate('ledgerScrollPreview', false);
        AppStorage.setOrCreate('ledgerPreview', false);
      }
    });
    it('searches_posted_entries_and_displays_empty_state', 0, async () => {
      const delegator = abilityDelegatorRegistry.getAbilityDelegator();
      await delegator.startAbility({ bundleName: 'cn.oicode.xiaoqiao', abilityName: 'EntryAbility' });
      const driver = Driver.create();
      await findWhenReady(driver, ON.text('日常账本'), 10000, 'A:home-title');
      const ability = await delegator.getCurrentTopAbility();
      I18nText.initialize(ability.context);
      await checkSearch(driver, ability.context);
    });
  });
}
