import { BookCoverColors, bookCoverColors } from '../presentation/books/BookCoverResources';
import { SupportPageKind } from '../presentation/support/SupportContent';
import { adaptiveColumns } from '../presentation/layout/AdaptiveGrid';
import { summaryValue, summaryStatus } from '../presentation/profile/PersonalSummaryState';
import { Money } from '../core/money/Money';
import { authentication } from '@kit.AccountKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { CurrencyUnit } from '../core/money/CurrencyUnit';
import { LedgerUsageSummary } from '../domain/model/LedgerSnapshot';
import { HuaweiAccountConnection } from '../data/cloud/HuaweiCloudBackup';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { Diag } from '../data/Diag';

export interface MyOperationCounts {
  pendingShares: number;
  ongoingRules: number;
  ongoingInstallments: number;
  pendingReimbursements: number;
}

@Component
export struct LocalBackupPage {
  @Prop @Watch('readyChanged') ready: boolean = false;
  @Prop @Watch('personalChanged') active: boolean = false;
  @Prop @Watch('personalChanged') refreshToken: number = 0;
  @Prop netMinor: string = '';
  @Prop netLoading: boolean = false;
  @Prop netError: string = '';
  onRetryAssets: () => void = () => {};
  // Visual hook only; billing/entitlement integration is intentionally not implemented yet.
  @Prop paidEdition: boolean = false;
  @Prop usage: LedgerUsageSummary | undefined = undefined;
  @Prop usageLoading: boolean = false;
  @Prop usageError: string = '';
  onRetryUsage: () => void = () => {};
  @State private connected: boolean = false;
  @State private nickName: string = '';
  @State private avatarUri: string = '';
  @State private avatarFailed: boolean = false;
  @State private loginBusy: boolean = false;
  @State private revokeBusy: boolean = false;
  private appeared: boolean = false;
  private personalRequest: number = 0;

  @Prop busy: boolean = false;
  @Prop operationCounts: MyOperationCounts | undefined = undefined;
  @Prop pendingPrepaidCount: number = -1;
  onOpenBackupRestore: () => void = () => {};
  onOpenSpendingNatures: () => void = () => {};
  onOpenCategories: () => void = () => {};
  onOpenTags: () => void = () => {};
  onOpenImport: () => void = () => {};
  onOpenExport: () => void = () => {};
  onOpenHuaweiCloud: () => void = () => {};
  onOpenMembership: () => void = () => {};
  onOpenSettings: () => void = () => {};
  onOpenSupport: (kind: SupportPageKind, offset: number) => void = () => {};
  supportReturnOffset: number = 0;
  onSupportScrollRestored: () => void = () => {};
  private supportScrollRestored: boolean = false;
  onOpenBooks: () => void = () => {};
  onOpenAccounts: () => void = () => {};
  onOpenBudget: () => void = () => {};
  onOpenStatistics: () => void = () => {};
  onOpenRecords: () => void = () => {};
  onOpenExchangeRates: () => void = () => {};
  onOpenShareManage: () => void = () => {};
  onOpenRecurrenceManage: () => void = () => {};
  onOpenInstallmentManage: () => void = () => {};
  onOpenPrepaid: (mode: 'consume' | 'refund' | '') => void = () => {};
  onOpenPendingReimbursements: () => void = () => {};

  @State private shortcutColumns: number = 4;
  @State private operationColumns: number = 2;
  @State private shortcutFontScale: number = 1;
  @State private headerOffset: number = 0;
  @State private headerCollapsed: boolean = false;
  @State private compactBadgeWidth: number = 96;
  @State private compactBadgeHeight: number = 20;
  @State private compactActionWidth: number = 50;
  @State private compactActionHeight: number = 15;
  private avatarRestBottomGlobal: number = Number.POSITIVE_INFINITY;
  private scrollViewportTop: number = 0;
  @State private memberBadgeWidth: number = 103;
  @State private memberBadgeHeight: number = 19;
  @State private memberActionWidth: number = 52;
  @State private memberActionHeight: number = 16;

  private readonly headerHeight: number = 340;
  private readonly scroller: Scroller = new Scroller();

  private readonly accountChanged: () => void = () => { this.personalChanged(); };
  aboutToAppear(): void {
    this.appeared = true;
    HuaweiAccountConnection.onChange(this.accountChanged);
    this.personalChanged();
  }
  aboutToDisappear(): void {
    this.appeared = false;
    this.personalRequest++;
    HuaweiAccountConnection.offChange(this.accountChanged);
  }
  private readyChanged(): void { if (this.ready) { this.personalChanged(); } }
  private personalChanged(): void { if (this.active) { this.refreshPersonal(); } }

