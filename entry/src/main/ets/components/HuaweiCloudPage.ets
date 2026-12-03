import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { LedgerLoadingIndicator } from './LedgerLoadingSkeleton';
import { common } from '@kit.AbilityKit';
import { authentication, LoginWithHuaweiIDButton, loginComponentManager } from '@kit.AccountKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { cloudSync } from '@kit.CoreFileKit';
import { MascotIllustration } from './MascotIllustration';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { ApiInfo } from '../utils/ApiInfo';
import { LedgerBackupPackage } from '../data/backup/LedgerBackupPackage';
import { LocalBackupPreview } from '../data/rdb/LocalLedgerBackup';
import { CloudBackupRecord, HuaweiAccountConnection, HuaweiCloudBackup } from '../data/cloud/HuaweiCloudBackup';
import { I18nText } from '../utils/I18nText';

@Component
export struct HuaweiCloudPage {
  getBackup: () => LedgerBackupPackage | undefined = () => undefined;
  @Prop ready: boolean = false;
  onBusy: (busy: boolean) => void = () => {};
  onClose: () => void = () => {};
  onRestored: () => Promise<boolean> = async () => true;
  onRecoveryRequired: () => void = () => {};
  menuMaterial: SystemUiMaterial | undefined = undefined;
  @State private connected: boolean = false;
  @State private busy: boolean = false;
  @State private records: CloudBackupRecord[] = [];
  @State private recordsLoaded: boolean = false;
  @State private message: string = '';
  @State private error: boolean = false;
  @State private syncStatus: string = I18nText.get($r('app.string.cloud_1'));
  @State private lastSync: number = 0;
  @State private preview: LocalBackupPreview | undefined = undefined;
  @State private recoveryRequired: boolean = false;
  private previewAccount: string = '';
  private service: HuaweiCloudBackup | undefined = undefined;
  private active: boolean = false;
  private readonly scroller: Scroller = new Scroller();
  private readonly loginController: loginComponentManager.LoginWithHuaweiIDButtonController =
    new loginComponentManager.LoginWithHuaweiIDButtonController();
  private readonly loginParams: loginComponentManager.LoginWithHuaweiIDButtonParams = {
    style: loginComponentManager.Style.BUTTON_BLACK, loginType: loginComponentManager.LoginType.ID,
    supportDarkMode: true, textAndIconStyle: true, borderRadius: 22
  };

  aboutToAppear(): void {
    this.active = true;
    const host = this.getUIContext().getHostContext();
    if (host !== undefined) { HuaweiAccountConnection.initialize(host); this.service = new HuaweiCloudBackup(host); }
    this.loginController.onClickLoginWithHuaweiIDButton((err: BusinessError, credential: loginComponentManager.HuaweiIDCredential) => {
      if (!this.active || this.busy) { return; }
      if (err) { this.failure(err); return; }
      try { HuaweiAccountConnection.connect(credential.openID); this.connect(true); }
      catch (_) { this.message = I18nText.get($r('app.string.cloud_2')); this.error = true; }
    });
    this.resumeConnection();
  }

  aboutToDisappear(): void {
    this.active = false; this.service?.close();
    if (!this.busy) { this.getBackup()?.discard().catch(() => {}); }
  }

  private setBusy(value: boolean): void { this.busy = value; this.onBusy(value); }

  private recordMenuOptions(): MenuOptions {
    const options: MenuOptions = { placement: Placement.BottomRight };
    if (ApiInfo.isLightSenseApiAvailable() && this.menuMaterial !== undefined) {
      applyPopupMaterial(options, this.menuMaterial);
    }
    return options;
  }

  private async resumeConnection(): Promise<void> {
    try { await HuaweiAccountConnection.current(); await this.connect(); }
    catch (_) { this.connected = false; }
  }

