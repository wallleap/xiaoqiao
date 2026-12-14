import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { ExpenseAmountInput } from '../presentation/ledger/ExpenseAmountInput';
import { MoneyAmountField } from './MoneyAmountField';
import { ManagementListAmount } from './ManagementListStyle';
import { currencyUnit } from '../core/money/Currencies';
import { EntryDetail } from '../domain/model/EntryDetail';
import { LedgerAccount } from '../domain/model/LedgerSnapshot';
import { ExpenseShareMemberView, ExpenseShareSettlementView, ShareSettlementCommand, ShareSettlementDirection, expenseShareError } from '../domain/model/ExpenseShare';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { Money } from '../core/money/Money';
import { Diag } from '../data/Diag';
import { I18nText } from '../utils/I18nText';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';

/** 支出详情的分摊成员收款面板：成员待收/超收状态、记结算与撤销。 */
@Component
export struct ExpenseSharePanel {
  @Require @Prop entry: EntryDetail;
  @Prop accounts: LedgerAccount[] = [];
  workspace: LedgerWorkspace | undefined = undefined;
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  onChanged: () => Promise<void> = async () => {};
  onBusyChange: (busy: boolean) => void = () => {};
  @State private showForm: boolean = false;
  @State @Watch('workingChanged') private working: boolean = false;
  @State private settleDirection: ShareSettlementDirection = 'received';
  @State private amountText: string = '';
  @State private dateText: string = '';
  @State private timeText: string = '';
  @State private noteText: string = '';
  @State private accountId: string = '';
  @State private formError: string = '';
  @State private amountError: string = '';
  private editingMember: ExpenseShareMemberView | undefined = undefined;
  private active: boolean = false;
  private readonly formScroller: Scroller = new Scroller();
  private readonly noteController: TextInputController = new TextInputController();
  @State private bottomInset: number = 0;

  aboutToAppear(): void { this.active = true; }
  aboutToDisappear(): void { this.active = false; this.noteController.stopEditing(); this.onBusyChange(false); }
  private workingChanged(): void { this.onBusyChange(this.working); }

  private decimal(minor: string): string {
    return Money.fromMinorText(minor, currencyUnit(this.entry.currencyId)).toDecimalString();
  }

  private shareMembers(): ExpenseShareMemberView[] { return this.entry.shareMembers || []; }

  private settlements(): ExpenseShareSettlementView[] {
    return (this.entry.shareSettlements || []).filter((item: ExpenseShareSettlementView) => !item.deleted);
  }

  private canManage(): boolean {
    return !this.working && this.workspace !== undefined && this.entry.canEdit;
  }

  /** 当前方向可结算上限：收到归还按待收，退回超收按存活净收。 */
  private capacity(): bigint {
    const member = this.editingMember;
    if (member === undefined) { return BigInt(0); }
    return this.settleDirection === 'received' ? BigInt(member.pendingMinor) : BigInt(member.netReceivedMinor);
  }

  private toast(message: string): void {
    try { this.getUIContext().getPromptAction().showToast({ message: message }); }
    catch (error) { Diag.error('ExpenseSharePanel.toast', error); }
  }

  private async refresh(): Promise<void> {
    try { await this.onChanged(); }
    catch (_) { this.toast(I18nText.get($r('app.string.recovery_2'))); }
  }

  private settlementTime(item: ExpenseShareSettlementView): string {
    const local = new Date(item.occurredAtMs);
    return item.localDate + ' ' + String(local.getHours()).padStart(2, '0') + ':' + String(local.getMinutes()).padStart(2, '0');
  }

  private eligibleAccounts(): LedgerAccount[] {
    return this.accounts.filter((item: LedgerAccount) => item.currencyId === this.entry.currencyId);
  }

  private accountLabel(): string {
    const account = this.eligibleAccounts().find((item: LedgerAccount) => item.id === this.accountId);
    return account !== undefined ? account.name : I18nText.get($r('app.string.share_err_account'));
  }

  private openSettlement(member: ExpenseShareMemberView): void {
    if (!this.canManage()) { return; }
    this.editingMember = member;
    this.settleDirection = BigInt(member.pendingMinor) > BigInt(0) ? 'received' : 'returned';
    this.amountText = '';
    const now = new Date();
    const local = new Date(now.getTime() - now.getTimezoneOffset() * 60000);
    this.dateText = local.toISOString().substring(0, 10);
    this.timeText = local.toISOString().substring(11, 16);
    const eligible = this.eligibleAccounts();
    const own = eligible.some((item: LedgerAccount) => item.id === this.entry.accountId);
    this.accountId = own ? this.entry.accountId : eligible.length > 0 ? eligible[0].id : '';
    this.noteText = ''; this.formError = ''; this.amountError = '';
    this.measureBottomInset();
    this.showForm = true;
  }

