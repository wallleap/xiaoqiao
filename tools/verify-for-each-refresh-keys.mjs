/**
 * ForEach reuses a child when its key is unchanged. These checks keep the key in sync with
 * fields that are rendered from live state, so inline edits and selection changes repaint
 * immediately instead of waiting for the page to be reopened.
 *
 *   node tools/verify-for-each-refresh-keys.mjs
 */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const base = new URL('../entry/src/main/ets/components/', import.meta.url);
const read = (name) => readFileSync(new URL(name, base), 'utf8');
const method = (source, name) => {
  const start = source.indexOf('  private ' + name + '(');
  assert.ok(start >= 0, name + ' must exist');
  const end = source.indexOf('\n  private ', start + 1);
  return source.slice(start, end < 0 ? source.length : end);
};

const editor = read('ExpenseEditor.ets');
assert.match(method(editor, 'accountOptionKey'), /profile\.balanceMinor/,
  'account option key must include the live balance');
assert.match(method(editor, 'accountOptionKey'), /isAccountOptionSelected/,
  'account option key must include its selected state');
assert.match(editor, /\(item: ExpenseCategory\) => \[item\.id, item\.name, item\.iconKey, String\(this\.isIncome\),[\s\S]*?this\.selectedId === item\.id/,
  'category key must include name, icon, kind and selection');
assert.match(editor, /\(nature: SpendingNatureChoice\) => \[nature\.id, nature\.name, nature\.colorKey,[\s\S]*?this\.selectedNatureId === nature\.id/,
  'spending nature key must include name, color and selection');
assert.match(editor, /\(tag: TagChoice\) => \[tag\.id, tag\.name, tag\.colorKey, String\(this\.selectedTagIds\.includes\(tag\.id\)\)/,
  'tag picker key must include name, color and selection');
assert.match(editor, /const lineIds = this\.splitCategoryIds\.slice\(\);/,
  'split category edits must replace the linked draft array');

const colors = read('TransactionColorsPage.ets');
assert.match(colors, /\(option: TransactionColorOption\) => option\.id \+ ':' \+ this\.selection/,
  'transaction color option key must include the selected palette');

const currency = read('CurrencyManagerSheet.ets');
assert.match(method(currency, 'profileKey'), /profile\.name/,
  'currency row key must include the editable name');
assert.match(method(currency, 'profileKey'), /profile\.enabled/,
  'currency row key must include the enabled state');

const installment = read('InstallmentEditPage.ets');
assert.match(installment, /'manual', slice\.periodIndex, slice\.dueLocalDate,[\s\S]*?slice\.principalMinor/,
  'manual fee row key must include due date and principal');
assert.match(installment, /'view', slice\.periodIndex, slice\.dueLocalDate,[\s\S]*?slice\.plannedFeeMinor/,
  'period preview key must include due date, principal and fee');

const attachments = read('AttachmentRecordsPage.ets');
assert.match(attachments, /record\.state, record\.updatedMs/,
  'attachment queue key must include live upload state and timestamp');

const filter = read('LedgerFilterSheet.ets');
assert.match(filter, /String\(this\.pendingAccount === name\)/,
  'filter account key must include the pending selection');
assert.match(filter, /String\(this\.pendingTagIds\.includes\(tag\.id\)\)/,
  'filter tag key must include the pending selection');

const entryTags = read('TransactionTagSheet.ets');
assert.match(entryTags, /String\(this\.selectedTagIds\.includes\(tag\.id\)\)/,
  'entry tag key must include the selected state');

const shareSheet = read('ExpenseShareSheet.ets');
assert.match(shareSheet, /\(_name: string, index: number\) => this\.names\.length \+ ':' \+ index \+ ':' \+ String\(this\.evenMode\)/,
  'editable share rows must key on structure and mode, not the live member name');
assert.match(method(shareSheet, 'pressAmount'), /this\.amountTexts = texts/,
  'share amount edits must replace the linked draft array');
assert.doesNotMatch(shareSheet, /this\.amountTexts\[index\] = next/,
  'share amount edits must not mutate the linked array in place');
assert.match(shareSheet, /const next = this\.names\.slice\(\);/,
  'share member name edits must replace the linked draft array');

const splitSheet = read('ExpenseSplitSheet.ets');
assert.match(method(splitSheet, 'pressAmount'), /this\.amountTexts = texts/,
  'split amount edits must replace the linked draft array');
assert.doesNotMatch(splitSheet, /this\.amountTexts\[index\] = next/,
  'split amount edits must not mutate the linked array in place');
assert.match(splitSheet, /this\.noteTexts = notes/,
  'split note edits must replace the linked draft array');
assert.match(splitSheet, /}, \(categoryId: string, index: number\) => index \+ '-' \+ categoryId\)/,
  'split rows must keep a structural key while the amount draft changes');

const recovery = read('ExpenseRecoveryPanel.ets');
assert.match(method(recovery, 'lineAllocationKey'), /line\.categoryName[\s\S]*?lineRemaining/,
  'recovery line key must include rendered read-only data and the live remaining hint');
assert.match(method(recovery, 'lineAllocationKey'), /lineRowsVersion/,
  'recovery line key must refresh after programmatic reflow');
assert.doesNotMatch(method(recovery, 'lineAllocationKey'), /lineAmountTexts/,
  'recovery line key must not include the editable draft');
assert.match(method(recovery, 'memberRefundKey'), /member\.name[\s\S]*?memberRefundRemaining/,
  'recovery member key must include rendered read-only data and the live remaining hint');
assert.match(method(recovery, 'memberRefundKey'), /memberRowsVersion/,
  'recovery member key must refresh after programmatic reflow');
assert.doesNotMatch(method(recovery, 'memberRefundKey'), /memberRefundTexts/,
  'recovery member key must not include the editable draft');
assert.match(method(recovery, 'pressLineAmount'), /this\.lineAmountTexts = texts/,
  'recovery line amount edits must replace the state array');
assert.doesNotMatch(recovery, /this\.lineAmountTexts\[index\] = next/,
  'recovery line amount edits must not mutate the state array in place');
assert.match(method(recovery, 'pressMemberRefund'), /this\.memberRefundTexts = texts/,
  'recovery member amount edits must replace the state array');
assert.doesNotMatch(recovery, /this\.memberRefundTexts\[index\] = next/,
  'recovery member amount edits must not mutate the state array in place');
assert.match(method(recovery, 'reflowLineAllocations'), /this\.lineRowsVersion\+\+/,
  'programmatic line reflow must invalidate the read-only row key');
assert.match(method(recovery, 'reflowMemberRefunds'), /this\.memberRowsVersion\+\+/,
  'programmatic member reflow must invalidate the read-only row key');
assert.match(recovery, /this\.lineAllocationKey\(line, index\)/,
  'recovery line rows must use the stable draft-aware key');
assert.match(recovery, /this\.memberRefundKey\(member\)/,
  'recovery member rows must use the stable draft-aware key');

const categories = read('CategoryManagementPage.ets');
assert.match(categories, /categoryIconKey\(this\.iconKey, this\.kind === 'income'\)\)/,
  'category icon key must include the current icon');

const natures = read('SpendingNaturePage.ets');
assert.match(natures, /\(color: string\) => color \+ ':' \+ this\.colorKey/,
  'spending nature color key must include the current color');

const tags = read('TagManagementPage.ets');
assert.match(tags, /\(color: string\) => color \+ ':' \+ this\.colorKey/,
  'tag color key must include the current color');

const covers = read('BookCoverPicker.ets');
assert.match(covers, /\(palette: BookPalette\) => palette\.key \+ ':' \+ this\.paletteKey \+ ':' \+ this\.iconKey/,
  'book palette key must include the selected palette and icon');
assert.match(covers, /\(icon: BookIconChoice\) => icon\.key \+ ':' \+ this\.iconKey \+ ':' \+ this\.paletteKey/,
  'book icon key must include the selected icon and palette');

const importPage = read('LedgerImportPage.ets');
assert.match(importPage, /\(platform: ImportPlatform\) => platform\.id \+ ':' \+ this\.loadedPlatform/,
  'import platform key must include the selected platform');
assert.match(importPage, /batch\.selectedCount,[\s\S]*?batch\.fileName/,
  'import history key must include rendered batch counts and file name');

console.log('PASS: ForEach keys include every mutable field rendered by the row.');
