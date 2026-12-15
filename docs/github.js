// Links stay useful when the public API is offline or rate-limited.
async function updateCounts(path, fields) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 6000);
  try {
    const response = await fetch('https://api.github.com/' + path, {
      signal: controller.signal, credentials: 'omit', referrerPolicy: 'no-referrer'
    });
    if (!response.ok) return;
    const data = await response.json();
    for (const [id, key] of Object.entries(fields)) {
      const value = data[key];
      const element = document.getElementById(id);
      if (element && Number.isSafeInteger(value) && value >= 0) {
        element.textContent = value.toLocaleString(document.documentElement.lang);
        element.hidden = false;
      }
    }
  } catch {
    // Network failures should never look like zero stars or followers.
  } finally {
    clearTimeout(timeout);
  }
}

updateCounts('repos/escapism-commits/send-to-kindle-mac', { stars: 'stargazers_count', forks: 'forks_count' });
updateCounts('users/escapism-commits', { followers: 'followers' });
