import { FxEntrySnapshot, parseFxEntry } from '../../domain/model/FxEntrySnapshot';
import { CURRENCIES, CurrencyDefinition, currencyUnit } from '../../core/money/Currencies';
import { isSpendingNatureColor, isCustomNatureColor } from '../../domain/model/SpendingNature';
import { CurrencyUnit } from '../../core/money/CurrencyUnit';
import { Money } from '../../core/money/Money';
import { canOmitTransferAccount } from '../../domain/model/TransferRecord';
import { matchImportedAccount } from '../../domain/model/ImportedAccountMatch';
import { ExpenseCategory, LedgerAccount, LedgerSnapshot } from '../../domain/model/LedgerSnapshot';
import { SeedNames } from '../../utils/SeedNames';
import { BackupFiles } from '../backup/BackupFiles';
import { EXPENSE_CATEGORY_PRESET } from '../rdb/ExpenseCategoryPreset';
import { INCOME_CATEGORY_PRESET } from '../rdb/IncomeCategoryPreset';
import { expenseHintTarget, isBroadExpenseName } from './ImportCategoryHints';
import { util } from '@kit.ArkTS';
import { LedgerLocation, locationFromDegrees } from '../../domain/model/LedgerLocation';

export interface CsvTable {
  headers: string[];
  rows: string[][];
  rowNumbers?: number[];
  delimiter: string;
}

export interface CsvColumnMapping {
  fx?: number;
  currency?: number;
  date: number;
  time: number;
  type: number;
  amount: number;
  transferAmount: number;
  category: number;
  account: number;
  toAccount: number;
  purpose: number;
  fee: number;
  coupon: number;
  feeBudget: number;
  note: number;
  sourceId: number;
  merchant: number;
  address: number;
  /** Optional for compatibility with saved mappings and callers created before map export. */
  includeInBudget?: number;
  spendingNature?: number;
  spendingNatureColor?: number;
  originalEntryId?: number;
  reimbursementPending?: number;
  latitude?: number;
  longitude?: number;
  status: number;
}

export interface CsvPreviewRow {
  categoryReview?: ImportCategoryReview;
  balanceSnapshotRawAmount?: string;
  receiptSourceAccounts?: string[];
  receiptSourceColumn?: number;
  receiptAccountCurrencyId?: string;
  currencyId?: string;
  occurredAtMs?: number;
  fx?: FxEntrySnapshot;
  rowNumber: number;
  raw: string[];
  date: string;
  time: string;
  timeKnown: boolean;
  type: string;
  amount: string;
  categoryId: string;
  categoryName: string;
  createCategory: boolean;
  accountId: string;
  accountName: string;
  createAccount: boolean;
  toAccountId?: string;
  toAccountName?: string;
  createToAccount?: boolean;
  transferPurpose?: string;
  transferFee?: string;
  transferCoupon?: string;
  feeInBudget?: boolean;
  sourceId: string;
  duplicate: boolean;
  duplicateReason: string;
  selected: boolean;
  merchant: string;
  address: string;
  location?: LedgerLocation;
  includeInBudget?: boolean;
  spendingNatureId?: string;
  originalEntryId?: string;
  reimbursementPending?: boolean;
  sourceStatus: string;
  note: string;
  valid: boolean;
  issues: string[];
}

export interface ImportReceiptAccountChoice {
  rowNumber: number;
  accountId?: string;
  sourceColumn?: number;
}

export interface ImportCategoryReview {
  source: string;
  product: string;
  state: 'suggested' | 'pending' | 'kept' | 'chosen';
}

export interface CsvImportOptions {
  categoryChoices?: Map<number, string>;
  receiptAccountChoices?: ImportReceiptAccountChoice[];
  fileSha256?: string;
  sheetName?: string;
  platform?: string;
  includeExpensesInBudget?: boolean;
  createMissingCategories: boolean;
  createMissingAccounts: boolean;
  feeInBudget?: boolean;
  existingIds: string[];
}

export async function readDelimitedText(uri: string): Promise<string> {
  const bytes = new Uint8Array(await BackupFiles.read(uri, 8 * 1024 * 1024));
  try { return util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(bytes); }
  catch (_) { return util.TextDecoder.create('gb18030').decodeToString(bytes); }
}

interface ParsedAmount {
  decimal: string;
  negative: boolean;
}

interface ParsedDateTime {
  localDate: string;
  time: string;
  timeKnown: boolean;
  occurredAtMs: number;
  offsetMinutes: number;
}

function normalizeHeader(value: string): string {
  return value.trim().toLowerCase().replace(/\s+/g, '').replace(/./g,
    (char: string): string => TRADITIONAL_SIMPLIFIED[char] || char);
}

/** 常见繁体异写 → 简体，只覆盖导入分类、账户文本中高频字，不是完整转换表。 */
const TRADITIONAL_SIMPLIFIED: Record<string, string> = {
  '頭': '头', '髮': '发', '車': '车', '醫': '医', '書': '书', '幣': '币', '飲': '饮', '費': '费',
  '購': '购', '場': '场', '學': '学', '紅': '红', '時': '时', '運': '运', '動': '动', '錢': '钱',
  '藥': '药', '飛': '飞', '遊': '游', '戲': '戏', '綫': '线', '網': '网', '點': '点', '餅': '饼',
  '會': '会', '視': '视', '聽': '听', '廣': '广', '開': '开', '關': '关', '門': '门', '電': '电',
  '話': '话', '腦': '脑', '機': '机', '險': '险', '檢': '检', '體': '体', '買': '买', '賣': '卖',
  '養': '养', '禮': '礼', '鐵': '铁', '樂': '乐', '業': '业', '兒': '儿', '雜': '杂', '讀': '读',
  '產': '产', '總': '总', '應': '应', '當': '当', '麼': '么', '號': '号', '價': '价', '現': '现',
  '類': '类', '發': '发', '見': '见', '記': '记', '賬': '账', '帳': '账', '單': '单'
};

function column(headers: string[], aliases: string[]): number {
  for (let index = 0; index < headers.length; index++) {
    const header = normalizeHeader(headers[index]);
    if (aliases.some((alias: string) => header === normalizeHeader(alias))) { return index; }
  }
  return -1;
}

export function detectCsvMapping(headers: string[], platform: string = ''): CsvColumnMapping {
  const mapping: CsvColumnMapping = {
    fx: column(headers, ['多币种快照']), currency: column(headers, ['币种', 'currency']),
    date: column(headers, ['日期', '交易时间', '交易日期', 'date', 'time']),
    time: column(headers, ['时间', '交易时刻', 'clock', 'timeonly']),
    type: column(headers, ['类型', '收支类型', '收/支', '方向', 'type']),
    amount: column(headers, ['金额', '金额(元)', '金额（元）', '实付金额', '交易金额', 'amount']),
    transferAmount: column(headers, ['原金额', '转账金额', '转出金额', 'transferamount']),
    category: column(headers, ['分类', '收支分类', '交易分类', '交易类型', 'category']),
    account: column(headers, ['账户', '付款账户', '支付方式', '收/付款方式', 'account']),
    toAccount: column(headers, ['转入账户', '收款账户', '对方账户', '到账账户', 'targetaccount']),
    purpose: column(headers, ['转账用途', '用途', '交易用途', '交易类型', 'purpose']),
    fee: column(headers, ['手续费', '转账手续费', '服务费', 'fee']),
    coupon: column(headers, ['转账优惠', '还款优惠', '优惠券', 'coupon']),
    feeBudget: column(headers, ['手续费计入预算', '手续费入预算', 'feebudget']),
    note: column(headers, ['备注', '商品', '说明', 'note', 'memo']),
    sourceId: column(headers, ['账目ID', '交易单号', '交易订单号', '来源记录编号', 'sourceid', 'transactionid']),
    merchant: column(headers, ['商户', '交易对方', '商家', 'merchant']),
    address: column(headers, ['地址', '商户地址', 'address']),
    includeInBudget: column(headers, ['计入预算', 'includeinbudget']),
    spendingNature: column(headers, ['预算分类', 'spendingnature']),
    spendingNatureColor: column(headers, ['预算分类颜色', 'spendingnaturecolor']),
    originalEntryId: column(headers, ['关联支出ID', '原支出ID', 'originalentryid']),
    reimbursementPending: column(headers, ['待报销', 'reimbursementpending']),
    latitude: column(headers, ['纬度', '纬度(度)', '纬度（度）', 'latitude', 'lat']),
    longitude: column(headers, ['经度', '经度(度)', '经度（度）', 'longitude', 'lng', 'lon']),
    status: column(headers, ['交易状态', '当前状态', '状态', 'status'])
  };
  const explicitNote = column(headers, ['备注', 'note', 'memo']);
  if (explicitNote >= 0) { mapping.note = explicitNote; }
  if (platform === 'alipay') {
    const direction = column(headers, ['收/支', '收支']);
    if (direction >= 0) { mapping.type = direction; }
    const note = column(headers, ['商品说明', '商品名称', '交易说明']);
    if (explicitNote < 0 && note >= 0) { mapping.note = note; }
  } else if (platform === 'miaomiao') {
    const date = column(headers, ['记账日期', '账单日期']);
    const time = column(headers, ['记账时间', '账单时间']);
    if (date >= 0) { mapping.date = date; }
    if (time >= 0) {
      if (mapping.date >= 0) { mapping.time = time; } else { mapping.date = time; }
    }
    if (mapping.date < 0) { mapping.date = mapping.time; mapping.time = -1; }
    if (mapping.currency === -1) { mapping.currency = column(headers, ['货币']); }
    const direction = column(headers, ['收支', '收支方向', '收支类型', '记账类型', '账单类型']);
    if (direction >= 0) { mapping.type = direction; }
    const category = column(headers, ['一级分类', '主分类', '记账分类', '大类']);
    if (category >= 0) { mapping.category = category; }
    const account = column(headers, ['账户名称', '资金账户', '支付账户', '转出账户']);
    if (account >= 0) { mapping.account = account; }
  } else if (platform === 'wechat') {
    const direction = column(headers, ['收/支', '收支']);
    if (direction >= 0) { mapping.type = direction; }
  }
  return mapping;
}

