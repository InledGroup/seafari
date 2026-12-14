window.seafariPrivacyStats = null;
let tabPreviews = {};

// English: Mirror the new tab "Hide window buttons" setting on this background
// page so the browser chrome (autoconfig) can read it and hide Seafari's own
// traffic lights on Windows.
// Español: Reflejar el ajuste "Ocultar botones de ventana" de la nueva pestaña
// en esta página de fondo para que el chrome del navegador (autoconfig) lo lea
// y oculte los semáforos propios de Seafari en Windows.
window.seafariHideWindowControls = false;

function syncWindowControlsFromState(s) {
  window.seafariHideWindowControls = !!(s && s.hideWindowControls);
}

try {
  browser.storage.local.get("seafari_state").then((result) => {
    syncWindowControlsFromState(result && result.seafari_state);
  }).catch(() => {});
} catch (e) {}

try {
  browser.storage.onChanged.addListener((changes, area) => {
    if (area === "local" && changes.seafari_state) {
      syncWindowControlsFromState(changes.seafari_state.newValue);
    }
  });
} catch (e) {}

try {
  browser.runtime.onMessage.addListener((message) => {
    if (message && message.action === "setWindowControls") {
      window.seafariHideWindowControls = !!message.hidden;
    }
  });
} catch (e) {}

// Capture active tab screenshot
function captureActiveTab() {
  browser.tabs.query({ active: true, currentWindow: true }).then((tabs) => {
    if (tabs.length === 0) return;
    let tab = tabs[0];
    // Don't capture privileged, empty or overview tabs
    if (!tab.url || tab.url.startsWith("about:") || tab.url.startsWith("chrome:") || 
        tab.url.startsWith("moz-extension:") || tab.url.includes("overview.html")) {
      return;
    }
    browser.tabs.captureVisibleTab(null, { format: "jpeg", quality: 60 }).then((dataUrl) => {
      tabPreviews[tab.id] = dataUrl;
    }).catch(() => {});
  });
}

// Watch for tab selection changes
browser.tabs.onActivated.addListener(() => {
  setTimeout(captureActiveTab, 500);
});

// Watch for tab load completions
browser.tabs.onUpdated.addListener((tabId, changeInfo, tab) => {
  if (changeInfo.status === "complete" && tab.active) {
    setTimeout(captureActiveTab, 500);
  }
});

// Watch for closed tabs to clean up preview memory
browser.tabs.onRemoved.addListener((tabId) => {
  delete tabPreviews[tabId];
});

// Message listener to return the previews and tabs list to overview page
browser.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (message.action === "getTabs") {
    browser.tabs.query({ currentWindow: true }).then((tabs) => {
      // Filter out overview tab itself so it NEVER appears in the overview
      let filtered = tabs.filter(t => {
        if (!t.url) return true;
        if (t.url.includes("overview.html")) return false;
        if (sender && sender.tab && t.id === sender.tab.id) return false;
        return true;
      });
      sendResponse({
        tabs: filtered,
        previews: tabPreviews
      });
    });
    return true; // Keep message channel open for async response
  }
  if (message.action === "selectTab") {
    browser.tabs.update(message.tabId, { active: true }).then(() => {
      if (sender && sender.tab && sender.tab.id) {
        browser.tabs.remove(sender.tab.id);
      }
    });
    sendResponse({ success: true });
  }
  if (message.action === "closeTab") {
    delete tabPreviews[message.tabId];
    browser.tabs.remove(message.tabId).then(() => {
      sendResponse({ success: true });
    });
    return true;
  }
});

// English: The new tab page asks the background page for the latest blocker
// numbers. The browser chrome writes them into window.seafariPrivacyStats.
// Español: La nueva pestaña pide a la página de fondo los últimos números del
// bloqueador. El chrome del navegador los escribe en window.seafariPrivacyStats.
browser.runtime.onMessage.addListener(function (message, sender, sendResponse) {
  if (message && message.type === "seafari-privacy-stats") {
    sendResponse(window.seafariPrivacyStats || null);
    return true;
  }
  if (message && message.type === "seafari-feeds") {
    var parsed = [];
    try { parsed = JSON.parse(window.seafariFeedsJSON || "[]"); } catch (e) {}
    sendResponse(parsed);
    return true;
  }
  return false;
});
// English: Keep a single Tab Overview page: when one opens, close the others.
// Español: Mantener una sola página de Vista de pestañas: al abrirse una, se
// cierran las demás.
browser.tabs.onUpdated.addListener((tabId, changeInfo, tab) => {
  const url = changeInfo.url || (tab && tab.url) || "";
  if (url.indexOf("overview.html") === -1 || url.indexOf("moz-extension:") !== 0) return;
  browser.tabs.query({}).then((tabs) => {
    const others = tabs.filter(t => t.id !== tabId && t.url && t.url.indexOf("overview.html") !== -1 && t.url.indexOf("moz-extension:") === 0);
    if (others.length) browser.tabs.remove(others.map(t => t.id)).catch(() => {});
  }).catch(() => {});
});
