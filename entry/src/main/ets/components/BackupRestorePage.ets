import { LedgerBackupPackage } from '../data/backup/LedgerBackupPackage';
import { WebDavPanel } from './WebDavPanel';
import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { LocalBackupPreview } from '../data/rdb/LocalLedgerBackup';
import { I18nText } from '../utils/I18nText';

@Component
export struct BackupRestorePage {
  getBackup: () => LedgerBackupPackage | undefined = () => undefined;
  @Prop @Watch('readyChanged') ready: boolean = false;
  @State private busy: boolean = false;
  @State private previous: boolean = false;
  @State private preview: LocalBackupPreview | undefined = undefined;
  @State private progress: string = '';
  @State private message: string = '';
  @State private error: boolean = false;
  @State private recoveryRequired: boolean = false;
  onBusy: (busy: boolean) => void = () => {};
  onRestored: () => Promise<boolean> = async () => true;
  onRecoveryRequired: () => void = () => {};
  onOpenHuaweiCloud: () => void = () => {};
  onClose: () => void = () => {};
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void { this.refreshPrevious(); }
  aboutToDisappear(): void { if (!this.busy && this.preview !== undefined) { this.getBackup()?.discard().catch(() => {}); } }
  private readyChanged(): void { if (this.ready) { this.refreshPrevious(); } }

  private async refreshPrevious(): Promise<void> {
    try { this.previous = await this.getBackup()?.hasPrevious() || false; }
    catch (_) { this.previous = false; }
  }

  private setBusy(busy: boolean, progress: string = ''): void {
    this.busy = busy;
    this.progress = progress;
    this.onBusy(busy);
  }

  private feedback(message: string, error: boolean = false): void {
    this.message = message;
    this.error = error;
  }

  private filePicker(): picker.DocumentViewPicker {
    return new picker.DocumentViewPicker(this.getUIContext().getHostContext() as common.UIAbilityContext);
  }

  private async save(previous: boolean): Promise<void> {
    const backup = this.getBackup();
    if (!this.ready || this.busy || this.recoveryRequired || backup === undefined) { return; }
    this.setBusy(true);
    this.feedback('');
    try {
      const options = new picker.DocumentSaveOptions();
      const date = new Date().toISOString().slice(0, 10);
      options.newFileNames = [`${I18nText.get($r('app.string.EntryAbility_label'))}-${previous ? I18nText.get($r('app.string.backup_copy_before_restore')) : I18nText.get($r('app.string.backup_local_copy'))}-${date}.xqbackup`];
      const destinations = await this.filePicker().save(options);
      if (destinations.length === 0) { return; }
      this.progress = I18nText.get($r('app.string.backup_1'));
      await backup.exportTo(destinations[0], previous);
      this.feedback(previous ? I18nText.get($r('app.string.backup_2')) : I18nText.get($r('app.string.backup_3')));
    } catch (error) {
      this.feedback((error as Error).message === 'PACKAGE_SIZE' ?
        I18nText.get($r('app.string.backup_4')) :
        I18nText.get($r('app.string.backup_5')), true);
    }
    finally { this.setBusy(false); }
  }

  private async choose(): Promise<void> {
    const backup = this.getBackup();
    if (!this.ready || this.busy || this.recoveryRequired || backup === undefined) { return; }
    this.setBusy(true);
    this.feedback('');
    try {
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = [I18nText.get($r('app.string.backup_6'))];
      const sources = await this.filePicker().select(options);
      if (sources.length === 0) { return; }
      this.preview = undefined;
      this.progress = I18nText.get($r('app.string.backup_7'));
      this.preview = await backup.prepare(sources[0]);
    } catch (_) { this.feedback(I18nText.get($r('app.string.backup_8')), true); }
    finally { this.setBusy(false); }
  }

  private async discard(): Promise<void> {
    this.preview = undefined;
    try { await this.getBackup()?.discard(); } catch (_) { /* Staging will be overwritten on the next selection. */ }
  }

  private async confirm(): Promise<void> {
    const backup = this.getBackup();
    if (!this.ready || this.busy || this.recoveryRequired || backup === undefined || this.preview === undefined) { return; }
    this.setBusy(true);
    this.feedback('');
    try {
      const result = await this.getUIContext().getPromptAction().showDialog({
        title: $r('app.string.backup_9'),
        message: $r('app.string.backup_10'),
        buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') },
          { text: $r('app.string.backup_11'), color: $r('app.color.xq_warning') }]
      }).catch(() => undefined);
      if (result?.index !== 1) { return; }
      this.progress = I18nText.get($r('app.string.backup_12'));
      this.preview = undefined;
      try { await backup.restore(); }
      catch (error) {
        const code = (error as Error).message;
        this.recoveryRequired = code === 'BACKUP_RECOVERY_REQUIRED';
        if (this.recoveryRequired) { this.onRecoveryRequired(); }
        this.feedback(this.recoveryRequired ? I18nText.get($r('app.string.backup_13')) :
          code === 'BACKUP_RESTORE_ROLLED_BACK' ? I18nText.get($r('app.string.backup_14')) : I18nText.get($r('app.string.backup_15')), true);
        await this.refreshPrevious();
        return;
      }
      const refreshed = await this.onRestored();
      await this.refreshPrevious();
      this.feedback(refreshed ? I18nText.get($r('app.string.backup_16')) : I18nText.get($r('app.string.backup_17')), !refreshed);
    } finally { this.setBusy(false); }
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

