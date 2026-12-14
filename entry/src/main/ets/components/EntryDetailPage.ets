import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { pasteboard } from '@kit.BasicServicesKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { filePreview } from '@kit.PreviewKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { util } from '@kit.ArkTS';
import { DefaultImageLoader, ImageViewer } from '@hxa-atpc/multiloaderimageviewer';
import { Diag } from '../data/Diag';
import { BackupFiles } from '../data/backup/BackupFiles';
import { AttachmentCloudService } from '../data/attachcloud/AttachmentCloudService';
import { DEFAULT_TRANSACTION_COLORS, TransactionColors, TransactionColorKind } from '../presentation/ledger/TransactionColors';
import { CategoryIconBadge } from './CategoryIconBadge';
import { AccountAvatar } from './AccountAvatar';
import { AccountProfile } from '../domain/model/AccountProfile';
import { currencyUnit } from '../core/money/Currencies';
import { ExpenseRecoveryController, ExpenseRecoveryPanel, RecoveryMenuAction } from './ExpenseRecoveryPanel';
import { ExpenseSharePanel } from './ExpenseSharePanel';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { LedgerAccount } from '../domain/model/LedgerSnapshot';
import { EntryLocationMap } from './EntryLocationMap';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode,
  TextStyleMode } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { ApiInfo } from '../utils/ApiInfo';
import { transferPurposeLabel } from '../domain/model/TransferRecord';
import { transferPurposeIcon } from '../presentation/ledger/TransferPurposeIcons';
import { voucherTypeResource } from '../domain/model/ExpenseRecord';
import { EntryDetail, EntryImportSource } from '../domain/model/EntryDetail';
import { RecurringOccurrenceView } from '../domain/model/RecurringEntry';
import { InstallmentPlanView } from '../domain/model/InstallmentPlan';
import { ExpenseLineView } from '../domain/model/ExpenseLine';
import { TagChoice } from '../domain/model/LedgerSnapshot';
import { tagBackground, tagTextColor } from '../presentation/ledger/TagStyles';
import { LengthMetrics } from '@kit.ArkUI';
import { Money } from '../core/money/Money';
import { CurrencyUnit } from '../core/money/CurrencyUnit';
import { categoryIcon } from '../presentation/ledger/CategoryIcons';
import { LedgerAttachment, MAX_LEDGER_ATTACHMENTS, attachmentSizeLabel, sanitizeAttachmentName,
  attachmentDisplayName } from '../domain/model/LedgerAttachment';
import { I18nText } from '../utils/I18nText';
import { AttachmentAddButton } from './AttachmentAddButton';
import { attachmentActionsMenu, GallerySaveOverlay, ledgerAttachmentViewer, LedgerAttachmentActions,
  LedgerAttachmentViewerSession } from './LedgerAttachmentViewer';

interface AttachmentThumbnail {
  originalPath: string;
  path: string;
}

export interface ReceiptElementMotion {
  x: number;
  y: number;
  scale: number;
}

export interface ReceiptMotion {
  icon: ReceiptElementMotion | undefined;
  amount: ReceiptElementMotion | undefined;
  title: ReceiptElementMotion | undefined;
  fromAccount: ReceiptAccountMotion | undefined;
  toAccount: ReceiptAccountMotion | undefined;
}

export interface ReceiptAccountMotion {
  icon: ReceiptElementMotion | undefined;
  name: ReceiptElementMotion | undefined;
}

@Component
export struct EntryDetailPage {
  @StorageProp('transactionColorSelection') private transactionColorSelection: string = DEFAULT_TRANSACTION_COLORS;
  private transactionColor(kind: TransactionColorKind): Resource { return TransactionColors.color(kind,this.transactionColorSelection); }
  @Prop @Watch('entryChanged') entry: EntryDetail | undefined = undefined;
  @Prop @Watch('refreshTokenChanged') refreshToken: number = 0;
  @Prop loading: boolean = false;
  @Prop receiptElementId: string = '';
  @Prop receiptMotion: ReceiptMotion | undefined = undefined;
  @Prop receiptCardFraction: number = 0;
  @Prop error: string = '';
  @Prop busy: boolean = false;
  @Prop crossBook: boolean = false;
  @Prop canSwitchBook: boolean = false;
  @Prop attachmentBusy: boolean = false;
  @Prop menuMaterial: SystemUiMaterial | undefined = undefined;
  @Prop attachmentError: string = '';
  workspace: LedgerWorkspace | undefined = undefined;
  @Prop accounts: LedgerAccount[] = [];
  @Prop accountProfiles: AccountProfile[] = [];
  onRecoveryChanged: () => Promise<void> = async () => {};
  onReceiptLayout: (area: Area) => void = () => {};
  onClose: () => void = () => {};
  onEdit: () => void = () => {};
  onSwitchBook: () => void = () => {};
  onAddImages: () => void = () => {};
  onDelete: () => void = () => {};
  onRetry: () => void = () => {};
  /** In-place background refresh; unlike onRetry it must not clear the receipt. */
  onRefresh: () => void = () => {};
  onSetRecurring: () => void = () => {};
  onOpenRecurringRule: (ruleId: string) => void = () => {};
  onAddInstallment: () => void = () => {};
  onOpenInstallmentPlan: (planId: string) => void = () => {};
  private readonly recoveryController: ExpenseRecoveryController = new ExpenseRecoveryController();
  @State private recoveryWorking: boolean = false;
  @State private shareWorking: boolean = false;
  @State private recurringSource: RecurringOccurrenceView | undefined = undefined;
  private sourceRequest: number = 0;
  @State private installmentPlans: InstallmentPlanView[] = [];
  private installmentRequest: number = 0;
  onRegisterBack: (handler: () => boolean) => void = () => {};
  @State private galleryStack: NavPathStack = new NavPathStack();
  private galleryRequest: number = 0;
  private galleryOpening: boolean = false;
  private savingToGallery: boolean = false;
  @State private publicLinkHashes: string[] = [];
  private publicLinkRequest: number = 0;
  @State private attachmentActions: LedgerAttachmentActions = new LedgerAttachmentActions(
    (attachment: LedgerAttachment) => { this.copyAttachmentLink(attachment); },
    (attachment: LedgerAttachment) => { this.saveAttachmentToGallery(attachment); });
  @State private showAttachmentPreview: boolean = false;
  @State private previewAttachment: LedgerAttachment | undefined = undefined;
  @State private previewSource: string = '';
  private previewRequest: number = 0;
  @State private failedAttachmentPaths: string[] = [];
  @State private attachmentThumbnails: AttachmentThumbnail[] = [];
  @State private loadingThumbnailPaths: string[] = [];
  private readonly attachmentRequests: Map<string, Promise<LedgerAttachment>> = new Map();
  @State private previewFailed: boolean = false;
  @State private pdfError: string = '';
  @State private attachmentNotice: string = '';
  @State private attachmentFetching: boolean = false;
  private pdfOpening: boolean = false;
  private readonly scroller: Scroller = new Scroller();
  @State private bottomInset: number = 0;

