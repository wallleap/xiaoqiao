import { hilog } from '@kit.PerformanceAnalysisKit';

const DIAG_DOMAIN: number = 0x0001;
const DIAG_TAG: string = 'xiaoqiao';

export class Diag {
  static error(site: string, error: Object): void {
    let detail: string = error.toString();
    if (error instanceof Error && error.stack !== undefined && error.stack.length > 0) {
      detail += '\n' + error.stack;
    }
    hilog.error(DIAG_DOMAIN, DIAG_TAG, '%{public}s: %{public}s', site, detail);
  }
}
