import { MonthlyBudget } from '../../domain/model/MonthlyBudget';
import { relationalStore } from '@kit.ArkData';
import { Diag } from '../Diag';
import { SeedNames } from '../../utils/SeedNames';
import { I18nText } from '../../utils/I18nText';
import { RdbRecoveryAllocation } from './RdbRecoveryAllocation';
import { InstallmentBudgetSettings } from '../settings/InstallmentBudgetSettings';
import { installmentBudgetUsage } from './LedgerInstallmentBudget';
import { LedgerStatistics, StatisticsBucket, StatisticsBucketUnit, StatisticsBudgetCategory,
  StatisticsCategory, StatisticsEntry, StatisticsKind, StatisticsTagCategory } from '../../domain/model/LedgerStatistics';

interface CategoryMeta {
  id: string;
  parentId: string;
  name: string;
  iconKey: string;
  frozenRootId?: string;
  frozenRootName?: string;
  frozenRootIcon?: string;
}

interface NatureMeta {
  id: string;
  name: string;
  colorKey: string;
}

interface StatisticsRawEntry {
  id: string;
  /** 导航目标交易 id；拆分明细行展开后 id 带行 ID 后缀，导航仍指向原交易。 */
  navigationId: string;
  kind: string;
  tagSourceId?: string;
  note: string;
  categoryId: string;
  natureId: string;
  includeInBudget: boolean;
  bookMinor: string;
  paidMinor: string;
  date: string;
  feeMinor: string;
  feeInExpense: boolean;
  feeInBudget: boolean;
  transferPurpose?: string;
  occurredAtMs: number;
}

interface CategoryTotal {
  key: string;
  name: string;
  iconKey: string;
  amount: bigint;
}

interface BudgetCategoryTotal {
  key: string;
  name: string;
  colorKey: string;
  amount: bigint;
}

interface TagMeta {
  id: string;
  name: string;
  colorKey: string;
}

interface TagTotal {
  tag: TagMeta;
  amount: bigint;
  entryCount: number;
}

const TRANSFER_FEE_KEY: string = 'transfer_fee';
const UNASSIGNED_KEY: string = 'unassigned';

function pad(value: number): string {
  return String(value).padStart(2, '0');
}

function parseDate(value: string): Date {
  const parts = value.split('-');
  return new Date(Date.UTC(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]), 12, 0, 0, 0));
}

function formatDate(date: Date): string {
  return `${date.getUTCFullYear()}-${pad(date.getUTCMonth() + 1)}-${pad(date.getUTCDate())}`;
}

function nextDay(value: string): string {
  const date = parseDate(value);
  date.setUTCDate(date.getUTCDate() + 1);
  return formatDate(date);
}

function nextMonth(value: string): string {
  const date = parseDate(value);
  date.setUTCMonth(date.getUTCMonth() + 1);
  return formatDate(date);
}

function bucketKey(date: string, unit: StatisticsBucketUnit, startDay: number = 1): string {
  return unit === 'month' ? MonthlyBudget.monthForDate(date, startDay) : date;
}

function bucketLabel(key: string, unit: StatisticsBucketUnit): string {
  if (unit === 'month') { return Number(key.substring(5)) + '月'; }
  return `${Number(key.substring(5, 7))}/${Number(key.substring(8, 10))}`;
}

function shareOf(amount: bigint, total: bigint): number {
  if (total <= BigInt(0)) { return 0; }
  return Number(amount * BigInt(10000) / total) / 100;
}

export class RdbStatisticsRepository {
  private readonly store: relationalStore.RdbStore;

  constructor(store: relationalStore.RdbStore) {
    this.store = store;
  }

  private validateRange(startDate: string, endDateExclusive: string): void {
    const pattern = /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/;
    if (!pattern.test(startDate) || !pattern.test(endDateExclusive) || startDate >= endDateExclusive) {
      throw new Error('INVALID_STATISTICS_RANGE');
    }
  }

