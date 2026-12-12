import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const load = createLoader();
const { EXPENSE_CATEGORY_PRESET } = load(ETS_BASE + '/data/rdb/ExpenseCategoryPreset.ets');
const { categoryIconKey } = load(ETS_BASE + '/presentation/ledger/CategoryIcons.ets');
const { COLORFUL_CATEGORY_ICONS } = load(ETS_BASE + '/presentation/ledger/ColorfulCategoryIcons.ets');
const { SeedNames } = load(ETS_BASE + '/utils/SeedNames.ets');
const { I18nText } = load(ETS_BASE + '/utils/I18nText.ets');
const resources = new URL('../entry/src/main/resources/', import.meta.url);

test('expense preset has stable, unique categories and resolves every icon', () => {
  const iconKeys = new Set(COLORFUL_CATEGORY_ICONS.map(({ key }) => key));
  const ids = new Set();
  for (const group of EXPENSE_CATEGORY_PRESET) {
    for (const category of [group, ...group.children]) {
      const id = category === group ? group.key : group.key + '-' + category.key;
      assert.ok(!ids.has(id), `Duplicate seed ID: ${id}`);
      ids.add(id);
      assert.ok(iconKeys.has(categoryIconKey(category.iconKey)), `Missing icon for ${id}`);
    }
    assert.equal(new Set(group.children.map(({ name }) => name)).size, group.children.length);
  }
  assert.equal(EXPENSE_CATEGORY_PRESET.length, 13);
  assert.equal(ids.size, 111);
  const child = (groupKey, key) => EXPENSE_CATEGORY_PRESET.find((group) => group.key === groupKey)?.children
    .find((category) => category.key === key);
  for (const [key, name] of [['breakfast', '早餐'], ['lunch', '午餐'], ['dinner', '晚餐'], ['midnight', '夜宵']]) {
    assert.equal(child('food', key)?.name, name);
  }
  assert.equal(child('food', 'alcohol')?.name, '酒水');
  assert.equal(child('home', 'tobacco')?.iconKey, 'icon00385');
});

test('every expense preset name is localized and Chinese labels fit within four characters', () => {
  for (const locale of ['base', 'zh_TW', 'zh_HK', 'en_US', 'ja_JP', 'ko_KR']) {
    const file = new URL(`${locale}/element/string.json`, resources);
    const entries = JSON.parse(readFileSync(file, 'utf8')).string;
    const strings = new Map(entries.map(({ name, value }) => [name, value]));
    I18nText.initialize({ resourceManager: { getStringSync: (v) => typeof v === 'object' && v !== null ? v.id : v } });
    for (const group of EXPENSE_CATEGORY_PRESET) {
      for (const { name } of [group, ...group.children]) {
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
  }
});
