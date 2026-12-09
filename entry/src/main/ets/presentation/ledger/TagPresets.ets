export interface TagPreset {
  key: string;
  name: Resource;
}

export interface TagPresetGroup {
  key: string;
  name: Resource;
  colorKey: string;
  tags: TagPreset[];
}

// Catalog only. Localized names are resolved when the user explicitly adds a tag.
export const TAG_PRESETS: TagPresetGroup[] = [
  { key: 'scene', name: $r('app.string.tag_group_scene'), colorKey: 'brand', tags: [
    { key: 'travel', name: $r('app.string.tag_seed_travel') },
    { key: 'business_trip', name: $r('app.string.tag_seed_business_trip') },
    { key: 'gathering', name: $r('app.string.tag_seed_gathering') },
    { key: 'food_delivery', name: $r('app.string.tag_seed_food_delivery') }
  ] },
  { key: 'purpose', name: $r('app.string.tag_group_purpose'), colorKey: 'neutral', tags: [
    { key: 'gift', name: $r('app.string.tag_seed_gift') },
    { key: 'buy_for_others', name: $r('app.string.tag_seed_buy_for_others') },
    { key: 'setting_up', name: $r('app.string.tag_seed_setting_up') }
  ] },
  { key: 'review', name: $r('app.string.tag_group_review'), colorKey: 'warning', tags: [
    { key: 'large_expense', name: $r('app.string.tag_seed_large_expense') },
    { key: 'impulse_buy', name: $r('app.string.tag_seed_impulse_buy') },
    { key: 'buy_again', name: $r('app.string.tag_seed_buy_again') }
  ] }
];
