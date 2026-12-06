/** Source-level wiring checks for the split backup pages. Never touches device data. */
import fs from 'node:fs';
import assert from 'node:assert/strict';

const hub = fs.readFileSync('entry/src/main/ets/components/BackupRestorePage.ets', 'utf8');
const local = fs.readFileSync('entry/src/main/ets/components/LocalBackupRestorePage.ets', 'utf8');
const dav = fs.readFileSync('entry/src/main/ets/components/WebDavBackupPage.ets', 'utf8');
const index = fs.readFileSync('entry/src/main/ets/pages/Index.ets', 'utf8');

// Hub shows exactly the three entries and no backup controls.
assert(hub.includes("'backup-entry-cloud'"), 'hub lists the huawei cloud entry');
assert(hub.includes("'backup-entry-webdav'"), 'hub lists the webdav entry');
assert(hub.includes("'backup-entry-local'"), 'hub lists the local backup entry');
assert(!hub.includes('WebDavPanel') && !hub.includes('local-backup-save') && !hub.includes('backup_20'),
  'hub carries no backup controls itself');
assert(hub.includes('IMMERSIVE_GRADIENT_BLUR') && hub.includes('bindToScrollable'), 'hub keeps the hds chrome');

// Local page keeps the original picker flow and ids relied on by device tests.
for (const id of ['local-backup-save', 'local-backup-select', 'local-backup-preview', 'local-backup-restore', 'local-backup-feedback']) {
  assert(local.includes(`'${id}'`), `local page keeps ${id}`);
}
assert(local.includes('hasPrevious'), 'local page keeps the pre-restore copy export');
assert(!local.includes('WebDavPanel'), 'local page no longer hosts webdav');
assert(local.includes("mainTitle: $r('app.string.backup_19')"), 'local page titled local backup');

// WebDAV page hosts the panel plus the restore preview flow.
assert(dav.includes('WebDavPanel'), 'webdav page hosts the panel');
assert(dav.includes("'webdav-backup-restore'") && dav.includes("'webdav-backup-preview'"), 'webdav page keeps the restore preview flow');
assert(!dav.includes('DocumentViewPicker') && !dav.includes('filePicker'), 'webdav page has no local file pickers');
assert(dav.includes("mainTitle: $r('app.string.webdav_7')"), 'webdav page titled webdav backup');

// Index routes the two new pages, guards back press and hides the tabs.
for (const flag of ['showWebDavBackup', 'showLocalBackupRestore']) {
  assert(index.includes(`${flag}: boolean = false`), `index owns ${flag}`);
  assert(index.includes(`if (this.${flag})`), `system back covers ${flag}`);
  assert(index.includes(`this.${flag} ||`), `${flag} hides the home tabs`);
}
assert(index.includes('onOpenWebDav: () => { this.showWebDavBackup = true; }'), 'hub opens webdav page');
assert(index.includes('onOpenLocalBackup: () => { this.showLocalBackupRestore = true; }'), 'hub opens local page');
assert(index.indexOf('else if (this.showWebDavBackup)') < index.indexOf('else if (this.showBackupRestore)'),
  'child pages route above the hub');

// The cloud entry key exists in all six locales.
for (const loc of ['base', 'en_US', 'zh_TW', 'zh_HK', 'ja_JP', 'ko_KR']) {
  const json = JSON.parse(fs.readFileSync(`entry/src/main/resources/${loc}/element/string.json`, 'utf8'));
  assert(json.string.some((entry) => entry.name === 'backup_entry_cloud'), `${loc} misses backup_entry_cloud`);
}

console.log('PASS: backup hub split into cloud/webdav/local pages verified.');
