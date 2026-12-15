// Links stay useful when the public API is offline or rate-limited.
async function updateStars() {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 6000);
  try {
    const response = await fetch('https://api.github.com/repos/escapism-commits/send-to-kindle-mac', {
      signal: controller.signal, credentials: 'omit', referrerPolicy: 'no-referrer'
    });
    if (!response.ok) return;
    const { stargazers_count: value } = await response.json();
    const element = document.getElementById('stars');
    if (element && Number.isSafeInteger(value) && value >= 0) {
      element.textContent = value.toLocaleString(document.documentElement.lang);
      element.hidden = false;
    }
  } catch {
    // Network failures should never look like zero stars.
  } finally {
    clearTimeout(timeout);
  }
}

updateStars();
