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
  assert.equal(page.split('>Drop2Read</a>').length, 3);
  assert(page.includes('<title>Drop2Read'));
  assert(page.includes('Drop2Read</div>'));
  assert(page.includes(language === 'ru' ? 'работает из России' : 'works from Russia'));
  if (language === 'en') assert(!/[а-яё]/i.test(page));
  for (const link of ['./', 'en.html', '/releases/latest', '/stargazers']) {
    assert(page.includes(link + '"'), link);
  }
  assert(page.includes('id="stars" hidden'));
  assert(!/forks|followers|Подписчики автора|Форки/i.test(page));
  assert(page.includes('class="follow"'));
}

async function counts(payload) {
  const nodes = { stars: {} };
  const requests = [];
  const ctx = vm.createContext({
    document: { documentElement: { lang: 'en' }, getElementById: id => nodes[id] },
    setTimeout, clearTimeout, AbortController,
    fetch: async url => {
      requests.push(url);
      if (!payload) throw Error('offline');
      return { ok: !payload.error, json: async () => payload };
    }
  });
  vm.runInContext(script, ctx);
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(requests, ['https://api.github.com/repos/escapism-commits/Drop2Read']);
  return nodes.stars.hidden === false ? nodes.stars.textContent : null;
}
(async () => {
  assert.equal(await counts({stargazers_count:0}), '0');
  assert.equal(await counts({stargazers_count:9}), '9');
  assert.equal(await counts({stargazers_count:-1}), null);
  assert.equal(await counts({error:true}), null);
  assert.equal(await counts(null), null);
  console.log('PASS Landing pages and GitHub counters');
})().catch(err => { console.error(err); process.exitCode = 1; });
