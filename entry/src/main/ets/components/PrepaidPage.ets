import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { DEFAULT_TRANSACTION_COLORS, TransactionColors, TransactionColorKind } from '../presentation/ledger/TransactionColors';
import { enabledCurrencies, validManualRate } from '../core/money/CurrencySettings';
import { ExpenseAmountInput } from '../presentation/ledger/ExpenseAmountInput';
import { MoneyAmountField } from './MoneyAmountField';
import { AmountKeyboard } from './AmountKeyboard';
import { MascotIllustration } from './MascotIllustration';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode,
  HdsNavigationMenuItemOptions } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { util } from '@kit.ArkTS';
import { ApiInfo } from '../utils/ApiInfo';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { PrepaidProject, PrepaidEvent, PrepaidDetail, PrepaidProjectCommand, PrepaidEventCommand, PrepaidEventKind,
  prepaidToday, prepaidStatus, validPrepaidDate } from '../domain/model/Prepaid';
import { LedgerAttachmentDraft } from '../domain/model/LedgerAttachment';
import { LedgerAccount, ExpenseCategory, SpendingNatureChoice } from '../domain/model/LedgerSnapshot';
import { Money } from '../core/money/Money';
import { CurrencyDefinition, currencyUnit, crossRate } from '../core/money/Currencies';
import { ExchangeRate } from '../core/money/ExchangeRate';
import { OfficialExchangeRates } from '../data/exchange/OfficialExchangeRates';
import { I18nText } from '../utils/I18nText';
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { Diag } from '../data/Diag';

@Component
export struct PrepaidPage {
  @StorageProp('transactionColorSelection') private transactionColorSelection: string = DEFAULT_TRANSACTION_COLORS;
  private transactionColor(kind: TransactionColorKind): Resource { return TransactionColors.color(kind,this.transactionColorSelection); }
  initialProjectId: string = '';
  returnToCaller: boolean = false;
  initialAction: string = '';
  onInitialActionHandled: () => void = () => {};
  workspace: LedgerWorkspace | undefined = undefined;
  @Prop @Watch('refreshTokenChanged') refreshToken: number = 0;
  @Prop accounts: LedgerAccount[] = [];
  @Prop categories: ExpenseCategory[] = [];
  @Prop incomeCategories: ExpenseCategory[] = [];
  @Prop spendingNatures: SpendingNatureChoice[] = [];
  onClose: () => void = () => {};
  onCreate: () => void = () => {};
  onRegisterBack: (handler: () => boolean) => void = () => {};
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  onChanged: () => Promise<void> = async () => {};
  onBusy: (value: boolean) => void = () => {};
  @State private projects: PrepaidProject[] = [];
  @State private detail: PrepaidDetail | undefined = undefined;
  @State private loading: boolean = false;
  @State private working: boolean = false;
  @State private error: string = '';
  @State private message: string = '';
  @State private filter: string = 'open';
  /** 平级切换动效：内容淡入并沿切换方向位移归位（同首页全部/收入/支出）。 */
  @State private switchReveal: number = 1;
  @State private switchDirection: number = 1;
  @State private listAction: string = '';
  @State private showForm: boolean = false;
  @State private action: string = 'create';
  /** 详情是否以滑入转场打开；初始直达或操作直通时关闭，避免空屏滑入。 */
  @State private drillTransition: boolean = false;
  private listScrollY: number = 0;
  @State private refundBottomInset: number = 0;
  private refundInsetRequest: number = 0;
  @State private nameText: string = '';
  @State private merchantText: string = '';
  @State private currencyCode: string = 'CNY';
  @State private expiryText: string = '';
  @State private projectNote: string = '';
  @State private includeNet: boolean = true;
  @State private amountText: string = '';
  @State private dateText: string = '';
  @State private noteText: string = '';
  @State private accountId: string = '';
  @State private categoryId: string = '';
  @State private incomeCategoryId: string = '';
  @State private natureId: string = '';
  @State private includeBudget: boolean = true;
  @State private bookRate: string = '';
  @State private cashRate: string = '';
  @State private actualCash: string = '';
  @State private quoteDate: string = '';
  @State private quoteSource: string = 'manual';
  @State private images: LedgerAttachmentDraft[] = [];
  @State private formError: string = '';
  private formProjectId: string = '';
  private eventId: string = '';
  private formRevision: number = 1;
  private active: boolean = false;
  private request: number = 0;
  private pendingRefresh: boolean = false;
  private readonly scroller: Scroller = new Scroller();
  private readonly formScroller: Scroller = new Scroller();
  private readonly bookRateController: TextInputController = new TextInputController();
  private readonly cashRateController: TextInputController = new TextInputController();

  private pressBookRate(key: string): void {
    if (key === '保存') { this.bookRateController.stopEditing(); return; }
    const next = ExpenseAmountInput.appendDecimal(this.bookRate, key, 12);
    if (next !== this.bookRate) { this.bookRate = next; this.quoteSource = 'manual'; this.quoteDate = this.dateText; }
  }

  private pressCashRate(key: string): void {
    if (key === '保存') { this.cashRateController.stopEditing(); return; }
    const next = ExpenseAmountInput.appendDecimal(this.cashRate, key, 12);
    if (next !== this.cashRate) { this.cashRate = next; this.quoteSource = 'manual'; this.quoteDate = this.dateText; }
  }

  @Builder
  private bookRateKeypad() {
    AmountKeyboard({ prefix: 'prepaid-book-rate', disabled: this.working,
      canSubmit: this.bookRate.length === 0 || validManualRate(this.bookRate),
      onDismiss: () => { this.bookRateController.stopEditing(); },
      onKey: (key: string) => { this.pressBookRate(key); } })
  }

  @Builder
  private cashRateKeypad() {
    AmountKeyboard({ prefix: 'prepaid-cash-rate', disabled: this.working,
      canSubmit: this.cashRate.length === 0 || validManualRate(this.cashRate),
      onDismiss: () => { this.cashRateController.stopEditing(); },
      onKey: (key: string) => { this.pressCashRate(key); } })
  }

  aboutToAppear(): void { this.active = true; this.onRegisterBack(()=>{this.closePage();return true;}); this.openInitialAction(); }
  aboutToDisappear(): void { this.active = false; this.request++; this.onBusy(false); this.discardImages(); }

