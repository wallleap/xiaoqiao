import { currencyUnit } from '../../core/money/Currencies';
import { CurrencyUnit } from '../../core/money/CurrencyUnit';
import { Money } from '../../core/money/Money';
import { LedgerSnapshot, SavedLedgerEntry } from '../../domain/model/LedgerSnapshot';
import { TRANSFER_PURPOSES, TransferPurpose, transferPurposeLabel } from '../../domain/model/TransferRecord';
import { voucherTypeLabel } from '../../domain/model/ExpenseRecord';

export interface LedgerExportColumn { key: string; label: string; }

/** 导出「来源平台/原始交易单号」两列的取值来源；sourceId 仅取导入行真实编号。 */
export interface LedgerImportSourceValue {
  provider: string;
  sourceId: string;
}

export const LEDGER_EXPORT_COLUMNS: LedgerExportColumn[] = [
  { key: 'date', label: '日期' }, { key: 'time', label: '时间' }, { key: 'kind', label: '类型' },
  { key: 'category', label: '收支分类' }, { key: 'account', label: '账户' }, { key: 'toAccount', label: '转入账户' },
  { key: 'note', label: '备注' }, { key: 'merchant', label: '商户' }, { key: 'address', label: '地址' },
  { key: 'includeInBudget', label: '计入预算' }, { key: 'spendingNature', label: '预算分类' },
  { key: 'spendingNatureColor', label: '预算分类颜色' },
  { key: 'originalEntryId', label: '关联支出ID' }, { key: 'reimbursementPending', label: '待报销' },
  { key: 'latitude', label: '纬度' }, { key: 'longitude', label: '经度' },
  { key: 'fx', label: '多币种快照' }, { key: 'bookPaid', label: '人民币折算金额' },
  { key: 'currency', label: '币种' }, { key: 'gross', label: '原金额' },
  { key: 'discount', label: '优惠' }, { key: 'paid', label: '实付金额' }, { key: 'fee', label: '转账手续费' },
  { key: 'coupon', label: '转账优惠' }, { key: 'transferPurpose', label: '转账用途' },
  { key: 'feeBudget', label: '手续费计入预算' }, { key: 'tags', label: '标签' },
  { key: 'attachments', label: '附件数' }, { key: 'sourcePlatform', label: '来源平台' },
  { key: 'sourceId', label: '原始交易单号' }, { key: 'expectedReimbursement', label: '预计报销金额' },
  { key: 'pendingReimbursement', label: '待报销金额' }, { key: 'voucherType', label: '凭证类型' },
  { key: 'voucherNumber', label: '凭证号' }, { key: 'pdfAttachments', label: 'PDF 附件数' }, { key: 'id', label: '账目ID' },
  { key: 'attachmentLinks', label: '附件链接' }
];
export const DEFAULT_LEDGER_EXPORT_KEYS: string[] = LEDGER_EXPORT_COLUMNS
  .filter((column) => column.key !== 'attachmentLinks').map((column) => column.key);
export const LEDGER_CSV_HEADERS: string[] = LEDGER_EXPORT_COLUMNS
  .filter((column) => DEFAULT_LEDGER_EXPORT_KEYS.includes(column.key)).map((column) => column.label);

