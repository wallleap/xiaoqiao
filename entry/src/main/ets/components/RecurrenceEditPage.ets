import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { Diag } from '../data/Diag';
import { I18nText } from '../utils/I18nText';
import { Money } from '../core/money/Money';
import { MoneyAmountField } from './MoneyAmountField';
import { ExpenseAmountInput } from '../presentation/ledger/ExpenseAmountInput';
import { CurrencyUnit } from '../core/money/CurrencyUnit';
import { currencyUnit } from '../core/money/Currencies';
import { EntryDetail } from '../domain/model/EntryDetail';
import { transferPurposeLabel } from '../domain/model/TransferRecord';
import { RecurringAmountSegment, RecurringEndKind, RecurringFreq, RecurringRuleInput, RecurringRuleView, RecurringScheduleSpec,
  recurringAmountOnDate, recurringDateInZone, recurringDatesFrom, recurringDatesUpTo, nextRecurringDates,
  recurringErrorText } from '../domain/model/RecurringEntry';

@Component
export struct RecurrenceEditPage {
  workspace: LedgerWorkspace | undefined = undefined;
  /** 'create' 由已保存账目创建；'edit' 编辑既有规则。 */
  mode: string = 'create';
  sourceEntry: EntryDetail | undefined = undefined;
  ruleId: string = '';
  onClose: () => void = () => {};
  onSaved: () => void = () => {};
  onAmountSaved: () => void = () => {};
  onRegisterBack: (handler: () => boolean) => void = () => {};
  @State private loading: boolean = false;
  @State private loadError: string = '';
  @State private rule: RecurringRuleView | undefined = undefined;
  private tagIds: string[] = [];
  @State private name: string = '';
  @State private freq: RecurringFreq = 'monthly';
  @State private anchorLocalDate: string = '';
  @State private firstPosted: boolean = false;
  @State private autoPost: boolean = false;
  @State private endKind: RecurringEndKind = 'never';
  @State private endLocalDate: string = '';
  @State private endCountText: string = '12';
  @State private nameError: string = '';
  @State private endError: string = '';
  @State private saveError: string = '';
  @State private saving: boolean = false;
  @State private amountSegments: RecurringAmountSegment[] = [];
  @State private editingAmount: boolean = false;
  @State private amountDate: string = '';
  @State private amountText: string = '';
  private anchorEdited: boolean = false;
  private request: number = 0;
  private deletePromptOpen: boolean = false;
  private readonly scroller: Scroller = new Scroller();
  @State private bottomInset: number = 0;
  /** 卡片在滚动内容中的纵坐标，校验失败时用于把对应字段滚入可视区。 */
  private basicCardY: number = 0;
  private endCardY: number = 0;

  aboutToAppear(): void {
    this.measureBottomInset(); this.load(); this.onRegisterBack((): boolean => this.attemptClose()); }
  aboutToDisappear(): void { this.request++; }