  private async categories(bookId: string): Promise<Map<string, CategoryMeta>> {
    try {
      const values: Map<string, CategoryMeta> = new Map();
      const rows = await this.store.querySql(
        "SELECT id,COALESCE(parent_id,''),name,COALESCE(icon_key,'other'),COALESCE(frozen_root_id,''),COALESCE(frozen_root_name,''),COALESCE(frozen_root_icon,'') FROM v_historical_categories WHERE book_id=?",
        [bookId]);
      try {
        while (rows.goToNextRow()) {
          values.set(rows.getString(0), { id: rows.getString(0), parentId: rows.getString(1),
            name: rows.getString(2), iconKey: rows.getString(3), frozenRootId: rows.getString(4), frozenRootName: rows.getString(5), frozenRootIcon: rows.getString(6) });
        }
      } finally { rows.close(); }
      return values;
    } catch (error) {
      Diag.error('RdbStatisticsRepository.categories', error);
      throw error as Error;
    }
  }

  private async natures(bookId: string): Promise<Map<string, NatureMeta>> {
    try {
      const values: Map<string, NatureMeta> = new Map();
      const rows = await this.store.querySql(
        "SELECT id,name,COALESCE(custom_color,color_token,'neutral') FROM spending_natures WHERE book_id=? AND deleted_at_ms IS NULL", [bookId]);
      try {
        while (rows.goToNextRow()) {
          values.set(rows.getString(0), { id: rows.getString(0), name: rows.getString(1), colorKey: rows.getString(2) });
        }
      } finally { rows.close(); }
      return values;
    } catch (error) {
      Diag.error('RdbStatisticsRepository.natures', error);
      throw error as Error;
    }
  }

  private async tagLinks(bookId: string, startDate: string, endDateExclusive: string): Promise<Map<string, TagMeta[]>> {
    try {
      const links: Map<string, TagMeta[]> = new Map();
      const rows = await this.store.querySql('SELECT tt.transaction_id,g.id,g.name,COALESCE(g.color_token,\'neutral\') ' +
        'FROM transaction_tags tt JOIN tags g ON g.id=tt.tag_id JOIN v_posted_transactions tx ON tx.id=tt.transaction_id ' +
        'WHERE tt.book_id=? AND ((tx.occurred_local_date>=? AND tx.occurred_local_date<?) OR EXISTS(SELECT 1 FROM v_expense_recoveries r WHERE r.transaction_id=tx.id AND r.local_date>=? AND r.local_date<?)) ' +
        'ORDER BY g.sort_order,g.created_at_ms,g.id',
        [bookId, startDate, endDateExclusive, startDate, endDateExclusive]);
      try {
        while (rows.goToNextRow()) {
          const transactionId = rows.getString(0);
          const values = links.get(transactionId) || [];
          values.push({ id: rows.getString(1), name: rows.getString(2), colorKey: rows.getString(3) });
          links.set(transactionId, values);
        }
      } finally { rows.close(); }
      return links;
    } catch (error) {
      Diag.error('RdbStatisticsRepository.tagLinks', error);
      throw error as Error;
    }
  }

