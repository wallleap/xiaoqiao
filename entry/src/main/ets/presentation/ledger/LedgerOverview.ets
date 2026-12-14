import { FxEntrySnapshot } from '../../domain/model/FxEntrySnapshot';
import { CurrencyUnit } from '../../core/money/CurrencyUnit';
import { Money } from '../../core/money/Money';
import { SavedLedgerEntry } from '../../domain/model/LedgerSnapshot';
import { categoryIcon } from './CategoryIcons';
import { transferPurposeIcon } from './TransferPurposeIcons';
import { I18nText } from '../../utils/I18nText';

export enum LedgerKind { All, Expense, Income }

export interface NavigationHandoff {
  titleOpacity: number;
  filterOffset: number;
  inNavigation: boolean;
}

/** Scroll-linked handoff: fade the title before the filters enter its fixed frame. */
export function navigationHandoff(offset: number, filterStart: number, titleHeight: number): NavigationHandoff {
  if (!Number.isFinite(filterStart)) {
    return { titleOpacity: 1, filterOffset: titleHeight, inNavigation: false };
  }
  const fade = Math.max(0, Math.min(1, (offset - filterStart + titleHeight) / titleHeight));
  return { titleOpacity: 1 - fade * fade * (3 - 2 * fade),
    filterOffset: Math.max(0, Math.min(titleHeight, filterStart + titleHeight - offset)),
    inNavigation: offset >= filterStart };
}

export interface LedgerEntry {
  prepaidId?: string;
  prepaidKind?: string;
  fx?: FxEntrySnapshot;
  id: string;
  title: string;
  category: string;
  account: string;
  date: string;
  time: string;
  income: boolean;
  transfer?: boolean;
  recoveryKind?: string;
  reimbursementPending?: boolean;
  pendingReimbursementMinor?: string;
  recoveryBadges?: string[];
  featureBadges?: string[];
  /** 拆分类明细行数；不少于 2 时标题显示“主分类等 N 类”。 */
  splitCount?: number;
  splitCategories?: string[];
  toAccount?: string;
  expenseMinor?: string;
  transferFeeMinor?: string;
  transferCouponMinor?: string;
  minor: string;
  grossMinor: string;
  discountMinor: string;
  tags?: string[];
  tagIds?: string[];
  icon: Resource;
}

/** Stable ForEach identity that also changes when any rendered field changes. */
export function ledgerEntryRenderKey(entry: LedgerEntry): string {
  const fx = entry.fx;
  const fxKey = fx === undefined ? '' : JSON.stringify([fx.currencyId, fx.paidMinor, fx.grossMinor, fx.discountMinor,
    fx.bookMinor, fx.bookCurrencyId || '', fx.accountCurrencyId, fx.accountMinor, fx.receivedCurrencyId || '',
    fx.receivedMinor || '', fx.bookFeeMinor || '']);
  // JSON keeps user text containing ':' from colliding with field separators.
  return JSON.stringify([entry.id, entry.title, entry.category, entry.account, entry.date, entry.time, String(entry.income),
    String(entry.transfer === true), entry.recoveryKind || '', entry.prepaidId || '', entry.prepaidKind || '',
    entry.toAccount || '', entry.expenseMinor || '', entry.transferFeeMinor || '', entry.transferCouponMinor || '',
    entry.minor, entry.grossMinor, entry.discountMinor, entry.tags || [], entry.tagIds || [],
    entry.splitCategories || [], String(entry.splitCount || 0),
    entry.recoveryBadges || [], entry.featureBadges || [],
    entry.pendingReimbursementMinor || '', String(entry.reimbursementPending === true), fxKey,
    entry.icon === undefined ? '' : String(entry.icon.id)]);
}

export function displayAmount(minor: string, currency: CurrencyUnit = new CurrencyUnit('CNY', 'CNY', 2)): string {
  const value = Money.fromMinorText(minor, currency).toDecimalString();
  const parts = value.split('.');
  return parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, ',') + (parts.length > 1 ? '.' + parts[1] : '');
}

