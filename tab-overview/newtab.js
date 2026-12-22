// State management
const state = {
  favorites: [
   /* { name: "Google", url: "https://www.google.com" },
    { name: "YouTube", url: "https://www.youtube.com" },
    { name: "Wikipedia", url: "https://www.wikipedia.org" },
    { name: "Reddit", url: "https://www.reddit.com" },
    { name: "GitHub", url: "https://github.com" },
    { name: "Amazon", url: "https://www.amazon.com" },
    { name: "Twitter", url: "https://twitter.com" },
    { name: "Yahoo", url: "https://www.yahoo.com" } */
  ],
  readingList: [
  /*  { title: "Yahoo | Mail, Weather, Search, Politics, News", url: "https://yahoo.com", desc: "Latest news coverage, email, free stock quotes, live scores and video.", domain: "yahoo.com" },
    { title: "Phone Cases - Mous", url: "https://mous.co", desc: "Extremely durable, protective and shockproof phone cases with carbon fiber.", domain: "mous.co" },
    { title: "Princeton Research Papers - CEPR-DP13564.pdf", url: "https://www.princeton.edu", desc: "PDF documentation and academic archives hosted on Princeton servers.", domain: "princeton.edu" } */
  ],
  history: [],
  toggles: {
    favorites: true,
    history: true,
    privacy: true,
    reading: true,
    news: true
  },
  background: "aurora", 
  customBgData: "",
  videoBg: "",
  // English: Hide Seafari's own traffic lights on Windows (for desktop themes
  // such as Wac OS that draw their own titlebar).
  // Español: Ocultar los semáforos propios de Seafari en Windows (para temas de
  // escritorio como Wac OS que dibujan su propia barra de título).
  hideWindowControls: false
};

// Load and save state using browser.storage.local (asynchronous, reliable)
// with localStorage as synchronous startup/save fallback.
const LS_KEY = "seafari_state";

function loadState() {
  // 1. Try extension local storage first
  try {
    browser.storage.local.get("seafari_state").then((result) => {
      if (result && result.seafari_state) {
        const s = result.seafari_state;
        if (s.favorites !== undefined) state.favorites = s.favorites;
        if (s.readingList !== undefined) state.readingList = s.readingList;
        if (s.toggles !== undefined) state.toggles = s.toggles;
        if (s.background !== undefined) state.background = s.background;
        if (s.customBgData !== undefined) state.customBgData = s.customBgData;
        if (s.videoBg !== undefined) state.videoBg = s.videoBg;
        if (s.hideWindowControls !== undefined) state.hideWindowControls = s.hideWindowControls;
        
        // Sync drawer checkboxes with loaded state
        if (toggleFavsCb) toggleFavsCb.checked = state.toggles.favorites;
        if (toggleHistoryCb) toggleHistoryCb.checked = state.toggles.history;
        if (togglePrivacyCb) togglePrivacyCb.checked = state.toggles.privacy;
        if (toggleReadingCb) toggleReadingCb.checked = state.toggles.reading;
        if (toggleWindowControlsCb) toggleWindowControlsCb.checked = state.hideWindowControls;
        
        initUI();
      } else {
        // Fallback to localStorage
        loadStateFromLocalStorage();
      }
    }).catch(() => {
      loadStateFromLocalStorage();
    });
  } catch(e) {
    loadStateFromLocalStorage();
  }
}

function loadStateFromLocalStorage() {
  try {
    const raw = localStorage.getItem(LS_KEY);
    if (!raw) {
      initUI();
      return;
    }
    const s = JSON.parse(raw);
    if (s.favorites !== undefined) state.favorites = s.favorites;
    if (s.readingList !== undefined) state.readingList = s.readingList;
    if (s.toggles !== undefined) state.toggles = s.toggles;
    if (s.background !== undefined) state.background = s.background;
    if (s.customBgData !== undefined) state.customBgData = s.customBgData;
    if (s.videoBg !== undefined) state.videoBg = s.videoBg;
    if (s.hideWindowControls !== undefined) state.hideWindowControls = s.hideWindowControls;
  } catch(e) {}
  initUI();
}

function saveState(key) {
  const data = {
    favorites: state.favorites,
    readingList: state.readingList,
    toggles: state.toggles,
    background: state.background,
    customBgData: state.customBgData,
    videoBg: state.videoBg,
    hideWindowControls: state.hideWindowControls
  };
  
  // Save synchronously to localStorage
  try {
    localStorage.setItem(LS_KEY, JSON.stringify(data));
  } catch(e) {}
  
  // Save asynchronously to extension storage
  try {
    browser.storage.local.set({ "seafari_state": data }).catch((err) => {
      console.error("Error saving state to extension storage:", err);
    });
  } catch(e) {}
}

// DOM Elements
const body = document.body;
const favoritesContainer = document.getElementById("favorites-container");
const historyContainer = document.getElementById("history-container");
const readingContainer = document.getElementById("reading-container");

// Toggles
const secFavorites = document.getElementById("section-favorites");
const secHistory = document.getElementById("section-history");
const secPrivacy = document.getElementById("section-privacy");
const secReading = document.getElementById("section-reading");
const secNews = document.getElementById("section-news");

// Drawer Toggles
const toggleFavsCb = document.getElementById("toggle-favorites-cb");
const toggleHistoryCb = document.getElementById("toggle-history-cb");
const togglePrivacyCb = document.getElementById("toggle-privacy-cb");
const toggleReadingCb = document.getElementById("toggle-reading-cb");
const toggleNewsCb = document.getElementById("toggle-news-cb");
const toggleWindowControlsCb = document.getElementById("toggle-window-controls-cb");

