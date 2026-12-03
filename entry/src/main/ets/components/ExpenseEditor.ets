import { deviceInfo } from '@kit.BasicServicesKit';
import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { DEFAULT_TRANSACTION_COLORS, TransactionColors, TransactionColorKind } from '../presentation/ledger/TransactionColors';
import { CurrencyFlagBadge } from './CurrencyFlagBadge';
import { CurrencySwitchAmounts, prepareCurrencySwitch } from '../presentation/ledger/CurrencySwitchDraft';
import { enabledCurrencies } from '../core/money/CurrencySettings';
import { CategoryIconBadge } from './CategoryIconBadge';
import { AttachmentAddButton } from './AttachmentAddButton';
import { AccountAvatar } from './AccountAvatar';
import { PrepaidEventCommand } from '../domain/model/Prepaid';
import { CurrencyDefinition, currencyUnit, currencyDefinition, crossRate } from '../core/money/Currencies';
import { ExchangeRate } from '../core/money/ExchangeRate';
import { FxConversion } from '../core/money/FxConversion';
import { OfficialExchangeRates } from '../data/exchange/OfficialExchangeRates';
import { LedgerLocation, locationFromDegrees } from '../domain/model/LedgerLocation';
import { HdsNavigation, HdsNavigationTitleMode, DividerShowType, hdsMaterial, ScrollEffectType, IconStyleMode, TextStyleMode, TitleBarContentOptions, HdsNavigationMenuItemOptions, BottomBuilderShowType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { sceneMap } from '@kit.MapKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { ApiInfo } from '../utils/ApiInfo';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { picker } from '@kit.CoreFileKit';
import { FrameCallback, KeyboardAvoidMode, ChipGroup, ChipSize, curves, window } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import { CurrencyUnit } from '../core/money/CurrencyUnit';
import { TransferCommand, TransferPurpose, TRANSFER_PURPOSES, transferPurposeLabel, canOmitTransferAccount, validTransferAccounts } from '../domain/model/TransferRecord';
import { IncomeCommand } from '../domain/model/IncomeRecord';
import { ExpenseCommand, VOUCHER_TYPES, voucherTypeResource } from '../domain/model/ExpenseRecord';
import { AccountProfile } from '../domain/model/AccountProfile';
import { accountIcon } from '../presentation/ledger/AccountIcons';
import { EntryDetail } from '../domain/model/EntryDetail';
import { ExpenseLineInput, ExpenseLineView, MAX_EXPENSE_LINES } from '../domain/model/ExpenseLine';
import { ExpenseShareMemberInput, ExpenseShareMemberView, ExpenseShareSettlementView, MAX_SHARE_MEMBERS, expenseShareError } from '../domain/model/ExpenseShare';
import { Money } from '../core/money/Money';
import { ExpenseCategory, LedgerAccount, SpendingNatureChoice, TagChoice } from '../domain/model/LedgerSnapshot';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { ExpenseAmountInput } from '../presentation/ledger/ExpenseAmountInput';
import { AmountInputSymbol } from './AmountInputSymbol';
import { AmountKeyboard } from './AmountKeyboard';
import { categoryIcon } from '../presentation/ledger/CategoryIcons';
import { spendingNatureBackground, spendingNatureText } from '../presentation/ledger/SpendingNatureStyles';
import { LedgerAttachment, LedgerAttachmentDraft, attachmentSizeLabel } from '../domain/model/LedgerAttachment';
import { Diag } from '../data/Diag';
import { I18nText } from '../utils/I18nText';
import { SeedNames } from '../utils/SeedNames';
import { FormFieldContainer, FieldChevron, SearchField } from './FormFieldContainer';

const EXPENSE_OPTION_MANAGE_ID = 'expense-option-manage';
const EXPENSE_RESUME_AMOUNT_ID = 'expense-resume-amount';
const EXPENSE_RESUME_SURFACE_IMMERSIVE_ID = 'expense-resume-surface-immersive';
const EXPENSE_RESUME_SURFACE_BLUR_ID = 'expense-resume-surface-blur';
const EXPENSE_KIND_SELECTOR_ID = 'expense-kind-selector';

class AmountFocusFrame extends FrameCallback {
  private readonly action: () => void;
  constructor(action: () => void) { super(); this.action = action; }
  onFrame(_time: number): void { this.action(); }
  onIdle(_time: number): void {}
}

interface ExpenseImageAttachment extends LedgerAttachmentDraft {
  filePath: string;
  persisted: boolean;
}

interface CurrencyRateHint {
  code: string;
  rate: string;
}

enum ExpenseErrorField { Amount, Discount, Fee, Coupon, Category, Accounts, Attachments, Save, ExpectedReimbursement }

@Component
export struct ExpenseEditor {
  @StorageProp('transactionColorSelection') private transactionColorSelection: string = DEFAULT_TRANSACTION_COLORS;
  private transactionColor(kind: TransactionColorKind): Resource { return TransactionColors.color(kind,this.transactionColorSelection); }
  @Prop chipMaterial: SystemUiMaterial | undefined = undefined;
  // The material is an immutable native instance supplied when the editor opens.
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  workspace: LedgerWorkspace | undefined = undefined;
  @State @Watch('previewCurrencyChanged') private currencyCode: string = 'CNY';
  private amountCurrency(): CurrencyUnit { return currencyUnit(this.currencyCode); }
  @State private bookRate: string = '';
  @State private settlementRate: string = '';
  @State private actualSettlement: string = '';
  @State private quoteDate: string = '';
  @State private quoteSource: string = 'manual';
  @State private quoteBusy: boolean = false;
  private quoteVersion: number = 0;
  @State private previewRate: string = '';
  @State private previewRateLoading: boolean = false;
  @State private previewRateUnavailable: boolean = false;
  private previewRateRequest: number = 0;

  bookId: string = '';
  bookCurrencyId: string = 'CNY';
  editingEntry: EntryDetail | undefined = undefined;
  @Prop @Watch('categoryChoicesChanged') categories: ExpenseCategory[] = [];
  @Prop @Watch('categoryChoicesChanged') incomeCategories: ExpenseCategory[] = [];
  @Prop @Watch('natureChoicesChanged') spendingNatures: SpendingNatureChoice[] = [];
  @Prop @Watch('tagChoicesChanged') tags: TagChoice[] = [];
  @State private isIncome: boolean = false;
  @State private isTransfer: boolean = false;
  @Prop @Watch('accountChoicesChanged') accounts: LedgerAccount[] = [];
  @Prop accountProfiles: AccountProfile[] = [];
  @Prop @Watch('managementChanged') managementVisible: boolean = false;
  @Prop @Watch('managementOptionCreated') managementCreatedOption: string = '';
  onManage: (kind: string) => void = () => {};
  onClose: () => void = () => {};
  onSavingChange: (saving: boolean) => void = () => {};
  onSaved: (date: string) => void = () => {};
  @State private expression: string = '0';
  @State private discount: string = '0';
  @State private transferPurpose: string = 'transfer';
  @State private transferFee: string = '0';
  @State private transferCoupon: string = '0';
  @State private transferTarget: number = 0;
  @State private feeBudget: boolean = true;
  @State private editingDiscount: boolean = false;
  @State private amountFocusHighlight: boolean = false;
  private amountFocusTimer: number = -1;
  @State private note: string = '';
  @State private merchantName: string = '';
  @State private addressText: string = '';
  initialPrepaid: boolean = false;
  @State private prepaid: boolean = false;
  @State private prepaidName: string = '';
  private readonly prepaidEventId: string = util.generateRandomUUID();
  @State private reimbursementPending: boolean = false;
  /** 预计报销金额（原币十进制文本）；留空表示不设置，跟踪口径见 recovery 面板。 */
  @State private expectedReimbursementText: string = '';
  @State private voucherType: string = 'unspecified';
  @State private voucherNumber: string = '';
  @State private location: LedgerLocation | undefined = undefined;
  @State private mapBusy: boolean = false;
  private mapRequestVersion: number = 0;
  @State private attachments: ExpenseImageAttachment[] = [];
  @State private attachmentBusy: boolean = false;
  @State private selectedId: string = '';
  @State private selectedNatureId: string = '';
  @State private selectedTagIds: string[] = [];
  @State private accountId: string = '';
  @State private toAccountId: string = '';
  @State private omitTransferFrom: boolean = false;
  @State private omitTransferTo: boolean = false;
  @State @Watch('previewCurrencyChanged') private occurredAtMs: number = Date.now();
  @State private occurredAtLabel: string = '';
  @State private includeBudget: boolean = true;
  @State private includeAssets: boolean = true;
  @State private focusedBudgetRule: boolean = false;
  @State private focusedAssetsRule: boolean = false;
  @State private saving: boolean = false;
  @State private saved: boolean = false;
  @State private conflicted: boolean = false;
  private dateEdited: boolean = false;
  @State private errorText: string = '';
  @State private errorField: ExpenseErrorField = ExpenseErrorField.Amount;
  @State private showOptions: boolean = false;
  @State private showTagPicker: boolean = false;
  @State private showCurrencyPicker: boolean = false;
  @State private currencySearch: string = '';
  @State private currencyError: string = '';
  @State private currencyRateHints: CurrencyRateHint[] = [];
  private currencyRateRequest: number = 0;
  private openingCurrencyPicker: boolean = false;
  private currencySheetMaterial: SystemUiMaterial | undefined = undefined;
  @State private currencyBottomInset: number = 0;
  private preparingCurrencyMaterial: Promise<void> | undefined = undefined;
  @State private tagSearch: string = '';
  private managementOpening: boolean = false;
  private pendingCreatedOptions: string[] = [];
  private managementAccountTarget: number = 1;
  @State private activeHelp: string = '';
  @State private optionKind: number = 0;
  @State private parentId: string = '';
  @State private compactCategories: boolean = false;
  @State private categoryCollapse: number = 0;
  @State private categoryPage: number = 0;
  private categoryDragY: number = 0;
  private categoryMotionVersion: number = 0;
  @State private keyboardVisible: boolean = true;
  @State private noteEditing: boolean = false;
  @State private focusedFormField: string = '';
  @State private selectedKinds: number[] = [0];
  private readonly scroller: Scroller = new Scroller();
  private readonly currencyPickerScroller: Scroller = new Scroller();
  private readonly tagPickerScroller: Scroller = new Scroller();
  private readonly optionSheetScroller: Scroller = new Scroller();
  private readonly accountOptionScroller: Scroller = new Scroller();
  private readonly splitScroller: Scroller = new Scroller();
  private splitRowEditing: number = -1;
  @State private showSplit: boolean = false;
  @State private splitActive: boolean = false;
  @State private splitCategoryIds: string[] = [];
  @State private splitAmountTexts: string[] = [];
  @State private splitNoteTexts: string[] = [];
  @State private splitError: string = '';
  @State private showShare: boolean = false;
  @State private shareActive: boolean = false;
  @State private shareEvenMode: boolean = true;
  @State private shareNames: string[] = [];
  @State private shareAmountTexts: string[] = [];
  @State private shareError: string = '';
  private readonly shareScroller: Scroller = new Scroller();
  private readonly amountController: TextInputController = new TextInputController();
  private readonly reimbursementController: TextInputController = new TextInputController();
  private splitInputControllers: TextInputController[] = [];
  private shareInputControllers: TextInputController[] = [];
  private previousAvoidMode: KeyboardAvoidMode = KeyboardAvoidMode.OFFSET;
  private active: boolean = false;
  private saveId: string = util.generateRandomUUID();

  aboutToAppear(): void {
    if (this.editingEntry === undefined) { this.currencyCode = this.bookCurrencyId; }
    const entry = this.editingEntry;
    this.prepaid = entry === undefined && this.initialPrepaid;
    this.isIncome = entry?.kind === 'income';
    this.isTransfer = entry?.kind === 'transfer';
    this.selectedKinds = [this.isTransfer ? 2 : this.isIncome ? 1 : 0];
    this.selectedId = this.activeCategories().length > 0 ? this.activeCategories()[0].id : '';
    if (entry !== undefined) {
      this.currencyCode = entry.currencyId;
      this.bookRate = entry.bookFx?.rate || '';
      this.settlementRate = entry.accountFx?.rate || '';
      this.quoteDate = entry.bookFx?.date || entry.accountFx?.date || '';
      this.quoteSource = entry.bookFx?.source || entry.accountFx?.source || 'manual';
      if (entry.accountCurrencyId !== undefined && entry.accountCurrencyId !== entry.currencyId && entry.accountMinor !== undefined) {
        this.actualSettlement = Money.fromMinorText(entry.accountMinor, currencyUnit(entry.accountCurrencyId)).toDecimalString();
      }
      this.transferPurpose = entry.transferPurpose || 'transfer';
      this.transferFee = Money.fromMinorText(entry.transferFeeMinor || '0', this.amountCurrency()).toDecimalString();
      this.transferCoupon = Money.fromMinorText(entry.transferCouponMinor || '0', this.amountCurrency()).toDecimalString();
      this.feeBudget = entry.feeInBudget !== false;
      this.saveId = entry.id;
      this.expression = Money.fromMinorText(entry.grossMinor, this.amountCurrency()).toDecimalString();
      this.discount = Money.fromMinorText(entry.discountMinor, this.amountCurrency()).toDecimalString();
      this.selectedId = entry.categoryId; this.accountId = entry.accountId; this.toAccountId = entry.toAccountId || '';
      this.omitTransferFrom = entry.kind === 'transfer' && !this.accountId;
      this.omitTransferTo = entry.kind === 'transfer' && !this.toAccountId;
      this.selectedNatureId = entry.spendingNatureId || '';
      this.selectedTagIds = (entry.tags || []).map((tag: TagChoice) => tag.id);
      this.reimbursementPending = entry.reimbursementPending === true;
      if (entry.kind === 'expense') {
        if (entry.expectedReimbursementMinor !== undefined) {
          this.expectedReimbursementText = Money.fromMinorText(entry.expectedReimbursementMinor, this.amountCurrency()).toDecimalString();
        }
        const savedVoucherType = entry.voucherType;
        this.voucherType = savedVoucherType !== undefined && VOUCHER_TYPES.some((item) => item.key === savedVoucherType) ? savedVoucherType : 'unspecified';
        this.voucherNumber = entry.voucherNumber || '';
        const savedLines = (entry.expenseLines || []).filter((line: ExpenseLineView) => line.id.length > 0);
        if (savedLines.length > 0) {
          this.splitActive = true;
          this.splitCategoryIds = savedLines.map((line: ExpenseLineView) => line.categoryId);
          this.splitAmountTexts = savedLines.map((line: ExpenseLineView) =>
            Money.fromMinorText(line.amountMinor, this.amountCurrency()).toDecimalString());
          this.splitNoteTexts = savedLines.map((line: ExpenseLineView) => line.note);
        }
        const savedShareMembers = (entry.shareMembers || []).slice()
          .sort((a: ExpenseShareMemberView, b: ExpenseShareMemberView) => a.sortOrder - b.sortOrder);
        if (savedShareMembers.length > 0) {
          this.shareActive = true;
          const selfMember = savedShareMembers.find((member: ExpenseShareMemberView) => member.isSelf);
          const orderedMembers: ExpenseShareMemberView[] = selfMember !== undefined ?
            [selfMember].concat(savedShareMembers.filter((member: ExpenseShareMemberView) => !member.isSelf)) :
            savedShareMembers;
          this.shareNames = orderedMembers.map((member: ExpenseShareMemberView) => member.name);
          this.shareAmountTexts = orderedMembers.map((member: ExpenseShareMemberView) =>
            Money.fromMinorText(member.shareMinor, this.amountCurrency()).toDecimalString());
          this.shareEvenMode = false;
        }
      }
      this.includeAssets = entry.includeInAssets; this.includeBudget = entry.includeInBudget;
      this.occurredAtMs = entry.occurredAtMs; this.note = entry.note;
      this.merchantName = entry.merchantName || ''; this.addressText = entry.addressText || '';
      this.location = entry.location;
      this.attachments = (entry.attachments || []).map((attachment: LedgerAttachment): ExpenseImageAttachment => ({
        relativePath: attachment.relativePath, sha256: attachment.sha256, bytes: attachment.bytes,
        mimeType: attachment.mimeType, filePath: attachment.filePath, persisted: true }));
    }
    this.occurredAtLabel = this.dateLabel();
    this.active = true;
    this.refreshPreviewRate();
    this.previousAvoidMode = this.getUIContext().getKeyboardAvoidMode();
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    this.focusAmountAfterFrame();
  }

  aboutToDisappear(): void {
    this.active = false; this.quoteVersion++; this.previewRateRequest++; this.showCurrencyPicker = false;
    this.mapRequestVersion++; this.mapBusy = false;
    clearTimeout(this.amountFocusTimer);
    this.amountController.stopEditing();
    this.getUIContext().setKeyboardAvoidMode(this.previousAvoidMode);
    if (!this.saved) { this.discardPendingAttachments(); }
  }

  private focusAmount(): void {
    if (!this.active || this.saved || this.managementVisible || this.managementOpening || this.showCurrencyPicker || this.openingCurrencyPicker) { return; }
    this.editingDiscount = false; this.transferTarget = 0;
    try { this.getUIContext().getFocusController().requestFocus('expense-amount'); }
    catch (error) { Diag.error('ExpenseEditor.focusAmount', error); }
  }

  private categoryChoicesChanged(): void {
    this.applyCreatedOptions();
    if (this.isTransfer) { return; }
    if (this.selectedId.length > 0 && !this.activeCategories().some((item: ExpenseCategory) => item.id === this.selectedId)) {
      this.selectedId = '';
      this.showError(ExpenseErrorField.Category, I18nText.get($r('app.string.editor_1')));
    }
    this.categoryPage = Math.min(this.categoryPage, Math.max(0, Math.ceil(this.roots().length / this.categoryPageSize()) - 1));
  }

  private accountChoicesChanged(): void {
    this.applyCreatedOptions();
    let removed = false;
    if (this.accountId.length > 0 && !this.accounts.some((item: LedgerAccount) => item.id === this.accountId)) {
      this.accountId = ''; this.omitTransferFrom = false; removed = true;
    }
    if (this.toAccountId.length > 0 && !this.accounts.some((item: LedgerAccount) => item.id === this.toAccountId)) {
      this.toAccountId = ''; this.omitTransferTo = false; removed = true;
    }
    if (removed) { this.showError(ExpenseErrorField.Accounts, I18nText.get($r('app.string.editor_2'))); }
  }

  private natureChoicesChanged(): void {
    this.applyCreatedOptions();
    if (this.selectedNatureId.length > 0 && !this.spendingNatures.some((item: SpendingNatureChoice) => item.id === this.selectedNatureId)) {
      this.selectedNatureId = '';
    }
  }

  private tagChoicesChanged(): void {
    this.applyCreatedOptions();
    this.selectedTagIds = this.selectedTagIds.filter((id: string) => this.tags.some((item: TagChoice) => item.id === id));
  }

  private managementChanged(): void {
    if (!this.managementVisible) { this.managementOpening = false; this.applyCreatedOptions(); }
  }

  private managementOptionCreated(): void {
    if (this.managementCreatedOption.length === 0) { return; }
    this.pendingCreatedOptions.push(this.managementCreatedOption);
    this.applyCreatedOptions();
  }

  private applyCreatedOptions(): void {
    if (this.managementVisible) { return; }
    this.pendingCreatedOptions = this.pendingCreatedOptions.filter((value: string) => {
      const separator = value.indexOf(':');
      const kind = value.substring(0, separator); const id = value.substring(separator + 1);
      if (kind === 'categories') {
        const income = this.incomeCategories.some((item: ExpenseCategory) => item.id === id);
        const item = (income ? this.incomeCategories : this.categories).find((item: ExpenseCategory) => item.id === id);
        if (item === undefined || this.isTransfer) { return true; }
        this.isIncome = income; this.selectedId = id;
        let rootId = item.id;
        const visited: Set<string> = new Set<string>();
        let parentId = item.parentId;
        while (parentId.length > 0 && !visited.has(parentId)) {
          visited.add(parentId); rootId = parentId;
          parentId = this.activeCategories().find((parent: ExpenseCategory) => parent.id === rootId)?.parentId || '';
        }
        const page = this.roots().findIndex((root: ExpenseCategory) => root.id === rootId);
        if (page >= 0) { this.categoryPage = Math.floor(page / this.categoryPageSize()); }
        this.clearFieldError(ExpenseErrorField.Category);
      } else if (kind === 'accounts') {
        if (!this.accounts.some((item: LedgerAccount) => item.id === id)) { return true; }
        this.selectLedgerAccount(id, this.managementAccountTarget === 2);
        this.clearFieldError(ExpenseErrorField.Accounts);
      } else if (kind === 'natures') {
        if (!this.spendingNatures.some((item: SpendingNatureChoice) => item.id === id)) { return true; }
        this.selectedNatureId = id;
      } else if (kind === 'tags') {
        if (!this.tags.some((item: TagChoice) => item.id === id)) { return true; }
        if (!this.selectedTagIds.includes(id)) { this.selectedTagIds = this.selectedTagIds.concat([id]); }
      }
      return false;
    });
  }

  private openManagement(kind: string): void {
    if (this.saving || this.saved || this.conflicted || this.mapBusy || this.attachmentBusy || this.managementOpening) { return; }
    this.managementOpening = true;
    this.pendingCreatedOptions = [];
    this.managementAccountTarget = this.optionKind === 2 ? 2 : 1;
    this.activeHelp = '';
    this.showOptions = false;
    this.showTagPicker = false;
    this.amountController.stopEditing();
    this.getUIContext().getFocusController().clearFocus();
    this.keyboardVisible = false;
    this.noteEditing = false;
    this.onManage(kind);
  }

  private showEditorToast(message: ResourceStr): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      Diag.error('ExpenseEditor.showEditorToast', error);
    }
  }

  @Builder
  private managementButton(label: string, kind: string, componentId: string) {
    Button(label, { type: ButtonType.Capsule }).height(28).fontSize('12fp').fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.xq_font_emphasize')).backgroundColor(Color.Transparent)
      .enabled(!this.saving && !this.saved && !this.conflicted && !this.mapBusy && !this.attachmentBusy)
      .id(componentId).onClick(() => { this.openManagement(kind); })
  }

  private focusAmountFromPaid(): void {
    if (!this.active || this.saved || this.saving) { return; }
    this.focusAmount();
    this.amountController.caretPosition(this.expression.length);
    clearTimeout(this.amountFocusTimer);
    this.amountFocusHighlight = true;
    this.amountFocusTimer = setTimeout(() => {
      if (!this.active) { return; }
      this.getUIContext().animateTo({ duration: 400, curve: Curve.EaseOut }, () => {
        this.amountFocusHighlight = false;
      });
    }, 700);
  }

  private focusAmountAfterFrame(): void {
    this.getUIContext().postFrameCallback(new AmountFocusFrame(() => { this.focusAmount(); }));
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

  private activeCategories(): ExpenseCategory[] { return this.isIncome ? this.incomeCategories : this.categories; }
  private effectiveDiscount(): string { return this.isIncome || this.isTransfer ? '0' : this.discount; }

  private selectKind(selected: number[]): void {
    if (selected.length !== 1 || this.saving || this.editingEntry !== undefined) { return; }
    if (selected[0] === this.selectedKinds[0]) { return; }
    this.prepaid = false;
    this.isIncome = selected[0] === 1; this.isTransfer = selected[0] === 2;
    this.selectedKinds = [selected[0]];
    this.editingDiscount = false; this.transferTarget = 0; this.errorText = ''; this.parentId = ''; this.showOptions = false;
    this.selectedId = this.activeCategories()[0]?.id || '';
    if (this.isIncome || this.isTransfer) { this.selectedNatureId = ''; }
    this.categoryPage = 0;
  }

  private selected(): ExpenseCategory | undefined {
    return this.activeCategories().find((item: ExpenseCategory) => item.id === this.selectedId);
  }

  private toggleTag(id: string): void {
    if (this.selectedTagIds.includes(id)) {
      this.selectedTagIds = this.selectedTagIds.filter((value: string) => value !== id);
    } else if (this.selectedTagIds.length < 20) {
      this.selectedTagIds = [...this.selectedTagIds, id];
    }
  }

  private attachmentDrafts(): LedgerAttachmentDraft[] {
    return this.attachments.map((attachment: ExpenseImageAttachment): LedgerAttachmentDraft => ({
      relativePath: attachment.relativePath, sha256: attachment.sha256,
      bytes: attachment.bytes, mimeType: attachment.mimeType }));
  }

  /** 备注卡片的图片附件：排除 PDF 凭证。与 PDF 共用每笔 9 个附件上限。 */
  private imageAttachments(): ExpenseImageAttachment[] {
    return this.attachments.filter((attachment: ExpenseImageAttachment): boolean =>
      attachment.mimeType !== 'application/pdf');
  }

  /** 凭证卡片的 PDF 凭证附件。 */
  private pdfAttachments(): ExpenseImageAttachment[] {
    return this.attachments.filter((attachment: ExpenseImageAttachment): boolean =>
      attachment.mimeType === 'application/pdf');
  }

  private async chooseMapLocation(): Promise<void> {
    if (!this.active || this.mapBusy || this.attachmentBusy || this.saving || this.saved || this.conflicted) { return; }
    if (!canIUse('SystemCapability.Map.Core')) {
      this.inform(I18nText.get($r('app.string.editor_3'))); return;
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (context === undefined) { this.inform(I18nText.get($r('app.string.editor_4'))); return; }
    this.amountController.stopEditing();
    this.keyboardVisible = false;
    this.mapBusy = true;
    const version = ++this.mapRequestVersion;
    const options: sceneMap.LocationChoosingOptions = {
      searchEnabled: true, showNearbyPoi: true, snapshotEnabled: false,
      cancelCallback: () => {
        if (version === this.mapRequestVersion) { this.mapBusy = false; }
      }
    };
    if (this.location !== undefined) {
      options.location = { latitude: this.location.latitudeE6 / 1000000, longitude: this.location.longitudeE6 / 1000000 };
    }
    try {
      const result = await sceneMap.chooseLocation(context, options);
      if (!this.active || version !== this.mapRequestVersion || !this.mapBusy) { return; }
      const address = result.address.trim();
      if (address.length === 0) { this.inform(I18nText.get($r('app.string.editor_5'))); return; }
      const location = locationFromDegrees(result.location.latitude, result.location.longitude);
      this.addressText = address;
      this.location = location;
      // A free map point can be named “标记点”; only a POI can supply a merchant name.
      if (this.merchantName.trim().length === 0 && (result.siteId || '').length > 0) {
        this.merchantName = (result.name || '').trim();
      }
    } catch (error) {
      if (!this.active || version !== this.mapRequestVersion || !this.mapBusy) { return; }
      const code = (error as BusinessError).code;
      const message = code === 1002600003 ? $r('app.string.editor_6') :
        code === 1002600004 ? $r('app.string.editor_7') :
        code === 1002600002 ? $r('app.string.editor_8') :
        code === 801 ? $r('app.string.editor_9') : $r('app.string.editor_10');
      this.inform(I18nText.get(message) + I18nText.get($r('app.string.editor_11')));
    } finally {
      if (version === this.mapRequestVersion) { this.mapBusy = false; }
    }
  }

  private changeAddress(value: string): void {
    if (value.trim() !== this.addressText.trim()) { this.location = undefined; }
    this.addressText = value;
  }

  private async chooseImages(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.attachmentBusy || this.saving || this.saved || this.conflicted ||
      this.attachments.length >= 9) { return; }
    this.amountController.stopEditing();
    this.attachmentBusy = true;
    this.clearFieldError(ExpenseErrorField.Attachments);
    try {
      const options = new photoAccessHelper.PhotoSelectOptions();
      options.maxSelectNumber = 9 - this.attachments.length;
      options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      options.isSearchSupported = true;
      const view = new photoAccessHelper.PhotoViewPicker();
      const selected = await view.select(options);
      if (!this.active) { return; }
      for (const source of selected.photoUris) {
        const draft = await workspace.saveImageAttachment(source, 'original');
        if (!this.active) {
          await workspace.discardUnpersistedImage(draft);
          return;
        }
        if (this.attachments.some((attachment: ExpenseImageAttachment) => attachment.sha256 === draft.sha256)) { continue; }
        this.attachments = [...this.attachments, { relativePath: draft.relativePath, sha256: draft.sha256, bytes: draft.bytes,
          mimeType: draft.mimeType, filePath: workspace.backup.resources.root + '/' + draft.relativePath,
          persisted: false }];
        if (this.attachments.length >= 9) { break; }
      }
    } catch (error) {
      if (!this.active) { return; }
      const message = (error as Error).message;
      const reason = message === 'PACKAGE_SIZE' ? $r('app.string.editor_12') :
        message === 'RESOURCE_FORMAT' ? $r('app.string.editor_13') :
        $r('app.string.editor_14');
      this.showError(ExpenseErrorField.Attachments, I18nText.get(reason) + I18nText.get($r('app.string.editor_15')));
    } finally { this.attachmentBusy = false; }
  }

  private async chooseDocuments(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.attachmentBusy || this.saving || this.saved || this.conflicted ||
      this.attachments.length >= 9) { return; }
    this.amountController.stopEditing();
    this.attachmentBusy = true;
    this.clearFieldError(ExpenseErrorField.Attachments);
    try {
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 9 - this.attachments.length;
      options.fileSuffixFilters = ['pdf'];
      const selected = await new picker.DocumentViewPicker().select(options);
      if (!this.active) { return; }
      for (const source of selected) {
        const draft = await workspace.savePdfAttachment(source);
        if (!this.active) {
          await workspace.discardUnpersistedAttachment(draft);
          return;
        }
        if (this.attachments.some((attachment: ExpenseImageAttachment) => attachment.sha256 === draft.sha256)) { continue; }
        this.attachments = [...this.attachments, { relativePath: draft.relativePath, sha256: draft.sha256, bytes: draft.bytes,
          mimeType: draft.mimeType, filePath: workspace.backup.resources.root + '/' + draft.relativePath,
          persisted: false }];
        if (this.attachments.length >= 9) { break; }
      }
    } catch (error) {
      if (!this.active) { return; }
      const message = (error as Error).message;
      const reason = message === 'PDF_SIZE' ? $r('app.string.editor_pdf_size') :
        message === 'PACKAGE_SIZE' ? $r('app.string.editor_12') :
        message === 'RESOURCE_FORMAT' ? $r('app.string.attachment_pdf_format') :
        $r('app.string.attachment_pdf_save_failed');
      this.showError(ExpenseErrorField.Attachments, I18nText.get(reason) + I18nText.get($r('app.string.attachment_pdf_partial')));
    } finally { this.attachmentBusy = false; }
  }

  private removeAttachment(sha256: string): void {
    if (this.saving || this.saved || this.conflicted) { return; }
    const removed = this.attachments.find((attachment: ExpenseImageAttachment) => attachment.sha256 === sha256);
    this.attachments = this.attachments.filter((attachment: ExpenseImageAttachment) => attachment.sha256 !== sha256);
    if (removed !== undefined && !removed.persisted && this.workspace !== undefined) {
      this.workspace.discardUnpersistedImage(removed).catch(() => {});
    }
    this.clearFieldError(ExpenseErrorField.Attachments);
  }

  private async discardPendingAttachments(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined) { return; }
    for (const attachment of this.attachments) {
      if (attachment.persisted) { continue; }
      try { await workspace.discardUnpersistedImage(attachment); } catch (_) { /* Best-effort orphan cleanup. */ }
    }
  }

  private roots(): ExpenseCategory[] { return this.activeCategories().filter((item: ExpenseCategory) => item.parentId.length === 0); }

  private categoryPageSize(): number { return this.compactCategories ? 4 : 8; }

  private updateCategoryCollapse(value: number): void {
    this.categoryMotionVersion++;
    const next = Math.max(0, Math.min(80, value));
    const compact = next >= 80;
    if (compact !== this.compactCategories) {
      this.categoryPage = compact ? this.categoryPage * 2 : Math.floor(this.categoryPage / 2);
      this.compactCategories = compact;
    }
    this.categoryCollapse = next;
  }

  private consumeCategoryScroll(delta: number): number {
    if (delta > 0) {
      const consumed = Math.min(delta, 80 - this.categoryCollapse);
      this.updateCategoryCollapse(this.categoryCollapse + consumed);
      return delta - consumed;
    }
    const formOffset = Math.max(0, this.scroller.currentOffset().yOffset);
    const available = Math.max(0, -delta - formOffset);
    const consumed = Math.min(available, this.categoryCollapse);
    this.updateCategoryCollapse(this.categoryCollapse - consumed);
    return delta + consumed;
  }

  private settleCategories(): void {
    if (this.categoryCollapse <= 0 || this.categoryCollapse >= 80) { return; }
    const target = this.categoryCollapse >= 40 ? 80 : 0;
    const version = ++this.categoryMotionVersion;
    this.getUIContext().animateTo({ curve: curves.springMotion(0.28, 0.90), onFinish: () => {
      if (this.active && this.categoryMotionVersion === version) { this.updateCategoryCollapse(target); }
    } }, () => {
      this.categoryCollapse = target;
    });
  }

  private children(): ExpenseCategory[] { return this.activeCategories().filter((item: ExpenseCategory) => item.parentId === this.parentId); }

  private choose(item: ExpenseCategory): void {
    if (this.showSplit && this.splitRowEditing >= 0) {
      this.splitCategoryIds[this.splitRowEditing] = item.id;
      this.splitError = '';
      this.splitRowEditing = -1;
      this.showOptions = false;
      return;
    }
    this.selectedId = item.id; // Parent is already selected; dismissing the sheet keeps it.
    if (this.splitActive && this.splitCategoryIds.length > 0) { this.splitCategoryIds[0] = item.id; }
    this.clearFieldError(ExpenseErrorField.Category);
    if (this.activeCategories().some((child: ExpenseCategory) => child.parentId === item.id)) {
      this.parentId = item.id;
      this.optionKind = 0;
      this.showOptions = true;
    } else { this.showOptions = false; }
  }

  private wallDate(): Date {
    const entry = this.editingEntry;
    if (entry !== undefined && !this.dateEdited) {
      return new Date(this.occurredAtMs + (entry.offsetMinutes + new Date(this.occurredAtMs).getTimezoneOffset()) * 60000);
    }
    return new Date(this.occurredAtMs);
  }

  private localDate(): string {
    const date = this.wallDate();
    return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
  }

  private dateLabel(): string {
    const date = this.wallDate();
    return this.localDate() + ' ' + String(date.getHours()).padStart(2, '0') + ':' + String(date.getMinutes()).padStart(2, '0');
  }

  private isRepayment(): boolean { return this.transferPurpose === 'credit_repayment' || this.transferPurpose === 'loan_repayment'; }

  private canSelectUntrackedSide(outgoing: boolean): boolean {
    return canOmitTransferAccount(this.transferPurpose, outgoing) &&
      !(outgoing ? this.omitTransferTo : this.omitTransferFrom);
  }

  private selectLedgerAccount(id: string, incoming: boolean): void {
    if (incoming) {
      this.toAccountId = id;
      this.omitTransferTo = this.isTransfer && !id;
    } else {
      this.accountId = id;
      this.omitTransferFrom = this.isTransfer && !id;
    }
    if (this.isTransfer && id && (!incoming || this.omitTransferFrom) && this.editingEntry === undefined) {
      const code = this.accounts.find((item: LedgerAccount) => item.id === id)?.currencyId;
      if (code !== undefined && code !== this.currencyCode) { this.currencyCode = code; this.bookRate = ''; }
    }
    this.settlementRate = '';
    this.actualSettlement = '';
    this.quoteVersion++;
  }

  private transferSideLabel(outgoing: boolean): string | Resource {
    const id = outgoing ? this.accountId : this.toAccountId;
    return this.accounts.find((item: LedgerAccount) => item.id === id)?.name ||
      ((outgoing ? this.omitTransferFrom : this.omitTransferTo) ?
        $r('app.string.transfer_untracked_account') : $r('app.string.editor_69'));
  }

  private transferOutgoing(expression: string = this.expression, fee: string = this.transferFee,
    coupon: string = this.transferCoupon, pending: boolean = false): Money {
    const normalize = (text: string): string => pending && /[+−]$/.test(text) ? text.slice(0, -1) : text;
    const principal = ExpenseAmountInput.evaluate(normalize(expression), this.amountCurrency());
    const feeMoney = ExpenseAmountInput.evaluateDiscount(normalize(fee), this.amountCurrency());
    const couponMoney = ExpenseAmountInput.evaluateDiscount(normalize(coupon), this.amountCurrency());
    if (couponMoney.minor > principal.minor || (!this.isRepayment() && couponMoney.minor > BigInt(0))) { throw new Error('INVALID_TRANSFER_COUPON'); }
    const outgoing = principal.add(feeMoney).subtract(couponMoney);
    outgoing.toSafeMinorNumber();
    return outgoing;
  }

  private transferOutgoingText(): string {
    try { return this.transferOutgoing().toDecimalString(); } catch (_) { return '—'; }
  }

  private editTransferExtra(target: number): void {
    const next = this.transferTarget === target ? 0 : target;
    this.focusAmount();
    this.transferTarget = next;
  }

  private paidText(): string {
    try {
      return ExpenseAmountInput.paidAmount(this.expression, this.effectiveDiscount(), this.amountCurrency()).toDecimalString();
    } catch (_) { return '—'; }
  }

  private amountSummaryText(): string {
    const label = I18nText.get(this.isTransfer ? $r('app.string.editor_104') :
      this.isIncome ? $r('app.string.editor_105') : $r('app.string.editor_106'));
    const amount = this.isTransfer ? this.transferOutgoingText() : this.paidText();
    return `${label}${amount} ${this.currencyCode}`;
  }

  private canSaveAmounts(expression: string, discount: string): boolean {
    try {
      if (this.isTransfer) { this.transferOutgoing(expression); }
      return ExpenseAmountInput.evaluate(expression, this.amountCurrency()).minor > BigInt(0) &&
        ExpenseAmountInput.paidAmount(expression, this.isIncome || this.isTransfer ? '0' : discount, this.amountCurrency()).minor > BigInt(0);
    } catch (_) { return false; }
  }

  private inform(message: string): void {
    try {
      this.getUIContext().getPromptAction().showDialog({ title: $r('app.string.editor_16'), message: message,
        buttons: [{ text: $r('app.string.amounttext_2'), color: $r('app.color.xq_font_emphasize') }] });
    } catch (error) { Diag.error('ExpenseEditor.inform', error); }
  }

  private showError(field: ExpenseErrorField, message: string): void {
    this.errorField = field;
    this.errorText = message;
    if (field === ExpenseErrorField.Accounts) { this.scroller.scrollTo({ xOffset: 0, yOffset: 0 }); }
  }

  private clearFieldError(field: ExpenseErrorField): void {
    if (this.errorField === field) { this.errorText = ''; }
  }

  private press(key: string): void {
    if (this.saving || this.saved || this.conflicted) { return; }
    if (key === '保存') { this.save(); return; }
    this.errorText = '';
    if (this.isTransfer) {
      const current = this.transferTarget === 1 ? this.transferFee : this.transferTarget === 2 ? this.transferCoupon : this.expression;
      try {
        const next = key === '清空' ? '0' : this.transferTarget === 0 ? ExpenseAmountInput.append(current, key, this.amountCurrency().scale) : ExpenseAmountInput.appendDiscount(current, key, this.amountCurrency().scale);
        if (key !== '⌫' && key !== '清空') {
          this.transferOutgoing(this.transferTarget === 0 ? next : this.expression, this.transferTarget === 1 ? next : this.transferFee, this.transferTarget === 2 ? next : this.transferCoupon, true);
        }
        if (this.transferTarget === 1) { this.transferFee = next; } else if (this.transferTarget === 2) { this.transferCoupon = next; } else { this.expression = next; }
      } catch (_) {
        const field = this.transferTarget === 1 ? ExpenseErrorField.Fee :
          this.transferTarget === 2 ? ExpenseErrorField.Coupon : ExpenseErrorField.Amount;
        const label = this.transferTarget === 1 ? $r('app.string.detail_26') : this.transferTarget === 2 ? $r('app.string.detail_27') : $r('app.string.editor_17');
        this.showError(field, I18nText.get(label) + I18nText.get($r('app.string.editor_18')));
      }
      return;
    }
    if (key === '清空') {
      if (this.editingDiscount) { this.discount = '0'; } else { this.expression = '0'; }
      return;
    }
    try {
      const next = ExpenseAmountInput.appendChecked(this.expression, this.effectiveDiscount(), key, this.amountCurrency(), this.editingDiscount);
      if (this.editingDiscount) { this.discount = next; } else { this.expression = next; }
    } catch (error) {
      const code = (error as Error).message;
      let message = this.editingDiscount ? I18nText.get($r('app.string.editor_19')) : I18nText.get($r('app.string.editor_20'));
      if (code === 'CURRENCY_MISMATCH' || code === 'INVALID_CURRENCY' || code === 'UNSUPPORTED_CURRENCY') {
        message = I18nText.get($r('app.string.editor_21'));
      } else if (code === 'AMOUNT_PRECISION_EXCEEDED') { message = this.currencyCode + I18nText.get($r('app.string.acctedit_11')) + this.amountCurrency().scale.toString() + I18nText.get($r('app.string.editor_22')); }
      this.showError(this.editingDiscount ? ExpenseErrorField.Discount : ExpenseErrorField.Amount, message);
    }
  }

  private previewCurrencyChanged(): void { if (this.active) { this.refreshPreviewRate(); } }

  /** Display-only quote; saving still resolves and validates its own conversion snapshot. */
  private async refreshPreviewRate(): Promise<void> {
    if (!this.active) { return; }
    const request = ++this.previewRateRequest;
    const from = this.currencyCode; const to = this.bookCurrencyId; const date = this.fxDate();
    this.previewRate = ''; this.previewRateLoading = false; this.previewRateUnavailable = false;
    if (from === to) { this.previewRate = '1'; return; }
    if (this.editingEntry?.bookFx !== undefined) { this.previewRate = this.editingEntry.bookFx.rate; return; }
    this.previewRateLoading = true;
    try {
      const quote = await OfficialExchangeRates.quote(from, to, date);
      if (this.active && request === this.previewRateRequest && from === this.currencyCode && to === this.bookCurrencyId && date === this.fxDate()) {
        this.previewRate = quote.rate;
      }
    } catch (_) {
      if (this.active && request === this.previewRateRequest) { this.previewRateUnavailable = true; }
    } finally { if (this.active && request === this.previewRateRequest) { this.previewRateLoading = false; } }
  }

  private bookAmountPreview(): string {
    if (this.currencyCode === this.bookCurrencyId) { return ''; }
    try {
      const amount = this.isTransfer ? this.transferOutgoing() :
        ExpenseAmountInput.paidAmount(this.expression, this.effectiveDiscount(), this.amountCurrency());
      if (amount.minor !== BigInt(0) && this.currencyCode !== this.bookCurrencyId) {
        if (this.previewRateLoading) { return I18nText.get($r('app.string.editor_23')); }
        if (this.previewRateUnavailable || !this.previewRate) { return I18nText.get($r('app.string.editor_24')); }
      }
      const target = currencyUnit(this.bookCurrencyId);
      const value = amount.minor === BigInt(0) ? Money.fromMinor(BigInt(0), target) :
        this.converted(amount, this.bookCurrencyId, this.previewRate);
      return '≈ ' + currencyDefinition(this.bookCurrencyId).symbol + value.toDecimalString() + ' ' + this.bookCurrencyId;
    } catch (_) { return '≈ —'; }
  }

  private fxDate(): string { return this.localDate(); }
  private settlementCode(): string {
    const id = this.isTransfer ? this.toAccountId : this.accountId;
    return this.accounts.find((item: LedgerAccount) => item.id === id)?.currencyId ||
      (id && id === (this.isTransfer ? this.editingEntry?.toAccountId : this.editingEntry?.accountId) ? this.editingEntry?.accountCurrencyId : undefined) || this.currencyCode;
  }
  private fxQuote(rate: string, actual: boolean = false): FxConversion {
    return { rate: rate, date: this.quoteDate || this.fxDate(), source: actual ? 'manual' : this.quoteSource, actual: actual };
  }
  private converted(amount: Money, code: string, rate: string): Money {
    const target = currencyUnit(code);
    if (amount.currency.matches(target)) { return amount; }
    return new ExchangeRate(amount.currency, target, rate).convert(amount);
  }
  private settlementAmount(amount: Money): Money {
    const code = this.settlementCode();
    if (code !== this.currencyCode && this.actualSettlement.length > 0) { return ExpenseAmountInput.nonnegative(this.actualSettlement, currencyUnit(code)); }
    return this.converted(amount, code, this.settlementRate);
  }
  private async selectCurrency(): Promise<void> {
    if (!this.active || this.saving || this.editingEntry !== undefined || this.quoteBusy || this.showCurrencyPicker || this.openingCurrencyPicker) { return; }
    this.openingCurrencyPicker = true;
    try {
      this.amountController.stopEditing();
      this.getUIContext().getFocusController().clearFocus();
      this.keyboardVisible = false; this.noteEditing = false;
      if (this.preparingCurrencyMaterial === undefined) { this.preparingCurrencyMaterial = this.loadCurrencyMaterial(); }
      await this.preparingCurrencyMaterial;
      await this.measureCurrencyBottomInset();
      if (!this.active) { return; }
      this.currencySearch = ''; this.currencyError = ''; this.showCurrencyPicker = true;
      this.loadCurrencyRateHints();
    } finally { this.openingCurrencyPicker = false; }
  }

  private currencyRateHint(code: string): string {
    const hint = this.currencyRateHints.find((item: CurrencyRateHint) => item.code === code);
    return hint !== undefined && hint.rate.length > 0 ? hint.rate : '—';
  }

  /** Show the live rate of each choice against the book currency; failures keep the unavailable marker. */
  private async loadCurrencyRateHints(): Promise<void> {
    const request = ++this.currencyRateRequest;
    const target = this.bookCurrencyId; const date = this.fxDate();
    const codes = enabledCurrencies().map((item: CurrencyDefinition) => item.code);
    const initial: CurrencyRateHint[] = [];
    codes.forEach((code: string) => {
      const hint: CurrencyRateHint = { code: code, rate: code === target ? '1' : '—' };
      initial.push(hint);
    });
    this.currencyRateHints = initial;
    await Promise.all(codes.map(async (code: string): Promise<void> => {
      if (code === target) { return; }
      try {
        const quote = await OfficialExchangeRates.quote(code, target, date);
        if (!this.active || request !== this.currencyRateRequest) { return; }
        const next: CurrencyRateHint[] = this.currencyRateHints.slice();
        for (let index = 0; index < next.length; index++) {
          if (next[index].code === code) { next[index] = { code: code, rate: quote.rate }; }
        }
        this.currencyRateHints = next;
      } catch (_) {
        // Keep the unavailable marker for this row; other rows are unaffected.
      }
    }));
  }
  private async measureCurrencyBottomInset(): Promise<void> {
    this.currencyBottomInset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.currencyBottomInset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (_) { /* Keep the normal 16 vp list clearance if the window is unavailable. */ }
  }
  private async loadCurrencyMaterial(): Promise<void> {
    // The host's THICK menu material retains system press elasticity; this picker has no long-press actions.
    this.currencySheetMaterial = this.sheetMaterial;
  }
  private currencyChoices(): CurrencyDefinition[] {
    const keyword = this.currencySearch.trim().toLowerCase();
    return enabledCurrencies().filter((item: CurrencyDefinition) => !keyword || (item.code + ' ' + item.name).toLowerCase().includes(keyword));
  }
  private applyCurrency(code: string): void {
    if (!this.active || this.saving || this.editingEntry !== undefined || this.quoteBusy) { return; }
    if (!enabledCurrencies().some((item: CurrencyDefinition) => item.code === code)) { return; }
    if (code === this.currencyCode) { this.showCurrencyPicker = false; return; }
    this.currencyError = '';
    let draft: CurrencySwitchAmounts;
    try {
      draft = prepareCurrencySwitch({ amount: this.expression, discount: this.discount, fee: this.transferFee, coupon: this.transferCoupon },
        currencyUnit(code), this.isTransfer ? 'transfer' : this.isIncome ? 'income' : 'expense');
    } catch (error) { this.currencyError = (error as Error).message; return; }
    this.currencyCode = code; this.expression = draft.amount; this.discount = draft.discount;
    this.transferFee = draft.fee; this.transferCoupon = draft.coupon;
    this.bookRate = ''; this.settlementRate = ''; this.actualSettlement = ''; this.quoteDate = ''; this.quoteSource = 'manual';
    this.quoteVersion++;
    // A transfer's outgoing account must use the source currency. Keep compatible accounts and the recipient.
    if (this.isTransfer && this.accountId && this.accounts.find((item: LedgerAccount) => item.id === this.accountId)?.currencyId !== code) {
      this.accountId = '';
    }
    this.showCurrencyPicker = false;
  }
  private currencySheetOptions(): SheetOptions {
    const options: SheetOptions = { height: '75%', detents: ['75%'], dragBar: false, showClose: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE };
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.currencySheetMaterial !== undefined) { applyPopupMaterial(options, this.currencySheetMaterial); }
      else { options.backgroundColor = $r('app.color.xq_app_surface_page'); }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_page');
    }
    return options;
  }
  @Builder
  private currencyPickerSearchBar() {
    Row() {
      SearchField({ value: this.currencySearch, placeholder: I18nText.get($r('app.string.curr_17')),
        material: this.chipMaterial, fieldId: 'expense-currency-search',
        onChange: (value: string) => { this.currencySearch = value; } })
    }.width('100%').height(60).padding({ left: 16, right: 16, top: 8, bottom: 8 })
  }
  @Builder
  private currencyPicker() {
    HdsNavigation() {
      List({ space: 8, scroller: this.currencyPickerScroller }) {
        if (this.currencyError) {
          ListItem() {
            Text(this.currencyError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%').padding({ left: 8, right: 8 }).id('expense-currency-error')
          }
        }
        if (this.currencyChoices().length === 0) {
          ListItem() {
            Text($r('app.string.fx_11')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
          }
        }
        ForEach(this.currencyChoices(), (currency: CurrencyDefinition) => {
          ListItem() {
            Button({ type: ButtonType.Normal, stateEffect: true }) {
              Row({ space: 12 }) {
                CurrencyFlagBadge({ currencyCode: currency.code, flagWidth: 32 })
                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Text(SeedNames.currency(currency.code, currency.name)).fontSize('15fp').fontWeight(this.currencyCode === currency.code ? FontWeight.Medium : FontWeight.Regular)
                      .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
                    Text(currency.code).fontSize('11fp').fontColor($r('app.color.xq_font_secondary')).flexShrink(0)
                  }.width('100%')
                  Text(I18nText.format($r('app.string.editor_currency_rate'), this.currencyRateHint(currency.code)))
                    .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                if (this.currencyCode === currency.code) {
                  Image($r('app.media.lucide_check1')).width(20).height(20).fillColor($r('app.color.xq_brand')).draggable(false)
                }
              }.width('100%').constraintSize({ minHeight: 40 })
            }.width('100%').padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .backgroundColor($r('app.color.xq_exchange_currency_card_background')).borderRadius(14)
              .accessibilityText(SeedNames.currency(currency.code, currency.name) + ' ' + currency.code + (this.currencyCode === currency.code ? I18nText.get($r('app.string.editor_26')) : ''))
              .id('expense-currency-' + currency.code).onClick(() => { this.applyCurrency(currency.code); })
          }
        }, (currency: CurrencyDefinition) => currency.code)
      }.width('100%').height('100%').padding({ left: 16, right: 16 })
        // Keep rows rendered as they scroll behind the title and its search builder.
        .clip(false).cachedCount(3, true)
        .contentStartOffset(12).contentEndOffset(16 + this.currencyBottomInset)
        .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .nestedScroll({ scrollForward: NestedScrollMode.SELF_ONLY, scrollBackward: NestedScrollMode.SELF_ONLY })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.editor_25') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showCurrencyPicker = false; }
              }
            }]
          },
          bottomBuilder: { builder: (): void => { this.currencyPickerSearchBar(); }, height: 60, showType: BottomBuilderShowType.DIRECTLY_SHOW },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.currencyPickerScroller])
  }
  /** Resolve new records through global currency settings; keep historical conversion snapshots when editing. */
  private async prepareSaveRates(): Promise<void> {
    const source = this.currencyCode; const target = this.settlementCode(); const date = this.fxDate();
    if (source === this.bookCurrencyId && target === source) { return; }
    if (this.editingEntry !== undefined && (source === this.bookCurrencyId || this.bookRate.length > 0) &&
      (target === source || this.actualSettlement.length > 0 || this.settlementRate.length > 0)) { return; }
    this.quoteBusy = true;
    try {
      const book = await OfficialExchangeRates.quote(source, this.bookCurrencyId, date);
      const settlement = await OfficialExchangeRates.quote(source, target, date);
      if (!this.active || source !== this.currencyCode || target !== this.settlementCode() || date !== this.fxDate()) {
        throw new Error('FX_DRAFT_CHANGED');
      }
      this.bookRate = book.rate; this.settlementRate = settlement.rate;
      this.quoteDate = book.source === 'same_currency' ? settlement.date : book.date;
      this.quoteSource = book.source === 'manual' || settlement.source === 'manual' ? 'manual' :
        book.source === 'ECB_CACHE' || settlement.source === 'ECB_CACHE' ? 'ECB_CACHE' : 'ECB';
      this.actualSettlement = '';
    } catch (_) {
      throw new Error('FX_SAVE_UNAVAILABLE');
    } finally { this.quoteBusy = false; }
  }
  @Builder
  private fxCard() {
    Column({ space: 12 }) {
      Row() {
        Text($r('app.string.editor_27')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
        Blank()
        Row({ space: 6 }) {
          CurrencyFlagBadge({ currencyCode: this.currencyCode, flagWidth: 24 })
          Text(this.currencyCode + ' · ' + SeedNames.currency(this.currencyCode, currencyDefinition(this.currencyCode).name)).fontSize('14fp')
            .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
          if (this.editingEntry === undefined) {
            Image($r('app.media.lucide_chevron_down1')).width(16).height(16).fillColor($r('app.color.xq_icon_secondary')).flexShrink(0).draggable(false)
          } else {
            Text($r('app.string.editor_28')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).flexShrink(0)
          }
        }.constraintSize({ maxWidth: '78%' }).justifyContent(FlexAlign.End)
      }.width('100%').constraintSize({ minHeight: 44 }).alignItems(VerticalAlign.Center)
        .enabled(!this.saving && this.editingEntry === undefined && !this.quoteBusy)
        .accessibilityText(I18nText.get($r('app.string.editor_29')) + this.currencyCode).id('expense-currency-selector')
        .onClick(() => { this.selectCurrency(); })
        .bindSheet($$this.showCurrencyPicker, this.currencyPicker(), this.currencySheetOptions())
      if (this.editingEntry !== undefined) {
        Text($r('app.string.editor_30')).fontSize('12fp')
          .fontColor($r('app.color.xq_font_secondary')).width('100%').id('expense-currency-readonly-reason')
      }
    }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 }).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
  }

  private prepaidMode(): boolean { return this.prepaid && !this.isIncome && !this.isTransfer && this.editingEntry === undefined; }
  private prepaidCost(amount: Money): Money {
    const cash = this.settlementAmount(amount);
    if (cash.currency.code === this.bookCurrencyId) { return cash; }
    const book = this.currencyCode === this.bookCurrencyId ? '1' : this.bookRate;
    const rate = cash.currency.code === this.currencyCode ? '1' : this.settlementRate;
    return new ExchangeRate(cash.currency,currencyUnit(this.bookCurrencyId),crossRate(book,rate)).convert(cash);
  }
  private async savePrepaid(workspace: LedgerWorkspace, command: ExpenseCommand): Promise<void> {
    if (command.accountPaid === undefined || command.accountId === undefined) { throw new Error('ACCOUNT_UNAVAILABLE'); }
    const paid = command.gross.subtract(command.discount);
    const payment: PrepaidEventCommand = {
      id: this.prepaidEventId, projectId: command.id, bookId: command.bookId, expectedRevision: 1, kind: 'fund',
      amount: paid, accountId: command.accountId, cash: command.accountPaid, cashBook: command.bookPaid,
      rateSource: this.actualSettlement ? 'manual' : this.quoteSource, rateDate: this.quoteDate || command.localDate,
      bookRate: this.currencyCode === this.bookCurrencyId ? '1' : this.bookRate, cashRate: this.settlementCode() === this.currencyCode ? '1' : this.settlementRate,
      categoryId: this.selectedId, incomeCategoryId: '', spendingNatureId: this.selectedNatureId, includeInBudget: this.includeBudget,
      occurredAtMs: command.occurredAtMs, localDate: command.localDate, offsetMinutes: command.offsetMinutes, note: command.note, attachments: command.attachments,
      entryContext: { categoryId: this.selectedId, categoryName: this.selected()?.name || '', spendingNatureId: this.selectedNatureId,
        includeInBudget: this.includeBudget, grossMinor: command.gross.minor.toString(), discountMinor: command.discount.minor.toString(),
        addressText: this.addressText.trim(), location: this.location, tagIds: this.selectedTagIds.slice(),
        tagNames: this.tags.filter((item: TagChoice) => this.selectedTagIds.includes(item.id)).map((item: TagChoice) => item.name) }
    };
    await workspace.createPrepaid({ id: command.id, bookId: command.bookId,
      name: this.prepaidName.trim() || this.merchantName.trim() || this.selected()?.name || I18nText.get($r('app.string.editor_31')), merchant: this.merchantName.trim(),
      currencyId: this.currencyCode, expiryDate: '', note: this.note.trim(), includeInNetAssets: this.includeAssets },payment);
    try { this.getUIContext().getPromptAction().showToast({ message: $r('app.string.editor_32') }); }
    catch (error) { Diag.error('ExpenseEditor.savePrepaid', error); }
  }

  @Builder
  private prepaidMarker() {
    if (!this.isIncome && !this.isTransfer && this.editingEntry === undefined) {
      Column({ space: 12 }) {
        Row() {
          Text($r('app.string.editor_31')).fontSize('14fp').fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.prepaid }).selectedColor($r('app.color.xq_brand'))
            .enabled(!this.saving && !this.saved && !this.conflicted)
            .onChange((value: boolean) => {
              if (value === this.prepaid) { return; }
              if (!value && this.focusedFormField === 'prepaidName') { this.getUIContext().getFocusController().clearFocus(); }
              this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseInOut }, () => {
                this.prepaid = value;
                if (value) { this.reimbursementPending = false; }
                this.errorText = '';
              });
            }).id('expense-prepaid')
        }.width('100%').constraintSize({ minHeight: 32 }).alignItems(VerticalAlign.Center)
        if (this.prepaidMode()) {
          Column({ space: 12 }) {
            Text($r('app.string.editor_33')).fontSize('12fp')
              .fontColor($r('app.color.xq_font_secondary')).width('100%')
            Column({ space: 8 }) {
              Text($r('app.string.editor_34')).fontSize('14fp').fontWeight(FontWeight.Regular)
                .fontColor($r('app.color.xq_font_secondary')).width('100%')
              TextInput({ text: this.prepaidName, placeholder: $r('app.string.editor_35') }).height(48)
                .fontSize('14fp').fontWeight(FontWeight.Regular).placeholderFont({ size: '14fp', weight: FontWeight.Regular })
                .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_secondary'))
                .maxLength(40).caretColor($r('app.color.xq_brand')).enabled(!this.saving && !this.saved && !this.conflicted)
                .padding({ left: 14, right: 14 }).backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
                .border({ width: 1, color: this.focusedFormField === 'prepaidName' ? $r('app.color.xq_brand') : $r('app.color.xq_app_divider_subtle') })
                .onChange((value: string) => { this.prepaidName = value; })
                .onFocus(() => { this.keyboardVisible = false; this.focusedFormField = 'prepaidName'; })
                .onBlur(() => { if (this.focusedFormField === 'prepaidName') { this.focusedFormField = ''; } })
                .onEditChange((editing: boolean) => { this.noteEditing = editing; }).id('expense-prepaid-name')
            }.width('100%').alignItems(HorizontalAlign.Start)
          }.width('100%').alignItems(HorizontalAlign.Start)
            .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -6 })))
        }
      }.width('100%').alignItems(HorizontalAlign.Start)
    }
  }
  @Builder
  private prepaidRules() {
    Column({space:12}) {
      Row() { Text($r('app.string.editor_36')).fontSize('14fp').fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_secondary')).layoutWeight(1); Toggle({type:ToggleType.Switch,isOn:this.includeBudget}).selectedColor($r('app.color.xq_brand')).enabled(!this.saving).onChange((value:boolean)=>{this.includeBudget=value;}) }.width('100%').constraintSize({ minHeight: 32 }).alignItems(VerticalAlign.Center)
      Row() { Text($r('app.string.editor_37')).fontSize('14fp').fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_secondary')).layoutWeight(1); Toggle({type:ToggleType.Switch,isOn:this.includeAssets}).selectedColor($r('app.color.xq_brand')).enabled(!this.saving).onChange((value:boolean)=>{this.includeAssets=value;}) }.width('100%').constraintSize({ minHeight: 32 }).alignItems(VerticalAlign.Center)
    }.padding({ left: 16, right: 16, top: 12, bottom: 12 }).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
  }

  private pickVoucherType(): void {
    if (this.saving || this.saved || this.conflicted) { return; }
    const keys = VOUCHER_TYPES.map((item) => item.key);
    const names = VOUCHER_TYPES.map((item) => I18nText.get(voucherTypeResource(item.key)));
    this.getUIContext().showTextPickerDialog({ range: names, selected: Math.max(0, keys.indexOf(this.voucherType)),
      canLoop: false,
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onAccept: (result: TextPickerResult) => {
        if (this.saving || this.saved || this.conflicted) { return; }
        const index = typeof result.index === 'number' ? result.index : result.index[0];
        const next = keys[index] || 'unspecified';
        if (next === this.voucherType) { return; }
        // 移除已选类型且编号已填写时，先确认是否保留编号。
        if (next === 'unspecified' && this.voucherType !== 'unspecified' && this.voucherNumber.trim().length > 0) {
          this.confirmRemoveVoucherType(next);
          return;
        }
        this.voucherType = next;
      }
    });
  }

  private async confirmRemoveVoucherType(next: string): Promise<void> {
    let keep = false;
    try {
      const choice = await this.getUIContext().getPromptAction().showDialog({
        title: $r('app.string.voucher_9'),
        message: $r('app.string.voucher_10'),
        buttons: [{ text: $r('app.string.voucher_12'), color: '#666666' },
          { text: $r('app.string.voucher_11'), color: $r('app.color.xq_font_emphasize') }]
      });
      keep = choice.index === 1;
    } catch (_) { return; }
    this.voucherType = next;
    if (!keep) { this.voucherNumber = ''; }
  }

  private splitAvailable(): boolean {
    return !this.isIncome && !this.isTransfer && !this.prepaidMode();
  }

  private splitLocked(): boolean {
    const entry = this.editingEntry;
    return entry !== undefined && entry.kind === 'expense' && (entry.recoveries || []).length > 0;
  }

  /** 编辑锁定（有退款/结算）账目时拆分行与分摊成员保持库内原值，金额须与锁定合计一致；OHOS RDB 不透出触发器 RAISE 文本，须在保存前拦截给出可读提示。 */
  private lockedAmountMismatch(paidMinor: bigint, bookPaidMinor: bigint): boolean {
    const entry = this.editingEntry;
    if (entry === undefined || entry.kind !== 'expense') { return false; }
    const lines = this.splitLocked() ? (entry.expenseLines || []) : [];
    let lineAmount = BigInt(0);
    let lineBook = BigInt(0);
    let lineCount = 0;
    for (let i = 0; i < lines.length; i++) {
      if (lines[i].id.length === 0) { continue; }
      lineAmount += BigInt(lines[i].amountMinor);
      lineBook += BigInt(lines[i].bookMinor);
      lineCount++;
    }
    if (lineCount > 0 && (lineAmount !== paidMinor || lineBook !== bookPaidMinor)) { return true; }
    const members = this.shareLocked() ? (entry.shareMembers || []) : [];
    let memberAmount = BigInt(0);
    let memberBook = BigInt(0);
    for (let i = 0; i < members.length; i++) {
      memberAmount += BigInt(members[i].shareMinor);
      memberBook += BigInt(members[i].bookShareMinor);
    }
    return members.length > 0 && (memberAmount !== paidMinor || memberBook !== bookPaidMinor);
  }

  private categoryName(id: string): string {
    const found = this.activeCategories().find((item: ExpenseCategory) => item.id === id);
    return found !== undefined ? found.name : I18nText.get($r('app.string.split_err_category_deleted'));
  }

  private splitPaidMinor(): bigint {
    return ExpenseAmountInput.paidAmount(this.expression, this.effectiveDiscount(), this.amountCurrency()).minor;
  }

  private splitAllocatedMinor(): bigint {
    let total = BigInt(0);
    for (let i = 0; i < this.splitAmountTexts.length; i++) {
      try {
        total += ExpenseAmountInput.nonnegative(this.splitAmountTexts[i], this.amountCurrency()).minor;
      } catch (_) { // invalid drafts count as unallocated
      }
    }
    return total;
  }

  private splitRemainingMinor(): bigint {
    return this.splitPaidMinor() - this.splitAllocatedMinor();
  }

  private splitSummaryText(): string {
    if (this.splitCategoryIds.length === 0) { return ''; }
    const first = this.categoryName(this.splitCategoryIds[0]);
    return this.splitCategoryIds.length > 1 ? first + I18nText.get($r('app.string.split_summary_et_al')) : first;
  }

  private openSplit(): void {
    if (!this.splitAvailable()) { return; }
    if (this.splitLocked()) {
      this.showEditorToast(I18nText.get($r('app.string.split_err_recovery_conflict')));
      return;
    }
    this.splitError = '';
    if (this.splitCategoryIds.length === 0) {
      this.splitCategoryIds = [this.selectedId];
      this.splitAmountTexts = [Money.fromMinorText(this.splitPaidMinor().toString(), this.amountCurrency()).toDecimalString()];
      this.splitNoteTexts = [''];
    }
    this.showSplit = true;
  }

  private addSplitLine(): void {
    if (this.splitCategoryIds.length >= MAX_EXPENSE_LINES) { return; }
    this.splitCategoryIds = this.splitCategoryIds.concat(['']);
    this.splitAmountTexts = this.splitAmountTexts.concat(['0']);
    this.splitNoteTexts = this.splitNoteTexts.concat(['']);
  }

  private removeSplitLine(index: number): void {
    this.splitCategoryIds = this.splitCategoryIds.filter((_value: string, i: number) => i !== index);
    this.splitAmountTexts = this.splitAmountTexts.filter((_value: string, i: number) => i !== index);
    this.splitNoteTexts = this.splitNoteTexts.filter((_value: string, i: number) => i !== index);
    if (this.splitRowEditing === index) { this.splitRowEditing = -1; }
  }

  private splitHint(): string {
    const invalid = I18nText.get($r('app.string.split_err_invalid'));
    const count = this.splitCategoryIds.length;
    if (count < 2) { return invalid; }
    const seen = new Set<string>();
    for (let i = 0; i < count; i++) {
      if (this.splitCategoryIds[i].length === 0 || seen.has(this.splitCategoryIds[i])) { return invalid; }
      seen.add(this.splitCategoryIds[i]);
      try {
        if (ExpenseAmountInput.nonnegative(this.splitAmountTexts[i], this.amountCurrency()).minor <= BigInt(0)) { return invalid; }
      } catch (_) { return invalid; }
    }
    return '';
  }

  private splitLineValid(): boolean {
    return this.splitHint().length === 0 && this.splitRemainingMinor() === BigInt(0);
  }

  private applySplit(): void {
    if (!this.splitLineValid()) {
      this.splitError = I18nText.get($r('app.string.split_err_invalid'));
      return;
    }
    this.splitActive = true;
    this.selectedId = this.splitCategoryIds[0];
    this.clearFieldError(ExpenseErrorField.Category);
    this.showSplit = false;
  }

  private buildSplitLines(paidMinor: bigint, bookPaidMinor: bigint): ExpenseLineInput[] | string {
    const hint = this.splitHint();
    if (hint.length > 0) { return hint; }
    if (this.splitAllocatedMinor() !== paidMinor) { return I18nText.get($r('app.string.split_needs_reallocation')); }
    const lines: ExpenseLineInput[] = [];
    let allocatedBook = BigInt(0);
    for (let i = 0; i < this.splitCategoryIds.length; i++) {
      const amountMinor = ExpenseAmountInput.nonnegative(this.splitAmountTexts[i], this.amountCurrency()).minor;
      const bookMinor = i === this.splitCategoryIds.length - 1 ? bookPaidMinor - allocatedBook : bookPaidMinor * amountMinor / paidMinor;
      allocatedBook += bookMinor;
      lines.push({ categoryId: this.splitCategoryIds[i], amountMinor: amountMinor.toString(), bookMinor: bookMinor.toString(), note: this.splitNoteTexts[i].trim() });
    }
    return lines;
  }

  private shareAvailable(): boolean {
    return !this.isIncome && !this.isTransfer && !this.prepaidMode();
  }

  private shareLocked(): boolean {
    const entry = this.editingEntry;
    if (entry === undefined || entry.kind !== 'expense') { return false; }
    if ((entry.recoveries || []).length > 0) { return true; }
    return (entry.shareSettlements || []).some((item: ExpenseShareSettlementView) => !item.deleted);
  }

  private shareSelfName(): string {
    return I18nText.get($r('app.string.share_self_name'));
  }

  private shareAllocatedMinor(): bigint {
    let total = BigInt(0);
    for (let i = 0; i < this.shareAmountTexts.length; i++) {
      try {
        total += ExpenseAmountInput.nonnegative(this.shareAmountTexts[i], this.amountCurrency()).minor;
      } catch (_) { // invalid drafts count as unallocated
      }
    }
    return total;
  }

  private shareRemainingMinor(): bigint {
    return this.splitPaidMinor() - this.shareAllocatedMinor();
  }

  private applyEvenShare(): void {
    const count = this.shareNames.length;
    if (count === 0) { return; }
    const total = this.splitPaidMinor();
    const base = total / BigInt(count);
    let remainder = total - base * BigInt(count);
    const texts: string[] = [];
    for (let i = 0; i < count; i++) {
      let amount = base;
      if (remainder > BigInt(0)) { amount += BigInt(1); remainder -= BigInt(1); }
      texts.push(Money.fromMinorText(amount.toString(), this.amountCurrency()).toDecimalString());
    }
    this.shareAmountTexts = texts;
  }

  private openShare(): void {
    if (!this.shareAvailable()) { return; }
    if (this.shareLocked()) {
      this.showEditorToast(I18nText.get($r('app.string.share_err_member_locked')));
      return;
    }
    this.shareError = '';
    if (this.shareNames.length === 0) {
      this.shareNames = [this.shareSelfName(), ''];
      this.shareEvenMode = true;
      this.applyEvenShare();
    }
    this.showShare = true;
  }

  private addShareMember(): void {
    if (this.shareNames.length >= MAX_SHARE_MEMBERS) { return; }
    this.shareNames = this.shareNames.concat(['']);
    this.shareAmountTexts = this.shareAmountTexts.concat(['0']);
    if (this.shareEvenMode) { this.applyEvenShare(); }
  }

  private removeShareMember(index: number): void {
    if (index === 0) { return; }
    this.shareNames = this.shareNames.filter((_value: string, i: number) => i !== index);
    this.shareAmountTexts = this.shareAmountTexts.filter((_value: string, i: number) => i !== index);
    if (this.shareEvenMode) { this.applyEvenShare(); }
  }

  private shareHint(): string {
    if (this.shareNames.length < 2) { return I18nText.get($r('app.string.share_err_need_two')); }
    const selfName = this.shareSelfName();
    const seen = new Set<string>();
    seen.add(selfName);
    for (let i = 0; i < this.shareNames.length; i++) {
      const name = i === 0 ? selfName : this.shareNames[i].trim();
      if (i > 0 && (name.length === 0 || name.length > 40 || seen.has(name))) {
        return I18nText.get($r('app.string.share_err_member_name'));
      }
      seen.add(name);
      try {
        const amount = ExpenseAmountInput.nonnegative(this.shareAmountTexts[i], this.amountCurrency()).minor;
        if (i > 0 && amount <= BigInt(0)) {
          return I18nText.format($r('app.string.share_err_member_amount'), i + 1);
        }
      } catch (_) {
        return I18nText.format($r('app.string.share_err_member_amount'), i + 1);
      }
    }
    return '';
  }

  private shareValid(): boolean {
    return this.shareHint().length === 0 && this.shareRemainingMinor() === BigInt(0);
  }

  private shareMemberCount(): string {
    return I18nText.format($r('app.string.share_card_member_count'), this.shareNames.length);
  }

  private shareEntryLabel(): string {
    return I18nText.get(this.shareActive ? $r('app.string.share_title') : $r('app.string.share_add_entry'));
  }

  private clearShare(): void {
    if (this.shareLocked()) {
      this.showEditorToast(I18nText.get($r('app.string.share_err_member_locked')));
      return;
    }
    this.shareActive = false;
    this.shareNames = [];
    this.shareAmountTexts = [];
    this.shareError = '';
    this.clearShareSaveError();
    this.showShare = false;
  }

  /** 分摊改动/应用后清除主页面残留的保存错误，避免改好后仍显示旧提示。 */
  private clearShareSaveError(): void {
    if (this.errorField === ExpenseErrorField.Save) { this.errorText = ''; }
  }

  private applyShare(): void {
    const hint = this.shareHint();
    if (hint.length > 0) { this.shareError = hint; return; }
    if (this.shareRemainingMinor() !== BigInt(0)) {
      this.shareError = I18nText.get($r('app.string.share_err_sum'));
      return;
    }
    this.shareActive = true;
    this.showShare = false;
    this.clearShareSaveError();
  }

  private buildShareMembers(paidMinor: bigint, bookPaidMinor: bigint): ExpenseShareMemberInput[] | string {
    const hint = this.shareHint();
    if (hint.length > 0) { return hint; }
    if (this.shareAllocatedMinor() !== paidMinor) { return I18nText.get($r('app.string.share_err_sum')); }
    const members: ExpenseShareMemberInput[] = [];
    const selfName = this.shareSelfName();
    let allocatedBook = BigInt(0);
    for (let i = 0; i < this.shareNames.length; i++) {
      const amountMinor = ExpenseAmountInput.nonnegative(this.shareAmountTexts[i], this.amountCurrency()).minor;
      const bookMinor = i === this.shareNames.length - 1 ? bookPaidMinor - allocatedBook : bookPaidMinor * amountMinor / paidMinor;
      allocatedBook += bookMinor;
      members.push({ name: i === 0 ? selfName : this.shareNames[i].trim(), isSelf: i === 0,
        shareMinor: amountMinor.toString(), bookShareMinor: bookMinor.toString() });
    }
    return members;
  }

  private async save(): Promise<void> {
    if (this.quoteBusy || this.mapBusy || this.attachmentBusy || this.saving || this.saved || this.conflicted) { return; }
    this.errorText = '';
    let command: ExpenseCommand;
    try {
      if (this.isTransfer) {
        this.transferOutgoing();
        if (this.isRepayment() && this.toAccountId && this.accounts.find((item: LedgerAccount) => item.id === this.toAccountId)?.kind !== 'liability') {
          this.showError(ExpenseErrorField.Accounts, I18nText.get($r('app.string.editor_38'))); return;
        }
      }
      const gross = ExpenseAmountInput.evaluate(this.expression, this.amountCurrency());
      const reduction = ExpenseAmountInput.evaluateDiscount(this.effectiveDiscount() || '0', this.amountCurrency());
      const paid = ExpenseAmountInput.paidAmount(this.expression, this.effectiveDiscount(), this.amountCurrency());
      if (gross.minor <= BigInt(0) || reduction.minor < BigInt(0) || paid.minor <= BigInt(0)) {
        const field = !this.isIncome && !this.isTransfer && gross.minor > BigInt(0) ?
          ExpenseErrorField.Discount : ExpenseErrorField.Amount;
        this.showError(field, field === ExpenseErrorField.Discount ? I18nText.get($r('app.string.editor_39')) : I18nText.get($r('app.string.editor_40'))); return;
      }
      if (!this.isIncome && !this.isTransfer && !this.prepaidMode() &&
        this.lockedAmountMismatch(paid.minor, this.converted(paid, this.bookCurrencyId, this.bookRate).minor)) {
        this.showError(ExpenseErrorField.Amount, I18nText.get($r('app.string.editor_116')));
        return;
      }
      let expectedMinor: string | null = null;
      if (!this.isIncome && !this.isTransfer && this.reimbursementPending &&
        this.expectedReimbursementText.trim().length > 0) {
        try {
          const expected = ExpenseAmountInput.nonnegative(this.expectedReimbursementText.trim(), this.amountCurrency());
          if (expected.minor <= BigInt(0) || expected.minor > gross.minor) {
            this.showError(ExpenseErrorField.ExpectedReimbursement, I18nText.get($r('app.string.editor_115')));
            return;
          }
          expectedMinor = expected.minor.toString();
        } catch (_) {
          this.showError(ExpenseErrorField.ExpectedReimbursement, I18nText.get($r('app.string.editor_115')));
          return;
        }
      }
      if (!this.isTransfer && !this.prepaidMode() && this.selectedId.length === 0) { this.showError(ExpenseErrorField.Category, I18nText.get($r('app.string.editor_41'))); return; }
      if (this.isTransfer && ((!this.accountId && !this.omitTransferFrom) || (!this.toAccountId && !this.omitTransferTo) ||
        !validTransferAccounts(this.transferPurpose, this.accountId, this.toAccountId) ||
        (!this.toAccountId && this.transferOutgoing().minor <= BigInt(0)))) {
        this.showError(ExpenseErrorField.Accounts, I18nText.get($r('app.string.transfer_accounts_required'))); return;
      }
      if (this.prepaidMode() && !this.accountId) {
        this.showError(ExpenseErrorField.Accounts, I18nText.get($r('app.string.editor_43')));
        this.keyboardVisible = false;
        this.optionKind = 1;
        this.showOptions = true;
        return;
      }
      let categoryLines: ExpenseLineInput[] | undefined = undefined;
      if (this.splitActive && !this.isTransfer && !this.isIncome && !this.prepaidMode() && !this.splitLocked()) {
        const bookPaidMinor = this.converted(paid, this.bookCurrencyId, this.bookRate).minor;
        const built = this.buildSplitLines(paid.minor, bookPaidMinor);
        if (typeof built === 'string') {
          this.showError(ExpenseErrorField.Category, built);
          return;
        }
        categoryLines = built;
      }
      let shareMembers: ExpenseShareMemberInput[] | undefined = undefined;
      if (this.shareAvailable()) {
        if (this.shareActive && !this.shareLocked()) {
          const bookPaidMinor = this.converted(paid, this.bookCurrencyId, this.bookRate).minor;
          const builtShare = this.buildShareMembers(paid.minor, bookPaidMinor);
          if (typeof builtShare === 'string') {
            this.showError(ExpenseErrorField.Save, builtShare);
            return;
          }
          shareMembers = builtShare;
        } else if (!this.shareActive && this.editingEntry !== undefined &&
          (this.editingEntry.shareMembers || []).length > 0) {
          shareMembers = [];
        }
      }
      this.saving = true; this.onSavingChange(true);
      await this.prepareSaveRates();
      const account = this.accountId.length > 0 ? this.accountId : undefined;
      command = { id: this.saveId, bookId: this.bookId, categoryId: this.isTransfer ? 'transfer' : categoryLines !== undefined ? this.splitCategoryIds[0] : this.selectedId, gross: gross,
        discount: reduction, bookPaid: this.prepaidMode() ? this.prepaidCost(paid) : this.converted(paid, this.bookCurrencyId, this.bookRate),
        bookFx: this.fxQuote(this.bookRate), accountFx: this.fxQuote(this.settlementRate, this.actualSettlement.length > 0),
        accountId: this.isTransfer ? undefined : account,
        accountPaid: this.isTransfer || account === undefined ? undefined : this.settlementAmount(paid),
        reimbursementPending: !this.isIncome && !this.isTransfer && this.reimbursementPending,
        expectedReimbursementMinor: !this.isIncome && !this.isTransfer && this.reimbursementPending ? expectedMinor : undefined,
        voucherType: !this.isIncome && !this.isTransfer ? this.voucherType : undefined,
        voucherNumber: !this.isIncome && !this.isTransfer ? this.voucherNumber : undefined,
        includeInAssets: this.includeAssets, includeInBudget: !this.isIncome && !this.isTransfer && this.includeBudget,
        spendingNatureId: !this.isIncome && !this.isTransfer && this.selectedNatureId.length > 0 ? this.selectedNatureId : undefined,
        tagIds: this.selectedTagIds,
        attachments: this.attachmentDrafts(),
        merchantName: this.merchantName.trim(), addressText: this.addressText.trim(), location: this.location || null,
        note: this.note.trim(),
        categoryLines,
        shareMembers,
        occurredAtMs: new Date(this.occurredAtMs).getTime(), localDate: this.localDate(),
        timezone: this.editingEntry !== undefined && !this.dateEdited ? this.editingEntry.timezone : Intl.DateTimeFormat().resolvedOptions().timeZone,
        offsetMinutes: this.editingEntry !== undefined && !this.dateEdited ? this.editingEntry.offsetMinutes : -new Date(this.occurredAtMs).getTimezoneOffset() };
    } catch (error) {
      if (this.saving) { this.saving = false; this.onSavingChange(false); }
      this.showError(ExpenseErrorField.Amount, (error as Error).message === 'FX_SAVE_UNAVAILABLE' ?
        I18nText.get($r('app.string.editor_44')) : I18nText.get($r('app.string.editor_45')));
      return;
    }
    try {
      const workspace = this.workspace;
      if (workspace === undefined) { throw new Error('WORKSPACE_UNAVAILABLE'); }
      if (this.prepaidMode()) { await this.savePrepaid(workspace,command); }
      else if (this.isTransfer) {
        const transfer: TransferCommand = { id: command.id, bookId: command.bookId, fromAccountId: this.accountId,
          toAccountId: this.toAccountId, amount: command.gross, purpose: this.transferPurpose,
          received: this.settlementAmount(command.gross), bookAmount: command.bookPaid, bookFx: command.bookFx,
          settlementFx: this.fxQuote(this.settlementRate, this.actualSettlement.length > 0),
          bookFee: this.converted(ExpenseAmountInput.evaluateDiscount(this.transferFee, this.amountCurrency()), this.bookCurrencyId, this.bookRate),
          fee: ExpenseAmountInput.evaluateDiscount(this.transferFee, this.amountCurrency()),
          coupon: ExpenseAmountInput.evaluateDiscount(this.transferCoupon, this.amountCurrency()), feeInBudget: this.feeBudget, includeInAssets: command.includeInAssets,
          tagIds: this.selectedTagIds, attachments: command.attachments,
          merchantName: command.merchantName, addressText: command.addressText, location: command.location,
          note: command.note, occurredAtMs: command.occurredAtMs, localDate: command.localDate,
          timezone: command.timezone, offsetMinutes: command.offsetMinutes };
        if (this.editingEntry !== undefined) { await workspace.updateTransfer(transfer, this.editingEntry.revision); }
        else { await workspace.saveTransfer(transfer); }
      } else if (this.isIncome) {
        const income: IncomeCommand = { id: command.id, bookId: command.bookId, categoryId: command.categoryId,
          amount: command.gross, bookAmount: command.bookPaid, bookFx: command.bookFx, accountFx: command.accountFx, accountId: command.accountId, accountAmount: command.accountPaid,
          includeInAssets: command.includeInAssets, tagIds: this.selectedTagIds,
          merchantName: command.merchantName, addressText: command.addressText, location: command.location,
          attachments: command.attachments, note: command.note, occurredAtMs: command.occurredAtMs,
          localDate: command.localDate, timezone: command.timezone, offsetMinutes: command.offsetMinutes };
        if (this.editingEntry !== undefined) { await workspace.updateIncome(income, this.editingEntry.revision); }
        else { await workspace.saveIncome(income); }
      } else if (this.editingEntry !== undefined) { await workspace.updateExpense(command, this.editingEntry.revision); }
      else { await workspace.saveExpense(command); }
      this.saved = true;
      this.onSaved(command.localDate);
    } catch (error) {
      Diag.error('ExpenseEditor.save', error);
      if (this.prepaidMode()) { this.showError(ExpenseErrorField.Save,I18nText.get($r('app.string.editor_46'))); return; }
      if (this.editingEntry !== undefined && (error as Error).message === 'TRANSACTION_CHANGED') {
        this.conflicted = true;
        this.showError(ExpenseErrorField.Save, I18nText.get($r('app.string.editor_47')));
        return;
      }
      if ((error as Error).message.includes('RECOVERY_EXCEEDS_PAID')) {
        this.showError(ExpenseErrorField.Save, I18nText.get($r('app.string.editor_48'))); return;
      }
      if ((error as Error).message.includes('EXPENSE_LINE_CATEGORY_MISMATCH')) {
        this.showError(ExpenseErrorField.Category, I18nText.get($r('app.string.split_err_category_mismatch'))); return;
      }
      if ((error as Error).message.includes('EXPENSE_LINE_RECOVERY_CONFLICT')) {
        this.showError(ExpenseErrorField.Category, I18nText.get($r('app.string.split_err_recovery_conflict'))); return;
      }
      if ((error as Error).message.includes('EXPENSE_LINE_SUM_MISMATCH')) {
        this.showError(ExpenseErrorField.Category, I18nText.get($r('app.string.split_needs_reallocation'))); return;
      }
      if ((error as Error).message.includes('SHARE_') || (error as Error).message.includes('INVALID_EXPENSE_SHARE') ||
        (error as Error).message.includes('EXPENSE_HAS_SHARE_SETTLEMENTS')) {
        this.showError(ExpenseErrorField.Save, expenseShareError(error as Error)); return;
      }
      // OHOS RDB 不透出 SQLite RAISE(ABORT,msg) 文本，触发器拦截在设备上只能见到此消息：按确定性拒绝提示，避免误导为「保存未确认」。
      if ((error as Error).message.includes('Abort due to constraint violation')) {
        this.showError(ExpenseErrorField.Save, I18nText.get($r('app.string.editor_117')));
        return;
      }
      // A retained id prevents a retry from recording the same command twice after an uncertain failure.
      this.showError(ExpenseErrorField.Save, I18nText.get($r('app.string.editor_49')));
    } finally { this.saving = false; this.onSavingChange(false); }
  }

  @Builder
  private errorMessage() {
    Text(this.errorText).width('100%').fontSize('12fp').fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.xq_warning')).id('expense-error')
  }

  @Builder
  private categoryItem(item: ExpenseCategory, compact: boolean = false, secondRow: boolean = false) {
    Column({ space: compact ? 2 : 6 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        CategoryIconBadge({ icon: categoryIcon(item.iconKey, this.isIncome), badgeSize: compact ? 36 : 44, glyphSize: compact ? 26 : 30 })
        if (this.activeCategories().some((child: ExpenseCategory) => child.parentId === item.id)) {
          Stack({ alignContent: Alignment.Center }) {
            Image($r('app.media.lucide_ellipsis1')).width(14).height(14).draggable(false)
              .fillColor($r('app.color.xq_icon_emphasize'))
          }.width(20).height(14).borderRadius(7)
            .backgroundColor($r('app.color.xq_app_surface_keyboard'))
            .border({ width: 1, color: $r('app.color.xq_expense_category_hint_border') })
            .offset({ x: 3, y: -2 }).hitTestBehavior(HitTestMode.None)
        }
      }
      if (!compact) {
        Text(item.name).fontSize('12fp').maxLines(1)
          .fontColor(this.selectedId === item.id ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_secondary'))
      }
    }.width(compact ? 56 : '25%').height(compact ? 48 : 80).justifyContent(FlexAlign.Center)
      .opacity(secondRow ? 1 - this.categoryCollapse / 80 : 1)
      .id('expense-category-' + item.id + (compact ? '-compact' : ''))
      .accessibilityText(I18nText.get($r('app.string.catmgmt_2')) + item.name).onClick(() => { this.choose(item); })
  }

  @Builder
  private categoryCard() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column() {
        Row() {
          Text(this.prepaidMode() ? $r('app.string.editor_50') : this.isIncome ? $r('app.string.catmgmt_25') : $r('app.string.catmgmt_24')).fontSize('14fp').fontWeight(FontWeight.Regular)
            .fontColor($r('app.color.xq_font_secondary')).margin({ left: 8 }).id('expense-category-title')
          Blank()
          this.managementButton(I18nText.get($r('app.string.editor_51')), 'categories', 'expense-manage-categories')
        }.constraintSize({ minHeight: 32 }).width('100%').alignItems(VerticalAlign.Center)
        if (this.splitActive && this.splitAvailable()) {
          Row({ space: 6 }) {
            Text($r('app.string.split_title')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).flexShrink(0)
            Text(this.splitSummaryText()).fontSize('12fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            Image($r('app.media.lucide_chevron_down1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
          }.width('100%').padding({ left: 8, right: 8, bottom: 6 }).alignItems(VerticalAlign.Center)
            .onClick(() => { this.openSplit(); }).id('expense-split-summary')
        }
        Swiper() {
          ForEach(Array.from({ length: Math.ceil(this.roots().length / this.categoryPageSize()) }, (_value: number, index: number) => index), (page: number) => {
            Column() {
              Column() {
                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(this.roots().slice(page * this.categoryPageSize(), (page + 1) * this.categoryPageSize()),
                    (item: ExpenseCategory, index: number) => { this.categoryItem(item, false, index >= 4) },
                    (item: ExpenseCategory) => item.id)
                }.width('100%').height(this.compactCategories ? 80 : 160).flexShrink(0)
              }.width('100%').height(160 - this.categoryCollapse).clip(true).flexShrink(0)
            }.width('100%').height(180 - this.categoryCollapse).clip(true)
          }, (page: number) => this.categoryPageSize() + '-' + page)
        }.height(180 - this.categoryCollapse).index(this.categoryPage).loop(false)
          .onChange((page: number) => { this.categoryPage = page; })
          .id(this.compactCategories ? 'expense-categories-compact' : 'expense-categories-expanded')
          .indicator(Indicator.dot().itemWidth(5).itemHeight(5).selectedItemWidth(12)
          .selectedItemHeight(5).selectedColor($r('app.color.xq_brand')))
        if (this.errorText.length > 0 && this.errorField === ExpenseErrorField.Category) {
          Row() { this.errorMessage() }.width('100%').padding({ left: 8, right: 8, bottom: 8 })
        }
      }.padding({ top: 12, left: 8, right: 8, bottom: 12 }).width('100%')
        .backgroundColor($r('app.color.xq_app_surface_card')).borderRadius(20)
      Polygon().points([[0, 10], [12, 0], [24, 10]]).width(24).height(10)
        .fill($r('app.color.xq_app_surface_card')).margin({ right: 16 }).offset({ y: -8 })
    }.id('expense-categories').width('100%').margin({ top: 14, bottom: 12 })
      .parallelGesture(PanGesture({ direction: PanDirection.Vertical, distance: 8 })
        .onActionStart(() => { this.categoryDragY = 0; })
        .onActionUpdate((event: GestureEvent) => {
          const remaining = this.consumeCategoryScroll(this.categoryDragY - event.offsetY);
          this.categoryDragY = event.offsetY;
          if (Math.abs(remaining) > 0.01) { this.scroller.scrollBy(0, remaining); }
        })
        .onActionEnd(() => { this.settleCategories(); })
        .onActionCancel(() => { this.settleCategories(); }))
  }

  @Builder
  private field(label: string, value: string, action: () => void) {
    Row({ space: 12 }) {
      Text(label).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
      Blank()
      Text(value).fontSize('14fp').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontColor($r('app.color.xq_font_primary')).constraintSize({ maxWidth: '70%' })
      Image($r('app.media.lucide_chevron_down1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
    }.height(48).width('100%').onClick(action)
  }

  @Builder
  private spendingNatureSelector() {
    Column({ space: 12 }) {
      Row({ space: 6 }) {
        Text($r('app.string.detail_31')).fontSize('14fp').fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_secondary'))
        Image($r('app.media.lucide_info1')).width(16).height(16).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
          .accessibilityText($r('app.string.editor_52'))
          .onClick(() => { this.activeHelp = this.activeHelp === 'nature' ? '' : 'nature'; })
          .bindPopup(this.activeHelp === 'nature', {
            message: I18nText.get($r('app.string.editor_53')),
            placement: Placement.Top, autoCancel: true,
            onStateChange: (event) => { if (!event.isVisible && this.activeHelp === 'nature') { this.activeHelp = ''; } }
          })
        Blank()
        if (this.selectedNatureId.length > 0) {
          Button($r('app.string.editor_54'), { type: ButtonType.Capsule }).height(28).fontSize('12fp')
            .fontColor($r('app.color.xq_font_secondary')).backgroundColor(Color.Transparent)
            .id('expense-nature-clear').onClick(() => { this.selectedNatureId = ''; })
        }
        this.managementButton(I18nText.get($r('app.string.editor_55')), 'natures', 'expense-manage-natures')
      }.constraintSize({ minHeight: 32 }).width('100%').alignItems(VerticalAlign.Center)
      if (this.spendingNatures.length === 0) {
        Text($r('app.string.editor_56')).fontSize('12fp')
          .fontColor($r('app.color.xq_font_secondary')).width('100%')
      }
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
        ForEach(this.spendingNatures, (nature: SpendingNatureChoice) => {
          Button(nature.name, { type: ButtonType.Capsule }).height(38).fontSize('14fp')
            .fontColor(spendingNatureText(nature.colorKey))
            .backgroundColor(spendingNatureBackground(nature.colorKey))
            .border({ width: 1.5,
              color: this.selectedNatureId === nature.id ? spendingNatureText(nature.colorKey) : spendingNatureBackground(nature.colorKey) })
            .margin({ right: 8, bottom: 8 })
            .id('expense-nature-' + nature.id)
            .onClick(() => { this.selectedNatureId = nature.id; })
        }, (nature: SpendingNatureChoice) => nature.id)
      }.width('100%')
    }.padding({ left: 16, right: 16, top: 12, bottom: 12 }).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('expense-spending-nature')
  }

  private openTagPicker(): void {
    if (this.saving || this.saved || this.conflicted || this.attachmentBusy || this.mapBusy) { return; }
    this.amountController.stopEditing();
    this.getUIContext().getFocusController().clearFocus();
    this.keyboardVisible = false; this.noteEditing = false;
    this.tagSearch = ''; this.showTagPicker = true;
  }

  private tagSheetOptions(): SheetOptions {
    const options: SheetOptions = { height: 480, showClose: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
      onAppear: () => { this.measureCurrencyBottomInset(); } };
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
      else { options.backgroundColor = $r('app.color.xq_app_surface_card'); }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_card');
    }
    return options;
  }

  @Builder
  private tagSelector() {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
      ForEach(this.tags.filter((tag: TagChoice) => this.selectedTagIds.includes(tag.id)), (tag: TagChoice) => {
        Button({ type: ButtonType.Capsule }) {
          Row({ space: 4 }) {
            Text('#' + tag.name).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
              .constraintSize({ maxWidth: 180 }).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Image($r('app.media.lucide_x1')).width(12).height(12).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
          }
        }.height(28).padding({ left: 8, right: 8 }).margin({ right: 8, bottom: 8 })
          .backgroundColor($r('app.color.xq_app_surface_page'))
          .accessibilityText(I18nText.get($r('app.string.editor_57')) + tag.name).id('expense-tag-' + tag.id)
          .onClick(() => { this.toggleTag(tag.id); })
      }, (tag: TagChoice) => tag.id)
      Button($r('app.string.editor_58'), { type: ButtonType.Capsule }).height(28).padding({ left: 10, right: 10 })
        .margin({ right: 8, bottom: 8 }).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
        .backgroundColor($r('app.color.xq_app_surface_page'))
        .id('expense-add-tags').onClick(() => { this.openTagPicker(); })
        .bindSheet($$this.showTagPicker, this.tagPicker(), this.tagSheetOptions())
    }.width('100%').id('expense-tags')
  }

  @Builder
  private tagPickerSearchBar() {
    Row() {
      SearchField({ value: this.tagSearch, placeholder: I18nText.get($r('app.string.editor_60')), material: this.chipMaterial, fieldId: 'expense-tag-search',
        onChange: (value: string) => { this.tagSearch = value; } })
    }.width('100%').height(60).padding({ left: 16, right: 16, top: 8, bottom: 8 })
  }
  @Builder
  private tagPicker() {
    HdsNavigation() {
      Column({ space: 12 }) {
        Scroll(this.tagPickerScroller) {
        Column() {
          ForEach(this.tags.filter((tag: TagChoice) => tag.name.toLowerCase().includes(this.tagSearch.trim().toLowerCase())), (tag: TagChoice) => {
            Row({ space: 12 }) {
              Text('# ' + tag.name).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Checkbox({ name: tag.id }).select(this.selectedTagIds.includes(tag.id))
                .selectedColor($r('app.color.xq_brand'))
                .enabled(this.selectedTagIds.includes(tag.id) || this.selectedTagIds.length < 20)
                .onChange((selected: boolean) => { if (selected !== this.selectedTagIds.includes(tag.id)) { this.toggleTag(tag.id); } })
                .accessibilityText(tag.name).id('expense-tag-choice-' + tag.id)
            }.height(48).width('100%')
          }, (tag: TagChoice) => tag.id)
          if (this.tags.length === 0) {
            Button($r('app.string.editor_61')).fontSize('14fp').fontColor($r('app.color.xq_font_emphasize'))
              .backgroundColor(Color.Transparent).onClick(() => { this.openManagement('tags'); })
          } else if (!this.tags.some((tag: TagChoice) => tag.name.toLowerCase().includes(this.tagSearch.trim().toLowerCase()))) {
            Text($r('app.string.editor_62')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).padding(16)
          }
        }.width('100%')
      }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
        Column() {
          Button(I18nText.get($r('app.string.editor_63')) + this.selectedTagIds.length + '）', { type: ButtonType.Capsule })
            .width('100%').height(44).fontSize('14fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
            .id('expense-tag-done').onClick(() => { this.showTagPicker = false; })
        }.width('100%').padding({ bottom: 16 + this.currencyBottomInset })
      }.width('100%').height('100%').padding({ left: 16, right: 16, top: 12, bottom: 0 })
        .justifyContent(FlexAlign.Start).expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.editor_59') },
          menu: {
            value: [{
              content: {
                icon: $r('app.media.lucide_tags1'), label: $r('app.string.editor_55'),
                componentId: 'expense-manage-tags',
                action: (): void => { this.openManagement('tags'); }
              }
            }, {
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showTagPicker = false; }
              }
            }]
          },
          bottomBuilder: { builder: (): void => { this.tagPickerSearchBar(); }, height: 60, showType: BottomBuilderShowType.DIRECTLY_SHOW },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.tagPickerScroller])
  }

  private ruleMenuOptions(): MenuOptions {
    const options: MenuOptions = { placement: Placement.Top, borderRadius: 16 };
    if (ApiInfo.isLightSenseApiAvailable() && this.sheetMaterial !== undefined) {
      applyPopupMaterial(options, this.sheetMaterial);
    }
    return options;
  }

  @Builder
  private budgetRuleMenu() {
    Menu() {
      MenuItem({ content: $r('app.string.detail_29') })
        .contentFontColor(this.includeBudget ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .selected(this.includeBudget)
        .onClick(() => { this.includeBudget = true; })
      MenuItem({ content: $r('app.string.detail_30') })
        .contentFontColor(!this.includeBudget ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .selected(!this.includeBudget)
        .onClick(() => { this.includeBudget = false; })
    }
  }

  @Builder
  private assetsRuleMenu() {
    Menu() {
      MenuItem({ content: $r('app.string.detail_29') })
        .contentFontColor(this.includeAssets ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .selected(this.includeAssets)
        .onClick(() => { this.includeAssets = true; })
      MenuItem({ content: $r('app.string.detail_30') })
        .contentFontColor(!this.includeAssets ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .selected(!this.includeAssets)
        .onClick(() => { this.includeAssets = false; })
    }
  }

  @Builder
  private ruleSelect(budget: boolean) {
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      FormFieldContainer({ variant: 'page', mode: 'edit',
        focused: budget ? this.focusedBudgetRule : this.focusedAssetsRule,
        fieldHeight: 32, horizontalPadding: 8 }) {
        Row({ space: 2 }) {
          Text((budget ? this.includeBudget : this.includeAssets) ? $r('app.string.detail_29') : $r('app.string.detail_30'))
            .fontSize('12fp').fontColor($r('app.color.xq_font_emphasize'))
          FieldChevron()
        }.width('100%').justifyContent(FlexAlign.Center)
      }
    }.width(88).backgroundColor(Color.Transparent).border({ width: 0 })
    .bindMenu(budget ? this.budgetRuleMenu : this.assetsRuleMenu, this.ruleMenuOptions())
  }

  @Builder
  private rules() {
    Row({ space: 8 }) {
      if (!this.isIncome && !this.isTransfer) {
        Text($r('app.string.budget_4')).fontSize('14fp').fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_secondary'))
        Image($r('app.media.lucide_info1')).width(16).height(16).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
          .accessibilityText($r('app.string.editor_64'))
          .onClick(() => { this.activeHelp = this.activeHelp === 'budget' ? '' : 'budget'; })
          .bindPopup(this.activeHelp === 'budget', {
            message: I18nText.get($r('app.string.editor_65')),
            placement: Placement.Top, autoCancel: true,
            onStateChange: (event) => { if (!event.isVisible && this.activeHelp === 'budget') { this.activeHelp = ''; } }
          })
        this.ruleSelect(true)
        Blank()
      }
      Text($r('app.string.accounts_18')).fontSize('14fp').fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_secondary'))
      Image($r('app.media.lucide_info1')).width(16).height(16).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
        .accessibilityText($r('app.string.editor_66'))
        .onClick(() => { this.activeHelp = this.activeHelp === 'assets' ? '' : 'assets'; })
        .bindPopup(this.activeHelp === 'assets', {
          message: this.isTransfer ? I18nText.get($r('app.string.editor_67')) :
            I18nText.get($r('app.string.editor_68')),
          placement: Placement.Top, autoCancel: true,
          onStateChange: (event) => { if (!event.isVisible && this.activeHelp === 'assets') { this.activeHelp = ''; } }
        })
      this.ruleSelect(false)
    }.width('100%').constraintSize({ minHeight: 56 }).alignItems(VerticalAlign.Center).padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .backgroundColor($r('app.color.xq_app_surface_card')).borderRadius(16)
  }

  private pickDate(): void {
    this.amountController.stopEditing();
    let accepted: Date | undefined = undefined;
    this.getUIContext().showDatePickerDialog({ selected: this.wallDate(),
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onDateAccept: (date: Date) => {
        const next = this.wallDate();
        if (next.getFullYear() !== date.getFullYear() || next.getMonth() !== date.getMonth() || next.getDate() !== date.getDate()) {
          next.setFullYear(date.getFullYear(), date.getMonth(), date.getDate());
          this.dateEdited = true; this.occurredAtMs = next.getTime();
        }
        this.occurredAtLabel = this.dateLabel();
        accepted = this.wallDate();
      },
      onDidDisappear: () => {
        if (!this.active) { return; }
        if (accepted !== undefined) { this.pickTime(accepted); }
        else { this.focusAmountAfterFrame(); }
      }
    });
  }

  private pickTime(selected: Date): void {
    this.getUIContext().showTimePickerDialog({ selected: selected, useMilitaryTime: true,
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onAccept: (result: TimePickerResult) => {
        const value = this.wallDate();
        if (value.getHours() !== (result.hour ?? 0) || value.getMinutes() !== (result.minute ?? 0)) {
          value.setHours(result.hour ?? 0, result.minute ?? 0, 0, 0);
          this.dateEdited = true; this.occurredAtMs = value.getTime();
        }
        this.occurredAtLabel = this.dateLabel();
      },
      onDidDisappear: () => { this.focusAmountAfterFrame(); }
    });
  }

  @Builder
  private transferAccountSide(outgoing: boolean) {
    Column({ space: 10 }) {
      Row() {
        Text(outgoing ? $r('app.string.detail_9') : $r('app.string.detail_10')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
          .id(outgoing ? 'expense-account-label' : 'expense-to-account-label')
      }.width('100%').constraintSize({ minHeight: 32 }).alignItems(VerticalAlign.Center)
      Row({ space: 8 }) {
        // Read selection state here instead of passing a captured ID through a Builder.
        if (this.accountProfiles.find((item: AccountProfile) => item.id === (outgoing ? this.accountId : this.toAccountId)) !== undefined) {
          AccountAvatar({
            iconKey: this.accountProfiles.find((item: AccountProfile) => item.id === (outgoing ? this.accountId : this.toAccountId))!.iconKey,
            brandColor: this.accountProfiles.find((item: AccountProfile) => item.id === (outgoing ? this.accountId : this.toAccountId))!.brandColor,
            iconVariant: this.accountProfiles.find((item: AccountProfile) => item.id === (outgoing ? this.accountId : this.toAccountId))!.iconVariant,
            diameter: 18 }).flexShrink(0)
        }
        Text(this.transferSideLabel(outgoing))
          .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
          .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .id(outgoing ? 'expense-account-value' : 'expense-to-account-value')
        Image($r('app.media.lucide_chevron_down1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
      }.width('100%').constraintSize({ minHeight: 28 })
    }.layoutWeight(1).alignItems(HorizontalAlign.Start).constraintSize({ minHeight: 64 })
      .id(outgoing ? 'transfer-account-from' : 'transfer-account-to')
      .onClick(() => { this.optionKind = outgoing ? 1 : 2; this.showOptions = true; })
  }

  @Builder
  private attachmentSection() {
    Column({ space: 12 }) {
      Row() {
        Text($r('app.string.detail_11')).fontSize('14fp').fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_secondary'))
        Blank()
        Text(`${this.imageAttachments().length} / 9`).fontSize('12fp').fontWeight(FontWeight.Regular)
          .fontColor($r('app.color.xq_font_tertiary'))
      }.width('100%').constraintSize({ minHeight: 32 }).alignItems(VerticalAlign.Center)
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.imageAttachments(), (attachment: ExpenseImageAttachment) => {
          Stack({ alignContent: Alignment.TopEnd }) {
            if (attachment.mimeType === 'application/pdf') {
              Column({ space: 4 }) {
                Image($r('app.media.attachment_pdf_icon')).width(42).height(42).draggable(false)
                Text(attachmentSizeLabel(attachment.bytes)).fontSize('10fp').fontColor($r('app.color.xq_font_tertiary'))
              }.width('100%').height('100%').justifyContent(FlexAlign.Center)
                .accessibilityText($r('app.string.attachment_pdf_tile'))
            } else {
              Image('file://' + attachment.filePath).width('100%').height('100%').draggable(false)
                .objectFit(ImageFit.Cover).backgroundColor($r('app.color.xq_app_surface_page'))
                .accessibilityText($r('app.string.editor_70'))
            }
            Button({ type: ButtonType.Circle }) {
              Image($r('app.media.lucide_x1')).width(14).height(14).fillColor(Color.White).draggable(false)
            }.width(24).height(24).padding(0).backgroundColor('#99000000').margin(4)
              .enabled(!this.attachmentBusy && !this.saving && !this.saved && !this.conflicted)
              .accessibilityText($r('app.string.editor_71')).onClick(() => { this.removeAttachment(attachment.sha256); })
          }.width(84).height(84).borderRadius(8).clip(true).margin({ right: 10, bottom: 10 })
            .backgroundColor($r('app.color.xq_app_surface_page'))
        }, (attachment: ExpenseImageAttachment) => attachment.sha256)
        if (this.attachments.length < 9) {
          AttachmentAddButton({ fieldId: 'expense-attachment-add', busy: this.attachmentBusy,
            canAdd: !this.saving && !this.saved && !this.conflicted, onAdd: () => { this.chooseImages(); } })
            .margin({ right: 10, bottom: 10 })
        }
      }.width('100%').id('expense-attachment-list')
      if (this.errorText.length > 0 && this.errorField === ExpenseErrorField.Attachments) { this.errorMessage() }
    }.width('100%').id('expense-attachment-card')
  }

  @Builder
  private supplementaryCard() {
    Column({ space: 12 }) {
      Column({ space: 8 }) {
        Row() {
          Text($r('app.string.acctedit_24')).fontSize('14fp').fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_secondary'))
            .width('100%')
        }.width('100%').constraintSize({ minHeight: 32 }).alignItems(VerticalAlign.Center)
        TextArea({ text: this.note, placeholder: $r('app.string.editor_74') }).id('expense-note').height(112).width('100%')
          .fontSize('14fp').fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_primary'))
          .placeholderFont({ size: '14fp', weight: FontWeight.Regular })
          .placeholderColor($r('app.color.xq_font_secondary'))
          .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12).padding(12)
          .border({ width: 1, color: this.focusedFormField === 'note' ? $r('app.color.xq_brand') : $r('app.color.xq_exchange_form_border') })
          .caretColor($r('app.color.xq_brand')).enabled(!this.saving && !this.saved && !this.conflicted).maxLength(500)
          .onFocus(() => { this.keyboardVisible = false; this.focusedFormField = 'note'; })
          .onBlur(() => { if (this.focusedFormField === 'note') { this.focusedFormField = ''; } })
          .onEditChange((editing: boolean) => { this.noteEditing = editing; })
          .onChange((value: string) => { this.note = value; })
      }.width('100%').alignItems(HorizontalAlign.Start)
      this.tagSelector()
      Divider().color($r('app.color.xq_comp_background_tertiary'))
      this.attachmentSection()
    }.padding({ left: 16, right: 16, top: 12, bottom: 12 }).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('expense-supplementary-card')
  }

  @Builder
  private form() {
    Column({ space: 12 }) {
      this.fxCard()
      if (this.isTransfer) {
        Row() {
          Text($r('app.string.editor_75')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
          Blank()
          Text(transferPurposeLabel(this.transferPurpose)).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
          Image($r('app.media.lucide_chevron_down1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
        }.constraintSize({ minHeight: 56 }).padding({ left: 16, right: 16, top: 12, bottom: 12 }).width('100%').borderRadius(16)
          .backgroundColor($r('app.color.xq_app_surface_card')).id('transfer-purpose')
          .onClick(() => { this.optionKind = 3; this.showOptions = true; })
        Column({ space: 4 }) {
          Row({ space: 12 }) {
            this.transferAccountSide(true)
            Button({ type: ButtonType.Circle }) {
              Image($r('app.media.lucide_arrow_left_right1')).width(22).height(22).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
            }.width(44).height(44).padding(0).backgroundColor(Color.Transparent)
              .enabled(!this.saving && !this.saved && !this.conflicted && !this.omitTransferFrom && !this.omitTransferTo).id('transfer-swap-accounts')
              .accessibilityText($r('app.string.editor_76')).onClick(() => {
                if (this.isRepayment() && this.accounts.find((item: LedgerAccount) => item.id === this.accountId)?.kind !== 'liability') {
                  this.showError(ExpenseErrorField.Accounts, I18nText.get($r('app.string.editor_77'))); return;
                }
                const previous = this.accountId; this.accountId = this.toAccountId; this.toAccountId = previous;
                this.clearFieldError(ExpenseErrorField.Accounts);
              })
            this.transferAccountSide(false)
          }.width('100%')
          if (this.errorText.length > 0 && this.errorField === ExpenseErrorField.Accounts) { this.errorMessage() }
          Text(canOmitTransferAccount(this.transferPurpose, true) || canOmitTransferAccount(this.transferPurpose, false) ?
            $r('app.string.transfer_partial_summary') : $r('app.string.editor_79'))
            .fontSize('12fp').fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_secondary'))
            .width('100%').textAlign(TextAlign.Start).margin({ top: 4 }).id('transfer-accounts-help')
        }.padding({ left: 16, right: 16, top: 12, bottom: 12 }).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
          .id('transfer-accounts-card')
      }
      Column() {
        if (!this.isTransfer) {
          // Direct state binding keeps account changes visible after the Sheet closes.
          Row({ space: 12 }) {
            Text(this.isIncome ? $r('app.string.editor_80') : $r('app.string.editor_81')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
              .id('expense-account-label')
            Blank()
            Row({ space: 6 }) {
              if (this.accountProfiles.find((item: AccountProfile) => item.id === this.accountId) !== undefined) {
                AccountAvatar({ iconKey: this.accountProfiles.find((item: AccountProfile) => item.id === this.accountId)!.iconKey,
                  brandColor: this.accountProfiles.find((item: AccountProfile) => item.id === this.accountId)!.brandColor,
                  iconVariant: this.accountProfiles.find((item: AccountProfile) => item.id === this.accountId)!.iconVariant,
                  diameter: 18 }).flexShrink(0)
              }
              Text(this.accounts.find((item: LedgerAccount) => item.id === this.accountId)?.name || (this.prepaidMode() ? $r('app.string.editor_82') : $r('app.string.detail_8')))
                .fontSize('14fp').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .fontColor($r('app.color.xq_font_primary')).flexShrink(1).id('expense-account-value')
            }.constraintSize({ maxWidth: '70%' }).alignItems(VerticalAlign.Center)
            Image($r('app.media.lucide_chevron_down1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
          }.constraintSize({ minHeight: 44 }).width('100%').alignItems(VerticalAlign.Center).onClick(() => { this.optionKind = 1; this.showOptions = true; })
          if (this.errorText.length > 0 && this.errorField === ExpenseErrorField.Accounts) {
            this.errorMessage()
          }
          Divider().color($r('app.color.xq_comp_background_tertiary'))
        }
        Row({ space: 10 }) {
          Text($r('app.string.detail_38')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
          Blank()
          Text(this.occurredAtLabel).fontSize('14fp').maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.xq_font_primary'))
            .constraintSize({ maxWidth: '70%' }).id('expense-date-value')
          Image($r('app.media.lucide_chevron_down1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
        }.constraintSize({ minHeight: 44 }).width('100%').alignItems(VerticalAlign.Center).onClick(() => { this.pickDate(); })
      }.padding({ left: 16, right: 16, top: 12, bottom: 12 }).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      Column() {
        Row({ space: 12 }) {
          Text($r('app.string.detail_35')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
          TextInput({ text: this.merchantName, placeholder: $r('app.string.editor_83') }).height(48).layoutWeight(1)
            .id('expense-merchant').accessibilityText($r('app.string.detail_35')).fontSize('14fp')
            .fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_primary'))
            .placeholderFont({ size: '14fp', weight: FontWeight.Regular })
            .placeholderColor($r('app.color.xq_font_secondary'))
            .caretColor($r('app.color.xq_brand'))
            .padding({ left: 14, right: 14 }).backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
            .border({ width: 1, color: this.focusedFormField === 'merchant' ? $r('app.color.xq_brand') : $r('app.color.xq_app_divider_subtle') })
            .enabled(!this.saving && !this.saved && !this.conflicted)
            .onFocus(() => { this.keyboardVisible = false; this.focusedFormField = 'merchant'; })
            .onBlur(() => { if (this.focusedFormField === 'merchant') { this.focusedFormField = ''; } })
            .onEditChange((editing: boolean) => { this.noteEditing = editing; })
            .onChange((value: string) => { this.merchantName = value; })
            .onSubmit(() => { this.focusAmountAfterFrame(); })
        }.width('100%').padding({ top: 8, bottom: 8 })
        Divider().color($r('app.color.xq_comp_background_tertiary'))
        Row({ space: 12 }) {
          Text($r('app.string.detail_36')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
          TextInput({ text: this.addressText, placeholder: $r('app.string.editor_84') }).height(48).layoutWeight(1)
            .id('expense-address').accessibilityText($r('app.string.detail_36')).fontSize('14fp')
            .fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_primary'))
            .placeholderFont({ size: '14fp', weight: FontWeight.Regular })
            .placeholderColor($r('app.color.xq_font_secondary'))
            .caretColor($r('app.color.xq_brand'))
            .padding({ left: 14, right: 14 }).backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
            .border({ width: 1, color: this.focusedFormField === 'address' ? $r('app.color.xq_brand') : $r('app.color.xq_app_divider_subtle') })
            .enabled(!this.saving && !this.saved && !this.conflicted)
            .onFocus(() => { this.keyboardVisible = false; this.focusedFormField = 'address'; })
            .onBlur(() => { if (this.focusedFormField === 'address') { this.focusedFormField = ''; } })
            .onEditChange((editing: boolean) => { this.noteEditing = editing; })
            .onChange((value: string) => { this.changeAddress(value); })
            .onSubmit(() => { this.focusAmountAfterFrame(); })
          Button(this.mapBusy ? $r('app.string.map_9') : $r('app.string.editor_85'), { type: ButtonType.Capsule })
            .height(28).fontSize('12fp').fontWeight(FontWeight.Medium).padding({ left: 10, right: 10 })
            .fontColor($r('app.color.xq_font_emphasize')).backgroundColor(Color.Transparent)
            .enabled(!this.mapBusy && !this.attachmentBusy && !this.saving && !this.saved && !this.conflicted)
            .id('expense-map-location').onClick(() => { this.chooseMapLocation(); })
        }.width('100%').padding({ top: 8, bottom: 8 })
      }.padding({ left: 16, right: 16, top: 12, bottom: 12 }).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      if (!this.isIncome && !this.isTransfer) { this.spendingNatureSelector() }
      if (!this.isIncome && !this.isTransfer) {
        Column({ space: 12 }) {
          this.prepaidMarker()
          if (this.editingEntry === undefined) {
            Divider().color($r('app.color.xq_app_surface_page'))
          }
          Row() {
            Text($r('app.string.editor_86')).fontSize('14fp').fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_secondary'))
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.reimbursementPending })
              .selectedColor($r('app.color.xq_brand'))
              .enabled(!this.saving && !this.saved && !this.conflicted)
              .onChange((value: boolean) => {
                this.reimbursementPending = value;
                if (value) { this.prepaid = false; }
                this.errorText = '';
              })
              .id('expense-reimbursement-pending')
          }.width('100%').constraintSize({ minHeight: 32 }).alignItems(VerticalAlign.Center)
          if (this.reimbursementPending) {
            Column({ space: 8 }) {
              Text($r('app.string.editor_113')).fontSize('14fp').fontWeight(FontWeight.Regular)
                .fontColor($r('app.color.xq_font_secondary')).width('100%')
              TextInput({ text: this.expectedReimbursementText, placeholder: $r('app.string.editor_114'), controller: this.reimbursementController })
                .height(48).fontSize('14fp').fontWeight(FontWeight.Regular).placeholderFont({ size: '14fp', weight: FontWeight.Regular })
                .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_secondary'))
                .maxLength(24).caretColor($r('app.color.xq_brand'))
                .enabled(!this.saving && !this.saved && !this.conflicted)
                .padding({ left: 14, right: 14 }).backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
                .border({ width: 1, color: this.focusedFormField === 'expectedReimbursement' ? $r('app.color.xq_brand') : $r('app.color.xq_app_divider_subtle') })
                .copyOption(CopyOptions.None).selectionMenuHidden(true)
                .customKeyboard(this.reimbursementKeypad(), { supportAvoidance: true })
                .onWillInsert((value: InsertValue): boolean => {
                  for (const character of value.insertValue) { this.pressExpectedReimbursement(character); }
                  return false;
                })
                .onWillDelete((): boolean => { this.pressExpectedReimbursement('⌫'); return false; })
                .onFocus(() => { this.keyboardVisible = false; this.focusedFormField = 'expectedReimbursement'; })
                .onBlur(() => { if (this.focusedFormField === 'expectedReimbursement') { this.focusedFormField = ''; } })
                .onEditChange((editing: boolean) => { this.noteEditing = editing; })
                .id('expense-expected-reimbursement')
              if (this.errorText.length > 0 && this.errorField === ExpenseErrorField.ExpectedReimbursement) {
                this.errorMessage()
              }
            }.width('100%').alignItems(HorizontalAlign.Start)
              .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -6 })))
          }
        }.padding({ left: 16, right: 16, top: 12, bottom: 12 }).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      }
      if (this.isTransfer) {
        Row() {
          Text($r('app.string.editor_87')).fontSize('14fp').fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_secondary'))
          Blank()
          Toggle({ type: ToggleType.Switch, isOn: this.feeBudget }).selectedColor($r('app.color.xq_brand'))
            .onChange((value: boolean) => { this.feeBudget = value; }).id('transfer-fee-budget')
        }.constraintSize({ minHeight: 56 }).alignItems(VerticalAlign.Center)
          .padding({ left: 16, right: 16, top: 12, bottom: 12 }).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      }
      if (this.prepaidMode()) { this.prepaidRules() } else { this.rules() }
      this.supplementaryCard()
      if (this.shareAvailable()) {
        Column() {
          Button({ type: ButtonType.Normal }) {
            Row({ space: 8 }) {
              Image(this.shareActive ? $r('app.media.lucide_users1') : $r('app.media.lucide_user_round_plus1'))
                .width(18).height(18).flexShrink(0).draggable(false)
                .fillColor(this.shareActive ? $r('app.color.xq_icon_secondary') : $r('app.color.xq_font_emphasize'))
              Text(this.shareEntryLabel())
                .fontSize('14fp').fontWeight(FontWeight.Medium).layoutWeight(1).textAlign(TextAlign.Start)
                .fontColor(this.shareActive ? $r('app.color.xq_font_primary') : $r('app.color.xq_font_emphasize'))
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.shareActive) {
                Text(this.shareMemberCount()).fontSize('13fp').fontColor($r('app.color.xq_font_secondary'))
                  .maxLines(2).textAlign(TextAlign.End).constraintSize({ maxWidth: '45%' })
              }
              Image($r('app.media.lucide_chevron_right1')).width(14).height(14).flexShrink(0).draggable(false)
                .fillColor($r('app.color.xq_icon_tertiary'))
            }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 }).alignItems(VerticalAlign.Center)
          }.width('100%').constraintSize({ minHeight: 56 }).padding(0).borderRadius(16)
            .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_card'))
            .enabled(!this.saving && !this.saved && !this.conflicted)
            .accessibilityText(this.shareActive ? this.shareEntryLabel() + ' · ' + this.shareMemberCount() : this.shareEntryLabel())
            .id(this.shareActive ? 'expense-share-summary' : 'expense-share-entry').onClick(() => { this.openShare(); })
        }.width('100%').id('expense-share-card')
      }
      if (!this.isIncome && !this.isTransfer) {
        Column({ space: 0 }) {
          Row() {
            Text($r('app.string.voucher_1')).fontSize('14fp').fontWeight(FontWeight.Regular)
              .fontColor($r('app.color.xq_font_secondary'))
          }.width('100%').constraintSize({ minHeight: 32 }).alignItems(VerticalAlign.Center).id('expense-voucher-title')
          Row({ space: 10 }) {
            Text($r('app.string.voucher_form_type')).fontSize('14fp').fontWeight(FontWeight.Regular)
              .fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
            Text(voucherTypeResource(this.voucherType)).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
            Image($r('app.media.lucide_chevron_down1')).width(14).height(14)
              .fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
          }.width('100%').constraintSize({ minHeight: 48 }).alignItems(VerticalAlign.Center)
            .id('expense-voucher-type').onClick(() => { this.pickVoucherType(); })
          Divider().color($r('app.color.xq_comp_background_tertiary'))
          Row({ space: 12 }) {
            Text($r('app.string.voucher_form_number')).fontSize('14fp').fontWeight(FontWeight.Regular)
              .fontColor($r('app.color.xq_font_secondary'))
            TextInput({ text: this.voucherNumber, placeholder: $r('app.string.voucher_8') }).height(48).layoutWeight(1)
              .id('expense-voucher-number').accessibilityText($r('app.string.voucher_3')).fontSize('14fp')
              .fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_primary'))
              .placeholderFont({ size: '14fp', weight: FontWeight.Regular })
              .placeholderColor($r('app.color.xq_font_secondary'))
              .caretColor($r('app.color.xq_brand'))
              .padding({ left: 14, right: 14 }).backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
              .border({ width: 1, color: this.focusedFormField === 'voucherNumber' ? $r('app.color.xq_brand') : $r('app.color.xq_app_divider_subtle') })
              .enabled(!this.saving && !this.saved && !this.conflicted)
              .maxLength(100)
              .onFocus(() => { this.keyboardVisible = false; this.focusedFormField = 'voucherNumber'; })
              .onBlur(() => { if (this.focusedFormField === 'voucherNumber') { this.focusedFormField = ''; } })
              .onEditChange((editing: boolean) => { this.noteEditing = editing; })
              .onChange((value: string) => { this.voucherNumber = value; })
          }.width('100%').padding({ top: 8, bottom: 8 }).alignItems(VerticalAlign.Center)
          if (this.pdfAttachments().length > 0 || this.attachments.length < 9) {
            Divider().color($r('app.color.xq_comp_background_tertiary'))
            Text($r('app.string.voucher_form_attachments')).fontSize('14fp').fontWeight(FontWeight.Regular)
              .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ top: 12 })
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.pdfAttachments(), (attachment: ExpenseImageAttachment) => {
                Stack({ alignContent: Alignment.TopEnd }) {
                  Column({ space: 4 }) {
                    Image($r('app.media.attachment_pdf_icon')).width(42).height(42).draggable(false)
                    Text(attachmentSizeLabel(attachment.bytes)).fontSize('10fp').fontColor($r('app.color.xq_font_tertiary'))
                  }.width('100%').height('100%').justifyContent(FlexAlign.Center)
                    .accessibilityText($r('app.string.attachment_pdf_tile'))
                  Button({ type: ButtonType.Circle }) {
                    Image($r('app.media.lucide_x1')).width(14).height(14).fillColor(Color.White).draggable(false)
                  }.width(24).height(24).padding(0).backgroundColor('#99000000').margin(4)
                    .enabled(!this.attachmentBusy && !this.saving && !this.saved && !this.conflicted)
                    .accessibilityText($r('app.string.editor_71')).onClick(() => { this.removeAttachment(attachment.sha256); })
                }.width(84).height(84).borderRadius(8).clip(true).margin({ right: 10, bottom: 10 })
                  .backgroundColor($r('app.color.xq_app_surface_page'))
              }, (attachment: ExpenseImageAttachment) => attachment.sha256)
              if (this.attachments.length < 9) {
                AttachmentAddButton({ fieldId: 'expense-voucher-add-pdf', busy: this.attachmentBusy,
                  canAdd: !this.saving && !this.saved && !this.conflicted,
                  label: $r('app.string.attachment_add_pdf'), icon: $r('app.media.lucide_file_text1'),
                  onAdd: () => { this.chooseDocuments(); } })
                  .margin({ right: 10, bottom: 10 })
              }
            }.width('100%').padding({ top: 12 })
          }
        }.padding({ left: 16, right: 16, top: 12, bottom: 12 }).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
          .id('expense-voucher-card')
      }
    }.width('100%').padding({ bottom: 24 })
  }

  private accountOptions(): LedgerAccount[] {
    return this.accounts.filter((item: LedgerAccount) =>
      (!this.isTransfer || this.optionKind !== 2 || !this.isRepayment() || item.kind === 'liability') &&
      (!this.isTransfer || item.id !== (this.optionKind === 2 ? this.accountId : this.toAccountId)));
  }

  private isAccountOptionSelected(id: string): boolean {
    if (this.isTransfer && !id) { return this.optionKind === 2 ? this.omitTransferTo : this.omitTransferFrom; }
    return (this.optionKind === 2 ? this.toAccountId : this.accountId) === id;
  }

  private accountCardProfile(id: string): AccountProfile | undefined {
    return this.accountProfiles.find((item: AccountProfile) => item.id === id);
  }

  private coloredAccountCard(id: string): boolean {
    const profile = this.accountCardProfile(id);
    return profile !== undefined && profile.iconVariant !== 'color';
  }

  private accountCardBalance(id: string): string {
    const profile = this.accountCardProfile(id);
    if (profile === undefined) { return I18nText.get($r('app.string.editor_88')); }
    const balance = Money.fromMinorText(profile.balanceMinor, currencyUnit(profile.currencyId));
    const parts = (balance.minor < BigInt(0) ? balance.negate() : balance).toDecimalString().split('.');
    return (balance.minor < BigInt(0) ? '−' : '') + parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, ',') + (parts.length > 1 ? '.' + parts[1] : '') + ' ' + profile.currencyId;
  }

  @Builder
  private accountOption(id: string, name: string) {
    Button({ type: ButtonType.Normal }) {
      Stack({ alignContent: Alignment.End }) {
        Row({ space: 10 }) {
          if (id.length === 0) {
            Image($r('app.media.lucide_wallet1')).width(30).height(30).draggable(false)
              .fillColor($r('app.color.xq_icon_secondary'))
          } else if (this.coloredAccountCard(id)) {
            Image(accountIcon(this.accountCardProfile(id)?.iconKey || 'bank_card')).width(32).height(32).draggable(false)
              .fillColor(Color.White)
          } else {
            AccountAvatar({ iconKey: this.accountCardProfile(id)?.iconKey || 'bank_card',
              brandColor: this.accountCardProfile(id)?.brandColor || '#5378B8', iconVariant: 'color', diameter: 44 })
          }
          Column({ space: 4 }) {
            Text(name).fontSize('14fp').fontWeight(FontWeight.Medium)
              .fontColor(this.coloredAccountCard(id) ? Color.White : $r('app.color.xq_font_primary'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%').textAlign(TextAlign.Start)
            if (id.length > 0) {
              Text(this.accountCardBalance(id)).fontSize('12fp').fontWeight(FontWeight.Regular)
                .fontColor(this.coloredAccountCard(id) ? '#E6FFFFFF' : $r('app.color.xq_font_secondary'))
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%').textAlign(TextAlign.Start)
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        }.width('100%').height('100%').padding({ left: 16, right: 48 })
        if (this.isAccountOptionSelected(id)) {
          Row() {
            Image($r('app.media.lucide_check1')).width(14).height(14).fillColor('#202124').draggable(false)
          }.width(20).height(20).justifyContent(FlexAlign.Center).borderRadius(10)
            .backgroundColor(Color.White).border({ width: 1, color: '#D9DDE3' }).margin({ right: 16 })
        }
      }.width('100%').height('100%')
    }.height(72).width('100%').padding(0).borderRadius(14)
      .backgroundColor(this.coloredAccountCard(id) ? (this.accountCardProfile(id)?.brandColor || '#5378B8') :
        id.length === 0 ? $r('app.color.xq_exchange_currency_card_background') : $r('app.color.xq_app_surface_card'))
      .enabled(!this.saving && !this.saved && !this.conflicted)
      .accessibilityText(name + (id.length > 0 ? '，' + this.accountCardBalance(id) : ''))
      .accessibilityDescription(this.isAccountOptionSelected(id) ? $r('app.string.catmgmt_29') : $r('app.string.catmgmt_30'))
      .id('expense-account-option-' + (id || 'none'))
      .onClick(() => {
        this.selectLedgerAccount(id, this.optionKind === 2);
        this.clearFieldError(ExpenseErrorField.Accounts);
        this.showOptions = false;
      })
  }

  private optionSheetOptions(): SheetOptions {
    const options: SheetOptions = { height: this.optionKind === 0 ? 340 : 440, showClose: false,
      onAppear: () => { if (this.optionKind !== 0) { this.measureCurrencyBottomInset(); } },
      onDisappear: () => { this.focusAmountAfterFrame(); } };
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.sheetMaterial !== undefined) {
        applyPopupMaterial(options, this.sheetMaterial);
      } else {
        options.backgroundColor = $r('app.color.xq_app_surface_card');
      }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_card');
    }
    return options;
  }

  private splitSheetOptions(): SheetOptions {
    const options: SheetOptions = { height: '100%', showClose: false,
      onDisappear: () => { this.splitRowEditing = -1; } };
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.sheetMaterial !== undefined) {
        applyPopupMaterial(options, this.sheetMaterial);
      } else {
        options.backgroundColor = $r('app.color.xq_app_surface_page');
      }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_page');
    }
    return options;
  }

  @Builder
  private splitLineRow(index: number) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Row({ space: 6 }) {
          Text(this.splitCategoryIds[index].length > 0 ? this.categoryName(this.splitCategoryIds[index]) : I18nText.get($r('app.string.editor_41')))
            .fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Image($r('app.media.lucide_chevron_down1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
        }.constraintSize({ minWidth: 96 }).height(44).padding({ left: 12, right: 12 })
          .backgroundColor($r('app.color.xq_exchange_form_field_background'))
          .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
          .onClick(() => {
            this.splitRowEditing = index;
            this.parentId = '';
            this.optionKind = 0;
            this.showOptions = true;
          }).id('expense-split-line-category-' + index)
        TextInput({ text: this.splitAmountTexts[index], controller: this.splitControllerAt(index) }).fontSize('16fp')
          .height(44).width(116).padding({ left: 12, right: 12 }).textAlign(TextAlign.End)
          .caretColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_primary'))
          .backgroundColor($r('app.color.xq_exchange_form_field_background'))
          .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
          .copyOption(CopyOptions.None).selectionMenuHidden(true)
          .customKeyboard(this.splitAmountKeypad(index), { supportAvoidance: true })
          .onWillInsert((value: InsertValue): boolean => {
            for (const character of value.insertValue) { this.pressSplitAmount(index, character); }
            return false;
          })
          .onWillDelete((): boolean => { this.pressSplitAmount(index, '⌫'); return false; })
          .id('expense-split-line-amount-' + index)
        Image($r('app.media.lucide_x1')).width(18).height(18).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
          .onClick(() => { this.removeSplitLine(index); }).id('expense-split-line-remove-' + index)
      }.width('100%').alignItems(VerticalAlign.Center)
      TextInput({ text: this.splitNoteTexts[index], placeholder: $r('app.string.split_line_note_label') })
        .fontSize('13fp').placeholderFont({ size: '13fp' }).height(40).padding({ left: 12, right: 12 })
        .caretColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_primary'))
        .placeholderColor($r('app.color.xq_font_secondary'))
        .backgroundColor($r('app.color.xq_exchange_form_field_background'))
        .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
        .onChange((value: string) => { this.splitNoteTexts[index] = value; })
        .id('expense-split-line-note-' + index)
    }.width('100%').padding(12).borderRadius(14)
      .backgroundColor($r('app.color.xq_app_surface_card'))
      .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
  }

  @Builder
  private splitSheet() {
    HdsNavigation() {
      Scroll(this.splitScroller) {
        Column({ space: 12 }) {
          Row() {
            Text($r('app.string.split_paid_label')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
            Blank()
            Text(currencyDefinition(this.currencyCode).symbol +
              Money.fromMinorText(this.splitPaidMinor().toString(), this.amountCurrency()).toDecimalString())
              .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
              .id('expense-split-paid')
          }.width('100%')
          ForEach(this.splitCategoryIds, (categoryId: string, index: number) => {
            this.splitLineRow(index)
          }, (categoryId: string, index: number) => index + '-' + categoryId)
          if (this.splitCategoryIds.length < MAX_EXPENSE_LINES) {
            Row({ space: 6 }) {
              Image($r('app.media.lucide_plus1')).width(16).height(16).fillColor($r('app.color.xq_font_emphasize')).draggable(false)
              Text($r('app.string.split_add_line')).fontSize('14fp').fontColor($r('app.color.xq_font_emphasize'))
            }.height(44).justifyContent(FlexAlign.Center).width('100%').borderRadius(12)
              .onClick(() => { this.addSplitLine(); }).id('expense-split-add')
          }
          Row({ space: 12 }) {
            Column({ space: 2 }) {
              Text($r('app.string.split_allocated_label')).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
              Text(currencyDefinition(this.currencyCode).symbol +
                Money.fromMinorText(this.splitAllocatedMinor().toString(), this.amountCurrency()).toDecimalString())
                .fontSize('16fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            if (this.splitRemainingMinor() >= BigInt(0)) {
              Column({ space: 2 }) {
                Text($r('app.string.split_unallocated_label')).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
                Text(currencyDefinition(this.currencyCode).symbol +
                  Money.fromMinorText(this.splitRemainingMinor().toString(), this.amountCurrency()).toDecimalString())
                  .fontSize('16fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_emphasize'))
              }.alignItems(HorizontalAlign.End)
            } else {
              Column({ space: 2 }) {
                Text($r('app.string.split_over_label')).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
                Text(currencyDefinition(this.currencyCode).symbol +
                  Money.fromMinorText((this.splitAllocatedMinor() - this.splitPaidMinor()).toString(), this.amountCurrency()).toDecimalString())
                  .fontSize('16fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_warning'))
              }.alignItems(HorizontalAlign.End)
            }
          }.width('100%').padding({ left: 4, right: 4 }).id('expense-split-summary-row')
          if (this.splitHint().length > 0) {
            Text(this.splitHint()).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
          }
          if (this.splitError.length > 0) {
            Text(this.splitError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
          }
          Button($r('app.string.split_done'), { type: ButtonType.Capsule }).height(44).width('100%')
            .fontSize('15fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
            .enabled(this.splitLineValid())
            .onClick(() => { this.applySplit(); }).id('expense-split-done')
        }.width('100%').padding({ left: 16, right: 16, top: 4, bottom: 16 + this.currencyBottomInset })
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.split_title') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showSplit = false; }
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
      .bindToScrollable([this.splitScroller])
  }

  private shareSheetOptions(): SheetOptions {
    const options: SheetOptions = { height: '100%', showClose: false };
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.sheetMaterial !== undefined) {
        applyPopupMaterial(options, this.sheetMaterial);
      } else {
        options.backgroundColor = $r('app.color.xq_app_surface_page');
      }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_page');
    }
    return options;
  }

  private splitControllerAt(index: number): TextInputController {
    while (this.splitInputControllers.length <= index) { this.splitInputControllers.push(new TextInputController()); }
    return this.splitInputControllers[index];
  }

  private shareControllerAt(index: number): TextInputController {
    while (this.shareInputControllers.length <= index) { this.shareInputControllers.push(new TextInputController()); }
    return this.shareInputControllers[index];
  }

  private amountTextReady(text: string): boolean {
    try { ExpenseAmountInput.nonnegative(text.length > 0 ? text : '0', this.amountCurrency()); return true; } catch (_) { return false; }
  }

  private pressExpectedReimbursement(key: string): void {
    if (key === '保存') { this.reimbursementController.stopEditing(); return; }
    const next = ExpenseAmountInput.appendDecimal(this.expectedReimbursementText, key, this.amountCurrency().scale);
    if (next !== this.expectedReimbursementText) {
      this.expectedReimbursementText = next;
      this.clearFieldError(ExpenseErrorField.ExpectedReimbursement);
    }
  }

  private pressSplitAmount(index: number, key: string): void {
    if (key === '保存') { this.splitControllerAt(index).stopEditing(); return; }
    const next = ExpenseAmountInput.appendDecimal(this.splitAmountTexts[index], key, this.amountCurrency().scale);
    if (next !== this.splitAmountTexts[index]) { this.splitAmountTexts[index] = next; this.splitError = ''; }
  }

  private pressShareAmount(index: number, key: string): void {
    if (key === '保存') { this.shareControllerAt(index).stopEditing(); return; }
    const next = ExpenseAmountInput.appendDecimal(this.shareAmountTexts[index], key, this.amountCurrency().scale);
    if (next !== this.shareAmountTexts[index]) { this.shareAmountTexts[index] = next; this.shareError = ''; }
  }

  @Builder
  private reimbursementKeypad() {
    AmountKeyboard({ prefix: 'expense-expected-reimbursement', disabled: this.saving || this.saved || this.conflicted,
      canSubmit: this.amountTextReady(this.expectedReimbursementText),
      onDismiss: () => { this.reimbursementController.stopEditing(); },
      onKey: (key: string) => { this.pressExpectedReimbursement(key); } })
  }

  @Builder
  private splitAmountKeypad(index: number) {
    AmountKeyboard({ prefix: 'expense-split-line-amount-' + index,
      canSubmit: this.amountTextReady(this.splitAmountTexts[index]),
      onDismiss: () => { this.splitControllerAt(index).stopEditing(); },
      onKey: (key: string) => { this.pressSplitAmount(index, key); } })
  }

  @Builder
  private shareAmountKeypad(index: number) {
    AmountKeyboard({ prefix: 'expense-share-amount-' + index, disabled: this.shareEvenMode,
      canSubmit: this.amountTextReady(this.shareAmountTexts[index]),
      onDismiss: () => { this.shareControllerAt(index).stopEditing(); },
      onKey: (key: string) => { this.pressShareAmount(index, key); } })
  }

  @Builder
  private shareModeChip(label: Resource, even: boolean) {
    Button(label, { type: ButtonType.Capsule }).height(32).padding({ left: 16, right: 16 })
      .fontSize('13fp').fontWeight(FontWeight.Medium)
      .fontColor(this.shareEvenMode === even ? $r('app.color.xq_font_on_primary') : $r('app.color.xq_font_secondary'))
      .backgroundColor(this.shareEvenMode === even ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_keyboard'))
      .accessibilityText(label)
      .onClick(() => {
        if (even) {
          if (!this.shareEvenMode) { this.shareEvenMode = true; this.applyEvenShare(); this.shareError = ''; }
        } else if (this.shareEvenMode) { this.shareEvenMode = false; this.shareError = ''; }
      })
  }

  @Builder
  private shareMemberRow(index: number) {
    Row({ space: 8 }) {
      TextInput({ text: index === 0 ? this.shareSelfName() : this.shareNames[index],
        placeholder: $r('app.string.share_member_name_placeholder') })
        .fontSize('14fp').placeholderFont({ size: '14fp' }).height(44).layoutWeight(1).padding({ left: 12, right: 12 })
        .caretColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_primary'))
        .placeholderColor($r('app.color.xq_font_secondary'))
        .backgroundColor($r('app.color.xq_exchange_form_field_background'))
        .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
        .maxLength(40).enabled(index !== 0)
        .onChange((value: string) => {
          if (index > 0) { this.shareNames[index] = value; this.shareError = ''; }
        })
        .id('expense-share-name-' + index)
      TextInput({ text: this.shareAmountTexts[index], controller: this.shareControllerAt(index) }).fontSize('16fp')
        .height(44).width(116).padding({ left: 12, right: 12 }).textAlign(TextAlign.End)
        .caretColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_primary'))
        .backgroundColor($r('app.color.xq_exchange_form_field_background'))
        .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
        .enabled(!this.shareEvenMode).opacity(this.shareEvenMode ? 0.7 : 1)
        .copyOption(CopyOptions.None).selectionMenuHidden(true)
        .customKeyboard(this.shareAmountKeypad(index), { supportAvoidance: true })
        .onWillInsert((value: InsertValue): boolean => {
          for (const character of value.insertValue) { this.pressShareAmount(index, character); }
          return false;
        })
        .onWillDelete((): boolean => { this.pressShareAmount(index, '⌫'); return false; })
        .id('expense-share-amount-' + index)
      if (index === 0) {
        Text($r('app.string.share_self_name')).fontSize('10fp')
          .fontColor($r('app.color.xq_font_on_primary'))
          .padding({ left: 6, right: 6, top: 2, bottom: 2 }).borderRadius(8)
          .backgroundColor($r('app.color.xq_brand'))
          .constraintSize({ minWidth: 18 }).textAlign(TextAlign.Center)
      } else {
        Row() {
          Image($r('app.media.lucide_x1')).width(18).height(18)
            .fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
        }.constraintSize({ minWidth: 18 }).justifyContent(FlexAlign.Center)
          .onClick(() => { this.removeShareMember(index); }).id('expense-share-remove-' + index)
      }
    }.width('100%').alignItems(VerticalAlign.Center)
      .padding(8).borderRadius(14)
      .backgroundColor($r('app.color.xq_app_surface_card'))
      .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
  }

  @Builder
  private shareSheet() {
    HdsNavigation() {
      Scroll(this.shareScroller) {
        Column({ space: 10 }) {
          Row() {
            Text($r('app.string.split_paid_label')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
            Blank()
            Text(currencyDefinition(this.currencyCode).symbol +
              Money.fromMinorText(this.splitPaidMinor().toString(), this.amountCurrency()).toDecimalString())
              .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
              .id('expense-share-paid')
          }.width('100%')
          Row({ space: 8 }) {
            this.shareModeChip($r('app.string.share_mode_even'), true)
            this.shareModeChip($r('app.string.share_mode_custom'), false)
          }.width('100%').id('expense-share-mode')
          ForEach(this.shareNames, (name: string, index: number) => {
            this.shareMemberRow(index)
          }, (name: string, index: number) => index + '-' + name)
          if (this.shareNames.length < MAX_SHARE_MEMBERS) {
            Row({ space: 6 }) {
              Image($r('app.media.lucide_plus1')).width(16).height(16).fillColor($r('app.color.xq_font_emphasize')).draggable(false)
              Text($r('app.string.share_add_member')).fontSize('14fp').fontColor($r('app.color.xq_font_emphasize'))
            }.height(44).justifyContent(FlexAlign.Center).width('100%').borderRadius(12)
              .onClick(() => { this.addShareMember(); }).id('expense-share-add')
          }
          Row({ space: 12 }) {
            Column({ space: 2 }) {
              Text($r('app.string.split_allocated_label')).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
              Text(currencyDefinition(this.currencyCode).symbol +
                Money.fromMinorText(this.shareAllocatedMinor().toString(), this.amountCurrency()).toDecimalString())
                .fontSize('16fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            if (this.shareRemainingMinor() >= BigInt(0)) {
              Column({ space: 2 }) {
                Text($r('app.string.split_unallocated_label')).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
                Text(currencyDefinition(this.currencyCode).symbol +
                  Money.fromMinorText(this.shareRemainingMinor().toString(), this.amountCurrency()).toDecimalString())
                  .fontSize('16fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_emphasize'))
              }.alignItems(HorizontalAlign.End)
            } else {
              Column({ space: 2 }) {
                Text($r('app.string.split_over_label')).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
                Text(currencyDefinition(this.currencyCode).symbol +
                  Money.fromMinorText((this.shareAllocatedMinor() - this.splitPaidMinor()).toString(), this.amountCurrency()).toDecimalString())
                  .fontSize('16fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_warning'))
              }.alignItems(HorizontalAlign.End)
            }
          }.width('100%').padding({ left: 4, right: 4 }).id('expense-share-summary-row')
          if (this.shareHint().length > 0) {
            Text(this.shareHint()).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
          }
          if (this.shareError.length > 0) {
            Text(this.shareError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
          }
          Button($r('app.string.split_done'), { type: ButtonType.Capsule }).height(44).width('100%')
            .fontSize('15fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
            .enabled(this.shareValid())
            .onClick(() => { this.applyShare(); }).id('expense-share-done')
        }.width('100%').padding({ left: 16, right: 16, top: 4, bottom: 16 + this.currencyBottomInset })
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.share_title') },
          menu: { value: this.shareSheetMenu() },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_warning') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_warning') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.shareScroller])
  }

  private shareSheetMenu(): HdsNavigationMenuItemOptions[] {
    const items: HdsNavigationMenuItemOptions[] = [];
    if (this.shareActive) {
      items.push({ content: {
        icon: $r('app.string.share_clear'), label: $r('app.string.share_clear'),
        type: TextStyleMode.NORMAL, componentId: 'expense-share-clear',
        action: (): void => { this.clearShare(); }
      } });
    }
    items.push({ content: {
      icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
      action: (): void => { this.showShare = false; }
    } });
    return items;
  }

  private optionSheetTitleBarContent(): TitleBarContentOptions {
    const menuItems: HdsNavigationMenuItemOptions[] = [];
    if (this.optionKind === 1 || this.optionKind === 2) {
      menuItems.push({
        content: {
          icon: $r('app.media.lucide_plus1'), label: $r('app.string.editor_91'),
          componentId: EXPENSE_OPTION_MANAGE_ID,
          isEnabled: !this.saving && !this.mapBusy && !this.attachmentBusy,
          action: (): void => { this.openManagement('accounts'); }
        }
      });
    }
    menuItems.push({
      content: {
        icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
        action: (): void => { this.showOptions = false; }
      }
    });
    return {
      title: { mainTitle: this.optionKind === 3 ? $r('app.string.editor_89') : this.optionKind === 0 ?
        (this.activeCategories().find((item: ExpenseCategory) => item.id === this.parentId)?.name || $r('app.string.editor_90')) :
        (this.isTransfer ? (this.optionKind === 2 ? $r('app.string.detail_10') : $r('app.string.detail_9')) :
        this.isIncome ? $r('app.string.editor_80') : $r('app.string.editor_81')) },
      menu: { value: menuItems },
      divider: { showType: DividerShowType.OFF }
    };
  }
  @Builder
  private optionSheet() {
    HdsNavigation() {
      if (this.optionKind === 1 || this.optionKind === 2) {
        List({ space: 8, scroller: this.accountOptionScroller }) {
          if (this.isTransfer && this.canSelectUntrackedSide(this.optionKind === 1)) {
            ListItem() { this.accountOption('', I18nText.get($r('app.string.transfer_untracked_account'))) }
          } else if (!this.isTransfer && !this.prepaidMode()) {
            ListItem() { this.accountOption('', I18nText.get($r('app.string.detail_8'))) }
          }
          ForEach(this.accountOptions(), (item: LedgerAccount) => {
            ListItem() { this.accountOption(item.id, item.name) }
          }, (item: LedgerAccount) => item.id)
          if (this.accountOptions().length === 0) {
            ListItem() {
              Text(this.prepaidMode() ? $r('app.string.editor_93') : this.isTransfer ? $r('app.string.editor_94') : $r('app.string.editor_95'))
                .fontSize('12fp').fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_secondary'))
                .padding(12).width('100%')
            }
          }
        }.width('100%').height('100%').padding({ left: 16, right: 16 })
          // Keep cards rendered behind the HDS title bar as they leave the list viewport.
          .clip(false).cachedCount(3, true)
          .contentStartOffset(12).contentEndOffset(16 + this.currencyBottomInset)
          .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
          .id('expense-account-options')
      } else {
        Column({ space: 12 }) {
          if (this.optionKind === 3) {
            Scroll(this.optionSheetScroller) {
              Column({ space: 8 }) {
                ForEach(TRANSFER_PURPOSES, (item: TransferPurpose) => {
                  Button({ type: ButtonType.Normal }) {
                    Row({ space: 12 }) {
                      Text(transferPurposeLabel(item.key)).fontSize('14fp')
                        .fontWeight(this.transferPurpose === item.key ? FontWeight.Medium : FontWeight.Regular)
                        .fontColor($r('app.color.xq_font_primary')).layoutWeight(1).textAlign(TextAlign.Start)
                      if (this.transferPurpose === item.key) {
                        Image($r('app.media.lucide_check1')).width(20).height(20).fillColor($r('app.color.xq_brand')).draggable(false)
                      }
                    }.width('100%')
                  }.height(52).width('100%').padding({ left: 16, right: 16 }).borderRadius(12)
                    .backgroundColor(this.transferPurpose === item.key ? $r('app.color.xq_comp_emphasize_tertiary') : Color.Transparent)
                    .accessibilityText(transferPurposeLabel(item.key)).accessibilityDescription(this.transferPurpose === item.key ? $r('app.string.catmgmt_29') : $r('app.string.catmgmt_30'))
                    .id('transfer-purpose-option-' + item.key)
                    .onClick(() => {
                      this.transferPurpose = item.key;
                      if (!canOmitTransferAccount(item.key, true)) { this.omitTransferFrom = false; }
                      if (!canOmitTransferAccount(item.key, false)) { this.omitTransferTo = false; }
                      if (!item.repayment) { this.transferCoupon = '0'; this.clearFieldError(ExpenseErrorField.Coupon); }
                      if (item.repayment && this.accounts.find((account: LedgerAccount) => account.id === this.toAccountId)?.kind !== 'liability') { this.toAccountId = ''; }
                      this.clearFieldError(ExpenseErrorField.Accounts);
                      this.showOptions = false;
                    })
                }, (item: TransferPurpose) => item.key)
              }.width('100%').padding({ bottom: 16 + this.currencyBottomInset })
            }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
              .clip(false).id('transfer-purpose-options')
          } else if (this.optionKind === 0) {
            if (this.splitAvailable()) {
              Row({ space: 8 }) {
                Text($r('app.string.split_title')).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
                if (this.splitSummaryText().length > 0) {
                  Text(this.splitSummaryText()).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: '46%' })
                }
                Image($r('app.media.lucide_chevron_down1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
              }.width('100%').padding({ bottom: 8 }).alignItems(VerticalAlign.Center)
                .onClick(() => { this.showOptions = false; this.openSplit(); }).id('expense-split-entry')
            }
            Text($r('app.string.editor_92')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
            Scroll(this.optionSheetScroller) {
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.children(), (item: ExpenseCategory) => { this.categoryItem(item) }, (item: ExpenseCategory) => item.id)
              }.width('100%')
            }.layoutWeight(1).width('100%').scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
          }
          if (this.optionKind === 0) {
            Row({ space: 12 }) {
              Button($r('app.string.editor_51'), { type: ButtonType.Capsule })
                .height(44).layoutWeight(1).fontSize('14fp').fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
                .enabled(!this.saving && !this.mapBusy && !this.attachmentBusy)
                .id(EXPENSE_OPTION_MANAGE_ID).onClick(() => { this.openManagement('categories'); })
              Button($r('app.string.editor_96')).layoutWeight(1).height(44).fontSize('14fp')
                .backgroundColor($r('app.color.xq_app_surface_page'))
                .fontColor($r('app.color.xq_font_primary')).onClick(() => { this.showOptions = false; })
            }.width('100%')
          }
        }.width('100%').height('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 16 })
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        enableComponentSafeArea: true,
        content: this.optionSheetTitleBarContent(),
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.accountOptionScroller, this.optionSheetScroller])
  }

  @Builder
  private resumeAmountButton() {
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.sheetMaterial !== undefined) {
        Row() {
          Button($r('app.string.editor_97'), { type: ButtonType.Capsule }).height(40).width('100%').fontSize('14fp').fontWeight(FontWeight.Medium)
            .backgroundColor(Color.Transparent)
            .systemMaterial(this.sheetMaterial)
            .fontColor($r('app.color.xq_font_emphasize')).id(EXPENSE_RESUME_AMOUNT_ID)
            .onClick(() => { this.focusAmount(); })
        }.width('100%').height(40).borderRadius(20)
          .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THIN)
          .id(EXPENSE_RESUME_SURFACE_IMMERSIVE_ID)
      } else {
        Row() {
          Button($r('app.string.editor_97'), { type: ButtonType.Capsule }).height(40).width('100%').fontSize('14fp').fontWeight(FontWeight.Medium)
            .backgroundColor(Color.Transparent)
            .fontColor($r('app.color.xq_font_emphasize')).id(EXPENSE_RESUME_AMOUNT_ID)
            .onClick(() => { this.focusAmount(); })
        }.width('100%').height(40).borderRadius(20)
          .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THIN)
          .border({ width: 1, color: '#66FFFFFF' })
          .shadow({ radius: 16, color: '#14000000', offsetY: 4 }).id(EXPENSE_RESUME_SURFACE_BLUR_ID)
      }
    } else {
      Row() {
        Button($r('app.string.editor_97'), { type: ButtonType.Capsule }).height(40).width('100%').fontSize('14fp').fontWeight(FontWeight.Medium)
          .backgroundColor(Color.Transparent)
          .fontColor($r('app.color.xq_font_emphasize')).id(EXPENSE_RESUME_AMOUNT_ID)
          .onClick(() => { this.focusAmount(); })
      }.width('100%').height(40).borderRadius(20)
        .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THIN)
        .border({ width: 1, color: '#66FFFFFF' })
        .shadow({ radius: 16, color: '#14000000', offsetY: 4 }).id(EXPENSE_RESUME_SURFACE_BLUR_ID)
    }
  }

  @Builder
  private transferExtraChip(target: number) {
    Row({ space: 6 }) {
      Text(target === 1 ? $r('app.string.detail_26') : $r('app.string.detail_27')).fontSize('12fp')
      Text(target === 1 ? this.transferFee : this.transferCoupon).id(target === 1 ? 'transfer-fee-expression' : 'transfer-coupon-expression').fontSize('14fp').fontColor(this.transferTarget === target ? $r('app.color.xq_font_on_primary') : this.transactionColor(target === 1 ? 'expense' : 'transfer')).fontFamily('XiaoQiaoDINMedium').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
    }.height(32).padding({ left: 10, right: 10 }).constraintSize({ maxWidth: '38%' }).borderRadius(10)
      .backgroundColor(this.transferTarget === target ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_keyboard'))
      .foregroundColor(this.transferTarget === target ? $r('app.color.xq_font_on_primary') : $r('app.color.xq_font_primary'))
      .id(target === 1 ? 'transfer-fee-control' : 'transfer-coupon-control').onClick(() => { this.editTransferExtra(target); })
  }

  @Builder
  private settlement() {
    Row({ space: 8 }) {
      if (!this.isIncome && !this.isTransfer) {
        Row({ space: 8 }) {
          Text($r('app.string.editor_98')).fontSize('12fp').fontWeight(FontWeight.Medium)
            .fontColor(this.editingDiscount ? $r('app.color.xq_font_on_primary') : $r('app.color.xq_font_secondary'))
          Text(this.discount).id('expense-discount').maxLines(1).flexShrink(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).fontSize('14fp').fontFamily('XiaoQiaoDINMedium').fontWeight(FontWeight.Medium)
            .fontColor(this.editingDiscount ? $r('app.color.xq_font_on_primary') : $r('app.color.xq_font_primary'))
        }.height(32).constraintSize({ maxWidth: '48%' }).flexShrink(0)
          .padding({ left: 12, right: 12 }).borderRadius(10)
          .backgroundColor(this.editingDiscount ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_keyboard'))
          .id('expense-discount-control').accessibilityText($r('app.string.editor_99'))
          .onClick(() => { this.editingDiscount = !this.editingDiscount; })
      }
      if (this.isTransfer) {
        this.transferExtraChip(1)
        if (this.isRepayment()) { this.transferExtraChip(2) }
      }
    }.width('100%').height(36)
  }

  @Builder
  private keyboardToolbar() {
    if (!this.isIncome) { this.settlement() }
    if (this.errorText.length > 0 && (this.errorField === ExpenseErrorField.Discount ||
      this.errorField === ExpenseErrorField.Fee || this.errorField === ExpenseErrorField.Coupon)) {
      this.errorMessage()
    }
  }

  @Builder
  private keyboardFooter() {
    if (this.errorText.length > 0 && this.errorField === ExpenseErrorField.Save) { this.errorMessage() }
  }

  @Builder
  private amountKeyboard() {
    AmountKeyboard({
      prefix: 'expense',
      disabled: this.saving || this.saved || this.conflicted,
      canSubmit: !this.mapBusy && !this.attachmentBusy && this.canSaveAmounts(this.expression, this.discount),
      submitLabel: this.saving ? I18nText.get($r('app.string.acctedit_37')) : this.prepaidMode() ? I18nText.get($r('app.string.editor_100')) : I18nText.get($r('app.string.budget_6')),
      accessory: () => { this.keyboardToolbar() },
      footer: () => { this.keyboardFooter() },
      onDismiss: () => { this.amountController.stopEditing(); },
      onKey: (key: string) => { this.press(key); }
    })
  }

  @Builder
  private title() {
    Row() {
      if (this.editingEntry !== undefined) {
        Text(this.isTransfer ? $r('app.string.editor_101') : this.isIncome ? $r('app.string.editor_102') : $r('app.string.detail_42')).fontSize('20fp').fontWeight(FontWeight.Bold).fontColor($r('app.color.xq_font_primary'))
          .id('expense-edit-title')
      } else if (deviceInfo.apiAvailable('26.0.0')) {
        ChipGroup({
          items: [{ label: { text: I18nText.get($r('app.string.bill_29')) }, allowClose: false }, { label: { text: I18nText.get($r('app.string.bill_30')) }, allowClose: false },
            { label: { text: I18nText.get($r('app.string.editor_103')) }, allowClose: false }],
          multiple: false, selectedIndexes: this.selectedKinds,
          itemStyle: { size: ChipSize.NORMAL, backgroundColor: $r('app.color.xq_app_filter_unselected'),
            fontColor: $r('app.color.xq_font_secondary'), selectedBackgroundColor: $r('app.color.xq_brand'),
            selectedFontColor: $r('app.color.xq_font_on_primary') },
          backgroundSystemMaterial: this.chipMaterial,
          chipGroupSpace: { startSpace: 0, endSpace: 0, itemSpace: 8 },
          chipGroupPadding: { top: 4, bottom: 4 },
          onChange: (selected: number[]) => { this.selectKind(selected); }
        }).width(224).id(EXPENSE_KIND_SELECTOR_ID)
      } else {
        ChipGroup({
          items: [{ label: { text: I18nText.get($r('app.string.bill_29')) }, allowClose: false }, { label: { text: I18nText.get($r('app.string.bill_30')) }, allowClose: false },
            { label: { text: I18nText.get($r('app.string.editor_103')) }, allowClose: false }],
          multiple: false, selectedIndexes: this.selectedKinds,
          itemStyle: { size: ChipSize.NORMAL, backgroundColor: $r('app.color.xq_app_filter_unselected'),
            fontColor: $r('app.color.xq_font_secondary'), selectedBackgroundColor: $r('app.color.xq_brand'),
            selectedFontColor: $r('app.color.xq_font_on_primary') },
          chipGroupSpace: { startSpace: 0, endSpace: 0, itemSpace: 8 },
          chipGroupPadding: { top: 4, bottom: 4 },
          onChange: (selected: number[]) => { this.selectKind(selected); }
        }).width(224).id(EXPENSE_KIND_SELECTOR_ID)
      }
    }.width('100%').justifyContent(FlexAlign.Center)
  }

  build() {
    HdsNavigation() {
      Column() {
        Row({ space: 8 }) {
          Column() {
            Row({ space: 8 }) {
              AmountInputSymbol({ symbol: currencyDefinition(this.currencyCode).symbol, amountFontSize: '38fp' })
              TextInput({ text: this.expression, controller: this.amountController })
                .fontFamily('XiaoQiaoDINBold').fontWeight(FontWeight.Bold).fontSize('38fp').minFontSize('20fp').maxFontSize('38fp')
                .fontColor(this.transactionColor(this.isTransfer ? 'transfer' : this.isIncome ? 'income' : 'expense')).caretColor($r('app.color.xq_brand'))
                .backgroundColor(Color.Transparent).padding(0).borderRadius(0)
                .layoutWeight(1).id('expense-amount').copyOption(CopyOptions.None).selectionMenuHidden(true)
                .customKeyboard(this.amountKeyboard(), { supportAvoidance: true })
                .onEditChange((editing: boolean) => { this.keyboardVisible = editing; })
                .onClick(() => { this.editingDiscount = false; this.transferTarget = 0; })
                .onWillInsert((value: InsertValue): boolean => {
                  for (const character of value.insertValue) {
                    const key = character === '-' ? '−' : character;
                    if (/^[0-9.+−]$/.test(key)) { this.press(key); }
                  }
                  return false;
                })
                .onWillDelete((): boolean => { this.press('⌫'); return false; })
            }.height(48).width('100%').alignItems(VerticalAlign.Center)
            Row({ space: 6 }) {
              Text(this.amountSummaryText()).fontSize('12fp').fontFamily('XiaoQiaoDINRegular')
                .fontColor($r('app.color.xq_font_secondary')).id('expense-paid')
                .flexShrink(1).height(24).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(TextAlign.Start)
                .accessibilityDescription(this.isIncome ? $r('app.string.editor_107') : $r('app.string.editor_108')).onClick(() => { this.focusAmountFromPaid(); })
              if (this.currencyCode !== this.bookCurrencyId) {
                Text(this.bookAmountPreview()).fontSize('12fp').fontFamily('XiaoQiaoDINRegular')
                  .fontColor($r('app.color.xq_font_secondary')).flexShrink(1).height(24).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(TextAlign.Start).id('expense-book-amount-preview')
              }
            }.width('100%').justifyContent(FlexAlign.Start)
            if (this.errorText.length > 0 && (this.errorField === ExpenseErrorField.Amount ||
              (!this.keyboardVisible && this.errorField !== ExpenseErrorField.Category && this.errorField !== ExpenseErrorField.Accounts))) {
              this.errorMessage()
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          if (this.isTransfer) {
            CategoryIconBadge({ icon: $r('app.media.colorful_icon00372'), badgeSize: 48, glyphSize: 32 })
          } else { CategoryIconBadge({ icon: categoryIcon(this.selected()?.iconKey || (this.isIncome ? 'other' : 'food'), this.isIncome), badgeSize: 48, glyphSize: 32 }) }
        }.padding({ left: 16, right: 16, top: 12, bottom: 12 }).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
          .outlineWidth(2).outlineRadius(20)
          .outlineColor(this.amountFocusHighlight ? $r('app.color.xq_brand') : Color.Transparent)
          .id('expense-amount-card').onClick(() => { this.focusAmount(); })
        if (!this.isTransfer) { this.categoryCard() }
        Stack({ alignContent: Alignment.Bottom }) {
          Scroll(this.scroller) {
            Column() { this.form() }.width('100%')
              .padding({ bottom: this.keyboardVisible || this.noteEditing ? 0 : 56 })
          }.height('100%').width('100%').align(Alignment.Top).scrollBar(BarState.Off).id('expense-form-scroll')
            // Let the form scroll behind the system gesture bar; keep the floating button in the safe area.
            .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            .onWillScroll((_x: number, y: number, _state: ScrollState, source: ScrollSource) => {
              if (this.isTransfer) { return { xOffset: 0, yOffset: y }; }
              if (source === ScrollSource.EDGE_EFFECT || source === ScrollSource.SCROLLER || source === ScrollSource.SCROLLER_ANIMATION) {
                return { xOffset: 0, yOffset: y };
              }
              return { xOffset: 0, yOffset: this.consumeCategoryScroll(y) };
            })
            .onScrollStop(() => { this.settleCategories(); })
          Column() {
            if (!this.keyboardVisible && !this.noteEditing) {
              Row({ space: 12 }) {
                Column() { this.resumeAmountButton() }.layoutWeight(1)
                if (!this.saved && !this.conflicted && this.canSaveAmounts(this.expression, this.discount)) {
                  Button(this.saving ? $r('app.string.acctedit_37') : this.editingEntry !== undefined ? $r('app.string.editor_109') : this.prepaidMode() ? $r('app.string.editor_110') : $r('app.string.editor_111'),
                    { type: ButtonType.Capsule }).height(40).layoutWeight(1)
                    .fontSize('14fp').fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
                    .enabled(!this.saving && !this.mapBusy && !this.attachmentBusy)
                    .onClick(() => { this.save(); }).id('expense-save-without-keyboard')
                }
              }.width('100%')
            }
          }.width('100%').zIndex(1)
        }.layoutWeight(1).width('100%').margin({ top: this.isTransfer ? 12 : 0 })
        Column().width(0).height(0).hitTestBehavior(HitTestMode.None)
          .bindSheet($$this.showSplit, this.splitSheet(), this.splitSheetOptions())
        Column().width(0).height(0).hitTestBehavior(HitTestMode.None)
          .bindSheet($$this.showShare, this.shareSheet(), this.shareSheetOptions())
      }.width('100%').height('100%').padding({ left: 16, right: 16, top: 8 })
        .constraintSize({ maxWidth: 720 }).align(Alignment.Top)
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI).hideBackButton(false)
      .dynamicHideTitleBar({ hideTitleArea: false, hideBottomBuilder: false, hideStatusBar: false })
      .titleBar({ enableComponentSafeArea: true,
        content: { title: { mainTitle: '' }, stackBuilder: (): void => { this.title(); },
        divider: { showType: DividerShowType.OFF }, backIcon: { componentId: 'expense-close', label: $r('app.string.editor_112'), action: () => { if (!this.saving) { this.onClose(); } } } },
        style: { systemMaterialEffect: {
          materialType: ImmersiveUtil.materialType(),
          materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
        },
          scrollEffectOpts: { enableScrollEffect: false },
          originalStyle: { backgroundStyle: { backgroundColor: Color.Transparent },
            contentStyle: { backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .backgroundColor($r('app.color.xq_app_surface_page'))
      .height(LayoutPolicy.matchParent)
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .id('expense-navigation')
      .bindSheet($$this.showOptions, this.optionSheet(), this.optionSheetOptions())
  }
}
