const assert = require('node:assert/strict');
const fs = require('node:fs');
const crypto = require('node:crypto');
const verify = require('../Packaging/verify-feed.cjs');
const key = fs.readFileSync('Packaging/Sparkle.pub', 'utf8');
if (fs.existsSync('docs/appcast.xml')) verify(fs.readFileSync('docs/appcast.xml'), key);

const pair = crypto.generateKeyPairSync('ed25519');
const publicKey = pair.publicKey.export({ format: 'der', type: 'spki' }).subarray(-32).toString('base64');
const stableDownload = require('../Packaging/stable-download.cjs');
const installer = Buffer.alloc(1024, 42);
const installerSig = crypto.sign(null, installer, pair.privateKey).toString('base64');
const digest = 'sha256:' + crypto.createHash('sha256').update(installer).digest('hex');
const release = { tag_name: 'v1.13.0', assets: [{ name: 'Drop2Read-1.13.0-226.dmg', size: installer.length, digest }, { name: 'appcast.xml' }] };
const xml = Buffer.from('<sparkle:bundleIdentifier>local.sendtokindle</sparkle:bundleIdentifier>' +
  '<sparkle:version>226</sparkle:version><sparkle:shortVersionString>1.13.0</sparkle:shortVersionString>' +
  '<enclosure url="https://github.com/escapism-commits/Drop2Read/releases/download/v1.13.0/Drop2Read-1.13.0-226.dmg" length="1024" sparkle:edSignature="'+installerSig+'"/>');
const sig = crypto.sign(null, xml, pair.privateKey).toString('base64');
const data = Buffer.concat([xml, Buffer.from('<!-- sparkle-signatures:\nedSignature: '+sig+'\nlength: '+xml.length+'\n-->\n')]);
verify(data, publicKey, release);
assert.throws(() => verify(data, key, release));
for (const bad of [{draft:true}, {prerelease:true}, {tag_name:'v1.14.0'}, {assets:[]}]) {
  assert.throws(() => verify(data, publicKey, {...release,...bad}));
}
const original = release.assets[0];
const alias = { ...original, name: 'Drop2Read.dmg' };
const download = asset => asset === original ? installer : data;
assert.deepEqual(stableDownload(release, publicKey, download), installer);
const copied = { ...release, assets: [alias, ...release.assets] };
assert.equal(stableDownload(copied, publicKey, asset => {
  assert.equal(asset.name, 'appcast.xml'); // A retry must not fetch or count the DMG again.
  return data;
}), null);
assert.throws(() => stableDownload({ ...release, assets: [{ ...alias, size: 1 }, ...release.assets] },
  publicKey, download), /differs/);
assert.throws(() => stableDownload(release, publicKey,
  asset => asset === original ? Buffer.alloc(installer.length) : data), /Invalid installer signature/);
assert.throws(() => stableDownload({ ...release, prerelease: true }, publicKey, download));
assert.throws(() => stableDownload({ ...release, draft: true }, publicKey, download));
assert.throws(() => stableDownload({ ...release, assets: [alias, release.assets[1]] },
  publicKey, download), /Missing release DMG/);
console.log('PASS Stable download, matching copy, conflicting copy, tampering and missing original');
data[1] ^= 1;
assert.throws(() => verify(data, publicKey, release));
console.log('PASS Sparkle feed signature and release checks');