// Drawer Elements
const customDrawer = document.getElementById("custom-drawer");
const editToggle = document.getElementById("edit-toggle");
const closeDrawer = document.getElementById("close-drawer");

// Init Page Elements
function initUI() {
  // Apply Toggles Checkboxes
  toggleFavsCb.checked = state.toggles.favorites;
  toggleHistoryCb.checked = state.toggles.history;
  togglePrivacyCb.checked = state.toggles.privacy;
  toggleReadingCb.checked = state.toggles.reading;
  if (toggleNewsCb) toggleNewsCb.checked = state.toggles.news !== false;
  if (toggleWindowControlsCb) toggleWindowControlsCb.checked = state.hideWindowControls;

  applyTogglesVisibility();
  applyBackground();
  renderFavorites();
  renderHistory();
  renderReadingList();
  setupNewsSettings();
  setupWallpaperSettings();
  renderNews();
}

function applyTogglesVisibility() {
  if (state.toggles.favorites) secFavorites.classList.remove("hidden");
  else secFavorites.classList.add("hidden");

  if (state.toggles.history && state.history.length > 0) secHistory.classList.remove("hidden");
  else secHistory.classList.add("hidden");

  if (state.toggles.privacy) secPrivacy.classList.remove("hidden");
  else secPrivacy.classList.add("hidden");

  if (state.toggles.reading) secReading.classList.remove("hidden");
  else secReading.classList.add("hidden");

  if (state.toggles.news !== false) secNews.classList.remove("hidden");
  else secNews.classList.add("hidden");
}

function applyBackground() {
  // Remove all bg classes
  body.className = "";
  body.style.backgroundImage = "";
  
  // Update Active Thumbnail
  document.querySelectorAll(".bg-thumb").forEach(thumb => {
    if (thumb.dataset.bg === state.background) {
      thumb.classList.add("active");
    } else {
      thumb.classList.remove("active");
    }
  });

  // Background video handling (videoBg takes precedence as the actual bg).
  const videoEl = document.getElementById("bg-video");
  const removeVideoBtn = document.getElementById("remove-video-btn");
  if (state.videoBg) {
    videoEl.src = state.videoBg;
    videoEl.style.display = "block";
    videoEl.play().catch(function() {});
    if (removeVideoBtn) removeVideoBtn.style.display = "inline-block";
  } else {
    videoEl.pause();
    videoEl.removeAttribute("src");
    videoEl.style.display = "none";
    if (removeVideoBtn) removeVideoBtn.style.display = "none";
  }

  const videoActive = !!state.videoBg;

  if (videoActive) {
    // Video covers everything; keep a dark fallback behind it.
    body.classList.add("bg-dark");
  } else if (state.background === "custom" && state.customBgData) {
    body.style.backgroundImage = `url(${state.customBgData})`;
    body.classList.add("custom-bg-active");
  } else if (state.background === "video" && !state.videoBg) {
    body.classList.add("bg-dark");
  } else {
    body.classList.add(`bg-${state.background}`);
  }

  applyWallpaper();

  // Handle text colors and theme-color meta based on background
  var themeMeta = document.getElementById("theme-color-meta");
  if (state.background === "light") {
    body.classList.add("light-theme-text");
    if (themeMeta) themeMeta.content = "#f5f5f7";
  } else {
    body.classList.remove("light-theme-text");
    if (themeMeta) themeMeta.content = "#121214";
  }
}

function getDomain(url) {
  try {
    const u = new URL(url);
    return u.hostname.replace("www.", "");
  } catch (e) {
    return url;
  }
}

function getLetter(name) {
  return name ? name.charAt(0).toUpperCase() : "?";
}

function renderFavorites() {
  favoritesContainer.innerHTML = "";

  state.favorites.forEach((fav, index) => {
    const domain = getDomain(fav.url);
    const initial = getLetter(fav.name);
    
    const favEl = document.createElement("div");
    favEl.className = "fav-item-wrapper";
    
    // DuckDuckGo favicon service
    const faviconUrl = `https://icons.duckduckgo.com/ip3/${domain}.ico`;

    favEl.innerHTML = `
      <a class="fav-item" href="${fav.url}">
        <div class="fav-tile">
          <img class="fav-icon" src="${faviconUrl}" onerror="this.style.display='none'; this.nextElementSibling.style.display='block';">
          <span class="fav-initial" style="display:none;">${initial}</span>
        </div>
        <span class="fav-label">${fav.name}</span>
      </a>
      <div class="delete-btn" data-index="${index}" title="Eliminar favorito">&times;</div>
    `;
    favoritesContainer.appendChild(favEl);
  });

  // Add shortcut tile
  const addEl = document.createElement("div");
  addEl.className = "fav-item add-fav-btn";
  addEl.innerHTML = `
    <div class="fav-tile" id="open-add-fav">
      <span class="add-fav-icon">+</span>
    </div>
    <span class="fav-label">Add Favorite</span>
  `;
  addEl.addEventListener("click", () => {
    document.getElementById("add-fav-modal").classList.add("open");
    document.getElementById("fav-name-input").focus();
  });
  favoritesContainer.appendChild(addEl);

  // Bind delete events
  document.querySelectorAll("#favorites-container .delete-btn").forEach(btn => {
    btn.addEventListener("click", (e) => {
      e.preventDefault();
      e.stopPropagation();
      const idx = parseInt(btn.dataset.index);
      state.favorites.splice(idx, 1);
      saveState("favorites");
      renderFavorites();
    });
  });
}

