// Run from the repository root with node Tests/Landing.cjs.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const read = file => fs.readFileSync('docs/' + file, 'utf8');
const script = read('github.js');
for (const [file, language] of [['index.html','ru'], ['en.html','en']]) {
  const page = read(file);
  assert(page.includes('<html lang="' + language + '">'));
  assert(page.includes('href="#faq">FAQ</a>'));
  assert.equal(page.match(/book\.epub/g)?.length, 2);
  assert(!page.includes('Книга.epub'));
  assert(page.includes(language === 'ru' ? 'работает из России' : 'works from Russia'));
  if (language === 'en') assert(!/[а-яё]/i.test(page));
  for (const link of ['./', 'en.html', 'Send-to-Kindle-1.10.0.dmg', '/stargazers', '/forks', '?tab=followers']) {
    assert(page.includes(link + '"'), link);
  }
  for (const key of ['stars','forks','followers']) assert(page.includes('id="' + key + '" hidden'));
}

async function counts(repo, author) {
  const nodes = { stars: {}, forks: {}, followers: {} };
  const ctx = vm.createContext({
    document: { documentElement: { lang: 'en' }, getElementById: id => nodes[id] },
    setTimeout, clearTimeout, AbortController,
    fetch: async url => {
      const payload = url.includes('/repos/') ? repo : author;
      if (!payload) throw Error('offline');
      return { ok: !payload.error, json: async () => payload };
    }
  });
  vm.runInContext(script, ctx);
  await new Promise(resolve => setImmediate(resolve));
  return Object.values(nodes).map(n => n.hidden === false ? n.textContent : null);
}
(async () => {
  assert.deepEqual(await counts({stargazers_count:0, forks_count:2}, {followers:5}), ['0','2','5']);
  assert.deepEqual(await counts({error:true}, {followers:3}), [null,null,'3']);
  assert.deepEqual(await counts({stargazers_count:9, forks_count:-1}, null), ['9',null,null]);
  assert.deepEqual(await counts(null, null), [null,null,null]);
  console.log('PASS Landing pages and GitHub counters');
})().catch(err => { console.error(err); process.exitCode = 1; });
