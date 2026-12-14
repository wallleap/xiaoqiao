import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { ApiInfo } from '../utils/ApiInfo';
import { LedgerAccount } from '../domain/model/LedgerSnapshot';
import { MoneyAmountField } from './MoneyAmountField';
import { ExpenseAmountInput } from '../presentation/ledger/ExpenseAmountInput';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { RecurringOccurrenceView, RecurringRuleStatus, RecurringRuleView, recurringAmountOnDate, recurringDateInZone,
  recurringDatesFrom, recurringErrorText, recurringFreqText } from '../domain/model/RecurringEntry';
import { I18nText } from '../utils/I18nText';
import { ManagementListAmount, ManagementListEmpty, ManagementListError, MANAGEMENT_ROW_INSET,
  MANAGEMENT_ROW_VERTICAL_INSET, MANAGEMENT_ROW_MIN_HEIGHT, MANAGEMENT_ROW_COLUMN_GAP, MANAGEMENT_ROW_LINE_GAP,
  MANAGEMENT_CARD_RADIUS, MANAGEMENT_CAPTION_INSET, MANAGEMENT_METADATA_SIZE, MANAGEMENT_TITLE_SIZE } from './ManagementListStyle';
import { Money } from '../core/money/Money';
import { currencyUnit } from '../core/money/Currencies';
import { Diag } from '../data/Diag';

/** 「我的 → 周期记账」管理页：待确认期次与启用中/暂停/结束的规则。 */
@Component
export struct RecurrenceManagePage {
  workspace: LedgerWorkspace | undefined = undefined;
  @Prop @Watch('reload') refreshToken: number = 0;
  bookName: string = '';
  @Prop accounts: LedgerAccount[] = [];
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  onRegisterBack: (handler: () => boolean) => void = () => {};
  onClose: () => void = () => {};
  onOpenRule: (ruleId: string) => void = () => {};
  onOpenEntry: (id: string) => void = () => {};
  @State private openOccurrences: RecurringOccurrenceView[] = [];
  @State private rules: RecurringRuleView[] = [];
  @State private loading: boolean = true;
  @State private error: string = '';
  @State private workingId: string = '';
  private request: number = 0;
  private readonly scroller: Scroller = new Scroller();

