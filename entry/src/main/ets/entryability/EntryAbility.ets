import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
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