  private pickAccount(): void {
    if (this.working) { return; }
    this.noteController.stopEditing();
    const eligible = this.eligibleAccounts();
    if (eligible.length === 0) {
      this.formError = I18nText.get($r('app.string.share_err_account'));
      return;
    }
    const names = eligible.map((item: LedgerAccount) => item.name);
    this.getUIContext().showTextPickerDialog({ range: names, selected: Math.max(0, eligible.findIndex((item: LedgerAccount) => item.id === this.accountId)),
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onAccept: (result: TextPickerResult) => {
        if (!this.active || !this.showForm) { return; }
        const index = typeof result.index === 'number' ? result.index : result.index[0];
        this.accountId = eligible[index]?.id || '';
      }
    });
  }

  private pickDateTime(): void {
    if (this.working) { return; }
    this.noteController.stopEditing();
    let accepted: Date | undefined = undefined;
    this.getUIContext().showDatePickerDialog({ selected: new Date(this.dateText + 'T' + this.timeText + ':00'),
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onDateAccept: (date: Date) => { accepted = date; },
      onDidDisappear: () => {
        if (!this.active || !this.showForm || accepted === undefined) { return; }
        this.pickTime(accepted);
      }
    });
  }

  private pickTime(selectedDate: Date): void {
    const dateText = `${selectedDate.getFullYear()}-${String(selectedDate.getMonth() + 1).padStart(2, '0')}-${String(selectedDate.getDate()).padStart(2, '0')}`;
    this.getUIContext().showTimePickerDialog({ selected: new Date(dateText + 'T' + this.timeText + ':00'), useMilitaryTime: true,
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onAccept: (result: TimePickerResult) => {
        if (!this.active || !this.showForm) { return; }
        this.dateText = dateText;
        this.timeText = String(result.hour ?? 0).padStart(2, '0') + ':' + String(result.minute ?? 0).padStart(2, '0');
      }
    });
  }

  private validateAmount(): Money | undefined {
    this.amountError = '';
    try {
      const amount = ExpenseAmountInput.nonnegative(this.amountText, currencyUnit(this.entry.currencyId));
      amount.toSafeMinorNumber();
      if (amount.minor <= BigInt(0)) { this.amountError = I18nText.get($r('app.string.recovery_6')); return undefined; }
      if (amount.minor > this.capacity()) {
        this.amountError = I18nText.get($r('app.string.share_settle_max_hint')) + ' ' +
          this.entry.currencySymbol + this.decimal(this.capacity().toString());
        return undefined;
      }
      return amount;
    } catch (_) { this.amountError = I18nText.get($r('app.string.recovery_7')); return undefined; }
  }

  private async save(): Promise<void> {
    const workspace = this.workspace;
    const member = this.editingMember;
    if (workspace === undefined || member === undefined || this.working) { return; }
    const amount = this.validateAmount();
    if (amount === undefined) { this.formScroller.scrollTo({ xOffset: 0, yOffset: 0 }); return; }
    this.noteController.stopEditing();
    this.working = true; this.formError = '';
    try {
      if (!/^\d{4}-\d{2}-\d{2}$/.test(this.dateText) || !/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(this.timeText)) {
        throw new Error('INVALID_SHARE_SETTLEMENT');
      }
      if (this.accountId.length === 0 || !this.eligibleAccounts().some((item: LedgerAccount) => item.id === this.accountId)) {
        throw new Error('SHARE_ACCOUNT_UNAVAILABLE');
      }
      const date = new Date(this.dateText + 'T' + this.timeText + ':00');
      const command: ShareSettlementCommand = { memberId: member.id, direction: this.settleDirection,
        accountId: this.accountId, amountMinor: amount.minor.toString(),
        occurredAtMs: date.getTime(), localDate: this.dateText, offsetMinutes: -date.getTimezoneOffset(), note: this.noteText };
      await workspace.saveShareSettlement(command);
      this.showForm = false;
      await this.refresh();
    } catch (error) {
      this.formError = expenseShareError(error as Error);
    }
    finally { this.working = false; }
  }