  @State private showAdjustment: boolean = false;
  @State private editingOccurrence: RecurringOccurrenceView | undefined = undefined;
  @State private adjustmentAmount: string = '';
  @State private adjustmentDate: string = '';
  @State private adjustmentAccount: string = '';
  @State private adjustmentError: string = '';
  @State private adjustmentInset: number = 0;
  private readonly adjustmentScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.onRegisterBack((): boolean => this.handleBack());
    this.reload();
  }

  private handleBack(): boolean {
    if (this.workingId.length > 0) { return true; }
    if (this.showAdjustment) { this.showAdjustment = false; return true; }
    return false;
  }

  private openAdjustment(occurrence: RecurringOccurrenceView): void {
    if (this.workingId.length > 0) { return; }
    this.editingOccurrence = occurrence;
    this.adjustmentAmount = this.occurrenceAmount(occurrence);
    this.adjustmentDate = occurrence.actualLocalDate || occurrence.scheduledLocalDate;
    this.adjustmentAccount = occurrence.accountId;
    this.adjustmentError = '';
    this.showAdjustment = true;
  }

  private overrideAccounts(): LedgerAccount[] {
    const occurrence = this.editingOccurrence;
    if (occurrence === undefined) { return []; }
    return this.accounts.filter((account: LedgerAccount): boolean => account.currencyId === occurrence.currencyId &&
      account.id !== occurrence.counterAccountId && account.id !== occurrence.ruleAccountId);
  }

  private accountOptions(): SelectOption[] {
    const occurrence = this.editingOccurrence;
    const templateAccount = this.accounts.find((account: LedgerAccount): boolean => account.id === occurrence?.ruleAccountId);
    const options: SelectOption[] = [{ value: templateAccount?.name || $r('app.string.recurring_adjust_template_account') }];
    for (const account of this.overrideAccounts()) { options.push({ value: account.name }); }
    return options;
  }

  private adjustmentAccountIndex(): number {
    return this.overrideAccounts().findIndex((account: LedgerAccount): boolean => account.id === this.adjustmentAccount) + 1;
  }

  private pickAdjustmentDate(): void {
    const parts = this.adjustmentDate.split('-');
    const selected = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]));
    this.getUIContext().showDatePickerDialog({ selected: selected,
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onDateAccept: (date: Date) => {
        this.adjustmentDate = String(date.getFullYear()).padStart(4, '0') + '-' +
          String(date.getMonth() + 1).padStart(2, '0') + '-' + String(date.getDate()).padStart(2, '0');
      }
    });
  }

  private async saveAdjustment(): Promise<void> {
    const occurrence = this.editingOccurrence;
    const workspace = this.workspace;
    if (occurrence === undefined || workspace === undefined || this.workingId.length > 0) { return; }
    let minor: string;
    try {
      const amount = ExpenseAmountInput.nonnegative(this.adjustmentAmount, currencyUnit(occurrence.currencyId));
      if (amount.toSafeMinorNumber() <= 0) { throw new Error('RECURRING_AMOUNT_INVALID'); }
      minor = amount.minor.toString();
    } catch (error) {
      Diag.error('RecurrenceManagePage.adjustmentAmount', error as Error);
      this.adjustmentError = I18nText.get($r('app.string.recurring_error_amount_invalid'));
      return;
    }
    this.workingId = occurrence.occurrenceId;
    this.adjustmentError = '';
    try {
      await workspace.adjustRecurringOccurrence(occurrence.occurrenceId,
        minor === occurrence.paidMinor ? '' : minor,
        this.adjustmentDate === occurrence.scheduledLocalDate ? '' : this.adjustmentDate,
        this.adjustmentAccount, occurrence.occurrenceRevision);
      this.showAdjustment = false;
      this.toast(I18nText.get($r('app.string.recurring_toast_saved')));
      await this.reload();
    } catch (error) {
      Diag.error('RecurrenceManagePage.saveAdjustment', error as Error);
      this.adjustmentError = recurringErrorText((error as Error).message);
    } finally {
      this.workingId = '';
    }
  }

  private async measureAdjustmentInset(): Promise<void> {
    this.adjustmentInset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const main = await window.getLastWindow(host);
      const area = main.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.adjustmentInset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) {
      Diag.error('RecurrenceManagePage.adjustmentInset', error as Error);
    }
  }

  private adjustmentOptions(): SheetOptions {
    const options: SheetOptions = { height: 420, showClose: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
      onAppear: () => { this.measureAdjustmentInset(); },
      onWillDismiss: (action: DismissSheetAction) => {
        if (this.workingId.length === 0) { action.dismiss(); }
      } };
    if (ApiInfo.isLightSenseApiAvailable() && this.sheetMaterial !== undefined) {
      applyPopupMaterial(options, this.sheetMaterial);
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_page');
    }
    return options;
  }
  aboutToDisappear(): void { this.request++; }

  private async reload(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined) { this.loading = false; return; }
    const request = ++this.request;
    this.loading = true;
    this.error = '';
    try {
      const occurrences = await workspace.openRecurringOccurrences();
      const rules = await workspace.recurringOverview();
      if (request === this.request) {
        this.openOccurrences = occurrences;
        this.rules = rules;
      }
    } catch (error) {
      Diag.error('RecurrenceManagePage.reload', error as Error);
      if (request === this.request) { this.error = I18nText.get($r('app.string.recurring_manage_load_error')); }
    } finally {
      if (request === this.request) { this.loading = false; }
    }
  }

  private rulesOf(status: RecurringRuleStatus): RecurringRuleView[] {
    return this.rules.filter((rule: RecurringRuleView): boolean => rule.status === status);
  }

  private hasAnyRule(): boolean {
    return this.rules.length > 0;
  }

  private occurrenceAmount(occurrence: RecurringOccurrenceView): string {
    const minor = occurrence.amountMinor.length > 0 ? occurrence.amountMinor : occurrence.paidMinor;
    return Money.fromMinorText(minor, currencyUnit(occurrence.currencyId)).toDecimalString();
  }

  private ruleAmount(rule: RecurringRuleView): string {
    const date = rule.earliestOpenDate || recurringDatesFrom(rule, recurringDateInZone(Date.now(), rule.timezoneId), 1)[0] || '';
    const minor = recurringAmountOnDate(rule.paidMinor, rule.amountSegments, date);
    return Money.fromMinorText(minor, currencyUnit(rule.currencyId)).toDecimalString();
  }

  private async confirmOccurrence(occurrence: RecurringOccurrenceView): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.workingId.length > 0) { return; }
    this.workingId = occurrence.occurrenceId;
    try {
      await workspace.confirmOccurrenceForUser(occurrence.occurrenceId);
      this.toast(I18nText.get($r('app.string.recurring_toast_confirmed')));
      await this.reload();
    } catch (error) {
      Diag.error('RecurrenceManagePage.confirmOccurrence', error as Error);
      this.toast(recurringErrorText((error as Error).message));
    } finally {
      this.workingId = '';
    }
  }

  private async skipOccurrence(occurrence: RecurringOccurrenceView): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.workingId.length > 0) { return; }
    this.workingId = occurrence.occurrenceId;
    try {
      await workspace.skipRecurringOccurrence(occurrence.occurrenceId);
      this.toast(I18nText.get($r('app.string.recurring_toast_skipped')));
      await this.reload();
    } catch (error) {
      Diag.error('RecurrenceManagePage.skipOccurrence', error as Error);
      this.toast(recurringErrorText((error as Error).message));
    } finally {
      this.workingId = '';
    }
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      Diag.error('RecurrenceManagePage.toast', error);
    }
  }

  private statusBarColor(): string {
    const host = this.getUIContext().getHostContext();
    if (host === undefined) { return '#E5000000'; }
    try {
      return '#' + (host.resourceManager.getColorSync($r('app.color.xq_font_primary').id) >>> 0).toString(16).padStart(8, '0');
    } catch (_) {
      return '#E5000000';
    }
  }

  @Builder
  private sectionHeader(label: Resource, headerId: string) {
    Text(label).fontSize('13fp').fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.xq_font_secondary')).width('100%')
      .padding({ left: MANAGEMENT_CAPTION_INSET, right: MANAGEMENT_CAPTION_INSET }).id(headerId)
  }

  @Builder
  private emptyState(message: Resource) {
    ManagementListEmpty({ artwork: $r('app.media.mascot_recurring_empty'), title: message,
      hint: $r('app.string.recurring_empty_hint'), componentId: 'recurring-manage-empty' })
  }

  @Builder
  private adjustmentSheet() {
    HdsNavigation() {
      Scroll(this.adjustmentScroller) {
        Column({ space: 12 }) {
          if (this.editingOccurrence !== undefined) {
            Text($r('app.string.recurring_template_amount')).fontSize('14fp')
              .fontColor($r('app.color.xq_font_secondary')).width('100%')
            Row() {
              MoneyAmountField({ value: $adjustmentAmount, fieldId: 'recurring-adjust-amount',
                currency: currencyUnit(this.editingOccurrence.currencyId), fieldHeight: 48,
                disabled: this.workingId.length > 0, fontSize: '18fp',
                submitLabel: I18nText.get($r('app.string.recurring_adjust_save')),
                onSubmit: () => { this.saveAdjustment(); },
                onChange: () => { this.adjustmentError = ''; } }).layoutWeight(1)
            }.width('100%').padding({ left: 14, right: 14 }).borderRadius(12)
              .backgroundColor($r('app.color.xq_exchange_form_field_background'))
              .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
            Text($r('app.string.recurring_adjust_date')).fontSize('14fp')
              .fontColor($r('app.color.xq_font_secondary')).width('100%')
            Button(this.adjustmentDate, { type: ButtonType.Normal }).width('100%').height(48)
              .fontSize('14fp').fontColor($r('app.color.xq_font_emphasize')).borderRadius(12)
              .backgroundColor($r('app.color.xq_exchange_form_field_background'))
              .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
              .enabled(this.workingId.length === 0).onClick(() => { this.pickAdjustmentDate(); })
            Text($r('app.string.recurring_template_account')).fontSize('14fp')
              .fontColor($r('app.color.xq_font_secondary')).width('100%')
            Select(this.accountOptions()).selected(this.adjustmentAccountIndex())
              .fontColor($r('app.color.xq_font_primary'))
              .selectedOptionFontColor($r('app.color.xq_font_emphasize'))
              .backgroundColor($r('app.color.xq_exchange_form_field_background'))
              .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
              .width('100%').height(48).enabled(this.workingId.length === 0)
              .onSelect((index: number) => {
                this.adjustmentAccount = index === 0 ? '' : this.overrideAccounts()[index - 1]?.id || '';
              })
            if (this.adjustmentError.length > 0) {
              Text(this.adjustmentError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
            }
            Button($r('app.string.recurring_adjust_save'), { type: ButtonType.Capsule }).width('100%').height(44)
              .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary'))
              .backgroundColor($r('app.color.xq_brand')).enabled(this.workingId.length === 0)
              .id('recurring-adjust-save').onClick(() => { this.saveAdjustment(); })
          }
        }.width('100%').padding(12).borderRadius(16)
          .backgroundColor($r('app.color.xq_exchange_form_panel_background'))
          .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
      }.width('100%').height('100%').align(Alignment.Top).clip(false)
        .padding({ left: 16, right: 16, top: 12 }).contentEndOffset(this.adjustmentInset)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({ enableComponentSafeArea: true,
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        content: { title: { mainTitle: $r('app.string.recurring_adjust_occurrence') },
          divider: { showType: DividerShowType.OFF },
          menu: { value: [{ content: { icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
            action: (): void => { this.handleBack(); } } }] } },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        } }).bindToScrollable([this.adjustmentScroller])
  }

  @Builder
  private occurrenceRow(occurrence: RecurringOccurrenceView) {
    Column({ space: 8 }) {
      Row({ space: MANAGEMENT_ROW_COLUMN_GAP }) {
        Column({ space: MANAGEMENT_ROW_LINE_GAP }) {
          Text(occurrence.ruleName).fontSize(MANAGEMENT_TITLE_SIZE).fontColor($r('app.color.xq_font_primary'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(occurrence.actualLocalDate || occurrence.scheduledLocalDate).fontSize(MANAGEMENT_METADATA_SIZE)
            .fontColor($r('app.color.xq_font_secondary'))
          if (occurrence.status === 'failed' && occurrence.errorCode.length > 0) {
            Text(recurringErrorText(occurrence.errorCode)).fontSize(MANAGEMENT_METADATA_SIZE)
              .fontColor($r('app.color.xq_warning')).maxLines(2)
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Column({ space: MANAGEMENT_ROW_LINE_GAP }) {
          ManagementListAmount({ currency: occurrence.currencyId, amount: this.occurrenceAmount(occurrence) })
        }.alignItems(HorizontalAlign.End)
      }.width('100%').alignItems(VerticalAlign.Center)
      Row({ space: 8 }) {
        Blank()
        Button($r('app.string.recurring_adjust_occurrence'), { type: ButtonType.Capsule }).height(32)
          .fontSize('12fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_emphasize')).backgroundColor(Color.Transparent)
          .enabled(this.workingId.length === 0)
          .id('recurring-occurrence-adjust-' + occurrence.occurrenceId)
          .onClick(() => { this.openAdjustment(occurrence); })
        Button($r('app.string.recurring_pending_skip'), { type: ButtonType.Capsule }).height(32)
          .fontSize('12fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary'))
          .backgroundColor($r('app.color.xq_comp_background_tertiary'))
          .enabled(this.workingId.length === 0)
          .id('recurring-occurrence-skip-' + occurrence.occurrenceId)
          .onClick(() => { this.skipOccurrence(occurrence); })
        Button($r('app.string.recurring_pending_confirm'), { type: ButtonType.Capsule }).height(32)
          .fontSize('12fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
          .enabled(this.workingId.length === 0)
          .id('recurring-occurrence-confirm-' + occurrence.occurrenceId)
          .onClick(() => { this.confirmOccurrence(occurrence); })
      }.width('100%').alignItems(VerticalAlign.Center)
    }.padding({ left: MANAGEMENT_ROW_INSET, right: MANAGEMENT_ROW_INSET,
      top: MANAGEMENT_ROW_VERTICAL_INSET, bottom: MANAGEMENT_ROW_VERTICAL_INSET })
      .constraintSize({ minHeight: MANAGEMENT_ROW_MIN_HEIGHT }).width('100%')
      .id('recurring-occurrence-' + occurrence.occurrenceId)
  }

  @Builder
  private occurrenceCard() {
    Column() {
      ForEach(this.openOccurrences, (occurrence: RecurringOccurrenceView, index: number) => {
        this.occurrenceRow(occurrence)
        if (index < this.openOccurrences.length - 1) {
          Divider().color($r('app.color.xq_comp_divider')).margin({ left: MANAGEMENT_ROW_INSET, right: MANAGEMENT_ROW_INSET })
        }
      }, (occurrence: RecurringOccurrenceView) => occurrence.occurrenceId + ':' + occurrence.occurrenceRevision + ':' +
        occurrence.ruleName + ':' + occurrence.status + ':' + occurrence.errorCode + ':' +
        occurrence.scheduledLocalDate + ':' + occurrence.amountMinor + ':' + occurrence.actualLocalDate + ':' +
        occurrence.accountId + ':' + occurrence.currencyId + ':' + occurrence.bookMinor + ':' +
        occurrence.transactionId)
    }.width('100%').borderRadius(MANAGEMENT_CARD_RADIUS).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
      .id('recurring-manage-occurrences')
  }

  @Builder
  private ruleRow(rule: RecurringRuleView) {
    Row({ space: MANAGEMENT_ROW_COLUMN_GAP }) {
      Column({ space: MANAGEMENT_ROW_LINE_GAP }) {
        Text(rule.name).fontSize(MANAGEMENT_TITLE_SIZE).fontColor($r('app.color.xq_font_primary'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(recurringFreqText(rule.freq, rule.anchorLocalDate)).fontSize(MANAGEMENT_METADATA_SIZE)
          .fontColor($r('app.color.xq_font_secondary'))
        if (rule.status === 'active' && rule.earliestOpenDate.length > 0) {
          Text(I18nText.format($r('app.string.recurring_next_prefix'), rule.earliestOpenDate))
            .fontSize(MANAGEMENT_METADATA_SIZE).fontColor($r('app.color.xq_font_secondary'))
        } else if (rule.lastPostedDate.length > 0) {
          Text(I18nText.format($r('app.string.recurring_posted_until'), rule.lastPostedDate))
            .fontSize(MANAGEMENT_METADATA_SIZE).fontColor($r('app.color.xq_font_secondary'))
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Column({ space: MANAGEMENT_ROW_LINE_GAP }) {
        ManagementListAmount({ currency: rule.currencyId, amount: this.ruleAmount(rule) })
        if (rule.pendingCount > 0 || rule.failedCount > 0) {
          Text((rule.pendingCount > 0 ? I18nText.format($r('app.string.recurring_pending_count'), rule.pendingCount) : '') +
            (rule.pendingCount > 0 && rule.failedCount > 0 ? ' · ' : '') +
            (rule.failedCount > 0 ? I18nText.format($r('app.string.recurring_failed_count'), rule.failedCount) : ''))
            .fontSize(MANAGEMENT_METADATA_SIZE).fontColor(rule.failedCount > 0 ? $r('app.color.xq_warning') : $r('app.color.xq_font_secondary'))
        } else if (rule.postedCount > 0) {
          Text(I18nText.format($r('app.string.recurring_posted_count'), rule.postedCount))
            .fontSize(MANAGEMENT_METADATA_SIZE).fontColor($r('app.color.xq_font_secondary'))
        }
      }.alignItems(HorizontalAlign.End)
    }.padding({ left: MANAGEMENT_ROW_INSET, right: MANAGEMENT_ROW_INSET,
      top: MANAGEMENT_ROW_VERTICAL_INSET, bottom: MANAGEMENT_ROW_VERTICAL_INSET })
      .constraintSize({ minHeight: MANAGEMENT_ROW_MIN_HEIGHT }).width('100%')
      .alignItems(VerticalAlign.Center)
      .id('recurring-rule-' + rule.id)
      .onClick(() => { this.onOpenRule(rule.id); })
  }

  @Builder
  private ruleCard(status: RecurringRuleStatus, cardId: string) {
    Column() {
      ForEach(this.rulesOf(status), (rule: RecurringRuleView, index: number) => {
        this.ruleRow(rule)
        if (index < this.rulesOf(status).length - 1) {
          Divider().color($r('app.color.xq_comp_divider')).margin({ left: MANAGEMENT_ROW_INSET, right: MANAGEMENT_ROW_INSET })
        }
      }, (rule: RecurringRuleView) => rule.id + ':' + rule.revision + ':' + rule.status + ':' + rule.pendingCount + ':' + rule.postedCount)
    }.width('100%').borderRadius(MANAGEMENT_CARD_RADIUS).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
      .id(cardId)
  }

  build() {
    HdsNavigation() {
      Column() {
        Scroll(this.scroller) {
          Column({ space: 16 }) {
            if (this.bookName.length > 0) {
              Text(this.bookName).fontSize('13fp').fontColor($r('app.color.xq_font_secondary'))
                .width('100%').padding({ left: MANAGEMENT_CAPTION_INSET, right: MANAGEMENT_CAPTION_INSET }).id('recurring-manage-book')
            }
            if (this.loading) {
              Text($r('app.string.recurring_loading')).fontSize('14fp')
                .fontColor($r('app.color.xq_font_secondary')).padding(24).id('recurring-manage-loading')
            } else if (this.error.length > 0 && !this.hasAnyRule() && this.openOccurrences.length === 0) {
              ManagementListError({ message: this.error, retryId: 'recurring-manage-retry',
                onRetry: () => { this.reload(); } })
            } else if (!this.hasAnyRule() && this.openOccurrences.length === 0) {
              this.emptyState($r('app.string.recurring_empty'))
            } else {
              if (this.openOccurrences.length > 0) {
                Column({ space: MANAGEMENT_CAPTION_INSET }) {
                  this.sectionHeader($r('app.string.recurring_section_pending'), 'recurring-section-pending')
                  this.occurrenceCard()
                }.width('100%')
              }
              if (this.rulesOf('active').length > 0) {
                Column({ space: MANAGEMENT_CAPTION_INSET }) {
                  this.sectionHeader($r('app.string.recurring_section_active'), 'recurring-section-active')
                  this.ruleCard('active', 'recurring-card-active')
                }.width('100%')
              }
              if (this.rulesOf('paused').length > 0) {
                Column({ space: MANAGEMENT_CAPTION_INSET }) {
                  this.sectionHeader($r('app.string.recurring_section_paused'), 'recurring-section-paused')
                  this.ruleCard('paused', 'recurring-card-paused')
                }.width('100%')
              }
              if (this.rulesOf('ended').length > 0) {
                Column({ space: MANAGEMENT_CAPTION_INSET }) {
                  this.sectionHeader($r('app.string.recurring_section_ended'), 'recurring-section-ended')
                  this.ruleCard('ended', 'recurring-card-ended')
                }.width('100%')
              }
            }
          }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
        }.id('recurring-manage-scroll').width('100%').layoutWeight(1).align(Alignment.Top)
          .scrollBar(BarState.Off).clip(false)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .contentEndOffset(16)
      }.width('100%').height('100%')
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.recurring_title') }, divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'recurring-manage-close', action: (): void => { this.onClose(); } } },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(),
            materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() },
        { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM]).id('recurring-manage-page')
      .bindSheet($$this.showAdjustment, this.adjustmentSheet(), this.adjustmentOptions())
  }
}
