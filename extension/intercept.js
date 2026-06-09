// Intercept page logic. Runs in an extension page context, so it has access to
// chrome.runtime / chrome.storage. It NEVER fetches the original URL on its own;
// navigation only happens when the user clicks a release button.

const TRACKING_PARAMS = [
  'utm_source', 'utm_medium', 'utm_campaign', 'utm_term', 'utm_content',
  'utm_id', 'utm_name', 'utm_reader', 'utm_social', 'utm_brand',
  'fbclid', 'gclid', 'dclid', 'gbraid', 'wbraid', 'msclkid', 'mc_eid', 'mc_cid',
  'igshid', 'ssp', 'spm', 'scm', 'ref_src', 'ref_url',
  'yclid', '_openstat', 'wickedid', 'twclid', 'ttclid', 'oly_anon_id', 'oly_enc_id',
  'vero_id', 'vero_conv', 'sc_campaign', 'sc_channel', 'sc_content',
  'pk_campaign', 'pk_kwd', 'piwik_campaign', 'piwik_kwd', 'mtm_campaign'
];

// The original URL is everything after the FIRST "?url=" — taken raw, so its own
// query string and "&" are preserved exactly.
function getOriginalUrl() {
  const here = window.location.href;
  const marker = '?url=';
  const idx = here.indexOf(marker);
  if (idx === -1) return '';
  return here.slice(idx + marker.length);
}

function cleanUrl(raw) {
  try {
    const u = new URL(raw);
    let removed = 0;
    for (const p of TRACKING_PARAMS) {
      if (u.searchParams.has(p)) { u.searchParams.delete(p); removed++; }
    }
    return { url: u.toString(), removed };
  } catch {
    return { url: raw, removed: 0 };
  }
}

function domainOf(raw) {
  try { return new URL(raw).hostname; } catch { return ''; }
}

function setStatus(msg) {
  document.getElementById('status').textContent = msg;
}

// Ask background to add a one-shot allow rule, THEN navigate. The small delay
// gives the session rule time to register before we trigger navigation.
function release(targetUrl) {
  chrome.runtime.sendMessage({ type: 'release', url: targetUrl }, () => {
    setTimeout(() => { window.location.replace(targetUrl); }, 120);
  });
}

const original = getOriginalUrl();
const { url: cleaned, removed } = cleanUrl(original);

document.getElementById('url').textContent = original || '(无法解析)';

if (removed > 0) {
  document.getElementById('cleanedBox').hidden = false;
  document.getElementById('cleanedUrl').textContent = cleaned;
} else {
  // No tracking params to strip — hide the "clean" release button.
  document.getElementById('releaseClean').style.display = 'none';
}

document.getElementById('copy').addEventListener('click', async () => {
  try {
    await navigator.clipboard.writeText(original);
    setStatus('已复制到剪贴板。');
  } catch {
    setStatus('复制失败（请手动选中复制）。');
  }
});

document.getElementById('release').addEventListener('click', () => {
  setStatus('正在放行原始链接…');
  release(original);
});

document.getElementById('releaseClean').addEventListener('click', () => {
  setStatus('正在放行清洗后的链接…');
  release(cleaned);
});

document.getElementById('whitelist').addEventListener('click', async () => {
  const host = domainOf(original);
  if (!host) { setStatus('无法解析域名。'); return; }
  const { whitelist = [] } = await chrome.storage.sync.get({ whitelist: [] });
  if (!whitelist.includes(host)) {
    whitelist.push(host);
    await chrome.storage.sync.set({ whitelist });
  }
  setStatus(`已把 ${host} 加入白名单，正在访问…`);
  // storage change triggers rule rebuild; still use a one-shot release to avoid
  // racing the rebuild for this first navigation.
  release(original);
});

document.getElementById('close').addEventListener('click', () => {
  setStatus('');
  window.close();
});
