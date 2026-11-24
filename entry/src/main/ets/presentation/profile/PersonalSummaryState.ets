import { I18nText } from '../../utils/I18nText';
/** A missing result must never look like an already computed zero. */
export function summaryValue(value: string, hasValue: boolean, loading: boolean, error: string): string {
  return hasValue ? value : error.length > 0 && !loading ? I18nText.get($r('app.string.psum_1')) : I18nText.get($r('app.string.psum_2'));
}
export function summaryStatus(hasValue: boolean, loading: boolean, error: string): string {
  if (!hasValue) { return ''; }
  return loading ? I18nText.get($r('app.string.psum_3')) : error.length > 0 ? I18nText.get($r('app.string.psum_4')) : '';
}
