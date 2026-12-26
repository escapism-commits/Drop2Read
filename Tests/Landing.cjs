// Run from the repository root with node Tests/Landing.cjs.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const read = file => fs.readFileSync('docs/' + file, 'utf8');
const script = read('github.js');
const css = read('style.css');
assert.deepEqual(css.match(/--section-space:[^;}]+/g), ['--section-space:64px']);
assert.doesNotMatch(css, /(?:\.steps|\.faq|#start|#faq)\{[^}]*padding-(?:top|bottom):/);
assert(css.includes('#flight[width]{display:block}'));
assert(css.includes('.hero{padding-block:32px 16px}'));
assert.match(css, /\.wrap\{width:min\(1120px,88%\);margin:auto\}/);
assert.match(css, /\.faq \.wrap\{[^}]*grid-template-columns:repeat\(3,1fr\)/);
assert.match(css, /\.faq \.wrap>div\{grid-column:2\/-1\}/);
const layers = { distance: 54, ridge: 39, treeline: 25.5, woods: 12, pines: -3, forest: -12 };
for (const [layer, drift] of Object.entries(layers)) {
  assert(css.includes('hills.svg?v=4#' + layer + ');--drift:' + drift + 'px'));
  assert(read('hills.svg').includes('#' + layer + ':target ~ .' + layer));
  assert(read('hills.svg').includes('class="layer ' + layer + '"'));
}
for (const page of ['index.html', 'en/index.html']) {
  const html = read(page);
  assert(html.includes('<img src="' + (page.startsWith('en/') ? '../' : '') + 'hills.svg?v=3" alt="">'));
  assert(html.includes(Object.keys(layers).map(n => '<div class="' + n + '"></div>').join('\n  ')));
}
const hills = read('hills.svg');
assert(hills.includes('#distance:target ~ .distance .reader-hill { display:none }'));
const contour = hills.match(/class="hero-hill"[^>]+d="M0 172([^"]+)V380H0Z"/)[1];
let lastX = 0, slope;
for (const part of contour.split('C').slice(1)) {
  const [a,b,c,d,x,y] = part.split(' ').map(Number);
  assert(lastX < a && a < c && c < x, 'Hills always advance horizontally');
  if (slope) assert.equal((b-slope.y)*(lastX-slope.c), (a-lastX)*(slope.y-slope.d));
  slope = {c,d,y};
  lastX = x;
}
assert.equal(lastX, 1600);
assert(css.includes('--landscape-lift:15px'));
assert(css.includes('center bottom var(--landscape-lift)'));
assert(css.includes('--origin:calc(-1 * var(--landscape-lift))'));
assert(css.includes('view-timeline-name:--hero;view-timeline-inset:0'));
assert.match(css, /@media\(prefers-reduced-motion:no-preference\)[\s\S]*landscape-scroll auto cubic-bezier\([^)]+,1\) both;[\s\S]*animation-timeline:--hero;[\s\S]*exit-crossing 96%/);
assert(css.includes('landscape-scroll auto cubic-bezier(.35,.39,.68,1) both'), 'Original foreground easing');
assert.match(css, /\.landscape>:is\(\.distance,\.ridge,\.treeline,\.woods\)\{\s*animation-timing-function:cubic-bezier\(\.24,\.56,\.58,1\)/, 'Only the four distant layers accelerate early');
assert(css.includes('border-bottom:32px solid transparent'));
for (const page of ['index.html', 'en/index.html']) {
  assert.match(read(page), /<svg id="flight" aria-hidden="true"/);
  assert.match(read(page), /<script src="(?:\.\.\/)?flight\.js\?v=5" defer>/);
}
const flight = read('flight.js');
new vm.Script(flight);
assert.match(flight, /prefers-reduced-motion/);
assert.match(flight, /requestAnimationFrame/);

// Sample the production scroll handler, including the reverse pass.
for (const page of ['index.html', 'en/index.html']) {
  assert.match(read(page), /<section class="faq" id="faq">\s*<svg id="flight"/);
  assert.equal(read(page).split('id="flight"').length, 2);
  assert.match(read(page), /<path id="route"\s*\/>/);
  assert.doesNotMatch(read(page), /id="reveal"/);
}
for (const width of [320, 390, 420, 480, 660, 735, 900, 768, 1023, 1024, 1440, 2560]) {
  const events = {};
  let nextFrame, y = 740, time = 0, pageY = 0;
  function tick(ms = 16) {
    const update = nextFrame;
    nextFrame = null;
    time += ms;
    update?.(time);
  }
  function settle() {
    for (let i = 0; nextFrame && i < 80; i++) tick();
    assert.equal(nextFrame, null, 'Animation stops once caught up');
  }
  const current = () => Number(plane.transform.split('(')[1].split(' ')[0]);
  const motion = { matches: false, addEventListener: (_, fn) => { events.motion = fn; } };
  const element = () => ({ setAttribute(key, value) { this[key] = value; } });
  const route = Object.assign(element(), {
    getTotalLength() { assert.equal(this.d.split('C').length, 16); return width + 240; },
    getPointAtLength: x => ({ x, y: 0 })
  });
  const plane = element();
  const parts = { '#plane': plane, '#route': route };
  const svg = { ...element(), style: {}, querySelector: key => parts[key],
    getBoundingClientRect: () => ({ top: y - 80, height: 160 }) };
  const margin = Math.max(width * .06, (width - 1120) / 2);
  const steps = { getBoundingClientRect: () => ({ left: margin, right: width - margin }) };
  vm.runInNewContext(flight, {
    get scrollY() { return pageY; },
    scrollTo({top, behavior}) { assert.equal(behavior, 'instant'); pageY = Math.round(top); },
    cancelAnimationFrame() { nextFrame = null; },
    innerHeight: 800, document: { documentElement: { clientWidth: width, scrollHeight: 2000 }, querySelector: key => key === "#start ol" ? steps : svg },
    matchMedia: () => motion, addEventListener(type, fn) { events[type] = fn; },
    requestAnimationFrame(fn) { nextFrame = fn; return 1; }
  });
  assert.equal(svg.width, width);
  const curves = route.d.split('C').slice(1).map(s => s.trim().split(/\s+/).map(Number));
  const k = Math.min(.78, width / 580 + .08);
  // The loop reaches 44 units above center. Allow 45 more for the rotated nose.
  assert(44*k + 45*(.8*k) <= 64, 'Plane fits between the two sections');
  const [crest, trough] = curves;
  const lift = 20*k - crest[5];
  const waveHeight = lift / k;
  assert(waveHeight >= 21 && waveHeight <= 42);
  if (width <= 420) assert(waveHeight <= 23, 'Low phone crest');
  if (width >= 1024) assert(waveHeight >= 40, 'Low desktop crest');
  assert.equal(trough[5], 40*k);
  const riseCurvature = lift / (crest[4] - crest[2])**2;
  const fallCurvature = (trough[5] - crest[5]) / (trough[0] - crest[4])**2;
  assert(Math.abs(riseCurvature - fallCurvature) < 1e-8, 'Smooth crest');
  const apex = curves[7].slice(-2);
  assert(apex[0] > width / 2 && apex[0] < width * .65 && apex[1] <= -43*k);
  assert(curves[4][4] - curves[10][4] > 64*k, 'Wider loop');
  const originalStart = margin + 45 * (.8 * k);
  const originalSpan = width - 2 * originalStart;
  const start = Number(route.d.split(' ')[1]);
  const end = curves.at(-1)[4];
  const ratio = width >= 1024 ? .85 * .85 : 1;
  assert(Math.abs(end - start - originalSpan * ratio) < 1e-6, 'Desktop trims 15% twice, mobile keeps the full route');
  assert(Math.abs(start + end - width) < 1e-6, 'Symmetric trim');
  const axis = originalStart + originalSpan * .56;
  assert(Math.abs(apex[0] - axis) < 1e-6, 'Original loop axis');
  const right = axis + 16 * Math.PI * k;
  const handle = Math.min((end - right) * .48, 68 * k * Math.sqrt(2 * 56 / (3 * 36)));
  const exit = [right, 32*k, right+handle, 32*k, right+(end-right)*.62, -24*k, end, -24*k];
  const actual = [...curves.at(-2).slice(-2), ...curves.at(-1)];
  assert(exit.every((value,i) => Math.abs(value-actual[i]) < 1e-6), 'Fit the exit arc to the step columns');
  assert.equal(curves.filter((c,i) => i && c[4] < curves[i-1][4] &&
    (i === 1 || curves[i-1][4] >= curves[i-2][4])).length, 1);
  for (let i = 1; i < curves.length; i++) {
    const [, , ax, ay, x, y] = curves[i-1];
    const [bx, by] = curves[i];
    assert(Math.abs((x-ax)*(by-y) - (y-ay)*(bx-x)) < 1e-6, 'Continuous tangent');
    assert((x-ax)*(bx-x) + (y-ay)*(by-y) > 0);
  }
  function scrollTo(top) {
    y = top;
    events.scroll();
    settle();
    const pos = Number(plane.transform.split('(')[1].split(' ')[0]);
    const end = Math.max(0, pos - 28 * (.8 * k));
    const begin = Math.max(0, end - 300 * (.8 * k));
    const expected = [];
    for (let mark = 0; mark < end; mark += 9) {
      if (mark + 3 > begin) expected.push([Math.max(mark, begin), Math.min(mark + 3, end)]);
    }
    const painted = [];
    if (route.visibility === 'visible') {
      const pattern = route['stroke-dasharray'].split(' ').map(Number);
      let cursor = -route['stroke-dashoffset'];
      for (let i = 0; i < pattern.length; i += 2) {
        painted.push([cursor, cursor + pattern[i]]);
        cursor += pattern[i] + pattern[i+1];
      }
      assert(pattern.at(-1) > route.getTotalLength(), 'No repeated dashes past the active trail');
    }
    assert.equal(painted.length, expected.length);
    painted.forEach((dash, i) => dash.forEach((value, j) =>
      assert(Math.abs(value - expected[i][j]) < 1e-6, 'Dashes stay on the active branch and keep their phase')));
    return [plane.transform, painted];
  }
  const sample = y => Number(scrollTo(y)[0].split('(')[1].split(' ')[0]);
  const startPos = sample(768);
  assert.equal(svg.style.opacity, 0);
  assert.equal(startPos, 0);
  const total = route.getTotalLength();
  for (let delta = 8; delta <= 736; delta += 8) {
    const distance = sample(768 - delta);
    assert(Math.abs(distance - total * delta / 736) < 1e-6, 'Uniform arc length per scroll step');
  }
  assert.equal(svg.style.opacity, 0);
  const positions = Array.from({ length: 141 }, (_, i) => 750 - 5*i);
  const forward = positions.map(scrollTo);
  assert.equal(new Set(forward.map(([pose]) => pose)).size, positions.length);
  assert.deepEqual(positions.reverse().map(scrollTo), forward.reverse());
  const before = current();
  y = 200;
  events.scroll();
  tick();
  const during = current();
  assert(during > before && during < total * 568 / 736, 'Smooth a jump in scroll position');
  y = 750;
  events.scroll();
  tick();
  assert(current() < during && current() > before, 'Reverse during the glide');
  settle();
  assert.equal(current(), before);

  function wheel(deltaY, extra = {}) {
    let prevented = false;
    events.wheel({deltaY, deltaMode: 0, cancelable: true, preventDefault() { prevented = true; }, ...extra});
    return prevented;
  }
  assert(wheel(100));
  tick();
  assert(pageY > 0 && pageY < 100);
  assert(wheel(100));
  settle();
  assert.equal(pageY, 200);
  assert(wheel(-3, {deltaMode: 1}));
  tick();
  const interrupted = pageY;
  events.pointerdown();
  settle();
  assert.equal(pageY, interrupted);
  // Trackpad input must keep native scrolling even during an existing wheel glide.
  assert(wheel(100));
  tick();
  const nativeStart = pageY;
  for (const delta of [3.75, 12, -1.5, -24]) assert(!wheel(delta));
  settle();
  assert.equal(pageY, nativeStart, 'No remaining glide fights native trackpad input');
  assert(!wheel(1, {deltaMode: 2}));
  assert(!wheel(100, {ctrlKey: true}));
  assert(!wheel(100, {deltaX: 2}));
  assert(!wheel(100, {cancelable: false}));
  assert(wheel(120));
  motion.matches = true;
  events.motion();
  assert.equal(nextFrame, null);
  assert(!wheel(100));
  assert.deepEqual(scrollTo(200), scrollTo(600));
}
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
assert(css.includes('.brand{gap:10px;font-size:var(--text-lead);font-weight:650;letter-spacing:-.6px}'));
assert(css.includes('header .brand,footer .brand{font-size:var(--text-body)}'));
const navStyle = css.match(/header nav\s*\{([^}]*)\}/)[1];
assert.match(navStyle, /font-weight:\s*400\b/, 'Header links use regular weight');
for (const [file, language] of [['index.html','ru'], ['en/index.html','en']]) {
  const html = read(file);
  assert.equal((html.match(/class="brand"/g) || []).length, 2);
  const page = html.replaceAll('&nbsp;', ' ');
  assert(html.includes(language === 'ru' ? '18&nbsp;МБ' : 'for&nbsp;macOS.'));
  assert(html.includes(language === 'ru' ? '25&nbsp;файлов' : '18&nbsp;MB'));
  assert(page.includes('<html lang="' + language + '">'));
  assert(page.includes('href="#faq">FAQ</a>'));
  for (const [anchor, href] of page.matchAll(/<a [^>]*href="([^"]+)"[^>]*>/g)) {
    if (href.startsWith('https://')) {
      assert(anchor.includes('target="_blank"') && anchor.includes('rel="noopener"'), href);
    } else if (href.startsWith('#') || href === './' || href === 'en/' || href === '../') {
      assert(!anchor.includes('target="_blank"'), href);
    }
  }
  assert(!page.includes('region-badge'));
  const subtitle = language === 'ru'
    ? 'Быстрая альтернатива Send to Kindle для macOS.<br>0,1 секунды'
    : 'A fast alternative to Send to Kindle for macOS.<br>0.1 seconds';
  assert(page.includes('<p>' + subtitle + '<sup><a href="#timing"'));
  assert(page.includes('</sup>' + (language === 'ru' ? ' до уютного вечера.' : ' to a cozy evening.') + '</p>'));
  assert.match(page.split('<footer ')[1], /<small id="timing">[^<]*Finder[^<]*0[.,]1[^<]*Drop2Read[^<]*4[.,]7[^<]*Send to Kindle/);
  assert.equal(page.match(/book\.epub/g)?.length, 2);
  assert(!page.includes('Книга.epub'));
  assert.equal(page.split('>Drop2Read</a>').length, 3);
  const url = 'https://drop2read.ru/' + (language === 'ru' ? '' : 'en/');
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
  if (language === 'en') assert(!/[а-яё]/i.test(page));
  for (const link of (language === 'ru' ? ['./','en/'] : ['../','./'])) {
    assert(page.includes(link + '"'), link);
  }
  assert(!page.includes('macOS 15+'));
  assert(/<details><summary>[^<]+<\/summary><p>[^<]*Apple Silicon[^<]*Intel[^<]*macOS 15/.test(page));
  assert.match(page, /<a class="cta"[^>]+><svg class="apple-icon"[^>]+aria-hidden="true"/);
  const windows = [...page.matchAll(/<button class="windows-download" type="button" disabled>(.*?)<\/button>/g)];
  assert.equal(windows.length, 1);
  assert.match(windows[0][1], /^<svg class="windows-icon"[^>]+aria-hidden="true"/);
  assert.doesNotMatch(windows[0][1], /Скачать|Download|M12 3v12/);
  assert.equal(windows[0][1].replace(/<svg.*?<\/svg>/, ''), language === 'ru'
    ? 'Версия для Windows<span>Скоро</span>' : 'Windows version<span>Coming soon</span>');
  assert.doesNotMatch(windows[0][0], /href=|onclick=|<a /);
  const steps = page.split('<ol>')[1].split('</ol>')[0];
  assert(!steps.includes('<a '));
  const headings = [...steps.matchAll(/<li><h3>([^<]+)<\/h3>/g)].map(match => match[1]);
  assert.deepEqual(headings, language === 'ru'
    ? ['Установи приложение', 'Пройди настройку', 'Отправь первую книгу']
    : ['Install the app', 'Set up the app', 'Send your first book']);
  assert(css.includes('counter-increment:i;content:counter(i)'));
  assert(!steps.includes('<details'));
  const instructions = [...steps.matchAll(/<p>([^<]+)<\/p>/g)].map(match => match[1]);
  assert.deepEqual(instructions, language === 'ru'
    ? ['Открой скачанный .dmg и перетащи Drop2Read в «Программы».', 'Запусти Drop2Read и следуй пошаговым подсказкам на экране.', 'Нажми на файл правой кнопкой мыши и выбери «Отправить в Kindle».']
    : ['Open the downloaded .dmg file and drag Drop2Read to Applications.', 'Launch Drop2Read and follow the step-by-step instructions on the screen.', 'Right-click the file and choose “Send to Kindle”.']);
  const benefits = page.split('<section class="wrap benefits"')[1].split('</section>')[0];
  assert(page.indexOf('id="start"') < page.indexOf(benefits) && page.indexOf(benefits) < page.indexOf('id="faq"'));
  assert.doesNotMatch(page.split('<main>')[1].split('<section class="wrap benefits"')[0], /Gmail/);
  assert.doesNotMatch(page, /в тестовой версии|test build/i);
  const cards = benefits.split('<div class="benefit">').slice(1);
  assert.equal(cards.length, 3);
  assert(cards[0].includes(language === 'ru' ? 'Никакой рутины' : 'No busywork'));
  assert(cards[0].includes(language === 'ru' ? 'возни с письмами' : 'the hassle of writing emails'));
  assert(cards[1].includes(language === 'ru' ? 'Всё и сразу' : 'All at once'));
  assert(cards[1].includes(language === 'ru' ? 'Загружай целые подборки за раз,' : 'Upload an entire collection in one go.'));
  assert(cards[1].includes(language === 'ru' ? 'по письмам' : 'across emails'));
  assert(cards[2].includes(language === 'ru' ? 'С удобного адреса' : 'From your preferred address'));
  assert(cards[2].includes('Gmail API') && cards[2].includes(language === 'ru' ? 'с любого другого ящика из «Почты»' : 'from any other account in Apple Mail'));
  assert.doesNotMatch(cards[2], /\bMac\b/);
  assert(benefits.includes('class="chapter-break" aria-hidden="true"'));
  const benefitsTitle = language === 'ru' ? 'Меньше действий, больше чтения' : 'Fewer clicks, more reading';
  const titleMarkup = '<h2 id="benefits-title">' + benefitsTitle + '</h2>';
  assert(benefits.includes('aria-labelledby="benefits-title"'));
  assert(benefits.indexOf('class="chapter-break"') < benefits.indexOf(titleMarkup));
  assert(benefits.indexOf(titleMarkup) < benefits.indexOf('class="benefits-grid"'));
  for (const card of cards) assert.match(card, /<h3>[^<]+<\/h3>\s*<p>[^<]+<\/p>/);
  const faq = page.split('id="faq"')[1].split('</section>')[0];
  assert.doesNotMatch(faq, /<details\b[^>]*\sopen(?=[\s=>])/i, language + ' FAQ must start collapsed');
  const externalLabels = [...html.split('id="faq"')[1].split('</section>')[0].matchAll(/<a href="https?:[^>]+>([^<]+)<\/a>/g)];
  assert.equal(externalLabels.length, 4);
  for (const [, label] of externalLabels) assert.match(label, /^[^↗]+&nbsp;↗$/);
  const launch = faq.split('<details id="launch"')[1]?.split('</details>')[0];
  assert(launch?.includes(language === 'ru' ? 'Все равно открыть' : 'Open Anyway'));
  const questions = [...faq.matchAll(/<summary>([^<]+)<\/summary>/g)].map(m => m[1]);
  const order = language === 'ru'
    ? ['Зачем нужен Drop2Read, если есть Send to Kindle?', 'Приложение бесплатное?', 'Как работает', 'Какой способ отправки выбрать — Gmail API или «Почту»?', 'На каких компьютерах работает Drop2Read?', 'Что делать, если Mac', 'Какие файлы', 'Какие данные обо мне собирает приложение?', 'Столкнулся с проблемами в настройках?']
    : ['Why use Drop2Read if I already have Send to Kindle?', 'Is the app free?', 'How does', 'Which should I use to send books — the Gmail API or Apple Mail?', 'Which computers does Drop2Read work on?', 'What if my Mac', 'Which files', 'What data does the app collect about me?', 'Having trouble with setup?'];
  order.forEach((prefix, i) => assert(questions[i]?.startsWith(prefix), prefix));
  assert.doesNotMatch(page, /#(?:approve-sender|amazon-help)\b/);
  assert(faq.includes(command));
  assert.equal(questions.length, order.length);
  assert.doesNotMatch(faq, /Адрес разрешён, отправить|Sender approved, send|delivery reports|отчётами/);
  assert(launch.includes('/releases/latest') && !/Почт|Mail|releases\/tag/.test(launch));
  const answers = faq.split('</details>');
  const channel = language === 'ru' ? 'канал в Telegram' : 'Telegram channel';
  assert(answers[8].includes('<a href="https://t.me/its_too_much" target="_blank" rel="noopener">' + channel + ' ↗</a>'));
  assert.equal(faq.split('https://t.me/its_too_much').length, 2);
  assert(!faq.includes('Finder Sync'));
  const privacyAnswer = answers[7];
  assert(privacyAnswer.includes('href="privacy/#gmail"'));
  assert(privacyAnswer.includes(language === 'ru' ? 'Читать твои письма приложение не может' : 'The app can’t read your emails'));
  assert(privacyAnswer.includes(language === 'ru' ? 'отправку писем от твоего имени' : 'send email on your behalf'));
  assert(privacyAnswer.includes(language === 'ru' ? 'Разработчик не получает доступа' : 'The developer has no access'));
  assert(privacyAnswer.includes(language === 'ru' ? 'на твоём Mac' : 'on your Mac'));
  assert(privacyAnswer.includes(language === 'ru' ? 'Подробнее в политике конфиденциальности' : 'Learn more in the Privacy Policy'));
  const comparison = [...answers[0].matchAll(/<p>([^<]+)<\/p>/g)].map(m => m[1]);
  assert.equal(comparison.length, 5);
  assert(comparison[0].includes('Finder'));
  assert(comparison[1].includes('Send to Kindle'));
  assert(comparison[2].includes(command));
  assert(comparison[2].includes(language === 'ru' ? 'отправляются в фоне' : 'in the background'));
  assert(comparison[3].includes(language === 'ru' ? 'до 25 файлов' : '25 files at a time'));
  assert.equal(comparison[4], language === 'ru' ? 'Ну и Drop2Read всё-таки симпатичнее :)' : 'And Drop2Read is prettier, too :)');
  assert.equal(answers[1].split('<p>').length, 2);
  assert.deepEqual([...answers[1].matchAll(/ <a href="([^"]+)"[^>]*>([^<]+)<\/a>/g)].map(m => m.slice(1)), [
    ['https://github.com/escapism-commits/Drop2Read/blob/main/LICENSE', 'GPLv3 ↗'],
    ['https://boosty.to/its_too_much/donate', language === 'ru' ? 'на Boosty ↗' : 'on Boosty ↗']
  ]);
  for (const answer of answers.slice(0, questions.length)) {
    const text = answer.split('</summary>')[1].replace(/<[^>]+>/g, ' ');
    assert.doesNotMatch(text, /(?<!\p{L})(я|меня|мне|мной|мой|моя|моё|мои|I|me|my|mine|myself)(?!\p{L})/iu);
  }
  const howItWorks = answers[2].split('<p>').slice(1);
  assert.equal(howItWorks.length, 3);
  assert(howItWorks[0].includes('Amazon') && howItWorks[0].includes(language === 'ru' ? 'с разрешённого адреса' : 'an approved email address'));
  assert(howItWorks[1].includes('Gmail API') && howItWorks[1].includes(language === 'ru' ? '«Почта»' : 'Apple Mail'));
  assert(howItWorks[2].includes(language === 'ru' ? 'распределяет их по нескольким' : 'across multiple emails'));
  const sendMethods = answers[3].split('<p>').slice(1);
  assert.equal(sendMethods.length, 4);
  assert(sendMethods[0].includes('Gmail API'));
  assert(sendMethods[1].includes(language === 'ru' ? '«Другая почта»' : '“Other email”'));
  assert(sendMethods[1].includes(language === 'ru' ? '«Почта» в фоновом режиме' : 'Apple Mail in the background'));
  assert(sendMethods[2].includes(language === 'ru' ? 'как отдельные книги, так и целые подборки' : 'individual books or entire collections'));
  assert(sendMethods[3].includes(language === 'ru' ? 'переключаться между ними' : 'switch between them'));
  assert(answers[4].includes(language === 'ru'
    ? '</p><p>Версии для Windows пока нет. Она в разработке.'
    : '</p><p>The Windows version is still in development and isn’t available yet.'));
  const nav = page.split('<nav')[1].split('</nav>')[0];
  const start = language === 'ru' ? 'Как начать' : 'Get started';
  assert(nav.includes('href="#start">' + start + '</a>'));
  const heading = page.split('id="start">')[1].split('<ol>')[0];
  assert(heading.includes('<h2>' + start + '</h2>'));
  const guide = language === 'ru' ? '/GUIDE.ru.md' : '/GUIDE.md';
  assert(heading.indexOf(guide) > heading.indexOf('</h2>'));
  assert.equal(page.split(guide).length, 2);
  assert(nav.includes('>GitHub ↗</a>'));
  const support = language === 'ru' ? 'Сказать спасибо ↗' : 'Say thanks ↗';
  assert(nav.includes('>' + support + '</a>'));
  assert(nav.includes('href="https://boosty.to/its_too_much/donate" target="_blank" rel="noopener"'));
  assert(!page.includes('/stargazers') && !page.includes('id="stars"'));
  assert(!page.includes('github.js'));
  const installer = 'https://github.com/escapism-commits/Drop2Read/releases/latest/download/Drop2Read.dmg';
  assert(page.includes('class="cta" href="' + installer + '"'));
  assert(!nav.includes(installer));
  const readme = fs.readFileSync(language === 'ru' ? 'README.ru.md' : 'README.md', 'utf8');
  assert(readme.includes('<a href="' + installer + '"><img src=".github/media/download-' + language + '.svg"'));
  for (const text of [readme, page]) assert.doesNotMatch(text, /releases\/download\/[^"\s]+\.dmg/);
  assert(page.split('<footer ')[1].includes('/releases/tag/v1.14.0'));
  assert(page.includes((language === 'ru' ? 'Версия ' : 'Version ') + '1.14.0</a>'));
  assert(!/forks|followers|Подписчики автора|Форки/i.test(page));
  const footer = page.split('<footer ')[1];
  assert(footer.includes('>' + support + '</a>'));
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

const landingBases = ['https://drop2read.ru/', 'https://escapism-commits.github.io/Drop2Read/'];
for (const base of landingBases) {
  for (const language of ['ru', 'en']) {
    const page = read(language === 'ru' ? 'index.html' : 'en/index.html');
    assert.equal(page.split('analytics.js?v=5"').length, 2);
    assert.doesNotMatch(page, /analytics-settings|data-allow|data-deny|id="analytics"/);
    const calls = [], scripts = [];
    let click;
    vm.runInNewContext(read('analytics.js'), {
      window: {ym: (...args) => calls.push(args)},
      location: new URL(language === 'ru' ? '.' : 'en/', base),
      document: {
        querySelector(selector) {
          if (selector === '.cookie-notice') return null;
          assert.equal(selector, 'a.cta');
          return {addEventListener(type, fn) { assert.equal(type, 'click'); click = fn; }};
        },
        documentElement: {lang:language}, createElement: () => ({}),
        head: {appendChild: s => scripts.push(s.src)}
      }
    });
    assert.deepEqual(scripts, ['https://mc.yandex.ru/metrika/tag.js?id=115199052']);
    assert.equal(calls.length, 1);
    assert.deepEqual(calls[0].slice(0,2), [115199052, 'init']);
    assert.equal(calls[0][2].webvisor, false);
    click();
    assert.deepEqual(calls[1].slice(0,3), [115199052, 'reachGoal', 'download_mac']);
    assert.equal(calls[1][3].language, language);
  }
}

for (const url of ['https://example.org/', 'http://drop2read.ru/', 'https://drop2read.ru/privacy/',
                   'https://drop2read.ru/Drop2Read/', 'https://escapism-commits.github.io/en/']) {
  vm.runInNewContext(read('analytics.js'), { location: new URL(url), document: {querySelector: () => null} });
}

const redirect = read('en.html');
assert(!redirect.includes('analytics.js'));
let destination;
vm.runInNewContext(redirect.split('<script>')[1].split('</script>')[0], {
  location: {search:'?utm_source=github', hash:'#faq', replace: url => destination = url}
});
assert.equal(destination, 'en/?utm_source=github#faq');

for (const base of landingBases) {
  const storage = new Map();
  const localStorage = {setItem: (k,v) => storage.set(k,v), getItem: k => storage.get(k)};
  for (const path of ['#exclude-visits', 'en/#faq', '']) {
    vm.runInNewContext(read('analytics.js'), {
      localStorage, location: new URL(path, base), document: {querySelector: () => null}
    }); // Any attempt to load the tag or bind the download handler fails here.
  }
  assert.equal(storage.get('drop2read.excludeVisits'), '1');
}

function visit(path, localStorage) {
  let dismiss, paused;
  const events = {};
  const listen = (type, fn) => { events[type] = fn; };
  const notice = {
    hidden: true, addEventListener: listen,
    classList: {toggle(name, on) { assert.equal(name, 'paused'); paused = on; }},
    querySelector(selector) {
      assert.equal(selector, 'button');
      return {addEventListener(type, fn) { assert.equal(type, 'click'); dismiss = fn; }};
    }
  };
  const tags = [];
  vm.runInNewContext(read('analytics.js'), {
    location: new URL(path, landingBases[0]), localStorage, window: {},
    document: {
      hidden: true, addEventListener: listen,
      removeEventListener(type) { delete events[type]; },
      querySelector(selector) {
        if (selector === '.cookie-notice') return notice;
        assert.equal(selector, 'a.cta');
        return {addEventListener() {}};
      },
      createElement: () => ({}), head: {appendChild: s => tags.push(s.src)}
    }
  });
  return {notice, dismiss, tags, events, paused};
}

{
  const storage = new Map();
  const localStorage = {setItem: (k,v) => storage.set(k,v), getItem: k => storage.get(k), removeItem: k => storage.delete(k)};
  assert(css.includes('animation:cookie-countdown 8s linear'));
  assert(css.includes('.cookie-notice:hover::after{animation-play-state:paused}'));
  assert(css.includes('.cookie-notice:is(.paused,:focus-within)::after{animation-play-state:paused}'));
  const timed = visit('/en/', localStorage);
  assert(timed.paused && !timed.notice.hidden);
  timed.events.animationend({animationName: 'unrelated'});
  assert(!timed.notice.hidden);
  timed.events.animationend({animationName: 'cookie-countdown'});
  assert(timed.notice.hidden);
  assert(!timed.events.visibilitychange);
  assert(visit('/', localStorage).notice.hidden);
  storage.clear();
  const first = visit('/', localStorage);
  assert(!first.notice.hidden);
  assert.equal(first.tags.length, 1);
  first.dismiss();
  assert(first.notice.hidden);
  assert.equal(first.tags.length, 1);
  const next = visit('/en/', localStorage);
  assert(next.notice.hidden);
  assert.equal(next.tags.length, 1);
  assert.equal(visit('/#exclude-visits', localStorage).tags.length, 0);
  assert.equal(visit('/en/', localStorage).tags.length, 0);
  assert.equal(visit('/#include-visits', localStorage).tags.length, 1);
  const blocked = () => { throw Error('Storage disabled'); };
  const privateTab = visit('/en/', {getItem:blocked, setItem:blocked});
  assert(!privateTab.notice.hidden);
  privateTab.dismiss();
  assert(privateTab.notice.hidden);
  assert.equal(privateTab.tags.length, 1);
}
console.log('PASS Cookie notice, language change, blocked storage and owner exclusion');

// Both policy pages work without JavaScript.
for (const lang of ['ru', 'en']) {
  const prefix = lang === 'ru' ? '' : 'en/';
  const path = prefix + 'privacy/';
  const base = landingBases[0];
  const page = read(path + 'index.html');
  const home = read(prefix + 'index.html');
  assert(home.split('<footer ')[1].includes('href="privacy/"'));
  assert(home.includes('href="privacy/#gmail"'));
  const notice = home.split('<aside class="cookie-notice"')[1].split('</aside>')[0];
  assert(notice.includes('hidden>'));
  assert(notice.includes('href="privacy/#cookies"'));
  assert.deepEqual([...notice.matchAll(/<button[^>]*>([^<]+)<[/]button>/g)].map(m => m[1]), [lang === 'ru' ? 'Понятно' : 'Got it']);
  for (const term of ['id="cookies"', 'id="contact"', 'id="changes"', '<code>readers.json</code>', '<code>language</code>',
                      ...(lang === 'ru' ? ['идентификатор письма', 'до решения вопроса', 'повторно запросит согласие']
                                         : ['message ID', 'until the issue is resolved', 'request consent again'])]) {
    assert(page.includes(term), path + ' missing ' + term);
  }
  assert(page.includes('<html lang="' + lang + '">'));
  assert(page.includes('<link rel="canonical" href="' + base + path + '">'));
  assert.doesNotMatch(page, /<script|analytics\.js|mc\.yandex/i);
  for (const text of ['id="gmail"', 'openid', 'email', 'gmail.send', 'Limited Use', 'local.sendtokindle.gmail',
                      'https://myaccount.google.com/connections', 'id="delete"', 'id="reset"', 'https://t.me/its_too_much']) {
    assert(page.includes(text), path + ' missing ' + text);
  }
  for (const [, target, href] of page.matchAll(/<a lang="(ru|en)" hreflang="\1" href="([^"]+)"/g)) {
    assert.equal(new URL(href, base + path).href, base + (target === 'en' ? 'en/' : '') + 'privacy/');
  }
  assert.equal((page.match(/<a lang=/g) || []).length, 2);
  for (const [, href] of page.matchAll(/(?:href|src)="([^"]+)"/g)) {
    const url = new URL(href, base + path);
    if (!url.href.startsWith(base)) continue;
    const dest = url.pathname.slice(new URL(base).pathname.length);
    assert(fs.existsSync('docs/' + dest + (dest.endsWith('/') || !dest ? 'index.html' : '')), href);
    if (url.hash) assert(page.includes('id="' + url.hash.slice(1) + '"'));
  }
}
console.log('PASS Privacy pages, links and language switch');
