import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { AppearanceSettings } from '../data/settings/AppearanceSettings';
import { LanguageSettings } from '../data/settings/LanguageSettings';
import { WeekStartSettings } from '../data/settings/WeekStartSettings';
import { I18nText } from '../utils/I18nText';
import { EXTERNAL_IMPORT_URI_KEY } from '../utils/ExternalImport';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
    AppearanceSettings.initialize(this.context);
    I18nText.initialize(this.context);
    LanguageSettings.initialize(this.context);
    WeekStartSettings.initialize(this.context);
    this.stashExternalImportUri(want);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.stashExternalImportUri(want);
    AppStorage.setOrCreate('xq_foreground_tick', Date.now());
  }

  private stashExternalImportUri(want: Want): void {
    try {
      if (want.action !== 'ohos.want.action.viewData') { return; }
      const stream = want.parameters?.['ability.params.stream'];
      const uri = Array.isArray(stream) && stream.length > 0 ? String(stream[stream.length - 1]) :
        typeof stream === 'string' && stream.length > 0 ? stream : want.uri || '';
      if (uri.length > 0) {
        AppStorage.setOrCreate(EXTERNAL_IMPORT_URI_KEY, uri);
      }
    } catch (error) {
      hilog.error(DOMAIN, 'testTag', 'Failed to stash external import uri. Cause: %{public}s', JSON.stringify(error));
    }
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    try {
      AppearanceSettings.applyColorMode(this.context);
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }

    // 沉浸式全屏布局：内容延伸到状态栏/导航条背面，各页面经 HDS 标题栏与
    // ignoreLayoutSafeArea 自行避让。未开启时内容窗口从状态栏下方才开始，
    // 网页类页面无法滚入顶栏背面，沉浸光感材质也无内容可采样。
    // 失败场景（自由窗口等不支持形态）回退默认布局，系统自动避让。
    try {
      const mainWindow: window.Window = windowStage.getMainWindowSync();
      mainWindow.setWindowLayoutFullScreen(true).then(() => {
        hilog.info(DOMAIN, 'testTag', '%{public}s', 'Immersive full screen layout enabled');
        // 全屏后状态栏覆盖在应用内容上，须显式设置透明背景与深浅色文字，
        // 否则系统默认样式在浅色页面上渲染为不可读的白色。
        try {
          const config = this.context.resourceManager.getConfigurationSync();
          const isDark: boolean = (config.colorMode as number) === (ConfigurationConstant.ColorMode.COLOR_MODE_DARK as number);
          mainWindow.setWindowSystemBarProperties({
            statusBarColor: '#00000000',
            statusBarContentColor: isDark ? '#FFFFFF' : '#000000'
          });
        } catch (err) {
          hilog.error(DOMAIN, 'testTag', 'Failed to set system bar style. Cause: %{public}s', JSON.stringify(err));
        }
      }).catch((err: Error) => {
        hilog.error(DOMAIN, 'testTag', 'Failed to enable full screen layout. Cause: %{public}s', JSON.stringify(err));
      });
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to get main window. Cause: %{public}s', JSON.stringify(err));
    }

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
    });
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
    AppStorage.setOrCreate('xq_foreground_tick', Date.now());
  }

  onBackground(): void {
    // Ability has back to background
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }
}
