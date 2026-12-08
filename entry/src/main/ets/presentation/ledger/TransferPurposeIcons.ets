export interface TransferPurposeOption {
  key: string;
  icon: Resource;
}

export interface TransferPurposeGroup {
  key: string;
  title: Resource;
  options: TransferPurposeOption[];
}

const TRANSFER_ICON = $r('app.media.colorful_icon00372');

export const TRANSFER_PURPOSE_GROUPS: TransferPurposeGroup[] = [
  { key: 'accounts', title: $r('app.string.transfer_group_accounts'), options: [
    { key: 'transfer', icon: TRANSFER_ICON },
    { key: 'topup', icon: $r('app.media.colorful_icon00392') },
    { key: 'withdrawal', icon: $r('app.media.colorful_icon00393') }
  ] },
  { key: 'loans', title: $r('app.string.transfer_group_loans'), options: [
    { key: 'borrow', icon: $r('app.media.colorful_icon00394') },
    { key: 'lend', icon: $r('app.media.colorful_icon00395') },
    { key: 'loan_repayment', icon: $r('app.media.colorful_icon00391') },
    { key: 'credit_repayment', icon: $r('app.media.colorful_icon00390') }
  ] },
  { key: 'other', title: $r('app.string.seed_cat_other'), options: [
    { key: 'external_receipt', icon: $r('app.media.colorful_icon00396') }
  ] }
];

export function transferPurposeIcon(key: string = 'transfer'): Resource {
  for (const group of TRANSFER_PURPOSE_GROUPS) {
    const option = group.options.find((item: TransferPurposeOption) => item.key === key);
    if (option !== undefined) { return option.icon; }
  }
  return TRANSFER_ICON;
}