  /** 保存中拦截系统返回；正常时关闭页面并告知已消费。 */
  private attemptClose(): boolean {
    if (this.saving) { return true; }
    if (this.editingAmount) {
      this.editingAmount = false;
      this.saveError = '';
      return true;
    }
    this.onClose();
    return true;
  }
  private async measureBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('RecurrenceEditPage.measureBottomInset', error as Error); }
    if (inset !== this.bottomInset) { this.bottomInset = inset; }
  }


  private toast(message: string): void {
    if (message.length === 0) { return; }
    try { this.getUIContext().getPromptAction().showToast({ message: message }); } catch (_) { /* 提示失败不阻塞表单 */ }
  }

  /** 校验失败时把对应字段滚入可视区；纵坐标在卡片 onAreaChange 中记录。 */
  private scrollToField(field: string): void {
    try {
      const y = field === 'name' ? this.basicCardY : field === 'end' ? this.endCardY : 0;
      this.scroller.scrollTo({ xOffset: 0, yOffset: Math.max(0, y - 8) });
    } catch (_) { /* 滚动为最佳努力，失败不影响错误提示 */ }
  }

  private async load(): Promise<void> {
    if (this.mode === 'create') { this.initCreateState(); return; }
    const workspace = this.workspace;
    if (workspace === undefined) { this.loadError = I18nText.get($r('app.string.recurring_load_failed')); return; }
    const request = ++this.request;
    this.loading = true;
    this.loadError = '';
    try {
      const rules = await workspace.recurringOverview();
      const tags = await workspace.recurringRuleTags(this.ruleId);
      if (request !== this.request) { return; }
      const rule = rules.find((item: RecurringRuleView): boolean => item.id === this.ruleId);
      if (rule === undefined) { throw new Error('RECURRING_RULE_NOT_FOUND'); }
      this.rule = rule;
      this.amountSegments = rule.amountSegments;
      this.tagIds = tags;
      this.name = rule.name;
      this.freq = rule.freq;
      this.anchorLocalDate = rule.anchorLocalDate;
      this.autoPost = rule.autoPost;
      this.endKind = rule.endKind;
      this.endLocalDate = rule.endKind === 'until_date' ? rule.endLocalDate : rule.anchorLocalDate;
      this.endCountText = rule.endKind === 'count' ? String(Math.max(1, rule.endCount)) : '12';
    } catch (error) {
      Diag.error('RecurrenceEditPage.load', error as Error);
      if (request === this.request) { this.loadError = I18nText.get($r('app.string.recurring_load_failed')); }
    } finally {
      if (request === this.request) { this.loading = false; }
    }
  }

  private beginAmountChange(): void {
    const rule = this.rule;
    if (rule === undefined || rule.status === 'ended' || this.saving) { return; }
    const from = rule.earliestOpenDate || recurringDateInZone(Date.now(), rule.timezoneId);
    this.amountDate = recurringDatesFrom(rule, from, 1)[0] || '';
    this.amountText = '';
    this.saveError = this.amountDate.length > 0 ? '' : recurringErrorText('RECURRING_AMOUNT_DATE_INVALID');
    this.editingAmount = true;
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }

  private pickAmountDate(): void {
    const rule = this.rule;
    if (rule === undefined || this.saving) { return; }
    this.getUIContext().showDatePickerDialog({
      start: this.isoToDate(rule.anchorLocalDate),
      selected: this.isoToDate(this.amountDate || rule.anchorLocalDate),
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_secondary') },
      onDateAccept: (date: Date) => {
        if (!this.editingAmount || this.saving) { return; }
        this.amountDate = recurringDatesFrom(rule, this.dateToIso(date), 1)[0] || '';
        this.saveError = this.amountDate.length > 0 ? '' : recurringErrorText('RECURRING_AMOUNT_DATE_INVALID');
      }
    });
  }

  private amountDraft(rule: RecurringRuleView): string {
    try {
      const money = ExpenseAmountInput.nonnegative(this.amountText, currencyUnit(rule.currencyId));
      return money.toSafeMinorNumber() > 0 ? money.minor.toString() : '';
    } catch (_) { return ''; }
  }

  private amountPreviewDates(rule: RecurringRuleView): string[] {
    if (this.amountDate.length === 0) { return []; }
    const previous = recurringDatesUpTo(rule, this.amountDate, Number.MAX_SAFE_INTEGER);
    const dates = recurringDatesFrom(rule, this.amountDate, 3);
    if (previous.length > 1) { dates.unshift(previous[previous.length - 2]); }
    return dates;
  }

  private previewAmount(rule: RecurringRuleView, date: string): string {
    const draft = this.amountDraft(rule);
    const segments = this.amountSegments.slice();
    if (draft.length > 0) { segments.push({ effectiveLocalDate: this.amountDate, amountMinor: draft }); }
    const unit = currencyUnit(rule.currencyId);
    const minor = recurringAmountOnDate(rule.paidMinor, segments, date);
    return unit.id + ' ' + Money.fromMinorText(minor, unit).toDecimalString();
  }

  private async saveAmountChange(): Promise<void> {
    const workspace = this.workspace;
    const rule = this.rule;
    if (workspace === undefined || rule === undefined || this.saving) { return; }
    const minor = this.amountDraft(rule);
    if (this.amountDate.length === 0 || minor.length === 0) {
      this.saveError = recurringErrorText(this.amountDate.length === 0 ? 'RECURRING_AMOUNT_DATE_INVALID' : 'RECURRING_AMOUNT_INVALID');
      return;
    }
    const segment: RecurringAmountSegment = { effectiveLocalDate: this.amountDate, amountMinor: minor };
    this.saving = true;
    this.saveError = '';
    try {
      await workspace.saveRecurringAmountSegment(rule.id, segment, rule.revision);
      this.amountSegments = this.amountSegments.filter((item: RecurringAmountSegment): boolean =>
        item.effectiveLocalDate !== segment.effectiveLocalDate);
      this.amountSegments.push(segment);
      this.amountSegments.sort((a: RecurringAmountSegment, b: RecurringAmountSegment): number =>
        a.effectiveLocalDate.localeCompare(b.effectiveLocalDate));
      rule.revision++;
      this.editingAmount = false;
      this.onAmountSaved();
    } catch (error) {
      Diag.error('RecurrenceEditPage.saveAmountChange', error as Error);
      this.saveError = recurringErrorText((error as Error).message);
    } finally { this.saving = false; }
  }

  private initCreateState(): void {
    const entry = this.sourceEntry;
    if (entry === undefined) { return; }
    this.name = entry.kind === 'transfer' ? transferPurposeLabel(entry.transferPurpose || 'transfer') : entry.categoryName;
    this.freq = 'monthly';
    this.anchorLocalDate = this.defaultAnchor('monthly');
    this.endLocalDate = this.anchorLocalDate;
  }

  /** 首期默认下一次：按源账日期与频率推导的下一个计划日。 */
  private defaultAnchor(freq: RecurringFreq): string {
    const entry = this.sourceEntry;
    const base = entry !== undefined ? entry.localDate : this.isoToday();
    const spec: RecurringScheduleSpec = { freq: freq, anchorLocalDate: base, endKind: 'never',
      endLocalDate: '', endCount: 0 };
    const upcoming = recurringDatesFrom(spec, base, 1);
    return upcoming.length > 0 ? upcoming[0] : base;
  }

  private isoToday(): string {
    const now = new Date();
    const year = now.getFullYear();
    const month = now.getMonth() + 1;
    const day = now.getDate();
    return (year < 10 ? '000' : year < 100 ? '00' : year < 1000 ? '0' : '') + year +
      '-' + (month < 10 ? '0' : '') + month + '-' + (day < 10 ? '0' : '') + day;
  }

  private isoToDate(text: string): Date {
    return new Date(Number(text.substring(0, 4)), Number(text.substring(5, 7)) - 1, Number(text.substring(8, 10)));
  }

  private dateToIso(date: Date): string {
    const year = date.getFullYear();
    const month = date.getMonth() + 1;
    const day = date.getDate();
    return (year < 10 ? '000' : year < 100 ? '00' : year < 1000 ? '0' : '') + year +
      '-' + (month < 10 ? '0' : '') + month + '-' + (day < 10 ? '0' : '') + day;
  }

  private spec(): RecurringScheduleSpec {
    let count = 0;
    if (this.endKind === 'count') { count = Number(this.endCountText); }
    return { freq: this.freq, anchorLocalDate: this.anchorLocalDate, endKind: this.endKind,
      endLocalDate: this.endKind === 'until_date' ? this.endLocalDate : '', endCount: count };
  }

  private previewDates(): string[] {
    if (this.mode === 'create' && this.firstPosted) {
      return nextRecurringDates(this.spec(), this.anchorLocalDate, 3);
    }
    return recurringDatesFrom(this.spec(), this.anchorLocalDate, 3);
  }

  private previewText(): string {
    return this.previewDates().join('  /  ');
  }

  private pickAnchorDate(): void {
    this.getUIContext().showDatePickerDialog({ selected: this.isoToDate(this.anchorLocalDate),
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onDateAccept: (date: Date) => {
        this.anchorEdited = true;
        this.firstPosted = false;
        this.anchorLocalDate = this.dateToIso(date);
        if (this.endKind === 'until_date' && this.endLocalDate < this.anchorLocalDate) { this.endLocalDate = this.anchorLocalDate; }
        this.endError = '';
      }
    });
  }

  private pickEndDate(): void {
    this.getUIContext().showDatePickerDialog({ selected: this.isoToDate(this.endLocalDate),
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onDateAccept: (date: Date) => {
        this.endLocalDate = this.dateToIso(date);
        this.endError = '';
      }
    });
  }

  private templateAmount(): string {
    const entry = this.sourceEntry;
    if (this.mode === 'edit') {
      const rule = this.rule;
      if (rule === undefined) { return ''; }
      return Money.fromMinorText(rule.paidMinor, currencyUnit(rule.currencyId)).toDecimalString();
    }
    if (entry === undefined) { return ''; }
    const minor = entry.kind === 'transfer' ? (entry.transferOutMinor || entry.paidMinor) : entry.paidMinor;
    return Money.fromMinorText(minor, new CurrencyUnit(entry.currencyId, entry.currencyCode, entry.currencyScale)).toDecimalString();
  }

  private templateCurrencyId(): string {
    if (this.mode === 'edit') { return this.rule?.currencyId || ''; }
    return this.sourceEntry?.currencyId || '';
  }

  private templateKind(): string {
    if (this.mode === 'edit') { return this.rule?.kind || 'expense'; }
    return this.sourceEntry?.kind || 'expense';
  }

  private templateKindLabel(): string {
    const kind = this.templateKind();
    if (kind === 'transfer') { return I18nText.get($r('app.string.recurring_kind_transfer')); }
    return kind === 'income' ? I18nText.get($r('app.string.recurring_kind_income')) : I18nText.get($r('app.string.recurring_kind_expense'));
  }

  private templateSubject(): string {
    if (this.mode === 'edit') {
      const rule = this.rule;
      if (rule === undefined) { return ''; }
      const from = rule.accountId;
      const to = rule.counterAccountId;
      return to.length > 0 ? from + ' → ' + to : from;
    }
    const entry = this.sourceEntry;
    if (entry === undefined) { return ''; }
    if (entry.kind === 'transfer') { return entry.accountName + ' → ' + (entry.toAccountName || ''); }
    return entry.accountName;
  }

  private buildInput(): RecurringRuleInput {
    if (this.mode === 'edit') {
      const rule = this.rule;
      if (rule !== undefined) {
        return { name: this.name, kind: rule.kind, categoryId: rule.categoryId, currencyId: rule.currencyId,
          paidMinor: rule.paidMinor, bookCurrencyId: rule.bookCurrencyId, bookMinor: rule.bookMinor,
          accountId: rule.accountId, counterAccountId: rule.counterAccountId,
          spendingNatureId: rule.spendingNatureId, includeInBudget: rule.includeInBudget,
          includeInAssets: rule.includeInAssets, balanceMode: rule.balanceMode, note: rule.note,
          freq: this.freq, anchorLocalDate: this.anchorLocalDate, timezoneId: rule.timezoneId,
          autoPost: this.autoPost, endKind: this.endKind, endLocalDate: this.endKind === 'until_date' ? this.endLocalDate : '',
          endCount: this.endKind === 'count' ? Number(this.endCountText) : 0, tagIds: this.tagIds };
      }
    }
    const entry = this.sourceEntry;
    if (entry === undefined) { throw new Error('INVALID_RECURRING_RULE'); }
    const kind = entry.kind === 'transfer' ? 'transfer' : entry.kind === 'income' ? 'income' : 'expense';
    const paidMinor = entry.kind === 'transfer' ? (entry.transferOutMinor || entry.paidMinor) : entry.paidMinor;
    const bookCurrencyId = entry.bookCurrencyId || entry.currencyId;
    // 遗留账目可能缺时区或缺同币种账本金额；回退为系统时区/实付金额，避免无意义拦截。
    const resolvedTz = Intl.DateTimeFormat().resolvedOptions().timeZone;
    const timezoneId = entry.timezone.length > 0 ? entry.timezone :
      (resolvedTz.length > 0 ? resolvedTz : 'UTC');
    let bookMinor = entry.bookMinor;
    if (bookCurrencyId === entry.currencyId && bookMinor.trim().length === 0) { bookMinor = paidMinor; }
    return { name: this.name, kind: kind, categoryId: entry.kind === 'transfer' ? '' : entry.categoryId,
      currencyId: entry.currencyId, paidMinor: paidMinor, bookCurrencyId: bookCurrencyId, bookMinor: bookMinor,
      accountId: entry.accountId, counterAccountId: entry.kind === 'transfer' ? (entry.toAccountId || '') : '',
      spendingNatureId: entry.spendingNatureId || '', includeInBudget: entry.includeInBudget,
      includeInAssets: entry.includeInAssets, balanceMode: entry.balanceMode || 'apply', note: entry.note,
      freq: this.freq, anchorLocalDate: this.anchorLocalDate, timezoneId: timezoneId,
      autoPost: this.autoPost, endKind: this.endKind, endLocalDate: this.endKind === 'until_date' ? this.endLocalDate : '',
      endCount: this.endKind === 'count' ? Number(this.endCountText) : 0,
      tagIds: (entry.tags || []).map((tag) => tag.id) };
  }

  private validateForm(): boolean {
    let valid = true;
    const name = this.name.trim();
    if (name.length === 0 || name.length > 40) { this.nameError = I18nText.get($r('app.string.recurring_error_name_required')); valid = false; }
    else { this.nameError = ''; }
    if (this.endKind === 'count') {
      const count = Number(this.endCountText);
      if (!Number.isInteger(count) || count < 1 || count > 1000) {
        this.endError = I18nText.get($r('app.string.recurring_error_end_count')); valid = false;
      } else { this.endError = ''; }
    } else if (this.endKind === 'until_date' && this.endLocalDate < this.anchorLocalDate) {
      this.endError = I18nText.get($r('app.string.recurring_error_end_before_anchor')); valid = false;
    } else { this.endError = ''; }
    return valid;
  }

  private async save(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.saving) { return; }
    if (!this.validateForm()) {
      if (this.nameError.length > 0) { this.toast(this.nameError); this.scrollToField('name'); }
      else if (this.endError.length > 0) { this.toast(this.endError); this.scrollToField('end'); }
      return;
    }
    this.saving = true;
    this.saveError = '';
    try {
      const input = this.buildInput();
      if (this.mode === 'edit') {
        await workspace.updateRecurringRule(this.ruleId, input);
      } else {
        const entry = this.sourceEntry;
        await workspace.createRecurringRule(input, entry !== undefined ? entry.id : '', this.firstPosted);
      }
      this.onSaved();
    } catch (error) {
      Diag.error('RecurrenceEditPage.save', error as Error);
      this.saveError = recurringErrorText((error as Error).message);
      this.toast(this.saveError);
    } finally {
      this.saving = false;
    }
  }

  private async setStatus(status: string): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.saving) { return; }
    this.saving = true;
    this.saveError = '';
    try {
      await workspace.setRecurringRuleStatus(this.ruleId,
        status === 'paused' ? 'paused' : status === 'ended' ? 'ended' : 'active');
      this.onSaved();
      await this.load();
    } catch (error) {
      Diag.error('RecurrenceEditPage.setStatus', error as Error);
      this.saveError = recurringErrorText((error as Error).message);
      this.toast(this.saveError);
    } finally {
      this.saving = false;
    }
  }

  /** 删除规则前弹出原生确认框；取消不写数据。 */
  private async confirmDelete(): Promise<void> {
    if (this.saving || this.deletePromptOpen) { return; }
    this.deletePromptOpen = true;
    try {
      const choice = await this.getUIContext().getPromptAction().showDialog({
        title: $r('app.string.recurring_delete_title'),
        message: $r('app.string.recurring_delete_message'),
        buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_secondary') },
          { text: $r('app.string.catmgmt_13'), color: $r('app.color.xq_warning') }]
      });
      if (choice.index === 1) { await this.deleteRule(); }
    } catch (_) { /* Dismissing the native confirmation does not write any data. */ }
    finally { this.deletePromptOpen = false; }
  }

  private async deleteRule(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.saving) { return; }
    this.saving = true;
    this.saveError = '';
    try {
      await workspace.deleteRecurringRule(this.ruleId);
      this.onSaved();
      this.onClose();
    } catch (error) {
      Diag.error('RecurrenceEditPage.deleteRule', error as Error);
      this.saveError = recurringErrorText((error as Error).message);
      this.toast(this.saveError);
    } finally {
      this.saving = false;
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
  private freqOptionRow(label: string, value: RecurringFreq, rowId: string) {
    Row() {
      Text(label).fontSize('14fp').fontWeight(this.freq === value ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.freq === value ? $r('app.color.xq_brand') : $r('app.color.xq_font_primary')).layoutWeight(1)
      if (this.freq === value) {
        Image($r('app.media.lucide_check1')).width(20).height(20)
          .fillColor($r('app.color.xq_brand')).draggable(false)
      }
    }.width('100%').constraintSize({ minHeight: 48 }).padding({ top: 6, bottom: 6 })
      .alignItems(VerticalAlign.Center).id(rowId).onClick(() => { this.applyFreq(value); })
  }

  @Builder
  private modeOptionRow(label: string, auto: boolean, rowId: string) {
    Row() {
      Text(label).fontSize('14fp').fontWeight(this.autoPost === auto ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.autoPost === auto ? $r('app.color.xq_brand') : $r('app.color.xq_font_primary')).layoutWeight(1)
      if (this.autoPost === auto) {
        Image($r('app.media.lucide_check1')).width(20).height(20)
          .fillColor($r('app.color.xq_brand')).draggable(false)
      }
    }.width('100%').constraintSize({ minHeight: 48 }).padding({ top: 6, bottom: 6 })
      .alignItems(VerticalAlign.Center).id(rowId).onClick(() => { if (!this.saving) { this.autoPost = auto; } })
  }

  @Builder
  private endOptionRow(label: string, kind: RecurringEndKind, rowId: string) {
    Row() {
      Text(label).fontSize('14fp').fontWeight(this.endKind === kind ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.endKind === kind ? $r('app.color.xq_brand') : $r('app.color.xq_font_primary')).layoutWeight(1)
      if (this.endKind === kind) {
        Image($r('app.media.lucide_check1')).width(20).height(20)
          .fillColor($r('app.color.xq_brand')).draggable(false)
      }
    }.width('100%').constraintSize({ minHeight: 48 }).padding({ top: 6, bottom: 6 })
      .alignItems(VerticalAlign.Center).id(rowId).onClick(() => { if (!this.saving) { this.applyEndKind(kind); } })
  }

  @Builder
  private sectionTitle(label: Resource, titleId: string) {
    Row() {
      Text(label).fontSize('16fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
    }.width('100%').constraintSize({ minHeight: 32 }).alignItems(VerticalAlign.Center).id(titleId)
  }

  @Builder
  private basicCard() {
    Column({ space: 8 }) {
      this.sectionTitle($r('app.string.recurring_name_label'), 'recurring-name-title')
      TextInput({ text: this.name, placeholder: $r('app.string.recurring_name_placeholder') })
        .id('recurring-name-input').height(48).width('100%').fontSize('14fp')
        .fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_primary'))
        .placeholderFont({ size: '14fp', weight: FontWeight.Regular })
        .placeholderColor($r('app.color.xq_font_secondary'))
        .caretColor($r('app.color.xq_brand'))
        .padding({ left: 14, right: 14 }).backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
        .border({ width: 1, color: this.nameError.length > 0 ? $r('app.color.xq_warning') : $r('app.color.xq_app_divider_subtle') })
        .enabled(!this.saving).maxLength(40)
        .onChange((value: string) => { this.name = value; this.nameError = ''; })
      if (this.nameError.length > 0) {
        Text(this.nameError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
          .id('recurring-name-error')
      }
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('recurring-basic-card')
      .onAreaChange((_old: Area, area: Area) => { this.basicCardY = Number(area.position.y); })
  }

  @Builder
  private scheduleCard() {
    Column({ space: 4 }) {
      this.sectionTitle($r('app.string.recurring_freq_label'), 'recurring-freq-title')
      this.freqOptionRow(I18nText.get($r('app.string.recurring_option_weekly')), 'weekly', 'recurring-freq-weekly')
      Divider().color($r('app.color.xq_comp_background_tertiary'))
      this.freqOptionRow(I18nText.get($r('app.string.recurring_option_monthly')), 'monthly', 'recurring-freq-monthly')
      Divider().color($r('app.color.xq_comp_background_tertiary'))
      this.freqOptionRow(I18nText.get($r('app.string.recurring_option_yearly')), 'yearly', 'recurring-freq-yearly')
      Divider().color($r('app.color.xq_comp_background_tertiary'))
      Row() {
        Text($r('app.string.recurring_first_date_label')).fontSize('14fp')
          .fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
        Text(this.anchorLocalDate).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
        if (!this.firstPosted) {
          Image($r('app.media.lucide_chevron_down1')).width(14).height(14)
            .fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
        }
      }.width('100%').constraintSize({ minHeight: 48 }).alignItems(VerticalAlign.Center)
        .id('recurring-anchor-row')
        .onClick(() => { if (!this.firstPosted && !this.saving) { this.pickAnchorDate(); } })
      if (this.mode === 'create') {
        Divider().color($r('app.color.xq_comp_background_tertiary'))
        Row() {
          Column({ space: 2 }) {
            Text($r('app.string.recurring_first_posted')).fontSize('14fp')
              .fontColor($r('app.color.xq_font_primary'))
            Text($r('app.string.recurring_first_posted_hint')).fontSize('12fp')
              .fontColor($r('app.color.xq_font_secondary'))
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Toggle({ type: ToggleType.Switch, isOn: this.firstPosted }).selectedColor($r('app.color.xq_brand'))
            .enabled(!this.saving).id('recurring-first-posted-toggle')
            .onChange((value: boolean) => { this.applyFirstPosted(value); })
        }.width('100%').constraintSize({ minHeight: 48 }).alignItems(VerticalAlign.Center)
          .id('recurring-first-posted-row')
      }
      Divider().color($r('app.color.xq_comp_background_tertiary'))
      Column({ space: 4 }) {
        Text($r('app.string.recurring_preview_label')).fontSize('12fp')
          .fontColor($r('app.color.xq_font_secondary')).width('100%')
        Text(this.previewDates().length > 0 ? this.previewText() : I18nText.get($r('app.string.recurring_preview_empty')))
          .fontSize('13fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
          .width('100%').id('recurring-preview-text')
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 8, bottom: 4 })
        .id('recurring-preview-section')
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('recurring-schedule-card')
  }

  private applyFreq(freq: RecurringFreq): void {
    if (this.saving || this.freq === freq) { return; }
    this.freq = freq;
    if (this.mode === 'create' && !this.firstPosted && !this.anchorEdited) {
      this.anchorLocalDate = this.defaultAnchor(freq);
      if (this.endKind === 'until_date' && this.endLocalDate < this.anchorLocalDate) { this.endLocalDate = this.anchorLocalDate; }
    }
  }

  private applyFirstPosted(value: boolean): void {
    const entry = this.sourceEntry;
    if (this.saving) { return; }
    this.firstPosted = value;
    if (value && entry !== undefined) {
      this.anchorLocalDate = entry.localDate;
      this.anchorEdited = true;
    }
  }

  @Builder
  private modeCard() {
    Column({ space: 4 }) {
      this.sectionTitle($r('app.string.recurring_mode_label'), 'recurring-mode-title')
      this.modeOptionRow(I18nText.get($r('app.string.recurring_mode_confirm')), false, 'recurring-mode-confirm')
      Divider().color($r('app.color.xq_comp_background_tertiary'))
      this.modeOptionRow(I18nText.get($r('app.string.recurring_mode_auto')), true, 'recurring-mode-auto')
      if (this.autoPost) {
        Text($r('app.string.recurring_mode_auto_hint')).fontSize('12fp')
          .fontColor($r('app.color.xq_font_secondary')).width('100%')
          .id('recurring-mode-auto-hint')
      }
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('recurring-mode-card')
  }

  @Builder
  private endCard() {
    Column({ space: 4 }) {
      this.sectionTitle($r('app.string.recurring_end_label'), 'recurring-end-title')
      this.endOptionRow(I18nText.get($r('app.string.recurring_end_never')), 'never', 'recurring-end-never')
      Divider().color($r('app.color.xq_comp_background_tertiary'))
      this.endOptionRow(I18nText.get($r('app.string.recurring_end_until_date')), 'until_date', 'recurring-end-until-date')
      if (this.endKind === 'until_date') {
        Row() {
          Text($r('app.string.recurring_end_date_label')).fontSize('14fp')
            .fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
          Text(this.endLocalDate).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
          Image($r('app.media.lucide_chevron_down1')).width(14).height(14)
            .fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
        }.width('100%').constraintSize({ minHeight: 48 }).alignItems(VerticalAlign.Center)
          .id('recurring-end-date-row').onClick(() => { if (!this.saving) { this.pickEndDate(); } })
      }
      Divider().color($r('app.color.xq_comp_background_tertiary'))
      this.endOptionRow(I18nText.get($r('app.string.recurring_end_count')), 'count', 'recurring-end-count')
      if (this.endKind === 'count') {
        Row({ space: 12 }) {
          Text($r('app.string.recurring_end_count_label')).fontSize('14fp')
            .fontColor($r('app.color.xq_font_secondary'))
          TextInput({ text: this.endCountText }).width(96).height(40).fontSize('14fp')
            .fontColor($r('app.color.xq_font_primary')).caretColor($r('app.color.xq_brand'))
            .padding({ left: 12, right: 12 }).backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
            .border({ width: 1, color: this.endError.length > 0 ? $r('app.color.xq_warning') : $r('app.color.xq_app_divider_subtle') })
            .enabled(!this.saving).maxLength(4).id('recurring-end-count-input')
            .type(InputType.Number)
            .onChange((value: string) => { this.endCountText = value; this.endError = ''; })
        }.width('100%').constraintSize({ minHeight: 48 }).alignItems(VerticalAlign.Center)
          .id('recurring-end-count-row')
      }
      if (this.endError.length > 0) {
        Text(this.endError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
          .id('recurring-end-error')
      }
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('recurring-end-card')
      .onAreaChange((_old: Area, area: Area) => { this.endCardY = Number(area.position.y); })
  }

  private applyEndKind(kind: RecurringEndKind): void {
    this.endKind = kind;
    if (kind === 'until_date' && this.endLocalDate < this.anchorLocalDate) { this.endLocalDate = this.anchorLocalDate; }
    this.endError = '';
  }

  @Builder
  private templateRow(label: string, value: string, rowId: string) {
    Row() {
      Text(label).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
      Blank()
      Text(value).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).textAlign(TextAlign.End)
        .constraintSize({ maxWidth: '62%' }).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.width('100%').padding({ top: 9, bottom: 9 }).alignItems(VerticalAlign.Center).id(rowId)
  }

  @Builder
  private templateCard() {
    Column({ space: 4 }) {
      this.sectionTitle($r('app.string.recurring_template_title'), 'recurring-template-title')
      this.templateRow(I18nText.get($r('app.string.recurring_kind_label')), this.templateKindLabel(),
        'recurring-template-kind')
      Row() {
        Text($r('app.string.recurring_template_amount')).fontSize('14fp')
          .fontColor($r('app.color.xq_font_secondary'))
        Blank()
        Text(this.templateCurrencyId()).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
          .margin({ bottom: 1 })
        Text(this.templateAmount()).fontSize('14fp').fontFamily('XiaoQiaoDINMedium')
          .fontColor($r('app.color.xq_font_primary'))
      }.width('100%').padding({ top: 9, bottom: 9 }).alignItems(VerticalAlign.Bottom)
        .id('recurring-template-amount')
      this.templateRow(I18nText.get($r('app.string.recurring_template_account')), this.templateSubject(),
        'recurring-template-account')
      Text($r('app.string.recurring_create_scope_hint')).fontSize('12fp')
        .fontColor($r('app.color.xq_font_secondary')).width('100%')
        .id('recurring-template-hint')
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('recurring-template-card')
  }

  @Builder
  private statusTextRow() {
    Row() {
      Text($r('app.string.recurring_status_label')).fontSize('14fp')
        .fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
      Text(this.statusText()).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
    }.width('100%').constraintSize({ minHeight: 48 }).alignItems(VerticalAlign.Center)
      .id('recurring-status-row')
  }

  private statusText(): string {
    const status = this.rule?.status || 'active';
    if (status === 'paused') { return I18nText.get($r('app.string.recurring_status_paused')); }
    if (status === 'ended') { return I18nText.get($r('app.string.recurring_status_ended')); }
    return I18nText.get($r('app.string.recurring_status_active'));
  }

  @Builder
  private amountSegmentsCard(rule: RecurringRuleView) {
    Column({ space: 8 }) {
      this.sectionTitle($r('app.string.recurring_amount_segments_title'), 'recurring-amount-segments-title')
      ForEach(this.amountSegments, (segment: RecurringAmountSegment) => {
        this.templateRow(segment.effectiveLocalDate,
          rule.currencyId + ' ' + Money.fromMinorText(segment.amountMinor, currencyUnit(rule.currencyId)).toDecimalString(),
          'recurring-amount-segment-' + segment.effectiveLocalDate)
      }, (segment: RecurringAmountSegment): string => segment.effectiveLocalDate + ':' + segment.amountMinor)
      if (rule.status !== 'ended') {
        Button($r('app.string.recurring_amount_change_title'), { type: ButtonType.Capsule })
          .width('100%').constraintSize({ minHeight: 44 }).fontSize('14fp')
          .fontColor($r('app.color.xq_font_emphasize')).backgroundColor(Color.Transparent)
          .enabled(!this.saving).id('recurring-amount-change').onClick(() => { this.beginAmountChange(); })
      }
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
  }

  @Builder
  private amountChangeForm(rule: RecurringRuleView) {
    Column({ space: 8 }) {
      Text($r('app.string.recurring_amount_effective_date')).fontSize('14fp')
        .fontColor($r('app.color.xq_font_secondary')).width('100%')
      Button({ type: ButtonType.Normal }) {
        Row({ space: 8 }) {
          Text(this.amountDate.length > 0 ? this.amountDate : I18nText.get($r('app.string.recurring_amount_effective_date')))
            .fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
          Image($r('app.media.lucide_chevron_down1')).width(14).height(14).draggable(false)
            .fillColor($r('app.color.xq_icon_tertiary'))
        }.width('100%').alignItems(VerticalAlign.Center)
      }.width('100%').constraintSize({ minHeight: 48 }).padding({ left: 14, right: 14 }).borderRadius(12)
        .backgroundColor($r('app.color.xq_comp_background_tertiary'))
        .enabled(!this.saving).onClick(() => { this.pickAmountDate(); }).id('recurring-amount-effective-date')
      Text($r('app.string.recurring_amount_new')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
        .width('100%').margin({ top: 8 })
      Row({ space: 8 }) {
        Text(rule.currencyId).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
        MoneyAmountField({ value: $amountText, fieldId: 'recurring-amount-new', currency: currencyUnit(rule.currencyId),
          fieldHeight: 48, fontSize: '18fp', disabled: this.saving,
          submitLabel: I18nText.get($r('app.string.split_done')),
          onChange: () => { this.saveError = ''; } }).layoutWeight(1)
      }.width('100%').padding({ left: 14, right: 14 }).borderRadius(12)
        .backgroundColor($r('app.color.xq_comp_background_tertiary'))
        .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
    Column({ space: 8 }) {
      this.sectionTitle($r('app.string.recurring_amount_preview'), 'recurring-amount-preview')
      ForEach(this.amountPreviewDates(rule), (date: string) => {
        this.templateRow(date, this.previewAmount(rule, date), 'recurring-amount-preview-' + date)
      }, (date: string): string => date + ':' + this.previewAmount(rule, date))
      Text($r('app.string.recurring_amount_hint')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
        .width('100%')
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
  }

  @Builder
  private lifecycleAction(label: Resource, color: Resource, rowId: string, action: () => void) {
    Button(label, { type: ButtonType.Capsule }).height(36).fontSize('12fp')
      .fontWeight(FontWeight.Medium).fontColor(color)
      .backgroundColor($r('app.color.xq_comp_background_tertiary'))
      .enabled(!this.saving).id(rowId).onClick(() => { action(); })
  }

  @Builder
  private lifecycleCard() {
    Column({ space: 12 }) {
      this.sectionTitle($r('app.string.recurring_lifecycle_title'), 'recurring-lifecycle-title')
      this.statusTextRow()
      Row({ space: 8 }) {
        if (this.rule?.status === 'active') {
          this.lifecycleAction($r('app.string.recurring_action_pause'), $r('app.color.xq_font_primary'),
            'recurring-action-pause', () => { this.setStatus('paused'); })
        } else if (this.rule?.status === 'paused') {
          this.lifecycleAction($r('app.string.recurring_action_resume'), $r('app.color.xq_brand'),
            'recurring-action-resume', () => { this.setStatus('active'); })
        }
        if (this.rule?.status !== 'ended') {
          this.lifecycleAction($r('app.string.recurring_action_end'), $r('app.color.xq_font_primary'),
            'recurring-action-end', () => { this.setStatus('ended'); })
        }
        this.lifecycleAction($r('app.string.recurring_action_delete'), $r('app.color.xq_warning'),
          'recurring-action-delete', () => { this.confirmDelete(); })
      }.width('100%')
      Text($r('app.string.recurring_edit_plan_hint')).fontSize('12fp')
        .fontColor($r('app.color.xq_font_secondary')).width('100%')
        .id('recurring-lifecycle-hint')
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .alignItems(HorizontalAlign.Start).id('recurring-lifecycle-card')
  }

  build() {
    HdsNavigation() {
      Column() {
        Scroll(this.scroller) {
          Column({ space: 16 }) {
            if (this.loading) {
              Text($r('app.string.recurring_loading')).fontSize('14fp')
                .fontColor($r('app.color.xq_font_secondary')).padding(24).id('recurring-edit-loading')
            } else if (this.loadError.length > 0) {
              Column({ space: 12 }) {
                Text(this.loadError).fontSize('14fp').fontColor($r('app.color.xq_warning'))
                Button($r('app.string.adjhist_8'), { type: ButtonType.Capsule })
                  .constraintSize({ minHeight: 40 }).fontSize('14fp').fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
                  .id('recurring-edit-retry').onClick(() => { this.load(); })
              }.width('100%').padding(24)
            } else if (this.editingAmount && this.rule !== undefined) {
              this.amountChangeForm(this.rule)
            } else {
              this.basicCard()
              if (this.rule !== undefined && (this.rule.status !== 'ended' || this.amountSegments.length > 0)) {
                this.amountSegmentsCard(this.rule)
              }
              this.scheduleCard()
              this.modeCard()
              this.endCard()
              this.templateCard()
              if (this.mode === 'edit') { this.lifecycleCard() }
            }
          }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 88 })
        }.id('recurring-edit-scroll').width('100%').layoutWeight(1).align(Alignment.Top)
          .scrollBar(BarState.Off).clip(false).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        if (!this.loading && this.loadError.length === 0) {
          Column({ space: 8 }) {
            if (this.saveError.length > 0) {
              Row({ space: 8 }) {
                Image($r('app.media.lucide_circle_alert1')).width(16).height(16)
                  .fillColor($r('app.color.xq_app_warning_text')).draggable(false)
                Text(this.saveError).fontSize('12fp').fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.xq_app_warning_text')).layoutWeight(1)
              }.width('100%').padding({ left: 12, right: 12, top: 10, bottom: 10 }).borderRadius(12)
                .backgroundColor($r('app.color.xq_app_warning_background')).id('recurring-save-error')
            }
            Button($r('app.string.recurring_save'), { type: ButtonType.Capsule })
              .width('100%').constraintSize({ minHeight: 44 }).fontSize('14fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
              .enabled(!this.saving).id('recurring-save-button').onClick(() => {
                if (this.editingAmount) { this.saveAmountChange(); } else { this.save(); }
              })
          }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset })
            .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        }
      }.width('100%').height('100%')
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: this.editingAmount ? $r('app.string.recurring_amount_change_title') :
            this.mode === 'edit' ? $r('app.string.recurring_edit_title') :
            $r('app.string.recurring_create_title') }, divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'recurring-edit-close', action: (): void => { this.attemptClose(); } } },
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
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM]).id('recurring-edit-page')
  }
}