function csvCell(value: string): string {
  return '"' + value.replace(/"/g, '""') + '"';
}

function decimal(minor: string, code: string = 'CNY'): string {
  return Money.fromMinorText(minor || '0', currencyUnit(code)).toDecimalString();
}

function time(entry: SavedLedgerEntry): string {
  const local = new Date(entry.occurredAtMs + entry.offsetMinutes * 60000);
  return String(local.getUTCHours()).padStart(2, '0') + ':' + String(local.getUTCMinutes()).padStart(2, '0');
}

/** 待报销 = max(0, min(预计 − 已报销, 实付 − 有效退款 − 有效报销))；预计留空借用剩余可回款口径。 */
export function pendingReimbursementMinor(entry: SavedLedgerEntry): string | undefined {
  if (entry.income || entry.transfer || entry.recoveryKind || entry.prepaidId || entry.fx === undefined) {
    return undefined;
  }
  const paid = BigInt(entry.fx.paidMinor);
  const remaining = paid - BigInt(entry.refundedMinor || '0') - BigInt(entry.reimbursedMinor || '0');
  if (entry.expectedReimbursementMinor === undefined) {
    return (remaining > BigInt(0) ? remaining : BigInt(0)).toString();
  }
  let pending = BigInt(entry.expectedReimbursementMinor) - BigInt(entry.reimbursedMinor || '0');
  if (pending > remaining) { pending = remaining; }
  if (pending < BigInt(0)) { pending = BigInt(0); }
  return pending.toString();
}

export function ledgerExportValue(entry: SavedLedgerEntry, key: string, attachmentLinks?: Map<string, string>): string {
  switch (key) {
    case 'date': return entry.date;
    case 'time': return time(entry);
    case 'kind': return entry.recoveryKind === 'refund' ? '退款' : entry.recoveryKind === 'reimbursement' ? '报销' : entry.transfer ? '转账' : entry.income ? '收入' : '支出';
    case 'category': return entry.category;
    case 'account': return entry.transfer && !entry.account ? '不计入账户' : entry.account;
    case 'toAccount': return entry.toAccount || (entry.transfer ? '不计入账户' : '');
    case 'note': return entry.note;
    case 'merchant': return entry.merchant || '';
    case 'address': return entry.address || '';
    case 'latitude': return entry.location === undefined ? '' : (entry.location.latitudeE6 / 1000000).toFixed(6);
    case 'longitude': return entry.location === undefined ? '' : (entry.location.longitudeE6 / 1000000).toFixed(6);
    case 'includeInBudget': return !entry.income && !entry.transfer && !entry.recoveryKind ? (entry.includeInBudget ? '是' : '否') : '';
    case 'spendingNature': return entry.spendingNatureName || '';
    case 'spendingNatureColor': return entry.spendingNatureColor || '';
    case 'originalEntryId': return entry.originalEntryId || '';
    case 'reimbursementPending': return !entry.income && !entry.transfer && !entry.recoveryKind ? (entry.reimbursementPending ? '是' : '否') : '';
    case 'currency': return entry.fx?.currencyId || 'CNY';
    case 'fx': return entry.fx === undefined ? '' : JSON.stringify(entry.fx);
    case 'bookPaid': return decimal(entry.fx?.bookMinor || entry.minor);
    case 'gross': return decimal(entry.fx?.grossMinor || (entry.recoveryKind ? (-BigInt(entry.minor)).toString() : entry.grossMinor), entry.fx?.currencyId);
    case 'discount': return decimal(entry.discountMinor, entry.fx?.currencyId);
    case 'paid': return decimal(entry.fx?.paidMinor || (entry.recoveryKind ? (-BigInt(entry.minor)).toString() : entry.transfer ? entry.grossMinor : entry.minor), entry.fx?.currencyId);
    case 'fee': return decimal(entry.transferFeeMinor || '0', entry.fx?.currencyId);
    case 'coupon': return decimal(entry.transferCouponMinor || '0', entry.fx?.currencyId);
    case 'transferPurpose': return entry.transfer ?
      ((!entry.account || !entry.toAccount || ['borrow', 'lend', 'external_receipt'].includes(entry.transferPurpose || '')) ?
        (TRANSFER_PURPOSES.find((item: TransferPurpose) => item.key === entry.transferPurpose)?.label || '') :
        transferPurposeLabel(entry.transferPurpose || 'transfer')) : '';
    case 'feeBudget': return entry.transfer ? (entry.feeInBudget === false ? '否' : '是') : '';
    case 'tags': return (entry.tagNames || []).join('|');
    case 'attachments': return String((entry.attachments || []).length);
    case 'attachmentLinks': return attachmentLinks === undefined ? '' : (entry.attachments || [])
      .map((attachment) => attachmentLinks.get(attachment.sha256) ?? '').filter((url: string) => url.length > 0).join('\n');
    case 'sourcePlatform': return entry.sourceProvider || '';
    case 'sourceId': return entry.sourceId || '';
    case 'expectedReimbursement': return entry.expectedReimbursementMinor === undefined ? '' :
      decimal(entry.expectedReimbursementMinor, entry.fx?.currencyId);
    case 'pendingReimbursement': {
      const pending = pendingReimbursementMinor(entry);
      return pending === undefined ? '' : decimal(pending, entry.fx?.currencyId);
    }
    case 'voucherType': return entry.voucherType === undefined ? '' : voucherTypeLabel(entry.voucherType);
    case 'voucherNumber': return entry.voucherNumber || '';
    case 'pdfAttachments': return String((entry.attachments || [])
      .filter((attachment) => attachment.mimeType === 'application/pdf').length);
    case 'id': return entry.id;
    default: return '';
  }
}

export function filterLedgerEntries(entries: SavedLedgerEntry[], kind: string = 'all',
  accountNames: string[] = []): SavedLedgerEntry[] {
  return entries.filter((entry: SavedLedgerEntry) => {
    if (entry.prepaidId) { return false; }
    if (kind === 'income' && (entry.transfer || !entry.income)) { return false; }
    if (kind === 'expense' && (entry.transfer || entry.income)) { return false; }
    if (accountNames.length > 0 && !accountNames.includes(entry.account) &&
      (!entry.transfer || !accountNames.includes(entry.toAccount || ''))) { return false; }
    return true;
  });
}

/** RFC 4180-style UTF-8 CSV with BOM for spreadsheet and Excel compatibility. */
export function exportLedgerCsv(snapshot: LedgerSnapshot,
  selectedKeys: string[] = DEFAULT_LEDGER_EXPORT_KEYS, attachmentLinks?: Map<string, string>): string {
  const selected = LEDGER_EXPORT_COLUMNS.filter((column) => selectedKeys.includes(column.key));
  if (selected.length === 0) { throw new Error('EXPORT_NO_FIELDS'); }
  const lines: string[] = [selected.map((column) => csvCell(column.label)).join(',')];
  for (const entry of snapshot.entries) {
    if (entry.prepaidId) { continue; }
    lines.push(selected.map((column) => csvCell(ledgerExportValue(entry, column.key, attachmentLinks))).join(','));
  }
  return '\uFEFF' + lines.join('\r\n') + '\r\n';
}
