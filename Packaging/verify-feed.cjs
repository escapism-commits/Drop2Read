// Verify the exact bytes Sparkle signs. Do not reformat signed XML.
const fs = require('node:fs');
const crypto = require('node:crypto');
const assert = require('node:assert/strict');

function verifyFeed(bytes, key, release, installer) {
  const end = bytes.indexOf('<!-- sparkle-signatures:');
  assert(end > 0, 'Missing signed feed');
  const trailer = bytes.subarray(end).toString().match(/^<!-- sparkle-signatures:\nedSignature: ([A-Za-z0-9+/=]+)\nlength: (\d+)\n-->\s*$/);
  assert(trailer && Number(trailer[2]) === end, 'Invalid Sparkle trailer');
  const xml = bytes.subarray(0, end);
  const publicKey = crypto.createPublicKey({ format: 'der', type: 'spki', key: Buffer.concat([
    Buffer.from('302a300506032b6570032100', 'hex'), Buffer.from(key, 'base64')
  ]) });
  assert(crypto.verify(null, xml, publicKey, Buffer.from(trailer[1], 'base64')), 'Invalid appcast signature');
  const text = xml.toString();
  assert(text.includes('<sparkle:bundleIdentifier>local.sendtokindle</sparkle:bundleIdentifier>'));
  if (!release) return;
  assert(!release.draft && !release.prerelease && /^v\d+\.\d+\.\d+$/.test(release.tag_name));
  const version = release.tag_name.slice(1);
  const build = text.match(/<sparkle:version>(\d+)<\/sparkle:version>/)?.[1];
  assert(build && text.includes('<sparkle:shortVersionString>' + version + '</sparkle:shortVersionString>'));
  const name = 'Drop2Read-' + version + '-' + build + '.dmg';
  const dmg = release.assets.find(asset => asset.name === name);
  assert(dmg && dmg.size > 0, 'Missing release DMG');
  const url = 'https://github.com/escapism-commits/Drop2Read/releases/download/' + release.tag_name + '/' + name;
  assert(text.includes('url="' + url + '"') && text.includes('length="' + dmg.size + '"'));
  if (installer) {
    const signature = text.match(/sparkle:edSignature="([A-Za-z0-9+/=]+)"/)?.[1];
    assert(signature && installer.length === dmg.size &&
      crypto.verify(null, installer, publicKey, Buffer.from(signature, 'base64')), 'Invalid installer signature');
  }
  return dmg;
}
if (require.main === module) {
  const [, , feed, metadata] = process.argv;
  verifyFeed(fs.readFileSync(feed), fs.readFileSync('Packaging/Sparkle.pub', 'utf8'),
    metadata && JSON.parse(fs.readFileSync(metadata, 'utf8')));
}
module.exports = verifyFeed;
