import { hilog } from '@kit.PerformanceAnalysisKit';

const DIAG_DOMAIN: number = 0x0001;
const DIAG_TAG: string = 'xiaoqiao';

export class Diag {
  static error(site: string, error: Object): void {
    hilog.error(DIAG_DOMAIN, DIAG_TAG, '%{public}s: %{public}s', site, error.toString());
  }
}
