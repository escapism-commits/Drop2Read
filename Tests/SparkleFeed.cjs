const assert = require('node:assert/strict');
const fs = require('node:fs');
const crypto = require('node:crypto');
const verify = require('../Packaging/verify-feed.cjs');
const key = fs.readFileSync('Packaging/Sparkle.pub', 'utf8');
if (fs.existsSync('docs/appcast.xml')) verify(fs.readFileSync('docs/appcast.xml'), key);

const pair = crypto.generateKeyPairSync('ed25519');
const publicKey = pair.publicKey.export({ format: 'der', type: 'spki' }).subarray(-32).toString('base64');
const release = { tag_name: 'v1.13.0', assets: [{ name: 'Drop2Read-1.13.0-226.dmg', size: 1024 }] };
const xml = Buffer.from('<sparkle:bundleIdentifier>local.sendtokindle</sparkle:bundleIdentifier>' +
  '<sparkle:version>226</sparkle:version><sparkle:shortVersionString>1.13.0</sparkle:shortVersionString>' +
  '<enclosure url="https://github.com/escapism-commits/Drop2Read/releases/download/v1.13.0/Drop2Read-1.13.0-226.dmg" length="1024"/>');
const sig = crypto.sign(null, xml, pair.privateKey).toString('base64');
const data = Buffer.concat([xml, Buffer.from('<!-- sparkle-signatures:\nedSignature: '+sig+'\nlength: '+xml.length+'\n-->\n')]);
verify(data, publicKey, release);
assert.throws(() => verify(data, key, release));
for (const bad of [{draft:true}, {prerelease:true}, {tag_name:'v1.14.0'}, {assets:[]}]) {
  assert.throws(() => verify(data, publicKey, {...release,...bad}));
}
data[1] ^= 1;
assert.throws(() => verify(data, publicKey, release));
console.log('PASS Sparkle feed signature and release checks');