  private async undoSettlement(item: ExpenseShareSettlementView): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.working) { return; }
    let confirmed = false;
    try {
      const choice = await this.getUIContext().getPromptAction().showDialog({ title: $r('app.string.share_settlement_undo'),
        message: $r('app.string.share_settlement_undo_confirm'),
        buttons: [{ text: $r('app.string.calib_9'), color: '#666666' }, { text: $r('app.string.catmgmt_13'), color: '#E84026' }] });
      confirmed = choice.index === 1;
    } catch (_) { return; }
    if (!confirmed) { return; }
    this.working = true;
    try {
      await workspace.undoShareSettlement(item.id, item.version);
      await this.refresh();
    } catch (error) { this.toast(expenseShareError(error as Error)); }
    finally { this.working = false; }
  }

  private async measureBottomInset(): Promise<void> {
    this.bottomInset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.bottomInset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (_) { }
  }

  private formSheetOptions(): SheetOptions {
    const options: SheetOptions = { height: '75%', detents: ['75%'], showClose: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE_ONLY,
      shouldDismiss: (action: SheetDismiss) => { if (!this.working) { this.noteController.stopEditing(); action.dismiss(); } } };
    if (this.sheetMaterial !== undefined) {
      applyPopupMaterial(options, this.sheetMaterial);
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_card');
    }
    return options;
  }

  @Builder
  private chevron() {
    Image($r('app.media.lucide_chevron_right1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
  }

  @Builder
  private directionOption(direction: ShareSettlementDirection, label: string) {
    Button(label, { type: ButtonType.Capsule }).layoutWeight(1).height(36).fontSize('14fp')
      .fontColor(this.settleDirection === direction ? $r('app.color.xq_font_primary') : $r('app.color.xq_font_secondary'))
      .backgroundColor(this.settleDirection === direction ? $r('app.color.xq_app_surface_card') : Color.Transparent)
      .accessibilityText(label + (this.settleDirection === direction ? I18nText.get($r('app.string.recovery_10')) : ''))
      .onClick(() => { this.settleDirection = direction; this.amountError = ''; this.formError = ''; })
  }

  @Builder
  private memberRow(member: ExpenseShareMemberView) {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Text(member.name).fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            if (member.isSelf) {
              Text($r('app.string.share_self_name')).fontSize('10fp')
                .fontColor($r('app.color.xq_font_on_primary'))
                .padding({ left: 6, right: 6, top: 1, bottom: 1 }).borderRadius(8)
                .backgroundColor($r('app.color.xq_brand'))
            }
          }.constraintSize({ maxWidth: '100%' })
          Text(I18nText.get($r('app.string.share_member_share_label')) + ' ' + this.entry.currencySymbol + this.decimal(member.shareMinor))
            .fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
          if (BigInt(member.refundedMinor) > BigInt(0)) {
            Text(I18nText.get($r('app.string.share_member_refunded_label')) + ' ' + this.entry.currencySymbol + this.decimal(member.refundedMinor))
              .fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Column({ space: 4 }) {
          if (BigInt(member.pendingMinor) > BigInt(0)) {
            Row({ space: 4 }) {
              Text(I18nText.get($r('app.string.share_member_pending_label'))).fontSize('11fp')
                .fontColor($r('app.color.xq_font_secondary')).margin({ bottom: 1 })
              Text(this.entry.currencySymbol + this.decimal(member.pendingMinor))
                .fontSize('14fp').fontFamily('XiaoQiaoDINMedium').maxLines(1).minFontSize('11fp').maxFontSize('14fp')
                .fontColor($r('app.color.xq_font_emphasize'))
            }.alignItems(VerticalAlign.Bottom)
          } else if (BigInt(member.overpaidMinor) > BigInt(0)) {
            Row({ space: 4 }) {
              Text(I18nText.get($r('app.string.share_member_overpaid_label'))).fontSize('11fp')
                .fontColor($r('app.color.xq_font_secondary')).margin({ bottom: 1 })
              Text(this.entry.currencySymbol + this.decimal(member.overpaidMinor))
                .fontSize('14fp').fontFamily('XiaoQiaoDINMedium').maxLines(1).minFontSize('11fp').maxFontSize('14fp')
                .fontColor($r('app.color.xq_warning'))
            }.alignItems(VerticalAlign.Bottom)
          } else {
            Text($r('app.string.share_member_settled_label')).fontSize('12fp')
              .fontColor($r('app.color.xq_font_secondary'))
          }
          if (this.canManage() && (BigInt(member.pendingMinor) > BigInt(0) || BigInt(member.overpaidMinor) > BigInt(0))) {
            Button($r('app.string.share_settle_button'), { type: ButtonType.Capsule }).height(26).fontSize('11fp')
              .padding({ left: 10, right: 10 })
              .fontColor($r('app.color.xq_font_emphasize'))
              .backgroundColor($r('app.color.xq_app_surface_card'))
              .onClick(() => { this.openSettlement(member); })
          }
        }.alignItems(HorizontalAlign.End)
      }.width('100%').alignItems(VerticalAlign.Top)
    }.width('100%').padding(14).borderRadius(14).backgroundColor($r('app.color.xq_app_surface_page'))
      .id('share-member-' + member.id)
      .onClick(() => {
        if (BigInt(member.pendingMinor) > BigInt(0) || BigInt(member.overpaidMinor) > BigInt(0)) { this.openSettlement(member); }
      })
  }

  private settlementAmountColor(direction: string): Resource {
    return direction === 'received' ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_warning');
  }

  @Builder
  private settlementRow(item: ExpenseShareSettlementView) {
    Row({ space: 10 }) {
      Column({ space: 4 }) {
        Text(I18nText.get(item.direction === 'received' ? $r('app.string.share_settle_received') : $r('app.string.share_settle_returned')) +
          ' · ' + item.memberName).fontSize('13fp').fontColor($r('app.color.xq_font_primary')).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.settlementTime(item) + ' · ' + item.accountName).fontSize('11fp')
          .fontColor($r('app.color.xq_font_secondary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (item.note.length > 0) {
          Text(item.note).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      ManagementListAmount({
        currency: (item.direction === 'received' ? '+ ' : '− ') + this.entry.currencySymbol,
        amount: this.decimal(item.amountMinor),
        currencyColor: this.settlementAmountColor(item.direction),
        amountColor: this.settlementAmountColor(item.direction)
      })
      if (this.canManage()) {
        Button($r('app.string.share_settlement_undo'), { type: ButtonType.Capsule }).height(26).fontSize('11fp')
          .padding({ left: 10, right: 10 })
          .fontColor($r('app.color.xq_warning')).backgroundColor(Color.Transparent)
          .onClick(() => { this.undoSettlement(item); }).id('share-settlement-undo-' + item.id)
      }
    }.width('100%').padding(14).borderRadius(14).backgroundColor($r('app.color.xq_app_surface_page'))
      .id('share-settlement-' + item.id)
  }

  @Builder
  private form() {
    HdsNavigation() {
      Column({ space: 0 }) {
        Scroll(this.formScroller) {
          Column({ space: 16 }) {
            Row({ space: 4 }) {
              this.directionOption('received', I18nText.get($r('app.string.share_settle_received')))
              this.directionOption('returned', I18nText.get($r('app.string.share_settle_returned')))
            }.padding(4).width('100%').borderRadius(24).backgroundColor($r('app.color.xq_app_surface_page'))
            Column({ space: 16 }) {
              Column({ space: 8 }) {
                Text(this.editingMember?.name || '').fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
                MoneyAmountField({ value: this.amountText, fieldId: 'share-settlement-amount', currency: currencyUnit(this.entry.currencyId),
                  currencySymbol: this.entry.currencySymbol, symbolSize: 22,
                  fontSize: '36fp', fontFamily: 'XiaoQiaoDINBold', fieldHeight: 60,
                  placeholder: '0.00', disabled: this.working,
                  onChange: () => { this.amountError = ''; this.formError = ''; } })
                Row({ space: 8 }) {
                  Text(I18nText.get($r('app.string.share_settle_max_hint')) + ' ' + this.entry.currencySymbol +
                    this.decimal(this.capacity().toString()))
                    .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
                  if (this.capacity() > BigInt(0)) {
                    Button($r('app.string.split_fill_remaining'), { type: ButtonType.Capsule }).height(32).padding({ left: 10, right: 10 }).fontSize('12fp')
                      .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_page'))
                      .onClick(() => { this.amountText = this.decimal(this.capacity().toString()); this.amountError = ''; })
                  }
                }.width('100%')
                if (this.amountError.length > 0) {
                  Text(this.amountError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%').id('share-settlement-amount-error')
                }
              }.width('100%').padding({ top: 4, bottom: 4 })
              Row({ space: 10 }) {
                Image($r('app.media.lucide_wallet_cards1')).width(18).height(18).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
                Text($r('app.string.recovery_3')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                Blank()
                Text(this.accountLabel()).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                  .textAlign(TextAlign.End).maxLines(2).constraintSize({ maxWidth: '50%' })
                this.chevron()
              }.width('100%').constraintSize({ minHeight: 48 }).padding({ left: 14, right: 14 })
                .backgroundColor($r('app.color.xq_exchange_form_field_background'))
                .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
                .onClick(() => { this.pickAccount(); })
                .accessibilityText(I18nText.get($r('app.string.recovery_17')) + this.accountLabel()).id('share-settlement-account')
              Row({ space: 10 }) {
                Image($r('app.media.lucide_calendar_check1')).width(18).height(18).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
                Text($r('app.string.recovery_18')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                Blank()
                Text(this.dateText + ' ' + this.timeText).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                  .textAlign(TextAlign.End).maxLines(2).constraintSize({ maxWidth: '56%' })
                this.chevron()
              }.width('100%').constraintSize({ minHeight: 48 }).padding({ left: 14, right: 14 })
                .backgroundColor($r('app.color.xq_exchange_form_field_background'))
                .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
                .onClick(() => { this.pickDateTime(); })
                .accessibilityText($r('app.string.recovery_19')).id('share-settlement-date')
              Row({ space: 12 }) {
                TextInput({ text: this.noteText, placeholder: $r('app.string.recovery_20'), controller: this.noteController })
                  .layoutWeight(1).height(48).fontSize('14fp').placeholderFont({ size: '14fp' }).maxLength(100).fontColor($r('app.color.xq_font_primary'))
                  .padding({ left: 14, right: 14 }).caretColor($r('app.color.xq_brand'))
                  .backgroundColor($r('app.color.xq_exchange_form_field_background'))
                  .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
                  .onChange((value: string) => { this.noteText = value; }).onSubmit(() => { this.noteController.stopEditing(); })
                  .id('share-settlement-note')
              }.width('100%').alignItems(VerticalAlign.Center)
              if (this.formError.length > 0) {
                Text(this.formError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%').id('share-settlement-form-error')
              }
              Button(this.settleDirection === 'received' ? $r('app.string.share_settle_button') : $r('app.string.share_settle_returned'),
                { type: ButtonType.Capsule })
                .height(48).width('100%').fontSize('14fp').fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand')).enabled(!this.working)
                .onClick(() => { this.save(); }).id('share-settlement-save')
            }.width('100%').padding(12).borderRadius(16).backgroundColor($r('app.color.xq_exchange_form_panel_background'))
          }.width('100%').enabled(!this.working)
        }.layoutWeight(1).width('100%').align(Alignment.TopStart).scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
          .padding({ bottom: this.bottomInset })
          .onAppear(() => { this.formScroller.scrollTo({ xOffset: 0, yOffset: 0 }); })
      }.padding({ left: 16, right: 16, top: 12, bottom: 0 }).width('100%').height('100%')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        .onDisAppear(() => { this.noteController.stopEditing(); })
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.share_title') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.noteController.stopEditing(); this.showForm = false; }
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

  build() {
    if (this.shareMembers().length > 0) {
      Column({ space: 10 }) {
        Row({ space: 6 }) {
          Image($r('app.media.lucide_users1')).width(14).height(14).draggable(false)
            .fillColor($r('app.color.xq_icon_secondary'))
          Text($r('app.string.share_title')).fontSize('13fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_secondary'))
        }.width('100%').padding({ left: 8, right: 8 })
        ForEach(this.shareMembers(), (member: ExpenseShareMemberView) => {
          this.memberRow(member)
        }, (member: ExpenseShareMemberView) => JSON.stringify([member.id, member.name, member.isSelf,
          member.shareMinor, member.bookShareMinor, member.refundedMinor, member.netReceivedMinor,
          member.pendingMinor, member.overpaidMinor, member.sortOrder]))
        if (this.settlements().length > 0) {
          Text($r('app.string.share_settlements_title')).fontSize('13fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8, top: 4 })
          ForEach(this.settlements(), (item: ExpenseShareSettlementView) => {
            this.settlementRow(item)
          }, (item: ExpenseShareSettlementView) => item.id + ':' + item.version)
        }
      }.width('100%').padding({ top: 16, bottom: 12 }).enabled(!this.working)
        .id('expense-share-panel')
        .bindSheet($$this.showForm, this.form(), this.formSheetOptions())
    }
  }
}