// Header names emitted by the six localized versions of the generic template.
const GENERIC_TEMPLATE_HEADERS: string[][] = [
  ['日期', '收支类型', '金额', '分类', '账户', '备注'],
  ['日期', '收支類型', '金額', '分類', '帳戶', '備註'],
  ['Date', 'Type', 'Amount', 'Category', 'Account', 'Note'],
  ['日付', '収支区分', '金額', 'カテゴリ', '口座', 'メモ'],
  ['날짜', '수입·지출 유형', '금액', '분류', '계좌', '메모']
];

export function genericTemplateMapping(headers: string[]): CsvColumnMapping | undefined {
  const names = headers.map(normalizeHeader);
  const template = GENERIC_TEMPLATE_HEADERS.find((candidate: string[]) => candidate.length === names.length &&
    candidate.every((label: string) => names.includes(normalizeHeader(label))));
  if (template === undefined) { return undefined; }
  const mapping = detectCsvMapping([]);
  const columns = template.map((label: string) => names.indexOf(normalizeHeader(label)));
  mapping.date = columns[0]; mapping.type = columns[1]; mapping.amount = columns[2];
  mapping.category = columns[3]; mapping.account = columns[4]; mapping.note = columns[5];
  return mapping;
}

export function isMiaomiaoSignedMapping(mapping: CsvColumnMapping): boolean {
  return mapping.date >= 0 && mapping.amount >= 0 && mapping.category >= 0 && mapping.account >= 0;
}

/** A platform adapter may only run on a header carrying that export's own columns. */
export function matchesPlatformHeaders(headers: string[], platform: string,
  mapping: CsvColumnMapping = detectCsvMapping(headers, platform)): boolean {
  if (mapping.date < 0 || mapping.amount < 0) { return false; }
  if (platform === 'miaomiao') {
    if (!isMiaomiaoSignedMapping(mapping)) { return false; }
    const signedExport = column(headers, ['账本', '账本名称']) >= 0 && column(headers, ['货币', '币种']) >= 0;
    const typedExport = mapping.type >= 0 &&
      column(headers, ['记账日期', '记账时间', '账单日期', '账单时间']) >= 0 &&
      column(headers, ['一级分类', '主分类', '记账分类', '大类', '资金账户', '账户名称']) >= 0;
    return signedExport || typedExport;
  }
  if (column(headers, ['收/支', '收支']) < 0) { return false; }
  if (platform === 'alipay') {
    return column(headers, ['交易订单号', '收/付款方式']) >= 0 &&
      column(headers, ['交易分类', '商品说明', '商品名称', '交易说明']) >= 0;
  }
  if (platform === 'wechat') {
    return column(headers, ['交易类型']) >= 0 && column(headers, ['交易单号', '当前状态', '支付方式']) >= 0;
  }
  return false;
}

export function detectHeaderRowIndex(rows: string[][], platform: string = ''): number {
  const platformImport = platform.length > 0 && platform !== 'generic';
  for (let index = 0; index < rows.length && index < 50; index++) {
    const headers = rows[index];
    const mapping = (platform === 'generic' ? genericTemplateMapping(headers) : undefined) ||
      detectCsvMapping(headers, platform);
    if (platformImport ? matchesPlatformHeaders(headers, platform, mapping) :
      mapping.date >= 0 && mapping.amount >= 0 && (mapping.type >= 0 || mapping.purpose >= 0)) {
      return index;
    }
  }
  return platformImport ? -1 : rows.findIndex((row: string[]) => row.some((value: string) => value.trim().length > 0));
}

/** Auto-detect the source platform for externally opened files: known platform headers win over the generic template. */
export function detectImportPlatform(headers: string[]): string {
  for (const platform of ['alipay', 'wechat', 'miaomiao']) {
    if (matchesPlatformHeaders(headers, platform)) { return platform; }
  }
  return 'generic';
}

export interface ExternalImportDetection {
  platform: string;
  headerIndex: number;
}

/** Scans the leading rows of an externally opened file and picks the matching platform plus header row. */
export function detectExternalImport(rows: string[][]): ExternalImportDetection {
  for (const platform of ['alipay', 'wechat', 'miaomiao']) {
    const index = detectHeaderRowIndex(rows, platform);
    if (index >= 0) {
      const result: ExternalImportDetection = { platform: platform, headerIndex: index };
      return result;
    }
  }
  for (let index = 0; index < rows.length && index < 50; index++) {
    const mapping = genericTemplateMapping(rows[index]) || detectCsvMapping(rows[index]);
    if (mapping.date >= 0 && mapping.amount >= 0 && (mapping.type >= 0 || mapping.purpose >= 0)) {
      const result: ExternalImportDetection = { platform: 'generic', headerIndex: index };
      return result;
    }
  }
  const genericIndex = rows.findIndex((row: string[]) => row.some((value: string) => value.trim().length > 0));
  const fallback: ExternalImportDetection = { platform: 'generic', headerIndex: genericIndex };
  return fallback;
}

export function tableFromRows(rows: string[][], delimiter: string = ',', headerIndexOverride: number = -1): CsvTable {
  const headerIndex = headerIndexOverride >= 0 && headerIndexOverride < rows.length ?
    headerIndexOverride : detectHeaderRowIndex(rows);
  if (headerIndex < 0) { throw new Error('CSV_EMPTY'); }
  const body: string[][] = [];
  const rowNumbers: number[] = [];
  for (let index = headerIndex + 1; index < rows.length; index++) {
    if (rows[index].some((value: string) => value.trim().length > 0)) {
      body.push(rows[index]);
      rowNumbers.push(index + 1);
    }
  }
  return { headers: rows[headerIndex].map((value: string) => value.trim()), rows: body,
    rowNumbers: rowNumbers, delimiter: delimiter };
}

export function detectCsvDelimiter(text: string): string {
  const lines = text.split(/\r?\n/).filter((value: string) => value.trim().length > 0).slice(0, 20);
  const counts: string[] = [',', '\t', ';'];
  let selected = ',';
  let maximum = -1;
  for (const candidate of counts) {
    for (const line of lines) {
      const length = line.split(candidate).length;
      if (length > maximum) { maximum = length; selected = candidate; }
    }
  }
  return selected;
}