function renderHistory() {
  historyContainer.innerHTML = "";

  if (state.history.length === 0) {
    secHistory.classList.add("hidden");
    return;
  }

  if (state.toggles.history) {
    secHistory.classList.remove("hidden");
  }

  state.history.forEach((hist) => {
    const domain = getDomain(hist.url);
    const initial = getLetter(hist.title);
    
    const histEl = document.createElement("div");
    histEl.className = "fav-item-wrapper";
    
    const faviconUrl = `https://icons.duckduckgo.com/ip3/${domain}.ico`;

    histEl.innerHTML = `
      <a class="fav-item" href="${hist.url}">
        <div class="fav-tile">
          <img class="fav-icon" src="${faviconUrl}" onerror="this.style.display='none'; this.nextElementSibling.style.display='block';">
          <span class="fav-initial" style="display:none;">${initial}</span>
        </div>
        <span class="fav-label">${hist.title}</span>
      </a>
    `;
    historyContainer.appendChild(histEl);
  });
}

function renderReadingList() {
  readingContainer.innerHTML = "";

  state.readingList.forEach((item, index) => {
    const domain = item.domain || getDomain(item.url);
    const faviconUrl = `https://icons.duckduckgo.com/ip3/${domain}.ico`;

    const card = document.createElement("div");
    card.className = "read-card-wrapper";
    card.innerHTML = `
      <a class="read-card" href="${item.url}">
        <div class="read-card-header">
          <div class="read-icon-wrapper">
            <img class="read-card-icon" src="${faviconUrl}">
          </div>
          <div class="read-info">
            <span class="read-title">${item.title}</span>
            <span class="read-domain">${domain}</span>
          </div>
        </div>
        <p class="read-card-desc">${item.desc || "No description available."}</p>
      </a>
      <button class="delete-read-btn" data-index="${index}" title="Remove from list">&times;</button>
    `;
    readingContainer.appendChild(card);
  });

  // Add new card item to add to reading list
  const addCard = document.createElement("div");
  addCard.className = "read-card read-card-add-btn";
  addCard.style.cursor = "pointer";
  addCard.style.borderStyle = "dashed";
  addCard.style.justifyContent = "center";
  addCard.style.alignItems = "center";
  addCard.style.minHeight = "120px";
  addCard.innerHTML = `
    <span style="font-size: 32px; opacity: 0.6; margin-bottom: 5px;">+</span>
    <span style="font-size: 13px; font-weight: 600; opacity: 0.8;">Add to Reading List</span>
  `;
  addCard.addEventListener("click", () => {
    document.getElementById("add-read-modal").classList.add("open");
    document.getElementById("read-title-input").focus();
  });
  readingContainer.appendChild(addCard);

  // Bind delete events
  document.querySelectorAll(".delete-read-btn").forEach(btn => {
    btn.addEventListener("click", (e) => {
      e.preventDefault();
      e.stopPropagation();
      const idx = parseInt(btn.dataset.index);
      state.readingList.splice(idx, 1);
      saveState("reading");
      renderReadingList();
    });
  });


}

// ─── News ──────────────────────────────────────────────────────
// English: The News section is an infinite feed with cover images. It reads the
// feeds the user subscribed to in Waterfox's own Feeds reader; Seafari adds none.
// The browser chrome sends the list; the drawer can hide a feed from this page.
// Español: La sección Noticias es un feed infinito con portada. Lee los feeds a
// los que el usuario se suscribió en el lector de Feeds de Waterfox; Seafari no
// añade ninguno. El chrome del navegador envía la lista; el panel puede ocultar
// un feed de esta página.
var NEWS_BATCH = 12;
var NEWS_KEY = "seafari.news.v2";
var newsUserFeeds = [];
var newsState = null;

function newsSettings() {
  try {
    var saved = JSON.parse(localStorage.getItem(NEWS_KEY) || "null");
    if (saved && Array.isArray(saved.disabled)) return { disabled: saved.disabled };
  } catch (e) {}
  return { disabled: [] };
}

function saveNewsSettings(settings) {
  try { localStorage.setItem(NEWS_KEY, JSON.stringify(settings)); } catch (e) {}
}

function newsAllSources() {
  return newsUserFeeds.map(function (f) { return { id: f.url, name: f.title || f.url, url: f.url }; });
}

function newsActiveSources(settings) {
  return newsAllSources().filter(function (src) { return settings.disabled.indexOf(src.id) === -1; });
}