  private refreshTokenChanged(): void {
    if (!this.active) { return; }
    if (this.working || this.loading) { this.pendingRefresh = true; return; }
    this.reload(this.detail?.project.id || '');
  }
  private async openInitialAction(): Promise<void> {
    const action = this.initialAction;
    if (this.initialProjectId.length === 0) {
      if (action === 'all') { this.filter = 'all'; }
      if (action === 'consume' || action === 'refund' || action === 'pending') { this.listAction = action; }
    }
    this.onInitialActionHandled();
    await this.reload(this.initialProjectId);
    if (!this.active || this.error || this.detail?.project.id !== this.initialProjectId) { return; }
    if (['consume', 'refund', 'fund', 'edit'].includes(action)) { this.openForm(action); }
  }
  private setWorking(value: boolean): void {
    this.working = value;
    this.onBusy(value);
    if (!value) { this.flushPendingRefresh(); }
  }
  private flushPendingRefresh(): void {
    if (!this.active || !this.pendingRefresh || this.working || this.loading) { return; }
    this.pendingRefresh = false;
    this.reload(this.detail?.project.id || '');
  }
  private bookCode(): string { return this.workspace?.bookCurrency.id || 'CNY'; }
  private money(minor: string, code: string = this.bookCode()): string { return Money.fromMinorText(minor,currencyUnit(code)).toDecimalString(); }
  private title(): string {
    if (this.action==='create') { return I18nText.get($r('app.string.prepaid_1')); }
    if (this.action==='edit') { return I18nText.get($r('app.string.prepaid_2')); }
    if (this.action==='fund') { return I18nText.get($r('app.string.swipe_2')); }
    return this.action==='consume' ? I18nText.get($r('app.string.prepaid_3')) : I18nText.get($r('app.string.prepaid_4'));
  }
  private label(kind: string): string { return kind==='fund' ? I18nText.get($r('app.string.prepaid_5')) : kind==='consume' ? I18nText.get($r('app.string.swipe_1')) : I18nText.get($r('app.string.recovery_4')); }
  private due(project: PrepaidProject): string {
    if (!project.expiryDate || BigInt(project.remainingMinor)<=BigInt(0)) { return ''; }
    const days = (Date.parse(project.expiryDate+'T00:00:00Z')-Date.parse(prepaidToday()+'T00:00:00Z'))/86400000;
    return days<0 ? I18nText.get($r('app.string.prepaid_6')) : days===0 ? I18nText.get($r('app.string.prepaid_7')) : days<=7 ? days.toString()+I18nText.get($r('app.string.prepaid_8')) : '';
  }
  private listTitle(): Resource {
    if (this.listAction === 'consume') { return $r('app.string.swipe_1'); }
    if (this.listAction === 'refund') { return $r('app.string.recovery_4'); }
    if (this.listAction === 'pending') { return $r('app.string.prepaid_88'); }
    return $r('app.string.prepaid_91');
  }

  private visible(): PrepaidProject[] {
    if (this.listAction.length > 0) {
      return this.projects.filter((item: PrepaidProject) => BigInt(item.remainingMinor) > BigInt(0));
    }
    return this.projects.filter((item: PrepaidProject) => this.filter === 'all' ||
      (this.filter === 'closed' ? BigInt(item.remainingMinor) === BigInt(0) && BigInt(item.fundedMinor) > BigInt(0) :
        BigInt(item.remainingMinor) > BigInt(0) || BigInt(item.fundedMinor) === BigInt(0)));
  }
  private timeline(): PrepaidEvent[] { return this.detail?.events.slice().reverse() || []; }
  private isLatestEvent(eventId: string): boolean {
    const events = this.detail?.events || [];
    return events[events.length - 1]?.id === eventId;
  }
  private errorText(error: Error): string {
    const code=error.message || '';
    if (code.includes('PREPAID_EXCEEDS_REMAINING') || code.includes('PREPAID_ALLOCATION')) { return I18nText.get($r('app.string.prepaid_9')); }
    if (code.includes('PREPAID_NOT_EMPTY')) { return I18nText.get($r('app.string.prepaid_10')); }
    if (code.includes('PREPAID_EMPTY_CONFIRMATION_REQUIRED')) { return I18nText.get($r('app.string.prepaid_11')); }
    if (code.includes('PREPAID_LINKED_HISTORY')) { return I18nText.get($r('app.string.prepaid_12')); }
    if (code.includes('PREPAID_CLEANUP')) { return I18nText.get($r('app.string.prepaid_13')); }
    if (code.includes('PREPAID_CHANGED') || code.includes('PREPAID_UNDO_ORDER')) { return I18nText.get($r('app.string.prepaid_14')); }
    if (code.includes('ACCOUNT_UNAVAILABLE')) { return I18nText.get($r('app.string.prepaid_15')); }
    if (code.includes('EXPENSE_HAS_RECOVERIES')) { return I18nText.get($r('app.string.prepaid_16')); }
    if (code.includes('PREPAID_CATEGORY')) { return I18nText.get($r('app.string.prepaid_17')); }
    return I18nText.get($r('app.string.prepaid_18'));
  }
  private async reload(id: string = ''): Promise<void> {
    if (this.workspace===undefined) { return; }
    const version=++this.request; this.loading=true; this.error='';
    try {
      const list=await this.workspace.prepaidProjects();
      const current=id || this.detail?.project.id || '';
      const detail=current ? await this.workspace.prepaidDetail(current) : undefined;
      if (this.active && version===this.request) { this.projects=list; this.detail=detail; }
    } catch (_) { if (this.active && version===this.request) { this.error=I18nText.get($r('app.string.prepaid_19')); } }
    finally {
      if (this.active && version===this.request) {
        this.loading=false;
        this.flushPendingRefresh();
      }
    }
  }

