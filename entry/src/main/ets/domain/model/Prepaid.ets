import { Money } from '../../core/money/Money';
import { LedgerAttachmentDraft } from './LedgerAttachment';
import { LedgerLocation } from './LedgerLocation';
import { I18nText } from '../../utils/I18nText';

/** Original entry form context, retained without creating an ordinary expense at payment time. */
export interface PrepaidEntryContext {
  categoryId: string;
  categoryName: string;
  spendingNatureId: string;
  includeInBudget: boolean;
  grossMinor: string;
  discountMinor: string;
  addressText: string;
  location?: LedgerLocation;
  tagIds: string[];
  tagNames: string[];
}
interface PrepaidQuoteData {
  entry?: PrepaidEntryContext;
}
export function prepaidEntryContext(json: string): PrepaidEntryContext | undefined {
  try {
    const value=(JSON.parse(json) as PrepaidQuoteData).entry;
    if (value===undefined || !Array.isArray(value.tagIds) || !Array.isArray(value.tagNames) || typeof value.categoryId!=='string' || typeof value.addressText!=='string') { return undefined; }
    return value;
  } catch (_) { return undefined; }
}

export type PrepaidEventKind = 'fund' | 'consume' | 'refund';
export interface PrepaidProject {
  bookCurrencyId?: string;
  id: string;
  bookId: string;
  name: string;
  merchant: string;
  currencyId: string;
  expiryDate: string;
  note: string;
  includeInNetAssets: boolean;
  revision: number;
  fundedMinor: string;
  consumedMinor: string;
  refundedMinor: string;
  remainingMinor: string;
  remainingBookMinor: string;
}
export interface PrepaidEvent {
  entryContext?: PrepaidEntryContext;
  id: string;
  projectId: string;
  kind: PrepaidEventKind;
  amountMinor: string;
  bookMinor: string;
  accountId: string;
  accountName: string;
  accountCurrencyId: string;
  cashMinor: string;
  cashBookMinor: string;
  transactionId: string;
  localDate: string;
  occurredAtMs: number;
  note: string;
  attachments: LedgerAttachmentDraft[];
  remainingMinor: string;
  remainingBookMinor: string;
}
export interface PrepaidDetail { project: PrepaidProject; events: PrepaidEvent[]; }
export interface PrepaidProjectCommand {
  id: string;
  bookId: string;
  name: string;
  merchant: string;
  currencyId: string;
  expiryDate: string;
  note: string;
  includeInNetAssets: boolean;
  expectedRevision?: number;
}
export interface PrepaidEventCommand {
  entryContext?: PrepaidEntryContext;
  id: string;
  projectId: string;
  bookId: string;
  expectedRevision: number;
  kind: PrepaidEventKind;
  amount: Money;
  accountId: string;
  cash?: Money;
  cashBook?: Money;
  /** Public/manual quote metadata captured with each payment, never refreshed retroactively. */
  rateSource: string;
  rateDate: string;
  bookRate: string;
  cashRate: string;
  categoryId: string;
  incomeCategoryId: string;
  spendingNatureId: string;
  includeInBudget: boolean;
  occurredAtMs: number;
  localDate: string;
  offsetMinutes: number;
  note: string;
  attachments?: LedgerAttachmentDraft[];
}
export interface PrepaidAllocation { fundId: string; amountMinor: string; bookMinor: string; }

/** FIFO by immutable payment creation order; last use of a lot consumes its exact remaining cost. */
export function allocatePrepaid(events: PrepaidEvent[], amount: bigint): PrepaidAllocation[] {
  if (amount <= BigInt(0)) { throw new Error('PREPAID_AMOUNT'); }
  const result: PrepaidAllocation[] = [];
  let remaining = amount;
  for (const event of events) {
    if (event.kind !== 'fund' || remaining === BigInt(0)) { continue; }
    const available = BigInt(event.remainingMinor);
    if (available <= BigInt(0)) { continue; }
    const used = remaining < available ? remaining : available;
    const cost = BigInt(event.remainingBookMinor);
    const numerator = cost * used;
    const book = used === available ? cost : numerator / available +
      (numerator % available * BigInt(2) >= available ? BigInt(1) : BigInt(0));
    result.push({ fundId: event.id, amountMinor: used.toString(), bookMinor: book.toString() });
    remaining -= used;
  }
  if (remaining !== BigInt(0)) { throw new Error('PREPAID_EXCEEDS_REMAINING'); }
  return result;
}

export function validPrepaidDate(text: string): boolean {
  return /^\d{4}-\d{2}-\d{2}$/.test(text) && Number.isFinite(Date.parse(text + 'T00:00:00Z')) &&
    new Date(text + 'T00:00:00Z').toISOString().substring(0, 10) === text;
}
export function prepaidToday(): string {
  const date = new Date();
  return `${date.getFullYear()}-${String(date.getMonth()+1).padStart(2,'0')}-${String(date.getDate()).padStart(2,'0')}`;
}
export function prepaidStatus(project: PrepaidProject): string {
  if (BigInt(project.remainingMinor) === BigInt(0)) { return BigInt(project.fundedMinor) > BigInt(0) ? I18nText.get($r('app.string.prepaid_89')) : I18nText.get($r('app.string.prepaidm_1')); }
  return BigInt(project.consumedMinor) > BigInt(0) || BigInt(project.refundedMinor) > BigInt(0) ? I18nText.get($r('app.string.prepaidm_2')) : I18nText.get($r('app.string.prepaid_88'));
}
export function prepaidExpiry(project: PrepaidProject): string {
  if (!project.expiryDate || BigInt(project.remainingMinor) === BigInt(0)) { return ''; }
  const days = Math.round((Date.parse(project.expiryDate + 'T00:00:00Z') - Date.parse(prepaidToday() + 'T00:00:00Z')) / 86400000);
  return days < 0 ? I18nText.get($r('app.string.prepaidm_3')) : days === 0 ? I18nText.get($r('app.string.prepaidm_4')) : days <= 30 ? days.toString() + I18nText.get($r('app.string.prepaid_8')) : '';
}
export function prepaidError(error: Error): string {
  const code = error.message || '';
  if (code.includes('PREPAID_EXCEEDS') || code.includes('PREPAID_ALLOCATION')) { return I18nText.get($r('app.string.prepaidm_5')); }
  if (code.includes('PREPAID_CHANGED')) { return I18nText.get($r('app.string.prepaidm_6')); }
  if (code.includes('PREPAID_LINKED')) { return I18nText.get($r('app.string.prepaidm_7')); }
  if (code.includes('PREPAID_UNDO')) { return I18nText.get($r('app.string.prepaidm_8')); }
  if (code.includes('ACCOUNT_UNAVAILABLE')) { return I18nText.get($r('app.string.prepaidm_9')); }
  if (code.includes('CATEGORY_UNAVAILABLE')) { return I18nText.get($r('app.string.prepaidm_10')); }
  if (code.includes('EXPENSE_HAS_RECOVERIES')) { return I18nText.get($r('app.string.prepaidm_11')); }
  if (code.includes('PREPAID_AMOUNT') || code.includes('FX_') || code.includes('AMOUNT') || code.includes('CURRENCY')) { return I18nText.get($r('app.string.prepaidm_12')); }
  if (code.includes('PREPAID_DATE')) { return I18nText.get($r('app.string.prepaidm_13')); }
  if (code.includes('PREPAID_NAME')) { return I18nText.get($r('app.string.prepaidm_14')); }
  return I18nText.get($r('app.string.prepaidm_15'));
}
