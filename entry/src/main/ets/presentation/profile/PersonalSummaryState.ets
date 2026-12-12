import { I18nText } from '../../utils/I18nText';
/** A missing result must never look like an already computed zero. */
export function summaryValue(value: string, hasValue: boolean, error: string): string {
  if (hasValue) { return value; }
  return error.length > 0 ? I18nText.get($r('app.string.psum_1')) : '—';
}