  /** 拆分类明细：仅支出且存在显式明细行（隐式单行 id 为空串）时展示。 */
  aboutToAppear(): void {
    this.measureBottomInset();
    this.onRegisterBack((): boolean => this.backFromImagePreview());
    this.loadRecurringSource();
    this.loadInstallmentPlans();
    this.refreshPublicLinks();
  }
  private async measureBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('EntryDetailPage.measureBottomInset', error as Error); }
    if (inset !== this.bottomInset) { this.bottomInset = inset; }
  }


  aboutToDisappear(): void {
    ++this.galleryRequest;
    ++this.previewRequest;
    ++this.publicLinkRequest;
    this.galleryOpening = false;
    this.onRegisterBack((): boolean => false);
  }

  private backFromImagePreview(): boolean {
    if (this.galleryStack.size() > 0) {
      this.galleryStack.pop();
      return true;
    }
    if (this.showAttachmentPreview) {
      this.showAttachmentPreview = false;
      ++this.previewRequest;
      return true;
    }
    if (this.galleryOpening) {
      ++this.galleryRequest;
      this.galleryOpening = false;
      return true;
    }
    return false;
  }

  private entryChanged(): void {
    this.loadRecurringSource();
    this.loadInstallmentPlans();
    this.publicLinkHashes = [];
    this.refreshPublicLinks();
  }

  /** A committed write elsewhere may change this receipt, tags or linked plans. */
  private refreshTokenChanged(): void {
    if (this.entry !== undefined) { this.onRefresh(); }
  }

  private async refreshPublicLinks(): Promise<void> {
    const request = ++this.publicLinkRequest;
    const hashes = (this.entry?.attachments ?? []).map((attachment: LedgerAttachment) => attachment.sha256);
    try {
      const context = this.getUIContext().getHostContext();
      if (context === undefined) { return; }
      const links = await new AttachmentCloudService(context).publicLinks(hashes);
      if (request === this.publicLinkRequest) { this.publicLinkHashes = Array.from(links.keys()); }
    } catch (error) {
      Diag.error('EntryDetailPage.refreshPublicLinks', error);
      if (request === this.publicLinkRequest) { this.publicLinkHashes = []; }
    }
  }

  /** 已生成账目的期次来源（无则为普通账目）；供详情展示与「设为周期」互斥。 */
  private async loadRecurringSource(): Promise<void> {
    const workspace = this.workspace;
    const entry = this.entry;
    const request = ++this.sourceRequest;
    if (workspace === undefined || entry === undefined) {
      this.recurringSource = undefined; return;
    }
    try {
      const source = await workspace.recurringSourceForTransaction(entry.id);
      // 保留期次行（含已删规则）：用于门控「设为周期」；是否展示「来自周期」链接由渲染层按 ruleDeleted 判断。
      if (request === this.sourceRequest) { this.recurringSource = source === null ? undefined : source; }
    } catch (error) {
      Diag.error('EntryDetailPage.loadRecurringSource', error as Error);
      if (request === this.sourceRequest) { this.recurringSource = undefined; }
    }
  }

  /** 由已保存账目创建周期规则的入口条件：可编辑、支持类型且未被周期生成。 */
  private canSetRecurring(): boolean {
    const entry = this.entry;
    return !this.loading && !this.busy && !this.recoveryWorking && !this.shareWorking && this.error.length === 0 &&
      this.workspace !== undefined && entry !== undefined && entry.canEdit &&
      (entry.kind === 'expense' || entry.kind === 'income' || entry.kind === 'transfer') &&
      this.recurringSource === undefined;
  }

  /** 本账目已生成的分期计划；供 footer 入口展示。 */
  private async loadInstallmentPlans(): Promise<void> {
    const workspace = this.workspace;
    const entry = this.entry;
    const request = ++this.installmentRequest;
    if (workspace === undefined || entry === undefined) {
      this.installmentPlans = []; return;
    }
    try {
      const plans = await workspace.installmentPlansForTransaction(entry.id);
      if (request === this.installmentRequest) { this.installmentPlans = plans; }
    } catch (error) {
      Diag.error('EntryDetailPage.loadInstallmentPlans', error as Error);
      if (request === this.installmentRequest) { this.installmentPlans = []; }
    }
  }

  /** 由信用卡支出生成分期的入口条件：可编辑、信用账户入账且按余额入账。 */
  private canAddInstallment(): boolean {
    const entry = this.entry;
    return !this.loading && !this.busy && !this.recoveryWorking && !this.shareWorking && this.error.length === 0 &&
      this.workspace !== undefined && entry !== undefined && entry.canEdit &&
      entry.kind === 'expense' && entry.accountKind === 'liability' && entry.balanceMode === 'apply';
  }

  private explicitLines(): ExpenseLineView[] {
    const entry = this.entry;
    if (entry === undefined || entry.kind !== 'expense') { return []; }
    return (entry.expenseLines || []).filter((line: ExpenseLineView) => line.id.length > 0);
  }

  private amount(minor: string): string {
    const entry = this.entry;
    if (entry === undefined) { return '—'; }
    const decimal = Money.fromMinorText(minor, new CurrencyUnit(entry.currencyId, entry.currencyCode, entry.currencyScale)).toDecimalString();
    const parts = decimal.split('.');
    return parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, ',') + (parts.length > 1 ? '.' + parts[1] : '');
  }

  private dateText(): string {
    if (this.entry === undefined) { return ''; }
    const local = new Date(this.entry.occurredAtMs + this.entry.offsetMinutes * 60000);
    return this.entry.localDate + ' ' + String(local.getUTCHours()).padStart(2, '0') + ':' + String(local.getUTCMinutes()).padStart(2, '0');
  }

  private importSourceName(source: string): string {
    const name = source.trim();
    // Source records can contain either a platform key or the import screen's localized label.
    if (/^(alipay( bill| 明細)?|支付宝(账单)?|支付寶(帳單)?|알리페이( 거래명세서)?)$/i.test(name)) {
      return I18nText.get($r('app.string.import_platform_alipay'));
    }
    if (/^(wechat( bill| 明細)?|weixin|微信(账单|帳單)?|위챗( 거래명세서)?)$/i.test(name)) {
      return I18nText.get($r('app.string.import_platform_wechat'));
    }
    if (/^(miaomiao|喵喵记账|喵喵記帳|먀오먀오 가계부)$/i.test(name)) {
      return I18nText.get($r('app.string.import_platform_miaomiao'));
    }
    if (/^csv( file| 文件| ファイル| 파일| 檔案)?$/i.test(name)) {
      return I18nText.get($r('app.string.import_9'));
    }
    if (/^(xlsx|excel( workbook| 工作簿| ブック| 통합 문서)?)$/i.test(name)) {
      return I18nText.get($r('app.string.import_8'));
    }
    return name;
  }

  private canManageRecovery(): boolean {
    const entry = this.entry;
    return !this.loading && !this.busy && !this.recoveryWorking && !this.shareWorking && this.error.length === 0 &&
      this.workspace !== undefined && entry !== undefined && entry.kind === 'expense' && entry.canEdit;
  }

  private recoveryRemaining(): bigint {
    let received = BigInt(0);
    for (const item of this.entry?.recoveries || []) { received += BigInt(item.amountMinor); }
    return BigInt(this.entry?.paidMinor || '0') - received;
  }

  private requestRecovery(action: RecoveryMenuAction): void {
    if (!this.canManageRecovery() || this.recoveryRemaining() <= BigInt(0)) { return; }
    this.recoveryController.request(action);
  }

  private moreMenuOptions(): MenuOptions {
    const options: MenuOptions = { placement: Placement.BottomRight };
    if (ApiInfo.isLightSenseApiAvailable() && this.menuMaterial !== undefined) {
      applyPopupMaterial(options, this.menuMaterial);
    }
    return options;
  }

  @Builder
  private moreMenu() {
    Menu() {
      MenuItem({ content: $r('app.string.recurring_menu_set') }).enabled(this.canSetRecurring())
        .onClick(() => { this.onSetRecurring(); }).id('entry-detail-menu-recurring')
      MenuItem({ content: $r('app.string.installment_menu_add') }).enabled(this.canAddInstallment())
        .onClick(() => { this.onAddInstallment(); }).id('entry-detail-menu-installment')
      if (this.recoveryRemaining() <= BigInt(0)) { MenuItem({ content: $r('app.string.detail_1') }).enabled(false) }
      MenuItem({ content: $r('app.string.detail_2') }).enabled(this.canManageRecovery() && this.recoveryRemaining() > BigInt(0))
        .onClick(() => { this.requestRecovery('reimbursement'); }).id('entry-detail-menu-reimbursement')
      MenuItem({ content: $r('app.string.detail_3') }).enabled(this.canManageRecovery() && this.recoveryRemaining() > BigInt(0))
        .onClick(() => { this.requestRecovery('refund'); }).id('entry-detail-menu-refund')
      MenuItem({ content: this.entry?.reimbursementPending ? $r('app.string.detail_4') : $r('app.string.detail_5') })
        .enabled(this.canManageRecovery() && this.recoveryRemaining() > BigInt(0))
        .onClick(() => { this.requestRecovery('togglePending'); }).id('entry-detail-menu-pending')
    }.width(224)
  }

  @Builder
  private moreAction() {
    Row() {
      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.lucide_ellipsis1')).width(24).height(24).fillColor($r('app.color.xq_icon_primary')).draggable(false)
      }.width(44).height(44).padding(10).backgroundColor(Color.Transparent)
        .enabled(this.canManageRecovery() || this.canSetRecurring()).accessibilityText($r('app.string.detail_6')).id('entry-detail-more')
        .bindMenu(this.moreMenu, this.moreMenuOptions())
    }.width('100%').justifyContent(FlexAlign.End).padding({ right: 16 }).hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private field(label: string, value: string, color: ResourceColor = $r('app.color.xq_font_primary')) {
    Row({ space: 16 }) {
      Text(label).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
      Blank()
      Text(value).fontSize('14fp').fontColor(color).textAlign(TextAlign.End)
        .constraintSize({ maxWidth: '68%' }).maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.width('100%').padding({ top: 9, bottom: 9 })
  }

  @Builder
  private tagField(tags: TagChoice[]) {
    Row({ space: 16 }) {
      Text($r('app.string.detail_34')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
        .flexShrink(0).padding({ top: 4 })
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.End, alignItems: ItemAlign.Center,
        space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
        ForEach(tags, (tag: TagChoice) => {
          Text('# ' + tag.name).fontSize('12fp').fontColor(tagTextColor(tag.colorKey))
            .backgroundColor(tagBackground(tag.colorKey)).borderRadius(8)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: '100%' })
            .id('entry-detail-tag-' + tag.id)
        }, (tag: TagChoice) => tag.id + ':' + tag.name + ':' + tag.colorKey)
      }.layoutWeight(1).id('entry-detail-tags')
    }.width('100%').alignItems(VerticalAlign.Top).padding({ top: 8, bottom: 8 })
  }

  @Builder
  private receiptBadge(label: Resource, badgeId: string) {
    Text(label).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
      .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(6)
      .padding({ left: 8, right: 8, top: 4, bottom: 4 }).margin({ right: 6, bottom: 4 }).id(badgeId)
  }

  /** Match the other fields while keeping long values fully readable. */
  @Builder
  private footerField(label: string, value: string, fieldId: string) {
    Row({ space: 16 }) {
      Text(label).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
      if (value.trim().length > 0) {
        Blank()
        Text(value).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).textAlign(TextAlign.End)
          .constraintSize({ maxWidth: '68%' }).id(fieldId)
      }
    }.width('100%').alignItems(VerticalAlign.Top).padding({ top: 9, bottom: 9 })
  }

  @Builder
  private accountValue(accountId: string, name: string, fieldId: string, element: string, motion?: ReceiptAccountMotion) {
    Row({ space: 6 }) {
      if (this.accountProfiles.find((item: AccountProfile) => item.id === accountId) !== undefined) {
        AccountAvatar({ iconKey: this.accountProfiles.find((item: AccountProfile) => item.id === accountId)!.iconKey,
          brandColor: this.accountProfiles.find((item: AccountProfile) => item.id === accountId)!.brandColor,
          iconVariant: this.accountProfiles.find((item: AccountProfile) => item.id === accountId)!.iconVariant,
          diameter: 18 }).flexShrink(0)
          .id(this.receiptElementId ? this.receiptElementId + '-' + element + '-icon' : '')
          .translate(this.receiptTranslation(motion?.icon)).scale(this.receiptScale(motion?.icon))
      }
      Text(name).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).textAlign(TextAlign.End)
        .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
        .id(this.receiptElementId ? this.receiptElementId + '-' + element + '-name' : '')
        .translate(this.receiptTranslation(motion?.name)).scale(this.receiptScale(motion?.name))
    }.constraintSize({ maxWidth: '68%' }).alignItems(VerticalAlign.Center).id(fieldId).accessibilityText(name)
  }

  @Builder
  private fundsAccount() {
    Row({ space: 16 }) {
      Text($r('app.string.detail_7')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
      Blank()
      this.accountValue(this.entry?.accountId || '', this.entry?.accountName || I18nText.get($r('app.string.detail_8')),
        'entry-detail-funds-account', 'from-account', this.receiptMotion?.fromAccount)
    }.width('100%').padding({ top: 9, bottom: 9 }).zIndex(this.receiptMotion?.fromAccount === undefined ? 0 : 1)
  }

  @Builder
  private transferAccount(outgoing: boolean) {
    Row({ space: 16 }) {
      Text(outgoing ? $r('app.string.detail_9') : $r('app.string.detail_10')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
      Blank()
      this.accountValue((outgoing ? this.entry?.accountId : this.entry?.toAccountId) || '',
        (outgoing ? this.entry?.accountName : this.entry?.toAccountName) || I18nText.get($r('app.string.transfer_untracked_account')),
        outgoing ? 'entry-detail-from-account' : 'entry-detail-to-account', outgoing ? 'from-account' : 'to-account',
        outgoing ? this.receiptMotion?.fromAccount : this.receiptMotion?.toAccount)
    }.width('100%').padding({ top: 9, bottom: 9 })
      .zIndex((outgoing ? this.receiptMotion?.fromAccount : this.receiptMotion?.toAccount) === undefined ? 0 : 1)
  }

  @Builder
  private attachmentGallery() {
    Scroll() {
      Row({ space: 8 }) {
        ForEach(this.entry?.attachments || [], (attachment: LedgerAttachment) => {
          Stack() {
            if (attachment.mimeType === 'application/pdf') {
              Column({ space: 3 }) {
                Image($r('app.media.attachment_pdf_icon'))
                  .width(attachmentDisplayName(attachment.originalName).length > 0 ? 26 : 42)
                  .height(attachmentDisplayName(attachment.originalName).length > 0 ? 26 : 42).draggable(false)
                if (attachmentDisplayName(attachment.originalName).length > 0) {
                  Text(attachmentDisplayName(attachment.originalName)).fontSize('10fp')
                    .fontColor($r('app.color.xq_font_secondary')).maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(TextAlign.Center)
                    .width('100%').padding({ left: 4, right: 4 })
                }
                Text(attachmentSizeLabel(attachment.bytes)).fontSize('10fp').fontColor($r('app.color.xq_font_tertiary'))
                  .maxLines(1)
              }.width('100%').height('100%').justifyContent(FlexAlign.Center)
                .accessibilityText(attachmentDisplayName(attachment.originalName).length > 0 ?
                  attachmentDisplayName(attachment.originalName) : I18nText.get($r('app.string.attachment_pdf_tile')))
            } else if (this.loadingThumbnailPaths.includes(attachment.filePath)) {
              LoadingProgress().width(22).height(22).color($r('app.color.xq_brand'))
                .accessibilityText($r('app.string.attachment_cloud_downloading'))
            } else if (this.failedAttachmentPaths.includes(attachment.filePath)) {
              Text($r('app.string.detail_12')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
            } else {
              Image('file://' + this.attachmentThumbnailPath(attachment.filePath))
                .width('100%').height('100%').objectFit(ImageFit.Cover).draggable(false)
                .onError(() => { this.loadAttachmentThumbnail(attachment); })
            }
            GallerySaveOverlay({ actions: this.attachmentActions, attachmentId: attachment.id, compact: true })
          }.width(84).height(84).borderRadius(8).clip(true)
            .backgroundColor($r('app.color.xq_app_surface_page'))
            .id('entry-attachment-' + attachment.id)
            .bindContextMenu(() => { attachmentActionsMenu(attachment, this.attachmentActions,
              this.publicLinkHashes.includes(attachment.sha256)); },
              ResponseType.LongPress, this.attachmentMenuOptions())
            .onClick(() => {
              if (attachment.mimeType === 'application/pdf') {
                this.prepareAttachment(attachment).then((prepared: LedgerAttachment | undefined) => {
                  if (prepared !== undefined) { this.openPdfAttachment(prepared); }
                });
                return;
              }
              this.openImageGallery(attachment);
            })
        }, (attachment: LedgerAttachment) => attachment.id + ':' + attachment.relativePath + ':' +
          attachment.sha256 + ':' + attachment.bytes + ':' + attachment.mimeType + ':' + (attachment.originalName || ''))
        if ((this.entry?.attachments || []).length < MAX_LEDGER_ATTACHMENTS) {
          AttachmentAddButton({ fieldId: 'entry-detail-add-image', busy: this.attachmentBusy,
            canAdd: !this.busy && !this.recoveryWorking && this.entry?.canEdit === true && this.workspace !== undefined,
            label: $r('app.string.detail_add_image'), onAdd: () => { this.onAddImages(); } })
        }
      }
    }.width('100%').align(Alignment.TopStart).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring).id('entry-detail-attachments')
  }

  private attachmentMenuOptions(): ContextMenuOptions {
    const options: ContextMenuOptions = { borderRadius: 20, mask: true, onAppear: () => { this.refreshPublicLinks(); } };
    applyPopupMaterial(options, this.menuMaterial);
    return options;
  }

  private async copyAttachmentLink(attachment: LedgerAttachment): Promise<void> {
    try {
      const url = await this.publicAttachmentLink(attachment.sha256);
      if (url.length === 0) {
        this.getUIContext().getPromptAction().showToast({ message: $r('app.string.attachment_public_link_unavailable') });
        return;
      }
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, url));
      this.getUIContext().getPromptAction().showToast({ message: $r('app.string.attachment_link_copied') });
    } catch (error) {
      Diag.error('EntryDetailPage.copyAttachmentLink', error);
      this.getUIContext().getPromptAction().showToast({ message: $r('app.string.attachment_copy_link_failed') });
    }
  }

  private async publicAttachmentLink(hash: string): Promise<string> {
    const context = this.getUIContext().getHostContext();
    if (context === undefined) { throw new Error('PREVIEW_CONTEXT'); }
    const links = await new AttachmentCloudService(context).publicLinks([hash]);
    return links.get(hash) ?? '';
  }

  private async saveAttachmentToGallery(attachment: LedgerAttachment): Promise<void> {
    const extension = attachment.relativePath.split('.').pop();
    if (this.savingToGallery || (extension !== 'jpg' && extension !== 'png' && extension !== 'webp')) { return; }
    this.savingToGallery = true;
    this.attachmentActions.preparingAttachmentId = attachment.id;
    let temporaryPath = '';
    let helper: photoAccessHelper.PhotoAccessHelper | undefined;
    try {
      const context = this.getUIContext().getHostContext();
      if (context === undefined) { throw new Error('PREVIEW_CONTEXT'); }
      const resolved = await this.materializeAttachment(attachment);
      let path = resolved.filePath;
      if (!path.endsWith('.' + extension)) {
        temporaryPath = context.cacheDir + '/xiaoqiao-gallery-' + util.generateRandomUUID() + '.' + extension;
        await BackupFiles.copy(path, temporaryPath);
        path = temporaryPath;
      }
      helper = photoAccessHelper.getPhotoAccessHelper(context);
      this.attachmentActions.preparingAttachmentId = '';
      const destinations = await helper.showAssetsCreationDialog([fileUri.getUriFromPath(path)], [{
        fileNameExtension: extension, photoType: photoAccessHelper.PhotoType.IMAGE
      }]);
      if (destinations.length === 0) { return; }
      if (!destinations[0].startsWith('file://')) { throw new Error('GALLERY_DESTINATION'); }
      const input = await fileIo.open(path, fileIo.OpenMode.READ_ONLY);
      try {
        const output = await fileIo.open(destinations[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
        try { await fileIo.copyFile(input.fd, output.fd); }
        finally { await fileIo.close(output); }
      } finally { await fileIo.close(input); }
      this.getUIContext().getPromptAction().showToast({ message: $r('app.string.attachment_saved_gallery') });
    } catch (error) {
      Diag.error('EntryDetailPage.saveAttachmentToGallery', error);
      this.getUIContext().getPromptAction().showToast({ message: $r('app.string.attachment_gallery_failed') });
    } finally {
      this.attachmentActions.preparingAttachmentId = '';
      try { if (temporaryPath.length > 0) { await BackupFiles.remove(temporaryPath); } }
      catch (error) { Diag.error('EntryDetailPage.saveAttachmentToGallery.cleanup', error); }
      try { if (helper !== undefined) { await helper.release(); } }
      catch (error) { Diag.error('EntryDetailPage.saveAttachmentToGallery.release', error); }
      this.savingToGallery = false;
    }
  }

  private async openImageGallery(attachment: LedgerAttachment): Promise<void> {
    if (this.galleryOpening || this.galleryStack.size() > 0) { return; }
    this.galleryOpening = true;
    const request = ++this.galleryRequest;
    try {
      const context = this.getUIContext().getHostContext();
      if (context === undefined) { throw new Error('PREVIEW_CONTEXT'); }
      const images = (this.entry?.attachments ?? []).filter((item: LedgerAttachment) => item.mimeType !== 'application/pdf');
      const links = await new AttachmentCloudService(context).publicLinks(images.map((item: LedgerAttachment) => item.sha256));
      const sources: string[] = [];
      const galleryAttachments: LedgerAttachment[] = [];
      let selection = -1;
      for (const item of images) {
        const url = links.get(item.sha256);
        if (url !== undefined) {
          if (item.id === attachment.id) { selection = sources.length; }
          sources.push(url);
          galleryAttachments.push(item);
          continue;
        }
        const path = this.attachmentThumbnailPath(item.filePath);
        if (await fileIo.access(path)) {
          if (item.id === attachment.id) { selection = sources.length; }
          sources.push(path);
          galleryAttachments.push(item);
        }
      }
      if (request !== this.galleryRequest) { return; }
      if (selection >= 0) {
        const session = new LedgerAttachmentViewerSession(galleryAttachments, this.attachmentActions,
          this.attachmentMenuOptions(), Array.from(links.keys()));
        ImageViewer.load(sources).selection(selection).showIndicator(sources.length > 1)
          .imageLoader(new DefaultImageLoader()).error($r('app.media.lucide_image_off1'))
          .extras({ ledgerAttachments: session }).imageViewerClass(wrapBuilder(ledgerAttachmentViewer))
          .start(this.getUIContext(), this.galleryStack, false);
        return;
      }
    } catch (error) {
      Diag.error('EntryDetailPage.openImageGallery', error as Error);
    } finally {
      if (request === this.galleryRequest) { this.galleryOpening = false; }
    }
    if (request === this.galleryRequest) { await this.openImagePreview(attachment); }
  }

  private async openImagePreview(attachment: LedgerAttachment): Promise<void> {
    const request = ++this.previewRequest;
    this.previewAttachment = attachment;
    this.previewSource = '';
    this.previewFailed = false;
    this.showAttachmentPreview = true;

    let url = '';
    try { url = await this.publicAttachmentLink(attachment.sha256); }
    catch (error) { Diag.error('EntryDetailPage.openImagePreview', error as Error); }
    if (!this.showAttachmentPreview || request !== this.previewRequest) { return; }
    if (url.length > 0) {
      this.previewSource = url;
      return;
    }
    await this.loadImagePreviewFile(attachment, request);
  }

  private async loadImagePreviewFile(attachment: LedgerAttachment, request: number): Promise<void> {
    this.previewSource = '';
    try {
      const resolved = await this.materializeAttachment(attachment);
      if (!this.showAttachmentPreview || request !== this.previewRequest) { return; }
      this.showAttachmentThumbnail(attachment.filePath, resolved.filePath);
      this.previewSource = 'file://' + resolved.filePath;
    } catch (error) {
      Diag.error('EntryDetailPage.loadImagePreviewFile', error as Error);
      if (this.showAttachmentPreview && request === this.previewRequest) { this.previewFailed = true; }
    }
  }

  private async imagePreviewFailed(): Promise<void> {
    const attachment = this.previewAttachment;
    if (!this.showAttachmentPreview || attachment === undefined || this.previewSource.length === 0) { return; }
    if (this.previewSource.startsWith('https://')) {
      await this.loadImagePreviewFile(attachment, this.previewRequest);
    } else {
      this.previewFailed = true;
    }
  }

  private async materializeAttachment(attachment: LedgerAttachment): Promise<LedgerAttachment> {
    const pending = this.attachmentRequests.get(attachment.filePath);
    if (pending !== undefined) { return pending; }
    const context = this.getUIContext().getHostContext();
    if (context === undefined) { throw new Error('PREVIEW_CONTEXT'); }
    const service = new AttachmentCloudService(context);
    const request = service.materialize(context, attachment.sha256, attachment.filePath).then((resolved): LedgerAttachment => {
      if (resolved.path === attachment.filePath) { return attachment; }
      return { id: attachment.id, relativePath: attachment.relativePath, sha256: attachment.sha256,
        bytes: attachment.bytes, mimeType: attachment.mimeType, filePath: resolved.path };
    });
    this.attachmentRequests.set(attachment.filePath, request);
    try { return await request; }
    finally { this.attachmentRequests.delete(attachment.filePath); }
  }

  private attachmentThumbnailPath(originalPath: string): string {
    return this.attachmentThumbnails.find((item: AttachmentThumbnail) => item.originalPath === originalPath)?.path ?? originalPath;
  }

  private showAttachmentThumbnail(originalPath: string, resolvedPath: string): void {
    if (resolvedPath !== this.attachmentThumbnailPath(originalPath)) {
      const thumbnail: AttachmentThumbnail = { originalPath: originalPath, path: resolvedPath };
      this.attachmentThumbnails = [...this.attachmentThumbnails.filter((item: AttachmentThumbnail) => item.originalPath !== originalPath), thumbnail];
    }
    this.failedAttachmentPaths = this.failedAttachmentPaths.filter((path: string) => path !== originalPath);
  }

  /** A recycled original is resolved through the verified cache used by file previews. */
  private async loadAttachmentThumbnail(attachment: LedgerAttachment): Promise<void> {
    const originalPath = attachment.filePath;
    if (this.loadingThumbnailPaths.includes(originalPath) || this.failedAttachmentPaths.includes(originalPath)) { return; }
    const failedPath = this.attachmentThumbnailPath(originalPath);
    this.loadingThumbnailPaths = [...this.loadingThumbnailPaths, originalPath];
    try {
      const resolved = await this.materializeAttachment(attachment);
      if (resolved.filePath !== failedPath) {
        this.showAttachmentThumbnail(originalPath, resolved.filePath);
      } else {
        this.failedAttachmentPaths = [...this.failedAttachmentPaths, originalPath];
      }
    } catch (error) {
      Diag.error('EntryDetailPage.loadAttachmentThumbnail', error as Error);
      this.failedAttachmentPaths = [...this.failedAttachmentPaths, originalPath];
    } finally {
      this.loadingThumbnailPaths = this.loadingThumbnailPaths.filter((path: string) => path !== originalPath);
    }
  }

  private async prepareAttachment(attachment: LedgerAttachment): Promise<LedgerAttachment | undefined> {
    if (this.attachmentFetching) { return undefined; }
    this.attachmentFetching = true;
    this.attachmentNotice = '';
    try {
      this.attachmentNotice = I18nText.get($r('app.string.attachment_cloud_downloading'));
      const resolved = await this.materializeAttachment(attachment);
      this.attachmentNotice = '';
      if (attachment.mimeType !== 'application/pdf') { this.showAttachmentThumbnail(attachment.filePath, resolved.filePath); }
      return resolved;
    } catch (error) {
      Diag.error('EntryDetailPage.prepareAttachment', error as Error);
      this.attachmentNotice = I18nText.get($r('app.string.attachment_cloud_failed'));
      return undefined;
    } finally { this.attachmentFetching = false; }
  }

  /** 系统 PDF 预览可能从 URI 取标题，使用缓存副本展示可读文件名。 */
  private async openPdfAttachment(attachment: LedgerAttachment): Promise<void> {
    if (this.pdfOpening) { return; }
    this.pdfOpening = true;
    this.pdfError = '';
    let directory = '';
    try {
      const context = this.getUIContext().getHostContext();
      if (context === undefined) { throw new Error('PREVIEW_CONTEXT'); }
      const title = I18nText.get($r('app.string.attachment_pdf_title'));
      let base: string = '';
      if (attachment.originalName !== undefined) {
        const cleaned = sanitizeAttachmentName(attachment.originalName).replace(/\.pdf$/i, '').trim();
        if (cleaned.length > 0) { base = Array.from(cleaned).slice(0, 60).join(''); }
      }
      if (base.length === 0) {
        const voucher = (this.entry?.voucherNumber || '').replace(/[\\/:*?"<>|\u0000-\u001f\u007f]/g, ' ').trim();
        const suffix = Array.from(voucher).slice(0, 40).join('');
        base = suffix.length > 0 ? suffix + ' · ' + title : title;
      }
      const fileName = base + '.pdf';
      directory = context.cacheDir + '/xiaoqiao-pdf-preview';
      await BackupFiles.remove(directory);
      await BackupFiles.mkdir(directory);
      const previewPath = directory + '/' + fileName;
      await BackupFiles.copy(attachment.filePath, previewPath);
      const uri = fileUri.getUriFromPath(previewPath);
      if (!await filePreview.canPreview(context, uri)) { throw new Error('PREVIEW_UNSUPPORTED'); }
      await filePreview.openPreview(context, { title: fileName, uri: uri, mimeType: 'application/pdf' });
    } catch (error) {
      Diag.error('EntryDetailPage.openPdfAttachment', error as Error);
      this.pdfError = I18nText.get($r('app.string.attachment_pdf_open_failed'));
      try { if (directory.length > 0) { await BackupFiles.remove(directory); } }
      catch (cleanupError) { Diag.error('EntryDetailPage.openPdfAttachment.cleanup', cleanupError as Error); }
    } finally { this.pdfOpening = false; }
  }

  @Builder
  private recurringSourceSection() {
    if (this.recurringSource !== undefined && !this.recurringSource.ruleDeleted) {
      Row({ space: 6 }) {
        Image($r('app.media.lucide_calendar_sync1')).width(14).height(14).draggable(false)
          .fillColor($r('app.color.xq_icon_secondary'))
        Text(I18nText.format($r('app.string.recurring_source_text'), this.recurringSource.ruleName,
          this.recurringSource.scheduledLocalDate))
          .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        Image($r('app.media.lucide_chevron_right1')).width(14).height(14).draggable(false)
          .fillColor($r('app.color.xq_icon_tertiary')).flexShrink(0)
      }.width('100%').constraintSize({ minHeight: 36 }).alignItems(VerticalAlign.Center)
        .id('entry-detail-recurring-source')
        .onClick(() => {
          const source = this.recurringSource;
          if (source !== undefined) { this.onOpenRecurringRule(source.ruleId); }
        })
    }
  }

  /** 分期计划：由本账目生成的计划入口；点击进入计划详情。 */
  @Builder
  private installmentSection() {
    if (this.installmentPlans.length > 0) {
      Column({ space: 4 }) {
        Text($r('app.string.installment_entry_section')).fontSize('14fp')
          .fontColor($r('app.color.xq_font_secondary')).width('100%')
        ForEach(this.installmentPlans, (plan: InstallmentPlanView) => {
          Row({ space: 6 }) {
            Image($r('app.media.lucide_credit_card1')).width(14).height(14).draggable(false)
              .fillColor($r('app.color.xq_icon_secondary'))
            Text(I18nText.format($r('app.string.installment_entry_summary_fmt'),
              this.amount(plan.remainingMinor), plan.paidPeriodCount, plan.periodCount))
              .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            Image($r('app.media.lucide_chevron_right1')).width(14).height(14).draggable(false)
              .fillColor($r('app.color.xq_icon_tertiary')).flexShrink(0)
          }.width('100%').constraintSize({ minHeight: 36 }).alignItems(VerticalAlign.Center)
            .id('entry-detail-installment-' + plan.id)
            .accessibilityText(I18nText.format($r('app.string.installment_entry_summary_fmt'),
              this.amount(plan.remainingMinor), plan.paidPeriodCount, plan.periodCount))
            .onClick(() => { this.onOpenInstallmentPlan(plan.id); })
        }, (plan: InstallmentPlanView) => plan.id + ':' + plan.planState + ':' + plan.revision)
      }.width('100%').alignItems(HorizontalAlign.Start).id('entry-detail-installment-section')
    }
  }

  @Builder
  private noteSection() {
    if (this.entry !== undefined) {
      Column({ space: 8 }) {
        this.footerField(I18nText.get($r('app.string.detail_39')), this.entry.note, 'entry-detail-note')
        this.attachmentGallery()
        if (this.attachmentError.length > 0) {
          Text(this.attachmentError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
        }
        if (this.pdfError.length > 0) {
          Text(this.pdfError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
        }
        if (this.attachmentNotice.length > 0) {
          Row({ space: 6 }) {
            if (this.attachmentFetching) {
              LoadingProgress().width(14).height(14).color($r('app.color.xq_brand'))
            }
            Text(this.attachmentNotice).fontSize('12fp').layoutWeight(1)
              .fontColor(this.attachmentFetching ? $r('app.color.xq_font_secondary') : $r('app.color.xq_warning'))
          }.width('100%').id('entry-attachment-cloud-notice')
        }
      }.width('100%').alignItems(HorizontalAlign.Start)
        .id('entry-detail-note-section')
    }
  }

  /** 原始单号能证明是真实外部编号时才提供复制；行号与文件名仅作定位提示。 */
  private async copySourceId(source: EntryImportSource): Promise<void> {
    try {
      await pasteboard.getSystemPasteboard()
        .setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, source.sourceId));
      this.getUIContext().getPromptAction().showToast({ message: $r('app.string.detail_51') });
    } catch (error) {
      const err = error as BusinessError;
      Diag.error('EntryDetailPage.copySourceId', err);
    }
  }

  @Builder
  private importSourceSection() {
    if (this.entry !== undefined && this.entry.imported && this.entry.importDetail !== undefined) {
      Column({ space: 0 }) {
        Row({ space: 6 }) {
          Image($r('app.media.lucide_file_spreadsheet1')).width(14).height(14).draggable(false)
            .fillColor($r('app.color.xq_icon_secondary'))
          Text($r('app.string.detail_45')).fontSize('13fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_secondary'))
        }.width('100%').padding({ top: 9, bottom: 3 })
        this.field(I18nText.get($r('app.string.detail_46')),
          this.importSourceName(this.entry.importDetail.provider), $r('app.color.xq_font_primary'))
        if (this.entry.importDetail.sourceId.length > 0) {
          Row({ space: 16 }) {
            Text($r('app.string.detail_47')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
            Blank()
            Text(this.entry.importDetail.sourceId).fontSize('14fp')
              .fontColor($r('app.color.xq_font_primary')).textAlign(TextAlign.End)
              .constraintSize({ maxWidth: '58%' }).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              .id('entry-detail-source-id')
            Button({ type: ButtonType.Normal }) {
              Image($r('app.media.lucide_copy1')).width(14).height(14).draggable(false)
                .fillColor($r('app.color.xq_font_emphasize'))
            }.width(30).height(30).padding(0).borderRadius(8)
              .backgroundColor($r('app.color.xq_app_surface_page'))
              .accessibilityText(I18nText.get($r('app.string.detail_50')) + ' ' + I18nText.get($r('app.string.detail_47')))
              .id('entry-detail-source-copy')
              .onClick(() => {
                const detail = this.entry?.importDetail;
                if (detail !== undefined) { this.copySourceId(detail); }
              })
          }.width('100%').padding({ top: 9, bottom: 9 })
        }
        this.field(I18nText.get($r('app.string.detail_48')),
          this.entry.importDetail.fileName + (this.entry.importDetail.sheetName.length > 0 ?
            ' · ' + this.entry.importDetail.sheetName : ''))
        if (this.entry.importDetail.rowNumber > 0) {
          this.field(I18nText.get($r('app.string.detail_49')), String(this.entry.importDetail.rowNumber))
        }
      }.width('100%').id('entry-detail-import-source')
    }
  }

  @Builder
  private recoveryPanel() {
    if (this.entry !== undefined && this.entry.kind === 'expense' && this.entry.canEdit) {
      ForEach([this.entry], (item: EntryDetail) => {
        ExpenseRecoveryPanel({ entry: item, workspace: this.workspace, accounts: this.accounts,
          sheetMaterial: this.menuMaterial,
          onChanged: this.onRecoveryChanged, controller: this.recoveryController,
          onBusyChange: (busy: boolean) => { this.recoveryWorking = busy; } })
      }, (item: EntryDetail) => item.id + ':' + item.revision)
    }
  }

  @Builder
  private sharePanel() {
    if (this.entry !== undefined && this.entry.kind === 'expense') {
      ForEach([this.entry], (item: EntryDetail) => {
        ExpenseSharePanel({ entry: item, workspace: this.workspace, accounts: this.accounts,
          sheetMaterial: this.menuMaterial,
          onChanged: this.onRecoveryChanged,
          onBusyChange: (busy: boolean) => { this.shareWorking = busy; } })
      }, (item: EntryDetail) => item.id + ':' + item.revision)
    }
  }

  @Builder
  private attachmentPreview() {
    HdsNavigation() {
      Column({ space: 16 }) {
        if (this.previewAttachment !== undefined) {
          if (this.previewFailed) {
            Text($r('app.string.detail_13'))
              .fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
          } else if (this.previewSource.length === 0) {
            Row() {
              LoadingProgress().width(24).height(24).color($r('app.color.xq_brand'))
                .accessibilityText($r('app.string.attachment_cloud_downloading'))
            }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
          } else {
            Stack() {
              Image(this.previewSource).width('100%').height('100%').draggable(false)
                .objectFit(ImageFit.Contain).id('entry-attachment-preview-image')
                .onError(() => { this.imagePreviewFailed(); })
              GallerySaveOverlay({ actions: this.attachmentActions, attachmentId: this.previewAttachment.id })
            }.width('100%').layoutWeight(1).backgroundColor($r('app.color.xq_app_surface_page'))
              .borderRadius(16).clip(true)
              .bindContextMenu(() => {
                if (this.previewAttachment !== undefined) {
                  attachmentActionsMenu(this.previewAttachment, this.attachmentActions,
                    this.publicLinkHashes.includes(this.previewAttachment.sha256))
                }
              }, ResponseType.LongPress, this.attachmentMenuOptions())
          }
        }
      }.width('100%').height('100%')
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.detail_image_preview') },
          menu: {
            value: [{
              content: {
                icon: $r('app.string.attachment_copy_link'), label: $r('app.string.attachment_copy_link'),
                type: TextStyleMode.NORMAL,
                action: (): void => {
                  const attachment = this.previewAttachment;
                  if (attachment !== undefined) { this.copyAttachmentLink(attachment); }
                }
              }
            }, {
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showAttachmentPreview = false; }
              }
            }]
          },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_font_emphasize') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_font_emphasize') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: false, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
  }

  @Builder
  private splitDetailSection() {
    if (this.explicitLines().length > 0) {
      Column({ space: 10 }) {
        Text($r('app.string.split_detail_title')).fontSize('13fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_secondary')).width('100%')
        ForEach(this.explicitLines(), (line: ExpenseLineView, index: number) => {
          if (index > 0) {
            Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
          }
          Column({ space: 4 }) {
            Row({ space: 8 }) {
              Text(line.categoryName).fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
                .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text((this.entry?.currencySymbol || '') + this.amount(line.amountMinor))
                .fontSize('15fp').minFontSize('12fp').maxFontSize('15fp').fontFamily('XiaoQiaoDINMedium')
                .fontColor($r('app.color.xq_font_primary')).constraintSize({ maxWidth: '60%' })
                .maxLines(1).textAlign(TextAlign.End)
            }.width('100%').alignItems(VerticalAlign.Top)
            if (BigInt(line.refundedMinor) > BigInt(0)) {
              Row({ space: 8 }) {
                Text(I18nText.get($r('app.string.split_line_refunded')) + ' ' + (this.entry?.currencySymbol || '') + this.amount(line.refundedMinor))
                  .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).layoutWeight(1).textAlign(TextAlign.Start)
                Text(I18nText.get($r('app.string.split_line_net')) + ' ' + (this.entry?.currencySymbol || '') +
                  this.amount((BigInt(line.amountMinor) - BigInt(line.refundedMinor)).toString()))
                  .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).layoutWeight(1).textAlign(TextAlign.End)
              }.width('100%').alignItems(VerticalAlign.Top)
            }
            if (line.note.length > 0) {
              Text(line.note).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
                .width('100%').textAlign(TextAlign.Start)
            }
          }.width('100%')
        }, (line: ExpenseLineView) => line.id + ':' + line.categoryId + ':' + line.categoryName + ':' +
          line.amountMinor + ':' + line.bookMinor + ':' + line.refundedMinor + ':' + line.note + ':' +
          line.sortOrder)
      }.width('100%').padding(14).margin({ top: 4, bottom: 8 }).borderRadius(14)
        .backgroundColor($r('app.color.xq_app_surface_page')).alignItems(HorizontalAlign.Start)
        .id('entry-detail-split-lines')
    }
  }

  private receiptTranslation(element: ReceiptElementMotion | undefined): TranslateOptions {
    return { x: (element?.x || 0) * this.receiptCardFraction, y: (element?.y || 0) * this.receiptCardFraction };
  }

  private receiptScale(element: ReceiptElementMotion | undefined): ScaleOptions {
    const scale = 1 + ((element?.scale ?? 1) - 1) * this.receiptCardFraction;
    return { x: scale, y: scale };
  }

  private receiptGlyphSize(): number {
    const icon = this.receiptMotion?.icon;
    if (icon === undefined) { return 32; }
    // 行内图案为 28 vp，先补偿外层图标底板的缩放比例。
    return 32 + (28 / icon.scale - 32) * this.receiptCardFraction;
  }

  @Builder
  private receipt() {
    if (this.entry !== undefined) {
      Column({ space: 0 }) {
        CategoryIconBadge({ icon: this.entry.kind === 'transfer' ? transferPurposeIcon(this.entry.transferPurpose) :
          categoryIcon(this.entry.iconKey, this.entry.kind === 'income'), badgeSize: 48, glyphSize: this.receiptGlyphSize() })
          .margin({ top: 4, bottom: 10 })
          .id(this.receiptElementId ? this.receiptElementId + '-icon' : '')
          .translate(this.receiptTranslation(this.receiptMotion?.icon)).scale(this.receiptScale(this.receiptMotion?.icon))
          .zIndex(this.receiptMotion?.icon === undefined ? 0 : 1)
        Text(this.entry.kind === 'transfer' ? transferPurposeLabel(this.entry.transferPurpose || 'transfer') : this.entry.categoryName).fontSize('18fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary')).maxLines(2).textAlign(TextAlign.Center)
          .id(this.receiptElementId ? this.receiptElementId + '-title' : '')
          .translate(this.receiptTranslation(this.receiptMotion?.title)).scale(this.receiptScale(this.receiptMotion?.title))
          .zIndex(this.receiptMotion?.title === undefined ? 0 : 1)
        if (this.entry.kind !== 'expense') {
          Text(this.entry.kind === 'transfer' ? $r('app.string.detail_14') : $r('app.string.bill_30')).fontSize('12fp')
            .fontColor($r('app.color.xq_font_tertiary')).margin({ top: 16, bottom: 6 })
        }
        Row({ space: 4 }) {
          // Keep sign and currency on one system-font baseline; only digits use DIN.
          Text((this.entry.kind === 'transfer' ? '' : this.entry.kind === 'income' ? '+ ' : '− ') +
            (this.entry.currencySymbol || this.entry.currencyCode)).fontSize('14fp').margin({ bottom: 5 })
            .fontColor(this.transactionColor(this.entry.kind === 'transfer' ? 'transfer' : this.entry.kind === 'income' ? 'income' : 'expense'))
          Text(this.amount(this.entry.kind === 'transfer' ? (this.entry.transferOutMinor || this.entry.paidMinor) : this.entry.paidMinor)).fontFamily('XiaoQiaoDINBold').fontWeight(FontWeight.Bold)
            .fontSize('38fp').minFontSize('22fp').maxFontSize('38fp').maxLines(1).id('entry-detail-amount')
            .fontColor(this.transactionColor(this.entry.kind === 'transfer' ? 'transfer' : this.entry.kind === 'income' ? 'income' : 'expense'))
        }.alignItems(VerticalAlign.Bottom).justifyContent(FlexAlign.Center).constraintSize({ maxWidth: '100%' })
          .margin({ top: this.entry.kind === 'expense' ? 16 : 0 })
          .id(this.receiptElementId ? this.receiptElementId + '-amount' : '')
          .translate(this.receiptTranslation(this.receiptMotion?.amount)).scale(this.receiptScale(this.receiptMotion?.amount))
          .zIndex(this.receiptMotion?.amount === undefined ? 0 : 1)
        if (BigInt(this.entry.discountMinor) > BigInt(0)) {
          Row({ space: 8 }) {
            Text(this.entry.currencySymbol + this.amount(this.entry.grossMinor)).decoration({ type: TextDecorationType.LineThrough })
              .fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
            Text(I18nText.get($r('app.string.detail_15')) + this.amount(this.entry.discountMinor)).id('entry-detail-discount')
              .fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
          }.margin({ top: 10 })
        }
        if (this.entry.imported) {
          Text((this.entry.importSource || '').trim().length > 0 ?
            I18nText.format($r('app.string.detail_37'), this.importSourceName(this.entry.importSource || '')) :
            I18nText.get($r('app.string.detail_import_from_file')))
            .width('100%').fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
            .textAlign(TextAlign.Center).margin({ top: 8 }).id('entry-detail-imported')
        }
        Stack() {
          Row().width('100%').height(1).border({ width: { top: 1 }, style: BorderStyle.Dashed,
            color: $r('app.color.xq_comp_divider') })
          Row() {
            // @SuppressWarnings compatibility
            Circle().width(16).height(16).fill($r('app.color.xq_app_surface_page'))
            Blank()
            // @SuppressWarnings compatibility
            Circle().width(16).height(16).fill($r('app.color.xq_app_surface_page'))
          }.width('100%').padding({ left: 0, right: 0 })
        }.width('calc(100% + 64vp)').height(16).margin({ top: 20, bottom: 8 })
        this.field(I18nText.get($r('app.string.detail_16')), this.entry.bookName)
        if (this.entry.prepaidLinked) { this.field(I18nText.get($r('app.string.detail_17')), I18nText.get($r('app.string.detail_18'))) }
        if (this.entry.currencyCode !== (this.entry.bookCurrencyId || 'CNY')) {
          this.field(I18nText.get($r('app.string.detail_19')), Money.fromMinorText(this.entry.bookMinor,currencyUnit(this.entry.bookCurrencyId || 'CNY')).toDecimalString() + ' ' + (this.entry.bookCurrencyId || 'CNY'))
        }
        if (this.entry.bookFx !== undefined) {
          this.field(I18nText.get($r('app.string.detail_20')), '1 ' + this.entry.currencyCode + ' = ' + this.entry.bookFx.rate + ' ' + (this.entry.bookCurrencyId || 'CNY'))
          this.field(I18nText.get($r('app.string.detail_21')), I18nText.get(this.entry.bookFx.source === 'manual' ? $r('app.string.detail_22') : $r('app.string.detail_23')) + ' · ' + this.entry.bookFx.date)
        }
        if (this.entry.kind !== 'transfer' && this.entry.accountCurrencyId !== undefined && this.entry.accountCurrencyId !== this.entry.currencyId && this.entry.accountMinor !== undefined) {
          this.field(I18nText.get($r('app.string.detail_24')), this.entry.accountCurrencyId + ' ' + Money.fromMinorText(this.entry.accountMinor,currencyUnit(this.entry.accountCurrencyId)).toDecimalString())
        }
        if (this.entry.kind === 'transfer') {
          this.transferAccount(true)
          this.transferAccount(false)
          if (this.entry.toAccountId) {
            this.field(I18nText.get($r('app.string.detail_25')), (this.entry.accountCurrencyId || this.entry.currencyCode) + ' ' + Money.fromMinorText(this.entry.transferInMinor || this.entry.paidMinor, currencyUnit(this.entry.accountCurrencyId || this.entry.currencyCode)).toDecimalString())
          }
          this.field(I18nText.get($r('app.string.detail_26')), this.entry.currencySymbol + this.amount(this.entry.transferFeeMinor || '0'), this.transactionColor('expense'))
          if (BigInt(this.entry.transferCouponMinor || '0') > BigInt(0)) {
            this.field(I18nText.get($r('app.string.detail_27')), this.entry.currencySymbol + this.amount(this.entry.transferCouponMinor || '0'))
          }
          if (BigInt(this.entry.transferFeeMinor || '0') > BigInt(0)) {
            this.field(I18nText.get($r('app.string.detail_28')), this.entry.feeInBudget ? I18nText.get($r('app.string.detail_29')) : I18nText.get($r('app.string.detail_30')))
          }
        } else {
          this.footerField(I18nText.get($r('app.string.catmgmt_2')), this.entry.categoryPath, 'entry-detail-category-path')
          this.splitDetailSection()
          if (this.entry.spendingNatureName !== undefined && this.entry.spendingNatureName.length > 0) {
            this.field(I18nText.get($r('app.string.detail_31')), this.entry.spendingNatureName)
          }
          this.fundsAccount()
        }
        if ((this.entry.kind === 'expense' && !this.entry.includeInBudget) ||
          (!this.entry.includeInAssets && !this.entry.prepaidLinked)) {
          Flex({ wrap: FlexWrap.Wrap }) {
            if (this.entry.kind === 'expense' && !this.entry.includeInBudget) {
              this.receiptBadge($r('app.string.detail_32'), 'entry-detail-budget-excluded')
            }
            if (!this.entry.includeInAssets && !this.entry.prepaidLinked) {
              this.receiptBadge($r('app.string.detail_33'), 'entry-detail-assets-excluded')
            }
          }.width('100%').padding({ top: 4, bottom: 4 })
        }
        if ((this.entry.tags || []).length > 0) {
          this.tagField(this.entry.tags || [])
        }
        if ((this.entry.merchantName || '').length > 0) { this.field(I18nText.get($r('app.string.detail_35')), this.entry.merchantName || '') }
        if ((this.entry.addressText || '').length > 0) { this.field(I18nText.get($r('app.string.detail_36')), this.entry.addressText || '') }
        if (this.entry.voucherType !== undefined && this.entry.voucherType !== 'unspecified') {
          this.field(I18nText.get($r('app.string.voucher_2')), I18nText.get(voucherTypeResource(this.entry.voucherType)))
        }
        if ((this.entry.voucherNumber || '').length > 0) {
          this.field(I18nText.get($r('app.string.voucher_3')), this.entry.voucherNumber || '', $r('app.color.xq_font_primary'))
        }
        if (this.entry.location !== undefined) {
          ForEach([this.entry], (item: EntryDetail) => {
            EntryLocationMap({ location: item.location, merchantName: item.merchantName || '', addressText: item.addressText || '' })
          }, (item: EntryDetail) => item.id + ':' + item.revision)
        }
        this.footerField(I18nText.get($r('app.string.detail_38')), this.dateText(), 'entry-detail-date')
        this.recurringSourceSection()
        this.installmentSection()
        this.noteSection()
        this.recoveryPanel()
        this.sharePanel()
        this.importSourceSection()
        // Page-colored cuts form the perforated paper edge without a bitmap asset.
        Row() {
          ForEach(Array.from({ length: 24 }, (_: number, index: number) => index), (index: number) => {
            // @SuppressWarnings compatibility
            Circle().width(12).height(12).fill($r('app.color.xq_app_surface_page'))
          }, (index: number) => index.toString())
        }.width('calc(100% + 32vp)').justifyContent(FlexAlign.SpaceBetween).height(12)
          .margin({ top: 20, bottom: -30 })
      }.width('100%').padding({ left: 24, right: 24, top: 24, bottom: 24 })
        .borderRadius({ topLeft: 20, topRight: 20, bottomLeft: 4, bottomRight: 4 })
        .backgroundColor($r('app.color.xq_app_surface_card')).id('entry-detail-receipt')
        .onAreaChange((_old: Area, area: Area) => { this.onReceiptLayout(area); })
    }
  }

  @Builder
  private detailContent() {
    HdsNavigation() {
      Column() {
        Scroll(this.scroller) {
          Column({ space: 16 }) {
            if (this.loading) {
              Text($r('app.string.detail_40')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).padding(32)
            } else if (this.error.length > 0) {
              Text(this.error).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).padding(20)
              Button($r('app.string.adjhist_8'), { type: ButtonType.Capsule }).constraintSize({ minHeight: 40 })
                .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary'))
                .backgroundColor($r('app.color.xq_brand')).enabled(!this.busy)
                .onClick(() => { this.onRetry(); }).id('entry-detail-retry')
            } else { this.receipt() }
          }.width('100%').padding({ left: 16, right: 16, top: 16, bottom: 88 })
        }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).id('entry-detail-scroll')
        if (!this.loading && this.error.length === 0 && this.entry !== undefined) {
          Row({ space: 12 }) {
            if (this.crossBook) {
              if (this.canSwitchBook) {
                Button($r('app.string.detail_switch_book'), { type: ButtonType.Capsule })
                  .constraintSize({ minHeight: 48 }).layoutWeight(1).fontSize('14fp').fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
                  .enabled(!this.busy).onClick(() => { this.onSwitchBook(); }).id('entry-detail-switch-book')
              } else {
                Text($r('app.string.detail_book_archived')).width('100%').fontSize('14fp')
                  .fontColor($r('app.color.xq_font_secondary')).textAlign(TextAlign.Center)
              }
            } else {
              Button($r('app.string.detail_41'), { type: ButtonType.Capsule }).height(48).layoutWeight(1)
                .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_warning')).backgroundColor($r('app.color.xq_app_surface_card'))
                .enabled(!this.busy && !this.recoveryWorking && !this.shareWorking && !this.entry.prepaidLinked).onClick(() => { this.onDelete(); }).id('entry-detail-delete')
              Button($r('app.string.detail_42'), { type: ButtonType.Capsule }).height(48).layoutWeight(2)
                .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
                .enabled(!this.busy && !this.recoveryWorking && !this.shareWorking && this.entry.canEdit).onClick(() => { this.onEdit(); }).id('entry-detail-edit')
            }
          }.padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset }).width('100%')
            .zIndex(1)
            .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        }
      }.width('100%').height('100%').constraintSize({ maxWidth: 720 }).align(Alignment.Top)
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.detail_43') }, stackBuilder: (): void => { this.moreAction(); }, divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'entry-detail-close', label: $r('app.string.detail_44'), action: () => { if (!this.busy) { this.onClose(); } } } },
        style: { systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR },
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } } } })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .bindSheet($$this.showAttachmentPreview, this.attachmentPreview(),
        { height: '88%', showClose: false, backgroundColor: $r('app.color.xq_app_surface_card') })
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM]).id('entry-detail-page')
  }

  build() {
    // The published HAR supplies its destination via its own router map.
    Navigation(this.galleryStack) {
      this.detailContent()
    }.mode(NavigationMode.Stack).hideTitleBar(true).width('100%').height('100%')
  }
}