  private async rawEntries(bookId: string, startDate: string, endDateExclusive: string): Promise<StatisticsRawEntry[]> {
    try {
      const values: StatisticsRawEntry[] = [];
      const rows = await this.store.querySql(
        "SELECT t.id,t.kind,COALESCE(t.note,''),COALESCE(p.category_id,t.category_id,''),COALESCE(raw.spending_nature_id,'')," +
        "t.include_in_budget," +
        "CAST(CASE WHEN p.line_id IS NOT NULL AND m.id IS NOT NULL THEN COALESCE(a.book_minor,0) ELSE COALESCE(p.book_minor,t.book_minor,0) END AS TEXT)," +
        "CAST(CASE WHEN p.line_id IS NOT NULL AND m.id IS NOT NULL THEN COALESCE(a.amount_minor,0) ELSE COALESCE(p.amount_minor,t.paid_minor,0) END AS TEXT)," +
        "t.occurred_local_date,CAST(COALESCE(d.book_fee_minor,0) AS TEXT),COALESCE(d.fee_in_expense,1)," +
        "COALESCE(d.fee_in_budget,1),t.occurred_at_ms,COALESCE(p.line_id,''),COALESCE(d.purpose,'') " +
        "FROM v_posted_transactions t JOIN transactions raw ON raw.id=t.id LEFT JOIN v_transfer_details d ON d.transaction_id=t.id " +
        "LEFT JOIN v_expense_personal_lines p ON p.transaction_id=t.id AND p.book_id=t.book_id AND t.kind='expense' " +
        "LEFT JOIN expense_share_members m ON m.transaction_id=t.id AND m.book_id=t.book_id AND m.is_self=1 AND p.line_id IS NOT NULL " +
        "LEFT JOIN expense_share_allocations a ON a.line_id=p.line_id AND a.book_id=t.book_id AND a.member_id=m.id " +
        "WHERE t.book_id=? AND t.occurred_local_date>=? AND t.occurred_local_date<? " +
        "ORDER BY t.occurred_at_ms DESC,t.created_at_ms DESC,t.id DESC",
        [bookId, startDate, endDateExclusive]);
      try {
        while (rows.goToNextRow()) {
          const id = rows.getString(0);
          const kind = rows.getString(1);
          const note = rows.getString(2);
          const natureId = rows.getString(4);
          const includeInBudget = rows.getLong(5) === 1;
          const date = rows.getString(8);
          const feeMinor = rows.getString(9);
          const feeInExpense = rows.getLong(10) === 1;
          const feeInBudget = rows.getLong(11) === 1;
          const occurredAtMs = rows.getLong(12);
          const lineId = rows.getString(13);
          values.push({ id: lineId.length > 0 ? id + '#' + lineId : id, navigationId: id, tagSourceId: id, kind: kind, note: note,
            categoryId: rows.getString(3), natureId: natureId, includeInBudget: includeInBudget,
            bookMinor: rows.getString(6), paidMinor: rows.getString(7), date: date,
            feeMinor: feeMinor, feeInExpense: feeInExpense, feeInBudget: feeInBudget, occurredAtMs: occurredAtMs,
            transferPurpose: rows.getString(14) });
        }
      } finally { rows.close(); }
      const personalRefundLines = await RdbRecoveryAllocation.personalLines(this.store, bookId, startDate, endDateExclusive);
      const receipts = await this.store.querySql(
        "SELECT r.id,r.transaction_id,r.kind,r.note,COALESCE(l.category_id,r.category_id),COALESCE(r.spending_nature_id,'')," +
        "r.include_in_budget,CAST(CASE WHEN m.id IS NULL THEN r.book_minor ELSE COALESCE(f.book_minor,0) END AS TEXT)," +
        "r.local_date,r.occurred_at_ms,COALESCE(l.id,''),CAST(COALESCE(a.book_minor,r.book_minor) AS TEXT)," +
        "CAST(r.book_minor AS TEXT),COALESCE(m.id,'') FROM v_expense_recoveries r " +
        "LEFT JOIN expense_share_members m ON m.transaction_id=r.transaction_id AND m.book_id=r.book_id AND m.is_self=1 " +
        "LEFT JOIN expense_share_refund_allocations f ON f.recovery_id=r.id AND f.book_id=r.book_id AND f.member_id=m.id " +
        "LEFT JOIN v_recovery_line_flows a ON a.recovery_id=r.id AND a.book_id=r.book_id " +
        "LEFT JOIN v_expense_lines l ON l.id=a.line_id AND l.book_id=a.book_id " +
        "WHERE r.book_id=? AND r.local_date>=? AND r.local_date<? ORDER BY r.id,l.sort_order,l.id",
        [bookId, startDate, endDateExclusive]);
      try {
        let previousId = '';
        while (receipts.goToNextRow()) {
          const id = receipts.getString(0);
          const firstLine = id !== previousId;
          previousId = id;
          const selfBookMinor = BigInt(receipts.getString(7));
          let lineId = receipts.getString(10);
          let categoryId = receipts.getString(4);
          let amount = selfBookMinor;
          if (lineId.length > 0) {
            if (receipts.getString(13).length === 0) {
              amount = BigInt(receipts.getString(11));
            } else {
              const attribution = personalRefundLines.get(id);
              if (attribution === undefined) {
                // 无法匹配原分摊的历史回款只冲总额与消费性质，避免冲减错误分类。
                if (!firstLine) { continue; }
                lineId = '';
                categoryId = '';
              } else {
                amount = attribution.get(lineId) ?? BigInt(0);
              }
            }
          }
          const minor = (-amount).toString();
          values.push({ id: lineId.length > 0 ? id + '#' + lineId : id, navigationId: id, tagSourceId: receipts.getString(1),
            kind: 'expense', note: I18nText.get(receipts.getString(2) === 'refund' ? $r('app.string.recovery_4') : $r('app.string.recovery_25')) +
              (receipts.getString(3) ? ' · ' + receipts.getString(3) : ''),
            categoryId: categoryId, natureId: receipts.getString(5), includeInBudget: receipts.getLong(6) === 1,
            bookMinor: minor, paidMinor: minor, date: receipts.getString(8), occurredAtMs: receipts.getLong(9),
            feeMinor: '0', feeInExpense: false, feeInBudget: false });
        }
      } finally { receipts.close(); }
      values.sort((a: StatisticsRawEntry, b: StatisticsRawEntry) => b.occurredAtMs - a.occurredAtMs || a.id.localeCompare(b.id));
      return values;
    } catch (error) {
      Diag.error('RdbStatisticsRepository.rawEntries', error);
      throw error as Error;
    }
  }

