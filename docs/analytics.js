(() => {
  // Dismissing this notice only controls its visibility.
  const notice = document.querySelector('.cookie-notice');
  if (notice) {
    const key = 'drop2read.cookieNoticeDismissed';
    let dismissed = false;
    try { dismissed = localStorage.getItem(key) === '1'; } catch { /* Storage is optional. */ }
    if (!dismissed) {
      function pauseInBackground() {
        notice.classList.toggle('paused', document.hidden);
      }
      function dismiss() {
        notice.hidden = true;
        document.removeEventListener('visibilitychange', pauseInBackground);
        try { localStorage.setItem(key, '1'); } catch { /* Dismiss for this page only. */ }
      }
      pauseInBackground();
      document.addEventListener('visibilitychange', pauseInBackground);
      notice.querySelector('button').addEventListener('click', dismiss);
      notice.addEventListener('animationend', event => {
        if (event.animationName === 'cookie-countdown') dismiss();
      });
      notice.hidden = false;
    }
  }

  const base = location.origin === 'https://drop2read.ru' ? '/' :
    location.origin === 'https://escapism-commits.github.io' ? '/Drop2Read/' : null;
  if (!base || !location.pathname.startsWith(base) ||
      !/^(?:index\.html|en\/(?:index\.html)?)?$/.test(location.pathname.slice(base.length))) return;
  // Local opt-out for the owner's browser, independent of Yandex login.
  try {
    const key = 'drop2read.excludeVisits';
    if (location.hash === '#exclude-visits') localStorage.setItem(key, '1');
    if (location.hash === '#include-visits') localStorage.removeItem(key);
    if (localStorage.getItem(key) === '1') return;
  } catch {
    if (location.hash === '#exclude-visits') return;
  }
  const id = 115199052;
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
    window.ym(id, 'reachGoal', 'download_mac', { language: document.documentElement.lang });
  });
})();