  private async connect(requestProfile: boolean = false): Promise<void> {
    this.setBusy(true); this.message = ''; this.error = false;
    this.recordsLoaded = false;
    let step = I18nText.get($r('app.string.cloud_3'));
    try {
      if (this.service === undefined) { throw new Error('CLOUD_NOT_READY'); }
      await HuaweiAccountConnection.current(); this.connected = true;
      const host = this.getUIContext().getHostContext();
      if (host !== undefined) {
        try { await HuaweiAccountConnection.loadProfile(host, requestProfile); }
        catch (_) { /* Avatar/nickname consent is optional and must not undo account connection. */ }
      }
      if (!HuaweiCloudBackup.available()) { this.syncStatus = I18nText.get($r('app.string.cloud_4')); return; }
      step = I18nText.get($r('app.string.cloud_5'));
      await this.service?.observe((progress: cloudSync.SyncProgress) => { this.syncProgress(progress); });
      step = I18nText.get($r('app.string.cloud_6'));
      await this.service?.requestSync();
      this.syncStatus = I18nText.get($r('app.string.cloud_7'));
      step = I18nText.get($r('app.string.cloud_8'));
      this.lastSync = await this.service?.lastSyncTime() || 0;
      step = I18nText.get($r('app.string.cloud_9'));
      this.records = await this.service?.list() || [];
      this.recordsLoaded = true;
      this.message = I18nText.get($r('app.string.cloud_10'));
    } catch (error) { this.failure(error as Error, step); }
    finally { this.setBusy(false); }
  }

  private async logout(): Promise<void> {
    if (this.busy || this.preview !== undefined) { return; }
    this.setBusy(true);
    let completed = false;
    try {
      const host = this.getUIContext().getHostContext();
      if (host === undefined) { throw new Error('ACCOUNT_CONTEXT_UNAVAILABLE'); }
      const request = new authentication.HuaweiIDProvider().createCancelAuthorizationRequest();
      request.state = util.generateRandomUUID();
      const response = await new authentication.AuthenticationController(host).executeRequest(request) as authentication.CancelAuthorizationResponse;
      if (response.state !== request.state) { throw new Error('ACCOUNT_REVOKE_STATE_MISMATCH'); }
      HuaweiAccountConnection.disconnect();
      this.service?.close(); this.connected = false; this.records = []; this.lastSync = 0;
      this.syncStatus = I18nText.get($r('app.string.cloud_11')); this.message = ''; this.error = false;
      completed = true;
    } catch (_) { this.message = I18nText.get($r('app.string.cloud_12')); this.error = true; }
    finally { this.setBusy(false); }
    if (completed) { this.onClose(); }
  }

  private failure(error: Error | BusinessError, step: string = I18nText.get($r('app.string.cloud_13'))): void {
    const code = (error as BusinessError).code;
    const message = error.message;
    if (message === 'CLOUD_ROOT_LIST') { step = I18nText.get($r('app.string.cloud_14')); }
    else if (message === 'CLOUD_BACKUP_LIST') { step = I18nText.get($r('app.string.cloud_15')); }
    else if (message === 'CLOUD_BACKUP_STAT') { step = I18nText.get($r('app.string.cloud_16')); }
    this.error = true;
    if (message === 'HUAWEI_ACCOUNT_CHANGED' || message === 'HUAWEI_ACCOUNT_REQUIRED' || code === 1001502001) {
      this.connected = false; this.records = []; this.preview = undefined; this.previewAccount = '';
      this.service?.close();
      this.message = I18nText.get($r('app.string.cloud_17'));
    } else if (code === 1001502012 || code === 1005300001) { this.message = I18nText.get($r('app.string.cloud_18')); this.error = false; }
    else if (code === 1001500001 || code === 1001502003) { this.message = I18nText.get($r('app.string.cloud_19')); }
    else if (message === 'CLOUD_UNSUPPORTED') { this.message = I18nText.get($r('app.string.cloud_20')); }
    else if (code === 22400001 || message === 'CLOUD_NOT_READY') { this.message = I18nText.get($r('app.string.cloud_21')); }
    else if (code === 22400002 || code === 1001502005) { this.message = I18nText.get($r('app.string.cloud_22')); }
    else if (code === 22400003) { this.message = I18nText.get($r('app.string.cloud_23')); }
    else if (message === 'PACKAGE_SIZE') { this.message = I18nText.get($r('app.string.cloud_24')); }
    else if (message === 'CLOUD_DOWNLOAD_TIMEOUT' || message === 'CLOUD_DOWNLOAD_FAILED') { this.message = I18nText.get($r('app.string.cloud_25')); }
    else if (code === 13900012) { this.message = step + I18nText.get($r('app.string.cloud_26')); }
    else if (code === 201) { this.message = step + I18nText.get($r('app.string.cloud_27')); }
    else if (code === 13900025) { this.message = step + I18nText.get($r('app.string.cloud_28')); }
    else if (code === 13600001) { this.message = step + I18nText.get($r('app.string.cloud_29')); }
    else { this.message = step + I18nText.get($r('app.string.cloud_30')); }
    if (this.error && typeof code === 'number') { this.message += I18nText.get($r('app.string.cloud_31')) + code.toString() + '）'; }
  }