export function parseCsvRows(text: string, delimiter: string = ''): string[][] {
  const source = text.startsWith('\uFEFF') ? text.substring(1) : text;
  const selectedDelimiter = delimiter.length > 0 ? delimiter : detectCsvDelimiter(source);
  const rows: string[][] = [];
  let row: string[] = [];
  let cell = '';
  let quoted = false;
  for (let index = 0; index < source.length; index++) {
    const char = source[index];
    if (char === '"') {
      if (quoted && source[index + 1] === '"') { cell += '"'; index++; }
      else { quoted = !quoted; }
    } else if (char === selectedDelimiter && !quoted) {
      row.push(cell); cell = '';
    } else if ((char === '\n' || char === '\r') && !quoted) {
      if (char === '\r' && source[index + 1] === '\n') { index++; }
      row.push(cell); cell = ''; rows.push(row); row = [];
    } else { cell += char; }
  }
  if (quoted) { throw new Error('CSV_UNCLOSED_QUOTE'); }
  if (cell.length > 0 || row.length > 0) { row.push(cell); rows.push(row); }
  while (rows.length > 0 && rows[rows.length - 1].every((value: string) => value.trim().length === 0)) { rows.pop(); }
  return rows;
}

export function parseCsv(text: string, delimiter: string = ''): CsvTable {
  const source = text.startsWith('\uFEFF') ? text.substring(1) : text;
  const selectedDelimiter = delimiter.length > 0 ? delimiter : detectCsvDelimiter(source);
  return tableFromRows(parseCsvRows(source, selectedDelimiter), selectedDelimiter);
}

