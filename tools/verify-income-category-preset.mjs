import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const load = createLoader();
const { INCOME_CATEGORY_PRESET } = load(ETS_BASE + '/data/rdb/IncomeCategoryPreset.ets');
const { EXPENSE_CATEGORY_PRESET } = load(ETS_BASE + '/data/rdb/ExpenseCategoryPreset.ets');
const { categoryIconKey } = load(ETS_BASE + '/presentation/ledger/CategoryIcons.ets');
const { COLORFUL_CATEGORY_ICONS } = load(ETS_BASE + '/presentation/ledger/ColorfulCategoryIcons.ets');
const { SeedNames } = load(ETS_BASE + '/utils/SeedNames.ets');
const { I18nText } = load(ETS_BASE + '/utils/I18nText.ets');
const resources = new URL('../entry/src/main/resources/', import.meta.url);

const flatten = preset => preset.flatMap(group =>
  [{ ...group, childOf: '' }, ...(group.children || []).map(child => ({ ...child, childOf: group.key }))]);

test('income preset has stable, unique categories and resolves every icon', () => {
  const iconKeys = new Set(COLORFUL_CATEGORY_ICONS.map(({ key }) => key));
  const ids = new Set();
  for (const group of INCOME_CATEGORY_PRESET) {
    for (const category of [group, ...(group.children || [])]) {
      const id = category === group ? group.key : group.key + '-' + category.key;
      assert.ok(!ids.has(id), `Duplicate seed ID: ${id}`);
      ids.add(id);
      assert.ok(iconKeys.has(categoryIconKey(category.iconKey, true)), `Missing icon for ${id}`);
    }
    assert.equal(new Set((group.children || []).map(({ name }) => name)).size, (group.children || []).length);
  }
  assert.equal(INCOME_CATEGORY_PRESET.length, 17);
  assert.equal(ids.size, 20);
  const child = (groupKey, key) => INCOME_CATEGORY_PRESET.find(group => group.key === groupKey)?.children
    ?.find(category => category.key === key);
  assert.equal(child('bonus', 'annual')?.name, '年终奖');
  assert.equal(child('gift', 'new-year')?.name, '压岁钱');
  assert.equal(child('gift', 'cash-gifts')?.iconKey, 'icon00403');
  assert.equal(INCOME_CATEGORY_PRESET.find(group => group.key === 'gift')?.name, '收红包');
});

test('income preset names do not collide with expense preset names or seed resource keys', () => {
  const expenseNames = new Set(flatten(EXPENSE_CATEGORY_PRESET).map(({ name }) => name));
  I18nText.initialize({ resourceManager: { getStringSync: (v) => typeof v === 'object' && v !== null ? v.id : v } });
  const keys = new Map();
  for (const { name } of flatten(INCOME_CATEGORY_PRESET)) {
    assert.ok(!expenseNames.has(name), `Income name collides with expense preset: ${name}`);
    const key = SeedNames.category(name);
    assert.ok(!keys.has(key), `Names ${keys.get(key)} and ${name} share resource key ${key}`);
    keys.set(key, name);
  }
});

test('every income preset name is localized and Chinese labels fit within four characters', () => {
  for (const locale of ['base', 'zh_TW', 'zh_HK', 'en_US', 'ja_JP', 'ko_KR']) {
    const file = new URL(`${locale}/element/string.json`, resources);
    const entries = JSON.parse(readFileSync(file, 'utf8')).string;
    const strings = new Map(entries.map(({ name, value }) => [name, value]));
    I18nText.initialize({ resourceManager: { getStringSync: (v) => typeof v === 'object' && v !== null ? v.id : v } });
    for (const { name } of flatten(INCOME_CATEGORY_PRESET)) {
      const resourceKey = SeedNames.category(name);
      assert.ok(resourceKey.startsWith('seed_cat_'), `Missing name resource for ${name}`);
      const localized = strings.get(resourceKey);
      assert.ok(localized, `Missing ${locale} translation for ${name}`);
      if (locale === 'base') {
        assert.equal(localized, name);
      }
      if (locale === 'base' || locale.startsWith('zh_')) {
        assert.ok([...localized].length <= 4, `${locale} label is too long: ${localized}`);
      }
    }
  }
});

test('localized red packet labels stay distinct from new year money', () => {
  for (const locale of ['base', 'zh_TW', 'zh_HK', 'en_US', 'ja_JP', 'ko_KR']) {
    const file = new URL(`${locale}/element/string.json`, resources);
    const strings = new Map(JSON.parse(readFileSync(file, 'utf8')).string.map(({ name, value }) => [name, value]));
    const packet = strings.get('seed_cat_income_redpacket');
    const cashGift = strings.get('seed_cat_income_cash_gifts');
    const expense = strings.get('seed_cat_redpacket');
    const newYear = strings.get('seed_cat_new_year_money');
    assert.notEqual(packet, newYear, `${locale}: income group equals its new year child`);
    assert.notEqual(packet, cashGift, `${locale}: income group equals its cash gifts child`);
    assert.notEqual(expense, newYear, `${locale}: expense red packet collides with new year money`);
  }
});