  build() {
    HdsNavigation() {
      Scroll(this.scroller) {
        Column({ space: 16 }) {
          Button($r('app.string.backup_18'), { type: ButtonType.Capsule }).width('100%').height(48).fontSize('16fp')
            .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_card'))
            .enabled(this.ready && !this.busy && !this.recoveryRequired).id('settings-huawei-cloud')
            .onClick(() => { this.onOpenHuaweiCloud(); })
          Column({ space: 12 }) {
            Text($r('app.string.backup_19')).fontSize('20fp').fontWeight(FontWeight.Bold).fontColor($r('app.color.xq_font_primary'))
            Text($r('app.string.backup_20')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
            Button($r('app.string.backup_21')).width('100%').constraintSize({ minHeight: 44 }).fontSize('16fp')
              .backgroundColor($r('app.color.xq_brand')).fontColor(Color.White)
              .enabled(this.ready && !this.busy && !this.recoveryRequired)
              .id('local-backup-save').onClick(() => { this.save(false); })
            Button($r('app.string.backup_22')).width('100%').constraintSize({ minHeight: 44 }).fontSize('16fp')
              .backgroundColor($r('app.color.xq_app_surface_page')).fontColor($r('app.color.xq_font_primary'))
              .enabled(this.ready && !this.busy && !this.recoveryRequired)
              .id('local-backup-select').onClick(() => { this.choose(); })
            if (this.previous) {
              Button($r('app.string.backup_23')).width('100%').constraintSize({ minHeight: 44 }).fontSize('16fp')
                .backgroundColor(Color.Transparent).fontColor($r('app.color.xq_font_emphasize'))
                .enabled(this.ready && !this.busy && !this.recoveryRequired)
                .id('local-backup-previous').onClick(() => { this.save(true); })
            }
          }.width('100%').padding(16).borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
            .alignItems(HorizontalAlign.Start)
          WebDavPanel({ getBackup: this.getBackup, canOperate: this.ready && !this.busy && !this.recoveryRequired,
            onBusy: (value: boolean) => { this.setBusy(value); },
            onPreview: (value: LocalBackupPreview | undefined) => { this.preview = value; }
          })
          if (this.preview !== undefined) {
            Column({ space: 12 }) {
              Text($r('app.string.backup_24')).fontSize('18fp').fontWeight(FontWeight.Bold).fontColor($r('app.color.xq_font_primary'))
              Text(I18nText.format($r('app.string.backup_summary_counts'), this.preview.books, this.preview.entries, this.preview.accounts, this.preview.resources || 0))
                .fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).id('local-backup-preview')
              Text($r('app.string.backup_25')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
              Button($r('app.string.backup_26')).width('100%').constraintSize({ minHeight: 44 }).fontSize('16fp')
                .backgroundColor($r('app.color.xq_brand')).fontColor(Color.White)
                .enabled(this.ready && !this.busy).id('local-backup-restore').onClick(() => { this.confirm(); })
              Button($r('app.string.backup_27')).width('100%').constraintSize({ minHeight: 44 }).fontSize('16fp')
                .backgroundColor(Color.Transparent).fontColor($r('app.color.xq_font_secondary'))
                .enabled(!this.busy).id('local-backup-discard').onClick(() => { this.discard(); })
            }.width('100%').padding(16).borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
              .alignItems(HorizontalAlign.Start)
          }
          if (this.progress.length > 0) {
            Row({ space: 8 }) {
              LoadingProgress().width(20).height(20).color($r('app.color.xq_brand'))
              Text(this.progress).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
            }.width('100%').padding({ left: 8, right: 8, top: 12, bottom: 12 })
          }
          if (this.message.length > 0) {
            Text(this.message).width('100%').padding({ left: 8, right: 8, top: 12, bottom: 12 }).fontSize('14fp')
              .fontColor(this.error ? $r('app.color.xq_warning') : $r('app.color.xq_font_primary')).id('local-backup-feedback')
          }
          if (!this.ready) {
            Text($r('app.string.backup_28')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
              .width('100%').padding({ left: 8, right: 8 })
          }
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
      }.id('backup-restore-scroll').width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        content: { title: { mainTitle: $r('app.string.backup_29') }, divider: { showType: DividerShowType.OFF },
          backIcon: { action: () => { if (!this.busy) { this.onClose(); } } } },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM]).id('backup-restore-page')
  }
}