  private async refreshPersonal(): Promise<void> {
    const version = ++this.personalRequest;
    try {
      const host = this.getUIContext().getHostContext();
      if (host === undefined) { return; }
      HuaweiAccountConnection.initialize(host);
      await HuaweiAccountConnection.current();
      const profile = HuaweiAccountConnection.profile();
      if (version === this.personalRequest) {
        this.connected = true; this.nickName = profile.nickName; this.avatarUri = profile.avatarUri; this.avatarFailed = false;
      }
    } catch (_) {
      if (version === this.personalRequest) { this.connected = false; this.nickName = ''; this.avatarUri = ''; this.avatarFailed = false; }
    }
  }

  private async login(): Promise<void> {
    if (this.busy || this.loginBusy) { return; }
    const host = this.getUIContext().getHostContext();
    if (host === undefined) { return; }
    this.loginBusy = true;
    try {
      HuaweiAccountConnection.initialize(host);
      try {
        // Revoke any stale grant first so the system consent sheet for avatar/nickname is shown again.
        const cancel = new authentication.HuaweiIDProvider().createCancelAuthorizationRequest();
        cancel.state = util.generateRandomUUID();
        await new authentication.AuthenticationController(host).executeRequest(cancel);
      } catch (cancelError) { Diag.error('LocalBackupPage.login.cancelAuthorization', cancelError); }
      const request = new authentication.HuaweiIDProvider().createLoginWithHuaweiIDRequest();
      request.forceLogin = true;
      request.state = util.generateRandomUUID();
      const response = await new authentication.AuthenticationController(host).executeRequest(request) as authentication.LoginWithHuaweiIDResponse;
      if (response.data === undefined || response.state !== request.state) { throw new Error('HUAWEI_LOGIN_INVALID'); }
      HuaweiAccountConnection.connect(response.data.openID);
      try { await HuaweiAccountConnection.loadProfile(host, true); }
      catch (_) { /* Optional profile consent must not undo a successful sign-in. */ }
      if (this.appeared) { await this.refreshPersonal(); }
    } catch (error) {
      if (this.appeared) {
        const code = (error as BusinessError).code;
        let message = this.resString($r('app.string.my_login_incomplete'));
        if (code === 1001502012 || code === 1005300001) { message = this.resString($r('app.string.my_login_cancelled')); }
        else if (code === 1001500001 || code === 1001502003) { message = this.resString($r('app.string.my_login_identity_failed')); }
        else if (code === 1001502005) { message = this.resString($r('app.string.my_login_network_unavailable')); }
        try { this.getUIContext().getPromptAction().showToast({ message: message }); }
        catch (toastError) { Diag.error('LocalBackupPage.login', toastError); }
      }
    } finally { this.loginBusy = false; }
  }

  private recordedDays(): string {
    if (this.usage === undefined) { return '1'; }
    const first = this.usage.firstEntryDate;
    if (first.length === 0) { return '1'; }
    const parts = first.split('-').map((value: string) => Number(value));
    const today = new Date();
    const days = Math.floor((Date.UTC(today.getFullYear(), today.getMonth(), today.getDate()) -
      Date.UTC(parts[0], parts[1] - 1, parts[2])) / 86400000) + 1;
    return Math.max(1, days).toString();
  }