/** Badges describe the original expense; receipt rows already name their own type. */
function expenseRecoveryBadges(entry: SavedLedgerEntry): string[] {
  if (entry.prepaidId) { return [entry.prepaidStatus || I18nText.get($r('app.string.prepaid_88'))]; }
  if (entry.income || entry.transfer || entry.recoveryKind) { return []; }
  const paid = BigInt(entry.fx?.paidMinor || entry.minor);
  const reimbursed = BigInt(entry.reimbursedMinor || '0');
  const refunded = BigInt(entry.refundedMinor || '0');
  const recovered = BigInt(entry.recoveredMinor || (reimbursed + refunded).toString());
  const badges: string[] = [];
  if (entry.reimbursementPending && reimbursed === BigInt(0) && recovered < paid) { badges.push(I18nText.get($r('app.string.editor_86'))); }
  if (reimbursed > BigInt(0)) { badges.push(reimbursed >= paid ? I18nText.get($r('app.string.overview_1')) : I18nText.get($r('app.string.overview_2'))); }
  if (refunded > BigInt(0)) { badges.push(refunded >= paid ? I18nText.get($r('app.string.overview_3')) : I18nText.get($r('app.string.overview_4'))); }
  return badges;
}

/** 拆分为多个分类时在主分类后注明总类数；单行或未拆分保持原分类名。 */
export function splitCategoryLabel(category: string, splitCount: number = 0): string {
  return splitCount >= 2 && category.length > 0 ? I18nText.format($r('app.string.ledger_split_title'), category, splitCount) : category;
}

function entryFeatureBadges(entry: SavedLedgerEntry): string[] {
  const badges: string[] = [];
  if ((entry.splitLineCount || 0) >= 2) { badges.push(I18nText.get($r('app.string.ledger_badge_split'))); }
  if (entry.hasShare) { badges.push(I18nText.get($r('app.string.ledger_badge_share'))); }
  if (entry.hasInstallment) { badges.push(I18nText.get($r('app.string.ledger_badge_installment'))); }
  if (entry.hasRecurring) { badges.push(I18nText.get($r('app.string.ledger_badge_recurring'))); }
  return badges;
}

export function presentEntry(entry: SavedLedgerEntry): LedgerEntry {
  const local = new Date(entry.occurredAtMs + entry.offsetMinutes * 60000);
  const label = entry.recoveryKind ? (entry.recoveryKind === 'refund' ? I18nText.get($r('app.string.recovery_4')) : I18nText.get($r('app.string.recovery_25'))) : splitCategoryLabel(entry.category.trim(), entry.splitLineCount);
  const note = entry.note.trim().replace(/\s+/g, ' ');
  const title = note.length > 0 && note !== label ? (label.length > 0 ? label + ' (' + note + ')' : note) : label;
  return { prepaidId: entry.prepaidId, prepaidKind: entry.prepaidKind, fx: entry.fx, id: entry.id, title: title, category: entry.category,
    account: entry.account, date: entry.date, time: String(local.getUTCHours()).padStart(2, '0') + ':' +
      String(local.getUTCMinutes()).padStart(2, '0'), income: entry.income, recoveryKind: entry.recoveryKind, reimbursementPending: entry.reimbursementPending === true && BigInt(entry.recoveredMinor || '0') < BigInt(entry.fx?.paidMinor || entry.minor), transfer: entry.transfer, toAccount: entry.toAccount, minor: entry.minor,
    expenseMinor: entry.expenseMinor, transferFeeMinor: entry.transferFeeMinor, transferCouponMinor: entry.transferCouponMinor,
    grossMinor: entry.grossMinor, discountMinor: entry.discountMinor, tags: entry.tagNames || [],
    tagIds: entry.tagIds || [], recoveryBadges: expenseRecoveryBadges(entry), featureBadges: entryFeatureBadges(entry),
    pendingReimbursementMinor: entry.pendingReimbursementMinor,
    splitCount: entry.splitLineCount || 0, splitCategories: entry.splitCategoryNames || [],
    icon: entry.prepaidId ? $r('app.media.colorful_icon00350') : entry.transfer ? transferPurposeIcon(entry.transferPurpose) : categoryIcon(entry.iconKey, entry.income) };
}

