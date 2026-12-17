// Run from the repository root with node Tests/Landing.cjs.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const read = file => fs.readFileSync('docs/' + file, 'utf8');
const script = read('github.js');
const css = read('style.css');
assert(css.includes('.hero{padding-block:32px 16px}'));
assert.match(css, /\.wrap\{width:min\(1120px,88%\);margin:auto\}/);
assert.match(css, /\.faq \.wrap\{[^}]*grid-template-columns:repeat\(3,1fr\)/);
assert.match(css, /\.faq \.wrap>div\{grid-column:2\/-1\}/);
for (const layer of ['distance', 'forest']) {
  assert(css.includes('hills.svg?v=3#' + layer));
  assert(read('hills.svg').includes('id="' + layer + '"'));
}
assert(css.includes('--landscape-lift:15px'));
assert(css.includes('#distance) center bottom var(--landscape-lift)'));
assert(css.includes('translateY(calc(-1 * var(--landscape-lift)))'));
assert(css.includes('translateY(calc(-1 * var(--landscape-lift) - 12px))'));
assert(/@media\(prefers-reduced-motion:no-preference\)[^]*animation-timeline:--hero/.test(css));
assert(css.includes('animation-name:hills-drift'));
assert(css.includes('animation-range:exit-crossing 0% exit-crossing 60%'));
assert.match(css, /@media\(min-width:1024px\)\s*\{\s*\.top::before,\.top::after\{animation-range:exit-crossing 0% exit-crossing 50%/);
assert(css.includes('.langs a:not([aria-current]):hover'));
const highlight = css.match(/\.menu \.selected\s*\{([^}]*)\}/)[1];
assert.match(highlight, /background:#d8e5c9;color:#304f34/, 'Finder illustration uses a light highlight with dark text');
assert(css.includes('grid-template-rows:subgrid'));
assert(css.includes('font-size:clamp(40px,4.2vw,52px)'));
assert(/li p,details p\{[^}]*font-weight:350/.test(css));
assert(css.includes('.steps-heading a{font-size:var(--text-link);'));
assert(css.includes('bottom:var(--guide-lift)'));
assert(css.includes('text-underline-offset:var(--underline-offset)'));
assert(css.includes('nav,.links{gap:28px;font-size:var(--text-link)'));
assert(css.includes('li+li{margin-top:24px}'));
assert(!css.includes('padding-block:50px 132px'));
assert(css.includes('.steps,.faq{padding:var(--section-space) 0}'));
const navStyle = css.match(/header nav\s*\{([^}]*)\}/)[1];
assert.match(navStyle, /font-weight:\s*400\b/, 'Header links use regular weight');
for (const [file, language] of [['index.html','ru'], ['en.html','en']]) {
  const html = read(file);
  const page = html.replaceAll('&nbsp;', ' ');
  assert(html.includes(language === 'ru' ? '18&nbsp;МБ' : 'for&nbsp;macOS.'));
  assert(html.includes(language === 'ru' ? '25&nbsp;файлов' : '18&nbsp;MB'));
  assert(page.includes('<html lang="' + language + '">'));
  assert(page.includes('href="#faq">FAQ</a>'));
  for (const [anchor, href] of page.matchAll(/<a [^>]*href="([^"]+)"[^>]*>/g)) {
    if (href.startsWith('https://')) {
      assert(anchor.includes('target="_blank"') && anchor.includes('rel="noopener"'), href);
    } else if (href.startsWith('#') || href === './' || href === 'en.html') {
      assert(!anchor.includes('target="_blank"'), href);
    }
  }
  assert(!page.includes('region-badge'));
  const subtitle = language === 'ru'
    ? 'Аналог Send to Kindle для macOS.<br>Работает в России.'
    : 'An alternative to Send to Kindle for macOS.<br>Works in Russia.';
  assert(page.includes('<p>' + subtitle + '</p>'));
  assert.equal(page.match(/book\.epub/g)?.length, 2);
  assert(!page.includes('Книга.epub'));
  assert.equal(page.split('>Drop2Read</a>').length, 3);
  const url = 'https://escapism-commits.github.io/Drop2Read/' + (language === 'ru' ? '' : 'en.html');
  const titles = [...html.matchAll(/<title>([^<]+)<\/title>/g)];
  const descriptions = [...html.matchAll(/<meta name="description" content="([^"]+)">/g)];
  assert.equal(titles.length, 1);
  assert.equal(descriptions.length, 1);
  assert.match(titles[0][1], /^Drop2Read .*Kindle.*Mac/);
  assert.match(descriptions[0][1], /Finder/);
  assert(html.includes('<link rel="canonical" href="' + url + '">'));
  assert(html.includes('<link rel="alternate" hreflang="' + language + '" href="' + url + '">'));
  const command = language === 'ru' ? 'Отправить в Kindle' : 'Send to Kindle';
  assert(page.match(/role="img" aria-label="([^"]+)"/)[1].includes(command));
  assert(page.includes('<div class="selected">' + command + '</div>'));
  assert(page.includes(language === 'ru' ? 'работает из России' : 'works from Russia'));
  if (language === 'en') assert(!/[а-яё]/i.test(page));
  for (const link of ['./', 'en.html']) {
    assert(page.includes(link + '"'), link);
  }
  assert(page.includes('<small>macOS 15+</small>'));
  assert(/<details><summary>[^<]+<\/summary><p>[^<]*Apple Silicon[^<]*Intel[^<]*macOS 15/.test(page));
  assert(/<div class="download-block"><a class="cta"[^]*?<\/a>\s*<small>macOS[^<]*<\/small><\/div>/.test(page));
  const steps = page.split('<ol>')[1].split('</ol>')[0];
  assert(!steps.includes('<a '));
  const extension = language === 'ru' ? 'Включи расширение Finder' : 'Enable the Finder extension';
  assert(steps.split('<li>')[2].startsWith('<h3>' + extension + '</h3>'));
  const approvedList = language === 'ru'
    ? 'списке разрешённых адресов твоего аккаунта Amazon'
    : 'approved sender list in your Amazon account';
  const amazon = 'https://www.amazon.com/hz/mycd/preferences/myx#/home/settings';
  assert(steps.includes(approvedList + '.</p>'));
  assert(!steps.includes('<details'));
  const setup = language === 'ru'
    ? ['Открыть настройки', 'Источники файлов', 'Включи Drop2Read.</p>', 'Введи адрес Kindle', 'Почты']
    : ['Open Settings', 'File Providers', 'Enable Drop2Read.</p>', 'Enter your Kindle', 'Apple Mail'];
  let position = -1;
  for (const label of setup) {
    position = steps.indexOf(label, position + 1);
    assert(position >= 0, label);
  }
  const faq = page.split('id="faq"')[1].split('</section>')[0];
  assert.doesNotMatch(faq, /<details\b[^>]*\sopen(?=[\s=>])/i, language + ' FAQ must start collapsed');
  const launch = faq.split('<details id="launch"')[1]?.split('</details>')[0];
  assert(launch?.includes('https://support.apple.com/'));
  assert(faq.includes('href="' + amazon + '" target="_blank" rel="noopener"'));
  const questions = [...faq.matchAll(/<summary>([^<]+)<\/summary>/g)].map(m => m[1]);
  const order = language === 'ru'
    ? ['Как работает', 'На каких Mac', 'Что делать, если Mac', 'Где найти адрес', 'Как добавить адрес отправителя', 'Что делать, если настройки Amazon', 'Как отправить первую книгу']
    : ['How does', 'Which Macs', 'What if my Mac', 'Where do I find', 'How do I approve', 'What if the Amazon', 'How do I send'];
  order.forEach((prefix, i) => assert(questions[i]?.startsWith(prefix), prefix));
  const approval = faq.split('<details id="approve-sender">')[1]?.split('</details>')[0];
  assert(approval?.includes(amazon) && approval.includes('Approved Personal Document Email List'));
  assert(approval.includes('Add a new e-mail address') && approval.includes('Add Address'));
  const help = faq.split('<details id="amazon-help">')[1]?.split('</details>')[0];
  assert(help && help.includes('Personal Document Settings') && help.includes('Approved Personal Document Email List'));
  assert(help.includes('href="https://digprjsurvey.amazon.com/csad/help/node/GX9XLEVV8G4DB28H" target="_blank" rel="noopener"'));
  assert(faq.includes(command));
  assert(faq.includes(language === 'ru' ? 'Адрес разрешён, отправить' : 'Sender approved, send'));
  const nav = page.split('<nav')[1].split('</nav>')[0];
  const start = language === 'ru' ? 'Как начать' : 'Get started';
  assert(nav.includes('href="#start">' + start + '</a>'));
  const heading = page.split('id="start">')[1].split('<ol>')[0];
  assert(heading.includes('<h2>' + start + '</h2>'));
  assert(heading.indexOf('/GUIDE.md') > heading.indexOf('</h2>'));
  assert.equal(page.split('/GUIDE.md').length, 2);
  assert(nav.includes('>GitHub ↗</a>'));
  const support = language === 'ru' ? 'Поддержать на Boosty ↗' : 'Support on Boosty ↗';
  assert(nav.replace(/<\/?span>/g, '').includes('>' + support + '</a>'));
  assert(nav.includes('href="https://boosty.to/its_too_much/donate" target="_blank" rel="noopener"'));
  assert(!page.includes('/stargazers') && !page.includes('id="stars"'));
  assert(!page.includes('github.js'));
  const installer = 'https://github.com/escapism-commits/Drop2Read/releases/download/v1.12.1/Drop2Read-1.12.1-224.dmg';
  assert(page.includes('class="cta" href="' + installer + '"'));
  assert(!nav.includes(installer));
  assert(page.split('<footer ')[1].includes('/releases/tag/v1.12.1'));
  assert(page.includes((language === 'ru' ? 'Версия ' : 'Version ') + '1.12.1</a>'));
  assert(!/forks|followers|Подписчики автора|Форки/i.test(page));
  const footer = page.split('<footer ')[1];
  assert(!page.includes('href="https://github.com/escapism-commits"'));
  assert(!page.includes('@escapism-commits'));
  assert(footer.includes('href="https://boosty.to/its_too_much/donate"'));
  const disclaimer = language === 'ru'
    ? 'Сделано в свободное от чтения время.<br>Независимый проект, не связанный с Amazon.'
    : 'Made between chapters.<br>An independent project, not affiliated with Amazon.';
  assert(footer.includes('<div class="fine">' + disclaimer + '</div>'));
  assert(!page.includes('<aside class="github"'));
  assert.equal(footer.split('GitHub ↗').length, 2);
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
