// Options page: edit mode + domain lists, persist to chrome.storage.sync.
// background.js listens for storage changes and rebuilds DNR rules automatically.

const DEFAULTS = { mode: 'whitelist', whitelist: [], blacklist: [], releaseTyped: true };

function linesToList(text) {
  return text.split('\n')
    .map(s => s.trim().toLowerCase())
    .filter(Boolean)
    // strip scheme / path if the user pasted a full URL
    .map(s => s.replace(/^https?:\/\//, '').replace(/\/.*$/, ''))
    .filter((v, i, a) => a.indexOf(v) === i);
}

function listToLines(list) {
  return (list || []).join('\n');
}

function reflectMode(mode) {
  document.getElementById('optWhite').classList.toggle('active', mode === 'whitelist');
  document.getElementById('optBlack').classList.toggle('active', mode === 'blacklist');
  document.getElementById('whiteSection').classList.toggle('dimmed', mode !== 'whitelist');
  document.getElementById('blackSection').classList.toggle('dimmed', mode !== 'blacklist');
}

async function load() {
  const cfg = await chrome.storage.sync.get(DEFAULTS);
  document.querySelector(`input[name=mode][value=${cfg.mode}]`).checked = true;
  document.getElementById('whitelist').value = listToLines(cfg.whitelist);
  document.getElementById('blacklist').value = listToLines(cfg.blacklist);
  document.getElementById('releaseTyped').checked = cfg.releaseTyped;
  reflectMode(cfg.mode);
}

function currentMode() {
  return document.querySelector('input[name=mode]:checked').value;
}

document.querySelectorAll('input[name=mode]').forEach(r => {
  r.addEventListener('change', () => reflectMode(currentMode()));
});

document.getElementById('save').addEventListener('click', async () => {
  const cfg = {
    mode: currentMode(),
    whitelist: linesToList(document.getElementById('whitelist').value),
    blacklist: linesToList(document.getElementById('blacklist').value),
    releaseTyped: document.getElementById('releaseTyped').checked
  };
  await chrome.storage.sync.set(cfg);
  // normalize textareas to the cleaned lists
  document.getElementById('whitelist').value = listToLines(cfg.whitelist);
  document.getElementById('blacklist').value = listToLines(cfg.blacklist);
  const saved = document.getElementById('saved');
  saved.textContent = '已保存，规则已更新 ✓';
  setTimeout(() => { saved.textContent = ''; }, 2500);
});

load();