function setNewsFeeds(list) {
  if (!Array.isArray(list)) return;
  var clean = list.filter(function (f) { return f && /^https?:\/\//i.test(f.url || ""); });
  var same = JSON.stringify(clean) === JSON.stringify(newsUserFeeds);
  newsUserFeeds = clean;
  if (!same) { setupNewsSettings(); renderNews(); }
}

function loadNewsFeeds() {
  try {
    browser.runtime.sendMessage({ type: "seafari-feeds" }).then(function (list) {
      setNewsFeeds(list || []);
    }).catch(function () {});
  } catch (e) {}
}

function newsEscape(text) {
  return String(text).replace(/[&<>"']/g, function (c) {
    return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
  });
}

function newsSafeURL(url) {
  return /^https?:\/\//i.test(url || "") ? url : "";
}

function newsCover(node) {
  var found = "";
  var tags = ["media:content", "media:thumbnail"];
  for (var i = 0; i < tags.length && !found; i++) {
    var list = node.getElementsByTagName(tags[i]);
    for (var j = 0; j < list.length && !found; j++) {
      var type = (list[j].getAttribute("type") || "").toLowerCase();
      var medium = (list[j].getAttribute("medium") || "").toLowerCase();
      if (type.indexOf("video") === 0 || medium === "video") continue;
      found = list[j].getAttribute("url") || "";
    }
  }
  if (!found) {
    var enclosures = node.getElementsByTagName("enclosure");
    for (var k = 0; k < enclosures.length && !found; k++) {
      var etype = (enclosures[k].getAttribute("type") || "").toLowerCase();
      if (etype.indexOf("image") === 0) found = enclosures[k].getAttribute("url") || "";
    }
  }
  if (!found) {
    var html = ((node.querySelector("description") || {}).textContent || "") +
               ((node.getElementsByTagName("content:encoded")[0] || {}).textContent || "");
    var match = html.match(/<img[^>]+src=["']([^"']+)["']/i);
    if (match) found = match[1];
  }
  return newsSafeURL(found);
}

function parseNewsFeed(xml, sourceName, loc) {
  var doc = new DOMParser().parseFromString(xml, "text/xml");
  return Array.from(doc.querySelectorAll("item, entry")).map(function (node) {
    var title = ((node.querySelector("title") || {}).textContent || "").trim();
    var link = "";
    var linkNode = node.querySelector("link");
    if (linkNode) {
      // English: RSS keeps the address as text, Atom as an href attribute.
      // Español: RSS guarda la dirección como texto, Atom en el atributo href.
      link = (linkNode.getAttribute("href") || linkNode.textContent || "").trim();
      if (node.tagName === "entry") {
        var alt = Array.from(node.querySelectorAll("link")).find(function (l) {
          return !l.getAttribute("rel") || l.getAttribute("rel") === "alternate";
        });
        if (alt) link = (alt.getAttribute("href") || "").trim();
      }
    }
    var sourceNode = node.querySelector("source");
    var source = (sourceNode && sourceNode.textContent) || sourceName;
    var host = "";
    try { host = new URL(sourceNode && sourceNode.getAttribute("url") ? sourceNode.getAttribute("url") : link).hostname; } catch (e) {}
    var pubDate = ((node.querySelector("pubDate") || node.querySelector("published") || node.querySelector("updated") || {}).textContent) || "";
    var date = "";
    try { date = pubDate ? new Date(pubDate).toLocaleDateString(loc) : ""; } catch (e) {}
    return {
      title: title,
      url: newsSafeURL(link),
      source: source,
      date: date,
      cover: newsCover(node),
      icon: host ? "https://icons.duckduckgo.com/ip3/" + encodeURIComponent(host) + ".ico" : ""
    };
  }).filter(function (item) { return item.title && item.url; });
}

function paintNews(container, items) {
  items.forEach(function (item) {
    var card = document.createElement("div");
    card.className = "read-card-wrapper news-card";
    card.innerHTML = `
      <a class="read-card" href="${newsEscape(item.url)}" target="_blank" rel="noreferrer">
        ${item.cover ? `<img class="news-cover" loading="lazy" referrerpolicy="no-referrer" src="${newsEscape(item.cover)}">` : ""}
        <div class="read-card-header">
          ${item.icon ? `<div class="read-icon-wrapper"><img class="read-card-icon" src="${newsEscape(item.icon)}"></div>` : ""}
          <div class="read-info">
            <span class="read-title">${newsEscape(item.title)}</span>
            <span class="read-domain">${newsEscape(item.source)}${item.date ? " · " + newsEscape(item.date) : ""}</span>
          </div>
        </div>
      </a>
    `;
    var cover = card.querySelector(".news-cover");
    if (cover) cover.addEventListener("error", function () { cover.classList.add("broken"); });
    container.appendChild(card);
  });
}

// English: Read the next feed of every chosen source and weave the results, so
// the page mixes sources. Resolves false when no feed is left.
// Español: Leer el siguiente feed de cada fuente elegida y entrelazar los
// resultados, para que la página mezcle fuentes. Devuelve false si no quedan.
function newsLoadNextRound(st) {
  var round = st.round++;
  if (round > 0 || !st.sources.length) return Promise.resolve(false);
  return Promise.all(st.sources.map(function (src) {
    return fetch(src.url)
      .then(function (response) { return response.text(); })
      .then(function (xml) { return parseNewsFeed(xml, src.name, st.locale); })
      .catch(function () { return []; });
  })).then(function (lists) {
    var longest = Math.max.apply(null, lists.map(function (l) { return l.length; }).concat([0]));
    for (var i = 0; i < longest; i++) {
      lists.forEach(function (list) {
        var item = list[i];
        if (item && !st.seen[item.url]) { st.seen[item.url] = true; st.buffer.push(item); }
      });
    }
    return true;
  });
}

function newsShowMore(st) {
  if (st.loading || st.stopped) return;
  st.loading = true;
  var finish = function () {
    if (st.stopped) { st.loading = false; return; }
    paintNews(st.container, st.buffer.splice(0, NEWS_BATCH));
    st.loading = false;
    if (!st.buffer.length && st.exhausted) {
      st.sentinel.style.display = "none";
    } else if (st.sentinelVisible) {
      // English: The sentinel may still be on screen after a short batch.
      // Español: El centinela puede seguir visible tras un lote corto.
      setTimeout(function () { newsShowMore(st); }, 150);
    }
  };
  var fill = function () {
    if (st.buffer.length >= NEWS_BATCH || st.exhausted) return finish();
    newsLoadNextRound(st).then(function (more) {
      if (!more) st.exhausted = true;
      fill();
    });
  };
  fill();
}

function stopNews() {
  if (!newsState) return;
  newsState.stopped = true;
  try { newsState.observer.disconnect(); } catch (e) {}
  try { newsState.sentinel.remove(); } catch (e) {}
  newsState = null;
}

function renderNews() {
  stopNews();
  var container = document.getElementById("news-container");
  var section = document.getElementById("section-news");
  if (!container || !section) return;
  container.innerHTML = "";
  if (state.toggles.news === false) return;

  var settings = newsSettings();
  var sentinel = document.createElement("div");
  sentinel.className = "news-sentinel";
  sentinel.style.cssText = "text-align:center;padding:18px 0 28px;font-size:13px;opacity:0.6;";
  sentinel.textContent = "Loading more…";
  section.appendChild(sentinel);

  var st = {
    sources: newsActiveSources(settings),
    locale: (navigator.language || "en-US"),
    container: container,
    sentinel: sentinel,
    round: 0,
    buffer: [],
    seen: {},
    loading: false,
    exhausted: false,
    stopped: false,
    sentinelVisible: false,
    observer: null
  };
  newsState = st;
  if (!st.sources.length) {
    sentinel.style.display = "none";
    // English: Say why the section is empty instead of leaving a bare title.
    // Español: Decir por qué la sección está vacía en vez de dejar solo el título.
    var hint = document.createElement("div");
    hint.className = "news-empty";
    hint.style.cssText = "padding:6px 2px 18px;font-size:14px;opacity:0.75;";
    hint.textContent = newsAllSources().length
      ? "All your feeds are hidden. Turn one on in the Customize panel."
      : "No feeds yet. Subscribe in Seafari's Feeds reader and they will show up here.";
    container.appendChild(hint);
    return;
  }

  st.observer = new IntersectionObserver(function (entries) {
    st.sentinelVisible = entries.some(function (entry) { return entry.isIntersecting; });
    if (st.sentinelVisible) newsShowMore(st);
  }, { rootMargin: "800px 0px" });
  st.observer.observe(sentinel);
  newsShowMore(st);
}

// English: Source list of the customize drawer: one row per Waterfox feed, with
// a checkbox to show or hide it on this page. Subscriptions are managed in the
// Feeds reader of Waterfox.
// Español: Lista de fuentes del panel: una fila por feed de Waterfox, con una
// casilla para mostrarlo u ocultarlo en esta página. Las suscripciones se
// gestionan en el lector de Feeds de Waterfox.
function setupNewsSettings() {
  var list = document.getElementById("news-sources");
  if (!list) return;
  var settings = newsSettings();
  list.innerHTML = "";
  var sources = newsAllSources();
  if (!sources.length) {
    var empty = document.createElement("div");
    empty.className = "news-source-name";
    empty.textContent = "No feeds yet. Subscribe in Seafari's Feeds reader and they will show up here.";
    list.appendChild(empty);
  }
  sources.forEach(function (src) {
    var row = document.createElement("div");
    row.className = "news-source-row";
    var box = document.createElement("input");
    box.type = "checkbox";
    box.checked = settings.disabled.indexOf(src.id) === -1;
    box.addEventListener("change", function () {
      var cur = newsSettings();
      cur.disabled = cur.disabled.filter(function (id) { return id !== src.id; });
      if (!box.checked) cur.disabled.push(src.id);
      saveNewsSettings(cur);
      renderNews();
    });
    var name = document.createElement("span");
    name.className = "news-source-name";
    name.textContent = src.name;
    name.title = src.url;
    row.appendChild(box);
    row.appendChild(name);
    list.appendChild(row);
  });
}

// ─── Random wallpaper ──────────────────────────────────────────
// English: When switched on, every new tab page opens with a different free
// photo. The photo is preloaded and replaces the chosen background only once it
// has loaded, so a slow or failing service never leaves the page blank.
// Español: Si está activado, cada página de nueva pestaña se abre con una foto
// libre distinta. La foto se precarga y sustituye al fondo elegido solo cuando
// ha cargado, así un servicio lento o caído no deja la página en blanco.
var WALLPAPER_KEY = "seafari.wallpaper.v1";
var wallpaperPage = { url: "", loading: false };

function wallpaperSettings() {
  try {
    var saved = JSON.parse(localStorage.getItem(WALLPAPER_KEY) || "null");
    if (saved && typeof saved === "object") {
      return { enabled: !!saved.enabled, provider: saved.provider || "picsum" };
    }
  } catch (e) {}
  return { enabled: false, provider: "picsum" };
}

function saveWallpaperSettings(settings) {
  try { localStorage.setItem(WALLPAPER_KEY, JSON.stringify(settings)); } catch (e) {}
}

function wallpaperResolve(provider) {
  if (provider === "wallhaven") {
    return fetch("https://wallhaven.cc/api/v1/search?sorting=random&categories=100&purity=100&atleast=1920x1080&ratios=16x9&q=nature")
      .then(function (r) { return r.json(); })
      .then(function (json) {
        var list = (json && json.data) || [];
        if (!list.length) throw new Error("empty");
        return list[Math.floor(Math.random() * list.length)].path;
      });
  }
  if (provider === "bing") {
    return fetch("https://www.bing.com/HPImageArchive.aspx?format=js&idx=0&n=8&mkt=en-US")
      .then(function (r) { return r.json(); })
      .then(function (json) {
        var list = (json && json.images) || [];
        if (!list.length) throw new Error("empty");
        return "https://www.bing.com" + list[Math.floor(Math.random() * list.length)].urlbase + "_1920x1080.jpg";
      });
  }
  return Promise.resolve("https://picsum.photos/1920/1080?random=" + Date.now());
}

function wallpaperApply(url) {
  document.body.style.backgroundImage = 'url("' + url.replace(/"/g, "%22") + '")';
  document.body.style.backgroundSize = "cover";
  document.body.style.backgroundPosition = "center";
  document.body.style.backgroundAttachment = "fixed";
  document.body.classList.add("custom-bg-active");
}

function applyWallpaper() {
  var settings = wallpaperSettings();
  if (!settings.enabled) return;
  if (wallpaperPage.url) { wallpaperApply(wallpaperPage.url); return; }
  if (wallpaperPage.loading) return;
  wallpaperPage.loading = true;
  wallpaperResolve(settings.provider).then(function (url) {
    var img = new Image();
    img.onload = function () {
      wallpaperPage.url = url;
      wallpaperPage.loading = false;
      if (wallpaperSettings().enabled) wallpaperApply(url);
    };
    img.onerror = function () { wallpaperPage.loading = false; };
    img.src = url;
  }).catch(function () { wallpaperPage.loading = false; });
}

function setupWallpaperSettings() {
  var toggle = document.getElementById("toggle-wallpaper-cb");
  var select = document.getElementById("wallpaper-provider");
  if (!toggle || !select) return;
  var settings = wallpaperSettings();
  toggle.checked = settings.enabled;
  select.value = settings.provider;
  select.disabled = !settings.enabled;
  toggle.onchange = function () {
    settings.enabled = toggle.checked;
    saveWallpaperSettings(settings);
    select.disabled = !settings.enabled;
    wallpaperPage = { url: "", loading: false };
    applyBackground();
  };
  select.onchange = function () {
    settings.provider = select.value;
    saveWallpaperSettings(settings);
    wallpaperPage = { url: "", loading: false };
    applyBackground();
  };
}

// Toggle Drawer Menu
editToggle.addEventListener("click", () => {
  customDrawer.classList.add("open");
});

closeDrawer.addEventListener("click", () => {
  customDrawer.classList.remove("open");
});

// Close drawer when clicking outside
document.addEventListener("click", (e) => {
  if (!customDrawer.contains(e.target) && !editToggle.contains(e.target) && customDrawer.classList.contains("open")) {
    customDrawer.classList.remove("open");
  }
});

// Drawer Toggles actions
toggleFavsCb.addEventListener("change", (e) => {
  state.toggles.favorites = e.target.checked;
  saveState("toggles");
  applyTogglesVisibility();
});

toggleHistoryCb.addEventListener("change", (e) => {
  state.toggles.history = e.target.checked;
  saveState("toggles");
  applyTogglesVisibility();
});

togglePrivacyCb.addEventListener("change", (e) => {
  state.toggles.privacy = e.target.checked;
  saveState("toggles");
  applyTogglesVisibility();
});

if (toggleNewsCb) toggleNewsCb.addEventListener("change", (e) => {
  state.toggles.news = e.target.checked;
  saveState("toggles");
  applyTogglesVisibility();
  renderNews();
});

toggleReadingCb.addEventListener("change", (e) => {
  state.toggles.reading = e.target.checked;
  saveState("toggles");
  applyTogglesVisibility();
});

// English: The browser chrome reads this flag from the background page and
// hides/shows its window buttons accordingly.
// Español: El chrome del navegador lee este ajuste desde la página de fondo
// y oculta/muestra sus botones de ventana en consecuencia.
if (toggleWindowControlsCb) {
  toggleWindowControlsCb.addEventListener("change", (e) => {
    state.hideWindowControls = e.target.checked;
    saveState("windowControls");
    // English: Tell the background page right away so the chrome does not have
    // to wait for a storage change event.
    // Español: Avisar ya a la página de fondo para que el chrome no tenga que
    // esperar a un evento de cambio de almacenamiento.
    try {
      var sent = browser.runtime.sendMessage({ action: "setWindowControls", hidden: state.hideWindowControls });
      if (sent && sent.catch) sent.catch(function() {});
    } catch(err) {}
  });
}

// Background select click
document.querySelectorAll(".bg-thumb").forEach(thumb => {
  thumb.addEventListener("click", () => {
    state.background = thumb.dataset.bg;
    if (thumb.dataset.bg === "video" && !state.videoBg) {
      document.getElementById("custom-video-input").click();
      return;
    }
    saveState("background");
    applyBackground();
  });
});

// Custom File Background selector
const customBgInput = document.getElementById("custom-bg-input");
customBgInput.addEventListener("change", (e) => {
  const file = e.target.files[0];
  if (file) {
    const reader = new FileReader();
    reader.onload = (event) => {
      state.background = "custom";
      state.customBgData = event.target.result;
      saveState("background");
      saveState("custom-bg");
      applyBackground();
    };
    reader.readAsDataURL(file);
  }
});

// Background video selector
const customVideoInput = document.getElementById("custom-video-input");
customVideoInput.addEventListener("change", (e) => {
  const file = e.target.files[0];
  if (file) {
    const reader = new FileReader();
    reader.onload = (event) => {
      state.background = "video";
      state.videoBg = event.target.result;
      saveState("background");
      saveState("video-bg");
      applyBackground();
    };
    reader.readAsDataURL(file);
  }
});

// Remove background video
const removeVideoBtn = document.getElementById("remove-video-btn");
if (removeVideoBtn) {
  removeVideoBtn.addEventListener("click", () => {
    state.videoBg = "";
    saveState("video-bg");
    applyBackground();
  });
}

// Modal Add Favorite events
const addFavModal = document.getElementById("add-fav-modal");
const favNameInput = document.getElementById("fav-name-input");
const favUrlInput = document.getElementById("fav-url-input");

document.getElementById("fav-cancel-btn").addEventListener("click", () => {
  addFavModal.classList.remove("open");
  favNameInput.value = "";
  favUrlInput.value = "";
});

document.getElementById("fav-save-btn").addEventListener("click", () => {
  let name = favNameInput.value.trim();
  let url = favUrlInput.value.trim();

  if (!url) return;
  if (!name) name = getDomain(url).split(".")[0];

  if (!/^https?:\/\//i.test(url)) {
    url = "https://" + url;
  }

  state.favorites.push({ name, url });
  saveState("favorites");
  renderFavorites();

  addFavModal.classList.remove("open");
  favNameInput.value = "";
  favUrlInput.value = "";
});

// Modal Add Reading item events
const addReadModal = document.getElementById("add-read-modal");
const readTitleInput = document.getElementById("read-title-input");
const readUrlInput = document.getElementById("read-url-input");
const readDescInput = document.getElementById("read-desc-input");

document.getElementById("read-cancel-btn").addEventListener("click", () => {
  addReadModal.classList.remove("open");
  readTitleInput.value = "";
  readUrlInput.value = "";
  readDescInput.value = "";
});

document.getElementById("read-save-btn").addEventListener("click", () => {
  let title = readTitleInput.value.trim();
  let url = readUrlInput.value.trim();
  let desc = readDescInput.value.trim();

  if (!url) return;
  if (!title) title = getDomain(url);

  if (!/^https?:\/\//i.test(url)) {
    url = "https://" + url;
  }

  const domain = getDomain(url);

  state.readingList.push({ title, url, desc, domain });
  saveState("reading");
  renderReadingList();

  addReadModal.classList.remove("open");
  readTitleInput.value = "";
  readUrlInput.value = "";
  readDescInput.value = "";
});

// Render ETP Privacy stats dynamically
function renderPrivacyReport(privacyStats) {
  if (!privacyStats) return;
  
  var blockedEl = document.getElementById("stats-trackers-count");
  if (blockedEl) {
    blockedEl.textContent = privacyStats.totalBlocked || 0;
  }

  // Second stat: data saved, from the same blocker counters.
  var savedEl = document.getElementById("stats-ratio");
  if (savedEl) {
    var bytes = Number(privacyStats.bytesSaved) || 0;
    if (bytes >= 1024 * 1024) {
      var mb = bytes / (1024 * 1024);
      savedEl.textContent = (mb >= 10 ? Math.round(mb) : mb.toFixed(1)) + " MB";
    } else {
      savedEl.textContent = Math.round(bytes / 1024) + " KB";
    }
  }
}

// ─── Native WebExtension Loading ───────────────────────────────
var bridgeEl = document.getElementById("bridge-status");

// Fetch history natively from browser.history
function loadNativeHistory() {
  try {
    browser.history.search({ text: "", maxResults: 15 }).then((historyItems) => {
      var filtered = [];
      for (var i = 0; i < historyItems.length; i++) {
        var item = historyItems[i];
        if (!item.url || item.url.startsWith("about:") || item.url.startsWith("chrome:") || item.url.startsWith("moz-extension:") || item.url.indexOf("newtab.html") !== -1) {
          continue;
        }
        filtered.push({
          title: item.title || getDomain(item.url),
          url: item.url
        });
        if (filtered.length >= 6) break;
      }
      state.history = filtered;
      renderHistory();
      applyTogglesVisibility();
      if (bridgeEl) {
        bridgeEl.textContent = "Extension History: Active ✓";
        bridgeEl.style.opacity = "0.3";
      }
    }).catch((err) => {
      console.warn("browser.history search failed:", err);
    });
  } catch(e) {
    console.warn("browser.history not available:", e);
  }
}

// Privacy counter from Waterfox's own blocker. The browser chrome writes the
// latest value into the background page; this page asks for it.
function markPrivacyBridge() {
  if (bridgeEl) {
    bridgeEl.textContent = "Protection: Active";
    bridgeEl.style.opacity = "0.3";
  }
}

function loadPrivacyStats() {
  // English: The browser opens new tabs with the numbers in the URL.
  // Español: El navegador abre las pestañas nuevas con los números en la URL.
  // English: The numbers may arrive in the URL. Keep them in this tab, then
  // reload without the query, so the address bar shows a clean address.
  // Español: Los números pueden llegar en la URL. Guardarlos en esta pestaña y
  // recargar sin la consulta, para que la barra muestre una dirección limpia.
  try {
    var params = new URLSearchParams(location.search);
    var blockedParam = params.get("blocked");
    if (blockedParam !== null) {
      try {
        sessionStorage.setItem("seafariStats", JSON.stringify({
          totalBlocked: Number(blockedParam) || 0,
          bytesSaved: Number(params.get("saved")) || 0
        }));
      } catch (e) {}
      location.replace(location.pathname);
      return;
    }
    var savedStats = null;
    try { savedStats = sessionStorage.getItem("seafariStats"); } catch (e) {}
    if (savedStats) {
      // English: Show the saved numbers at once, then keep asking for fresh ones.
      // Español: Mostrar los números guardados y seguir pidiendo los nuevos.
      renderPrivacyReport(JSON.parse(savedStats));
      markPrivacyBridge();
    }
  } catch (e) {}

  if (window.realPrivacyStats) {
    renderPrivacyReport(window.realPrivacyStats);
    markPrivacyBridge();
    return;
  }
  try {
    browser.runtime.sendMessage({ type: "seafari-privacy-stats" }).then(function (data) {
      if (data) {
        renderPrivacyReport(data);
        markPrivacyBridge();
      }
    }).catch(function (e) {
      console.warn("Could not get privacy stats from background page:", e);
    });
  } catch(e) {
    console.warn("Could not get privacy stats from background page:", e);
  }
}

// English: The frame script sends fresh blocker numbers with this event.
// Español: El frame script envía los números nuevos del bloqueador con este evento.
document.addEventListener("SeafariPrivacyReady", function (event) {
  if (!event.detail) { return; }
  try {
    var payload = JSON.parse(String(event.detail));
    renderPrivacyReport(payload);
    markPrivacyBridge();
    if (payload && Array.isArray(payload.feeds)) setNewsFeeds(payload.feeds);
  } catch (e) {}
});

// Load data immediately
loadNativeHistory();
loadPrivacyStats();
loadNewsFeeds();
setInterval(loadNewsFeeds, 15000);

// English: Ask the browser chrome for the blocker numbers and feeds. Asking
// repeatedly at the start covers any order of loading; later it is a slow refresh.
// Español: Pedir al chrome del navegador los números del bloqueador y los feeds.
// Pedir varias veces al arrancar cubre cualquier orden de carga; luego es un
// refresco lento.
var statsAsks = 0;
function askBrowserForData() {
  try { document.dispatchEvent(new CustomEvent("SeafariRequestStats")); } catch (e) {}
  statsAsks++;
}
askBrowserForData();
var statsAskTimer = setInterval(function () {
  askBrowserForData();
  if (statsAsks > 10) {
    clearInterval(statsAskTimer);
    setInterval(askBrowserForData, 10000);
  }
}, 1000);

// Poll periodically for history and privacy updates
setInterval(loadNativeHistory, 10000);
setInterval(loadPrivacyStats, 5000);

// Capture image load errors and handle fallbacks dynamically (complying with CSP)
document.addEventListener("error", function(e) {
  var target = e.target;
  if (target && target.tagName === "IMG") {
    if (target.classList.contains("fav-icon")) {
      target.style.display = "none";
      var initialSpan = target.nextElementSibling;
      if (initialSpan && initialSpan.classList.contains("fav-initial")) {
        initialSpan.style.display = "block";
      }
    } else if (target.classList.contains("read-card-icon")) {
      target.src = "seafari.png";
    }
  }
}, true); // Important: capture phase

// English: The window buttons setting only makes sense on Windows, where
// Seafari draws its own traffic lights on the toolbar; Linux uses native ones.
// Español: El ajuste de botones de ventana solo tiene sentido en Windows, donde
// Seafari dibuja sus propios semáforos en la barra; Linux usa los nativos.
(function setupWindowControlsOption() {
  var SEAFARI_PLATFORM = "__SEAFARI_PLATFORM__";
  var section = document.getElementById("window-section");
  if (section && SEAFARI_PLATFORM !== "windows") section.style.display = "none";
})();

// Initial UI setup — load from extension storage / localStorage immediately (favorites, bg, toggles)
loadState();

// ─── PulsarOS promo (Windows only) ─────────────────────────────────────────
// English: navigator.userAgent is overridden with a Safari/macOS UA, so the
// Windows detection is baked in at build time (__SEAFARI_PLATFORM__).
// Español: El UA está sobrescrito con Safari/macOS, así que la detección de
// Windows llega grabada desde el build.
(function setupPulsarPromo() {
  var SEAFARI_PLATFORM = "__SEAFARI_PLATFORM__";
  var section = document.getElementById("section-pulsar");
  if (!section) return;

  var isWindows = SEAFARI_PLATFORM === "windows";
  var isPreview = location.hash === "#pulsar-preview";
  if (!isWindows && !isPreview) return;

  var dismissed = false;
  try { dismissed = localStorage.getItem("seafari.pulsar.promo") === "dismissed"; } catch (e) {}
  if (dismissed && !isPreview) return;

  var spanish = /^es\b/i.test(navigator.language || "");
  var tagline = spanish ? "La verdadera experiencia macOS" : "The true macOS experience";
  var discover = spanish ? "Descubre PulsarOS" : "Discover PulsarOS";
  var link = document.getElementById("pulsar-link");
  var subEl = document.getElementById("pulsar-sub");
  var discoverEl = document.getElementById("pulsar-discover");
  var closeBtn = document.getElementById("pulsar-close");

  if (subEl) subEl.textContent = tagline;
  if (discoverEl) discoverEl.textContent = discover;
  if (link) {
    link.href = spanish ? "https://bittenfruit.inled.es/es/" : "https://bittenfruit.inled.es/";
    link.setAttribute("title", discover);
  }

  if (closeBtn) {
    closeBtn.addEventListener("click", function() {
      section.classList.add("hidden");
      try { localStorage.setItem("seafari.pulsar.promo", "dismissed"); } catch (e) {}
    });
  }

  section.classList.remove("hidden");
})();