function parseDateTime(value: string): ParsedDateTime {
  if (/^[0-9]+(?:\.[0-9]+)?$/.test(value.trim())) {
    const serial = Number(value.trim());
    if (serial > 20000 && serial < 80000) {
      const whole = Math.floor(serial);
      const fraction = serial - whole;
      const utc = new Date(Date.UTC(1899, 11, 30) + whole * 86400000);
      const localDate = `${utc.getUTCFullYear()}-${String(utc.getUTCMonth() + 1).padStart(2, '0')}-` +
        String(utc.getUTCDate()).padStart(2, '0');
      const totalSeconds = Math.round(fraction * 86400);
      const hour = Math.floor(totalSeconds / 3600);
      const minute = Math.floor((totalSeconds % 3600) / 60);
      const second = totalSeconds % 60;
      const date = new Date(utc.getUTCFullYear(), utc.getUTCMonth(), utc.getUTCDate(), hour, minute, second, 0);
      return { localDate: localDate,
        time: `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`,
        timeKnown: fraction > 0,
        occurredAtMs: date.getTime(), offsetMinutes: -date.getTimezoneOffset() };
    }
  }
  let normalized = value.trim().replace(/[年/.]/g, '-').replace(/月/g, '-').replace(/日/g, '');
  const afternoon = /下午|晚上/.test(normalized);
  normalized = normalized.replace(/上午|下午|凌晨|晚上/g, ' ').replace(/\s+/g, ' ').trim();
  let year = 0;
  let month = 0;
  let day = 0;
  let timeKnown = false;
  let hour = 12;
  let minute = 0;
  let second = 0;
  let match = normalized.match(/^([0-9]{4})-([0-9]{1,2})-([0-9]{1,2})(?:[T\s]+([0-9]{1,2}):([0-9]{2})(?::([0-9]{2}))?)?/);
  if (match !== null) {
    year = Number(match[1]); month = Number(match[2]); day = Number(match[3]);
    timeKnown = match[4] !== undefined;
    hour = timeKnown ? Number(match[4]) : 12;
    minute = timeKnown ? Number(match[5]) : 0;
    second = timeKnown ? Number(match[6] || '0') : 0;
  } else {
    match = normalized.match(/^([0-9]{4})([0-9]{2})([0-9]{2})(?:[T\s]+([0-9]{1,2}):([0-9]{2})(?::([0-9]{2}))?)?/);
    if (match !== null) {
      year = Number(match[1]); month = Number(match[2]); day = Number(match[3]);
      timeKnown = match[4] !== undefined;
      hour = timeKnown ? Number(match[4]) : 12;
      minute = timeKnown ? Number(match[5]) : 0;
      second = timeKnown ? Number(match[6] || '0') : 0;
    } else {
      match = normalized.match(/^([0-9]{1,2})-([0-9]{1,2})-([0-9]{4})(?:[T\s]+([0-9]{1,2}):([0-9]{2})(?::([0-9]{2}))?)?/);
      if (match === null) { return { localDate: '', time: '', timeKnown: false, occurredAtMs: 0, offsetMinutes: 0 }; }
      const first = Number(match[1]);
      const secondPart = Number(match[2]);
      year = Number(match[3]);
      month = first > 12 ? secondPart : first;
      day = first > 12 ? first : secondPart;
      timeKnown = match[4] !== undefined;
      hour = timeKnown ? Number(match[4]) : 12;
      minute = timeKnown ? Number(match[5]) : 0;
      second = timeKnown ? Number(match[6] || '0') : 0;
    }
  }
  if (afternoon && timeKnown && hour < 12) { hour += 12; }
  const date = new Date(year, month - 1, day, hour, minute, second, 0);
  if (date.getFullYear() !== year || date.getMonth() !== month - 1 || date.getDate() !== day ||
    hour > 23 || minute > 59 || second > 59) {
    return { localDate: '', time: '', timeKnown: false, occurredAtMs: 0, offsetMinutes: 0 };
  }
  const localDate = `${year}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
  return { localDate: localDate,
    time: timeKnown ? `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}` : '',
    timeKnown: timeKnown, occurredAtMs: date.getTime(), offsetMinutes: -date.getTimezoneOffset() };
}

function type(value: string): string {
  const normalized = value.trim().toLowerCase();
  if (/退款|refund/.test(normalized)) { return 'refund'; }
  if (/报销|reimbursement/.test(normalized)) { return 'reimbursement'; }
  if (normalized.includes('支出') || normalized.includes('expense') ||
    normalized.includes('付款') || normalized.includes('支付') || normalized === '지출') { return 'expense'; }
  if (normalized.includes('收入') || normalized.includes('income') ||
    normalized.includes('收款') || normalized === '収入' || normalized === '수입') { return 'income'; }
  return '';
}

const EXTERNAL_RECEIPT_LABELS: string[] = ['单边收款', '單邊收款', '外部收款'];

export function transferPurposeFromText(value: string): string {
  const normalized = value.trim().toLowerCase();
  if (['transfer', 'credit_repayment', 'loan_repayment', 'topup', 'withdrawal', 'borrow', 'lend', 'external_receipt'].includes(normalized)) { return normalized; }
  if (normalized === '借入') { return 'borrow'; }
  if (normalized === '借出') { return 'lend'; }
  if (EXTERNAL_RECEIPT_LABELS.includes(normalized)) { return 'external_receipt'; }
  if (normalized.includes('信用卡')) { return 'credit_repayment'; }
  if (normalized.includes('借款') || normalized.includes('贷款')) { return 'loan_repayment'; }
  if (normalized.includes('还款')) { return 'credit_repayment'; }
  if (normalized.includes('充值')) { return 'topup'; }
  if (normalized.includes('提现')) { return 'withdrawal'; }
  return 'transfer';
}

function isTransferText(value: string): boolean {
  const normalized = value.trim().toLowerCase();
  return /转账|还款|還款|偿还借款|償還借款|充值|提现/.test(normalized) || EXTERNAL_RECEIPT_LABELS.includes(normalized) ||
    ['借入', '借出', 'transfer', 'credit_repayment', 'loan_repayment', 'topup', 'withdrawal', 'borrow', 'lend', 'external_receipt'].includes(normalized);
}

function amount(value: string, currency: CurrencyUnit, allowDoubleMinus: boolean, allowZero: boolean = false): ParsedAmount {
  const cleaned = value.replace(/[,\s￥¥]/g, '');
  // Some Miaomiao exports prefix an already signed amount with another minus.
  const normalized = (allowDoubleMinus ? cleaned.replace(/^[-−]{2}(?=\d)/, '-') : cleaned).replace(/^−/, '-');
  const negative = normalized.startsWith('-');
  const unsigned = normalized.replace(/^[+-]/, '');
  if (unsigned.length === 0) { throw new Error('INVALID_AMOUNT'); }
  const money = Money.parse(currency.scale === 0 ? unsigned.replace(/\.0+$/, '') : unsigned, currency);
  if (money.minor < BigInt(0) || (!allowZero && money.minor === BigInt(0))) { throw new Error('INVALID_AMOUNT'); }
  const decimal = money.toDecimalString();
  return { decimal: decimal, negative: negative };
}

function optionalAmount(value: string): string {
  if (value.trim().length === 0) { return '0.00'; }
  const normalized = value.replace(/[,\s￥¥]/g, '').replace(/^−/, '-');
  if (normalized.startsWith('-')) { throw new Error('INVALID_AMOUNT'); }
  const decimal = Money.parse(normalized.replace(/^[+-]/, ''), new CurrencyUnit('CNY', 'CNY', 2)).toDecimalString();
  return decimal;
}

function feeBudget(value: string, fallback: boolean): boolean {
  const normalized = value.trim().toLowerCase();
  if (['否', 'false', '0', 'no', '不计入'].includes(normalized)) { return false; }
  if (['是', 'true', '1', 'yes', '计入'].includes(normalized)) { return true; }
  return fallback;
}

export function importStatusIssue(status: string, rawType: string): string {
  const normalized = status.trim();
  if (normalized.length === 0) { return ''; }
  if (/退款|已退|撤销|取消|关闭|失败/.test(normalized)) { return `交易状态跳过：${normalized}`; }
  if (rawType.trim() === '/' || rawType.trim() === '不计收支') { return '不计收支，已跳过'; }
  if (/零钱通/.test(normalized) && !/成功|已到账/.test(normalized)) { return `交易状态跳过：${normalized}`; }
  if (/成功|已到账|已收款|已支付|已转账|已存入|对方已收钱/.test(normalized)) { return ''; }
  return `交易状态需确认：${normalized}`;
}

/**
 * 外部记账软件常用分类名 → 本应用预设分类名；只在整名/路径精确匹配不到时兜底。
 * 目标是预设种子名（简体中文）；用户改名后若原名或自定义名已精确命中，不走到这里。
 */
const EXPENSE_CATEGORY_ALIASES: Record<string, string> = {
  '吃饭': '餐饮', '伙食': '餐饮', '用餐': '餐饮', '就餐': '餐饮', '外卖': '餐饮', '饭店': '餐饮',
  '餐饮美食': '餐饮', '鲜果': '水果', '买水果': '水果', '调味品': '调料', '调味料': '调料',
  '酒类': '酒水', '酒精饮品': '酒水', '啤酒': '酒水',
  '早点': '早餐', '早饭': '早餐', '午饭': '午餐', '中餐': '午餐', '午饭便当': '午餐', '晚饭': '晚餐',
  '宵夜': '夜宵', '咖啡': '咖啡奶茶', '奶茶': '咖啡奶茶', '咖啡茶饮': '咖啡奶茶', '酒水饮料': '饮料',
  '饮品': '饮料', '零食': '零食甜点', '甜点': '零食甜点', '甜品': '零食甜点', '糕点': '零食甜点',
  '买菜': '买菜食材', '蔬菜': '买菜食材', '食材': '买菜食材', '菜市场': '买菜食材', '生鲜': '买菜食材', '柴米油盐': '买菜食材',
  '公交地铁': '交通', '公共交通': '交通', '车费': '交通', '交通出行': '交通', '公共汽车': '公交',
  '公交车': '公交', '出租车': '打车', '网约车': '打车', '打的': '打车', '滴滴': '打车', '高铁': '火车高铁',
  '火车票': '火车高铁', '机票': '飞机', '航班': '飞机', '大巴': '长途客车', '汽车票': '长途客车',
  '共享单车': '单车', '骑行': '单车', '船票': '轮船',
  '地铁票': '地铁', '地铁费': '地铁', '租车费': '租车', '汽车租赁': '租车',
  '帽饰': '帽子', '棒球帽': '帽子', '衬衫': '上衣', '外套': '上衣', '裙子': '裙装', '连衣裙': '裙装',
  '贴身内衣': '内衣', '内裤': '内衣', '长裤': '裤子', '牛仔裤': '裤子', '鞋子': '鞋袜', '袜子': '鞋袜',
  '箱包': '箱包配饰', '手提包': '箱包配饰', '首饰': '珠宝首饰', '珠宝': '珠宝首饰',
  '服装': '服饰', '衣服': '服饰', '衣物': '服饰', '穿戴': '服饰', '化妆品': '彩妆', '护肤美妆': '美容美发',
  '护肤品': '护肤', '保养品': '护肤', '香水化妆品': '彩妆', '化妆品香水': '彩妆',
  '洗护': '个人洗护', '洗护用品': '个人洗护', '洗浴': '洗浴足浴', '足浴': '洗浴足浴', '按摩': '洗浴足浴',
  '理发': '美容美发', '美发': '美容美发', '美容': '美容美发',
  '个人护理': '个护', '美妆个护': '个护', '淡香水': '香水', '古龙水': '香水',
  '用车支出': '汽车', '养车费用': '汽车', '洗车费': '洗车', '车辆清洗': '洗车',
  '汽车保养': '保养', '车辆保养': '保养', '修车': '维修', '汽车维修': '维修',
  '车辆年检': '车检', '验车费': '车检', '交通事故赔偿': '事故赔偿', '车祸赔偿': '事故赔偿',
  '购车支出': '购车款', '买车款': '购车款',
  '加油': '加油费', '油费': '加油费', '充电': '充电费', '高速': '高速费', '过路费': '高速费',
  '停车': '停车费', '违章': '交通罚款', '罚款': '交通罚款', '违章罚款': '交通罚款',
  '玩乐': '娱乐', '休闲娱乐': '娱乐', '电影': '电影电视', '追剧': '视听会员', '影视会员': '视听会员',
  'ktv': '唱歌', '卡拉ok': '唱歌', '买彩票': '彩票', '彩票投注': '彩票',
  '游戏': '游戏电玩', '电玩': '游戏电玩', '桌游': '棋牌桌游', '棋牌': '棋牌桌游',
  '聚会': '聚会玩乐', '演出': '歌舞演出', '旅游': '旅行', '出游': '旅行', '度假': '旅行', '健身': '运动健身',
  '运动': '运动健身', '爱好': '兴趣用品', '数码': '数码电子', '电子': '数码电子', '电子产品': '数码电子',
  '家电': '家用电器', '电器': '家用电器', '家具': '家居厨具', '厨具': '家居厨具', '日用': '日用清洁',
  '日常生活': '生活', '居家生活': '生活',
  '日用品': '日用清洁', '清洁': '日用清洁', '母婴': '母婴用品', '宝宝': '母婴用品',
  '婴儿': '母婴用品', '宠物': '宠物用品', '烟': '烟草', '香烟': '烟草', '话费': '话费网费', '网费': '话费网费',
  '手机费': '话费网费', '宽带': '话费网费', '快递': '快递邮费', '邮费': '快递邮费', '邮寄': '快递邮费',
  '租房': '房租', '水电': '水电燃气', '水电煤': '水电燃气', '水费': '水电燃气', '电费': '水电燃气',
  '燃气费': '水电燃气', '物业费': '物业维修', '物业管理': '物业维修', '家政': '家政保洁', '保洁': '家政保洁',
  '酒店': '酒店住宿', '住宿': '酒店住宿', '宾馆': '酒店住宿', '订阅': '软件订阅', '软件': '软件订阅',
  '会员订阅': '软件订阅', 'app': '软件订阅', '装修': '装修建材', '五金': '五金工具', '鲜花': '鲜花绿植',
  '绿植': '鲜花绿植', '花卉': '鲜花绿植', '租赁': '租赁费', '文具': '办公文具',
  '书籍': '学费教材', '教材': '学费教材', '学费': '学费教材', '书': '学费教材', '培训': '考试培训',
  '教育学习': '学习', '学习支出': '学习',
  '考试': '考试培训', '补习': '家教补习', '家教': '家教补习', '留学': '出国留学',
  '医疗': '医疗健康', '看病': '门诊', '就医': '门诊', '药': '药品', '买药': '药品', '医药品': '药品',
  '挂号费': '挂号', '门诊挂号': '挂号', '住院费': '住院', '住院治疗': '住院',
  '健康体检': '体检', '体检费': '体检',
  '保健品': '保健用品', '保健': '保健用品', '牙齿': '口腔牙科', '牙科': '口腔牙科', '口腔': '口腔牙科',
  '人情往来': '人情', '送礼': '礼物', '礼品': '礼物', '随礼': '礼金', '份子钱': '礼金', '婚宴': '请客',
  '发红包': '红包', '送红包': '红包', '社会公益': '公益', '公益慈善': '公益',
  '请客吃饭': '请客', '孝敬': '孝敬长辈', '孝顺': '孝敬长辈', '长辈': '孝敬长辈', '捐赠': '公益捐赠',
  '捐款': '公益捐赠', '慈善': '公益捐赠', '志愿': '志愿服务', '车险保险': '车险', '医疗险': '医疗保险',
  '意外险': '意外保险', '人寿保险': '寿险', '保费': '保险', '保险费': '保险',
  '其它': '其他', '其他支出': '其他', '其它支出': '其他'
};

const INCOME_CATEGORY_ALIASES: Record<string, string> = {
  '薪资': '工资', '薪水': '工资', '工资收入': '工资', '月薪': '工资', '工资奖金': '工资',
  '绩效奖金': '奖金', '季度奖金': '奖金', '年终奖金': '年终奖', '年末奖金': '年终奖',
  '生活费收入': '生活费', '父母给的生活费': '生活费', '新年压岁钱': '压岁钱', '压岁红包': '压岁钱',
  '红包': '收红包', '礼金': '收礼金', '兼职': '兼职外快', '理财': '理财收益', '理财收入': '理财收益',
  '投资收益': '理财收益', '投资': '理财收益', '炒股': '理财收益', '基金': '理财收益', '利息收入': '利息',
  '存款利息': '利息', '股息': '分红', '股票分红': '分红', '副业': '兼职外快', '外快': '兼职外快',
  '营业': '经营所得', '经营': '经营所得', '生意': '经营所得', '补贴': '福利补贴', '福利': '福利补贴',
  '退休金': '养老金', '房租收入': '租金', '租金收入': '租金', '房租': '租金',
  '中奖收入': '中奖', '彩票中奖': '中奖', '理赔': '保险理赔', '保险赔付': '保险理赔',
  '个税退税': '退税', '二手': '闲置转卖', '转卖': '闲置转卖', '闲置': '闲置转卖', '变卖': '闲置转卖',
  '其他': '其他收入', '其它': '其他收入', '其它收入': '其他收入', '杂项收入': '其他收入'
};

function presetNamesById(): Map<string, string> {
  const names = new Map<string, string>();
  for (const kind of ['expense', 'income']) {
    const groups = kind === 'expense' ? EXPENSE_CATEGORY_PRESET : INCOME_CATEGORY_PRESET;
    for (const group of groups) {
      const groupId = kind + '-' + group.key;
      names.set(groupId, group.name);
      for (const child of group.children || []) {
        names.set(groupId + '-' + child.key, child.name);
      }
    }
  }
  return names;
}

const PRESET_NAMES_BY_ID = presetNamesById();
const PRESET_NAMES = new Set<string>(PRESET_NAMES_BY_ID.values());

interface ImportCategoryIndex {
  names: Map<string, string>;
  presets: Map<string, string>;
  customNames: Map<string, string>;
  byId: Map<string, ExpenseCategory>;
}

function aliasCategoryId(raw: string, index: ImportCategoryIndex, aliases: Record<string, string>): string {
  const target = aliases[normalizeHeader(raw)];
  if (typeof target !== 'string') { return ''; }
  return index.presets.get(target) || index.names.get(normalizeHeader(target)) || '';
}

function categoryIndex(categories: ExpenseCategory[]): ImportCategoryIndex {
  const result: Map<string, string> = new Map();
  const presets: Map<string, string> = new Map();
  const customNames = new Map<string, string>();
  const byId: Map<string, ExpenseCategory> = new Map();
  categories.forEach((category: ExpenseCategory) => { byId.set(category.id, category); });
  const path = (category: ExpenseCategory): string => {
    const values: string[] = [category.name];
    let parentId = category.parentId;
    const visited: Set<string> = new Set();
    while (parentId.length > 0 && !visited.has(parentId)) {
      visited.add(parentId);
      const parent = byId.get(parentId);
      if (parent === undefined) { break; }
      values.unshift(parent.name); parentId = parent.parentId;
    }
    return values.join(' / ');
  };
  for (const category of categories) {
    const full = path(category);
    result.set(normalizeHeader(full), category.id);
    result.set(normalizeHeader(category.name), result.get(normalizeHeader(category.name)) || category.id);
    const seedName = PRESET_NAMES_BY_ID.get(category.id.substring(category.id.lastIndexOf(':') + 1));
    if (seedName !== undefined && (category.name === seedName || category.name === SeedNames.category(seedName))) {
      presets.set(seedName, category.id);
    } else {
      const key = normalizeHeader(category.name);
      const previous = customNames.get(key);
      if (!category.parentId || previous === undefined) { customNames.set(key, category.id); }
      else if (previous === '' || byId.get(previous)?.parentId) { customNames.set(key, ''); }
    }
  }
  return { names: result, presets: presets, customNames: customNames, byId: byId };
}

function miaomiaoCurrency(value: string): string {
  if (!value || value === '人民币' || value === 'RMB') { return 'CNY'; }
  const alias = value === '美元' || value === '美金' ? 'USD' :
    value === '港元' ? 'HKD' : value === '日币' ? 'JPY' : value;
  return CURRENCIES.find((entry: CurrencyDefinition) => entry.code === alias || entry.name === alias)?.code || '';
}

function miaomiaoCategoryId(categories: ExpenseCategory[], categoryId: string, name: string, note: string): string {
  const remark = normalizeHeader(note);
  const categoryName = normalizeHeader(name);
  const matchingChildren = categories.filter((item: ExpenseCategory) => item.parentId.length > 0 &&
    normalizeHeader(item.name) === remark && (!categoryId || item.parentId === categoryId || item.id === categoryId));
  if (matchingChildren.length === 1) { return matchingChildren[0].id; }
  const namedChildren = categories.filter((item: ExpenseCategory) => item.parentId.length > 0 &&
    normalizeHeader(item.name) === categoryName);
  if (namedChildren.length === 1 && !/[/>]/.test(name)) { return namedChildren[0].id; }
  if (categoryId) { return categoryId; }
  if (categoryName === '其它' || categoryName === '其他') {
    return categories.find((item: ExpenseCategory) => ['其他', '其它', '其他收入'].includes(item.name))?.id || '';
  }
  return '';
}

function miaomiaoAccountId(accounts: LedgerAccount[], currencyId: string, name: string, liability: boolean = false): string {
  const needle = normalizeHeader(name);
  if (!needle) { return ''; }
  const sameCurrency = accounts.filter((item: LedgerAccount) => item.currencyId === currencyId);
  const exact = sameCurrency.find((item: LedgerAccount) => normalizeHeader(item.name) === needle);
  if (exact !== undefined) { return exact.id; }
  const source = matchImportedAccount(name);
  const specificProducts = ['零钱通', '余额宝', '余利宝', '信用卡', '借记卡', '车贷', '房贷'];
  const partial = sameCurrency.filter((item: LedgerAccount) => {
    const candidate = normalizeHeader(item.name);
    return candidate.length >= 2 && needle.length >= 2 &&
      (candidate.includes(needle) || needle.includes(candidate)) &&
      (!liability || item.kind === 'liability') && (item.kind !== 'liability' || source.kind === 'liability') &&
      specificProducts.every((product: string) => !needle.includes(product) || candidate.includes(product)) &&
      (!source.cardTail || matchImportedAccount(item.name).cardTail === source.cardTail);
  });
  if (partial.length > 0) { return partial.length === 1 ? partial[0].id : ''; }
  if (!source.issuerKey || source.issuerKey === 'other_bank') { return ''; }
  const bankMatches = sameCurrency.filter((item: LedgerAccount) => {
    const candidate = matchImportedAccount(item.name);
    return candidate.issuerKey === source.issuerKey && candidate.accountType === source.accountType &&
      (!source.cardTail || candidate.cardTail === source.cardTail);
  });
  return bankMatches.length === 1 ? bankMatches[0].id : '';
}

function miaomiaoAccountName(name: string): string {
  const trimmed = name.trim();
  return ['无', '不使用账户', '不计入账户'].includes(trimmed) ? '' : trimmed;
}

export function balanceSnapshotImportId(fileSha256: string, sheetName: string, rowNumber: number): string {
  return 'miaomiao-balance:' + JSON.stringify([fileSha256, sheetName, rowNumber]);
}

export function previewCsv(table: CsvTable, mapping: CsvColumnMapping, snapshot: LedgerSnapshot,
  options: CsvImportOptions = { createMissingCategories: false, createMissingAccounts: false,
    feeInBudget: false, existingIds: [] }): CsvPreviewRow[] {
  const miaomiao = options.platform === 'miaomiao';
  const expenseCategoryIds = categoryIndex(snapshot.categories);
  const incomeCategoryIds = categoryIndex(snapshot.incomeCategories);
  const productColumn = column(table.headers, ['商品', '商品名称', '商品说明', '物品', 'product', 'item']);
  const communicationDefault = miaomiao || table.rows.some((cells: string[]) =>
    normalizeHeader(cells[mapping.category] || '') === '数码');
  const accountIds: Map<string, string> = new Map();
  snapshot.accounts.forEach((account) => { accountIds.set(account.currencyId + ':' + normalizeHeader(account.name), account.id); });
  const result: CsvPreviewRow[] = [];
  const receiptAccountChoices = new Map<number, ImportReceiptAccountChoice>();
  options.receiptAccountChoices?.forEach((choice: ImportReceiptAccountChoice) => { receiptAccountChoices.set(choice.rowNumber, choice); });
  const seenIds: Set<string> = new Set();
  const existingIds: Set<string> = new Set(options.existingIds);
  table.rows.forEach((raw: string[], index: number) => {
    const issues: string[] = [];
    const rowNumber = table.rowNumbers?.[index] || index + 2;
    const choice = receiptAccountChoices.get(rowNumber);
    const rawDate = mapping.date >= 0 ? raw[mapping.date] || '' : '';
    const rawType = mapping.type >= 0 ? raw[mapping.type] || '' : '';
    const rawAmount = mapping.amount >= 0 ? raw[mapping.amount] || '' : '';
    const rawTransferAmount = mapping.transferAmount >= 0 ? raw[mapping.transferAmount] || '' : '';
    const rawCategory = mapping.category >= 0 ? raw[mapping.category] || '' : '';
    const sourceName = normalizeHeader(rawCategory);
    const loanCategory = ['借入', '借出', '还款'].includes(sourceName);
    const sourceAccount = mapping.account >= 0 ? raw[mapping.account] || '' : '';
    const accountParts = miaomiao ? sourceAccount.split(/[>＞]/) : [sourceAccount];
    const sourceAccountName = accountParts[0].trim() === '不计入账户' || miaomiao ?
      miaomiaoAccountName(accountParts[0]) : sourceAccount;
    const embeddedToAccount = accountParts.length > 1 ? miaomiaoAccountName(accountParts[1]) : '';
    const categoryPurpose = miaomiao ? rawCategory.trim() : '';
    const balanceSnapshot = categoryPurpose === '余额调整为';
    const receipt = categoryPurpose === '收款';
    const editableAccount = receipt || balanceSnapshot;
    const sourceToAccount = mapping.toAccount >= 0 ? raw[mapping.toAccount] || '' : '';
    const rawPurpose = mapping.purpose >= 0 ? raw[mapping.purpose] || '' : '';
    const explicitPurpose = isTransferText(rawPurpose) ? rawPurpose : isTransferText(rawType) ? rawType : '';
    const purposeText = rawPurpose || rawType;
    const declaredPurpose = transferPurposeFromText(purposeText);
    const repayment = sourceName === '还款' && ((miaomiao && accountParts.length === 2) ||
      /信用卡|贷款|借款|车贷|房贷|credit_repayment|loan_repayment/.test(purposeText + sourceToAccount));
    const singleDeposit = sourceName === '借入' && !sourceToAccount && accountParts.length === 1 &&
      !/转出|付款|支出/.test(table.headers[mapping.account] || '');
    const receiptSourceAccounts = accountParts.length > 1 ? accountParts : [accountParts[0], sourceToAccount];
    const receiptSourceColumn = choice?.sourceColumn ??
      (miaomiaoAccountName(receiptSourceAccounts[1]) ? 1 : sourceAccountName ? 0 : -1);
    const rawAccount = singleDeposit ? '' : editableAccount ? miaomiaoAccountName(receiptSourceAccounts[receiptSourceColumn] || '') : sourceAccountName;
    const toTarget = accountParts.length > 1 ? (repayment ?
      embeddedToAccount.replace(/\s+\d+\s*\/\s*\d+$/, '') : embeddedToAccount) : sourceToAccount;
    const douyinMonthlyPay = repayment && toTarget.includes('抖音') &&
      toTarget.includes('放心借') && toTarget.includes('月付');
    const rawToAccount = singleDeposit ? miaomiaoAccountName(sourceAccountName) : editableAccount ? '' : douyinMonthlyPay ? '抖音月付' :
      toTarget.trim() === '不计入账户' ? '' : toTarget;
    if (accountParts.length > 2) { issues.push('转账账户格式无效，应为转出账户>转入账户'); }
    const note = mapping.note >= 0 ? raw[mapping.note] || '' : '';
    const rawFee = mapping.fee >= 0 ? raw[mapping.fee] || '' : '';
    const rawCoupon = mapping.coupon >= 0 ? raw[mapping.coupon] || '' : '';
    const rawFeeBudget = mapping.feeBudget >= 0 ? raw[mapping.feeBudget] || '' : '';
    const sourceId = balanceSnapshot && options.fileSha256 ?
      balanceSnapshotImportId(options.fileSha256, options.sheetName || '', rowNumber) :
      mapping.sourceId >= 0 ? (raw[mapping.sourceId] || '').trim() : '';
    const merchant = mapping.merchant >= 0 ? (raw[mapping.merchant] || '').trim() : '';
    const address = mapping.address >= 0 ? (raw[mapping.address] || '').trim() : '';
    const latitudeColumn = mapping.latitude ?? -1;
    const longitudeColumn = mapping.longitude ?? -1;
    const latitude = latitudeColumn >= 0 ? (raw[latitudeColumn] || '').trim() : '';
    const longitude = longitudeColumn >= 0 ? (raw[longitudeColumn] || '').trim() : '';
    let location: LedgerLocation | undefined = undefined;
    if (latitude.length > 0 || longitude.length > 0) {
      if (latitude.length === 0 || longitude.length === 0) {
        issues.push('纬度和经度必须同时填写，或同时留空');
      } else {
        // Accept decimal/scientific notation from spreadsheets, never hex, units or non-finite values.
        const coordinate = /^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?$/;
        if (!coordinate.test(latitude) || !coordinate.test(longitude)) {
          issues.push('纬度和经度须为十进制度数');
        } else {
          try { location = locationFromDegrees(Number(latitude), Number(longitude)); }
          catch (_) { issues.push('纬度须在 -90～90，经度须在 -180～180 之间'); }
        }
      }
    }
    const budgetText = (mapping.includeInBudget ?? -1) >= 0 ? (raw[mapping.includeInBudget ?? -1] || '').trim().toLowerCase() : '';
    const includeInBudget = options.includeExpensesInBudget === true || ['是', '1', 'true'].includes(budgetText);
    if (budgetText && !['是', '否', '1', '0', 'true', 'false'].includes(budgetText)) { issues.push('计入预算须为是或否'); }
    const natureName = (mapping.spendingNature ?? -1) >= 0 ? (raw[mapping.spendingNature ?? -1] || '').trim() : '';
    const nature = snapshot.spendingNatures.find((item) => normalizeHeader(item.name) === normalizeHeader(natureName));
    const originalEntryId = (mapping.originalEntryId ?? -1) >= 0 ? (raw[mapping.originalEntryId ?? -1] || '').trim() : '';
    const pendingText = (mapping.reimbursementPending ?? -1) >= 0 ? (raw[mapping.reimbursementPending ?? -1] || '').trim().toLowerCase() : '';
    const reimbursementPending = ['是', '1', 'true', '待报销'].includes(pendingText);
    if (pendingText.length > 0 && !['是', '否', '1', '0', 'true', 'false', '待报销'].includes(pendingText)) { issues.push('待报销须为是或否'); }
    const status = mapping.status >= 0 ? (raw[mapping.status] || '').trim() : '';
    let parsedDate = parseDateTime(rawDate);
    const rawTime = mapping.time >= 0 ? raw[mapping.time] || '' : '';
    if (!parsedDate.timeKnown && parsedDate.localDate.length > 0 && /^[0-9]{1,2}:[0-9]{2}(?::[0-9]{2})?$/.test(rawTime.trim())) {
      parsedDate = parseDateTime(parsedDate.localDate + ' ' + rawTime.trim());
    }
    const knownCategoryTransfer = (['借入', '借出', '充值', '提现'].includes(categoryPurpose) ||
      EXTERNAL_RECEIPT_LABELS.includes(categoryPurpose)) &&
      (accountParts.length > 1 || !!rawToAccount);
    const transfer = !editableAccount && (loanCategory || accountParts.length > 1 || knownCategoryTransfer || !!explicitPurpose);
    const effectiveRawAmount = transfer && rawTransferAmount.trim().length > 0 ? rawTransferAmount : rawAmount;
    let kind = balanceSnapshot ? 'balance_snapshot' : receipt ? 'income' : transfer ? 'transfer' : type(rawType);
    if (kind.length === 0) { kind = type(rawPurpose); }
    const recovery = kind === 'refund' || kind === 'reimbursement';
    const sourceKind = type(rawType);
    const expectedLoanPurpose = sourceName === '借入' ? 'borrow' : 'lend';
    if ((loanCategory && (sourceKind === 'refund' || sourceKind === 'reimbursement' ||
      (sourceName === '借入' ? sourceKind === 'expense' : sourceKind === 'income') ||
      (sourceName === '还款' ? !repayment || !['transfer', 'loan_repayment', 'credit_repayment'].includes(declaredPurpose) :
        declaredPurpose !== 'transfer' && declaredPurpose !== expectedLoanPurpose))) ||
      (sourceName === '收款' && !receipt && !transfer && !recovery &&
        (sourceKind !== 'income' || rawType.trim() === '收款' || !(rawAccount || rawToAccount))) ||
      (sourceName === '报销款' && !recovery && !transfer)) {
      issues.push('IMPORT_FLOW_REVIEW');
    }
    if (kind === 'expense' && natureName.length > 0 && nature === undefined) { issues.push('预算分类未匹配，请先在设置中创建同名预算分类'); }
    const natureColor = (mapping.spendingNatureColor ?? -1) >= 0 ? (raw[mapping.spendingNatureColor ?? -1] || '').trim() : '';
    if (kind === 'expense' && natureColor.length > 0) {
      if (!isSpendingNatureColor(natureColor)) { issues.push('预算分类颜色须为预设颜色名或 #RRGGBB'); }
      else if (natureName.length === 0) { issues.push('填写预算分类颜色时须同时填写预算分类'); }
      else if (nature !== undefined && (isCustomNatureColor(natureColor) ? natureColor.toUpperCase() : natureColor) !== nature.colorKey) {
        issues.push('预算分类颜色与现有分类不一致，请先在预算分类管理中设置相同颜色');
      }
    }
    if (recovery && originalEntryId.length === 0) { issues.push('报销或退款必须填写关联支出ID'); }
    if (!recovery && originalEntryId.length > 0) { issues.push('关联支出ID仅用于报销或退款'); }
    if (reimbursementPending && kind !== 'expense') { issues.push('只有支出可以标记待报销'); }
    let fx: FxEntrySnapshot | undefined = undefined;
    const fxText = (mapping.fx ?? -1) >= 0 ? (raw[mapping.fx ?? -1] || '').trim() : '';
    const codeText = (mapping.currency ?? -1) >= 0 ? (raw[mapping.currency ?? -1] || '').trim().toUpperCase() : '';
    const sourceCurrency = miaomiao ? miaomiaoCurrency(codeText) : 'CNY';
    if (miaomiao && !sourceCurrency) { issues.push('货币不受支持：' + codeText); }
    if (fxText) {
      try { fx = parseFxEntry(fxText); if (codeText && (miaomiao ? sourceCurrency : codeText) !== fx.currencyId) { issues.push('币种与多币种快照不一致'); } }
      catch (_) { issues.push('多币种快照无效，请保留完整导出字段'); }
    } else if (!miaomiao && codeText && codeText !== 'CNY' && codeText !== '人民币') { issues.push('外币导入需要多币种快照，不能按人民币导入'); }
    let paid = '';
    let negative = false;
    let transferFee = '0.00';
    let transferCoupon = '0.00';
    const transferPurpose = repayment ?
      (/车贷|房贷|贷款|借款|放心借|loan_repayment/.test(purposeText + rawToAccount) ||
        (!rawToAccount && !/信用卡|credit_repayment/.test(purposeText)) ? 'loan_repayment' : 'credit_repayment') :
      loanCategory ? transferPurposeFromText(sourceName) : transferPurposeFromText(purposeText || (knownCategoryTransfer ? categoryPurpose : ''));
    const rowCurrency = currencyUnit(fx?.currencyId || sourceCurrency || 'CNY');
    try {
      const parsed = amount(effectiveRawAmount, miaomiao ? rowCurrency : currencyUnit('CNY'), miaomiao, balanceSnapshot);
      if (fx !== undefined && Money.parse(currencyUnit(fx.currencyId).scale === 0 ? parsed.decimal.replace(/\.00$/, '') : parsed.decimal, currencyUnit(fx.currencyId)).minor.toString() !== fx.paidMinor) { issues.push('金额与多币种快照不一致'); }
      paid = fx === undefined ? parsed.decimal : Money.fromMinorText(fx.paidMinor, currencyUnit(fx.currencyId)).toDecimalString();
      negative = parsed.negative;
      if (balanceSnapshot) {
        const reportedBalance = Money.parse((negative ? '-' : '') + paid, rowCurrency);
        reportedBalance.toSafeMinorNumber();
        paid = reportedBalance.toDecimalString();
      }
      if (recovery && negative) { issues.push('报销或退款金额须为正数'); }
      if (kind.length === 0) { kind = negative ? 'expense' : 'income'; }
      if (kind === 'transfer') {
        transferFee = optionalAmount(rawFee);
        transferCoupon = optionalAmount(rawCoupon);
        if (rowCurrency.scale === 0) {
          transferFee = transferFee.replace(/\.00$/, ''); transferCoupon = transferCoupon.replace(/\.00$/, '');
        }
        const paidMoney = Money.parse(paid, rowCurrency);
        const couponMoney = Money.parse(transferCoupon, rowCurrency);
        if (couponMoney.minor > paidMoney.minor) { issues.push('转账优惠不能大于转账金额'); }
        if (!rawToAccount && paidMoney.add(Money.parse(transferFee, rowCurrency)).subtract(couponMoney).minor <= BigInt(0)) {
          issues.push('只记录转出账户时，实际转出金额必须大于零');
        }
        if (couponMoney.minor > BigInt(0) &&
          transferPurpose !== 'credit_repayment' && transferPurpose !== 'loan_repayment') {
          issues.push('只有还款转账可以使用优惠');
        }
      }
    } catch (_) { issues.push('金额无效'); }
    const ordinary = kind === 'expense' || kind === 'income';
    const catalog = kind === 'income' ? incomeCategoryIds : expenseCategoryIds;
    const broad = (kind === 'expense' && isBroadExpenseName(sourceName)) ||
      (kind === 'income' && sourceName === '收款' && !receipt && !issues.includes('IMPORT_FLOW_REVIEW'));
    let categoryId = ordinary ? (broad ? catalog.customNames : catalog.names).get(sourceName) || '' : '';
    let categoryReview: ImportCategoryReview | undefined = undefined;
    if (broad && !categoryId) {
      const product = productColumn >= 0 && productColumn !== mapping.note && productColumn !== mapping.category ?
        (raw[productColumn] || '').trim() : '';
      const chosen = options.categoryChoices?.get(rowNumber);
      const target = kind === 'expense' ? expenseHintTarget(sourceName, normalizeHeader(note), normalizeHeader(product),
        communicationDefault, EXPENSE_CATEGORY_ALIASES, PRESET_NAMES) : '';
      categoryId = chosen === undefined ? catalog.presets.get(target) || catalog.names.get(normalizeHeader(target)) || '' :
        catalog.byId.get(chosen)?.id || '';
      const unactionable = !categoryId && options.createMissingCategories;
      categoryReview = { source: rawCategory.trim(), product: product, state: chosen === '' ? 'kept' :
        !categoryId ? unactionable ? 'kept' : 'pending' : chosen === undefined ? 'suggested' : 'chosen' };
      if (categoryReview.state === 'pending') { issues.push('IMPORT_CATEGORY_REVIEW'); }
    } else if (!categoryId && ordinary && !/[/>]/.test(rawCategory)) {
      categoryId = aliasCategoryId(rawCategory, catalog, kind === 'income' ? INCOME_CATEGORY_ALIASES : EXPENSE_CATEGORY_ALIASES);
    }
    if (miaomiao && ordinary && !broad) {
      categoryId = miaomiaoCategoryId(kind === 'income' ? snapshot.incomeCategories : snapshot.categories,
        categoryId, rawCategory, note);
    }
    let categoryName = recovery ? (kind === 'refund' ? '退款' : '报销到账') : kind === 'transfer' ? '转账' : rawCategory.trim();
    let createCategory = categoryReview?.state === 'kept';
    if (ordinary && categoryId.length === 0 && categoryReview === undefined) {
      if (options.createMissingCategories) {
        categoryName = categoryName || (kind === 'income' ? '其他收入' : '其它');
        createCategory = true;
      } else {
        const candidates = kind === 'income' ? snapshot.incomeCategories : snapshot.categories;
        const fallback = candidates.find((category: ExpenseCategory) =>
          ['其它', '其他', '其他收入'].includes(category.name)) ||
          candidates.find((category: ExpenseCategory) => category.name.includes('其他'));
        categoryId = fallback?.id || '';
        categoryName = fallback?.name || (kind === 'income' ? '其他收入' : '其它');
        createCategory = categoryId.length === 0;
      }
    }
    const mappedAccountText = kind !== 'transfer' && rawAccount.trim().length === 0 ? rawToAccount : rawAccount;
    const accountText = ['不使用账户', '无'].includes(mappedAccountText.trim()) ? '' : mappedAccountText;
    const accountCurrencyId = kind === 'transfer' || balanceSnapshot ? rowCurrency.id : fx?.accountCurrencyId || rowCurrency.id;
    const toCurrencyId = fx?.receivedCurrencyId || rowCurrency.id;
    const chosenReceiptId = editableAccount ? choice?.accountId || '' : '';
    const receiptAccount = chosenReceiptId ? snapshot.accounts.find((item: LedgerAccount) =>
      item.id === chosenReceiptId && item.currencyId === accountCurrencyId) : undefined;
    const accountId = chosenReceiptId ? receiptAccount?.id || '' :
      miaomiao ? miaomiaoAccountId(snapshot.accounts, accountCurrencyId, accountText) :
      accountIds.get(accountCurrencyId + ':' + normalizeHeader(accountText)) || '';
    const createAccount = !chosenReceiptId && accountText.trim().length > 0 &&
      accountId.length === 0 && options.createMissingAccounts;
    const toAccountId = miaomiao ? (transfer ? miaomiaoAccountId(snapshot.accounts, toCurrencyId, rawToAccount, repayment) : '') :
      accountIds.get(toCurrencyId + ':' + normalizeHeader(rawToAccount)) || '';
    const createToAccount = (!miaomiao || transfer) && rawToAccount.trim().length > 0 &&
      toAccountId.length === 0 && options.createMissingAccounts;
    if ((balanceSnapshot || (receipt && (chosenReceiptId || accountText))) && !accountId && !createAccount) {
      issues.push('到账账户未匹配');
    }
    if (recovery && accountText.trim().length > 0 && !['不使用账户', '无'].includes(accountText.trim()) && accountId.length === 0 && !createAccount) { issues.push('到账账户未匹配'); }
    if (parsedDate.localDate.length === 0) { issues.push('日期无效'); }
    if (kind.length === 0) { issues.push('类型无法判断'); }
    const statusIssue = recovery && /^(退款成功|已退款|报销成功|已到账)$/.test(status) ? '' : importStatusIssue(status, transfer || recovery ? '' : rawType);
    if (statusIssue.length > 0) { issues.push(statusIssue); }
    if (paid.length === 0 && !issues.includes('金额无效')) { issues.push('金额无效'); }
    if (kind === 'transfer') {
      const repaymentAccount = repayment && toAccountId ?
        snapshot.accounts.find((item: LedgerAccount) => item.id === toAccountId) : undefined;
      if (repayment && ((repaymentAccount !== undefined && repaymentAccount.kind !== 'liability') ||
        (createToAccount && matchImportedAccount(rawToAccount).kind !== 'liability'))) {
        issues.push('还款转入账户必须为负债账户');
      }
      if (accountId.length === 0 && !createAccount &&
        (rawAccount.length > 0 || !canOmitTransferAccount(transferPurpose, true))) { issues.push('转出账户未匹配'); }
      if (toAccountId.length === 0 && !createToAccount &&
        (rawToAccount.length > 0 || !canOmitTransferAccount(transferPurpose, false))) { issues.push('转入账户未匹配'); }
      if (!rawAccount && !rawToAccount && !toAccountId) { issues.push('至少选择一个实际账户'); }
      if ((accountId.length > 0 && toAccountId.length > 0 && accountId === toAccountId) ||
        (createAccount && createToAccount && normalizeHeader(rawAccount) === normalizeHeader(rawToAccount))) {
        issues.push('转出和转入账户不能相同');
      }
    } else if (!recovery && !balanceSnapshot && categoryId.length === 0 && !createCategory && !categoryReview) {
      issues.push('分类未匹配');
    }
    // Unmatched accounts intentionally leave the entry without an account and never affect balances.
    let duplicate = false;
    let duplicateReason = '';
    if (sourceId.length > 0 && (seenIds.has(sourceId) || existingIds.has(sourceId))) {
      duplicate = true;
      duplicateReason = seenIds.has(sourceId) ? '文件内重复' : '历史账目已有';
    }
    if (balanceSnapshot && duplicate) { issues.push('历史余额记录已导入'); }
    if (sourceId.length > 0) { seenIds.add(sourceId); }
    result.push({ rowNumber: rowNumber, balanceSnapshotRawAmount: balanceSnapshot ? rawAmount : undefined,
      receiptAccountCurrencyId: editableAccount ? accountCurrencyId : undefined,
      receiptSourceAccounts: editableAccount ? receiptSourceAccounts : undefined,
      receiptSourceColumn: editableAccount && !chosenReceiptId ? receiptSourceColumn : undefined, raw: raw, date: parsedDate.localDate, time: parsedDate.time,
      timeKnown: parsedDate.timeKnown, occurredAtMs: miaomiao && parsedDate.localDate ? parsedDate.occurredAtMs : undefined,
      type: kind, amount: paid, fx: fx, currencyId: miaomiao ? rowCurrency.id : undefined,
      categoryId: categoryId, categoryName: categoryName, createCategory: createCategory, categoryReview: categoryReview,
      accountId: accountId, accountName: receiptAccount !== undefined ? receiptAccount.name :
        accountId.length > 0 || createAccount ? accountText.trim() : '',
      createAccount: createAccount, toAccountId: toAccountId,
      toAccountName: toAccountId.length > 0 || createToAccount ? rawToAccount.trim() : '',
      createToAccount: createToAccount, transferPurpose: kind === 'transfer' ? transferPurpose : '',
      transferFee: transferFee, transferCoupon: transferCoupon,
      feeInBudget: kind === 'transfer' ? feeBudget(rawFeeBudget, options.feeInBudget === true) : false,
      sourceId: sourceId, duplicate: duplicate, duplicateReason: duplicateReason,
      selected: issues.length === 0 && !duplicate,
      merchant: merchant, address: address, location: location, includeInBudget: kind === 'expense' && includeInBudget,
      spendingNatureId: kind === 'expense' ? nature?.id : undefined, originalEntryId: originalEntryId, reimbursementPending: reimbursementPending,
      sourceStatus: status,
      note: note, valid: issues.length === 0, issues: issues });
  });
  return result;
}
