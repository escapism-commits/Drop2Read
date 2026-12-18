// gh api --paginate --slurp supplies one array of releases per page.
function countDownloads(pages) {
  let total = 0;
  for (const releases of pages) {
    for (const release of releases) {
      if (release.draft) continue;
      for (const asset of release.assets) {
        if (!/\.dmg$/i.test(asset.name)) continue;
        if (!Number.isSafeInteger(asset.download_count) || asset.download_count < 0) {
          throw new Error('Invalid DMG download count');
        }
        total += asset.download_count;
      }
    }
  }
  return total;
}

module.exports = countDownloads;
if (require.main === module) {
  const pages = JSON.parse(require('node:fs').readFileSync(0, 'utf8'));
  console.log(JSON.stringify({ downloads: countDownloads(pages) }));
}
