/**
 * Device-free unit tests for money and FX settlement rules, run against the production modules
 * (core/money). Complements the broader verify-p0 checks; device coverage stays in ohosTest.
 *
 *   node tools/verify-domain-money.mjs
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const load = createLoader();
const { CurrencyUnit } = load(ETS_BASE + '/core/money/CurrencyUnit.ets');
const { Money } = load(ETS_BASE + '/core/money/Money.ets');
const { ExchangeRate } = load(ETS_BASE + '/core/money/ExchangeRate.ets');
const { validateConversion } = load(ETS_BASE + '/core/money/FxConversion.ets');

const cny = new CurrencyUnit('CNY-v1', 'CNY', 2);
const usd = new CurrencyUnit('USD-v1', 'USD', 2);
const jpy = new CurrencyUnit('JPY-v1', 'JPY', 0);
const kwd = new CurrencyUnit('KWD-v1', 'KWD', 3);

const quote = (rate, extra = {}) => ({ rate, source: 'ECB', date: '2026-01-15', ...extra });

test('same currency requires equal minor amounts', () => {
  validateConversion(Money.parse('28.00', cny), Money.parse('28.00', cny));
  assert.throws(() => validateConversion(Money.parse('28.00', cny), Money.parse('27.99', cny)),
    /SAME_CURRENCY_AMOUNT_MISMATCH/);
});

test('cross currency without snapshot rejected before any rate math', () => {
  assert.throws(() => validateConversion(Money.parse('1', usd), Money.parse('7.20', cny)),
    /FX_SNAPSHOT_COMMAND_REQUIRED/);
});

test('snapshot with unknown source or malformed date rejected', () => {
  const from = Money.parse('1', usd);
  const to = Money.parse('7.20', cny);
  // NOTE: impossible calendar dates shaped like YYYY-MM-DD (e.g. 2026-02-30) currently pass,
  // because Date.parse normalizes the overflow instead of returning NaN; tracked as a known gap.
  for (const bad of [quote('7.2', { source: 'unknown' }), quote('7.2', { date: '2026-1-5' }),
    quote('7.2', { date: '' }), quote('7.2', { date: '2026-02' })]) {
    assert.throws(() => validateConversion(from, to, bad), /FX_SNAPSHOT_COMMAND_REQUIRED/);
  }
});

test('manual and ECB_CACHE are accepted snapshot sources', () => {
  const from = Money.parse('1', usd);
  const to = Money.parse('7.20', cny);
  validateConversion(from, to, quote('7.2', { source: 'manual' }));
  validateConversion(from, to, quote('7.2', { source: 'ECB_CACHE' }));
});

test('quoted rate mismatching the target amount rejected', () => {
  assert.throws(() => validateConversion(Money.parse('1', usd), Money.parse('7.21', cny), quote('7.2')),
    /FX_AMOUNT_MISMATCH/);
});

test('hand-filled actual amount accepted even off the quoted rate', () => {
  validateConversion(Money.parse('1', usd), Money.parse('7.21', cny), quote('7.2', { actual: true, source: 'manual' }));
  // actual only relaxes the mismatch check, not the settlement signs.
  assert.throws(() => validateConversion(Money.parse('0', usd), Money.parse('7.21', cny), quote('7.2', { actual: true })),
    /INVALID_SETTLEMENT/);
  assert.throws(() => validateConversion(Money.parse('1', usd), Money.parse('-0.01', cny), quote('7.2', { actual: true })),
    /INVALID_SETTLEMENT/);
});

test('scale-0 target rounds once at the unit boundary', () => {
  const rate = new ExchangeRate(usd, jpy, '150.5');
  // 1.00 USD = 150.5 JPY -> ties round away from zero to 151.
  assert.equal(rate.convert(Money.parse('1.00', usd)).toDecimalString(), '151');
  assert.equal(rate.convert(Money.parse('-1.00', usd)).toDecimalString(), '-151');
  // 0.01 USD = 1.505 JPY -> 2; 0.02 USD = 3.01 JPY -> 3.
  assert.equal(rate.convert(Money.parse('0.01', usd)).toDecimalString(), '2');
  assert.equal(rate.convert(Money.parse('0.02', usd)).toDecimalString(), '3');
});

test('scale-3 target keeps thousandths without rounding noise', () => {
  const rate = new ExchangeRate(usd, kwd, '0.308');
  // 100 USD = 30.8 KWD exactly.
  assert.equal(rate.convert(Money.parse('100.00', usd)).toDecimalString(), '30.800');
  // 0.01 USD = 0.00308 KWD -> rounds once to 0.003.
  assert.equal(rate.convert(Money.parse('0.01', usd)).toDecimalString(), '0.003');
});

test('scale conversion between different digit counts is exact', () => {
  // 1 KWD = 485.19 JPY at rate 485.19: integer math on minor units, no float involved.
  const rate = new ExchangeRate(kwd, jpy, '485.19');
  assert.equal(rate.convert(Money.parse('1.000', kwd)).toDecimalString(), '485');
  assert.equal(rate.convert(Money.parse('0.001', kwd)).minor, BigInt(0));
  const back = new ExchangeRate(usd, kwd, '0.31');
  assert.throws(() => back.convert(Money.parse('1', jpy)), /CURRENCY_MISMATCH/);
});

test('rate validation rejects zero, negative and non-decimal input', () => {
  for (const bad of ['0', '0.0', '-1', '1e2', 'NaN', '.5', '1.', '1/2']) {
    assert.throws(() => new ExchangeRate(usd, cny, bad), /INVALID_EXCHANGE_RATE/);
  }
  assert.throws(() => new ExchangeRate(cny, new CurrencyUnit('CNY-v1', 'CNY', 2), '1'));
});

test('parse boundary across 0/2/3-digit currencies round-trips exactly', () => {
  for (const [unit, input, minor] of [[jpy, '123', '123'], [cny, '0.01', '1'], [kwd, '12.345', '12345']]) {
    const money = Money.parse(input, unit);
    assert.equal(money.minor.toString(), minor);
    assert.equal(money.toDecimalString(), input);
  }
  // JPY has no fraction digits at all.
  assert.throws(() => Money.parse('1.5', jpy));
});