  private async syncProgress(progress: cloudSync.SyncProgress): Promise<void> {
    if (!this.active) { return; }
    try { await HuaweiAccountConnection.current(); } catch (error) { if (this.active) { this.failure(error as Error); } return; }
    if (!this.active) { return; }
    if (progress.state === cloudSync.SyncState.COMPLETED) {
      this.syncStatus = I18nText.get($r('app.string.cloud_32'));
      this.lastSync = await this.service?.lastSyncTime().catch(() => 0) || 0;
      try {
        const records = await this.service?.list() || [];
        if (this.active && this.connected) { this.records = records; this.recordsLoaded = true; }
      } catch (error) { if (this.active) { this.failure(error as Error, I18nText.get($r('app.string.cloud_33'))); } }
    } else if (progress.error === cloudSync.ErrorType.CLOUD_STORAGE_FULL) { this.syncStatus = I18nText.get($r('app.string.cloud_34')); }
    else if (progress.error === cloudSync.ErrorType.NETWORK_UNAVAILABLE || progress.error === cloudSync.ErrorType.WIFI_UNAVAILABLE) {
      this.syncStatus = I18nText.get($r('app.string.cloud_35'));
    } else if (progress.state === cloudSync.SyncState.UPLOAD_FAILED || progress.state === cloudSync.SyncState.DOWNLOAD_FAILED) {
      this.syncStatus = I18nText.get($r('app.string.cloud_36'));
    } else if (progress.state === cloudSync.SyncState.STOPPED) { this.syncStatus = I18nText.get($r('app.string.cloud_37')); }
    else { this.syncStatus = I18nText.get($r('app.string.cloud_38')); }
  }

  private async refresh(): Promise<void> {
    if (this.busy || !this.connected || this.service === undefined) { return; }
    this.setBusy(true); this.message = ''; this.error = false;
    let step = I18nText.get($r('app.string.cloud_6'));
    try {
      // A directory read failure must not prevent metadata synchronization after reinstall.
      await this.service.requestSync(); this.syncStatus = I18nText.get($r('app.string.cloud_7'));
      step = I18nText.get($r('app.string.cloud_9'));
      this.records = await this.service.list();
      this.recordsLoaded = true;
    } catch (error) { this.failure(error as Error, step); }
    finally { this.setBusy(false); }
  }

  private async createBackup(): Promise<void> {
    const backup = this.getBackup();
    if (!this.ready || this.busy || !this.connected || this.recoveryRequired || backup === undefined || this.service === undefined) { return; }
    this.setBusy(true); this.message = ''; this.error = false;
    try {
      const result = await this.getUIContext().getPromptAction().showDialog({ title: $r('app.string.cloud_39'),
        message: $r('app.string.cloud_40'),
        buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') }, { text: $r('app.string.cloud_41'), color: $r('app.color.xq_font_emphasize') }]
      }).catch(() => undefined);
      if (result?.index !== 1) { return; }
      this.message = I18nText.get($r('app.string.cloud_42'));
      await this.service.create(backup);
      this.records = await this.service.list();
      this.recordsLoaded = true;
      this.message = I18nText.get($r('app.string.cloud_43'));
      await this.service.requestSync(); this.syncStatus = I18nText.get($r('app.string.cloud_7'));
    } catch (error) { this.failure(error as Error); }
    finally { this.setBusy(false); }
  }

