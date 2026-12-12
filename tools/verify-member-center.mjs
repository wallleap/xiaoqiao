/** Source-level wiring checks for the member center page. Never touches device data. */
import fs from 'node:fs';
import assert from 'node:assert/strict';

const page = fs.readFileSync('entry/src/main/ets/components/MemberCenterPage.ets', 'utf8');
const my = fs.readFileSync('entry/src/main/ets/components/LocalBackupPage.ets', 'utf8');
const index = fs.readFileSync('entry/src/main/ets/pages/Index.ets', 'utf8');
const store = fs.readFileSync('entry/src/main/ets/data/membership/MembershipStore.ets', 'utf8');

// Page follows the HDS subpage rules: real scroll binding and immersive gradient blur.
assert(page.includes('HdsNavigation'), 'member center uses HdsNavigation');
assert(page.includes('IMMERSIVE_GRADIENT_BLUR'), 'member center uses immersive gradient blur');
assert(page.includes('bindToScrollable([this.scroller])'), 'member center binds the real scroller');
assert(page.includes('onRegisterBack'), 'member center registers a back handler');
assert(page.includes("icon: $r('app.media.lucide_cloud_upload1')"), 'cloud sync benefit listed');
assert(page.includes("icon: $r('app.media.lucide_file_image1')"), 'cloud attachment benefit listed');
assert.equal((page.match(/lucide_circle_check1/g) || []).length, 4, 'four base benefits listed');
assert(page.includes('member_footer_note'), 'free core features note shown');
assert(page.includes("Text($r('app.string.member_payment_preview'))"), 'payment preview notice shown beside the offer');
assert.match(page, /if \(!this\.member\) \{\s*Text\(\$r\('app\.string\.member_lifetime_price'\)\)/,
  'lifetime price is shown only before activation');
for (const prefix of ['member_card', 'mascot_member']) {
  assert(page.includes(`this.member ? $r('app.media.${prefix}_gold') : $r('app.media.${prefix}_silver')`),
    `${prefix} switches from silver to gold when membership becomes active`);
  for (const finish of ['gold', 'silver']) {
    const art = fs.readFileSync(`entry/src/main/resources/base/media/${prefix}_${finish}.webp`);
    assert.equal(art.toString('ascii', 8, 12), 'WEBP', `${prefix}_${finish} is packaged as WebP`);
  }
}
assert(!page.includes('cloudEntry'), 'no standalone cloud entry on the member center');
assert(page.includes('edgeEffect(EdgeEffect.Spring)'), 'member center scroll keeps spring bounce');

// Membership store is preferences-backed and symmetrical.
assert(store.includes("getPreferencesSync(context, { name: 'xiaoqiao_membership' })"), 'store uses preferences');
assert(store.includes('static activate()') && store.includes('static deactivate()'), 'store toggles both ways');
assert(store.includes("putSync('member', value)") && store.includes('flushSync()'), 'store persists');

// The whole account header is one hit target: signed-in taps lead to the member center.
assert(!my.includes('stopPropagation'), 'no propagation workarounds remain');
assert(my.includes('if (this.connected) { this.onOpenMembership(); } else { this.login(); }'),
  'signed-in header opens the member center');
assert(my.includes('onOpenMembership: () => void = () => {};'), 'my page exposes membership callback');
assert(my.includes('revokeAuthorization'), 'my page can revoke the huawei authorization');
assert(my.includes("Button($r('app.string.my_revoke_huawei'))"), 'revoke entry at the my page bottom names the huawei account');
assert(my.includes('fontColor($r(\'app.color.xq_warning\'))'), 'revoke button uses the warning color');
assert(my.includes('createCancelAuthorizationRequest'), 'revoke uses the cancel authorization request');
assert(my.includes('this.memberBadge()') && my.includes('this.compactMemberBadge()'), 'both badges render');

// Index wires state, routing, back handling and the badge refresh.
assert(index.includes('showMemberCenter: boolean = false'), 'index owns member center visibility');
assert(index.includes('paidEdition: this.isMember'), 'badge state comes from the store');
assert(index.includes('onOpenMembership: () => { this.showMemberCenter = true; }'), 'badge opens the member center');
assert(index.includes('if (this.showMemberCenter)'), 'system back covers the member center');
assert(index.includes('this.showHuaweiCloud || this.showMemberCenter'), 'member center hides the home tabs');
assert(index.includes('MembershipStore.initialize(host)'), 'index initializes the store');
const cloudRoute=index.indexOf('else if ((this.showHuaweiCloud || this.showWebDavBackup || this.showLocalBackupRestore)');
assert(index.indexOf('else if (this.showMemberCenter)') < cloudRoute, 'member center routes before the cloud page');
assert(cloudRoute < index.indexOf('else if (this.showBackupRestore)'), 'direct backup children route before the backup hub');
assert(index.includes('this.coveredVisibility(this.showHuaweiCloud || this.showWebDavBackup || this.showLocalBackupRestore)'),
  'backup hub keeps rendering beneath its children');

// Every new string key exists in all six locales.
const keys = ['member_brand', 'member_status_active', 'member_status_inactive', 'member_section_benefits',
  'member_lifetime_title', 'member_lifetime_price', 'member_payment_preview',
  'member_section_base', 'member_benefit_cloud_sync_title', 'member_benefit_cloud_sync_desc',
  'member_benefit_cloud_attachments_title', 'member_benefit_cloud_attachments_desc',
  'member_base_entries_title', 'member_base_entries_desc', 'member_base_planning_title', 'member_base_planning_desc',
  'member_base_tools_title', 'member_base_tools_desc', 'member_base_local_backup_title', 'member_base_local_backup_desc',
  'member_cta_activate', 'member_cta_deactivate', 'member_footer_note', 'my_revoke_huawei'];
for (const loc of ['base', 'en_US', 'zh_TW', 'zh_HK', 'ja_JP', 'ko_KR']) {
  const json = JSON.parse(fs.readFileSync(`entry/src/main/resources/${loc}/element/string.json`, 'utf8'));
  const strings = new Map(json.string.map(({ name, value }) => [name, value]));
  for (const key of keys) { assert(strings.has(key), `${loc} misses ${key}`); }
  assert.equal(strings.get('member_lifetime_price'), loc === 'base' ? '¥19.9' : 'CN¥19.9',
    `${loc} displays the 19.9 CNY lifetime price`);
}

console.log('PASS: member center wiring, badges, strings and store verified.');
