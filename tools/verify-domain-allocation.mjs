/**
 * Device-free unit tests for the shared split/share draft math (presentation/ledger/AllocationDraft),
 * the single implementation behind both the editor's save validation and the sheets' live hints.
 *
 *   node tools/verify-domain-allocation.mjs
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createLoader, ETS_BASE } from './host-loader.mjs';
import { hostContext, hostText } from './host-env.mjs';

const load = createLoader();
const { I18nText } = load(ETS_BASE + '/utils/I18nText.ets');
I18nText.initialize(hostContext);
const { AllocationDraft } = load(ETS_BASE + '/presentation/ledger/AllocationDraft.ets');
const { CurrencyUnit } = load(ETS_BASE + '/core/money/CurrencyUnit.ets');

const cny = new CurrencyUnit('CNY-v1', 'CNY', 2);
const jpy = new CurrencyUnit('JPY-v1', 'JPY', 0);
const text = key => hostText({ id: key });

test('even split hands the remainder to the first members, one minor unit each', () => {
  assert.deepEqual(AllocationDraft.evenTexts(3, BigInt(100), cny), ['0.34', '0.33', '0.33']);
  assert.deepEqual(AllocationDraft.evenTexts(3, BigInt(101), cny), ['0.34', '0.34', '0.33']);
  assert.deepEqual(AllocationDraft.evenTexts(2, BigInt(100), cny), ['0.50', '0.50']);
  // Scale-0 currency: same rule on whole units.
  assert.deepEqual(AllocationDraft.evenTexts(3, BigInt(10), jpy), ['4', '3', '3']);
});

test('even split sums back to the total exactly', () => {
  for (const [count, total] of [[3, 100], [7, 999], [2, 1], [20, 123456789]]) {
    const parts = AllocationDraft.evenTexts(count, BigInt(total), cny);
    const sum = parts.reduce((acc, t) => acc + BigInt(Math.round(Number(t) * 100)), 0n);
    assert.equal(sum, BigInt(total));
    assert.equal(parts.length, count);
  }
  assert.deepEqual(AllocationDraft.evenTexts(0, BigInt(100), cny), []);
});

test('allocated total treats invalid drafts as unallocated instead of throwing', () => {
  assert.equal(AllocationDraft.allocatedMinor(['1.00', '2.50'], cny), BigInt(350));
  assert.equal(AllocationDraft.allocatedMinor(['1.00', 'abc', '', '-1'], cny), BigInt(100));
  assert.equal(AllocationDraft.allocatedMinor([], cny), BigInt(0));
});

test('share hint requires at least two members', () => {
  assert.equal(AllocationDraft.shareHint([''], ['1.00'], cny), text('share_err_need_two'));
  assert.equal(AllocationDraft.shareHint([], [], cny), text('share_err_need_two'));
  assert.equal(AllocationDraft.shareHint(['', 'A'], ['1.00', '1.00'], cny), '');
});

test('share hint rejects blank, overlong and duplicate member names', () => {
  const nameError = text('share_err_member_name');
  assert.equal(AllocationDraft.shareHint(['', '  '], ['1.00', '1.00'], cny), nameError);
  assert.equal(AllocationDraft.shareHint(['', 'x'.repeat(41)], ['1.00', '1.00'], cny), nameError);
  assert.equal(AllocationDraft.shareHint(['', 'A', 'A'], ['1.00', '1.00', '1.00'], cny), nameError);
  // A member named like "myself" collides with the fixed first row.
  assert.equal(AllocationDraft.shareHint(['', text('share_self_name')], ['1.00', '1.00'], cny), nameError);
});

test('share hint rejects zero or invalid member amounts but allows the self row at zero', () => {
  const amountError = row => text('share_err_member_amount').replaceAll('%1$s', String(row)).replaceAll('%1$d', String(row));
  assert.equal(AllocationDraft.shareHint(['', 'A'], ['1.00', '0'], cny), amountError(2));
  assert.equal(AllocationDraft.shareHint(['', 'A'], ['1.00', 'abc'], cny), amountError(2));
  // Row 0 (self) may legitimately be zero while others owe the full amount.
  assert.equal(AllocationDraft.shareHint(['', 'A'], ['0', '2.00'], cny), '');
});

test('split hint requires at least two rows with distinct non-empty categories', () => {
  const invalid = text('split_err_invalid');
  assert.equal(AllocationDraft.splitHint(['food'], ['1.00'], cny), invalid);
  assert.equal(AllocationDraft.splitHint(['food', ''], ['1.00', '1.00'], cny), invalid);
  assert.equal(AllocationDraft.splitHint(['food', 'food'], ['1.00', '1.00'], cny), invalid);
  assert.equal(AllocationDraft.splitHint(['food', 'food', 'food'], ['1.00', '1.00', '1.00'], cny), invalid);
  assert.equal(AllocationDraft.splitHint(['food', 'drink'], ['1.00', '1.00'], cny), '');
});

test('split hint rejects zero, negative and unparseable row amounts', () => {
  const invalid = text('split_err_invalid');
  assert.equal(AllocationDraft.splitHint(['food', 'drink'], ['1.00', '0'], cny), invalid);
  assert.equal(AllocationDraft.splitHint(['food', 'drink'], ['1.00', '-0.5'], cny), invalid);
  assert.equal(AllocationDraft.splitHint(['food', 'drink'], ['1.00', ''], cny), invalid);
  assert.equal(AllocationDraft.splitHint(['food', 'drink'], ['1.00', '1.001'], cny), invalid);
});
