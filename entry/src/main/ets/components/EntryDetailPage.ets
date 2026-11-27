import { DEFAULT_TRANSACTION_COLORS, TransactionColors, TransactionColorKind } from '../presentation/ledger/TransactionColors';
import { CategoryIconBadge } from './CategoryIconBadge';
import { AccountAvatar } from './AccountAvatar';
import { AccountProfile } from '../domain/model/AccountProfile';
import { currencyUnit } from '../core/money/Currencies';
import { ExpenseRecoveryController, ExpenseRecoveryPanel, RecoveryMenuAction } from './ExpenseRecoveryPanel';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { LedgerAccount } from '../domain/model/LedgerSnapshot';
import { EntryLocationMap } from './EntryLocationMap';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { ApiInfo } from '../utils/ApiInfo';
import { transferPurposeLabel } from '../domain/model/TransferRecord';
import { EntryDetail } from '../domain/model/EntryDetail';
import { TagChoice } from '../domain/model/LedgerSnapshot';
import { Money } from '../core/money/Money';
import { CurrencyUnit } from '../core/money/CurrencyUnit';
import { categoryIcon } from '../presentation/ledger/CategoryIcons';
import { LedgerAttachment, MAX_LEDGER_ATTACHMENTS } from '../domain/model/LedgerAttachment';
import { I18nText } from '../utils/I18nText';
import { AttachmentAddButton } from './AttachmentAddButton';