export function filterEntries(entries: LedgerEntry[], kind: LedgerKind, query: string,
  account: string, tagIds: string[] = []): LedgerEntry[] {
  const keyword = query.trim().toLowerCase();
  return entries.filter((entry: LedgerEntry) =>
    (kind === LedgerKind.All || (!entry.prepaidId && (entry.transfer ? kind === LedgerKind.Expense && BigInt(entry.expenseMinor || '0') > BigInt(0) : entry.income === (kind === LedgerKind.Income)))) &&
    (account.length === 0 || entry.account === account || entry.toAccount === account) &&
    tagIds.every((tagId: string) => (entry.tagIds || []).includes(tagId)) &&
    (keyword.length === 0 || (entry.title + entry.category + entry.account + (entry.toAccount || '') +
      (entry.tags || []).join(' ') + ' ' + (entry.splitCategories || []).join(' ')).toLowerCase().includes(keyword)));
}

/** Explicit UI test fixture only. Normal launch has no example transactions. Never persisted. */
export function previewEntries(expanded: boolean = false): LedgerEntry[] {
  const entries: LedgerEntry[] = [
    { id: 'preview-lunch', title: I18nText.get($r('app.string.overview_5')), category: I18nText.get($r('app.string.overview_6')), account: I18nText.get($r('app.string.idx_129')), date: '2026-10-28',
      time: '12:30', income: false, minor: '2800', grossMinor: '3000', discountMinor: '200', icon: categoryIcon('colorful_icon_0287') },
    { id: 'preview-metro', title: I18nText.get($r('app.string.overview_7')), category: I18nText.get($r('app.string.overview_8')), account: I18nText.get($r('app.string.idx_129')), date: '2026-10-28',
      time: '08:20', income: false, minor: '400', grossMinor: '400', discountMinor: '0', icon: categoryIcon('colorful_icon_0111') },
    { id: 'preview-salary', title: I18nText.get($r('app.string.overview_9')), category: I18nText.get($r('app.string.overview_9')), account: I18nText.get($r('app.string.idx_130')), date: '2026-10-25',
      time: '09:00', income: true, minor: '860000', grossMinor: '860000', discountMinor: '0', icon: categoryIcon('colorful_icon_0138') }
  ];
  if (expanded) {
    for (let index = 0; index < 12; index++) {
      entries.push({ id: index === 11 ? 'preview-scroll-tail' : `preview-scroll-${index}`,
        title: index === 11 ? I18nText.get($r('app.string.overview_10')) : `日常支出 ${index + 1}`, category: I18nText.get($r('app.string.overview_6')), account: I18nText.get($r('app.string.idx_129')),
        date: '2026-10-24', time: '12:30', income: false, minor: '1000', grossMinor: '1000', discountMinor: '0', icon: categoryIcon('colorful_icon_0287') });
    }
  }
  return entries;
}


export interface DailyTotals { incomeMinor: string; expenseMinor: string; }

/** Sum only the supplied visible entries; keep integer precision, including values beyond Number.MAX_SAFE_INTEGER. */
export function dailyTotals(entries: LedgerEntry[], date: string): DailyTotals {
  let income = BigInt(0);
  let expense = BigInt(0);
  for (const entry of entries) {
    if (entry.date === date && !entry.prepaidId) {
      if (entry.transfer) { expense += BigInt(entry.expenseMinor || '0'); }
      else if (entry.income) { income += BigInt(entry.minor); } else { expense += BigInt(entry.minor); }
    }
  }
  return { incomeMinor: income.toString(), expenseMinor: expense.toString() };
}

export function isToday(date: string, now: Date = new Date()): boolean {
  const localDate = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
  return date === localDate;
}
