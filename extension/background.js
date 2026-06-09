// LinkCatcher background service worker.
//
// Core idea: use declarativeNetRequest to REDIRECT top-level navigations to a
// local intercept page BEFORE the request is ever sent over the network. The
// original URL (tracking params and all) is never fetched until the user
// explicitly releases it.
//
// Two modes:
//   whitelist (default-deny): catch-all redirect; only whitelisted domains pass.
//   blacklist (default-allow): only blacklisted domains get redirected.

const RULE_IDS = {
  CATCH_ALL: 1,        // whitelist mode: redirect everything...
  WHITELIST_ALLOW: 2,  // ...except these domains
  BLACKLIST_REDIRECT: 3 // blacklist mode: redirect only these domains
};

// Temporary "release" allow rules live in this id range (session-scoped).
let releaseRuleCounterBase = 9000;

const DEFAULTS = {
  mode: 'whitelist',
  whitelist: [],
  blacklist: [],
  // Auto-release navigations the user typed/pasted into the address bar.
  // The original URL is still never fetched until this auto-release fires.
  releaseTyped: true
};

function interceptBase() {
  return chrome.runtime.getURL('intercept.html');
}

async function getConfig() {
  const cfg = await chrome.storage.sync.get(DEFAULTS);
  return cfg;
}

// Build the persistent (dynamic) rule set from the current config.
async function rebuildRules() {
  const { mode, whitelist, blacklist } = await getConfig();

  // The redirect substitution: keep the entire original URL verbatim as a raw
  // suffix after "?url=". The intercept page parses it by string, so we don't
  // need to URL-encode (and thus don't mangle the original query string).
  const redirectAction = {
    type: 'redirect',
    redirect: {
      regexSubstitution: interceptBase() + '?url=\\0'
    }
  };

  // Match any http/https URL. \\0 = the entire matched URL.
  const httpRegex = '^https?://.*';

  const newRules = [];

  if (mode === 'whitelist') {
    // 1) Catch-all redirect for top-level navigations.
    newRules.push({
      id: RULE_IDS.CATCH_ALL,
      priority: 1,
      action: redirectAction,
      condition: {
        regexFilter: httpRegex,
        resourceTypes: ['main_frame']
      }
    });

    // 2) Allow listed domains (and their subdomains) straight through.
    if (whitelist.length > 0) {
      newRules.push({
        id: RULE_IDS.WHITELIST_ALLOW,
        priority: 10, // higher than catch-all so allow wins
        action: { type: 'allow' },
        condition: {
          requestDomains: whitelist,
          resourceTypes: ['main_frame']
        }
      });
    }
  } else {
    // blacklist mode: redirect only the listed domains; everything else flows.
    if (blacklist.length > 0) {
      newRules.push({
        id: RULE_IDS.BLACKLIST_REDIRECT,
        priority: 1,
        action: redirectAction,
        condition: {
          regexFilter: httpRegex,
          requestDomains: blacklist,
          resourceTypes: ['main_frame']
        }
      });
    }
  }

  // Replace all persistent rules in our reserved id range.
  const existing = await chrome.declarativeNetRequest.getDynamicRules();
  const removeIds = existing
    .filter(r => r.id === RULE_IDS.CATCH_ALL ||
                 r.id === RULE_IDS.WHITELIST_ALLOW ||
                 r.id === RULE_IDS.BLACKLIST_REDIRECT)
    .map(r => r.id);

  await chrome.declarativeNetRequest.updateDynamicRules({
    removeRuleIds: removeIds,
    addRules: newRules
  });
}

// Add a short-lived session rule that lets one exact URL through without being
// re-caught, so the user's "release" click actually loads the page.
async function releaseUrl(url) {
  const id = releaseRuleCounterBase++;
  if (releaseRuleCounterBase > 9900) releaseRuleCounterBase = 9000;

  // Escape regex special chars so we match this exact URL only.
  const escaped = url.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

  await chrome.declarativeNetRequest.updateSessionRules({
    removeRuleIds: [id],
    addRules: [{
      id,
      priority: 100, // beat catch-all and blacklist redirects
      action: { type: 'allow' },
      condition: {
        regexFilter: '^' + escaped + '$',
        resourceTypes: ['main_frame']
      }
    }]
  });

  // Clean the rule up after the navigation has had time to start.
  setTimeout(() => {
    chrome.declarativeNetRequest.updateSessionRules({ removeRuleIds: [id] });
  }, 15000);

  return true;
}

// Parse the original URL out of an intercept-page URL (everything after ?url=).
function originalFromInterceptUrl(interceptUrl) {
  const marker = '?url=';
  const idx = interceptUrl.indexOf(marker);
  if (idx === -1) return '';
  return interceptUrl.slice(idx + marker.length);
}

// Auto-release navigations that originated from the user typing/pasting in the
// address bar. We can only learn the navigation's origin AFTER it commits — and
// by then DNR has already redirected it to our (local, network-free) intercept
// page. So when the intercept page commits, we inspect how the navigation began
// and, if it was address-bar input, immediately release the original URL.
//
// transitionType 'typed'/'generated' and the 'from_address_bar' qualifier all
// indicate address-bar origin. We check both fields because it's not guaranteed
// which survives the DNR redirect — belt and suspenders.
const ADDRESS_BAR_TYPES = new Set(['typed', 'generated', 'keyword', 'keyword_generated']);

chrome.webNavigation.onCommitted.addListener(async (details) => {
  if (details.frameId !== 0) return; // top frame only
  const base = interceptBase();
  if (!details.url.startsWith(base)) return; // only our intercept page

  const { releaseTyped } = await getConfig();
  if (!releaseTyped) return;

  const qualifiers = details.transitionQualifiers || [];
  const fromAddressBar =
    ADDRESS_BAR_TYPES.has(details.transitionType) ||
    qualifiers.includes('from_address_bar');

  if (!fromAddressBar) return;

  const original = originalFromInterceptUrl(details.url);
  if (!original) return;

  await releaseUrl(original);
  // Navigate the tab back to the original URL; the one-shot allow rule lets it
  // through without being re-caught.
  chrome.tabs.update(details.tabId, { url: original });
}, { url: [{ urlPrefix: chrome.runtime.getURL('intercept.html') }] });

// Messages from the intercept page / options page.
chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (msg.type === 'release') {
    releaseUrl(msg.url).then(() => sendResponse({ ok: true }));
    return true; // async
  }
  if (msg.type === 'rebuild') {
    rebuildRules().then(() => sendResponse({ ok: true }));
    return true;
  }
});

// Rebuild when settings change or on install/startup.
chrome.storage.onChanged.addListener((changes, area) => {
  if (area === 'sync') rebuildRules();
});
chrome.runtime.onInstalled.addListener(() => rebuildRules());
chrome.runtime.onStartup.addListener(() => rebuildRules());
