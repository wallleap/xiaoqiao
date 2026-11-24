import { CurrencyUnit } from '../../core/money/CurrencyUnit';
import { ExpenseAmountInput } from './ExpenseAmountInput';
import { I18nText } from '../../utils/I18nText';

export interface CurrencySwitchAmounts { amount: string; discount: string; fee: string; coupon: string; }

/** Preserve value exactly. Only redundant decimal zeros may be removed; never round to a new minor unit. */
function prepareAmount(text: string, currency: CurrencyUnit, label: string, discount: boolean = false): string {
  try {
    if (text.length > 64 || !/^\d+(\.\d*)?([+−]\d+(\.\d*)?)*$/.test(text)) { throw new Error('INCOMPLETE_AMOUNT'); }
    const normalized = text.replace(/\d+(\.\d*)?/g, (term: string): string => term.includes('.') ?
      term.replace(/0+$/, '').replace(/\.$/, '') : term);
    const value = discount ? ExpenseAmountInput.evaluateDiscount(normalized, currency) : ExpenseAmountInput.nonnegative(normalized, currency);
    value.toSafeMinorNumber();
    return normalized;
  } catch (_) { throw new Error(label + I18nText.get($r('app.string.currdraft_1')) + currency.scale.toString() + I18nText.get($r('app.string.currdraft_2'))); }
}

export function prepareCurrencySwitch(draft: CurrencySwitchAmounts, currency: CurrencyUnit, kind: string): CurrencySwitchAmounts {
  return { amount: prepareAmount(draft.amount, currency, I18nText.get($r('app.string.import_57'))),
    discount: kind === 'expense' ? prepareAmount(draft.discount, currency, I18nText.get($r('app.string.editor_98')), true) : draft.discount,
    fee: kind === 'transfer' ? prepareAmount(draft.fee, currency, I18nText.get($r('app.string.detail_26'))) : draft.fee,
    coupon: kind === 'transfer' ? prepareAmount(draft.coupon, currency, I18nText.get($r('app.string.currdraft_3'))) : draft.coupon };
}