  private netAssets(): string {
    if (this.netMinor.length === 0) { return '—'; }
    const parts = Money.fromMinorText(this.netMinor, new CurrencyUnit('CNY', 'CNY', 2)).toDecimalString().split('.');
    return parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, ',') + '.' + parts[1];
  }

  private paidProfileCard(): boolean { return this.connected && this.paidEdition; }

  private resString(res: Resource): string {
    const host = this.getUIContext().getHostContext();
    if (host === undefined) { return ''; }
    try { return host.resourceManager.getStringSync(res.id); } catch (_) { return ''; }
  }

  // Only the column kind is a builder argument. Read reactive props inside each UI expression,
  // so conditional status nodes do not retain primitive loading/error snapshots.
  @Builder
  private personalStat(kind: number) {
    Column({ space: 6 }) {
      Text(summaryValue(kind === 0 ? this.recordedDays() : kind === 1 ? this.usage?.entryCount || '0' : this.netAssets(),
        kind === 2 ? this.netMinor.length > 0 : this.usage !== undefined,
        kind === 2 ? this.netLoading : this.usageLoading, kind === 2 ? this.netError : this.usageError))
        .fontSize('20fp').fontFamily('XiaoQiaoDINMedium').fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.xq_font_primary')).maxLines(1).minFontSize('14fp').maxFontSize('20fp')
        .width('100%').height(30).textAlign(TextAlign.Center).textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(kind === 0 ? $r('app.string.my_stat_days') : kind === 1 ? $r('app.string.my_stat_entries') : $r('app.string.my_stat_net_assets')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
      if (summaryStatus(kind === 2 ? this.netMinor.length > 0 : this.usage !== undefined,
        kind === 2 ? this.netLoading : this.usageLoading, kind === 2 ? this.netError : this.usageError).length > 0) {
        Text(summaryStatus(kind === 2 ? this.netMinor.length > 0 : this.usage !== undefined,
          kind === 2 ? this.netLoading : this.usageLoading, kind === 2 ? this.netError : this.usageError)).fontSize('10fp')
          .fontColor((kind === 2 ? this.netLoading : this.usageLoading) ? $r('app.color.xq_font_secondary') : $r('app.color.xq_font_emphasize'))
      }
    }.layoutWeight(1).alignItems(HorizontalAlign.Center)
  }

  private memberBadgeContour(widthVp: number, heightVp: number): string {
    const width = this.getUIContext().vp2px(widthVp);
    const height = this.getUIContext().vp2px(heightVp);
    // A slanted lower-left edge and shaped right cap follow the supplied reference, in px.
    return 'M ' + height * 0.40 + ',0 H ' + (width - height * 0.40) +
      ' Q ' + width + ',0 ' + (width - height * 0.10) + ',' + height * 0.40 +
      ' L ' + (width - height * 0.25) + ',' + height * 0.78 +
      ' Q ' + (width - height * 0.35) + ',' + height + ' ' + (width - height * 0.60) + ',' + height +
      ' H 0 L ' + height * 0.16 + ',' + height * 0.25 +
      ' Q ' + height * 0.20 + ',0 ' + height * 0.40 + ',0 Z';
  }

  @Builder
  private memberActionLabel(compact: boolean = false) {
    Stack({ alignContent: Alignment.Start }) {
      Path().commands(this.memberBadgeContour(compact ? this.compactActionWidth : this.memberActionWidth,
        compact ? this.compactActionHeight : this.memberActionHeight))
        .width(compact ? this.compactActionWidth : this.memberActionWidth)
        .height(compact ? this.compactActionHeight : this.memberActionHeight)
        .fill(this.paidEdition ? '#FFD18F' : '#D6D9DF').strokeWidth(0)
        .hitTestBehavior(HitTestMode.None)
      Text(this.paidEdition ? $r('app.string.my_member_center') : $r('app.string.my_open_membership')).fontSize('10fp').fontFamily('YouSheBiaoTiHei')
        .lineHeight(compact ? '15fp' : '16fp').fontWeight(FontWeight.Regular).fontColor(this.paidEdition ? '#372211' : '#292D34')
        .padding({ left: compact ? 6 : 7, right: compact ? 4 : 7 }).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .onAreaChange((_old: Area, area: Area) => {
          const width = Number(area.width); const height = Number(area.height);
          if (compact) {
            if (width > 0 && Math.abs(width - this.compactActionWidth) > 0.25) { this.compactActionWidth = width; }
            if (height > 0 && Math.abs(height - this.compactActionHeight) > 0.25) { this.compactActionHeight = height; }
            return;
          }
          if (width > 0 && Math.abs(width - this.memberActionWidth) > 0.25) { this.memberActionWidth = width; }
          if (height > 0 && Math.abs(height - this.memberActionHeight) > 0.25) { this.memberActionHeight = height; }
        })
    }.constraintSize({ maxWidth: '100%' })
  }

  @Builder
  private memberBadge() {
    Stack({ alignContent: Alignment.TopStart }) {
      Path().commands(this.memberBadgeContour(this.memberBadgeWidth,this.memberBadgeHeight))
        .width(this.memberBadgeWidth).height(this.memberBadgeHeight).fill(this.paidEdition ? '#402716' : '#34383F').strokeWidth(0)
        .hitTestBehavior(HitTestMode.None)
      Row({ space: 2.5 }) {
        Image($r('app.media.vip_wordmark')).width(26).height(11.6).objectFit(ImageFit.Contain).flexShrink(0).draggable(false)
          .fillColor(this.paidEdition ? '#FFD18F' : '#D6D9DF')
        this.memberActionLabel()
      }.constraintSize({ minHeight: 19, maxWidth: '100%' }).padding({ left: 17, right: 4, top: 1.5, bottom: 1.5 })
        .alignItems(VerticalAlign.Center)
        .onAreaChange((_old: Area, area: Area) => {
          const width = Number(area.width); const height = Number(area.height);
          if (width > 0 && Math.abs(width - this.memberBadgeWidth) > 0.25) { this.memberBadgeWidth = width; }
          if (height > 0 && Math.abs(height - this.memberBadgeHeight) > 0.25) { this.memberBadgeHeight = height; }
        })
      // Overlay is deliberately larger than the bar and extends beyond its upper-left edge.
      Image(this.paidEdition ? $r('app.media.vip_emblem') : $r('app.media.vip_emblem_silver')).draggable(false)
        .width(21).height(21).objectFit(ImageFit.Contain).position({ x: -4, y: -4 })
        .hitTestBehavior(HitTestMode.None)
    }.constraintSize({ maxWidth: '100%' }).clip(false)
      .accessibilityText(this.paidEdition ? $r('app.string.my_member_center_acc') : $r('app.string.my_open_membership_acc'))
  }

  // Once signed in, the whole header leads to the member center; cloud backup is reached from there.
  private openAccountEntry(): void {
    if (this.connected) { this.onOpenMembership(); } else { this.login(); }
  }

  private toast(res: Resource): void {
    try { this.getUIContext().getPromptAction().showToast({ message: this.resString(res) }); }
    catch (error) { Diag.error('LocalBackupPage.toast', error); }
  }

  private async revokeAuthorization(): Promise<void> {
    if (this.busy || this.loginBusy || this.revokeBusy) { return; }
    const host = this.getUIContext().getHostContext();
    if (host === undefined) { return; }
    this.revokeBusy = true;
    try {
      const request = new authentication.HuaweiIDProvider().createCancelAuthorizationRequest();
      request.state = util.generateRandomUUID();
      const response = await new authentication.AuthenticationController(host).executeRequest(request) as authentication.CancelAuthorizationResponse;
      if (response.state !== request.state) { throw new Error('ACCOUNT_REVOKE_STATE_MISMATCH'); }
      HuaweiAccountConnection.disconnect();
      if (this.appeared) {
        this.connected = false; this.nickName = ''; this.avatarUri = ''; this.avatarFailed = false;
        this.toast($r('app.string.cloud_11'));
      }
    } catch (error) {
      Diag.error('LocalBackupPage.revokeAuthorization', error);
      if (this.appeared) { this.toast($r('app.string.cloud_12')); }
    } finally { this.revokeBusy = false; }
  }

  // The avatar row's rest position and the scroll viewport top are both window-global vp values,
  // so their difference is the scroll offset at which the avatar row bottom crosses the bar bottom.
  private refreshHeaderCollapse(): void {
    const offset = this.scroller.currentOffset().yOffset;
    const collapsed = offset >= this.avatarRestBottomGlobal - this.scrollViewportTop;
    if (collapsed !== this.headerCollapsed) { this.headerCollapsed = collapsed; }
  }

  @Builder
  private profileAvatar(size: number) {
    Stack() {
      if (this.connected && this.avatarUri.length > 0 && !this.avatarFailed) {
        Image(this.avatarUri).width(size).height(size).objectFit(ImageFit.Cover).draggable(false)
          .onError(() => { this.avatarFailed = true; })
      } else {
        Image($r('app.media.mascot_profile_avatar')).width(size).height(size).objectFit(ImageFit.Cover).draggable(false)
      }
      if (this.loginBusy) {
        // Immediate tap feedback while the system authorization sheet is still opening.
        Column().width(size).height(size).backgroundColor('#59000000')
        LoadingProgress().width(size * 0.45).height(size * 0.45).color(Color.White)
      }
    }.width(size).height(size).borderRadius(size / 2).clip(true)
      .accessibilityLevel('no-hide-descendants')
  }

  @Builder
  private compactMemberBadge() {
    Stack({ alignContent: Alignment.TopStart }) {
      Path().commands(this.memberBadgeContour(this.compactBadgeWidth, this.compactBadgeHeight))
        .width(this.compactBadgeWidth).height(this.compactBadgeHeight)
        .fill(this.paidEdition ? '#402716' : '#34383F').strokeWidth(0)
        .hitTestBehavior(HitTestMode.None)
      Row({ space: 2 }) {
        Image($r('app.media.vip_wordmark')).width(24).height(10.7).objectFit(ImageFit.Contain).flexShrink(0).draggable(false)
          .fillColor(this.paidEdition ? '#FFD18F' : '#D6D9DF')
        this.memberActionLabel(true)
      }.constraintSize({ minHeight: 20, maxWidth: '100%' }).padding({ left: 16, right: 3, top: 2, bottom: 2 })
        .alignItems(VerticalAlign.Center)
        .onAreaChange((_oldArea: Area, area: Area) => {
          const width = Number(area.width); const height = Number(area.height);
          if (width > 0 && Math.abs(width - this.compactBadgeWidth) > 0.25) { this.compactBadgeWidth = width; }
          if (height > 0 && Math.abs(height - this.compactBadgeHeight) > 0.25) { this.compactBadgeHeight = height; }
        })
      Image(this.paidEdition ? $r('app.media.vip_emblem') : $r('app.media.vip_emblem_silver')).draggable(false)
        .width(18).height(18).objectFit(ImageFit.Contain).position({ x: -4, y: -4 })
        .hitTestBehavior(HitTestMode.None)
    }.constraintSize({ maxWidth: '100%' }).clip(false)
      .accessibilityText(this.paidEdition ? $r('app.string.my_member_center_acc') : $r('app.string.my_open_membership_acc'))
  }

  @Builder
  private compactProfileBar() {
    if (this.headerCollapsed) {
      Row() {
        Row({ space: 8 }) {
          this.profileAvatar(28)
          Text(this.connected ? this.nickName || this.resString($r('app.string.my_huawei_account_user')) : $r('app.string.my_not_signed_in')).fontSize('16fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 150 })
          if (this.connected) {
            this.compactMemberBadge()
          }
        }.margin({ left: 16, right: 64 }).alignItems(VerticalAlign.Center)
          .enabled(!this.busy && !this.loginBusy)
          .onClick(() => { this.openAccountEntry(); })
          .accessibilityText(this.connected ? $r('app.string.my_member_center_acc') : $r('app.string.my_sign_in_huawei'))
          .id('my-compact-profile')
      }.width('100%')
        .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.Friction }))
    }
  }

  @Builder
  private personalHeader() {
    Column({ space: 24 }) {
      Row({ space: 16 }) {
        this.profileAvatar(56)
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            Text(this.connected ? this.nickName || this.resString($r('app.string.my_huawei_account_user')) : $r('app.string.my_not_signed_in')).fontSize('20fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)
          }.width('100%').alignItems(VerticalAlign.Center)
          if (this.connected) {
            this.memberBadge()
          } else {
            Text($r('app.string.my_tap_to_sign_in')).fontSize('12fp')
              .fontColor($r('app.color.xq_font_secondary')).maxLines(2).width('100%')
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Image($r('app.media.lucide_chevron_right1')).width(20).height(20).flexShrink(0).draggable(false)
          .fillColor($r('app.color.xq_icon_tertiary'))
      }.width('100%').alignItems(VerticalAlign.Center).enabled(!this.busy && !this.loginBusy)
        .onClick(() => { this.openAccountEntry(); }).id('my-account-header')
        .onAreaChange((_oldArea: Area, area: Area) => {
          // Rest-position capture: globalPosition plus the live offset reconstructs the unscrolled bottom.
          this.avatarRestBottomGlobal = Number(area.globalPosition.y) + Number(area.height) +
            this.scroller.currentOffset().yOffset;
          this.refreshHeaderCollapse();
        })
        .accessibilityText(this.connected ? $r('app.string.my_member_center_acc') : $r('app.string.my_sign_in_huawei'))
      Row() {
        this.personalStat(0)
        Divider().vertical(true).height(28).color($r('app.color.xq_app_divider_subtle'))
        this.personalStat(1)
        Divider().vertical(true).height(28).color($r('app.color.xq_app_divider_subtle'))
        this.personalStat(2)
      }.width('100%').alignItems(VerticalAlign.Center)
      if (this.usageError.length > 0 && !this.usageLoading) {
        Button($r('app.string.my_usage_error_retry', this.usageError)).fontSize('12fp').fontColor($r('app.color.xq_font_emphasize'))
          .backgroundColor(Color.Transparent).enabled(!this.usageLoading).onClick(() => { this.onRetryUsage(); })
      }
      if (this.netError.length > 0 && !this.netLoading) {
        Button($r('app.string.my_net_assets_error_retry', this.netError)).fontSize('12fp').fontColor($r('app.color.xq_font_emphasize'))
          .backgroundColor(Color.Transparent).onClick(() => { this.onRetryAssets(); })
      }
    }.width('100%').padding({ left: 4, right: 4, top: 8, bottom: 24 })
  }


  @Builder
  private shortcut(icon: Resource, label: Resource, componentId: string, action: () => void) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 8 }) {
        Image(icon).width(36).height(36).objectFit(ImageFit.Contain).draggable(false)
        Text(label).fontSize('12fp').fontColor($r('app.color.xq_font_primary')).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%').textAlign(TextAlign.Center)
      }.width('100%').justifyContent(FlexAlign.Center)
    }.width((100 / this.shortcutColumns).toString() + '%').height(76 + 20 * (this.shortcutFontScale - 1)).padding({ left: 2, right: 2 }).borderRadius(12).backgroundColor(Color.Transparent)
      .enabled(this.ready && !this.busy).accessibilityText(label).id(componentId).onClick(action)
  }

  @Builder
  private shortcuts() {
    Flex({ wrap: FlexWrap.Wrap }) {
      this.shortcut($r('app.media.mine_icon_ledgers'), $r('app.string.my_shortcut_books'), 'my-books', this.onOpenBooks)
      this.shortcut($r('app.media.mine_icon_categories'), $r('app.string.my_shortcut_categories'), 'settings-categories', this.onOpenCategories)
      this.shortcut($r('app.media.mine_icon_budget_categories'), $r('app.string.my_shortcut_spending_natures'), 'settings-spending-natures', this.onOpenSpendingNatures)
      this.shortcut($r('app.media.mine_icon_budgets'), $r('app.string.my_shortcut_budget'), 'my-budget', this.onOpenBudget)
      this.shortcut($r('app.media.mine_icon_records'), $r('app.string.my_shortcut_records'), 'my-records', this.onOpenRecords)
      this.shortcut($r('app.media.mine_icon_tags'), $r('app.string.my_shortcut_tags'), 'settings-tags', this.onOpenTags)
      this.shortcut($r('app.media.mine_icon_exchange_rates'), $r('app.string.my_shortcut_exchange_rates'), 'my-exchange-rates', this.onOpenExchangeRates)
    }.width('100%').padding(12).borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
      .onAreaChange((_oldArea: Area, area: Area) => {
        const ui = this.getUIContext();
        this.shortcutFontScale = Math.max(1, ui.fp2px(12) / ui.vp2px(12));
        // Flex's measured width includes its 12 vp padding on both sides.
        this.shortcutColumns = adaptiveColumns(Number(area.width) - 24, 72, 0, 7, this.shortcutFontScale);
        this.operationColumns = adaptiveColumns(Number(area.width) - 24, 132, 0, 2, this.shortcutFontScale);
      })
  }

  @Builder
  private navigationCell(icon: Resource, label: Resource, componentId: string, action: () => void,
    requiresLedger: boolean = true) {
    Button({ type: ButtonType.Normal }) {
      Stack() {
        // Mask the outer edge of the native feedback with the enclosing card color.
        Row()
          .width('100%').height('100%').borderRadius(20)
          .border({ width: 4, color: $r('app.color.xq_app_surface_card') })
          .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
        Row({ space: 12 }) {
          Image(icon).width(20).height(20).fillColor($r('app.color.xq_icon_secondary')).flexShrink(0).draggable(false)
          Text(label).fontSize('14fp').fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_primary'))
            .layoutWeight(1).textAlign(TextAlign.Start).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Image($r('app.media.lucide_chevron_right1')).width(16).height(16).draggable(false)
            .fillColor($r('app.color.xq_icon_tertiary')).flexShrink(0)
        }.width('100%').height('100%').padding({ left: 16, right: 16 }).alignItems(VerticalAlign.Center)
      }.width('100%').height('100%')
    }.width('100%').height(52).padding(0).borderRadius(20).clip(true)
      .fontColor($r('app.color.xq_font_primary')).backgroundColor(Color.Transparent).enabled((!requiresLedger || this.ready) && !this.busy)
      .accessibilityText(label).id(componentId).onClick(() => { if ((!requiresLedger || this.ready) && !this.busy) { action(); } })
  }

  @Builder
  private navigationDivider() {
    Divider().color($r('app.color.xq_app_divider_subtle')).margin({ left: 48, right: 16 })
  }

  @Builder
  private dataNavigationCard() {
    Column() {
      this.navigationCell($r('app.media.lucide_file_input1'), $r('app.string.my_nav_import'), 'settings-ledger-import', this.onOpenImport)
      this.navigationDivider()
      this.navigationCell($r('app.media.lucide_file_output1'), $r('app.string.my_nav_export'), 'settings-ledger-export', this.onOpenExport)
      this.navigationDivider()
      this.navigationCell($r('app.media.lucide_database_backup1'), $r('app.string.my_nav_backup_restore'), 'my-backup-restore', this.onOpenBackupRestore)
    }.width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
      .id('my-data-card')
  }

  private operationBadgeCount(componentId: string): number {
    if (componentId === 'my-share-manage') { return this.operationCounts?.pendingShares ?? 0; }
    if (componentId === 'my-recurring-manage') { return this.operationCounts?.ongoingRules ?? 0; }
    if (componentId === 'my-installment-manage') { return this.operationCounts?.ongoingInstallments ?? 0; }
    if (componentId === 'my-prepaid-all') { return this.pendingPrepaidCount; }
    if (componentId === 'my-pending-reimbursements') { return this.operationCounts?.pendingReimbursements ?? 0; }
    return 0;
  }

  @Builder
  private operationShortcut(icon: Resource, label: Resource, componentId: string, action: () => void,
    palette: BookCoverColors) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 8 }) {
        Stack() {
          Image(icon).width(16).height(16).fillColor(palette.ink).draggable(false)
        }.width(26).height(26).borderRadius(8).backgroundColor(palette.cover).flexShrink(0)
          .accessibilityLevel('no-hide-descendants')
        Text(label).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
          .textAlign(TextAlign.Start).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.operationBadgeCount(componentId) > 0) {
          Text(this.operationBadgeCount(componentId) > 99 ? '99+' : this.operationBadgeCount(componentId).toString()).fontSize('11fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_primary')).backgroundColor(palette.cover)
            .constraintSize({ minWidth: 18, minHeight: 18 }).padding({ left: 4, right: 4 })
            .borderRadius(4).textAlign(TextAlign.Center).flexShrink(0)
            .accessibilityLevel('no').id(componentId + '-badge')
        }
      }.width('100%').alignItems(VerticalAlign.Center)
    }.width((100 / this.operationColumns).toString() + '%')
      .constraintSize({ minHeight: 44 }).padding({ left: 8, right: 8, top: 6, bottom: 6 })
      .borderRadius(8).fontColor($r('app.color.xq_font_primary')).backgroundColor(Color.Transparent).enabled(this.ready && !this.busy)
      .accessibilityText(label).accessibilityDescription(this.operationBadgeCount(componentId) > 0 ? this.operationBadgeCount(componentId).toString() : '').id(componentId).onClick(() => { if (this.ready && !this.busy) { action(); } })
  }

  @Builder
  private prepaidAction(label: Resource, description: Resource, mode: 'consume' | 'refund') {
    Button({ type: ButtonType.Normal }) {
      Text(label).fontSize('13fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_emphasize'))
        .textAlign(TextAlign.Center).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.constraintSize({ minWidth: 44, minHeight: 44, maxWidth: '48%' })
      .padding({ left: 6, right: 6, top: 4, bottom: 4 })
      .borderRadius(8).fontColor($r('app.color.xq_font_emphasize')).backgroundColor(Color.Transparent)
      .enabled(this.ready && !this.busy).accessibilityText(description).id('my-prepaid-' + mode)
      .onClick(() => { if (this.ready && !this.busy) { this.onOpenPrepaid(mode); } })
  }

  @Builder
  private prepaidShortcuts() {
    Column() {
      Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
        .margin({ left: 8, right: 8, top: 4, bottom: 4 })
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        this.operationShortcut($r('app.media.lucide_wallet1'), $r('app.string.seed_prepaid'), 'my-prepaid-all',
          () => { this.onOpenPrepaid(''); }, bookCoverColors('lagoon'))
        Row() {
          this.prepaidAction($r('app.string.swipe_1'), $r('app.string.prepaid_3'), 'consume')
          Divider().vertical(true).height(12).strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
            .flexShrink(0).accessibilityLevel('no')
          this.prepaidAction($r('app.string.recovery_4'), $r('app.string.prepaid_4'), 'refund')
        }.width(this.operationColumns === 1 ? '100%' : '50%').padding({ right: 4 })
          .justifyContent(FlexAlign.End).alignItems(VerticalAlign.Center)
      }.width('100%')
    }.width('100%')
  }

  @Builder
  private operationsCard() {
    Flex({ wrap: FlexWrap.Wrap }) {
      this.operationShortcut($r('app.media.lucide_users1'), $r('app.string.share_title'), 'my-share-manage', this.onOpenShareManage, bookCoverColors('lilac'))
      this.operationShortcut($r('app.media.lucide_calendar_sync1'), $r('app.string.recurring_title'), 'my-recurring-manage', this.onOpenRecurrenceManage, bookCoverColors('mist'))
      this.operationShortcut($r('app.media.lucide_credit_card1'), $r('app.string.installment_title'), 'my-installment-manage', this.onOpenInstallmentManage, bookCoverColors('iris'))
      this.operationShortcut($r('app.media.lucide_receipt1'), $r('app.string.editor_86'), 'my-pending-reimbursements',
        this.onOpenPendingReimbursements, bookCoverColors('apricot'))
      this.prepaidShortcuts()
    }.width('100%').padding(12).borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('my-operations-card')
  }

  @Builder
  private navigationCells() {
    Column({ space: 12 }) {
      this.operationsCard()
      this.dataNavigationCard()
    }.width('100%')
  }

  @Builder
  private supportCells() {
    Column() {
      this.navigationCell($r('app.media.lucide_circle_question_mark1'), $r('app.string.my_nav_help'), 'my-help',
        () => { this.onOpenSupport('help', Math.max(0, this.scroller.currentOffset().yOffset)); }, false)
      Divider().color($r('app.color.xq_app_divider_subtle')).margin({ left: 48, right: 16 })
      this.navigationCell($r('app.media.lucide_message_square1'), $r('app.string.my_nav_feedback'), 'my-feedback',
        () => { this.onOpenSupport('feedback', Math.max(0, this.scroller.currentOffset().yOffset)); }, false)
      Divider().color($r('app.color.xq_app_divider_subtle')).margin({ left: 48, right: 16 })
      this.navigationCell($r('app.media.lucide_info1'), $r('app.string.my_nav_about'), 'my-about',
        () => { this.onOpenSupport('about', Math.max(0, this.scroller.currentOffset().yOffset)); }, false)
    }.width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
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
  private headerBackdrop() {
    Stack() {
      Column().width('100%').height(this.headerHeight)
        .linearGradient({
          angle: 180,
          colors: [
            [$r('app.color.xq_profile_header_gradient_top'), 0],
            [$r('app.color.xq_profile_header_gradient_mid'), 0.5],
            [$r('app.color.xq_profile_header_gradient_bottom'), 0.86]
          ]
        })
      Column().width('100%').height(this.headerHeight)
        .radialGradient({
          center: ['100%', '0%'], radius: 260,
          colors: [[$r('app.color.xq_profile_header_glow_warm'), 0], [Color.Transparent, 1]]
        })
      Column().width('100%').height(this.headerHeight)
        .radialGradient({
          center: ['0%', '8%'], radius: 220,
          colors: [[$r('app.color.xq_profile_header_glow_cool'), 0], [Color.Transparent, 1]]
        })
    }.width('100%').height(this.headerHeight).translate({ y: -this.headerOffset })
      .hitTestBehavior(HitTestMode.None)
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      this.headerBackdrop()
      HdsNavigation() {
        Scroll(this.scroller) {
          Column({ space: 16 }) {
            this.personalHeader()
            this.shortcuts()
            this.navigationCells()
            this.supportCells()
            if (this.connected) {
              Button($r('app.string.my_revoke_huawei')).width('100%').height(44).type(ButtonType.Capsule)
                .fontSize('14fp').fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.xq_warning')).backgroundColor($r('app.color.xq_app_surface_card'))
                .enabled(!this.busy && !this.loginBusy && !this.revokeBusy)
                .accessibilityText($r('app.string.my_revoke_huawei'))
                .onClick(() => { this.revokeAuthorization(); })
            }
          }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 128 })
        }.id('settings-scroll').width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .onAreaChange((_old: Area, area: Area) => {
            this.scrollViewportTop = Number(area.globalPosition.y);
            if (!this.supportScrollRestored && Number(area.height) > 0) {
              this.supportScrollRestored = true;
              if (this.supportReturnOffset > 0) {
                this.scroller.scrollTo({ xOffset: 0, yOffset: this.supportReturnOffset });
                this.refreshHeaderCollapse();
              }
              this.onSupportScrollRestored();
            }
          })
          .onDidScroll(() => {
            const offset = this.scroller.currentOffset().yOffset;
            const next = Math.min(Math.max(offset, 0), this.headerHeight);
            if (next !== this.headerOffset) { this.headerOffset = next; }
            this.refreshHeaderCollapse();
          })
      }.width('100%').height('100%').mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI).hideBackButton(true)
        .titleBar({ enableComponentSafeArea: true, avoidLayoutSafeArea: true,
          content: { title: { mainTitle: '' }, stackBuilder: (): void => { this.compactProfileBar(); },
            divider: { showType: DividerShowType.OFF },
            menu: { maxCount: 1, value: [{ content: { icon: $r('app.media.lucide_settings1'), label: $r('app.string.my_menu_settings'),
              action: () => { this.onOpenSettings(); } } }] } },
          style: {
            originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
              menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
            scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
              menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
            systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
            scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
        .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
        .bindToScrollable([this.scroller]).backgroundColor(Color.Transparent)
        .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM]).id('local-backup-page')
    }.width('100%').height('100%').backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
