interface IncomePresetCategory {
  key: string;
  name: string;
  iconKey: string;
}

interface IncomePresetGroup extends IncomePresetCategory {
  children?: IncomePresetCategory[];
}

export const INCOME_CATEGORY_PRESET: IncomePresetGroup[] = [
  { key: 'salary', name: '工资', iconKey: 'icon00137' },
  { key: 'bonus', name: '奖金', iconKey: 'icon00273', children: [
    { key: 'annual', name: '年终奖', iconKey: 'icon00164' }
  ] },
  { key: 'sidejob', name: '兼职外快', iconKey: 'icon00048' },
  { key: 'subsidy', name: '福利补贴', iconKey: 'icon00215' },
  { key: 'interest', name: '利息', iconKey: 'icon00274' },
  { key: 'rent', name: '租金', iconKey: 'icon00176' },
  { key: 'investment', name: '理财收益', iconKey: 'icon00334' },
  { key: 'dividend', name: '分红', iconKey: 'icon00216' },
  { key: 'gift', name: '红包', iconKey: 'icon00281', children: [
    { key: 'new-year', name: '压岁钱', iconKey: 'icon00075' }
  ] },
  { key: 'resale', name: '闲置转卖', iconKey: 'icon00017' },
  { key: 'other', name: '其他收入', iconKey: 'other' }
];
