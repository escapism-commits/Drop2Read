(() => {
  if (location.origin !== 'https://escapism-commits.github.io' ||
      !/^\/Drop2Read\/(index\.html|en\/(?:index\.html)?)?$/.test(location.pathname)) return;
  const panel = document.querySelector('#analytics');
  const settings = document.querySelector('#analytics-settings');
  const key = 'drop2read.analytics.v1';
  const id = 115199052;
  let active = false;
  function start() {
    if (active) return;
    active = true;
    const ym = window.ym = window.ym || function () {
      (ym.a = ym.a || []).push(arguments);
    };
    ym.l = Date.now();
    ym(id, 'init', { webvisor: false, clickmap: false, trackLinks: false });
    const tag = document.createElement('script');
    tag.async = true;
    tag.src = 'https://mc.yandex.ru/metrika/tag.js?id=115199052';
    document.head.appendChild(tag);
    document.querySelector('a.cta').addEventListener('click', () => {
      if (active) window.ym(id, 'reachGoal', 'download_mac', { language: document.documentElement.lang });
    });
  }
  function choose(value) {
    panel.hidden = true;
    try { localStorage.setItem(key, value); } catch {}
    if (value === 'yes') start();
    else if (active) {
      active = false;
      window.ym(id, 'destruct');
      location.reload();
    }
  }
  settings.hidden = false;
  settings.onclick = () => { panel.hidden = false; panel.querySelector('button').focus(); };
  panel.querySelector('[data-allow]').onclick = () => choose('yes');
  panel.querySelector('[data-deny]').onclick = () => choose('no');
  let saved;
  try { saved = localStorage.getItem(key); } catch {}
  if (saved === 'yes') start();
  else if (saved !== 'no' && !navigator.globalPrivacyControl && navigator.doNotTrack !== '1') panel.hidden = false;
})();