  private rootCategory(id: string, categories: Map<string, CategoryMeta>): CategoryMeta | undefined {
    let current = categories.get(id);
    if (current?.frozenRootId) { return { id: current.frozenRootId, parentId: '', name: current.frozenRootName || current.name, iconKey: current.frozenRootIcon || current.iconKey }; }
    const visited: Set<string> = new Set();
    while (current !== undefined && current.parentId.length > 0 && !visited.has(current.id)) {
      visited.add(current.id);
      const parent = categories.get(current.parentId);
      if (parent === undefined) { break; }
      current = parent;
    }
    return current;
  }

  private effectiveAmount(entry: StatisticsRawEntry, kind: StatisticsKind): bigint {
    if (kind === 'income') { return entry.kind === 'income' ? BigInt(entry.bookMinor || entry.paidMinor) : BigInt(0); }
    if (entry.kind === 'expense') { return BigInt(entry.bookMinor || entry.paidMinor); }
    return entry.kind === 'transfer' && entry.feeInExpense ? BigInt(entry.feeMinor) : BigInt(0);
  }

  private buildBuckets(startDate: string, endDateExclusive: string, unit: StatisticsBucketUnit,
    totals: Map<string, bigint>, monthStartDay: number = 1): StatisticsBucket[] {
    const buckets: StatisticsBucket[] = [];
    let cursor = startDate;
    const limit = endDateExclusive;
    let guard = 0;
    while (cursor < limit && guard < 4000) {
      const key = bucketKey(cursor, unit, monthStartDay);
      buckets.push({ key: key, label: bucketLabel(key, unit), amountMinor: (totals.get(key) || BigInt(0)).toString() });
      cursor = unit === 'month' ? MonthlyBudget.period(key, monthStartDay).endExclusive : nextDay(cursor);
      guard++;
    }
    return buckets;
  }