  private selectFilter(next: string): void {
    if (next === this.filter) { return; }
    const order = (value: string): number => value === 'open' ? 0 : value === 'closed' ? 1 : 2;
    this.switchDirection = order(next) > order(this.filter) ? 1 : -1;
    this.switchReveal = 0;
    this.filter = next;
    this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
      this.switchReveal = 1;
    });
  }
  private async openProject(project: PrepaidProject): Promise<void> {
    if (this.working || this.loading) { return; }
    if (this.detail === undefined) {
      this.listScrollY = this.scroller.currentOffset().yOffset;
      this.drillTransition = true;
    }
    await this.reload(project.id);
    if (this.active && !this.error && this.detail?.project.id === project.id &&
      (this.listAction === 'consume' || this.listAction === 'refund')) {
      this.openForm(this.listAction);
    }
  }
  private openForm(action: string): void {
    if (this.working || this.loading) { return; }
    const project=this.detail?.project;
    if (action!=='create' && project===undefined) { return; }
    if ((action==='consume' || action==='refund') && BigInt(project?.remainingMinor || '0')<=BigInt(0)) {
      this.message=I18nText.get($r('app.string.prepaid_20')); return;
    }
    this.action=action; this.formProjectId=action==='create' ? util.generateRandomUUID() : project?.id || '';
    this.eventId=util.generateRandomUUID(); this.formRevision=project?.revision || 1;
    this.currencyCode=action==='create' ? this.bookCode() : project?.currencyId || 'CNY';
    this.nameText=action==='create' ? '' : project?.name || ''; this.merchantText=action==='create' ? '' : project?.merchant || '';
    this.projectNote=action==='create' ? '' : project?.note || ''; this.expiryText=action==='create' ? '' : project?.expiryDate || '';
    this.includeNet=action==='create' || project?.includeInNetAssets===true;
    this.amountText=''; this.actualCash=''; this.dateText=prepaidToday(); this.noteText=''; this.formError=''; this.images=[];
    this.accountId=this.accounts.find((item: LedgerAccount) => item.currencyId===this.currencyCode)?.id || this.accounts[0]?.id || '';
    const preset=this.detail?.events.find((event:PrepaidEvent)=>event.kind==='fund' && event.entryContext!==undefined)?.entryContext;
    this.categoryId=this.categories.find((item:ExpenseCategory)=>item.id===preset?.categoryId)?.id || this.categories[0]?.id || ''; this.incomeCategoryId=this.incomeCategories[0]?.id || ''; this.natureId=this.spendingNatures.find((item:SpendingNatureChoice)=>item.id===preset?.spendingNatureId)?.id || ''; this.includeBudget=preset?.includeInBudget!==false;
    this.resetRates(); this.showForm=true;
  }
  private accountCode(): string { return this.accounts.find((item: LedgerAccount) => item.id===this.accountId)?.currencyId || this.currencyCode; }
  private resetRates(): void { this.bookRate=this.currencyCode===this.bookCode() ? '1' : ''; this.cashRate=this.accountCode()===this.currencyCode ? '1' : ''; this.quoteSource='manual'; this.quoteDate=''; this.actualCash=''; }
  private choose(title: string, values: string[], index: number, accept: (index: number) => void): void {
    if (this.working) { return; }
    this.getUIContext().getFocusController().clearFocus();
    this.getUIContext().showTextPickerDialog({ range: values, selected: Math.max(0,index),
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') }, acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_secondary') },
      onAccept: (result: TextPickerResult) => { if (this.active && this.showForm) { accept(typeof result.index==='number' ? result.index : result.index[0]); } }
    });
  }
  private chooseCurrency(): void {
    const choices = enabledCurrencies();
    this.choose(I18nText.get($r('app.string.prepaid_21')), choices.map((item: CurrencyDefinition) => item.code+' · '+item.name),Math.max(0,choices.findIndex((item: CurrencyDefinition) => item.code===this.currencyCode)),
      (index: number) => { this.currencyCode=choices[index].code; this.amountText=''; this.resetRates(); });
  }
  private chooseAccount(): void {
    if (this.accounts.length===0) { this.formError=I18nText.get($r('app.string.prepaid_22')); return; }
    this.choose(I18nText.get($r('app.string.editor_69')),this.accounts.map((item: LedgerAccount) => item.name+' · '+item.currencyId),this.accounts.findIndex((item: LedgerAccount) => item.id===this.accountId),
      (index: number) => { this.accountId=this.accounts[index].id; this.resetRates(); });
  }
  private chooseCategory(income: boolean = false): void {
    const values=income ? this.incomeCategories : this.categories;
    if (values.length===0) { this.formError=I18nText.get($r('app.string.prepaid_23')); return; }
    this.choose(I18nText.get($r('app.string.prepaid_24')),values.map((item: ExpenseCategory) => item.name),values.findIndex((item: ExpenseCategory) => item.id===(income ? this.incomeCategoryId : this.categoryId)),
      (index: number) => { if (income) { this.incomeCategoryId=values[index].id; } else { this.categoryId=values[index].id; } });
  }
  private chooseNature(): void {
    this.choose(I18nText.get($r('app.string.detail_31')),[I18nText.get($r('app.string.prepaid_25')),...this.spendingNatures.map((item: SpendingNatureChoice) => item.name)],this.spendingNatures.findIndex((item: SpendingNatureChoice) => item.id===this.natureId)+1,
      (index: number) => { this.natureId=index===0 ? '' : this.spendingNatures[index-1].id; });
  }
  private chooseDate(expiry: boolean): void {
    if (this.working) { return; }
    this.getUIContext().getFocusController().clearFocus();
    this.getUIContext().showDatePickerDialog({ selected:new Date((expiry ? this.expiryText || prepaidToday() : this.dateText)+'T12:00:00'),
      selectedTextStyle: { color:$r('app.color.xq_font_emphasize') }, acceptButtonStyle:{ fontColor:$r('app.color.xq_font_emphasize') }, cancelButtonStyle:{ fontColor:$r('app.color.xq_font_emphasize') },
      onDateAccept:(date:Date) => { if (this.active && this.showForm) { const value=`${date.getFullYear()}-${String(date.getMonth()+1).padStart(2,'0')}-${String(date.getDate()).padStart(2,'0')}`; if (expiry) { this.expiryText=value; } else { this.dateText=value; } } }
    });
  }
  private async loadRates(): Promise<void> {
    if (this.working) { return; }
    if (!validPrepaidDate(this.dateText)) { this.formError=I18nText.get($r('app.string.prepaid_26')); return; }
    this.setWorking(true); this.formError='';
    try {
      const book=await OfficialExchangeRates.quote(this.currencyCode,this.bookCode(),this.dateText);
      const cash=await OfficialExchangeRates.quote(this.currencyCode,this.accountCode(),this.dateText);
      if (this.active) {
        this.bookRate=book.rate; this.cashRate=cash.rate; this.quoteDate=book.source==='same_currency' ? cash.date : book.date;
        this.quoteSource=book.source==='manual' || cash.source==='manual' ? 'manual' : book.source==='ECB_CACHE' || cash.source==='ECB_CACHE' ? 'ECB_CACHE' : 'ECB';
      }
    } catch (_) { if (this.active) { this.formError=I18nText.get($r('app.string.prepaid_27')); } }
    finally { if (this.active) { this.setWorking(false); } }
  }
  private async chooseImages(): Promise<void> {
    if (this.working || this.workspace===undefined || this.images.length>=9) { return; }
    this.getUIContext().getFocusController().clearFocus(); this.setWorking(true);
    try {
      const options=new photoAccessHelper.PhotoSelectOptions(); options.maxSelectNumber=9-this.images.length; options.MIMEType=photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      const picked=await new photoAccessHelper.PhotoViewPicker().select(options);
      for (const uri of picked.photoUris) {
        if (!this.active) { return; }
        const draft=await this.workspace.saveImageAttachment(uri,'original');
        if (!this.active) { await this.workspace.discardUnpersistedImage(draft); return; }
        if (!this.images.some((item: LedgerAttachmentDraft) => item.sha256===draft.sha256)) { this.images=[...this.images,draft]; }
      }
    } catch (_) { if (this.active) { this.formError=I18nText.get($r('app.string.prepaid_28')); } }
    finally { if (this.active) { this.setWorking(false); } }
  }
  private discardImages(): void {
    const images=this.images; this.images=[];
    for (const image of images) { this.workspace?.discardUnpersistedImage(image).catch(() => {}); }
  }
  private projectCommand(): PrepaidProjectCommand {
    return { id:this.formProjectId,bookId:this.workspace?.bookId() || '',name:this.nameText,merchant:this.merchantText,currencyId:this.currencyCode,
      expiryDate:this.expiryText,note:this.projectNote,includeInNetAssets:this.includeNet,expectedRevision:this.action==='edit' ? this.formRevision : undefined };
  }
  private eventCommand(): PrepaidEventCommand {
    const amount=ExpenseAmountInput.nonnegative(this.amountText,currencyUnit(this.currencyCode));
    const kind:PrepaidEventKind=this.action==='create' || this.action==='fund' ? 'fund' : this.action==='refund' ? 'refund' : 'consume';
    let cash:Money | undefined=undefined; let cashBook:Money | undefined=undefined;
    if (kind!=='consume') {
      const code=this.accountCode();
      cash=code===this.currencyCode ? amount : this.actualCash ? ExpenseAmountInput.nonnegative(this.actualCash,currencyUnit(code)) : new ExchangeRate(amount.currency,currencyUnit(code),this.cashRate).convert(amount);
      cashBook=code===this.bookCode() ? cash : new ExchangeRate(cash.currency,currencyUnit(this.bookCode()),crossRate(this.bookRate,this.cashRate)).convert(cash);
    }
    const date=new Date(this.dateText+'T12:00:00');
    return { id:this.eventId,projectId:this.formProjectId,bookId:this.workspace?.bookId() || '',expectedRevision:this.action==='create' ? 1 : this.formRevision,kind:kind,
      amount:amount,accountId:kind==='consume' ? '' : this.accountId,cash:cash,cashBook:cashBook,rateSource:this.actualCash ? 'manual' : this.quoteSource,
      rateDate:this.quoteDate || this.dateText,bookRate:this.bookRate,cashRate:this.cashRate,categoryId:this.categoryId,incomeCategoryId:this.incomeCategoryId,
      spendingNatureId:this.natureId,includeInBudget:this.includeBudget,occurredAtMs:date.getTime(),localDate:this.dateText,offsetMinutes:-date.getTimezoneOffset(),note:this.noteText,attachments:this.images };
  }
  private async save(): Promise<void> {
    if (this.working || this.workspace===undefined) { return; }
    this.getUIContext().getFocusController().clearFocus(); this.setWorking(true); this.formError=''; this.message='';
    try {
      if (this.action==='edit') { await this.workspace.editPrepaid(this.projectCommand()); }
      else if (this.action==='create') { await this.workspace.createPrepaid(this.projectCommand(),this.eventCommand()); }
      else { await this.workspace.savePrepaidEvent(this.eventCommand()); }
      this.images=[]; this.showForm=false;
      this.message=I18nText.get($r('app.string.prepaid_29'));
      await this.reload(this.formProjectId);
      try { await this.onChanged(); } catch (_) { this.error=I18nText.get($r('app.string.prepaid_30')); }
    } catch (error) { this.formError=this.errorText(error as Error); }
    finally { if (this.active) { this.setWorking(false); } }
  }
  private async undo(): Promise<void> {
    const project=this.detail?.project; const events=this.detail?.events || []; const latest=events[events.length-1];
    if (this.working || this.loading || project===undefined || latest===undefined || this.workspace===undefined) { return; }
    this.setWorking(true); this.error=''; this.message='';
    try {
      const last = events.length === 1;
      const result=await this.getUIContext().getPromptAction().showDialog({title:last ? $r('app.string.prepaid_31') : $r('app.string.prepaid_32'),message:this.label(latest.kind)+' '+this.money(latest.amountMinor,project.currencyId)+' '+project.currencyId+I18nText.get($r('app.string.prepaid_33'))+(last ? I18nText.get($r('app.string.prepaid_34'))+project.name+I18nText.get($r('app.string.prepaid_35')) : ''),
        buttons:[{text:$r('app.string.calib_9'),color:$r('app.color.xq_font_primary')},{text:last ? $r('app.string.prepaid_36') : $r('app.string.prepaid_37'),color:$r('app.color.xq_warning')}]});
      if (result.index!==1) { return; }
      const deleted = await this.workspace.undoPrepaid(project.id,latest.id,project.revision,last);
      if (deleted) { await this.projectDeleted(); }
      else { this.message=I18nText.get($r('app.string.prepaid_38')); await this.reload(project.id); await this.onChanged(); }
    } catch (error) { this.error=this.errorText(error as Error); }
    finally { if (this.active) { this.setWorking(false); } }
  }
  private async projectDeleted(): Promise<void> {
    this.detail=undefined; this.message=I18nText.get($r('app.string.prepaid_39'));
    await this.reload();
    try { await this.onChanged(); } catch (_) { this.error=I18nText.get($r('app.string.prepaid_40')); }
    if (this.returnToCaller) { this.setWorking(false); this.onClose(); }
  }
  private async deleteEmptyProject(): Promise<void> {
    const project=this.detail?.project;
    if (this.working || this.loading || project===undefined || this.workspace===undefined || (this.detail?.events.length || 0)>0) { return; }
    this.setWorking(true); this.error='';
    try {
      const result=await this.getUIContext().getPromptAction().showDialog({title:$r('app.string.prepaid_41'),
        message:I18nText.get($r('app.string.prepaid_42'))+project.name+I18nText.get($r('app.string.prepaid_43')),
        buttons:[{text:$r('app.string.calib_9'),color:$r('app.color.xq_font_primary')},{text:$r('app.string.prepaid_44'),color:$r('app.color.xq_warning')}]});
      if (result.index!==1) { return; }
      await this.workspace.deleteEmptyPrepaid(project.id,project.revision);
      await this.projectDeleted();
    } catch (error) { this.error=this.errorText(error as Error); }
    finally { if (this.active) { this.setWorking(false); } }
  }
  private closePage(): void {
    if (this.showForm) { if (!this.working) { this.showForm=false; } return; }
    if (!this.working && !this.loading) {
      if (this.detail!==undefined && !this.returnToCaller) {
        this.request++; this.detail=undefined; this.error=''; this.message='';
        // 返回列表时恢复进入详情前的滚动位置（列表 Scroll 重挂载需一帧）。
        const offset = this.listScrollY;
        setTimeout(() => { if (this.active) { this.scroller.scrollTo({ xOffset: 0, yOffset: offset }); } }, 32);
      } else { this.onClose(); }
    }
  }
  private async measureRefundBottomInset(): Promise<void> {
    if (this.action !== 'refund' || !this.showForm) { return; }
    const request = ++this.refundInsetRequest;
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) {
      Diag.error('PrepaidPage.measureRefundBottomInset', error);
    }
    if (request === this.refundInsetRequest && this.showForm && this.action === 'refund') {
      this.refundBottomInset = inset;
    }
  }

  private sheetOptions(): SheetOptions {
    const options:SheetOptions={height:SheetSize.LARGE,showClose:false,shouldDismiss:(action:SheetDismiss)=>{if (!this.working) {action.dismiss();}},
      onAppear: () => { this.measureRefundBottomInset(); },
      onDisappear:()=>{if (!this.working) {this.discardImages();}}};
    if (ApiInfo.isLightSenseApiAvailable()) {
      if (this.sheetMaterial!==undefined) {applyPopupMaterial(options, this.sheetMaterial);}
      else {options.backgroundColor=$r('app.color.xq_app_surface_card');}
    } else {
      options.backgroundColor=$r('app.color.xq_app_surface_card');
    }
    return options;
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
  private choice(label:string,value:string,action:()=>void) {
    Row({space:12}) {
      Text(label).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
      Text(value).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1).textAlign(TextAlign.End).maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
      Image($r('app.media.lucide_chevron_down1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
    }.width('100%').height(48).enabled(!this.working).onClick(action)
  }
  @Builder
  private form() {
    HdsNavigation() {
      Column({space:12}) {
        Scroll(this.formScroller) {
        Column({space:14}) {
          if (this.action==='create' || this.action==='edit') {
            Column({space:12}) {
            Text($r('app.string.prepaid_45')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
            TextInput({text:this.nameText,placeholder:$r('app.string.prepaid_46')}).fontSize('14fp').height(48).padding({left:14,right:14}).placeholderFont({size:'14fp'}).borderRadius(12).backgroundColor($r('app.color.xq_app_surface_page')).maxLength(40).enabled(!this.working).onChange((value:string)=>{this.nameText=value;})
            TextInput({text:this.merchantText,placeholder:$r('app.string.prepaid_47')}).fontSize('14fp').height(48).padding({left:14,right:14}).placeholderFont({size:'14fp'}).borderRadius(12).backgroundColor($r('app.color.xq_app_surface_page')).maxLength(100).enabled(!this.working).onChange((value:string)=>{this.merchantText=value;})
            if (this.action==='create') { this.choice(I18nText.get($r('app.string.editor_27')),this.currencyCode,()=>{this.chooseCurrency();}) }
            this.choice(I18nText.get($r('app.string.prepaid_48')),this.expiryText || I18nText.get($r('app.string.prepaid_25')),()=>{this.chooseDate(true);})
            if (this.expiryText) { Button($r('app.string.prepaid_49')).fontSize('12fp').backgroundColor(Color.Transparent).fontColor($r('app.color.xq_font_secondary')).enabled(!this.working).onClick(()=>{this.expiryText='';}) }
            Row() { Text($r('app.string.prepaid_50')).fontSize('14fp').layoutWeight(1); Toggle({type:ToggleType.Switch,isOn:this.includeNet}).selectedColor($r('app.color.xq_brand')).enabled(!this.working).onChange((value:boolean)=>{this.includeNet=value;}) }.width('100%')
            TextArea({text:this.projectNote,placeholder:$r('app.string.prepaid_51')}).fontSize('14fp').placeholderFont({ size: '14fp' }).height(88).padding(14).backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12).enabled(!this.working).maxLength(2000).onChange((value:string)=>{this.projectNote=value;})
            }.padding(16).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
          }
          if (this.action!=='edit') {
            Column({space:8}) {
            Text(I18nText.get(this.action === 'create' || this.action === 'fund' ? $r('app.string.prepaid_52') :
              this.action === 'consume' ? $r('app.string.prepaid_53') : $r('app.string.prepaid_54')) + ' · ' + this.currencyCode)
              .fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
            MoneyAmountField({value:$amountText,fieldId:'prepaid-amount',currency:currencyUnit(this.currencyCode),
              fontSize:'36fp',fieldHeight:64,placeholder:currencyUnit(this.currencyCode).scale===0 ? '0' : '0.00',
              disabled:this.working,submitLabel:this.action==='consume' ? I18nText.get($r('app.string.prepaid_55')) : this.action==='refund' ? I18nText.get($r('app.string.prepaid_56')) : I18nText.get($r('app.string.prepaid_57')),
              onChange:()=>{this.formError='';},onSubmit:()=>{this.save();}})
            if (this.action==='consume' || this.action==='refund') {
              Row() {
                Text(I18nText.get($r('app.string.prepaid_58'))+this.money(this.detail?.project.remainingMinor || '0',this.currencyCode)+' '+this.currencyCode).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
                Button($r('app.string.recovery_13'), {type:ButtonType.Capsule}).height(30).padding({left:10,right:10}).fontSize('12fp').backgroundColor(Color.Transparent).fontColor($r('app.color.xq_font_emphasize')).enabled(!this.working).onClick(()=>{this.amountText=this.money(this.detail?.project.remainingMinor || '0',this.currencyCode);})
              }.width('100%')
            }
            }.padding(16).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
            Column({space:4}) {
            this.choice(I18nText.get($r('app.string.import_55')),this.dateText,()=>{this.chooseDate(false);})
            if (this.action!=='consume') {
              this.choice(this.action==='refund' ? I18nText.get($r('app.string.recovery_3')) : I18nText.get($r('app.string.editor_81')),this.accounts.find((item:LedgerAccount)=>item.id===this.accountId)?.name || I18nText.get($r('app.string.editor_69')),()=>{this.chooseAccount();})
              if (this.currencyCode!==this.bookCode()) { TextInput({text:this.bookRate,placeholder:I18nText.get($r('app.string.prepaid_59'))+this.currencyCode+' = ? ' + this.bookCode(),controller:this.bookRateController}).fontSize('14fp').placeholderFont({size:'14fp'}).height(48).padding({left:14,right:14}).caretColor($r('app.color.xq_brand')).backgroundColor($r('app.color.xq_app_surface_page')).border({width:1,color:$r('app.color.xq_app_divider_subtle')}).borderRadius(12).enabled(!this.working).copyOption(CopyOptions.None).selectionMenuHidden(true).customKeyboard(this.bookRateKeypad(),{supportAvoidance:true}).onWillInsert((value:InsertValue):boolean=>{for(const character of value.insertValue){this.pressBookRate(character);}return false;}).onWillDelete(():boolean=>{this.pressBookRate('⌫');return false;}) }
              if (this.accountCode()!==this.currencyCode) {
                TextInput({text:this.cashRate,placeholder:I18nText.get($r('app.string.prepaid_60'))+this.currencyCode+' = ? '+this.accountCode(),controller:this.cashRateController}).fontSize('14fp').placeholderFont({size:'14fp'}).height(48).padding({left:14,right:14}).caretColor($r('app.color.xq_brand')).backgroundColor($r('app.color.xq_app_surface_page')).border({width:1,color:$r('app.color.xq_app_divider_subtle')}).borderRadius(12).enabled(!this.working).copyOption(CopyOptions.None).selectionMenuHidden(true).customKeyboard(this.cashRateKeypad(),{supportAvoidance:true}).onWillInsert((value:InsertValue):boolean=>{for(const character of value.insertValue){this.pressCashRate(character);}return false;}).onWillDelete(():boolean=>{this.pressCashRate('⌫');return false;})
                MoneyAmountField({value:$actualCash,fieldId:'prepaid-actual-cash',currency:currencyUnit(this.accountCode()),
                  fontSize:'14fp',allowEmpty:true,placeholder:I18nText.get($r('app.string.prepaid_61'))+this.accountCode()+I18nText.get($r('app.string.prepaid_62')),disabled:this.working,
                  onChange:()=>{this.formError='';}})
              }
              if (this.currencyCode!==this.bookCode() || this.accountCode()!==this.currencyCode) {
                Button($r('app.string.prepaid_63')).fontSize('13fp').backgroundColor(Color.Transparent).fontColor($r('app.color.xq_font_emphasize')).enabled(!this.working).onClick(()=>{this.loadRates();})
                Text((this.quoteDate ? this.quoteDate + ' · ' : '') +
                  I18nText.get(this.quoteSource === 'manual' ? $r('app.string.curr_2') : $r('app.string.prepaid_64')))
                  .fontSize('12fp').fontColor($r('app.color.xq_font_tertiary')).width('100%')
              }
            }
            if (this.action==='consume' || this.action==='refund') {
              this.choice(this.action==='consume' ? I18nText.get($r('app.string.catmgmt_24')) : I18nText.get($r('app.string.prepaid_65')),this.categories.find((item:ExpenseCategory)=>item.id===this.categoryId)?.name || I18nText.get($r('app.string.prepaid_24')),()=>{this.chooseCategory();})
              if (this.action==='refund') { this.choice(I18nText.get($r('app.string.prepaid_66')),this.incomeCategories.find((item:ExpenseCategory)=>item.id===this.incomeCategoryId)?.name || I18nText.get($r('app.string.prepaid_24')),()=>{this.chooseCategory(true);}) }
            }
            if (this.action==='consume') {
              this.choice(I18nText.get($r('app.string.detail_31')),this.spendingNatures.find((item:SpendingNatureChoice)=>item.id===this.natureId)?.name || I18nText.get($r('app.string.prepaid_25')),()=>{this.chooseNature();})
              Row() { Text($r('app.string.import_65')).fontSize('14fp').layoutWeight(1); Toggle({type:ToggleType.Switch,isOn:this.includeBudget}).selectedColor($r('app.color.xq_brand')).enabled(!this.working).onChange((value:boolean)=>{this.includeBudget=value;}) }.width('100%')
              Text($r('app.string.prepaid_67')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
            }
            }.padding({left:16,right:16,top:8,bottom:12}).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
            Column({space:14}) {
            TextArea({text:this.noteText,placeholder:$r('app.string.prepaid_68')}).fontSize('14fp').placeholderFont({ size: '14fp' }).height(88).padding(14).backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12).maxLength(2000).enabled(!this.working).onChange((value:string)=>{this.noteText=value;})
            this.imageDrafts()
            }.padding(16).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
          }
          if (this.formError) { Text(this.formError).fontSize('13fp').fontColor($r('app.color.xq_warning')).width('100%').padding({ left: 8, right: 8 }) }
        }.width('100%').padding({bottom:16}).justifyContent(FlexAlign.Start).alignItems(HorizontalAlign.Start)
      }.layoutWeight(1).width('100%').align(Alignment.Top).scrollable(ScrollDirection.Vertical)
        .scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
      Button(this.working ? $r('app.string.cloud_64') : this.action==='edit' ? $r('app.string.editor_109') : this.action==='consume' ? $r('app.string.prepaid_55') : this.action==='refund' ? $r('app.string.prepaid_56') : $r('app.string.prepaid_57'))
        .height(48).width('100%').borderRadius(24).fontSize('14fp').fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.xq_font_on_primary'))
        .backgroundColor($r('app.color.xq_brand')).enabled(!this.working)
        .margin({ bottom: this.refundBottomInset })
        .id('prepaid-form-submit').onClick(()=>{this.save();})
      }.padding({ left: 16, right: 16, top: 12, bottom: 0 })
        .width('100%').height('100%')
        .justifyContent(FlexAlign.Start).alignItems(HorizontalAlign.Start)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        .onAreaChange((previous: Area, current: Area) => {
          if (previous.width !== current.width || previous.height !== current.height) { this.measureRefundBottomInset(); }
        })
    }.width('100%').height('100%').id('prepaid-form-' + this.action).titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: this.title() },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { if (!this.working) { this.showForm = false; } }
              }
            }]
          },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.formScroller])
  }
  @Builder
  private imageDrafts() {
    Column({space:8}) {
      Row() { Text($r('app.string.detail_11')).fontSize('14fp').layoutWeight(1); Text(this.images.length.toString()+' / 9').fontSize('12fp').fontColor($r('app.color.xq_font_tertiary')) }.width('100%')
      Flex({wrap:FlexWrap.Wrap}) {
        ForEach(this.images,(image:LedgerAttachmentDraft)=>{
          Image((this.workspace?.backup.resources.root || '')+'/'+image.relativePath).width(68).height(68).objectFit(ImageFit.Cover).borderRadius(10).margin({right:8,bottom:8}).draggable(false)
            .accessibilityText($r('app.string.prepaid_69')).enabled(!this.working).onClick(()=>{this.images=this.images.filter((item:LedgerAttachmentDraft)=>item.sha256!==image.sha256);this.workspace?.discardUnpersistedImage(image).catch(()=>{});})
        },(image:LedgerAttachmentDraft)=>image.sha256)
        if (this.images.length<9) { Button('+').width(68).height(68).fontSize('28fp').borderRadius(10).backgroundColor($r('app.color.xq_app_surface_page')).enabled(!this.working).accessibilityText($r('app.string.prepaid_70')).onClick(()=>{this.chooseImages();}) }
      }.width('100%')
      if (this.images.length>0) { Text($r('app.string.prepaid_71')).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary')).width('100%') }
    }.width('100%')
  }
  @Builder
  private projectCard(project:PrepaidProject) {
    Column({space:12}) {
      Row({space:12}) {
        Text(project.name).fontSize('16fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).layoutWeight(1).maxLines(1).textOverflow({overflow:TextOverflow.Ellipsis})
        Text(prepaidStatus(project)).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
      }.width('100%')
      Text(I18nText.get($r('app.string.prepaid_58'))+this.money(project.remainingMinor,project.currencyId)+' '+project.currencyId).fontSize('24fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary')).width('100%')
      Text(I18nText.get($r('app.string.prepaid_72'))+this.money(project.fundedMinor,project.currencyId)+I18nText.get($r('app.string.prepaid_73'))+this.money(project.consumedMinor,project.currencyId)+I18nText.get($r('app.string.prepaid_74'))+this.money(project.refundedMinor,project.currencyId)).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
      if (project.merchant) { Text(project.merchant).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%') }
      if (this.due(project)) { Text(this.due(project)).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%') }
      else if (project.expiryDate) { Text(I18nText.get($r('app.string.prepaid_75'))+project.expiryDate).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary')).width('100%') }
    }.padding(18).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card')).id('prepaid-project-' + project.id).onClick(()=>{this.openProject(project);})
  }
  private detailMenu(): HdsNavigationMenuItemOptions[] {
    if (this.detail === undefined) { return []; }
    const enabled = !this.working && !this.loading;
    return [
      { content: { icon: $r('app.media.lucide_pencil1'), label: $r('app.string.swipe_3'),
        componentId: 'prepaid-edit', isEnabled: enabled, action: () => { this.openForm('edit'); } } },
      { content: { icon: $r('app.media.lucide_refresh_cw1'), label: $r('app.string.cloud_67'),
        componentId: 'prepaid-refresh', isEnabled: enabled, action: () => { this.reload(); } } }
    ];
  }

  @Builder
  private balanceMetric(label: Resource, amount: string) {
    Column({ space: 4 }) {
      Text(label).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
      Text(amount).fontSize('16fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
        .wordBreak(WordBreak.BREAK_ALL).width('100%')
    }.layoutWeight(1)
  }

  @Builder
  private projectAction(label: Resource, action: string, hasBalance: boolean) {
    Button(label, { type: ButtonType.Capsule })
      .layoutWeight(1).constraintSize({ minHeight: 44 }).padding({ left: 8, right: 8, top: 8, bottom: 8 })
      .fontSize('14fp').fontWeight(FontWeight.Medium).labelStyle({ maxLines: 2, overflow: TextOverflow.Ellipsis })
      .fontColor(action === 'consume' ? $r('app.color.xq_font_on_primary') : $r('app.color.xq_font_primary'))
      .backgroundColor(action === 'consume' ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_page'))
      .enabled(!this.working && !this.loading && (action === 'fund' || hasBalance))
      .onClick(() => { this.openForm(action); })
  }

  @Builder
  private projectSummary(project: PrepaidProject) {
    Column({ space: 14 }) {
      Column({ space: 4 }) {
        Row({ space: 12 }) {
          Text(I18nText.get($r('app.string.prepaid_58')).trim()).fontSize('14fp')
            .fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
          Text(prepaidStatus(project)).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
        }.width('100%')
        Text() {
          Span(this.money(project.remainingMinor, project.currencyId)).fontSize('32fp')
            .fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
          Span(' ' + project.currencyId).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
        }.width('100%')
      }.width('100%')
      Row({ space: 8 }) {
        this.balanceMetric($r('app.string.prepaid_5'), this.money(project.fundedMinor, project.currencyId))
        this.balanceMetric($r('app.string.swipe_1'), this.money(project.consumedMinor, project.currencyId))
        this.balanceMetric($r('app.string.recovery_4'), this.money(project.refundedMinor, project.currencyId))
      }.width('100%').alignItems(VerticalAlign.Top)
      Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
      Column({ space: 6 }) {
        Text(I18nText.get($r('app.string.prepaid_76')) + this.money(project.remainingBookMinor) +
          I18nText.get(project.includeInNetAssets ? $r('app.string.prepaid_77') : $r('app.string.prepaid_78')))
          .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
        if (project.merchant) {
          Text(project.merchant).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
        }
        if (this.due(project)) {
          Text(this.due(project)).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
        } else if (project.expiryDate) {
          Text(I18nText.get($r('app.string.prepaid_75')) + project.expiryDate)
            .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
        }
        if (project.note) {
          Text(project.note).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).width('100%')
        }
      }.width('100%')
      Row({ space: 8 }) {
        this.projectAction($r('app.string.swipe_2'), 'fund', true)
        this.projectAction($r('app.string.swipe_1'), 'consume', BigInt(project.remainingMinor) > BigInt(0))
        this.projectAction($r('app.string.recovery_4'), 'refund', BigInt(project.remainingMinor) > BigInt(0))
      }.width('100%')
    }.width('100%').padding(16).borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
  }

  private eventAccountText(event: PrepaidEvent, currency: string): string {
    if (event.accountName && event.accountCurrencyId === currency && event.cashMinor === event.amountMinor) {
      return event.accountName;
    }
    const action = I18nText.get(event.kind === 'fund' ? $r('app.string.prepaid_81') : $r('app.string.prepaid_82'));
    const amount = action + this.money(event.cashMinor, event.accountCurrencyId) + ' ' + event.accountCurrencyId;
    return event.accountName ? event.accountName + ' · ' + amount : amount;
  }

  @Builder
  private eventCard(event: PrepaidEvent, currency: string) {
    Column({ space: 8 }) {
      Row({ space: 12 }) {
        Text(this.label(event.kind)).fontSize('15fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
        Text() {
          Span(this.money(event.amountMinor, currency)).fontSize('18fp').fontFamily('XiaoQiaoDINMedium')
          Span(' ' + currency).fontSize('12fp')
        }.fontColor(this.transactionColor(event.kind === 'refund' ? 'income' : event.kind === 'consume' ?
          'expense' : 'transfer')).constraintSize({ maxWidth: '62%' }).textAlign(TextAlign.End)
      }.width('100%')
      Column({ space: 4 }) {
        Text(event.localDate + I18nText.get($r('app.string.prepaid_80')) + this.money(event.bookMinor))
          .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
        if (event.accountId) {
          Text(this.eventAccountText(event, currency)).fontSize('12fp')
            .fontColor($r('app.color.xq_font_secondary')).width('100%')
        }
        if (event.kind === 'refund' && event.cashBookMinor !== event.bookMinor) {
          Text(I18nText.get($r('app.string.prepaid_83')) +
            this.money((BigInt(event.cashBookMinor) - BigInt(event.bookMinor)).toString()) + ' ' +
            this.bookCode() + I18nText.get($r('app.string.prepaid_84')))
            .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
        }
        if (event.entryContext?.categoryName) {
          Text(I18nText.get($r('app.string.prepaid_85')) + event.entryContext.categoryName)
            .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
        }
        if (event.entryContext?.addressText) {
          Text(event.entryContext.addressText).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
        }
        if ((event.entryContext?.tagNames.length || 0) > 0) {
          Text((event.entryContext?.tagNames || []).join(' · ')).fontSize('12fp')
            .fontColor($r('app.color.xq_font_secondary')).width('100%')
        }
        if (event.note) {
          Text(event.note).fontSize('13fp').fontColor($r('app.color.xq_font_primary')).width('100%')
        }
      }.width('100%')
      if (event.attachments.length > 0) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(event.attachments, (image: LedgerAttachmentDraft) => {
            Image((this.workspace?.backup.resources.root || '') + '/' + image.relativePath)
              .width(68).height(68).objectFit(ImageFit.Cover).borderRadius(10)
              .margin({ right: 8, bottom: 8 }).draggable(false)
          }, (image: LedgerAttachmentDraft) => image.sha256)
        }.width('100%')
      }
      if (this.isLatestEvent(event.id)) {
        Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
        Row() {
          Button($r('app.string.prepaid_86'), { type: ButtonType.Normal })
            .constraintSize({ minHeight: 44 }).fontSize('13fp').fontColor($r('app.color.xq_warning'))
            .backgroundColor(Color.Transparent).enabled(!this.working && !this.loading)
            .id('prepaid-undo-latest').onClick(() => { if (this.isLatestEvent(event.id)) { this.undo(); } })
        }.width('100%').justifyContent(FlexAlign.End)
      }
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
  }

  @Builder
  private detailBody() {
    if (this.detail !== undefined) {
      this.projectSummary(this.detail.project)
      if (this.detail.events.length === 0) {
        Button($r('app.string.prepaid_44'), { type: ButtonType.Capsule })
          .constraintSize({ minHeight: 44 }).fontSize('14fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_warning')).backgroundColor($r('app.color.xq_app_surface_card'))
          .enabled(!this.working && !this.loading).onClick(() => { this.deleteEmptyProject(); }).id('prepaid-delete-empty')
      } else {
        Column({ space: 12 }) {
          Text($r('app.string.prepaid_79')).fontSize('18fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_primary')).width('100%').padding({ left: 8, right: 8 })
          ForEach(this.timeline(), (event: PrepaidEvent) => {
            this.eventCard(event, this.detail?.project.currencyId || 'CNY')
          }, (event: PrepaidEvent) => JSON.stringify([event.id, event.kind, event.amountMinor, event.bookMinor,
            event.cashMinor, event.cashBookMinor, event.remainingMinor, event.remainingBookMinor, event.localDate,
            event.accountId, event.accountName, event.accountCurrencyId, event.transactionId, event.note,
            event.entryContext || null,
            event.attachments.map((image: LedgerAttachmentDraft): string[] => [image.relativePath, image.sha256,
              String(image.bytes), image.mimeType, image.originalName || '']), this.transactionColorSelection]))
        }.width('100%')
      }
    }
  }

  build() {
    HdsNavigation() {
      Stack() {
        if (this.detail === undefined) {
          Scroll(this.scroller) {
            Column({space:16}) {
          Row() {
            Text($r('app.string.prepaid_87')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
              .width('100%').id('prepaid-list-caption')
          }.width('100%').padding({ left: 8, right: 8 })
          if (this.listAction.length === 0) {
            Row({space:8}) {
              Button($r('app.string.prepaid_88')).layoutWeight(1).fontSize('13fp').fontColor(this.filter==='open' ? Color.White : $r('app.color.xq_font_secondary')).backgroundColor(this.filter==='open' ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_card')).onClick(()=>{this.selectFilter('open');})
              Button($r('app.string.prepaid_89')).layoutWeight(1).fontSize('13fp').fontColor(this.filter==='closed' ? Color.White : $r('app.color.xq_font_secondary')).backgroundColor(this.filter==='closed' ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_card')).onClick(()=>{this.selectFilter('closed');})
              Button($r('app.string.bill_25')).layoutWeight(1).fontSize('13fp').fontColor(this.filter==='all' ? Color.White : $r('app.color.xq_font_secondary')).backgroundColor(this.filter==='all' ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_card')).onClick(()=>{this.selectFilter('all');})
            }.width('100%')
          }
          Column({ space: 16 }) {
            ForEach(this.visible(),(project:PrepaidProject)=>{this.projectCard(project)},(project:PrepaidProject)=>project.id+':'+project.revision.toString())
            if (!this.loading && !this.error && this.visible().length === 0) {
              Column({ space: 8 }) {
                MascotIllustration({ artwork: this.filter === 'closed' ? $r('app.media.mascot_prepaid_closed_empty') :
                  $r('app.media.mascot_prepaid_open_empty'), displayWidth: 128 })
                Text(this.filter === 'closed' ? $r('app.string.prepaid_closed_empty') :
                  this.filter === 'open' ? $r('app.string.prepaid_open_empty') : $r('app.string.prepaid_all_empty'))
                  .fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%').textAlign(TextAlign.Center)
              }.width('100%').padding({ top: 20, bottom: 24, left: 8, right: 8 })
            }
          }.width('100%')
            .opacity(this.switchReveal)
            .translate({ x: (1 - this.switchReveal) * 28 * this.switchDirection })
          if (this.listAction.length === 0) {
            Button($r('app.string.prepaid_1')).width('100%').height(44).fontSize('14fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand')).enabled(!this.working&&!this.loading).onClick(()=>{this.onCreate();})
          }
            }.width('100%').padding({left:16,right:16,top:12,bottom:32})
          }.id('prepaid-list')
            .width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
            .backgroundColor($r('app.color.xq_app_surface_page'))
            .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '-25%' }), TransitionEffect.translate({ x: '-25%' }))
              .animation({ duration: 250, curve: Curve.EaseInOut }))
        }
        if (this.detail !== undefined) {
          Scroll(this.scroller) {
            Column({space:16}) {
              if (this.detail !== undefined) { this.detailBody() }
            }.width('100%').padding({left:16,right:16,top:12,bottom:32})
          }.id('prepaid-detail')
            .width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
            .backgroundColor($r('app.color.xq_app_surface_page'))
            .transition(this.drillTransition ?
              TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                .animation({ duration: 250, curve: Curve.EaseInOut }) : TransitionEffect.IDENTITY)
        }
        if (this.loading || this.message.length > 0 || this.error.length > 0) {
          Column({space:16}) {
          if (this.loading) { Text($r('app.string.adjhist_7')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 }) }
          if (this.message) { Text(this.message).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 }) }
          if (this.error) { Text(this.error).fontSize('13fp').fontColor($r('app.color.xq_warning')).width('100%').padding({ left: 8, right: 8 }) }
          if (this.detail === undefined) {
            Button($r('app.string.cloud_67')).fontSize('13fp').fontColor($r('app.color.xq_font_emphasize')).backgroundColor(Color.Transparent).enabled(!this.working&&!this.loading).onClick(()=>{this.reload();})
          }
          }.width('100%').padding({left:16,right:16,top:12,bottom:32})
        }
      }.width('100%').height('100%')
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({
        avoidLayoutSafeArea: true,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: this.detail === undefined ? this.listTitle() : this.detail.project.name },
          divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'prepaid-close', action: () => { this.closePage(); } },
          menu: { maxCount: 2, value: this.detailMenu() }
        },
        style: {
          originalStyle: { contentStyle: {
            titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') },
            menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') }
          } },
          scrollEffectStyle: { contentStyle: {
            titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') },
            menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') }
          } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .systemBarStyle({statusBarContentColor:this.statusBarColor()},{statusBarContentColor:this.statusBarColor()})
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM],[LayoutSafeAreaEdge.TOP]).expandSafeArea([SafeAreaType.SYSTEM],[SafeAreaEdge.TOP,SafeAreaEdge.BOTTOM])
      .bindSheet($$this.showForm,this.form(),this.sheetOptions())
  }
}