  private async deleteBackup(record: CloudBackupRecord): Promise<void> {
    if (this.busy || !this.connected || this.preview !== undefined || this.recoveryRequired || this.service === undefined) { return; }
    this.setBusy(true); this.message = ''; this.error = false;
    let deleted = false;
    try {
      const account = await HuaweiAccountConnection.current();
      const result = await this.getUIContext().getPromptAction().showDialog({
        title: $r('app.string.cloud_44'),
        message: this.date(record.createdAt) + ' · ' + (record.bytes / 1024 / 1024).toFixed(2) +
          I18nText.get($r('app.string.cloud_45')),
        buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') }, { text: $r('app.string.cloud_46'), color: $r('app.color.xq_warning') }]
      }).catch(() => undefined);
      if (result?.index !== 1) { return; }
      if (await HuaweiAccountConnection.current() !== account) { throw new Error('HUAWEI_ACCOUNT_CHANGED'); }
      await this.service.remove(record);
      deleted = true;
      this.records = this.records.filter((item: CloudBackupRecord) => item.name !== record.name);
      this.message = I18nText.get($r('app.string.cloud_47'));
      await this.service.requestSync();
      this.syncStatus = I18nText.get($r('app.string.cloud_7'));
    } catch (error) {
      if (deleted) { this.message = I18nText.get($r('app.string.cloud_48')); this.error = true; }
      else { this.failure(error as Error, I18nText.get($r('app.string.cloud_46'))); }
    } finally { this.setBusy(false); }
  }

  private async choose(record: CloudBackupRecord): Promise<void> {
    const backup = this.getBackup();
    if (!this.ready || this.busy || this.recoveryRequired || backup === undefined || this.service === undefined) { return; }
    this.setBusy(true); this.message = I18nText.get($r('app.string.cloud_49')); this.error = false; this.preview = undefined;
    try {
      this.previewAccount = await HuaweiAccountConnection.current();
      const preview = await this.service.prepare(backup, record);
      if (await HuaweiAccountConnection.current() !== this.previewAccount) { throw new Error('HUAWEI_ACCOUNT_CHANGED'); }
      this.preview = preview; this.message = '';
    } catch (error) { this.previewAccount = ''; this.failure(error as Error); }
    finally { this.setBusy(false); }
  }

  private async discard(): Promise<void> {
    if (this.busy) { return; }
    this.setBusy(true); this.preview = undefined; this.previewAccount = '';
    try { await this.getBackup()?.discard(); } finally { this.setBusy(false); }
  }

  private async restore(): Promise<void> {
    const backup = this.getBackup();
    if (!this.ready || this.busy || this.recoveryRequired || this.preview === undefined || backup === undefined) { return; }
    this.setBusy(true); this.error = false;
    try {
      const result = await this.getUIContext().getPromptAction().showDialog({ title: $r('app.string.cloud_50'),
        message: $r('app.string.cloud_51'),
        buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') }, { text: $r('app.string.backup_11'), color: $r('app.color.xq_warning') }]
      }).catch(() => undefined);
      if (result?.index !== 1) { return; }
      if (await HuaweiAccountConnection.current() !== this.previewAccount) { throw new Error('HUAWEI_ACCOUNT_CHANGED'); }
      this.preview = undefined; this.previewAccount = ''; this.message = I18nText.get($r('app.string.backup_12'));
      await backup.restore();
      const refreshed = await this.onRestored(); this.message = refreshed ? I18nText.get($r('app.string.backup_16')) : I18nText.get($r('app.string.cloud_52'));
    } catch (error) {
      const code = (error as Error).message;
      if (code === 'BACKUP_RECOVERY_REQUIRED') {
        this.recoveryRequired = true; this.message = I18nText.get($r('app.string.cloud_53')); this.error = true; this.onRecoveryRequired();
      } else if (code === 'BACKUP_RESTORE_ROLLED_BACK') { this.message = I18nText.get($r('app.string.cloud_54')); this.error = true; }
      else { this.failure(error as Error); }
    } finally { this.setBusy(false); }
  }

