import { CurrencyUnit } from '../../core/money/CurrencyUnit';
import { Money } from '../../core/money/Money';
import { I18nText } from '../../utils/I18nText';
import { ExpenseAmountInput } from './ExpenseAmountInput';

/** 分类拆分与分摊草稿的纯计算：账目编辑页（保存校验）与对应 Sheet（实时提示）共用。 */
export class AllocationDraft {
  static selfName(): string {
    return I18nText.get($r('app.string.share_self_name'));
  }

  /** 均分 totalMinor，余数从第一位成员起逐位补 1 个最小单位。 */
  static evenTexts(count: number, totalMinor: bigint, currency: CurrencyUnit): string[] {
    const texts: string[] = [];
    if (count === 0) { return texts; }
    const base = totalMinor / BigInt(count);
    let remainder = totalMinor - base * BigInt(count);
    for (let i = 0; i < count; i++) {
      let amount = base;
      if (remainder > BigInt(0)) { amount += BigInt(1); remainder -= BigInt(1); }
      texts.push(Money.fromMinorText(amount.toString(), currency).toDecimalString());
    }
    return texts;
  }

  /** 已分配金额合计；无效草稿按未分配处理。 */
  static allocatedMinor(amountTexts: string[], currency: CurrencyUnit): bigint {
    let total = BigInt(0);
    for (let i = 0; i < amountTexts.length; i++) {
      try {
        total += ExpenseAmountInput.nonnegative(amountTexts[i], currency).minor;
      } catch (_) { // invalid drafts count as unallocated
      }
    }
    return total;
  }

  /** 分摊成员与金额的首个问题提示；无问题返回空字符串。第 0 位固定为本人。 */
  static shareHint(names: string[], amountTexts: string[], currency: CurrencyUnit): string {
    if (names.length < 2) { return I18nText.get($r('app.string.share_err_need_two')); }
    const selfName = AllocationDraft.selfName();
    const seen = new Set<string>();
    seen.add(selfName);
    for (let i = 0; i < names.length; i++) {
      const name = i === 0 ? selfName : names[i].trim();
      if (i > 0 && (name.length === 0 || name.length > 40 || seen.has(name))) {
        return I18nText.get($r('app.string.share_err_member_name'));
      }
      seen.add(name);
      try {
        const amount = ExpenseAmountInput.nonnegative(amountTexts[i], currency).minor;
        if (i > 0 && amount <= BigInt(0)) {
          return I18nText.format($r('app.string.share_err_member_amount'), i + 1);
        }
      } catch (_) {
        return I18nText.format($r('app.string.share_err_member_amount'), i + 1);
      }
    }
    return '';
  }

  /** 拆分明细至少两行、分类不重复且金额为正；否则返回统一的无效提示。 */
  static splitHint(categoryIds: string[], amountTexts: string[], currency: CurrencyUnit): string {
    const invalid = I18nText.get($r('app.string.split_err_invalid'));
    const count = categoryIds.length;
    if (count < 2) { return invalid; }
    const seen = new Set<string>();
    for (let i = 0; i < count; i++) {
      if (categoryIds[i].length === 0 || seen.has(categoryIds[i])) { return invalid; }
      seen.add(categoryIds[i]);
      try {
        if (ExpenseAmountInput.nonnegative(amountTexts[i], currency).minor <= BigInt(0)) { return invalid; }
      } catch (_) { return invalid; }
    }
    return '';
  }
}