  async snapshot(bookId: string, startDate: string, endDateExclusive: string, kind: StatisticsKind,
    unit: StatisticsBucketUnit, monthStartDay: number = 1): Promise<LedgerStatistics> {
    this.validateRange(startDate, endDateExclusive);
    const records = await this.rawEntries(bookId, startDate, endDateExclusive);
    const categories = await this.categories(bookId);
    const natures = await this.natures(bookId);
    const tagsByTransaction = await this.tagLinks(bookId, startDate, endDateExclusive);
    const installmentBudget = kind === 'expense' && InstallmentBudgetSettings.enabled() ?
      await installmentBudgetUsage(this.store, bookId, { start: startDate, endExclusive: endDateExclusive }) : undefined;
    const categoryTotals: Map<string, CategoryTotal> = new Map();
    const budgetTotals: Map<string, BudgetCategoryTotal> = new Map();
    const bucketTotals: Map<string, bigint> = new Map();
    const tagTotals: Map<string, TagTotal> = new Map();
    let total = BigInt(0);
    for (const entry of records) {
      const amount = this.effectiveAmount(entry, kind);
      if (amount === BigInt(0)) { continue; }
      total += amount;
      const key = bucketKey(entry.date, unit, monthStartDay);
      bucketTotals.set(key, (bucketTotals.get(key) || BigInt(0)) + amount);
      for (const tag of tagsByTransaction.get(entry.tagSourceId || entry.id) || []) {
        const current = tagTotals.get(tag.id);
        tagTotals.set(tag.id, { tag: tag, amount: (current?.amount || BigInt(0)) + amount,
          entryCount: (current?.entryCount || 0) + 1 });
      }
      if (entry.kind === 'transfer') {
        const current = categoryTotals.get(TRANSFER_FEE_KEY);
        categoryTotals.set(TRANSFER_FEE_KEY, { key: TRANSFER_FEE_KEY, name: I18nText.get($r('app.string.seed_transfer_fee')), iconKey: 'transfer',
          amount: (current?.amount || BigInt(0)) + amount });
        if (kind === 'expense' && entry.feeInBudget) {
          const assigned = budgetTotals.get(UNASSIGNED_KEY);
          budgetTotals.set(UNASSIGNED_KEY, { key: UNASSIGNED_KEY, name: I18nText.get($r('app.string.seed_unassigned')), colorKey: 'neutral',
            amount: (assigned?.amount || BigInt(0)) + amount });
        }
        continue;
      }
      const category = this.rootCategory(entry.categoryId, categories);
      if (category !== undefined) {
        const current = categoryTotals.get(category.id);
        categoryTotals.set(category.id, { key: category.id, name: SeedNames.category(category.name), iconKey: category.iconKey,
          amount: (current?.amount || BigInt(0)) + amount });
      }
      if (kind === 'expense' && entry.kind === 'expense' && entry.includeInBudget && installmentBudget === undefined) {
        const nature = entry.natureId.length > 0 ? natures.get(entry.natureId) : undefined;
        const natureKey = nature?.id || UNASSIGNED_KEY;
        const current = budgetTotals.get(natureKey);
        budgetTotals.set(natureKey, { key: natureKey, name: nature !== undefined ? SeedNames.nature(nature.name) : I18nText.get($r('app.string.seed_unassigned')),
          colorKey: nature?.colorKey || 'neutral', amount: (current?.amount || BigInt(0)) + amount });
      }
    }
    const categoryValues: StatisticsCategory[] = [];
    categoryTotals.forEach((value: CategoryTotal) => {
      categoryValues.push({ key: value.key, name: value.name, iconKey: value.iconKey, amountMinor: value.amount.toString(),
        share: shareOf(value.amount, total) });
    });
    categoryValues.sort((left: StatisticsCategory, right: StatisticsCategory): number => {
      const leftAmount = BigInt(left.amountMinor);
      const rightAmount = BigInt(right.amountMinor);
      if (leftAmount === rightAmount) { return left.name.localeCompare(right.name, 'zh-CN'); }
      return leftAmount > rightAmount ? -1 : 1;
    });
    if (installmentBudget !== undefined) {
      budgetTotals.clear();
      installmentBudget.natureUsed.forEach((amountMinor: string, rawNatureKey: string): void => {
        const amount = BigInt(amountMinor);
        if (amount === BigInt(0)) { return; }
        const natureKey = rawNatureKey.length > 0 ? rawNatureKey : UNASSIGNED_KEY;
        const nature = rawNatureKey.length > 0 ? natures.get(rawNatureKey) : undefined;
        budgetTotals.set(natureKey, { key: natureKey, name: nature !== undefined ? SeedNames.nature(nature.name) : I18nText.get($r('app.string.seed_unassigned')),
          colorKey: nature?.colorKey || 'neutral', amount: amount });
      });
    }
    const budgetValues: StatisticsBudgetCategory[] = [];
    const budgetTotal = installmentBudget !== undefined ? BigInt(installmentBudget.totalMinor) : total;
    budgetTotals.forEach((value: BudgetCategoryTotal) => {
      budgetValues.push({ key: value.key, name: value.name, colorKey: value.colorKey, amountMinor: value.amount.toString(),
        share: shareOf(value.amount, budgetTotal) });
    });
    budgetValues.sort((left: StatisticsBudgetCategory, right: StatisticsBudgetCategory): number => {
      const leftAmount = BigInt(left.amountMinor);
      const rightAmount = BigInt(right.amountMinor);
      if (leftAmount === rightAmount) { return left.name.localeCompare(right.name, 'zh-CN'); }
      return leftAmount > rightAmount ? -1 : 1;
    });
    const tagValues: StatisticsTagCategory[] = [];
    tagTotals.forEach((value: TagTotal) => {
      tagValues.push({ key: value.tag.id, name: value.tag.name, colorKey: value.tag.colorKey,
        amountMinor: value.amount.toString(), share: shareOf(value.amount, total), entryCount: value.entryCount });
    });
    tagValues.sort((left: StatisticsTagCategory, right: StatisticsTagCategory): number => {
      const leftAmount = BigInt(left.amountMinor);
      const rightAmount = BigInt(right.amountMinor);
      if (leftAmount === rightAmount) { return left.name.localeCompare(right.name, 'zh-CN'); }
      return leftAmount > rightAmount ? -1 : 1;
    });
    return { bookId: bookId, startDate: startDate, endDateExclusive: endDateExclusive, kind: kind,
      totalMinor: total.toString(), buckets: this.buildBuckets(startDate, endDateExclusive, unit, bucketTotals, monthStartDay),
      categories: categoryValues, budgetCategories: kind === 'expense' ? budgetValues : [], tagCategories: tagValues };
  }