  private async openCloudSettings(): Promise<void> {
    try {
      await (this.getUIContext().getHostContext() as common.UIAbilityContext).startAbility({ uri: 'hicloud://cloudDrive/getInfo?path=MainActivity' });
    } catch (_) { this.message = I18nText.get($r('app.string.cloud_55')); this.error = false; }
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

  private date(value: number): string {
    if (value <= 0) { return I18nText.get($r('app.string.cloud_56')); }
    const date = new Date(value < 1000000000000 ? value * 1000 : value);
    return `${date.getFullYear()}/${String(date.getMonth() + 1).padStart(2, '0')}/${String(date.getDate()).padStart(2, '0')} ` +
      `${String(date.getHours()).padStart(2, '0')}:${String(date.getMinutes()).padStart(2, '0')}`;
  }

  @Builder
  private signedOutCard() {
    Column({ space: 16 }) {
      Row({ space: 12 }) {
        Stack() {
          Image($r('app.media.lucide_cloud_backup1')).width(28).height(28).fillColor($r('app.color.xq_font_emphasize')).draggable(false)
        }.width(52).height(52).borderRadius(16).backgroundColor($r('app.color.xq_comp_emphasize_tertiary'))
        Column({ space: 6 }) {
          Text($r('app.string.cloud_57')).fontSize('18fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).width('100%')
          Text($r('app.string.cloud_58')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%')
      Text($r('app.string.cloud_59'))
        .fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
      if (canIUse('SystemCapability.AuthenticationServices.HuaweiID.UIComponent')) {
        LoginWithHuaweiIDButton({ params: this.loginParams, controller: this.loginController })
          .width('100%').height(44).enabled(!this.busy).id('cloud-account-login')
      } else {
        Text($r('app.string.cloud_60'))
          .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
      }
    }.width('100%').padding(16).borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card')).id('cloud-signed-out-card')
  }

  build() {
    HdsNavigation() {
      Scroll(this.scroller) {
        Column({ space: 16 }) {
          if (!this.connected) {
            this.signedOutCard()
          } else {
            Column({ space: 12 }) {
              Text($r('app.string.cloud_61')).fontSize('18fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).width('100%')
              Text(this.syncStatus).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
              Text(I18nText.get($r('app.string.cloud_62')) + this.date(this.lastSync)).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary')).width('100%')
              Button($r('app.string.cloud_63')).height(40).width('100%').fontSize('14fp')
                .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_page'))
                .enabled(!this.busy).onClick(() => { this.openCloudSettings(); })
              Button(this.busy ? $r('app.string.cloud_64') : $r('app.string.cloud_65')).height(44).width('100%').fontSize('14fp').fontColor(Color.White)
                .backgroundColor($r('app.color.xq_brand')).enabled(this.ready && this.connected && !this.busy && !this.recoveryRequired && this.preview === undefined && HuaweiCloudBackup.available())
                .onClick(() => { this.createBackup(); })
            }.padding(16).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
            Row() {
              Text($r('app.string.cloud_66')).fontSize('18fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
                .margin({ left: 8 }).flexShrink(1)
              Blank()
              Button($r('app.string.cloud_67')).fontSize('14fp').fontColor($r('app.color.xq_font_emphasize')).backgroundColor(Color.Transparent)
                .enabled(this.connected && !this.busy && HuaweiCloudBackup.available()).onClick(() => { this.refresh(); })
            }.width('100%')
            Text($r('app.string.cloud_68')).fontSize('12fp')
              .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
            if (this.busy) {
              LedgerLoadingIndicator({ label: this.recordsLoaded ? $r('app.string.cloud_64') : $r('app.string.cloud_70') })
            } else if (this.records.length === 0 && this.recordsLoaded && !this.error) {
              Column({ space: 8 }) {
                MascotIllustration({ artwork: $r('app.media.mascot_cloud_empty'), displayWidth: 128 })
                Text($r('app.string.cloud_69')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                  .width('100%').textAlign(TextAlign.Center)
              }.width('100%').padding({ top: 12, bottom: 16, left: 8, right: 8 })
            } else if (this.records.length === 0) {
              Text($r('app.string.cloud_71')).fontSize('14fp')
                .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8, top: 12, bottom: 12 })
            }
            ForEach(this.records, (record: CloudBackupRecord) => {
              Row({ space: 12 }) {
                Column({ space: 4 }) {
                  Text(this.date(record.createdAt)).fontSize('16fp').fontColor($r('app.color.xq_font_primary'))
                  Text((record.bytes / 1024 / 1024).toFixed(2) + ' MiB').fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                Button({ type: ButtonType.Circle }) {
                  Image($r('app.media.lucide_ellipsis1')).width(20).height(20).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
                }.width(40).height(40).padding(0).backgroundColor(Color.Transparent)
                  .enabled(this.connected && !this.busy && !this.recoveryRequired && this.preview === undefined)
                  .accessibilityText(this.date(record.createdAt) + I18nText.get($r('app.string.cloud_72')))
                  .bindMenu([
                    { value: $r('app.string.cloud_73'), enabled: this.ready, action: () => { this.choose(record); } },
                    { value: $r('app.string.cloud_46'), action: () => { this.deleteBackup(record); } }
                  ], this.recordMenuOptions())
              }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
            }, (record: CloudBackupRecord) => record.name)
            if (this.preview !== undefined) {
              Column({ space: 12 }) {
                Text($r('app.string.backup_24')).fontSize('18fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).width('100%')
                Text(I18nText.format($r('app.string.huawei_summary_counts'), this.preview.books, this.preview.entries, this.preview.accounts)).fontSize('14fp')
                  .fontColor($r('app.color.xq_font_secondary')).width('100%')
                Row({ space: 12 }) {
                  Button($r('app.string.calib_9')).layoutWeight(1).height(44).enabled(!this.busy).onClick(() => { this.discard(); })
                    .fontColor($r('app.color.xq_font_primary')).backgroundColor($r('app.color.xq_app_surface_page'))
                  Button($r('app.string.cloud_74')).layoutWeight(1).height(44).enabled(this.ready && !this.busy && !this.recoveryRequired)
                    .fontColor(Color.White).backgroundColor($r('app.color.xq_brand')).onClick(() => { this.restore(); })
                }.width('100%')
              }.padding(16).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
            }
          }
          if (this.message.length > 0) { Text(this.message).fontSize('14fp').fontColor(this.error ? $r('app.color.xq_warning') : $r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 }) }
          if (this.connected) {
            Button($r('app.string.cloud_75')).width('100%').height(44).fontSize('14fp')
              .fontColor($r('app.color.xq_warning')).backgroundColor($r('app.color.xq_app_surface_card'))
              .enabled(!this.busy && this.preview === undefined).onClick(() => { this.logout(); })
          }
          Text(this.connected ? $r('app.string.cloud_76') : $r('app.string.cloud_77')).fontSize('12fp')
            .fontColor($r('app.color.xq_font_tertiary')).width('100%').padding({ left: 8, right: 8 })
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true, content: { title: { mainTitle: $r('app.string.backup_18') }, divider: { showType: DividerShowType.OFF },
        backIcon: { action: () => { if (!this.busy) { this.onClose(); } } } }, style: {
        originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
        scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
        systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
        scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