@Component
export struct EntryDetailPage {
  @StorageProp('transactionColorSelection') private transactionColorSelection: string = DEFAULT_TRANSACTION_COLORS;
  private transactionColor(kind: TransactionColorKind): Resource { return TransactionColors.color(kind,this.transactionColorSelection); }
  @Prop entry: EntryDetail | undefined = undefined;
  @Prop loading: boolean = false;
  @Prop error: string = '';
  @Prop busy: boolean = false;
  @Prop attachmentBusy: boolean = false;
  @Prop menuMaterial: SystemUiMaterial | undefined = undefined;
  @Prop attachmentError: string = '';
  workspace: LedgerWorkspace | undefined = undefined;
  accounts: LedgerAccount[] = [];
  accountProfiles: AccountProfile[] = [];
  onRecoveryChanged: () => Promise<void> = async () => {};
  onClose: () => void = () => {};
  onEdit: () => void = () => {};
  onAddImages: () => void = () => {};
  onDelete: () => void = () => {};
  onRetry: () => void = () => {};
  private readonly recoveryController: ExpenseRecoveryController = new ExpenseRecoveryController();
  @State private recoveryWorking: boolean = false;
  @State private showAttachmentPreview: boolean = false;
  @State private previewAttachment: LedgerAttachment | undefined = undefined;
  @State private failedAttachmentPaths: string[] = [];
  @State private previewFailed: boolean = false;
  private readonly scroller: Scroller = new Scroller();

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
    return !this.loading && !this.busy && !this.recoveryWorking && this.error.length === 0 &&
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
      options.systemMaterial = this.menuMaterial;
    }
    return options;
  }

  @Builder
  private moreMenu() {
    Menu() {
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
        .enabled(this.canManageRecovery()).accessibilityText($r('app.string.detail_6')).id('entry-detail-more')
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
  private receiptBadge(label: Resource, badgeId: string) {
    Text(label).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
      .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(6)
      .padding({ left: 8, right: 8, top: 4, bottom: 4 }).margin({ right: 6, bottom: 4 }).id(badgeId)
  }

  /** Same label/value styling as the other fields; keep long notes fully readable. */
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
  private accountValue(accountId: string, name: string, fieldId: string) {
    Row({ space: 6 }) {
      if (this.accountProfiles.find((item: AccountProfile) => item.id === accountId) !== undefined) {
        AccountAvatar({ iconKey: this.accountProfiles.find((item: AccountProfile) => item.id === accountId)!.iconKey,
          brandColor: this.accountProfiles.find((item: AccountProfile) => item.id === accountId)!.brandColor,
          iconVariant: this.accountProfiles.find((item: AccountProfile) => item.id === accountId)!.iconVariant,
          diameter: 18 }).flexShrink(0)
      }
      Text(name).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).textAlign(TextAlign.End)
        .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
    }.constraintSize({ maxWidth: '68%' }).alignItems(VerticalAlign.Center).id(fieldId).accessibilityText(name)
  }

  @Builder
  private fundsAccount() {
    Row({ space: 16 }) {
      Text($r('app.string.detail_7')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
      Blank()
      this.accountValue(this.entry?.accountId || '', this.entry?.accountName || I18nText.get($r('app.string.detail_8')), 'entry-detail-funds-account')
    }.width('100%').padding({ top: 9, bottom: 9 })
  }

  @Builder
  private transferAccount(outgoing: boolean) {
    Row({ space: 16 }) {
      Text(outgoing ? $r('app.string.detail_9') : $r('app.string.detail_10')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
      Blank()
      this.accountValue((outgoing ? this.entry?.accountId : this.entry?.toAccountId) || '',
        (outgoing ? this.entry?.accountName : this.entry?.toAccountName) || I18nText.get($r('app.string.transfer_untracked_account')),
        outgoing ? 'entry-detail-from-account' : 'entry-detail-to-account')
    }.width('100%').padding({ top: 9, bottom: 9 })
  }

  @Builder
  private attachmentGallery() {
    Scroll() {
      Row({ space: 8 }) {
        ForEach(this.entry?.attachments || [], (attachment: LedgerAttachment) => {
          Stack() {
            if (this.failedAttachmentPaths.includes(attachment.filePath)) {
              Text($r('app.string.detail_12')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
            } else {
              Image('file://' + attachment.filePath).width('100%').height('100%').objectFit(ImageFit.Cover).draggable(false)
                .onError(() => { this.failedAttachmentPaths = [...this.failedAttachmentPaths, attachment.filePath]; })
            }
          }.width(84).height(84).borderRadius(8).clip(true)
            .backgroundColor($r('app.color.xq_app_surface_page'))
            .id('entry-attachment-' + attachment.id)
            .onClick(() => {
              this.previewFailed = false;
              this.previewAttachment = attachment;
              this.showAttachmentPreview = true;
            })
        }, (attachment: LedgerAttachment) => attachment.id)
        if ((this.entry?.attachments || []).length < MAX_LEDGER_ATTACHMENTS) {
          AttachmentAddButton({ fieldId: 'entry-detail-add-image', busy: this.attachmentBusy,
            canAdd: !this.busy && !this.recoveryWorking && this.entry?.canEdit === true && this.workspace !== undefined,
            label: $r('app.string.detail_add_image'), onAdd: () => { this.onAddImages(); } })
        }
      }
    }.width('100%').align(Alignment.TopStart).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring).id('entry-detail-attachments')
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
      }.width('100%').alignItems(HorizontalAlign.Start)
        .id('entry-detail-note-section')
    }
  }

  @Builder
  private recoveryPanel() {
    if (this.entry !== undefined && this.entry.kind === 'expense' && this.entry.canEdit) {
      ForEach([this.entry], (item: EntryDetail) => {
        ExpenseRecoveryPanel({ entry: item, workspace: this.workspace, accounts: this.accounts,
          onChanged: this.onRecoveryChanged, controller: this.recoveryController,
          onBusyChange: (busy: boolean) => { this.recoveryWorking = busy; } })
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
          } else {
            Image('file://' + this.previewAttachment.filePath).width('100%').layoutWeight(1).draggable(false)
              .objectFit(ImageFit.Contain).backgroundColor($r('app.color.xq_app_surface_page'))
              .borderRadius(16).id('entry-attachment-preview-image')
              .onError(() => { this.previewFailed = true; })
          }
        }
      }.width('100%').height('100%')
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.detail_image_preview') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showAttachmentPreview = false; }
              }
            }]
          },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: false, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
  }

  @Builder
  private receipt() {
    if (this.entry !== undefined) {
      Column({ space: 0 }) {
        if (this.entry.kind === 'transfer') {
          CategoryIconBadge({ icon: $r('app.media.colorful_icon00372'), badgeSize: 48, glyphSize: 32 })
            .margin({ top: 4, bottom: 10 })
        } else { CategoryIconBadge({ icon: categoryIcon(this.entry.iconKey, this.entry.kind === 'income'), badgeSize: 48, glyphSize: 32 }).margin({ top: 4, bottom: 10 }) }
        Text(this.entry.kind === 'transfer' ? transferPurposeLabel(this.entry.transferPurpose || 'transfer') : this.entry.categoryName).fontSize('18fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary')).maxLines(2).textAlign(TextAlign.Center)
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
        }.alignItems(VerticalAlign.Bottom).justifyContent(FlexAlign.Center).width('100%')
          .margin({ top: this.entry.kind === 'expense' ? 16 : 0 })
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
          this.field(I18nText.get($r('app.string.catmgmt_2')), this.entry.categoryPath)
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
          this.field(I18nText.get($r('app.string.detail_34')), (this.entry.tags || []).map((tag: TagChoice) => '#' + tag.name).join('  '))
        }
        if ((this.entry.merchantName || '').length > 0) { this.field(I18nText.get($r('app.string.detail_35')), this.entry.merchantName || '') }
        if ((this.entry.addressText || '').length > 0) { this.field(I18nText.get($r('app.string.detail_36')), this.entry.addressText || '') }
        if (this.entry.location !== undefined) {
          ForEach([this.entry], (item: EntryDetail) => {
            EntryLocationMap({ location: item.location, merchantName: item.merchantName || '', addressText: item.addressText || '' })
          }, (item: EntryDetail) => item.id + ':' + item.revision)
        }
        Divider().color($r('app.color.xq_comp_background_tertiary')).margin({ top: 8 })
        this.footerField(I18nText.get($r('app.string.detail_38')), this.dateText(), 'entry-detail-date')
        this.noteSection()
        this.recoveryPanel()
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
    }
  }

  build() {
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
          }.width('100%').padding({ left: 16, right: 16, top: 16, bottom: 16 })
        }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).id('entry-detail-scroll')
        if (!this.loading && this.error.length === 0 && this.entry !== undefined) {
          Row({ space: 12 }) {
            Button($r('app.string.detail_41'), { type: ButtonType.Capsule }).height(48).layoutWeight(1)
              .fontSize('16fp').fontColor($r('app.color.xq_warning')).backgroundColor($r('app.color.xq_app_surface_card'))
              .enabled(!this.busy && !this.recoveryWorking && !this.entry.prepaidLinked).onClick(() => { this.onDelete(); }).id('entry-detail-delete')
            Button($r('app.string.detail_42'), { type: ButtonType.Capsule }).height(48).layoutWeight(2)
              .fontSize('16fp').fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
              .enabled(!this.busy && !this.recoveryWorking && this.entry.canEdit).onClick(() => { this.onEdit(); }).id('entry-detail-edit')
          }.padding({ left: 16, right: 16, top: 12, bottom: 8 }).width('100%')
            .zIndex(1)
            .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        }
      }.width('100%').height('100%').constraintSize({ maxWidth: 720 }).align(Alignment.Top)
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        content: { title: { mainTitle: $r('app.string.detail_43') }, stackBuilder: (): void => { this.moreAction(); }, divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'entry-detail-close', label: $r('app.string.detail_44'), action: () => { if (!this.busy) { this.onClose(); } } } },
        style: { systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR },
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } } } })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .bindSheet($$this.showAttachmentPreview, this.attachmentPreview(),
        { height: '88%', showClose: false, backgroundColor: $r('app.color.xq_app_surface_card') })
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM]).id('entry-detail-page')
  }
}
