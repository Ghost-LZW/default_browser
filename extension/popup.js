const LABELS = { whitelist: '白名单（默认拦截）', blacklist: '黑名单（默认放行）' };

async function refresh() {
  const { mode = 'whitelist' } = await chrome.storage.sync.get({ mode: 'whitelist' });
  document.getElementById('mode').textContent = LABELS[mode];
}

document.getElementById('toggle').addEventListener('click', async () => {
  const { mode = 'whitelist' } = await chrome.storage.sync.get({ mode: 'whitelist' });
  const next = mode === 'whitelist' ? 'blacklist' : 'whitelist';
  await chrome.storage.sync.set({ mode: next });
  refresh();
});

document.getElementById('settings').addEventListener('click', () => {
  chrome.runtime.openOptionsPage();
});

refresh();
