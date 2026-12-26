// Keep Sparkle's versioned download intact. Never overwrite an existing asset.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { execFileSync } = require('node:child_process');
const verifyFeed = require('./verify-feed.cjs');

const name = 'Drop2Read.dmg';

function stableDownload(release, key, download) {
  const feed = download(release.assets.find(a => a.name === 'appcast.xml'));
  const original = verifyFeed(feed, key, release);
  assert(/^sha256:[a-f0-9]{64}$/.test(original.digest), 'Missing installer digest');
  const existing = release.assets.find(a => a.name === name);
  if (existing) {
    assert(existing.digest === original.digest && existing.size === original.size,
      'Existing Drop2Read.dmg differs from the versioned installer');
    return null;
  }
  const bytes = download(original);
  verifyFeed(feed, key, release, bytes);
  assert.equal('sha256:' + crypto.createHash('sha256').update(bytes).digest('hex'), original.digest);
  return bytes;
}

module.exports = stableDownload;
if (require.main === module) {
  const repo = process.env.GITHUB_REPOSITORY;
  const base = 'repos/' + repo + '/releases';
  const gh = (...args) => execFileSync('gh', args, { maxBuffer: 128 * 1024 * 1024 });
  const release = JSON.parse(gh('api', base + '/latest'));
  const bytes = stableDownload(release, fs.readFileSync('Packaging/Sparkle.pub', 'utf8'), asset => {
    assert(asset && Number.isSafeInteger(asset.id), 'Missing release asset');
    return gh('api', base + '/assets/' + asset.id, '-H', 'Accept: application/octet-stream');
  });
  if (bytes) {
    const file = path.join(process.env.RUNNER_TEMP, name);
    fs.writeFileSync(file, bytes, { flag: 'wx' });
    gh('release', 'upload', release.tag_name, file, '--repo', repo);
    console.log('Published', name, release.tag_name);
  } else {
    console.log('Already verified', name, release.tag_name);
  }
}