  async entries(bookId: string, startDate: string, endDateExclusive: string, kind: StatisticsKind,
    categoryKey: string, tagId: string = ''): Promise<StatisticsEntry[]> {
    this.validateRange(startDate, endDateExclusive);
    const records = await this.rawEntries(bookId, startDate, endDateExclusive);
    const categories = await this.categories(bookId);
    const tagsByTransaction = await this.tagLinks(bookId, startDate, endDateExclusive);
    const values: StatisticsEntry[] = [];
    for (const entry of records) {
      const amount = this.effectiveAmount(entry, kind);
      if (amount === BigInt(0)) { continue; }
      let entryKey = TRANSFER_FEE_KEY;
      let entryName = I18nText.get($r('app.string.seed_transfer_fee'));
      let iconKey = entry.transferPurpose || 'transfer';
      if (entry.kind !== 'transfer') {
        const category = this.rootCategory(entry.categoryId, categories);
        entryKey = category?.id || '';
        entryName = category !== undefined && category.name.length > 0 ? SeedNames.category(category.name) : I18nText.get($r('app.string.seed_unknown_category'));
        iconKey = category?.iconKey || 'other';
      }
      if (categoryKey.length > 0 && categoryKey !== entryKey) { continue; }
      if (tagId.length > 0 && !(tagsByTransaction.get(entry.tagSourceId || entry.id) || []).some((tag: TagMeta) => tag.id === tagId)) {
        continue;
      }
      values.push({ id: entry.id, transactionId: entry.navigationId, title: entry.note.length > 0 ? entry.note : entryName, categoryKey: entryKey,
        categoryName: entryName, iconKey: iconKey, date: entry.date, amountMinor: amount.toString() });
    }
    return values;
  }
}
