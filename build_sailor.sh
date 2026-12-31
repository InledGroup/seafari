#!/bin/bash
set -e

# Support for architecture selection and build options
ARCH_TYPE="amd64"
SKIP_RPM="false"
TARGET_OS="linux"

# Parse arguments
SAFARI_UA="true"
while [[ "$#" -gt 0 ]]; do
    case $1 in
        --version) VERSION="$2"; shift ;;
        --arch) ARCH_TYPE="$2"; shift ;;
        --os) TARGET_OS="$2"; shift ;;
        --skip-rpm) SKIP_RPM="true" ;;
        --safari-ua) SAFARI_UA="true" ;;
        --no-safari-ua) SAFARI_UA="false" ;;
        *) ARCH_TYPE="$1";;
    esac
    shift
done

if [ "$TARGET_OS" != "linux" ] && [ "$TARGET_OS" != "windows" ]; then
    echo "ERROR: Unsupported OS: $TARGET_OS (use --os linux or --os windows)"
    exit 1
fi

UA_LINE=""
if [ "$SAFARI_UA" == "true" ]; then
    UA_LINE='pref("general.useragent.override", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15");
  pref("general.useragent.vendor", "Apple Computer, Inc.");
  pref("general.useragent.vendorSub", "");
  pref("general.platform.override", "MacIntel");
  pref("general.oscpu.override", "Intel Mac OS X 10.15.7");
  pref("general.appname.override", "Netscape");
  pref("general.appversion.override", "5.0 (Macintosh)");'
fi

if [ -z "${VERSION:-}" ]; then
    echo "ERROR: VERSION is required. Use --version <x.y.z>"
    exit 1
fi
WORKSPACE="build_workspace"
rm -rf "$WORKSPACE"
mkdir -p "$WORKSPACE"

FIREFOX_DIR="$WORKSPACE/firefox"
DIST_DIR="$FIREFOX_DIR/distribution"
EXT_DIR="$DIST_DIR/extensions"
ROOT_DIR=$(pwd)

# Determine download URLs based on architecture
# English: Sailor is built from the official Waterfox release. Waterfox keeps
# Firefox's layout (application.ini, omni.ja, browser/omni.ja), so the same
# patch-and-repack step works. Linux ships a .tar.bz2; Windows ships a 7-Zip SFX
# installer whose core/ directory is the same tree.
# Español: Sailor se construye desde la release oficial de Waterfox. Waterfox
# conserva la estructura de Firefox (application.ini, omni.ja, browser/omni.ja),
# así que el mismo paso de parcheo y recompresión funciona. Linux publica un
# .tar.bz2; Windows publica un instalador SFX de 7-Zip cuyo core/ es el mismo árbol.
if [ -z "${WATERFOX_VERSION:-}" ]; then
    WATERFOX_VERSION=$(curl -fsSL --max-time 25 https://api.github.com/repos/BrowserWorks/Waterfox/releases/latest 2>/dev/null \
        | python3 -c 'import json,sys; print(json.load(sys.stdin).get("tag_name",""))' 2>/dev/null || true)
fi
if [ -z "${WATERFOX_VERSION:-}" ]; then
    echo "WARNING: could not resolve the latest Waterfox version; using the pinned fallback"
    WATERFOX_VERSION="6.7.10"
fi
WATERFOX_VERSION="${WATERFOX_VERSION#v}"
WF_BASE_URL="https://cdn.waterfox.com/waterfox/releases/$WATERFOX_VERSION"
echo "Using Waterfox $WATERFOX_VERSION as Sailor base"

if [ "$TARGET_OS" == "windows" ]; then
    case "$ARCH_TYPE" in
        amd64) WIN_ARCH="WINNT_x86_64"; WIN_PKG_ARCH="x64" ;;
        arm64) WIN_ARCH="WINNT_aarch64"; WIN_PKG_ARCH="arm64" ;;
        *) echo "Unsupported architecture for Windows: $ARCH_TYPE"; exit 1 ;;
    esac
    FF_URL="$WF_BASE_URL/$WIN_ARCH/Waterfox%20Setup%20$WATERFOX_VERSION.exe"
    BASE_ARCHIVE="waterfox-setup.exe"
elif [ "$ARCH_TYPE" == "amd64" ]; then
    FF_URL="$WF_BASE_URL/Linux_x86_64/waterfox-$WATERFOX_VERSION.tar.bz2"
    DEB_ARCH="amd64"
    RPM_ARCH="x86_64"
    APPIMAGE_ARCH="x86_64"
    APPIMAGE_TOOL_URL="https://github.com/AppImage/AppImageKit/releases/download/continuous/appimagetool-x86_64.AppImage"
    BASE_ARCHIVE="waterfox.tar.bz2"
elif [ "$ARCH_TYPE" == "arm64" ]; then
    FF_URL="$WF_BASE_URL/Linux_aarch64/waterfox-$WATERFOX_VERSION.tar.bz2"
    DEB_ARCH="arm64"
    RPM_ARCH="aarch64"
    APPIMAGE_ARCH="aarch64"
    APPIMAGE_TOOL_URL="https://github.com/AppImage/AppImageKit/releases/download/continuous/appimagetool-aarch64.AppImage"
    BASE_ARCHIVE="waterfox.tar.bz2"
else
    echo "Unsupported architecture: $ARCH_TYPE"
    exit 1
fi

# English: Cache the downloaded Sailor base tarball and extensions to speed up repeated builds
# Español: Cachear el tarball de Sailor base descargado y las extensiones para acelerar compilaciones repetidas
CACHE_DIR="$ROOT_DIR/build_cache_$ARCH_TYPE"
mkdir -p "$CACHE_DIR"

# English: Bundle the Tor Expert Bundle so the Tor button works out of the box.
# Windows arm64 has no official Tor Expert Bundle, so the button stays hidden
# there instead of shipping a broken proxy.
# Español: Empaquetar el Tor Expert Bundle para que el botón Tor funcione sin
# instalar nada. Windows arm64 no tiene bundle oficial, así que allí el botón se
# oculta en vez de ofrecer un proxy roto.
TOR_VERSION="16.0.4"
if [ "$TARGET_OS" == "windows" ]; then
    case "$ARCH_TYPE" in
        amd64) TOR_PLATFORM="windows-x86_64" ;;
        *) TOR_PLATFORM="" ;;
    esac
else
    case "$ARCH_TYPE" in
        amd64) TOR_PLATFORM="linux-x86_64" ;;
        arm64) TOR_PLATFORM="linux-aarch64" ;;
        *) TOR_PLATFORM="" ;;
    esac
fi
TOR_BUNDLE=""
if [ -n "$TOR_PLATFORM" ]; then
    TOR_BUNDLE="$CACHE_DIR/tor-expert-bundle-$TOR_PLATFORM-$TOR_VERSION.tar.gz"
    if [ -s "$TOR_BUNDLE" ] && ! tar -tzf "$TOR_BUNDLE" >/dev/null 2>&1; then
        rm -f "$TOR_BUNDLE"
    fi
    if [ ! -s "$TOR_BUNDLE" ]; then
        TOR_URL="https://dist.torproject.org/torbrowser/$TOR_VERSION/tor-expert-bundle-$TOR_PLATFORM-$TOR_VERSION.tar.gz"
        echo "Fetching Tor Expert Bundle ($TOR_PLATFORM)..."
        wget -q "$TOR_URL" -O "$TOR_BUNDLE.tmp" && mv "$TOR_BUNDLE.tmp" "$TOR_BUNDLE" || {
            rm -f "$TOR_BUNDLE.tmp"
            echo "WARNING: could not download Tor; the Tor button will be hidden"
            TOR_BUNDLE=""
        }
    fi
fi

check_tarball() {
    local file="$1"
    if [ -f "$file" ] && [ -s "$file" ]; then
        if tar -tf "$file" >/dev/null 2>&1; then
            return 0
        fi
    fi
    return 1
}

check_xpi() {
    local file="$1"
    if [ -f "$file" ] && [ -s "$file" ]; then
        if unzip -tq "$file" >/dev/null 2>&1; then
            return 0
        fi
    fi
    return 1
}

check_7z() {
    local file="$1"
    if [ -f "$file" ] && [ -s "$file" ]; then
        if 7z l "$file" 2>/dev/null | grep -q 'core/waterfox\.exe'; then
            return 0
        fi
    fi
    return 1
}

if [ "$TARGET_OS" == "windows" ]; then
    if ! command -v 7z >/dev/null 2>&1; then
        echo "ERROR: 7z is required to build the Windows package (install p7zip-full)"
        exit 1
    fi
    if ! check_7z "$CACHE_DIR/$BASE_ARCHIVE"; then
        echo "Downloading fresh Sailor base for Windows ($WIN_ARCH $WATERFOX_VERSION)..."
        rm -f "$CACHE_DIR/$BASE_ARCHIVE" "$CACHE_DIR/$BASE_ARCHIVE.tmp"
        wget -L -O "$CACHE_DIR/$BASE_ARCHIVE.tmp" "$FF_URL"
        if check_7z "$CACHE_DIR/$BASE_ARCHIVE.tmp"; then
            mv "$CACHE_DIR/$BASE_ARCHIVE.tmp" "$CACHE_DIR/$BASE_ARCHIVE"
        else
            echo "ERROR: Downloaded Windows Sailor base is corrupt or incomplete!"
            rm -f "$CACHE_DIR/$BASE_ARCHIVE.tmp"
            exit 1
        fi
    else
        echo "Using cached Windows Sailor base from $CACHE_DIR/$BASE_ARCHIVE"
    fi
elif ! check_tarball "$CACHE_DIR/$BASE_ARCHIVE"; then
    echo "Downloading fresh Sailor base ($ARCH_TYPE)..."
    rm -f "$CACHE_DIR/$BASE_ARCHIVE" "$CACHE_DIR/$BASE_ARCHIVE.tmp"
    wget -L -O "$CACHE_DIR/$BASE_ARCHIVE.tmp" "$FF_URL"
    if check_tarball "$CACHE_DIR/$BASE_ARCHIVE.tmp"; then
        mv "$CACHE_DIR/$BASE_ARCHIVE.tmp" "$CACHE_DIR/$BASE_ARCHIVE"
    else
        echo "ERROR: Downloaded Sailor base tarball is corrupt or incomplete!"
        rm -f "$CACHE_DIR/$BASE_ARCHIVE.tmp"
        exit 1
    fi
else
    echo "Using cached Sailor base tarball from $CACHE_DIR/$BASE_ARCHIVE"
fi

if ! check_xpi "$CACHE_DIR/adaptive_tab_bar_colour.xpi"; then
    echo "Downloading Adaptive Tab Bar Colour..."
    rm -f "$CACHE_DIR/adaptive_tab_bar_colour.xpi"
    wget -O "$CACHE_DIR/adaptive_tab_bar_colour.xpi" "https://addons.mozilla.org/firefox/downloads/file/4704834/adaptive_tab_bar_colour-3.3.2.xpi"
fi

cp "$CACHE_DIR/$BASE_ARCHIVE" "$WORKSPACE/$BASE_ARCHIVE"
cp "$CACHE_DIR/adaptive_tab_bar_colour.xpi" "$WORKSPACE/adaptive_tab_bar_colour.xpi"

# English: uBlock Origin is gone: Waterfox ships its own blocker, so Sailor
# only bundles Adaptive Tab Bar Colour.
# Español: uBlock Origin desaparece: Waterfox trae su propio bloqueador, así
# que Sailor solo empaqueta Adaptive Tab Bar Colour.
if [ "$TARGET_OS" == "windows" ]; then
    echo "Extracting Windows Sailor base (7z SFX)..."
    mkdir -p "$WORKSPACE/win_extract"
    7z x -y -o"$WORKSPACE/win_extract" "$WORKSPACE/$BASE_ARCHIVE" >/dev/null
    if [ ! -d "$WORKSPACE/win_extract/core" ]; then
        echo "ERROR: Unexpected Windows installer layout (missing core/)"
        exit 1
    fi
    mv "$WORKSPACE/win_extract/core" "$WORKSPACE/firefox"
    rm -rf "$WORKSPACE/win_extract"
else
    echo "Extracting Sailor base..."
    mkdir -p "$WORKSPACE/extract"
    tar xf "$WORKSPACE/$BASE_ARCHIVE" -C "$WORKSPACE/extract"
    # English: The tarball top folder is named waterfox-<version>; normalise it
    # so the rest of the script keeps using $FIREFOX_DIR.
    # Español: La carpeta raíz del tarball se llama waterfox-<versión>; se
    # normaliza para que el resto del script siga usando $FIREFOX_DIR.
    WF_TOP_DIR=$(find "$WORKSPACE/extract" -maxdepth 1 -mindepth 1 -type d | head -n1)
    if [ -z "$WF_TOP_DIR" ]; then
        echo "ERROR: unexpected Waterfox tarball layout"
        exit 1
    fi
    mv "$WF_TOP_DIR" "$WORKSPACE/firefox"
    rm -rf "$WORKSPACE/extract"
fi

if [ ! -f "sailor.png" ]; then
    echo "ERROR: sailor.png not found in root directory!"
    exit 1
fi

echo "Configuring Distribution and Policies..."
mkdir -p "$EXT_DIR"
cp -r "$ROOT_DIR/tab-overview" "$FIREFOX_DIR/tab-overview"
cp "$WORKSPACE/adaptive_tab_bar_colour.xpi" "$EXT_DIR/ATBC@EasonWong.xpi"

cat <<EOF > "$DIST_DIR/policies.json"
{
  "policies": {
    "AppUpdateURL": "https://apt.inled.es",
    "DisableAppUpdate": true,
    "DisableDefaultBrowserAgent": true,
    "SearchEngines": {
      "Default": "Brave"
    },
    "Preferences": {
      "waterfox.blocker.allowSearchPartnerAds": { "Value": false, "Status": "locked" },
      "extensions.activeThemeID": { "Value": "default-theme@mozilla.org", "Status": "locked" },
      "browser.theme.waterfox.browserStyle": { "Value": "nova", "Status": "locked" },
      "browser.nova.enabled": { "Value": true, "Status": "locked" },
      "toolkit.legacyUserProfileCustomizations.stylesheets": true,
      "keyword.enabled": true,
      "browser.search.suggest.enabled": true,
      "browser.urlbar.suggest.searches": true,
      "browser.urlbar.showSearchSuggestionsFirst": true,
      "browser.shell.checkDefaultBrowser": false,
      "browser.aboutConfig.showWarning": false,
      "browser.tabs.warnOnClose": false,
      "datareporting.healthreport.uploadEnabled": false,
      "datareporting.policy.dataSubmissionEnabled": false,
      "app.update.auto": false,
      "app.update.enabled": false,
      "browser.startup.homepage": "about:newtab",
      "browser.startup.page": 1,
      "browser.startup.homepage_override.mstone": "ignore",
      "browser.newtabpage.enabled": true,
      "browser.newtabpage.url": "about:newtab",
      "extensions.webextensions.remote": false,
      "browser.newtabpage.activity-stream.enabled": false,
      "browser.newtabpage.activity-stream.showSearch": false,
      "browser.newtabpage.activity-stream.showTopSites": true,
      "browser.newtabpage.activity-stream.feeds.section.topstories": false,
      "browser.newtabpage.activity-stream.feeds.snippets": false,
      "browser.newtabpage.activity-stream.section.highlights.includeBookmarks": false,
      "browser.newtabpage.activity-stream.section.highlights.includeDownloads": false,
      "browser.newtabpage.activity-stream.section.highlights.includeVisited": true,
      "browser.newtabpage.activity-stream.section.highlights.includePocket": false,
      "browser.newtabpage.activity-stream.feeds.section.highlights": true,
      "browser.newtabpage.activity-stream.topSitesRows": 1,
      "browser.newtabpage.activity-stream.highlights.rows": 1,
      "browser.preonboarding.enabled": false,
      "browser.aboutwelcome.enabled": false,
      "browser.aboutwelcome.experimentsGate.enabled": false,
      "browser.startup.upgradeDialog.enabled": false,
      "browser.theme.waterfox.browserStyle": "nova",
      "browser.nova.enabled": true,
      "browser.theme.waterfox.chromeSheet": 0,
      "browser.theme.waterfox.mode": "system",
      "browser.theme.waterfox.color": "default",
      "waterfox.search.suggestions.useProxy": false,
      "browser.search.param.waterfox_attribution_qwant": "",
      "browser.search.param.waterfox_attribution_ddg": "",
      "browser.search.param.waterfox_attribution_ecosia": "",
      "browser.search.param.waterfox_ai_google": "",
      "browser.search.param.waterfox_ai_bing": "",
      "browser.search.param.waterfox_ai_qwant": "",
      "termsofuse.bypassNotification": true,
      "termsofuse.acceptedVersion": 999,
      "datareporting.policy.dataSubmissionPolicyAcceptedVersion": 999,
      "datareporting.policy.dataSubmissionPolicyNotifiedTime": "1",
      "xpinstall.enabled": true,
      "xpinstall.whitelist.required": false,
      "browser.tabs.remote.autostart": true,
      "extensions.webextensions.remote": true
    }
  }
}
EOF

echo "Setting up Autoconfig..."
mkdir -p "$FIREFOX_DIR/defaults/pref"
cat <<'EOF' > "$FIREFOX_DIR/defaults/pref/sailor.js"
// English: Waterfox copies defaults/pref into every new profile, so these
// values reach profiles created later too, not only the first one.
// Español: Waterfox copia defaults/pref en cada perfil nuevo, así que estos
// valores llegan también a los perfiles creados después, no solo al primero.
pref("browser.aboutwelcome.enabled", false);
pref("browser.aboutwelcome.experimentsGate.enabled", false);
pref("startup.homepage_welcome_url", "");
pref("startup.homepage_welcome_url.additional", "");
pref("browser.startup.upgradeDialog.enabled", false);
pref("browser.preonboarding.enabled", false);
pref("browser.shell.checkDefaultBrowser", false);
pref("browser.startup.homepage_override.mstone", "ignore");
pref("waterfox.blocker.allowSearchPartnerAds", false);
pref("browser.search.separatePrivateDefault", false);
pref("browser.theme.waterfox.browserStyle", "nova");
pref("browser.nova.enabled", true);
pref("browser.theme.waterfox.chromeSheet", 0);
pref("browser.theme.waterfox.mode", "system");
pref("browser.theme.waterfox.color", "default");
pref("waterfox.search.suggestions.useProxy", false);
// English: Background tabs may spend less CPU on their timers. Measured with
// 30 tabs (static, timers, canvas animations, polling), average CPU: 10% of a
// core with the defaults (50 and 50, which measured the same as no change),
// 3% with either value alone, 3% with both. Timers still tick every second.
// Español: Las pestañas en segundo plano gastan menos CPU en sus temporizadores.
// Medido con 30 pestañas (estáticas, temporizadores, animaciones de canvas y
// sondeos), CPU media: 10% de un núcleo con los valores por defecto (50 y 50,
// que midieron igual que no cambiar nada), 3% con cualquiera de los dos valores
// y 3% con ambos. Los temporizadores siguen latiendo cada segundo.
pref("dom.timeout.background_budget_regeneration_rate", 25);
pref("dom.timeout.background_throttling_max_budget", 20);
// English: Calls home that Sailor does not need. DNS goes through the system
// resolver (a router or AdGuard filter keeps working), the country is not looked
// up at location.services.mozilla.com, and Sailor is not updated from the
// Waterfox servers: it is updated by installing a Sailor release.
// Español: Llamadas a casa que Sailor no necesita. El DNS va por el resolutor
// del sistema (un filtro de router o de AdGuard sigue funcionando), el país no se
// consulta en location.services.mozilla.com y Sailor no se actualiza desde los
// servidores de Waterfox: se actualiza instalando una release de Sailor.
pref("network.trr.mode", 5);
pref("network.trr.use_ohttp", false);
pref("network.trr.uri", "");
pref("network.trr.ohttp.relay_uri", "");
pref("network.trr.ohttp.config_uri", "");
pref("network.trr.ohttp.uri", "");
pref("browser.region.network.url", "");
pref("browser.region.update.enabled", false);
pref("app.update.enabled", false);
pref("app.update.auto", false);
pref("app.update.service.enabled", false);
pref("app.update.background.enabled", false);
pref("app.update.checkInstallTime", false);
pref("app.update.url.override", "");
pref("extensions.systemAddon.update.url", "");
pref("extensions.systemAddon.update.enabled", false);
EOF
cat <<EOF > "$FIREFOX_DIR/defaults/pref/autoconfig.js"
pref("general.config.filename", "sailor.cfg");
pref("general.config.obscure_value", 0);
pref("general.config.sandbox_enabled", false);
EOF
cat <<EOF > "$FIREFOX_DIR/sailor.cfg"
// seafari configuration
var Services = typeof Services !== "undefined" ? Services : (typeof globalThis !== "undefined" ? globalThis.Services : null);
var ChromeUtils = typeof ChromeUtils !== "undefined" ? ChromeUtils : (typeof globalThis !== "undefined" ? globalThis.ChromeUtils : null);
var logFile = null;
function log(msg) {
  try {
    try {
      dump("[Sailor Config] " + msg + "\n");
    } catch(e) {}
    try {
      Components.classes["@mozilla.org/consoleservice;1"]
                .getService(Components.interfaces.nsIConsoleService)
                .logStringMessage("[Sailor Config] " + msg);
    } catch(e) {}
    if (!logFile) {
      logFile = Components.classes["@mozilla.org/file/directory_service;1"]
                           .getService(Components.interfaces.nsIProperties)
                           .get("ProfD", Components.interfaces.nsIFile);
      logFile.append("seafari-debug.log");
    }
    var fos = Components.classes["@mozilla.org/file/output-stream;1"]
                        .createInstance(Components.interfaces.nsIFileOutputStream);
    fos.init(logFile, 0x02 | 0x08 | 0x10, 438, 0); // write, create, append (438 is decimal for octal 0666)
    var converter = Components.classes["@mozilla.org/intl/converter-output-stream;1"]
                              .createInstance(Components.interfaces.nsIConverterOutputStream);
    converter.init(fos, "UTF-8", 0, 0);
    converter.writeString("[" + new Date().toISOString() + "] " + msg + "\n");
    converter.close();
  } catch(e) {}
}

// English: Version baked at build time; used by the About window and updater.
// Español: Versión grabada en el build; la usan Acerca de y el actualizador.
var SEAFARI_VERSION = "$VERSION";

log("Sailor Autoconfig initialization started (version " + SEAFARI_VERSION + ")");

// English: Copy the Sailor theme into this profile. Waterfox copies
// defaults/profile only when it creates a profile, so existing profiles and
// profiles created before an update need this refresh. The version marker
// avoids copying the theme on every start.
// Español: Copiar el tema de Sailor a este perfil. Waterfox copia
// defaults/profile solo al crear un perfil, así que los perfiles existentes y
// los creados antes de una actualización necesitan este refresco. El marcador
// de versión evita copiar el tema en cada arranque.
try {
  var themeSrc = Components.classes["@mozilla.org/file/directory_service;1"]
                           .getService(Components.interfaces.nsIProperties)
                           .get("GreD", Components.interfaces.nsIFile);
  themeSrc.append("seafari-theme");
  var profDir = Components.classes["@mozilla.org/file/directory_service;1"]
                          .getService(Components.interfaces.nsIProperties)
                          .get("ProfD", Components.interfaces.nsIFile);
  var themeChrome = profDir.clone();
  themeChrome.append("chrome");
  var themeMarker = themeChrome.clone();
  themeMarker.append(".seafari-theme-version");
  var copyTheme = true;
  if (themeMarker.exists() && themeMarker.isFile()) {
    try {
      var mis = Components.classes["@mozilla.org/network/file-input-stream;1"]
                          .createInstance(Components.interfaces.nsIFileInputStream);
      mis.init(themeMarker, 0x01, 0, 0);
      var msstream = Components.classes["@mozilla.org/scriptableinputstream;1"]
                               .createInstance(Components.interfaces.nsIScriptableInputStream);
      msstream.init(mis);
      var markerVersion = msstream.read(msstream.available()).trim();
      msstream.close();
      mis.close();
      copyTheme = (markerVersion !== SEAFARI_VERSION);
    } catch(e) { copyTheme = true; }
  }
  if (themeSrc.exists() && copyTheme) {
    if (themeChrome.exists()) { themeChrome.remove(true); }
    themeChrome.create(Components.interfaces.nsIFile.DIRECTORY_TYPE, 0o755);
    var entries = themeSrc.directoryEntries;
    while (entries.hasMoreElements()) {
      var entry = entries.getNext().QueryInterface(Components.interfaces.nsIFile);
      entry.copyTo(themeChrome, entry.leafName);
    }
    var mfos = Components.classes["@mozilla.org/network/file-output-stream;1"]
                         .createInstance(Components.interfaces.nsIFileOutputStream);
    mfos.init(themeMarker, 0x02 | 0x08 | 0x20, 438, 0);
    mfos.write(SEAFARI_VERSION, SEAFARI_VERSION.length);
    mfos.close();
    log("Theme copied into profile for " + SEAFARI_VERSION);
    // English: Waterfox keeps the same BuildID across the Seafari to Sailor rename,
    // so Firefox would keep using the startup cache of the previous version (old
    // window title, old strings). A new Sailor version asks for it to be rebuilt.
    // Español: Waterfox mantiene el mismo BuildID en el cambio de Seafari a Sailor,
    // así que Firefox seguiría usando la caché de arranque de la versión anterior
    // (título de ventana y textos antiguos). Una versión nueva de Sailor pide
    // que se reconstruya.
    try { Services.appinfo.invalidateCachesOnRestart(); log("Startup caches will be rebuilt"); } catch(e2) {}
  }
} catch(e) {
  log("Theme sync failed: " + e);
}

// English: Remember which profile was the first one of this installation. A
// profile created later (from the profile manager) is "additional": it must
// not offer the old-profile import nor open the version page.
// Español: Recordar cuál fue el primer perfil de esta instalación. Un perfil
// creado después (desde el gestor de perfiles) es "adicional": no debe ofrecer
// importar el perfil antiguo ni abrir la página de versión.
var seafariIsAdditionalProfile = false;
try {
  var firstMarker = profDir.parent.clone();
  firstMarker.append("seafari-first-profile");
  if (firstMarker.exists() && firstMarker.isFile()) {
    var fmis = Components.classes["@mozilla.org/network/file-input-stream;1"]
                         .createInstance(Components.interfaces.nsIFileInputStream);
    fmis.init(firstMarker, 0x01, 0, 0);
    var fmstream = Components.classes["@mozilla.org/scriptableinputstream;1"]
                             .createInstance(Components.interfaces.nsIScriptableInputStream);
    fmstream.init(fmis);
    var firstPath = fmstream.read(fmstream.available()).trim();
    fmstream.close();
    fmis.close();
    // English: A marker that points to a profile that no longer exists is stale
    // (the profile was deleted): this profile becomes the first one.
    // Español: Un marcador que apunta a un perfil que ya no existe está
    // caducado (se borró el perfil): este perfil pasa a ser el primero.
    var firstDir = null;
    try {
      firstDir = Components.classes["@mozilla.org/file/local;1"].createInstance(Components.interfaces.nsIFile);
      firstDir.initWithPath(firstPath);
    } catch(e) { firstDir = null; }
    // English: A stale marker only makes this profile the first one when it is
    // the only Sailor profile left. If other profiles exist, this one was
    // created later (the profile manager) and stays "additional"; otherwise a
    // deleted first profile made every new profile repeat the welcome flow.
    // Español: Un marcador caducado solo convierte este perfil en el primero si
    // es el único perfil de Sailor que queda. Si hay otros, este se creó
    // después (gestor de perfiles) y sigue siendo "adicional"; si no, borrar el
    // primer perfil hacía que cada perfil nuevo repitiera el flujo de bienvenida.
    var otherProfiles = 0;
    try {
      var sibs = profDir.parent.directoryEntries;
      while (sibs.hasMoreElements()) {
        var sib = sibs.getNext().QueryInterface(Components.interfaces.nsIFile);
        if (sib.path === profDir.path || !sib.isDirectory()) continue;
        var sibPrefs = sib.clone(); sibPrefs.append("prefs.js");
        if (sibPrefs.exists()) otherProfiles++;
      }
    } catch(e) {}
    if (firstPath && firstDir && firstDir.exists() && firstPath !== profDir.path) {
      seafariIsAdditionalProfile = true;
    } else if (firstPath !== profDir.path && otherProfiles > 0) {
      seafariIsAdditionalProfile = true;
    } else if (firstPath !== profDir.path) {
      var rfos = Components.classes["@mozilla.org/network/file-output-stream;1"]
                           .createInstance(Components.interfaces.nsIFileOutputStream);
      rfos.init(firstMarker, 0x02 | 0x08 | 0x20, 438, 0);
      rfos.write(profDir.path, profDir.path.length);
      rfos.close();
    }
  } else {
    var fmfos = Components.classes["@mozilla.org/network/file-output-stream;1"]
                          .createInstance(Components.interfaces.nsIFileOutputStream);
    fmfos.init(firstMarker, 0x02 | 0x08 | 0x20, 438, 0);
    fmfos.write(profDir.path, profDir.path.length);
    fmfos.close();
  }
} catch(e) {
  log("First profile marker failed: " + e);
}
log("Additional profile: " + seafariIsAdditionalProfile);

// English: On the first start, offer to bring the previous Sailor profile
// over. The answer is asked once and the old profile is never deleted.
// Español: En el primer arranque, ofrecer traer el perfil anterior de Sailor.
// Se pregunta una sola vez y el perfil antiguo nunca se borra.
try {
  var migratePrefs = Components.classes["@mozilla.org/preferences-service;1"]
                               .getService(Components.interfaces.nsIPrefBranch);
  var legacyDir = null;
  try {
    if (Services.appinfo.OS === "WINNT") {
        // English: The old Windows build kept the profile files directly in
        // %APPDATA%\Seafari; the new build keeps profiles under
        // %APPDATA%\Waterfox\Profiles, so the old folder is named explicitly.
        // Español: La build antigua de Windows guardaba los archivos del perfil
        // directamente en %APPDATA%\Seafari; la nueva los guarda en
        // %APPDATA%\Waterfox\Profiles, así que se nombra la carpeta antigua.
        legacyDir = Components.classes["@mozilla.org/file/directory_service;1"]
                              .getService(Components.interfaces.nsIProperties)
                              .get("AppData", Components.interfaces.nsIFile);
        legacyDir.append("Seafari");
      } else {
        legacyDir = Components.classes["@mozilla.org/file/directory_service;1"]
                              .getService(Components.interfaces.nsIProperties)
                              .get("Home", Components.interfaces.nsIFile);
      legacyDir.append(".mozilla");
      legacyDir.append("seafari-profile");
    }
  } catch(e) { legacyDir = null; }
  var legacyMarker = null;
  if (legacyDir) { legacyMarker = legacyDir.clone(); legacyMarker.append("prefs.js"); }
  var legacyValid = !!(legacyDir && legacyMarker.exists() && legacyDir.path !== profDir.path);

  // English: The copy runs at startup, before the profile databases open, so
  // places.sqlite, cookies.sqlite and logins.json are not locked. The prompt
  // only records the answer; the next start does the work.
  // Español: La copia se hace al arrancar, antes de abrir las bases de datos
  // del perfil, para que places.sqlite, cookies.sqlite y logins.json no estén
  // bloqueadas. El aviso solo guarda la respuesta; el siguiente arranque copia.
  var seafariMigrateCopy = function() {
    // English: Copy the whole old profile (bookmarks, history, cookies,
    // passwords, extensions) except settings and caches, so the new profile
    // keeps Sailor's own prefs and theme.
    // Español: Copiar el perfil antiguo entero (marcadores, historial, cookies,
    // contraseñas, extensiones) salvo ajustes y cachés, para que el perfil
    // nuevo conserve las prefs y el tema de Sailor.
    var skipNames = ["prefs.js", "user.js", "chrome", "compatibility.ini",
                     "cache2", "startupCache", "shader-cache", "crashes",
                     "datareporting", "sessionstore-backups", "lock",
                     ".parentlock", "parent.lock", "seafari-first-profile",
                     "Profiles", "Profile Groups", "profiles.ini", "installs.ini",
                     "seafari-first-run.done"];
    var copied = 0;
    try {
      var entries = legacyDir.directoryEntries;
      while (entries.hasMoreElements()) {
        var src = entries.getNext().QueryInterface(Components.interfaces.nsIFile);
        if (skipNames.indexOf(src.leafName) !== -1) { continue; }
        // English: The old profile-group database belongs to the old profile.
        // Español: La base de datos del grupo de perfiles antiguo es del perfil antiguo.
        if (/^[0-9a-f]{8}\.sqlite/.test(src.leafName)) { continue; }
        try {
          var dst = profDir.clone(); dst.append(src.leafName);
          if (dst.exists()) { dst.remove(true); }
          src.copyTo(profDir, src.leafName);
          copied++;
        } catch(e) { log("Migration skipped " + src.leafName + ": " + e); }
      }
    } catch(e) { log("Migration listing failed: " + e); }
    log("Migrated " + copied + " item(s) from " + legacyDir.path);
    return copied;
  };

  var migratePending = false;
  try { migratePending = migratePrefs.getBoolPref("seafari.migrate.pending", false); } catch(e) {}
  if (migratePending && legacyValid) {
    seafariMigrateCopy();
    try { migratePrefs.setBoolPref("seafari.migrate.pending", false); } catch(e) {}
  } else if (migratePending) {
    try { migratePrefs.setBoolPref("seafari.migrate.pending", false); } catch(e) {}
  }

  var migrateAsked = false;
  try { migrateAsked = migratePrefs.getBoolPref("seafari.migrate.asked"); } catch(e) {}
  if (!migrateAsked) {
    if (legacyValid && !seafariIsAdditionalProfile) {
      var migrateObserver = {
        observe: function() {
          try {
            Services.obs.removeObserver(migrateObserver, "sessionstore-windows-restored");
            var choice = Services.prompt.confirm(
              null,
              "Sailor",
              "Sailor found the profile of the previous version:\n\n" + legacyDir.path +
              "\n\nCopy its bookmarks, history, cookies and passwords into this profile?\n" +
              "The old profile is kept untouched."
            );
            if (choice) {
              // English: Do the copy on the next start, when the databases are
              // closed. Until then nothing in the old profile is touched.
              // Español: Hacer la copia en el siguiente arranque, con las bases
              // de datos cerradas. Hasta entonces no se toca el perfil antiguo.
              try { migratePrefs.setBoolPref("seafari.migrate.pending", true); } catch(e) {}
              try {
                Services.prompt.alert(null, "Sailor",
                  "Your data will be copied at the next start.\nRestart Sailor to finish.\n\nThe old profile was kept at:\n" + legacyDir.path);
              } catch(e) {}
            }
          } catch(e) { log("Migration prompt failed: " + e); }
          try { migratePrefs.setBoolPref("seafari.migrate.asked", true); } catch(e) {}
        }
      };
      Services.obs.addObserver(migrateObserver, "sessionstore-windows-restored", false);
    } else {
      migratePrefs.setBoolPref("seafari.migrate.asked", true);
    }
  }
} catch(e) {
  log("Profile migration setup failed: " + e);
}

// English: The new tab page reads Waterfox's own global blocker counters. The
// browser keeps them in the pref waterfox.blocker.globalStats, so there is no
// observer to wire and nothing leaves the profile.
// Español: La nueva pestaña lee los contadores globales del bloqueador de
// Waterfox. El navegador los guarda en la pref waterfox.blocker.globalStats,
// así que no hay observador que conectar y nada sale del perfil.
// English: Apply the first-run choices (language and search engine) sent by
// welcome.html. Called from a listener attached to the page itself, because
// content events do not always reach the chrome window.
// Español: Aplicar las decisiones del primer arranque (idioma y buscador) que
// envía welcome.html. Se llama desde un escuchador puesto en la propia página,
// porque los eventos del contenido no siempre llegan a la ventana del chrome.
var applySailorSetup = function(raw) {
  try {
    var setupData = raw ? JSON.parse(String(raw)) : {};
    var setupPrefs = Components.classes["@mozilla.org/preferences-service;1"]
                                .getService(Components.interfaces.nsIPrefBranch);
    var setupLang = setupData.lang ? String(setupData.lang) : "";
    if (setupLang) {
      var baseLang = setupLang.split("-")[0];
      try { setupPrefs.setCharPref("intl.locale.requested", setupLang); } catch(e) {}
      var acceptList = setupLang + "," + baseLang + ",en-US,en";
      var acceptSeen = {};
      var acceptClean = acceptList.split(",").filter(function(tag) {
        if (!tag || acceptSeen[tag]) { return false; }
        acceptSeen[tag] = true;
        return true;
      }).join(",");
      try { setupPrefs.setCharPref("intl.accept_languages", acceptClean); } catch(e) {}
    } else {
      try { setupPrefs.setCharPref("intl.locale.requested", ""); } catch(e) {}
      try { setupPrefs.setCharPref("intl.accept_languages", "en-US,en"); } catch(e) {}
    }
    // English: Web push goes through Mozilla's push service, so it is asked.
    // Español: Las notificaciones push pasan por el servicio de Mozilla, así que se pregunta.
    if (typeof setupData.push === "boolean") {
      try { setupPrefs.setBoolPref("dom.push.enabled", setupData.push); } catch(e) {}
      try { setupPrefs.setBoolPref("dom.push.connection.enabled", setupData.push); } catch(e) {}
    }
    var setupEngineName = setupData.engine ? String(setupData.engine) : "";
    var searchService = null;
    try {
      var browserWin = Components.classes["@mozilla.org/appshell/window-mediator;1"]
                                 .getService(Components.interfaces.nsIWindowMediator)
                                 .getMostRecentWindow("navigator:browser");
      log("Search window: " + (browserWin ? "found" : "missing"));
      if (browserWin && browserWin.Services) {
        log("Window Services.search: " + typeof browserWin.Services.search);
        if (browserWin.Services.search) {
          searchService = browserWin.Services.search;
        }
      }
    } catch(e) { log("Search service via window failed: " + e); }
    if (!searchService) {
      try {
        searchService = ChromeUtils.importESModule("moz-src:///toolkit/components/search/SearchService.sys.mjs").SearchService;
      } catch(e) { log("Search service import failed: " + e); }
    }
    if (!searchService) {
      try {
        searchService = Components.classes["@mozilla.org/search/search-service;1"]
                                  .getService(Components.interfaces.nsISearchService);
      } catch(e) { log("Search service XPCOM failed: " + e); }
    }
    var applySetupEngine = function(engine) {
      if (!engine || !searchService) { return; }
      var done = function() {
        try { setupPrefs.setCharPref("browser.search.defaultenginename", setupEngineName); } catch(e) {}
        // English: The address bar placeholder is cached in these prefs and only
        // refreshes later, so update them and every open window now.
        // Español: El texto de la barra de direcciones se guarda en estas prefs
        // y solo se refresca más tarde, así que se actualizan ahora, junto con
        // las ventanas abiertas.
        try { setupPrefs.setCharPref("browser.urlbar.placeholderName", setupEngineName); } catch(e) {}
        try { setupPrefs.setCharPref("browser.urlbar.placeholderName.private", setupEngineName); } catch(e) {}
        try { setupPrefs.setBoolPref("browser.search.separatePrivateDefault", false); } catch(e) {}
        try {
          var phWins = Services.wm.getEnumerator("navigator:browser");
          while (phWins.hasMoreElements()) {
            var phWin = phWins.getNext();
            try { phWin.gURLBar._updatePlaceholderFromDefaultEngine(); } catch(e) {}
          }
        } catch(e) { log("Placeholder refresh failed: " + e); }
        try { log("Default engine is now: " + (searchService.defaultEngine && searchService.defaultEngine.name)); } catch(e) {}
      };
      try {
        var pending = searchService.setDefault(engine, 0);
        if (pending && pending.then) {
          pending.then(done).catch(function(e) { log("setDefault failed: " + e); });
        } else {
          done();
        }
      } catch(e) {
        try { searchService.defaultEngine = engine; } catch(e2) { log("setDefault threw: " + e); }
        done();
      }
    };
    if (setupEngineName) {
      try {
        var foundEngine = searchService.getEngineByName(setupEngineName);
        if (foundEngine && typeof foundEngine.then === "function") {
          foundEngine.then(applySetupEngine);
        } else {
          applySetupEngine(foundEngine);
        }
      } catch(e) {
        log("Search engine lookup failed: " + e);
      }
    }
    // English: Country (kept for the news feed) and profile colour from the wizard.
    // Español: País (se guarda para el feed de noticias) y color del perfil del asistente.
    if (setupData.country) {
      try { setupPrefs.setCharPref("sailor.country", String(setupData.country)); } catch(e) {}
    }
    if (setupData.color && /^[a-z]+$/.test(String(setupData.color))) {
      try { setupPrefs.setCharPref("browser.theme.waterfox.color", String(setupData.color)); } catch(e) {}
    }
    setupPrefs.setBoolPref("seafari.setup.done", true);
    setupPrefs.setBoolPref("seafari.setup.completed", true);
    log("Setup saved: lang=" + setupLang + " engine=" + setupEngineName);
  } catch(e) {
    log("applySailorSetup error: " + e);
  }
};

var readGlobalBlockerStats = function() {
  var result = { totalBlocked: 0, bytesSaved: 0 };
  var liveTotal = 0;
  var prefTotal = 0;
  // English: Live counters from the blocker service (in memory).
  // Español: Contadores en vivo del servicio del bloqueador (en memoria).
  try {
    var blockerModule = ChromeUtils.importESModule("resource:///modules/WaterfoxBlockerService.sys.mjs");
    var live = blockerModule.WaterfoxBlockerService.getGlobalStats();
    if (live) {
      liveTotal = Math.max(0, Number(live.totalBlocked) || 0);
      result.bytesSaved = Math.max(0, Number(live.bytesSaved) || 0);
    }
  } catch(e) {
    if (!readGlobalBlockerStats._warned) { readGlobalBlockerStats._warned = true; log("Blocker stats: live read failed: " + e); }
  }
  try {
    var raw = Services.prefs.getStringPref("waterfox.blocker.globalStats", "");
    if (raw) {
      prefTotal = Math.max(0, Number(JSON.parse(raw).totalBlocked) || 0);
    }
  } catch(e) {}
  // English: Waterfox may start a session with its counter at zero, so keep the
  // highest total seen and never show less than that.
  // Español: Waterfox puede empezar una sesión con el contador a cero, así que se
  // guarda el total más alto visto y nunca se muestra menos.
  var kept = 0;
  try { kept = Services.prefs.getIntPref("seafari.blocker.total", 0); } catch(e) {}
  var total = Math.max(liveTotal, prefTotal, kept);
  if (total > kept) {
    try { Services.prefs.setIntPref("seafari.blocker.total", total); } catch(e) {}
  }
  if (!readGlobalBlockerStats._logged) {
    readGlobalBlockerStats._logged = true;
    log("Blocker stats: live=" + liveTotal + " pref=" + prefTotal + " kept=" + kept);
  }
  result.totalBlocked = total;
  if (!result.bytesSaved || liveTotal !== total) { result.bytesSaved = total * 12 * 1024; }
  return result;
};

// English: The feeds the user subscribed to in Waterfox's Feeds reader. The new
// tab shows news from them and Sailor adds none of its own.
// Español: Los feeds a los que el usuario se suscribió en el lector de Feeds de
// Waterfox. La nueva pestaña muestra noticias de ellos y Sailor no añade ninguno.
// English: Private windows search with the engine the user chose for normal
// windows, not a separate one. Applied once, so the user can still turn the
// separate private engine back on in Settings.
// Español: Las ventanas privadas buscan con el motor que el usuario eligió para
// las normales, no con uno aparte. Se aplica una vez, así el usuario puede volver
// a activar el motor privado separado desde Ajustes.
try {
  if (!Services.prefs.getBoolPref("seafari.private.search.unified", false)) {
    Services.prefs.setBoolPref("browser.search.separatePrivateDefault", false);
    Services.prefs.setBoolPref("seafari.private.search.unified", true);
  }
} catch(e) {}

var seafariStatsListenerAdded = false;
  var seafariStatsRequests = 0;
var seafariFeedsInit = false;
var readUserFeeds = function() {
  var list = [];
  // English: LiveBookmarks only answers after init() finishes, and nothing starts
  // it until the Feeds sidebar opens. Start it here and, meanwhile, read the
  // subscriptions file of the profile directly.
  // Español: LiveBookmarks solo responde cuando init() termina y nada lo arranca
  // hasta abrir el panel de Feeds. Se arranca aquí y, mientras, se lee directamente
  // el fichero de suscripciones del perfil.
  try {
    var lb = ChromeUtils.importESModule("resource:///modules/LiveBookmarks.sys.mjs").LiveBookmarks;
    if (!seafariFeedsInit) {
      seafariFeedsInit = true;
      try { lb.init().catch(function(e) { log("Feeds: init failed: " + e); }); } catch(e) {}
    }
    list = lb.list().map(function(sub) {
      return { title: String(sub.title || ""), url: String(sub.feedURL || "") };
    });
  } catch(e) {
    try {
      var file = Services.dirsvc.get("ProfD", Components.interfaces.nsIFile);
      file.append("waterfox-live-bookmarks.json");
      if (file.exists()) {
        var fis = Components.classes["@mozilla.org/network/file-input-stream;1"]
          .createInstance(Components.interfaces.nsIFileInputStream);
        fis.init(file, 0x01, 0, 0);
        var cis = Components.classes["@mozilla.org/intl/converter-input-stream;1"]
          .createInstance(Components.interfaces.nsIConverterInputStream);
        cis.init(fis, "UTF-8", 0, 0);
        var text = "", chunk = {};
        while (cis.readString(65536, chunk) != 0) { text += chunk.value; }
        cis.close();
        var data = JSON.parse(text);
        list = (data.subscriptions || []).map(function(sub) {
          return { title: String(sub.title || ""), url: String(sub.feedURL || "") };
        });
      }
    } catch(err) {
      log("Feeds: could not read subscriptions: " + err);
    }
  }
  list = list.filter(function(f) { return /^https?:\/\//i.test(f.url); });
  if (readUserFeeds._last !== list.length) {
    readUserFeeds._last = list.length;
    log("Feeds: " + list.length + " subscription(s) for the new tab");
  }
  return list;
};

try {
  // Set custom new tab page to chrome/newtab.html inside user profile
  var file = Components.classes["@mozilla.org/file/directory_service;1"]
                       .getService(Components.interfaces.nsIProperties)
                       .get("ProfD", Components.interfaces.nsIFile);
  file.append("chrome");
  file.append("newtab.html");
  var ioService = Components.classes["@mozilla.org/network/io-service;1"]
                            .getService(Components.interfaces.nsIIOService);
  var newtabURI = ioService.newFileURI(file).spec;
  log("New tab URI resolved to: " + newtabURI);

  // Method 1: XPCOM pref branch — most reliable, available very early in startup
  try {
    var prefBranch = Components.classes["@mozilla.org/preferences-service;1"]
                               .getService(Components.interfaces.nsIPrefBranch);
    prefBranch.setCharPref("browser.newtabpage.url", newtabURI);
    log("Set browser.newtabpage.url via nsIPrefBranch");
  } catch(e) {
    log("nsIPrefBranch setCharPref failed: " + e);
  }

  // Method 2: AboutNewTab module — backup approach
  try {
    ChromeUtils.importESModule("resource:///modules/AboutNewTab.sys.mjs").AboutNewTab.newTabURL = newtabURI;
    log("Set AboutNewTab.newTabURL via ESM");
  } catch(e) {
    try {
      var AboutNewTab = Components.utils.import("resource:///modules/AboutNewTab.jsm", {}).AboutNewTab;
      AboutNewTab.newTabURL = newtabURI;
      log("Set AboutNewTab.newTabURL via JSM");
    } catch(err) {
      log("AboutNewTab fallback also failed: " + err);
    }
  }
} catch(e) {
  log("Error in newtab setup: " + e);
}

// English: Show the "What's new" welcome page once per installed version
// (first install or after an update). The seen version is stored in the
// profile prefs, so restarting the browser does not reopen it.
// Español: Mostrar la página de novedades una sola vez por versión instalada
// (primera instalación o tras una actualización). La versión vista se guarda
// en las prefs del perfil, así reiniciar el navegador no la vuelve a abrir.
try {
  var welcomePrefs = Components.classes["@mozilla.org/preferences-service;1"]
                               .getService(Components.interfaces.nsIPrefBranch);
  var welcomeSeen = "";
  try { welcomeSeen = welcomePrefs.getCharPref("seafari.welcome.version"); } catch(e) {}
  // English: "completed" is the key of the language and search engine setup.
  // The old "done" key was also set by builds that skipped the setup by
  // mistake, so it is no longer trusted.
  // Español: "completed" es la clave del asistente de idioma y buscador. La
  // clave antigua "done" también la dejaban puesta builds que se saltaban el
  // asistente por error, así que ya no se fía de ella.
  var setupDone = false;
  try { setupDone = welcomePrefs.getBoolPref("seafari.setup.completed"); } catch(e) {}
  // English: The page opens once per version. The first-run setup questions
  // only appear on a truly new profile, never again on later starts.
  // Español: La página se abre una vez por versión. Las preguntas del primer
  // arranque solo salen en un perfil nuevo, nunca en arranques posteriores.
  // English: Additional profiles never open the version page; the profile
  // manager has its own page for them.
  // Español: Los perfiles adicionales nunca abren la página de versión; el
  // gestor de perfiles ya tiene su propia página.
  if (seafariIsAdditionalProfile) {
    try { welcomePrefs.setCharPref("seafari.welcome.version", SEAFARI_VERSION); } catch(e) {}
    try { welcomePrefs.setBoolPref("seafari.setup.completed", true); } catch(e) {}
  } else if (welcomeSeen !== SEAFARI_VERSION) {
    // English: On a brand new first profile the page also asks the UI language
    // and the search engine (setup=1). It is asked once: the flag is set now, so
    // closing the tab without answering does not ask again.
    // Español: En el primer perfil nuevo la página pregunta además el idioma de
    // la interfaz y el buscador (setup=1). Se pregunta una vez: la marca se pone
    // ya, así que cerrar la pestaña sin responder no vuelve a preguntar.
    var setupFirstRun = !setupDone;
    if (setupFirstRun) {
      // English: Push stays off until the user says yes in the setup dialog.
      // Español: El push queda apagado hasta que el usuario diga que sí en el asistente.
      try { welcomePrefs.setBoolPref("dom.push.enabled", false); } catch(e) {}
      try { welcomePrefs.setBoolPref("dom.push.connection.enabled", false); } catch(e) {}
    }
    try { welcomePrefs.setBoolPref("seafari.setup.completed", true); } catch(e) {}
    // English: Someone who already used Seafari (setup done before this run) sees
    // the rename notice once; a brand new profile sees the wizard instead.
    // Español: Quien ya usaba Seafari (asistente hecho antes de este arranque) ve
    // una vez el aviso del cambio de nombre; un perfil nuevo ve el asistente.
    var sailorMigrated = false;
    try { sailorMigrated = welcomePrefs.getBoolPref("sailor.migrated"); } catch(e) {}
    var sailorMigrate = !setupFirstRun && !sailorMigrated;
    try { welcomePrefs.setBoolPref("sailor.migrated", true); } catch(e) {}
    var welcomeFile = Components.classes["@mozilla.org/file/directory_service;1"]
                                .getService(Components.interfaces.nsIProperties)
                                .get("ProfD", Components.interfaces.nsIFile);
    welcomeFile.append("chrome");
    welcomeFile.append("welcome.html");
    if (welcomeFile.exists()) {
      var welcomeURI = Components.classes["@mozilla.org/network/io-service;1"]
                                 .getService(Components.interfaces.nsIIOService)
                                 .newFileURI(welcomeFile).spec +
                                 "?v=" + encodeURIComponent(SEAFARI_VERSION) +
                                 (setupFirstRun ? "&setup=1" : "") +
                                 (sailorMigrate ? "&migrate=1" : "");
      var welcomeOpened = false;
      // English: Keep the timers in script scope so they cannot be collected.
      // Español: Mantener los temporizadores en el ámbito del script para que no se recojan.
      var welcomeSettleTimer = null;
      var welcomeFallbackTimer = null;

      // English: Open the tab only after session restore has finished. Adding it
      // while the window is still restoring gets the tab replaced by the restored
      // ones, which looked like the page "opened" but never showed up.
      // Español: Abrir la pestaña solo cuando termine la restauración de sesión.
      // Añadirla mientras la ventana aún se restaura hace que las pestañas
      // restauradas la sustituyan, y parece que la página "se abrió" sin verse.
      var openWelcome = function() {
        if (welcomeOpened) return;
        var win = null;
        try {
          win = Components.classes["@mozilla.org/appshell/window-mediator;1"]
                          .getService(Components.interfaces.nsIWindowMediator)
                          .getMostRecentWindow("navigator:browser");
        } catch(e) {}
        if (!win || !win.gBrowser) return;
        // English: Someone coming from Seafari gets a small, simple window with the
        // rename notice instead of a tab; if it cannot open, the tab is used.
        // Español: Quien viene de Seafari recibe una ventana pequeña y simple con
        // el aviso del cambio de nombre en vez de una pestaña; si no abre, se usa la pestaña.
        if (welcomeURI.indexOf("&migrate=1") !== -1) {
          try {
            var miniWin = win.open(welcomeURI + "&compact=1", "sailor-aviso",
                                   "popup=yes,width=520,height=470,left=" +
                                   Math.max(0, Math.round((win.screen.width - 520) / 2)) + ",top=" +
                                   Math.max(0, Math.round((win.screen.height - 470) / 3)));
            if (miniWin) {
              welcomeOpened = true;
              welcomePrefs.setCharPref("seafari.welcome.version", SEAFARI_VERSION);
              log("Rename notice window opened for " + SEAFARI_VERSION);
              try {
                Components.classes["@mozilla.org/observer-service;1"]
                          .getService(Components.interfaces.nsIObserverService)
                          .removeObserver(welcomeObserver, "sessionstore-windows-restored");
              } catch(e) {}
              return;
            }
          } catch(e) { log("Rename notice window failed: " + e); }
        }
        try {
          var tab = win.gBrowser.addTrustedTab(welcomeURI, {
            triggeringPrincipal: Services.scriptSecurityManager.getSystemPrincipal(),
            inBackground: false
          });
          try { win.gBrowser.selectedTab = tab; } catch(e) {}
          try { win.focus(); } catch(e) {}
          welcomeOpened = true;
          welcomePrefs.setCharPref("seafari.welcome.version", SEAFARI_VERSION);
          log("Welcome page opened for " + SEAFARI_VERSION);
        } catch(e) {
          log("Welcome tab failed: " + e);
        }
        try {
          Components.classes["@mozilla.org/observer-service;1"]
                    .getService(Components.interfaces.nsIObserverService)
                    .removeObserver(welcomeObserver, "sessionstore-windows-restored");
        } catch(e) {}
      };

      var welcomeObserver = {
        observe: function(aSubject, aTopic) {
          if (aTopic !== "sessionstore-windows-restored") return;
          try {
            // English: brief settle time so the restored tab strip is painted first.
            // Español: pequeño margen para que la barra de pestañas esté pintada.
            var settle = Components.classes["@mozilla.org/timer;1"]
                                   .createInstance(Components.interfaces.nsITimer);
            settle.initWithCallback({ notify: function() { openWelcome(); } },
                                    500, Components.interfaces.nsITimer.TYPE_ONE_SHOT);
            welcomeSettleTimer = settle;
          } catch(e) {
            openWelcome();
          }
        }
      };
      var welcomeObsSvc = Components.classes["@mozilla.org/observer-service;1"]
                                    .getService(Components.interfaces.nsIObserverService);
      welcomeObsSvc.addObserver(welcomeObserver, "sessionstore-windows-restored", false);

      // English: fallback in case the restore notification never arrives.
      // Español: respaldo por si la notificación de restauración nunca llega.
      try {
        var welcomeFallback = Components.classes["@mozilla.org/timer;1"]
                                        .createInstance(Components.interfaces.nsITimer);
        welcomeFallback.initWithCallback({ notify: function() { openWelcome(); } },
                                         8000, Components.interfaces.nsITimer.TYPE_ONE_SHOT);
        welcomeFallbackTimer = welcomeFallback;
      } catch(e) {}
    } else {
      log("Welcome page missing at " + welcomeFile.path);
    }
  }
} catch(e) {
  log("Welcome setup failed: " + e);
}

// English: Calls home that Sailor does not need. These are set on the default
// branch from here because the Waterfox preference files inside omni.ja load
// after defaults/pref/sailor.js and would win there. A user value in
// about:config still wins over them.
// Español: Llamadas a casa que Sailor no necesita. Se fijan en la rama por
// defecto desde aquí porque los ficheros de prefs de Waterfox dentro de omni.ja
// se cargan después de defaults/pref/sailor.js y ganarían allí. Un valor del
// usuario en about:config sigue ganando a estos.
try {
  var privacyDefaults = {
    "network.trr.mode": 5,
    "network.trr.use_ohttp": false,
    "network.trr.uri": "",
    "network.trr.ohttp.relay_uri": "",
    "network.trr.ohttp.config_uri": "",
    "network.trr.ohttp.uri": "",
    "browser.region.network.url": "",
    "browser.region.update.enabled": false,
    "app.update.enabled": false,
    "app.update.auto": false,
    "app.update.service.enabled": false,
    "app.update.background.enabled": false,
    "app.update.checkInstallTime": false,
    "app.update.url.override": "",
    "extensions.systemAddon.update.url": "",
    "extensions.systemAddon.update.enabled": false,
    "security.remote_settings.crlite_filters.enabled": false
  };
  var privacyBranch = Services.prefs.getDefaultBranch("");
  Object.keys(privacyDefaults).forEach(function(name) {
    var value = privacyDefaults[name];
    try {
      if (typeof value === "number") { privacyBranch.setIntPref(name, value); }
      else if (typeof value === "boolean") { privacyBranch.setBoolPref(name, value); }
      else { privacyBranch.setStringPref(name, value); }
    } catch(e) { log("Privacy default failed for " + name + ": " + e); }
  });
} catch(e) {
  log("Privacy defaults failed: " + e);
}

try {
  // English: Set default preferences to ensure search engine and suggestions work properly
  // Español: Establecer preferencias predeterminadas para asegurar que el motor de búsqueda y sugerencias funcionen bien
  pref("keyword.enabled", true);
  pref("browser.search.suggest.enabled", true);
  pref("browser.urlbar.suggest.searches", true);
  pref("browser.urlbar.showSearchSuggestionsFirst", true);
  pref("browser.search.defaultEngine.US", "Brave");
  pref("browser.search.order.1", "Brave");
  pref("browser.fixup.alternate.enabled", false);
  pref("browser.urlbar.dnsResolveSingleWordsAfterSearch", 0);
  pref("widget.gtk.global-menu.enabled", true);
  pref("widget.use-xdg-desktop-portal.menubar", true);
  pref("browser.startup.page", 1);
  pref("browser.startup.homepage_override.mstone", "ignore");
  pref("browser.newtabpage.activity-stream.enabled", false);
  pref("browser.dom.window.dump.enabled", true);
  pref("browser.preonboarding.enabled", true);
  pref("termsofuse.bypassNotification", true);
  pref("termsofuse.acceptedVersion", 999);
  pref("datareporting.policy.dataSubmissionEnabled", false);
  pref("datareporting.policy.dataSubmissionPolicyAcceptedVersion", 999);
  pref("datareporting.policy.dataSubmissionPolicyNotifiedTime", "1");
  pref("browser.aboutwelcome.enabled", false);
  pref("browser.aboutwelcome.experimentsGate.enabled", false);
  pref("xpinstall.enabled", true);
  pref("xpinstall.whitelist.required", false);
  pref("browser.tabs.remote.autostart", true);
  pref("extensions.webextensions.remote", true);
  try {
    var amoUri = Services.io.newURI("https://addons.mozilla.org");
    var amoPrincipal = Services.scriptSecurityManager.createContentPrincipal(amoUri, {});
    Services.perms.addFromPrincipal(amoPrincipal, "install", Components.interfaces.nsIPermissionManager.ALLOW_ACTION);
  } catch(e) {}
  // English: the macOS Safari identity is opt-in: only when the user picked it.
  // Español: la identidad de macOS Safari es opcional: solo si el usuario la eligió.
  if (Services.prefs.prefHasUserValue("seafari.useragent.mode") && Services.prefs.getStringPref("seafari.useragent.mode") === "macos") {
    $UA_LINE
  }
} catch (e) {
  // Silently ignore if preference engine is not fully loaded
}

try {
  function getHistory() {
    try {
      var historyService = Components.classes["@mozilla.org/browser/nav-history-service;1"]
                                     .getService(Components.interfaces.nsINavHistoryService);
      if (!historyService) return [];
      var query = historyService.getNewQuery();
      var options = historyService.getNewQueryOptions();
      options.maxResults = 6;
      options.sortingMode = Components.interfaces.nsINavHistoryQueryOptions.SORT_BY_VISITCOUNT_DESCENDING;
      
      var result = historyService.executeQuery(query, options);
      var root = result.root;
      root.containerOpen = true;
      
      var items = [];
      for (var i = 0; i < root.childCount; i++) {
        var node = root.getChild(i);
        items.push({
          title: node.title || node.uri,
          url: node.uri
        });
      }
      root.containerOpen = false;
      return items;
    } catch (e) {
      return [];
    }
  }

  // log is defined globally at the top level

  // English: Privacy counters come from Waterfox's own global blocker stats.
  // Español: Los contadores de privacidad salen de las estadísticas globales
  // del bloqueador propio de Waterfox.
  function getBlockerStats() {
    return readGlobalBlockerStats().totalBlocked;
  }

  function getBlockerBytesSaved() {
    return readGlobalBlockerStats().bytesSaved;
  }

  // ---- User state bridge (newtab <-> profile JSON) ----------------------
  // The newtab page saves its full state (including large background videos,
  // which exceed localStorage quota) via the SailorSaveData custom event.
  // Chrome persists it to a JSON file in the profile and injects it back on
  // load as realUserState.
  function stateFilePath() {
    var f = Components.classes["@mozilla.org/file/directory_service;1"]
                      .getService(Components.interfaces.nsIProperties)
                      .get("ProfD", Components.interfaces.nsIFile);
    f.append("seafari-state.json");
    return f;
  }

  function readUserState() {
    try {
      var f = stateFilePath();
      if (!f.exists()) return null;
      var fis = Components.classes["@mozilla.org/network/file-input-stream;1"]
                          .createInstance(Components.interfaces.nsIFileInputStream);
      fis.init(f, 0x01, 0, 0); // read-only
      var data = "";
      try {
        var sis = Components.classes["@mozilla.org/scriptableinputstream;1"]
                            .createInstance(Components.interfaces.nsIScriptableInputStream);
        sis.init(fis);
        data = sis.read(sis.available());
        sis.close();
      } finally {
        fis.close();
      }
      return data ? JSON.parse(data) : null;
    } catch(e) {
      log("readUserState error: " + e);
      return null;
    }
  }

  function writeUserState(json) {
    try {
      var f = stateFilePath();
      var fos = Components.classes["@mozilla.org/file/output-stream;1"]
                          .createInstance(Components.interfaces.nsIFileOutputStream);
      // write | create | truncate, mode 0666
      fos.init(f, 0x02 | 0x08 | 0x20, 438, 0);
      var converter = Components.classes["@mozilla.org/intl/converter-output-stream;1"]
                                .createInstance(Components.interfaces.nsIConverterOutputStream);
      converter.init(fos, "UTF-8", 0, 0);
      converter.writeString(json);
      converter.close();
      log("writeUserState: saved " + json.length + " chars");
    } catch(e) {
      log("writeUserState error: " + e);
    }
  }

  function injectDataIntoNTP(doc) {
    try {
      log("injectDataIntoNTP called for " + doc.location.href);
      var contentWindow = doc.defaultView;
      if (!contentWindow) {
        log("contentWindow is null");
        return;
      }
      var historyData = getHistory();
      log("Successfully retrieved history items count: " + historyData.length);
      var totalBlocked = getBlockerStats();

      var privacyData = {
        totalBlocked: totalBlocked,
        bytesSaved: getBlockerBytesSaved()
      };

      var userState = readUserState();
      if (userState) {
        contentWindow.wrappedJSObject.realUserState = Components.utils.cloneInto(userState, contentWindow);
        log("Injected realUserState into NTP");
      }

      contentWindow.wrappedJSObject.realHistoryData = Components.utils.cloneInto(historyData, contentWindow);
      contentWindow.wrappedJSObject.realPrivacyStats = Components.utils.cloneInto(privacyData, contentWindow);
      log("Injected data variables into NTP contentWindow");

      var evt = doc.createEvent("CustomEvent");
      evt.initCustomEvent("SailorDataReady", true, true, null);
      doc.dispatchEvent(evt);
      log("Dispatched SailorDataReady custom event");
    } catch(e) {
      log("Error in injectDataIntoNTP: " + e);
    }
  }

  // ---- Window controls visibility (Windows) ------------------------------
  // English: The new tab page stores a "hideWindowControls" flag in the
  // extension's storage, for desktop themes that draw their own titlebar (Wac
  // OS, macOS skins...). Mirror it into an attribute on the browser window so
  // userChrome.css can hide Sailor's traffic lights.
  // Español: La página de nueva pestaña guarda un ajuste "hideWindowControls"
  // en el almacenamiento de la extensión, para temas de escritorio que dibujan
  // su propia barra de título (Wac OS, skins de macOS...). Se refleja en un
  // atributo de la ventana para que userChrome.css oculte los semáforos.
  function applyWindowControlsVisibility(win, hidden) {
    try {
      var root = win && win.document && win.document.documentElement;
      if (!root) return;
      if (hidden) {
        // English: setAttribute is idempotent, so polling stays cheap.
        // Español: setAttribute es idempotente, así el sondeo sale barato.
        if (!root.hasAttribute("seafari-hide-window-controls")) {
          root.setAttribute("seafari-hide-window-controls", "true");
          log("Window controls hidden (desktop theme titlebar)");
        }
      } else if (root.hasAttribute("seafari-hide-window-controls")) {
        root.removeAttribute("seafari-hide-window-controls");
        log("Window controls shown again");
      }
    } catch(e) {}
  }

  // English: Extensions run out-of-process on Windows (webextensions.remote),
  // so the background page context is not visible from the browser chrome.
  // Read the new tab state straight from the extension's storage.local IDB
  // instead, which lives in the main process.
  // Español: Las extensiones corren fuera de proceso en Windows
  // (webextensions.remote), así que el contexto de la página de fondo no es
  // visible desde el chrome. Se lee el estado de la nueva pestaña directamente
  // del IndexedDB de storage.local, que sí vive en el proceso principal.
  var seafariWindowControlsDb = null;

  function readWindowControlsFlag() {
    try {
      var { ExtensionParent } = ChromeUtils.importESModule("resource://gre/modules/ExtensionParent.sys.mjs");
      var extension = ExtensionParent.GlobalManager.getExtension("tab-overview@seafari.org");
      if (!extension) return Promise.resolve(null);
      var { ExtensionStorageIDB } = ChromeUtils.importESModule("resource://gre/modules/ExtensionStorageIDB.sys.mjs");
      var open = seafariWindowControlsDb
        ? Promise.resolve(seafariWindowControlsDb)
        : ExtensionStorageIDB.open(ExtensionStorageIDB.getStoragePrincipal(extension), false);
      return open.then(function(db) {
        seafariWindowControlsDb = db;
        return db.get("seafari_state");
      }).then(function(items) {
        var state = items && items.seafari_state;
        if (!state || typeof state !== "object") return null;
        return !!state.hideWindowControls;
      }).catch(function(e) {
        seafariWindowControlsDb = null;
        log("Window controls storage read failed: " + e);
        return null;
      });
    } catch(e) {
      return Promise.resolve(null);
    }
  }

  function readWindowControlsFromBackground(extension) {
    try {
      if (!extension || !extension.backgroundContext) return null;
      var bgWin = extension.backgroundContext.contentWindow;
      if (!bgWin) return null;
      var bg = bgWin.wrappedJSObject || bgWin;
      if (typeof bg.seafariHideWindowControls === "undefined") return null;
      return !!bg.seafariHideWindowControls;
    } catch(e) {
      return null;
    }
  }

  function syncWindowControlsFromExtension(win) {
    if (win._seafariWindowControlsSync) return;
    win._seafariWindowControlsSync = true;
    readWindowControlsFlag().then(function(hidden) {
      win._seafariWindowControlsSync = false;
      if (hidden === null) {
        // English: Fallback for builds/runs where extensions stay in-process.
        // Español: Respaldo para builds/ejecuciones con extensiones en proceso.
        try {
          var { ExtensionParent } = ChromeUtils.importESModule("resource://gre/modules/ExtensionParent.sys.mjs");
          hidden = readWindowControlsFromBackground(ExtensionParent.GlobalManager.getExtension("tab-overview@seafari.org"));
        } catch(e) { hidden = null; }
      }
      if (hidden === null) return;
      applyWindowControlsVisibility(win, hidden);
    }, function() {
      win._seafariWindowControlsSync = false;
    });
  }

  // English: Windows identifies taskbar buttons and pins by the window's
  // AppUserModelID. Firefox derives it from the install path under its own
  // "Firefox" registration, which makes Windows offer to pin Firefox instead.
  // Force Sailor's own id so the running window is offered as Sailor.
  // Español: Windows identifica los botones y anclajes de la taskbar por el
  // AppUserModelID de la ventana. Firefox lo deriva de la ruta de instalación
  // bajo su registro "Firefox", por lo que Windows ofrece anclar Firefox.
  // Forzar un id propio de Sailor para que la ventana aparezca como Sailor.
  function applySailorTaskbarIdentity(win) {
    if (win._seafariTaskbarIdentity) return;
    try {
      if (Services.appinfo.OS !== "WINNT") return;
      // English: Never merge private windows into the normal taskbar group.
      // Español: No mezclar nunca las ventanas privadas con el grupo normal.
      var { PrivateBrowsingUtils } = ChromeUtils.importESModule("resource://gre/modules/PrivateBrowsingUtils.sys.mjs");
      if (PrivateBrowsingUtils.isWindowPrivate(win)) return;
      var taskbar = Components.classes["@mozilla.org/windows-taskbar;1"]
        .getService(Components.interfaces.nsIWinTaskbar);
      taskbar.setGroupIdForWindow(win, "InledGroup.Sailor");
      win._seafariTaskbarIdentity = true;
    } catch(e) {
      log("Taskbar identity could not be set: " + e);
    }
  }

  function watchWindowControls(win) {
    if (win._seafariWindowControlsWatched) return;
    win._seafariWindowControlsWatched = true;
    // English: Poll briefly; the attribute write only happens when the value
    // actually changes, and this also retries the taskbar identity until the
    // window has a native handle.
    // Español: Sondear brevemente; el atributo solo se escribe cuando el valor
    // cambia de verdad, y así también se reintenta la identidad de la taskbar
    // hasta que la ventana tenga handle nativo.
    try { syncWindowControlsFromExtension(win); } catch(e) {}
    try {
      win.setInterval(function() {
        applySailorTaskbarIdentity(win);
        syncWindowControlsFromExtension(win);
      }, 700);
    } catch(e) {}
  }

  // English: Tor mode. The Tor Expert Bundle ships next to the browser; the
  // button starts/stops tor and points Firefox's SOCKS proxy at it. WebRTC,
  // DoH, QUIC and direct failover are disabled while it is on so traffic does
  // not silently bypass the Tor circuit. This is Tor routing, not Tor Browser:
  // fingerprinting protection is still the user's responsibility.
  // Español: Modo Tor. El Tor Expert Bundle va junto al navegador; el botón
  // arranca/para tor y apunta el proxy SOCKS de Firefox a él. Mientras está
  // activo se desactivan WebRTC, DoH, QUIC y el fallback directo para que el
  // tráfico no se escape de Tor. Es enrutado por Tor, no Tor Browser: la
  // protección contra fingerprinting sigue dependiendo del usuario.
  var seafariTor = {
    proc: null,
    timer: null,
    starting: false,
    connected: false,
    percent: 0,
    startedAt: 0,
    autoTried: false,
    snapshot: null,
    // English: "all" routes the whole browser (the button); "private" routes
    // only private windows, through a proxy filter, and stops with the last one.
    // Español: "all" enruta todo el navegador (el botón); "private" enruta solo
    // las ventanas privadas, con un filtro de proxy, y se detiene con la última.
    mode: "all",
    filter: null,
    // English: SOCKS port of the running daemon. It is picked free at every
    // start, so a tor left over by another session can never block us.
    // Español: Puerto SOCKS del daemon en marcha. Se elige libre en cada
    // arranque, así un tor que dejó otra sesión nunca nos bloquea.
    port: 9250
  };

  function torPickPort() {
    try {
      var ss = Components.classes["@mozilla.org/network/server-socket;1"]
        .createInstance(Components.interfaces.nsIServerSocket);
      ss.init(-1, true, -1);
      var port = ss.port;
      ss.close();
      if (port > 0) return port;
    } catch(e) {
      log("Tor: could not pick a free port: " + e);
    }
    return 9250;
  }

  function torPrivateFilter(on) {
    try {
      var pps = Components.classes["@mozilla.org/network/protocol-proxy-service;1"]
        .getService(Components.interfaces.nsIProtocolProxyService);
      if (on && !seafariTor.filter) {
        seafariTor.filter = {
          applyFilter: function(channel, defaultInfo, callback) {
            try {
              var isPrivate = false;
              try {
                isPrivate = channel.QueryInterface(Components.interfaces.nsIPrivateBrowsingChannel).isChannelPrivate;
              } catch(e) {}
              if (!isPrivate && channel.loadInfo && channel.loadInfo.originAttributes) {
                isPrivate = channel.loadInfo.originAttributes.privateBrowsingId > 0;
              }
              var host = "";
              try { host = channel.URI.host; } catch(e) {}
              if (isPrivate && host !== "127.0.0.1" && host !== "localhost" && host !== "::1") {
                callback.onProxyFilterResult(pps.newProxyInfo("socks", "127.0.0.1", seafariTor.port, "", "", 1, 30, null));
                return;
              }
            } catch(e) {}
            callback.onProxyFilterResult(defaultInfo);
          }
        };
        pps.registerChannelFilter(seafariTor.filter, 0);
      } else if (!on && seafariTor.filter) {
        pps.unregisterChannelFilter(seafariTor.filter);
        seafariTor.filter = null;
      }
    } catch(e) {
      log("Tor: private proxy filter failed: " + e);
    }
  }

  function torPaths() {
    var dir = Services.dirsvc.get("XREExeF", Components.interfaces.nsIFile).parent;
    var torDir = dir.clone();
    torDir.append("tor");
    var bin = torDir.clone();
    bin.append(Services.appinfo.OS === "WINNT" ? "tor.exe" : "tor");
    var launcher = torDir.clone();
    launcher.append("start-tor.sh");
    var geoip = torDir.clone();
    geoip.append("geoip");
    var geoip6 = torDir.clone();
    geoip6.append("geoip6");
    var data = Services.dirsvc.get("ProfD", Components.interfaces.nsIFile).clone();
    data.append("tor-data");
    var logFile = data.clone();
    logFile.append("tor.log");
    return { dir: torDir, bin: bin, launcher: launcher, geoip: geoip, geoip6: geoip6, data: data, log: logFile };
  }

  function torArgPath(path) {
    // English: Tor accepts forward slashes on Windows and they avoid escaping
    // issues with backslashes in the log directive.
    // Español: Tor acepta barras normales en Windows y evitan problemas de
    // escape con las barras invertidas en la directiva de log.
    if (Services.appinfo.OS !== "WINNT") return path;
    return path.split(String.fromCharCode(92)).join("/");
  }

  function torAvailable() {
    try {
      var p = torPaths();
      return p.bin.exists() || (Services.appinfo.OS !== "WINNT" && p.launcher.exists());
    } catch(e) { return false; }
  }

  function torPrefsSnapshot(p) {
    var had = Services.prefs.prefHasUserValue(p);
    var type = Services.prefs.getPrefType(p);
    var value = null;
    if (had) {
      if (type === Components.interfaces.nsIPrefBranch.PREF_INT) value = Services.prefs.getIntPref(p);
      else if (type === Components.interfaces.nsIPrefBranch.PREF_BOOL) value = Services.prefs.getBoolPref(p);
      else value = Services.prefs.getStringPref(p);
    }
    return { had: had, type: type, value: value };
  }

  function torLoadSnapshot() {
    try {
      var raw = Services.prefs.getStringPref("seafari.tor.snapshot", "");
      if (raw) return JSON.parse(raw);
    } catch(e) {}
    return null;
  }

  function torApplyProxy(on) {
    var names = ["network.proxy.type", "network.proxy.socks", "network.proxy.socks_port",
      "network.proxy.socks_version", "network.proxy.socks_remote_dns",
      "network.proxy.failover_direct", "network.http.http3.enable",
      "network.trr.mode", "media.peerconnection.enabled"];
    try {
      if (on) {
        if (!seafariTor.snapshot) seafariTor.snapshot = torLoadSnapshot();
        if (!seafariTor.snapshot) {
          // English: Remember the real values in a pref so a crash with Tor on
          // still restores the user's original proxy settings next time.
          // Español: Guardar los valores reales en una pref para que un cierre
          // con Tor activo restaure el proxy original en el siguiente arranque.
          seafariTor.snapshot = {};
          names.forEach(function(n) { seafariTor.snapshot[n] = torPrefsSnapshot(n); });
          try { Services.prefs.setStringPref("seafari.tor.snapshot", JSON.stringify(seafariTor.snapshot)); } catch(e) {}
        }
        Services.prefs.setIntPref("network.proxy.type", 1);
        Services.prefs.setStringPref("network.proxy.socks", "127.0.0.1");
        Services.prefs.setIntPref("network.proxy.socks_port", seafariTor.port);
        Services.prefs.setIntPref("network.proxy.socks_version", 5);
        Services.prefs.setBoolPref("network.proxy.socks_remote_dns", true);
        Services.prefs.setBoolPref("network.proxy.failover_direct", false);
        Services.prefs.setBoolPref("network.http.http3.enable", false);
        Services.prefs.setIntPref("network.trr.mode", 5);
        Services.prefs.setBoolPref("media.peerconnection.enabled", false);
      } else if (seafariTor.snapshot) {
        Object.keys(seafariTor.snapshot).forEach(function(n) {
          var s = seafariTor.snapshot[n];
          if (!s.had) {
            try { Services.prefs.clearUserPref(n); } catch(e) {}
          } else if (s.type === Components.interfaces.nsIPrefBranch.PREF_INT) {
            Services.prefs.setIntPref(n, s.value);
          } else if (s.type === Components.interfaces.nsIPrefBranch.PREF_BOOL) {
            Services.prefs.setBoolPref(n, s.value);
          } else {
            Services.prefs.setStringPref(n, s.value);
          }
        });
        seafariTor.snapshot = null;
        try { Services.prefs.clearUserPref("seafari.tor.snapshot"); } catch(e) {}
      }
    } catch(e) {
      log("Tor: could not apply proxy preferences: " + e);
    }
  }

  function torState() {
    if (seafariTor.starting) return "connecting";
    return seafariTor.connected ? "on" : "off";
  }

  function torRefreshButtons() {
    var state = torState();
    var available = torAvailable();
    if (seafariTor.lastLoggedState !== state) {
      seafariTor.lastLoggedState = state;
      log("Tor: UI state " + state + " (available=" + available + ")");
    }
    var title = "Tor mode: off. Click to route traffic through Tor.";
    if (!available) title = "Tor is not included in this build.";
    else if (state === "connecting") title = "Tor: connecting… " + seafariTor.percent + "%";
    else if (state === "on") title = "Tor mode: on (SOCKS 127.0.0.1:" + seafariTor.port + "). Click to turn it off.";
    try {
      var wm = Components.classes["@mozilla.org/appshell/window-mediator;1"]
        .getService(Components.interfaces.nsIWindowMediator);
      var wins = wm.getEnumerator("navigator:browser");
      while (wins.hasMoreElements()) {
        var w = wins.getNext();
        var btn = w.document.getElementById("seafari-tor-button");
        if (btn) {
          btn.hidden = false;
          btn.setAttribute("seafari-tor-state", state);
          if (state === "on") btn.setAttribute("checked", "true");
          else btn.removeAttribute("checked");
          btn.setAttribute("title", title);
          btn.setAttribute("tooltiptext", title);
        }
        if (state === "on") w.document.documentElement.setAttribute("seafari-tor-on", "");
        else w.document.documentElement.removeAttribute("seafari-tor-on");
      }
    } catch(e) {}
  }

  function torAlert(win, message) {
    try { Services.prompt.alert(win || null, "Tor mode", message); } catch(e) {}
  }

  // English: A notification bar is the only visible feedback while Tor
  // bootstraps, since the toolbar button is icon-only.
  // Español: La barra de notificaciones es la única señal visible mientras Tor
  // arranca, porque el botón de la barra es solo un icono.
  function torNotifyAll(label, priorityName) {
    try {
      var wm = Components.classes["@mozilla.org/appshell/window-mediator;1"]
        .getService(Components.interfaces.nsIWindowMediator);
      var wins = wm.getEnumerator("navigator:browser");
      while (wins.hasMoreElements()) {
        var w = wins.getNext();
        var box = w.gNotificationBox;
        if (!box) continue;
        var existing = null;
        try { existing = box.getNotificationWithValue("seafari-tor"); } catch(e) {}
        if (!label) {
          if (existing) { try { box.removeNotification(existing, true); } catch(e) {} }
          continue;
        }
        if (existing) {
          existing.label = label;
        } else {
          var priority = box[priorityName] || box.PRIORITY_INFO_LOW;
          // English: When the user closes the bar, remove it at once. The
          // default slide-away animation can stall and leave an empty strip.
          // Español: Cuando el usuario cierra la barra, quitarla al instante.
          // La animación de cierre por defecto puede atascarse y dejar una franja vacía.
          var closeNow = (function(b) {
            return function(ev) {
              if (ev !== "dismissed") return;
              Services.tm.dispatchToMainThread(function() {
                try {
                  var n = b.getNotificationWithValue("seafari-tor");
                  if (n) b.removeNotification(n, true);
                } catch(e) {}
              });
            };
          })(box);
          var pending = box.appendNotification("seafari-tor", { label: label, priority: priority, eventCallback: closeNow }, []);
          if (pending && pending.catch) pending.catch(function() {});
        }
      }
    } catch(e) {}
  }

  function torClearTimer() {
    if (seafariTor.timer) {
      try { seafariTor.timer.cancel(); } catch(e) {}
      seafariTor.timer = null;
    }
  }

  function torConnected() {
    torClearTimer();
    seafariTor.starting = false;
    seafariTor.connected = true;
    seafariTor.percent = 100;
    if (seafariTor.mode === "private") {
      torPrivateFilter(true);
    } else {
      torApplyProxy(true);
      try { Services.prefs.setBoolPref("seafari.tor.enabled", true); } catch(e) {}
    }
    log("Tor: connected (" + seafariTor.mode + ")");
    torRefreshButtons();
    torNotifyAll(seafariTor.mode === "private"
      ? "Tor: connected. Private windows are now routed through the Tor network."
      : "Tor: connected. Traffic is now routed through the Tor network.", "PRIORITY_INFO_LOW");
  }

  function torFailed(win, reason, quiet) {
    torClearTimer();
    try { if (seafariTor.proc) seafariTor.proc.kill(); } catch(e) {}
    seafariTor.proc = null;
    seafariTor.starting = false;
    seafariTor.connected = false;
    torApplyProxy(false);
    torPrivateFilter(false);
    seafariTor.mode = "all";
    try { Services.prefs.setBoolPref("seafari.tor.enabled", false); } catch(e) {}
    log("Tor: failed: " + reason);
    torRefreshButtons();
    torNotifyAll("Tor: " + reason, "PRIORITY_CRITICAL_MEDIUM");
    if (!quiet) torAlert(win, "Sailor could not connect to the Tor network.\n\n" + reason);
  }

  function torStart(win, quiet) {
    if (seafariTor.starting || seafariTor.connected) return;
    if (!torAvailable()) {
      if (!quiet) torAlert(win, "This build does not include the Tor daemon.");
      return;
    }
    var p = torPaths();
    seafariTor.starting = true;
    seafariTor.percent = 0;
    seafariTor.lastNotified = -1;
    seafariTor.startedAt = Date.now();
    // English: Create the data directory synchronously: Tor reads it as soon
    // as the process starts, and an asynchronous create can lose the race.
    // Español: Crear el directorio de datos de forma síncrona: Tor lo lee nada
    // más arrancar y una creación asíncrona puede llegar tarde.
    try {
      if (!p.data.exists()) p.data.create(Components.interfaces.nsIFile.DIRECTORY_TYPE, 448);
    } catch(e) {
      log("Tor: could not create data directory: " + e);
    }
    try { if (p.log.exists()) p.log.remove(false); } catch(e) {}
    // English: Do not touch the proxy until Tor is bootstrapped; otherwise every
    // request hits a closed SOCKS port while the circuit is being built.
    // Español: No tocar el proxy hasta que Tor esté listo; si no, cada petición
    // va a un puerto SOCKS cerrado mientras se construye el circuito.
    if (seafariTor.mode !== "private") {
      try { Services.prefs.setBoolPref("seafari.tor.enabled", true); } catch(e) {}
    }
    torRefreshButtons();
    torNotifyAll("Tor: connecting…", "PRIORITY_INFO_LOW");

    seafariTor.port = torPickPort();
    log("Tor: using SOCKS port " + seafariTor.port);
    var args = [
      "--SocksPort", "127.0.0.1:" + seafariTor.port,
      "--DataDirectory", torArgPath(p.data.path),
      "--GeoIPFile", torArgPath(p.geoip.path),
      "--GeoIPv6File", torArgPath(p.geoip6.path),
      "--Log", "notice file " + torArgPath(p.log.path),
      "--AvoidDiskWrites", "1"
    ];
    try {
      var proc = Components.classes["@mozilla.org/process/util;1"]
        .createInstance(Components.interfaces.nsIProcess);
      var executable = (Services.appinfo.OS !== "WINNT" && p.launcher.exists()) ? p.launcher : p.bin;
      proc.init(executable);
      if (Services.appinfo.OS === "WINNT" && "startHidden" in proc) proc.startHidden = true;
      log("Tor: starting " + executable.path + " (data " + p.data.path + ")");
      proc.run(false, args, args.length);
      seafariTor.proc = proc;
      log("Tor: pid " + (proc.pid || "?"));
    } catch(e) {
      torFailed(win, "Could not start the Tor daemon: " + e, quiet);
      return;
    }

    seafariTor.timer = Components.classes["@mozilla.org/timer;1"]
      .createInstance(Components.interfaces.nsITimer);
    seafariTor.timer.initWithCallback({ notify: function() { torPoll(win, quiet); } },
      600, Components.interfaces.nsITimer.TYPE_REPEATING_SLACK);
  }

  // English: IOUtils is not available in the autoconfig sandbox, so read the
  // Tor log through the classic nsIFile streams.
  // Español: IOUtils no existe en el sandbox de autoconfig, así que se lee el
  // log de Tor con los streams clásicos de nsIFile.
  function torReadLog(pathStr) {
    try {
      var file = Components.classes["@mozilla.org/file/local;1"]
        .createInstance(Components.interfaces.nsIFile);
      file.initWithPath(pathStr);
      if (!file.exists()) return null;
      var fis = Components.classes["@mozilla.org/network/file-input-stream;1"]
        .createInstance(Components.interfaces.nsIFileInputStream);
      fis.init(file, -1, 0, 0);
      var sis = Components.classes["@mozilla.org/scriptableinputstream;1"]
        .createInstance(Components.interfaces.nsIScriptableInputStream);
      sis.init(fis);
      var data = sis.read(sis.available());
      sis.close();
      return data;
    } catch(e) {
      return null;
    }
  }

  function torPoll(win, quiet) {
    if (!seafariTor.starting) { torClearTimer(); return; }
    var p = torPaths();
    var text = torReadLog(p.log.path);
    if (text === null) {
      // English: No log and the process is gone: it died at startup.
      // Español: Sin log y con el proceso muerto: murió al arrancar.
      try {
        if (seafariTor.proc && Date.now() - seafariTor.startedAt > 4000 && !seafariTor.proc.isRunning) {
          torFailed(win, "The Tor daemon stopped right after starting.", quiet);
          return;
        }
      } catch(e) {}
      if (Date.now() - seafariTor.startedAt > 180000) {
        torFailed(win, "Tor did not produce a log; the daemon may not have started.", quiet);
      }
      return;
    }
    var found = text.match(/Bootstrapped (\d+)%/g);
    if (found && found.length) {
      var last = found[found.length - 1].match(/(\d+)/);
      if (last) seafariTor.percent = parseInt(last[1], 10);
      if (seafariTor.percent !== seafariTor.lastNotified) {
        seafariTor.lastNotified = seafariTor.percent;
        torNotifyAll("Tor: connecting… " + seafariTor.percent + "%", "PRIORITY_INFO_LOW");
      }
    }
    if (/Bootstrapped 100%/.test(text)) { torConnected(); return; }
    if (/Could not bind/.test(text)) {
      torFailed(win, "Tor could not open its local port.", quiet);
      return;
    }
    if (Date.now() - seafariTor.startedAt > 180000) {
      torFailed(win, "Timed out while bootstrapping Tor.", quiet);
      return;
    }
    torRefreshButtons();
  }

  function torStop() {
    torClearTimer();
    try { if (seafariTor.proc) seafariTor.proc.kill(); } catch(e) {}
    seafariTor.proc = null;
    seafariTor.starting = false;
    seafariTor.connected = false;
    torApplyProxy(false);
    torPrivateFilter(false);
    seafariTor.mode = "all";
    try { Services.prefs.setBoolPref("seafari.tor.enabled", false); } catch(e) {}
    log("Tor: disconnected");
    torNotifyAll("", "PRIORITY_INFO_LOW");
    torRefreshButtons();
  }

  // English: A private window turns Tor on for private traffic only (unless the
  // user switched that off with seafari.tor.privateDefault). It stops when the
  // last private window closes.
  // Español: Una ventana privada activa Tor solo para el tráfico privado (salvo
  // que el usuario lo apague con seafari.tor.privateDefault). Se detiene al
  // cerrar la última ventana privada.
  function torPrivateWindowReady(win) {
    try {
      var { PrivateBrowsingUtils } = ChromeUtils.importESModule("resource://gre/modules/PrivateBrowsingUtils.sys.mjs");
      if (!PrivateBrowsingUtils.isWindowPrivate(win)) return;
      if (win._seafariTorPrivate) return;
      win._seafariTorPrivate = true;
      win.addEventListener("unload", function() {
        Services.tm.dispatchToMainThread(function() {
          try {
            if (seafariTor.mode !== "private") return;
            var left = 0;
            var e = Services.wm.getEnumerator("navigator:browser");
            while (e.hasMoreElements()) {
              var w = e.getNext();
              if (w !== win && !w.closed && PrivateBrowsingUtils.isWindowPrivate(w)) left++;
            }
            if (!left) torStop();
          } catch(err) {}
        });
      });
      if (!Services.prefs.getBoolPref("seafari.tor.privateDefault", true)) return;
      if (!torAvailable() || seafariTor.starting || seafariTor.connected) return;
      seafariTor.mode = "private";
      torStart(win, true);
    } catch(e) {
      log("Tor: private window hook failed: " + e);
    }
  }

  function torToggle(win) {
    if (seafariTor.starting) { torStop(); return; }
    if (seafariTor.connected) { torStop(); return; }
    if (!torAvailable()) {
      torAlert(win, "This build does not include the Tor daemon.");
      return;
    }
    var warned = false;
    try { warned = Services.prefs.getBoolPref("seafari.tor.warned", false); } catch(e) {}
    if (!warned) {
      var flags = Services.prompt.BUTTON_POS_0 * Services.prompt.BUTTON_TITLE_IS_STRING +
        Services.prompt.BUTTON_POS_1 * Services.prompt.BUTTON_TITLE_CANCEL +
        Services.prompt.BUTTON_POS_1_DEFAULT;
      var choice = Services.prompt.confirmEx(win, "Enable Tor mode",
        "Sailor will route all traffic through the Tor network.\n\n" +
        "This is Tor routing, not Tor Browser: WebRTC, DoH and QUIC are disabled while it is on, " +
        "but your logins, window size and browsing habits can still identify you.\n\n" +
        "Tor may be blocked on some networks. Continue?",
        flags, "Enable Tor", null, null, null, {});
      if (choice !== 0) return;
      try { Services.prefs.setBoolPref("seafari.tor.warned", true); } catch(e) {}
    }
    torStart(win, false);
  }

  try {
    Services.obs.addObserver({
      observe: function() {
        try { if (seafariTor.proc) seafariTor.proc.kill(); } catch(e) {}
        // English: Never leave the proxy pointing at a dead tor on next launch.
        // Español: No dejar el proxy apuntando a un tor muerto en el próximo arranque.
        torApplyProxy(false);
      }
    }, "quit-application", false);
  } catch(e) {}

  // English: With more than one profile, a button with the avatar of the
  // current profile (the icon and colours chosen in Waterfox) is the first one
  // of the extensions pill. Its name is the tooltip; a click opens the profile
  // manager.
  // Español: Con más de un perfil, un botón con el avatar del perfil actual (el
  // icono y los colores elegidos en Waterfox) es el primero de la píldora de
  // extensiones. Su nombre es el tooltip; un clic abre el gestor de perfiles.
  function showProfileBadge(win) {
    try {
      var doc = win.document;
      var navBar = doc.getElementById("nav-bar");
      if (!navBar) return;
      var btn = doc.getElementById("seafari-profile-button");
      if (!btn) {
        btn = doc.createXULElement("toolbarbutton");
        btn.setAttribute("id", "seafari-profile-button");
        btn.setAttribute("class", "toolbarbutton-1 chromeclass-toolbar-additional");
        btn.style.setProperty("display", "none", "important");
        btn.addEventListener("click", function(e) {
          e.preventDefault();
          e.stopPropagation();
          try { win.openTrustedLinkIn("about:profilemanager", "tab"); } catch(err) {}
        }, true);
        navBar.appendChild(btn);
      }
      var sps = ChromeUtils.importESModule("resource:///modules/profiles/SelectableProfileService.sys.mjs").SelectableProfileService;
      var refresh = function() {
        Promise.resolve(sps.init ? sps.init() : null).catch(function() {}).then(function() {
          var current = sps.currentProfile;
          if (!current) return null;
          return Promise.resolve(sps.getAllProfiles()).then(function(all) {
            return Promise.resolve(current.getAvatarURL ? current.getAvatarURL(48) : current.getAvatarPath(48)).then(function(url) {
              return { current: current, count: all.length, url: url };
            });
          });
        }).then(function(info) {
          if (!info || info.count < 2) {
            btn.style.setProperty("display", "none", "important");
            return;
          }
          var theme = info.current.theme || {};
          btn.setAttribute("image", info.url);
          btn.setAttribute("tooltiptext", "Profile: " + info.current.name);
          btn.setAttribute("aria-label", "Profile: " + info.current.name);
          btn.style.setProperty("--seafari-profile-bg", theme.themeBg || "#3a3a3c");
          btn.style.setProperty("--seafari-profile-fg", theme.themeFg || "#ffffff");
          btn.style.removeProperty("display");
          log("Profile button shown: " + info.current.name);
        }).catch(function(e) { log("Profile button failed: " + e); });
      };
      refresh();
      if (!win._seafariProfileObserver) {
        win._seafariProfileObserver = { observe: function() { refresh(); } };
        Services.obs.addObserver(win._seafariProfileObserver, "sps-profiles-updated");
        win.addEventListener("unload", function() {
          try { Services.obs.removeObserver(win._seafariProfileObserver, "sps-profiles-updated"); } catch(e) {}
        }, { once: true });
      }
    } catch(e) {
      log("Profile button setup failed: " + e);
    }
  }

  // English: A fixed profile colour overrides Adaptive Bar Colour, so the
  // extension is turned off while the profile has a colour of its own and back
  // on when the profile returns to the system theme. Only an extension that
  // this code turned off is turned on again.
  // Español: Un color fijo de perfil anula Adaptive Bar Colour, así que la
  // extensión se apaga mientras el perfil tenga color propio y se enciende al
  // volver al tema del sistema. Solo se reactiva una extensión que apagó este código.
  var seafariAdaptiveWatching = false;
  var seafariThemeListener = null;
  function syncAdaptiveBar() {
    try {
      var { AddonManager } = ChromeUtils.importESModule("resource://gre/modules/AddonManager.sys.mjs");
      // English: Ask the add-on manager which theme is active; the pref can lag
      // behind the moment a theme is enabled.
      // Español: Preguntar al gestor de extensiones qué tema está activo; la
      // pref puede ir por detrás del momento en que se activa un tema.
      Promise.all([
        AddonManager.getAddonsByTypes(["theme"]),
        AddonManager.getAddonByID("ATBC@EasonWong")
      ]).then(function(res) {
        var themes = res[0] || [];
        var addon = res[1];
        var themeId = Services.prefs.getCharPref("extensions.activeThemeID", "default-theme@mozilla.org");
        themes.forEach(function(t) {
          if (t.isActive && t.id !== "default-theme@mozilla.org") themeId = t.id;
        });
        var wantOff = themeId !== "default-theme@mozilla.org";
        log("Adaptive sync: theme=" + themeId + " addon=" + (addon ? ("active=" + addon.isActive) : "missing"));
        if (!addon) return;
        var weOff = false;
        try { weOff = Services.prefs.getBoolPref("seafari.atbc.autodisabled", false); } catch(e) {}
        if (wantOff && addon.isActive) {
          Services.prefs.setBoolPref("seafari.atbc.autodisabled", true);
          addon.disable();
          log("Adaptive Bar Colour off: profile theme " + themeId);
        } else if (!wantOff && !addon.isActive && weOff) {
          Services.prefs.setBoolPref("seafari.atbc.autodisabled", false);
          addon.enable();
          log("Adaptive Bar Colour on: system theme");
        }
      }).catch(function(e) { log("Adaptive sync failed: " + e); });
    } catch(e) {
      log("Adaptive sync error: " + e);
    }
  }
  function watchAdaptiveBar(win) {
    if (win._seafariAdaptivePoll) return;
    win._seafariAdaptivePoll = true;
    syncAdaptiveBar();
    // English: The pref observer does not fire reliably from the autoconfig
    // sandbox when the profile page switches the theme, so also compare the
    // theme id every two seconds. It is one pref read, and it only acts when
    // the id changed.
    // Español: El observador de la pref no se dispara de forma fiable desde el
    // sandbox de autoconfig cuando la página de perfil cambia el tema, así que
    // también se compara el id del tema cada dos segundos. Es una lectura de
    // pref y solo actúa si el id cambió.
    try {
      var lastTheme = Services.prefs.getCharPref("extensions.activeThemeID", "default-theme@mozilla.org");
      win.setInterval(function() {
        try {
          var now = Services.prefs.getCharPref("extensions.activeThemeID", "default-theme@mozilla.org");
          if (now !== lastTheme) { lastTheme = now; log("Adaptive watch: theme changed to " + now); syncAdaptiveBar(); }
        } catch(e) {}
      }, 2000);
    } catch(e) { log("Adaptive poll failed: " + e); }
    if (!seafariAdaptiveWatching) {
      seafariAdaptiveWatching = true;
      // English: Listen to the add-on manager too: enabling a theme is exactly
      // the event that matters. The listener is kept in a variable so it is not
      // collected.
      // Español: Escuchar también al gestor de extensiones: activar un tema es
      // justo el evento que importa. El escuchador se guarda en una variable
      // para que no se recoja.
      try {
        var { AddonManager: AM } = ChromeUtils.importESModule("resource://gre/modules/AddonManager.sys.mjs");
        seafariThemeListener = {
          onEnabled: function(addon) { if (addon && addon.type === "theme") { log("Adaptive watch: theme enabled " + addon.id); syncAdaptiveBar(); } },
          onDisabled: function(addon) { if (addon && addon.type === "theme") { syncAdaptiveBar(); } }
        };
        AM.addAddonListener(seafariThemeListener);
      } catch(e) { log("Adaptive listener failed: " + e); }
      try {
        Services.prefs.addObserver("extensions.activeThemeID", { observe: function() { syncAdaptiveBar(); } });
      } catch(e) { log("Adaptive watch failed: " + e); }
    }
  }

  // ---- Built-in blocker repair ---------------------------------------------
  // English: While uBlock Origin was installed next to Waterfox's blocker,
  // Waterfox switched its own blocker off (waterfox.blocker.enabled=false) and
  // that stayed in the profile after uBlock was gone, so the shield vanished
  // from the toolbar. Sailor does not ship uBlock, so once per profile, when
  // no other ad blocker add-on is enabled, switch the built-in one back on,
  // show its management UI and put its button back on the toolbar.
  // Español: Mientras uBlock Origin estaba instalado junto al bloqueador de
  // Waterfox, Waterfox apagó el suyo (waterfox.blocker.enabled=false) y eso se
  // quedó en el perfil al desaparecer uBlock, así que el escudo desapareció de
  // la barra. Sailor no incluye uBlock: una vez por perfil, si no queda otro
  // bloqueador activo, se reactiva el integrado, se muestra su interfaz y se
  // devuelve su botón a la barra.
  var seafariBlockerRepairing = false;
  function repairBuiltInBlocker() {
    if (seafariBlockerRepairing) return;
    try {
      if (Services.prefs.getBoolPref("seafari.blockerRepair.v3", false)) return;
      seafariBlockerRepairing = true;
      var AM = ChromeUtils.importESModule("resource://gre/modules/AddonManager.sys.mjs").AddonManager;
      AM.getAddonsByTypes(["extension"]).then(function(addons) {
        // English: Older Sailor builds bundled uBlock Origin, and importing the
        // old profile copied it over. Sailor uses Waterfox's own blocker, so
        // uninstall it once per profile (a later manual reinstall is respected).
        // Español: Las builds antiguas empaquetaban uBlock Origin y al importar
        // el perfil viejo se copiaba. Sailor usa el bloqueador de Waterfox, así
        // que se desinstala una vez por perfil (una reinstalación manual
        // posterior se respeta).
        var ubo = addons.filter(function(a) { return a.id === "uBlock0@raymondhill.net"; });
        var uboOff = ubo.length ? Promise.resolve(ubo[0].uninstall()).then(function() { log("uBlock Origin uninstalled once (old bundled copy)"); }).catch(function(e) { log("uBlock uninstall failed (" + e + "); turning it off instead"); return ubo[0].disable(); }).catch(function() {}) : Promise.resolve();
        return uboOff.then(function() { return AM.getAddonsByTypes(["extension"]); });
      }).then(function(addons) {
        var others = addons.filter(function(a) {
          return a.isActive && /ublock|adblock|adguard|ghostery|privacy-badger/i.test(a.id + " " + a.name);
        });
        if (others.length) {
          log("Blocker repair skipped: another blocker is enabled (" + others[0].id + ")");
          seafariBlockerRepairing = false;
          return;
        }
        var wasOn = Services.prefs.getBoolPref("waterfox.blocker.enabled", true);
        var uiOn = Services.prefs.getBoolPref("waterfox.blocker.ui.enabled", true);
        Services.prefs.setBoolPref("waterfox.blocker.enabled", true);
        Services.prefs.setBoolPref("waterfox.blocker.ui.enabled", true);
        var placed = "n/a";
        try {
          var CUI;
          try { CUI = ChromeUtils.importESModule("moz-src:///browser/components/customizableui/CustomizableUI.sys.mjs").CustomizableUI; }
          catch(e1) { CUI = ChromeUtils.importESModule("resource:///modules/CustomizableUI.sys.mjs").CustomizableUI; }
          if (!CUI.getPlacementOfWidget("waterfox-blocker-toolbar-button")) {
            CUI.addWidgetToArea("waterfox-blocker-toolbar-button", "nav-bar");
            placed = "re-added";
          } else {
            placed = "already placed";
          }
        } catch(e2) { placed = "error " + e2; }
        Services.prefs.setBoolPref("seafari.blockerRepair.v3", true);
        log("Blocker repair: enabled was " + wasOn + ", ui was " + uiOn + ", button " + placed);
        seafariBlockerRepairing = false;
      }).catch(function(e) { seafariBlockerRepairing = false; log("Blocker repair failed: " + e); });
    } catch(e) { seafariBlockerRepairing = false; log("Blocker repair error: " + e); }
  }

  // ---- Old-profile launch notice (Windows) -------------------------------
  // English: A taskbar pin made by an old build starts Sailor with --profile on
  // the old folder (%APPDATA%\Seafari): no profiles, no new features. Say so.
  // Español: Un anclaje de la barra hecho por una build antigua arranca Sailor
  // con --profile sobre la carpeta antigua (%APPDATA%\Seafari): sin perfiles ni
  // funciones nuevas. Se avisa.
  var seafariLegacyNoticeShown = false;
  function showLegacyProfileNotice(win) {
    try {
      if (seafariLegacyNoticeShown || Services.appinfo.OS !== "WINNT") return;
      var oldDir = Services.dirsvc.get("AppData", Components.interfaces.nsIFile);
      oldDir.append("Seafari");
      var cur = Services.dirsvc.get("ProfD", Components.interfaces.nsIFile);
      if (cur.path.toLowerCase() !== oldDir.path.toLowerCase()) return;
      var box = win.gBrowser && win.gBrowser.getNotificationBox && win.gBrowser.getNotificationBox();
      if (!box) return;
      seafariLegacyNoticeShown = true;
      box.appendNotification("seafari-legacy-profile", {
        label: "This Sailor icon opens an old profile, without profiles or the new features. Unpin it from the taskbar, then pin Sailor again from the Start menu.",
        priority: box.PRIORITY_WARNING_HIGH
      }, []);
      log("Legacy profile notice shown");
    } catch(e) { log("Legacy profile notice failed: " + e); }
  }

  // ---- Idle tab standby --------------------------------------------------------
  // English: Like Chrome's Memory Saver: a background tab that has not been
  // used for seafari.tabs.discard.minutes (default 15) is unloaded, which frees
  // its content process memory; clicking it reloads it. Never unloaded: the
  // selected tab, pinned tabs, tabs playing sound or picture-in-picture, tabs
  // sharing camera, microphone or screen, tabs still loading, non-web pages,
  // sites listed in seafari.tabs.discard.exclude (comma separated host names),
  // and pages that would ask "leave this page?" (unsaved data), because the
  // browser itself refuses a non-forced discard in that case.
  // Español: Como el Ahorro de memoria de Chrome: una pestaña en segundo plano
  // sin usar durante seafari.tabs.discard.minutes (15 por defecto) se descarga,
  // y libera la memoria de su proceso; al pulsarla se recarga. Nunca se
  // descargan: la pestaña activa, las ancladas, las que suenan o están en
  // imagen en imagen, las que comparten cámara, micrófono o pantalla, las que
  // aún cargan, las páginas que no son web, los sitios de
  // seafari.tabs.discard.exclude (dominios separados por comas) ni las páginas
  // que preguntarían "¿salir de la página?" (datos sin guardar), porque el
  // propio navegador rechaza un descarte no forzado en ese caso.
  function discardIdleTabs(win) {
    try {
      var prefs = Services.prefs;
      if (!prefs.getBoolPref("seafari.tabs.discard.enabled", true)) return;
      var mins = prefs.getIntPref("seafari.tabs.discard.minutes", 15);
      if (mins < 1) mins = 1;
      var excluded = prefs.getCharPref("seafari.tabs.discard.exclude", "").toLowerCase()
        .split(",").map(function(x) { return x.trim(); }).filter(function(x) { return x; });
      var gB = win.gBrowser;
      if (!gB || !gB.tabs || !gB.discardBrowser) return;
      var limit = mins * 60000;
      Array.from(gB.tabs).forEach(function(tab) {
        try {
          if (tab.selected || tab.pinned || tab.closing || tab.hasAttribute("pending")) return;
          if (tab.hasAttribute("soundplaying") || tab.hasAttribute("pictureinpicture") ||
              tab.hasAttribute("sharing") || tab.hasAttribute("busy")) return;
          if (Date.now() - tab.lastAccessed < limit) return;
          var br = tab.linkedBrowser;
          var uri = br && br.currentURI;
          if (!uri || (uri.scheme !== "http" && uri.scheme !== "https")) return;
          var host = "";
          try { host = uri.host.toLowerCase(); } catch(e) {}
          for (var i = 0; i < excluded.length; i++) {
            if (host === excluded[i] || host.endsWith("." + excluded[i])) return;
          }
          gB.prepareDiscardBrowser(tab).then(function() {
            if (tab.selected || Date.now() - tab.lastAccessed < limit) return;
            if (gB.discardBrowser(tab, false)) {
              tab.toggleAttribute("discarded", true);
              log("Tab standby: unloaded " + host);
            }
          }).catch(function(e) { log("Tab standby failed: " + e); });
        } catch(e) {}
      });
    } catch(e) { log("Tab standby sweep failed: " + e); }
  }
  function watchTabDiscard(win) {
    if (win._seafariDiscardWatch) return;
    win._seafariDiscardWatch = true;
    try {
      // English: Show unloaded tabs faded, as Chrome does.
      // Español: Mostrar las pestañas descargadas atenuadas, como hace Chrome.
      Services.prefs.getDefaultBranch("").setBoolPref("browser.tabs.fadeOutExplicitlyUnloadedTabs", true);
      var secs = Services.prefs.getIntPref("seafari.tabs.discard.checkSeconds", 60);
      if (secs < 5) secs = 5;
      win.setInterval(function() { discardIdleTabs(win); }, secs * 1000);
      log("Tab standby watching every " + secs + " s");
    } catch(e) { log("Tab standby setup failed: " + e); }
  }

  function setupUI(window) {
    log("setupUI called for window: " + (window.location ? window.location.href : "no-location"));
    var document = window.document;
    var navBar = document.getElementById("nav-bar-customization-target");
    if (!navBar) return;

    applySailorTaskbarIdentity(window);
    watchWindowControls(window);
    showProfileBadge(window);
    watchAdaptiveBar(window);
    repairBuiltInBlocker();
    showLegacyProfileNotice(window);
    watchTabDiscard(window);

    // English: Attach the tab progress listener here too: at config time there
    // may be no browser window yet, so the early enumeration finds nothing.
    // Español: Adjuntar aquí también el escuchador de progreso: al cargar el
    // cfg puede no haber ventana todavía y la lista inicial queda vacía.
    // English: Load the frame script once per window; it pushes the blocker
    // numbers into the new tab page.
    // Español: Cargar el frame script una vez por ventana; pasa los números del
    // bloqueador a la nueva pestaña.
    if (!window._seafariFrameScriptLoaded) {
      window._seafariFrameScriptLoaded = true;
      try {
        window.Services.mm.loadFrameScript("chrome://browser/content/sailor-content.js", true);
        log("Privacy frame script loaded");
      } catch(e) {
        log("Privacy frame script failed: " + e);
      }

    }

    if (!window._seafariProgressListenerAdded) {
      window._seafariProgressListenerAdded = true;
      registerProgressListener(window);
    }

    // English: Push the Waterfox blocker total to the new tab extension.
    // Español: Enviar el total del bloqueador de Waterfox a la extensión de la
    // nueva pestaña.
    if (!window._seafariPrivacyRefreshAdded) {
      function updatePrivacyStatsInExtension() {
        try {
          var totalBlocked = getBlockerStats();
          var privacyData = {
            totalBlocked: totalBlocked,
            bytesSaved: getBlockerBytesSaved(),
            feeds: readUserFeeds()
          };
          // English: Keep the numbers ready. The new tab URL is only written
          // when a tab opens, so the page address matches it and the address
          // bar stays empty.
          // Español: Guardar los números. La URL de nueva pestaña se escribe solo
          // al abrir una pestaña, así la dirección coincide y la barra queda vacía.
          // English: Keep the numbers ready for the next new tab.
          // Español: Guardar los números para la próxima pestaña nueva.
          try {
            if (resolvedExtNewtabURL) {
              window._seafariStatsURL = resolvedExtNewtabURL + "?blocked=" + totalBlocked +
                                        "&saved=" + privacyData.bytesSaved;
            }
          } catch(e) {}

          try {
            var allWins = windowMediator.getEnumerator("navigator:browser");
            while (allWins.hasMoreElements()) {
              var statWin = allWins.getNext();
              if (!statWin.gBrowser) { continue; }
              for (var statTab of statWin.gBrowser.tabs) {
                try {
                  statTab.linkedBrowser.messageManager.sendAsyncMessage("Sailor:PrivacyStats", privacyData);
                } catch(e) {}
              }
            }
          } catch(e) { log("Privacy broadcast failed: " + e); }



          var { ExtensionParent } = ChromeUtils.importESModule("resource://gre/modules/ExtensionParent.sys.mjs");
          var extension = ExtensionParent.GlobalManager.getExtension("tab-overview@seafari.org");
          if (!window._seafariPrivacyProbeLogged) {
            window._seafariPrivacyProbeLogged = true;
            log("Privacy probe: total=" + totalBlocked + " extension=" + !!extension +
                " bgContext=" + !!(extension && extension.backgroundContext) +
                " bgWin=" + !!(extension && extension.backgroundContext && extension.backgroundContext.contentWindow));
          }
          if (extension && extension.backgroundContext && extension.backgroundContext.contentWindow) {
            var bgWin = extension.backgroundContext.contentWindow;
            var feedList = JSON.stringify(readUserFeeds());
            if (bgWin.wrappedJSObject) {
              bgWin.wrappedJSObject.seafariPrivacyStats = privacyData;
              bgWin.wrappedJSObject.seafariFeedsJSON = feedList;
            } else {
              bgWin.seafariPrivacyStats = privacyData;
              bgWin.seafariFeedsJSON = feedList;
            }
            if (!window._seafariPrivacyLogged) {
              window._seafariPrivacyLogged = true;
              log("Privacy stats pushed to background: " + totalBlocked);
            }
          }
        } catch(e) { log("updatePrivacyStatsInExtension error: " + e); }
      }

      // English: A new tab page asks for the numbers as soon as it loads.
      // Español: Una nueva pestaña pide los números en cuanto carga.
      try {
        if (!seafariStatsListenerAdded) {
        seafariStatsListenerAdded = true;
        window.Services.mm.addMessageListener("Sailor:RequestStats", {
          receiveMessage: function(msg) {
            try {
              var reply = {
                totalBlocked: getBlockerStats(),
                bytesSaved: getBlockerBytesSaved(),
                feeds: readUserFeeds()
              };
              seafariStatsRequests = (seafariStatsRequests || 0) + 1;
              if (seafariStatsRequests <= 3) {
                log("New tab asked for data: blocked=" + reply.totalBlocked + " feeds=" + reply.feeds.length);
              }
              msg.target.messageManager.sendAsyncMessage("Sailor:PrivacyStats", reply);
            } catch(e) { log("Stats reply failed: " + e); }
          }
        });
        }
      } catch(e) { log("Stats request listener failed: " + e); }

      // English: The new profile page reports the chosen search engine.
      // Español: La página de perfil nuevo informa del buscador elegido.
      try {
        if (!window.Services.mm._seafariEngineListener) {
          window.Services.mm._seafariEngineListener = true;
          window.Services.mm.addMessageListener("Sailor:SetEngine", {
            receiveMessage: function(msg) {
              try {
                var engineName = String((msg.data && msg.data.engine) || "");
                if (!engineName) return;
                var lang = "";
                try { lang = Services.prefs.getCharPref("intl.locale.requested", ""); } catch(e) {}
                log("New profile engine chosen: " + engineName);
                applySailorSetup(JSON.stringify({ lang: lang, engine: engineName }));
              } catch(e) { log("Set engine failed: " + e); }
            }
          });
        }
      } catch(e) { log("Engine listener failed: " + e); }

      window.setInterval(updatePrivacyStatsInExtension, 10000);
      window._seafariPrivacyRefreshAdded = true;
      // Initial run after a small delay to let extension load
      window.setTimeout(updatePrivacyStatsInExtension, 2000);
    }

    // Load tab-overview temporary addon on window load
    if (!window.tabOverviewLoaded) {
      try {
        var AddonManager;
        try {
          var mod = ChromeUtils.importESModule("resource://gre/modules/AddonManager.sys.mjs");
          AddonManager = mod.AddonManager;
        } catch(e) {
          try {
            var mod = Cu.import("resource://gre/modules/AddonManager.jsm");
            AddonManager = mod.AddonManager;
          } catch(err) {}
        }
        // Dynamic installation of Adaptive Tab Bar Colour (ATBC)
        try {
          var fileATBC = Services.dirsvc.get("GreD", Components.interfaces.nsIFile);
          fileATBC.append("distribution");
          fileATBC.append("extensions");
          fileATBC.append("ATBC@EasonWong.xpi");
          if (fileATBC.exists() && AddonManager) {
            AddonManager.installTemporaryAddon(fileATBC).then(function(addon) {
              log("ATBC temporary addon installed successfully");
              // English: Re-check the profile theme now that the add-on exists;
              // the first check at window setup runs before it is installed.
              // Español: Volver a comprobar el tema del perfil ahora que la
              // extensión existe; la primera comprobación se hace antes de instalarla.
              try { syncAdaptiveBar(); } catch(e) {}
            }).catch(function(e) {
              log("Error installing ATBC: " + e);
            });
          } else {
            log("ATBC xpi file not found at: " + fileATBC.path);
          }
        } catch(e) {
          log("Error loading ATBC: " + e);
        }

        var file = Services.dirsvc.get("GreD", Components.interfaces.nsIFile);
        file.append("tab-overview");
        if (file.exists() && AddonManager) {
          AddonManager.installTemporaryAddon(file).then(function(addon) {
            log("tab-overview temporary addon installed successfully");
            try {
              var { ExtensionParent } = ChromeUtils.importESModule("resource://gre/modules/ExtensionParent.sys.mjs");
              var extension = ExtensionParent.GlobalManager.getExtension("tab-overview@seafari.org");
              if (extension) {
                var extNewtabURI = "moz-extension://" + extension.uuid + "/newtab.html";
                log("Updating newtab URL to extension: " + extNewtabURI);
                resolvedExtNewtabURL = extNewtabURI;
                // Method 1: XPCOM pref
                try {
                  var prefBranch = Components.classes["@mozilla.org/preferences-service;1"]
                                             .getService(Components.interfaces.nsIPrefBranch);
                  prefBranch.setCharPref("browser.newtabpage.url", extNewtabURI);
                } catch(e) {}
                // Method 2: AboutNewTab module
                try {
                  ChromeUtils.importESModule("resource:///modules/AboutNewTab.sys.mjs").AboutNewTab.newTabURL = extNewtabURI;
                } catch(e) {
                  try {
                    Cu.import("resource:///modules/AboutNewTab.jsm");
                    AboutNewTab.newTabURL = extNewtabURI;
                  } catch(err) {}
                }

                // Redirect any already open about:newtab/about:home tabs to the extension's newtab page
                try {
                  var wm = Components.classes["@mozilla.org/appshell/window-mediator;1"]
                                     .getService(Components.interfaces.nsIWindowMediator);
                  var enumerator = wm.getEnumerator("navigator:browser");
                  while (enumerator.hasMoreElements()) {
                    var win = enumerator.getNext();
                    if (win.gBrowser) {
                      for (let tab of win.gBrowser.tabs) {
                        var browser = tab.linkedBrowser;
                        if (browser && browser.currentURI) {
                          var spec = browser.currentURI.spec;
                          if (spec === "about:newtab" || spec === "about:home" || /^file:.*\/chrome\/newtab\.html/.test(spec)) {
                            log("Redirecting active tab " + spec + " to " + extNewtabURI);
                            try {
                              var uri = Services.io.newURI(extNewtabURI);
                              browser.loadURI(uri, {
                                triggeringPrincipal: Services.scriptSecurityManager.getSystemPrincipal()
                              });
                            } catch(ex) {
                              try {
                                var uri = Services.io.newURI(extNewtabURI);
                                win.gBrowser.loadURI(browser, uri, {
                                  triggeringPrincipal: Services.scriptSecurityManager.getSystemPrincipal()
                                });
                              } catch(ex2) {
                                browser.location = extNewtabURI;
                              }
                            }
                          }
                        }
                      }
                    }
                  }
                } catch(ex) {
                  log("Error redirecting existing tabs: " + ex);
                }
              }
            } catch(ex) {
              log("Error updating newtab URL to extension: " + ex);
            }
          }).catch(function(err) {
            log("Error installing temporary addon: " + err);
          });
        }
      } catch(e) {}
      window.tabOverviewLoaded = true;
    }

    // Programmatically create the tab-overview-button if it doesn't exist
    var overviewBtn = document.getElementById("tab-overview-button");
    if (!overviewBtn) {
      if (typeof document.createXULElement === "function") {
        overviewBtn = document.createXULElement("toolbarbutton");
      } else {
        overviewBtn = document.createElementNS("http://www.mozilla.org/keymaster/gatekeeper/there.is.only.xul", "toolbarbutton");
      }
      overviewBtn.setAttribute("id", "tab-overview-button");
      overviewBtn.setAttribute("class", "toolbarbutton-1 chromeclass-toolbar-additional");
      overviewBtn.setAttribute("title", "Tab Overview");
      overviewBtn.setAttribute("label", "Tab Overview");
      navBar.appendChild(overviewBtn);
    }

    // Programmatically create the seafari-ua-switch-button if it doesn't exist
    var appleSvg = "";
    var tuxSvg = "";
    var uaBtn = document.getElementById("seafari-ua-switch-button");
    if (!uaBtn) {
      if (typeof document.createXULElement === "function") {
        uaBtn = document.createXULElement("toolbarbutton");
      } else {
        uaBtn = document.createElementNS("http://www.mozilla.org/keymaster/gatekeeper/there.is.only.xul", "toolbarbutton");
      }
      uaBtn.setAttribute("id", "seafari-ua-switch-button");
      uaBtn.setAttribute("class", "toolbarbutton-1 chromeclass-toolbar-additional");
      uaBtn.setAttribute("title", "Plataforma");
      uaBtn.setAttribute("label", "macOS");
      if (appleSvg) uaBtn.setAttribute("image", appleSvg);
      navBar.appendChild(uaBtn);
    }

    // Tor mode button: starts/stops the bundled Tor daemon and the SOCKS proxy
    var onionSvg = "";
    var torBtn = document.getElementById("seafari-tor-button");
    if (!torBtn) {
      if (typeof document.createXULElement === "function") {
        torBtn = document.createXULElement("toolbarbutton");
      } else {
        torBtn = document.createElementNS("http://www.mozilla.org/keymaster/gatekeeper/there.is.only.xul", "toolbarbutton");
      }
      torBtn.setAttribute("id", "seafari-tor-button");
      torBtn.setAttribute("class", "toolbarbutton-1 chromeclass-toolbar-additional");
      if (onionSvg) torBtn.setAttribute("image", onionSvg);
      torBtn.setAttribute("title", "Tor mode: off");
      torBtn.setAttribute("tooltiptext", "Tor mode: off");
      navBar.appendChild(torBtn);
    }
    if (!torBtn._listenerAdded) {
      torBtn.addEventListener("click", function(e) {
        e.preventDefault();
        e.stopPropagation();
        torToggle(window);
      }, true);
      torBtn._listenerAdded = true;
    }
    if (!seafariTor.autoTried) {
      seafariTor.autoTried = true;
      try {
        if (Services.prefs.getBoolPref("seafari.tor.enabled", false)) torStart(window, true);
      } catch(e) {}
    }
    torPrivateWindowReady(window);
    // English: Closing any notification bar must give its space back. The slide
    // away waits for a transition event that can fail to arrive, which leaves an
    // empty strip, so finish the animation ourselves shortly after it starts.
    // Español: Cerrar cualquier barra de notificación debe devolver su espacio.
    // El deslizamiento espera un evento de transición que puede no llegar y deja
    // una franja vacía, así que se termina la animación poco después de empezar.
    try {
      var NB = window.MozElements && window.MozElements.NotificationBox;
      if (NB && NB.prototype && !NB.prototype._seafariCloseFix) {
        NB.prototype._seafariCloseFix = true;
        var origShow = NB.prototype._showNotification;
        NB.prototype._showNotification = function(aNotification, aSlideIn) {
          var result = origShow.apply(this, arguments);
          if (!aSlideIn) {
            var self = this;
            window.setTimeout(function() { try { self._finishAnimation(); } catch(e) {} }, 400);
          }
          return result;
        };
      }
    } catch(e) { log("Notification close fix failed: " + e); }
    torRefreshButtons();
    if (!seafariTor.loggedAvailability) {
      seafariTor.loggedAvailability = true;
      var torReady = torAvailable();
      log("Tor: available=" + torReady + (torReady ? " bin=" + torPaths().bin.path : " (no tor bundle found)"));
    }

    // --- KDE Global Menu / DBus AppMenu integration ---
    // Populate #toolbar-menubar with XUL menu items so KDE's global menu panel
    // picks them up via DBus. The menubar stays hidden in Firefox (CSS),
    // but its DOM structure is exposed to the desktop environment.
    try {
      if (!window._seafariGlobalMenuSetup) {
        var menubar = document.getElementById("toolbar-menubar");
        if (menubar && menubar.children.length === 0) {
          function gMenuPopup() {
            return document.createXULElement("menupopup");
          }
          function gMenu(label, accesskey) {
            var m = document.createXULElement("menu");
            m.setAttribute("label", label);
            m.setAttribute("accesskey", accesskey);
            return m;
          }
          function gMenuItem(label, key, command) {
            var mi = document.createXULElement("menuitem");
            mi.setAttribute("label", label);
            if (key) mi.setAttribute("key", key);
            if (command) mi.setAttribute("command", command);
            return mi;
          }
          function gMenuSep() {
            return document.createXULElement("menuseparator");
          }

          // --- File ---
          var fileMenu = gMenu("File", "F");
          var filePopup = gMenuPopup();
          filePopup.appendChild(gMenuItem("New Tab", "key_newNavigatorTab", "cmd_newNavigatorTab"));
          filePopup.appendChild(gMenuItem("New Window", "key_newNavigator", "cmd_newNavigator"));
          filePopup.appendChild(gMenuSep());
          filePopup.appendChild(gMenuItem("Close Tab", "key_close", "cmd_close"));
          filePopup.appendChild(gMenuItem("Close Window", "key_closeWindow", "cmd_closeWindow"));
          filePopup.appendChild(gMenuSep());
          filePopup.appendChild(gMenuItem("Save Page As…", "key_savePage", "cmd_savePage"));
          filePopup.appendChild(gMenuItem("Print…", "key_print", "cmd_print"));
          fileMenu.appendChild(filePopup);
          menubar.appendChild(fileMenu);

          // --- Edit ---
          var editMenu = gMenu("Edit", "E");
          var editPopup = gMenuPopup();
          editPopup.appendChild(gMenuItem("Undo", "key_undo", "cmd_undo"));
          editPopup.appendChild(gMenuItem("Redo", "key_redo", "cmd_redo"));
          editPopup.appendChild(gMenuSep());
          editPopup.appendChild(gMenuItem("Cut", "key_cut", "cmd_cut"));
          editPopup.appendChild(gMenuItem("Copy", "key_copy", "cmd_copy"));
          editPopup.appendChild(gMenuItem("Paste", "key_paste", "cmd_paste"));
          editPopup.appendChild(gMenuItem("Select All", "key_selectAll", "cmd_selectAll"));
          editMenu.appendChild(editPopup);
          menubar.appendChild(editMenu);

          // --- View ---
          var viewMenu = gMenu("View", "V");
          var viewPopup = gMenuPopup();
          viewPopup.appendChild(gMenuItem("Zoom In", "key_zoomIn", "cmd_zoomIn"));
          viewPopup.appendChild(gMenuItem("Zoom Out", "key_zoomOut", "cmd_zoomOut"));
          viewPopup.appendChild(gMenuItem("Reset Zoom", "key_zoomReset", "cmd_zoomReset"));
          viewPopup.appendChild(gMenuSep());
          viewPopup.appendChild(gMenuItem("Page Source", "key_viewSource", "cmd_viewSource"));
          viewPopup.appendChild(gMenuItem("Page Info", "key_pageInfo", "cmd_pageInfo"));
          viewMenu.appendChild(viewPopup);
          menubar.appendChild(viewMenu);

          // --- History ---
          var historyMenu = gMenu("History", "H");
          var historyPopup = gMenuPopup();
          historyPopup.appendChild(gMenuItem("Back", "key_back", "cmd_back"));
          historyPopup.appendChild(gMenuItem("Forward", "key_forward", "cmd_forward"));
          historyPopup.appendChild(gMenuSep());
          historyPopup.appendChild(gMenuItem("Home", "key_home", "cmd_home"));
          historyPopup.appendChild(gMenuSep());
          historyPopup.appendChild(gMenuItem("Show All History", "key_history", "cmd_history"));
          historyMenu.appendChild(historyPopup);
          menubar.appendChild(historyMenu);

          // --- Bookmarks ---
          var bmMenu = gMenu("Bookmarks", "B");
          var bmPopup = gMenuPopup();
          bmPopup.appendChild(gMenuItem("Bookmark This Page", "key_addBookmark", "AddBookmarkAs"));
          bmPopup.appendChild(gMenuItem("Show All Bookmarks", "key_bookmarks", "cmd_bookmarks"));
          bmMenu.appendChild(bmPopup);
          menubar.appendChild(bmMenu);

          // --- Tools ---
          var toolsMenu = gMenu("Tools", "T");
          var toolsPopup = gMenuPopup();
          toolsPopup.appendChild(gMenuItem("Add-ons Manager", null, "cmd_addons"));
          toolsPopup.appendChild(gMenuItem("Downloads", "key_downloads", "Tools:Downloads"));
          toolsPopup.appendChild(gMenuSep());
          toolsPopup.appendChild(gMenuItem("Settings", null, "cmd_preferences"));
          toolsMenu.appendChild(toolsPopup);
          menubar.appendChild(toolsMenu);

          // --- Help ---
          var helpMenu = gMenu("Help", "?");
          var helpPopup = gMenuPopup();
          helpPopup.appendChild(gMenuItem("About Sailor", null, "Help:About"));
          helpMenu.appendChild(helpPopup);
          menubar.appendChild(helpMenu);

          log("KDE Global Menu menubar populated with " + menubar.children.length + " menus");
        }
        window._seafariGlobalMenuSetup = true;
      }
    } catch(e) {
      log("Error setting up global menu: " + e);
    }

    // IDs to fully hide
    var idsToHide = [
      "sidebar-button", "developer-button",
      "fxa-toolbar-button", "fxa-toolbar-menu-button", "fxa-avatar-image"
    ];
    idsToHide.forEach(function(id) {
      var el = document.getElementById(id);
      if (el) {
        el.style.setProperty("display", "none", "important");
        el.style.setProperty("visibility", "collapse", "important");
      }
    });

    // Remove any old pill wrappers from a previous setupUI call
    // IMPORTANT: unwrap FIRST so all children are direct children of navBar
    ["seafari-pill-left", "seafari-pill-mid", "seafari-pill-right", "seafari-pill-extensions", "seafari-pill-menu", "seafari-pill-urlbar"].forEach(function(pid) {
      var old = navBar.querySelector ? navBar.querySelector("#" + pid) : document.getElementById(pid);
      if (old && old.parentNode === navBar) {
        while (old.firstChild) navBar.appendChild(old.firstChild);
        old.parentNode.removeChild(old);
      }
    });

    // --- Dynamic node collection ---
    // Known buttons → specific pills by ID lookup (they may live in any parent).
    // Remaining direct children → extensions pill (dynamic/unknown buttons).
    var leftNodes      = [];
    var extensionNodes = [];
    var menuNodes      = [];

    // Right pill: [new-tab | PanelUI-menu | tab-overview]
    var knownLeftIds  = ["back-button", "forward-button"];
    var knownMenuIds  = ["new-tab-button", "PanelUI-menu-button", "tab-overview-button"];
    var knownSkipIds  = ["urlbar-container", "stop-reload-button",
                         "sidebar-button", "developer-button",
                         "fxa-toolbar-button", "fxa-toolbar-menu-button", "fxa-avatar-image",
                         "unified-extensions-button", "seafari-ua-switch-button",
                         "seafari-tor-button", "seafari-profile-button",
                         "customizableui-special-spring1", "customizableui-special-spring2",
                         "vertical-spacer"];

    var knownAll = {};
    knownLeftIds.forEach(function(id) { knownAll[id] = true; });
    knownMenuIds.forEach(function(id) { knownAll[id] = true; });
    knownSkipIds.forEach(function(id) { knownAll[id] = true; });

    function findNode(id) {
      var el = document.getElementById(id);
      if (!el && id === "new-tab-button") {
        el = document.getElementById("tabs-newtab-button");
      }
      return el || null;
    }

    var dupTabBtn = document.getElementById("tabs-newtab-button");
    if (dupTabBtn && document.getElementById("new-tab-button")) {
      dupTabBtn.style.setProperty("display", "none", "important");
    }

    knownLeftIds.forEach(function(id) {
      var node = findNode(id);
      if (node) leftNodes.push(node);
    });
    // Right pill: explicit order new-tab → menu → tab-overview
    knownMenuIds.forEach(function(id) {
      var node = findNode(id);
      if (node) menuNodes.push(node);
    });

    // Extensions pill: seafari-ua-switch-button, then unified-extensions, then any unknown dynamic buttons
    var uaBtnNode = findNode("seafari-ua-switch-button");
    var torBtnNode = findNode("seafari-tor-button");
    var unifiedExtNode = findNode("unified-extensions-button");
    var profileBtnNode = findNode("seafari-profile-button");
    if (profileBtnNode) extensionNodes.push(profileBtnNode);
    if (uaBtnNode) extensionNodes.push(uaBtnNode);
    if (torBtnNode) extensionNodes.push(torBtnNode);
    if (unifiedExtNode) extensionNodes.push(unifiedExtNode);

    Array.from(navBar.children).forEach(function(node) {
      var tag = (node.tagName || "").toLowerCase();
      var id = node.id || "";
      if (tag.indexOf("spring") !== -1 || tag.indexOf("spacer") !== -1) return;
      if (id.indexOf("spring") !== -1 || id.indexOf("spacer") !== -1) return;
      if (id.indexOf("fxa") !== -1) return;
      if (knownSkipIds.indexOf(id) !== -1) return;
      if (id.indexOf("seafari-pill") === 0) return;
      if (knownLeftIds.indexOf(id) !== -1) return;
      if (knownMenuIds.indexOf(id) !== -1) return;
      if (knownAll[id]) return;
      // Unknown buttons (user-installed extension buttons) → extensions pill
      extensionNodes.push(node);
    });

    // Helper: apply inline !important styles via CSSOM — beats ANY stylesheet including GNOME theme
    function forceStyle(el, prop, val) {
      try { el.style.setProperty(prop, val, "important"); } catch(e) {}
    }

    // Helper: create a pill wrapper hbox with inline glass styles,
    // and reset each child button's individual appearance via inline styles
    function makePill(document, id, nodes) {
      if (!nodes || nodes.length === 0) return null;
      var pill = document.createXULElement
        ? document.createXULElement("hbox")
        : document.createElement("hbox");
      pill.id = id;
      pill.setAttribute("seafari-pill", "true");

      // Pill wrapper: liquid glass via inline !important styles
      forceStyle(pill, "display", "-moz-box");
      forceStyle(pill, "-moz-box-align", "center");
      forceStyle(pill, "padding", "0");
      forceStyle(pill, "margin", "2px 4px");
      forceStyle(pill, "height", "34px");
      forceStyle(pill, "border-radius", "999px");
      forceStyle(pill, "background", "rgba(0,0,0,0.06)");
      forceStyle(pill, "border", "1px solid rgba(0,0,0,0.10)");
      forceStyle(pill, "box-shadow", "inset 0 1px 0 rgba(255,255,255,0.25), 0 1px 4px rgba(0,0,0,0.08)");
      forceStyle(pill, "overflow", "hidden");
      forceStyle(pill, "flex-shrink", "0");
      if (id === "seafari-pill-extensions") {
        forceStyle(pill, "width", "fit-content");
        forceStyle(pill, "min-width", "0");
        forceStyle(pill, "max-width", "fit-content");
        forceStyle(pill, "flex-grow", "0");
      }

      nodes.forEach(function(node) {
        pill.appendChild(node);

        // Kill all individual-button appearance via inline !important
        forceStyle(node, "-moz-appearance", "none");
        forceStyle(node, "appearance", "none");
        forceStyle(node, "background", "transparent");
        forceStyle(node, "background-image", "none");
        forceStyle(node, "border", "none");
        forceStyle(node, "border-radius", "0");
        forceStyle(node, "box-shadow", "none");
        forceStyle(node, "outline", "none");
        forceStyle(node, "margin", "0");
        forceStyle(node, "padding", "0 8px");
        forceStyle(node, "min-width", "34px");
        forceStyle(node, "min-height", "34px");
        forceStyle(node, "height", "34px");
        if (node.id !== "seafari-profile-button") forceStyle(node, "display", "-moz-box");
        forceStyle(node, "-moz-box-align", "center");
        forceStyle(node, "-moz-box-pack", "center");
        forceStyle(node, "flex-shrink", "0");
      });
      return pill;
    }

    // English: Re-append in precise order with pill wrappers
    // Español: Volver a añadir en orden preciso con wrappers de cápsula
    // Layout: [Left pill] [UrlBar+Reload pill] [Ext pill] [Right pill: + | ☰ | 🗂]
    var pillLeft       = makePill(document, "seafari-pill-left",       leftNodes);
    var pillExtensions = makePill(document, "seafari-pill-extensions", extensionNodes);
    var pillMenu       = makePill(document, "seafari-pill-menu",       menuNodes);

    // UrlBar + Reload share one pill
    var urlbarNodes = [];
    var urlbarEl = document.getElementById("urlbar-container");
    var reloadEl = document.getElementById("stop-reload-button");
    if (urlbarEl) urlbarNodes.push(urlbarEl);
    if (reloadEl) urlbarNodes.push(reloadEl);
    var pillUrlbar = makePill(document, "seafari-pill-urlbar", urlbarNodes);

    if (pillLeft)        navBar.appendChild(pillLeft);
    if (pillUrlbar)      navBar.appendChild(pillUrlbar);
    if (pillExtensions)  navBar.appendChild(pillExtensions);
    if (pillMenu)        navBar.appendChild(pillMenu);

    // XUL flex: CSS flex:1 doesn't work reliably on XUL -moz-box elements.
    // Set the XUL flex attribute directly so the urlbar pill fills remaining space.
    if (pillUrlbar) {
      pillUrlbar.setAttribute("flex", "1");
      forceStyle(pillUrlbar, "-moz-box-flex", "1");
    }
    if (pillExtensions) {
      pillExtensions.setAttribute("flex", "0");
      forceStyle(pillExtensions, "-moz-box-flex", "0");
    }
    if (pillMenu) {
      pillMenu.setAttribute("flex", "0");
      forceStyle(pillMenu, "-moz-box-flex", "0");
    }
    if (pillLeft) {
      pillLeft.setAttribute("flex", "0");
      forceStyle(pillLeft, "-moz-box-flex", "0");
    }

    // MutationObserver to capture dynamically loaded extensions
    try {
      var observer = new window.MutationObserver(function(mutations) {
        mutations.forEach(function(mutation) {
          if (mutation.addedNodes) {
            Array.from(mutation.addedNodes).forEach(function(node) {
              if (node.nodeType !== 1) return; // Only element nodes
              var tag = (node.tagName || "").toLowerCase();
              var id = node.id || "";
              if (tag.indexOf("spring") !== -1 || tag.indexOf("spacer") !== -1) return;
              if (id.indexOf("spring") !== -1 || id.indexOf("spacer") !== -1) return;
              if (id.indexOf("fxa") !== -1) return;
              if (id.indexOf("seafari-pill") === 0) return;
              if (knownSkipIds.indexOf(id) !== -1) return;
              if (knownAll[id]) return;
              
              // This is an extension or custom button!
              log("Dynamic button added to toolbar: " + id + ". Moving to extensions pill...");
              
              // Get or create seafari-pill-extensions
              var extPill = document.getElementById("seafari-pill-extensions");
              if (!extPill) {
                extPill = makePill(document, "seafari-pill-extensions", [node]);
                // Insert it before the menu pill or at the end
                var menuPill = document.getElementById("seafari-pill-menu");
                if (menuPill) {
                  navBar.insertBefore(extPill, menuPill);
                } else {
                  navBar.appendChild(extPill);
                }
                extPill.setAttribute("flex", "0");
                forceStyle(extPill, "-moz-box-flex", "0");
              } else {
                extPill.appendChild(node);
                // Apply pill child styling to the new node
                forceStyle(node, "-moz-appearance", "none");
                forceStyle(node, "appearance", "none");
                forceStyle(node, "background", "transparent");
                forceStyle(node, "background-image", "none");
                forceStyle(node, "border", "none");
                forceStyle(node, "border-radius", "0");
                forceStyle(node, "box-shadow", "none");
                forceStyle(node, "outline", "none");
                forceStyle(node, "margin", "0");
                forceStyle(node, "padding", "0 8px");
                forceStyle(node, "min-width", "34px");
                forceStyle(node, "min-height", "34px");
                forceStyle(node, "height", "34px");
                forceStyle(node, "display", "-moz-box");
                forceStyle(node, "-moz-box-align", "center");
                forceStyle(node, "-moz-box-pack", "center");
                forceStyle(node, "flex-shrink", "0");
              }
            });
          }
        });
      });
      observer.observe(navBar, { childList: true });
    } catch(e) {
      log("Error setting up MutationObserver: " + e);
    }

    // English: Bind Tab Overview button to open the WebExtension page
    // Español: Vincular el botón de vista general de pestañas para abrir la página de la WebExtension
    var overviewBtn = document.getElementById("tab-overview-button");
    if (overviewBtn) {
      if (!overviewBtn._listenerAdded) {
        overviewBtn.addEventListener("click", function(e) {
          e.preventDefault();
          e.stopPropagation();
          try {
            var { ExtensionParent } = ChromeUtils.importESModule("resource://gre/modules/ExtensionParent.sys.mjs");
            var extension = ExtensionParent.GlobalManager.getExtension("tab-overview@seafari.org");
            if (extension) {
              var overviewURL = "moz-extension://" + extension.uuid + "/overview.html";
              // English: Only one Tab Overview page exists. Reuse it (in any
              // window), close the extra copies, and open one only if none is left.
              // Español: Solo existe una página de Vista de pestañas. Se reutiliza
              // (en cualquier ventana), se cierran las copias y solo se abre una
              // si no queda ninguna.
              var found = [];
              var ovWins = Services.wm.getEnumerator("navigator:browser");
              while (ovWins.hasMoreElements()) {
                var ovWin = ovWins.getNext();
                if (!ovWin.gBrowser) { continue; }
                for (var ovTab of ovWin.gBrowser.tabs) {
                  try {
                    var ovSpec = ovTab.linkedBrowser.currentURI.spec;
                    if (ovSpec.indexOf(overviewURL) === 0) { found.push({ win: ovWin, tab: ovTab }); }
                  } catch(e) {}
                }
              }
              var keep = found.filter(function(f) { return f.win === window; })[0] || found[0];
              found.forEach(function(f) {
                if (f !== keep) { try { f.win.gBrowser.removeTab(f.tab); } catch(e) {} }
              });
              if (keep) {
                keep.win.gBrowser.selectedTab = keep.tab;
                try { keep.win.focus(); } catch(e) {}
              } else if (window.gBrowser) {
                window.gBrowser.selectedTab = window.gBrowser.addTrustedTab(overviewURL, {
                  triggeringPrincipal: Services.scriptSecurityManager.getSystemPrincipal()
                });
              }
            }
          } catch(err) {}
        }, true);
        overviewBtn._listenerAdded = true;
      }
    }

    // --- Dynamic User-Agent / Platform Switch (macOS Safari <-> Linux Nativo) ---
    function getUAMode() {
      try {
        if (Services.prefs.prefHasUserValue("seafari.useragent.mode")) {
          return Services.prefs.getStringPref("seafari.useragent.mode");
        }
      } catch(e) {}
      return "linux";
    }

    function applyUAMode(mode) {
      var defaultBranch = Services.prefs.getDefaultBranch(null);
      if (mode === "linux") {
        try {
          Services.prefs.clearUserPref("general.useragent.override");
          Services.prefs.clearUserPref("general.useragent.vendor");
          Services.prefs.clearUserPref("general.useragent.vendorSub");
          Services.prefs.clearUserPref("general.platform.override");
          Services.prefs.clearUserPref("general.oscpu.override");
          Services.prefs.clearUserPref("general.appname.override");
          Services.prefs.clearUserPref("general.appversion.override");

          ["general.useragent.override", "general.platform.override", "general.oscpu.override",
           "general.useragent.vendor", "general.useragent.vendorSub", "general.appname.override",
           "general.appversion.override"].forEach(function(p) {
            try { defaultBranch.deleteBranch(p); } catch(err) {}
          });
        } catch(e) {}
        Services.prefs.setStringPref("seafari.useragent.mode", "linux");
      } else {
        try {
          Services.prefs.setStringPref("general.useragent.override", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15");
          Services.prefs.setStringPref("general.useragent.vendor", "Apple Computer, Inc.");
          Services.prefs.setStringPref("general.useragent.vendorSub", "");
          Services.prefs.setStringPref("general.platform.override", "MacIntel");
          Services.prefs.setStringPref("general.oscpu.override", "Intel Mac OS X 10.15.7");
          Services.prefs.setStringPref("general.appname.override", "Netscape");
          Services.prefs.setStringPref("general.appversion.override", "5.0 (Macintosh)");
        } catch(e) {}
        Services.prefs.setStringPref("seafari.useragent.mode", "macos");
      }
    }

    function updateUABtnState(btn, mode) {
      if (!btn) return;
      if (mode === "linux") {
        btn.setAttribute("seafari-ua-mode", "linux");
        if (tuxSvg) btn.setAttribute("image", tuxSvg);
        btn.setAttribute("title", "Plataforma actual: Linux Nativo (Clic para cambiar a macOS Safari)");
        btn.setAttribute("tooltiptext", "Plataforma actual: Linux Nativo (Clic para cambiar a macOS Safari)");
        btn.setAttribute("label", "Linux");
      } else {
        btn.setAttribute("seafari-ua-mode", "macos");
        if (appleSvg) btn.setAttribute("image", appleSvg);
        btn.setAttribute("title", "Plataforma actual: macOS Safari (Clic para cambiar a Linux Nativo)");
        btn.setAttribute("tooltiptext", "Plataforma actual: macOS Safari (Clic para cambiar a Linux Nativo)");
        btn.setAttribute("label", "macOS");
      }
    }

    var uaBtn = document.getElementById("seafari-ua-switch-button");
    if (uaBtn) {
      updateUABtnState(uaBtn, getUAMode());
      if (!uaBtn._listenerAdded) {
        uaBtn.addEventListener("click", function(e) {
          e.preventDefault();
          e.stopPropagation();
          var current = getUAMode();
          var next = (current === "macos") ? "linux" : "macos";
          applyUAMode(next);
          updateUABtnState(uaBtn, next);
          // Sync all open browser windows
          try {
            var wins = windowMediator.getEnumerator("navigator:browser");
            while (wins.hasMoreElements()) {
              var w = wins.getNext();
              var otherBtn = w.document.getElementById("seafari-ua-switch-button");
              if (otherBtn) updateUABtnState(otherBtn, next);
            }
          } catch(err) {}
          // Reload active tab so webpage detects change immediately
          try {
            if (window.gBrowser && window.gBrowser.selectedBrowser) {
              window.gBrowser.reload();
            }
          } catch(err) {}
        }, true);
        uaBtn._listenerAdded = true;
      }
    }

    if (window.gBrowser) {
      if (!window._seafariRequestListenerAdded) {
        window.gBrowser.addEventListener("SailorRequestData", function(event) {
          var doc = event.target;
          if (doc) {
            injectDataIntoNTP(doc);
          }
        }, true);
        window.gBrowser.addEventListener("SailorSaveData", function(event) {
          try {
            var json = (event.detail && String(event.detail)) || "";
            if (json) writeUserState(json);
          } catch(e) {
            log("SailorSaveData handler error: " + e);
          }
        }, true);
        // English: First-run setup from welcome.html: language and search engine.
        // Español: Configuración inicial desde welcome.html: idioma y buscador.
        window.gBrowser.addEventListener("SailorSaveSetup", function(event) {
          applySailorSetup(event.detail);
        }, true);
        window._seafariRequestListenerAdded = true;
      }
    }

    // Re-run pill setup after toolbar customization so new buttons land inside pills
    if (!window._seafariAfterCustomizationAdded) {
      var navBarEl = document.getElementById("nav-bar");
      if (navBarEl) {
        navBarEl.addEventListener("aftercustomization", function() {
          setupUI(window);
        });
        window._seafariAfterCustomizationAdded = true;
      }
    }
  }

  // English: Register observer to setup UI on new windows via sandbox-safe XPCOM
  // Español: Registrar observador para configurar la interfaz en nuevas ventanas vía XPCOM (seguro en sandbox)
  var observerService = Components.classes["@mozilla.org/observer-service;1"]
                                  .getService(Components.interfaces.nsIObserverService);

  var observer = {
    observe: function(aSubject, aTopic, aData) {
      var window = aSubject;
      window.addEventListener("load", function() {
        if (window.location.href === "chrome://browser/content/browser.xhtml") {
          setupUI(window);
        }
      }, { once: true });
    }
  };

  observerService.addObserver(observer, "domwindowopened", false);

  // English: Apply setup to already existing windows on startup via XPCOM Mediator
  // Español: Aplicar la configuración a ventanas ya existentes al arrancar vía XPCOM Mediator
  var windowMediator = Components.classes["@mozilla.org/appshell/window-mediator;1"]
                                 .getService(Components.interfaces.nsIWindowMediator);
  var windows = windowMediator.getEnumerator("navigator:browser");
  while (windows.hasMoreElements()) {
    var window = windows.getNext();
    if (window.location.href === "chrome://browser/content/browser.xhtml") {
      setupUI(window);
    }
  }

  // Re-run setupUI whenever tabstrip orientation changes or verticalTabs pref changes
  try {
    observerService.addObserver({
      observe: function(aSubject, aTopic, aData) {
        if (aTopic === "tabstrip-orientation-change") {
          var wins = windowMediator.getEnumerator("navigator:browser");
          while (wins.hasMoreElements()) {
            var w = wins.getNext();
            try { setupUI(w); } catch(e) {}
          }
        }
      }
    }, "tabstrip-orientation-change", false);
  } catch(e) {}

  try {
    Services.prefs.addObserver("sidebar.verticalTabs", {
      observe: function() {
        var wins = windowMediator.getEnumerator("navigator:browser");
        while (wins.hasMoreElements()) {
          var w = wins.getNext();
          try { setupUI(w); } catch(e) {}
        }
      }
    });
  } catch(e) {}

  // Language & langpack observer: ensure Sailor branding source stays registered
  var ensureSailorBranding = function() {
    try {
      var { L10nRegistry, L10nFileSource } = ChromeUtils.importESModule("resource://gre/modules/L10nRegistry.sys.mjs");
      var locales = Services.locale.appLocalesAsBCP47;
      var src = new L10nFileSource("seafari-brand-dynamic", "app", locales, "resource:///localization/en-US/");
      L10nRegistry.getInstance().registerSources([src]);
    } catch(e) {}
  };
  try {
    observerService.addObserver(ensureSailorBranding, "intl:app-locales-changed", false);
    observerService.addObserver(ensureSailorBranding, "webextension-langpack-startup", false);
  } catch(e) {}

  // 1. Progress listener: redirect about:newtab AND inject data into NTP
  var resolvedExtNewtabURL = null;

  var progressListener = {
    onStateChange: function(aBrowser, aWebProgress, aRequest, aStateFlags, aStatus) {
      if ((aStateFlags & Components.interfaces.nsIWebProgressListener.STATE_STOP) &&
          (aStateFlags & Components.interfaces.nsIWebProgressListener.STATE_IS_DOCUMENT)) {
        try {
          var doc = aBrowser.contentDocument;
          if (doc && doc.location) {
            if (doc.location.href.indexOf("newtab.html") !== -1 || doc.location.href === "about:newtab" || doc.location.href === "about:home") {
              injectDataIntoNTP(doc);
            }
            if (doc.location.href.indexOf("welcome.html") !== -1 && !doc._seafariSetupListener) {
              doc._seafariSetupListener = true;
              doc.addEventListener("SailorSaveSetup", function(setupEvent) {
                applySailorSetup(setupEvent.detail);
              }, true);
            }
          }
        } catch(e) {}
      }
    },
    onLocationChange: function(aBrowser, aWebProgress, aRequest, aLocation, aFlags) {
      try {
        var url = aLocation.spec;
        // Intercept about:newtab, about:home, and local newtab.html → redirect to extension's newtab
        if (url === "about:newtab" || url === "about:home" || (url && url.indexOf("newtab.html") !== -1 && !url.startsWith("moz-extension://"))) {
          // Resolve extension URL once
          if (!resolvedExtNewtabURL) {
            try {
              var { ExtensionParent } = ChromeUtils.importESModule("resource://gre/modules/ExtensionParent.sys.mjs");
              var ext = ExtensionParent.GlobalManager.getExtension("tab-overview@seafari.org");
              if (ext) {
                resolvedExtNewtabURL = "moz-extension://" + ext.uuid + "/newtab.html";
                log("Resolved extension newtab URL: " + resolvedExtNewtabURL);
              }
            } catch(e) {}
          }
          if (resolvedExtNewtabURL) {
            log("Redirecting " + url + " → " + resolvedExtNewtabURL);
            var win = aBrowser.ownerGlobal;
            if (win && win.gBrowser) {
              try {
                var uri = Services.io.newURI(resolvedExtNewtabURL);
                aBrowser.loadURI(uri, {
                  triggeringPrincipal: Services.scriptSecurityManager.getSystemPrincipal()
                });
              } catch(e) {
                try {
                  var uri = Services.io.newURI(resolvedExtNewtabURL);
                  win.gBrowser.loadURI(aBrowser, uri, {
                    triggeringPrincipal: Services.scriptSecurityManager.getSystemPrincipal()
                  });
                } catch(e2) {
                  var originalTab = win.gBrowser.getTabForBrowser(aBrowser);
                  var newTab = win.gBrowser.addTrustedTab(resolvedExtNewtabURL, {
                    triggeringPrincipal: Services.scriptSecurityManager.getSystemPrincipal()
                  });
                  win.gBrowser.selectedTab = newTab;
                  // Close the original about:newtab tab after a tick
                  setTimeout(function() {
                    try { win.gBrowser.removeTab(originalTab); } catch(err) {}
                  }, 100);
                }
              }
            }
            return;
          }
        }
        // English: Attach the stats frame script to every new tab page, so the
        // blocker numbers arrive once the page is ready.
        // Español: Adjuntar el frame script de estadísticas a cada página de
        // nueva pestaña, para que los números lleguen cuando la página cargue.
        if (url && url.indexOf("newtab.html") !== -1 && !aBrowser._seafariFrameScriptLoaded) {
          aBrowser._seafariFrameScriptLoaded = true;
          try {
            aBrowser.messageManager.loadFrameScript("chrome://browser/content/sailor-content.js", false);
            log("Frame script attached to new tab page");
          } catch(e) {
            log("Frame script attach failed: " + e);
          }
          // English: The page drops its query string and reloads. Set the new
          // tab address to the clean one first, so Firefox sees the same
          // address and keeps the bar empty. Then put the numbers back for the
          // next tab.
          // Español: La página quita su consulta y recarga. Poner primero la
          // dirección limpia en la página de nueva pestaña, para que Firefox vea
          // la misma dirección y deje la barra vacía. Luego devolver los números
          // para la próxima pestaña.
          try {
            if (url && url.indexOf("newtab.html") !== -1) {
              var prefBranch = Components.classes["@mozilla.org/preferences-service;1"]
                .getService(Components.interfaces.nsIPrefBranch);
              var setNewTabURL = function(newURL) {
                try { prefBranch.setCharPref("browser.newtabpage.url", newURL); } catch(e) {}
                try {
                  ChromeUtils.importESModule("resource:///modules/AboutNewTab.sys.mjs").AboutNewTab.newTabURL = newURL;
                } catch(e) {}
              };
              if (url.indexOf("blocked=") !== -1) {
                setNewTabURL(url.split("?")[0]);
              }
              aBrowser.ownerGlobal.setTimeout(function() {
                if (window._seafariStatsURL) setNewTabURL(window._seafariStatsURL);
              }, 4000);
            }
          } catch(e) { log("New tab URL update failed: " + e); }


        }

        // English: The new profile page asks for the search engine; a frame script
        // carries the choice from the page to the browser chrome.
        // Español: La página de perfil nuevo pregunta el buscador; un frame script
        // lleva la elección de la página al chrome del navegador.
        if (url === "about:newprofile" && !aBrowser._seafariProfileFrame) {
          aBrowser._seafariProfileFrame = true;
          try {
            aBrowser.messageManager.loadFrameScript("chrome://browser/content/sailor-content.js", false);
            log("Frame script attached to the new profile page");
          } catch(e) { log("Profile frame script failed: " + e); }
        }

        // English: The welcome page sends the first-run choices in its URL, so
        // the chrome can read them without touching the page document.
        // Español: La página de bienvenida envía las decisiones del primer
        // arranque en su URL, así el chrome las lee sin tocar el documento.
        if (url && url.indexOf("welcome.html") !== -1 && url.indexOf("apply=") !== -1) {
          try {
            var applyRaw = url.split("apply=")[1].split("&")[0];
            applySailorSetup(decodeURIComponent(applyRaw));
            var cleanWelcome = url.split("?")[0] + "?v=" + encodeURIComponent(SEAFARI_VERSION) + "&done=1";
            aBrowser.loadURI(Services.io.newURI(cleanWelcome), {
              triggeringPrincipal: Services.scriptSecurityManager.getSystemPrincipal()
            });
          } catch(e) {
            log("Welcome setup apply failed: " + e);
          }
          return;
        }
        // Inject data into NTP pages
        var doc = aBrowser.contentDocument;
        if (doc && doc.location) {
          if (doc.location.href.indexOf("newtab.html") !== -1 || doc.location.href === "about:newtab" || doc.location.href === "about:home") {
            injectDataIntoNTP(doc);
          }
        }
      } catch(e) {}
    }
  };

  function registerProgressListener(win) {
    try {
      if (win.gBrowser) {
        win.gBrowser.addTabsProgressListener(progressListener);
        log("Tabs progress listener attached");
      }
    } catch(err) {
      log("Tabs progress listener failed: " + err);
    }
  }

  // Register on existing windows
  var wins = windowMediator.getEnumerator("navigator:browser");
  while (wins.hasMoreElements()) {
    var win = wins.getNext();
    registerProgressListener(win);
  }

  // Register on future windows
  var observer = {
    observe: function(aSubject, aTopic, aData) {
      var win = aSubject;
      win.addEventListener("load", function() {
        if (win.location.href === "chrome://browser/content/browser.xhtml") {
          registerProgressListener(win);
        }
      }, { once: true });
    }
  };
  observerService.addObserver(observer, "domwindowopened", false);

} catch (e) {
  // Silently handle startup exceptions in sandbox
}

// ============================================================
// Sailor overlay: Safari-like scroll auto-hide and adaptive UI.
// ------------------------------------------------------------
// DESIGN:
//   - At rest the toolbox is in flow (position: static, margin-top: 0).
//     The page uses its original viewport height.
//     The toolbar paints the page's adaptive background color
//     (--gnome-toolbar-background / --lwt-accent-color).
//   - Scroll DOWN -> toolbox smoothly slides up via margin-top collapse,
//     smoothly vacating the space so #browser expands to 100% full
//     window height.
//   - Scroll UP / mouse near top edge (<45px) / URL bar focused /
//     tab switch -> toolbox slides back down smoothly into flow.
// ============================================================
try {
  function later(fn, ms) {
    try {
      var t = Components.classes["@mozilla.org/timer;1"].createInstance(Components.interfaces.nsITimer);
      t.initWithCallback({ notify: function() { try { fn(); } catch(e) {} } }, ms || 0, Components.interfaces.nsITimer.TYPE_ONE_SHOT);
    } catch(e) { try { fn(); } catch(e2) {} }
  }

  // --- PulsarOS notice bar (Windows only) -------------------------------
  // English: Windows users get a slim, dismissible banner pushing PulsarOS.
  // Shows at most once every 7 days unless seafari.pulsar.preview is true
  // (used by the local preview build).
  function setupPulsarNotice(win) {
    try {
      var isWindows = false;
      try { isWindows = Services.appinfo.OS === "WINNT"; } catch(e) {}
      var isPreview = false;
      try { isPreview = Services.prefs.getBoolPref("seafari.pulsar.preview", false); } catch(e) {}
      if (!isWindows && !isPreview) return;

      var doc = win.document;
      if (!doc || doc.getElementById("seafari-pulsar-notice")) return;

      var nowSec = Math.floor(Date.now() / 1000);
      var lastShown = 0;
      try { lastShown = Services.prefs.getIntPref("seafari.pulsar.notice.lastShown", 0); } catch(e) {}
      if (!isPreview && lastShown > 0 && (nowSec - lastShown) < 7 * 24 * 60 * 60) return;

      // English: Notification bars live inside #navigator-toolbox. #browser is a
      // horizontal hbox, so never insert there or the content gets split in two.
      var toolbox = doc.getElementById("navigator-toolbox");
      if (!toolbox) return;

      var spanish = false;
      try { spanish = /^es/i.test(Services.locale.appLocaleAsBCP47 || ""); } catch(e) {}

      var bar = doc.createXULElement ? doc.createXULElement("hbox") : doc.createElement("hbox");
      bar.id = "seafari-pulsar-notice";
      bar.setAttribute("align", "center");
      bar.style.cssText = "display:-moz-box;-moz-box-align:center;padding:6px 12px;background:linear-gradient(90deg,#171325 0%,#2a1a3d 55%,#3a1f45 100%);color:#fff;";

      var logo = doc.createXULElement ? doc.createXULElement("image") : doc.createElement("image");
      logo.setAttribute("src", "https://hosted.inled.es/cdn/pulsar-logo-simple-sf.png");
      logo.style.cssText = "width:20px;height:20px;margin-inline-end:10px;";
      bar.appendChild(logo);

      var label = doc.createXULElement ? doc.createXULElement("label") : doc.createElement("label");
      label.setAttribute("value", spanish
        ? "Este PC puede verse mucho mejor: PulsarOS es gratis, open source y con estilo macOS."
        : "This PC can look a lot better: PulsarOS is free, open source and macOS-styled.");
      label.style.cssText = "color:#fff;font-size:12.5px;-moz-box-flex:1;";
      bar.appendChild(label);

      var spacer = doc.createXULElement ? doc.createXULElement("spacer") : doc.createElement("spacer");
      spacer.setAttribute("flex", "1");
      bar.appendChild(spacer);

      var link = doc.createXULElement ? doc.createXULElement("label") : doc.createElement("label");
      link.className = "text-link";
      link.setAttribute("value", spanish ? "Ver PulsarOS" : "See PulsarOS");
      link.style.cssText = "color:#7fc4ff;cursor:pointer;margin-inline-end:8px;";
      link.addEventListener("click", function() {
        try {
          var url = spanish ? "https://bittenfruit.inled.es/es/" : "https://bittenfruit.inled.es/";
          if (typeof win.openTrustedLinkIn === "function") win.openTrustedLinkIn(url, "tab");
          else win.openWebLinkIn(url, "tab");
        } catch(e) {}
      }, true);
      bar.appendChild(link);

      var close = doc.createXULElement ? doc.createXULElement("toolbarbutton") : doc.createElement("toolbarbutton");
      close.setAttribute("label", "✕");
      close.setAttribute("tooltiptext", spanish ? "Ocultar 7 días" : "Hide for 7 days");
      close.style.cssText = "color:#fff;opacity:0.7;cursor:pointer;min-width:20px;";
      close.addEventListener("click", function() {
        try {
          Services.prefs.setIntPref("seafari.pulsar.notice.lastShown", Math.floor(Date.now() / 1000));
        } catch(e) {}
        try { bar.remove(); } catch(e) {}
      }, true);
      bar.appendChild(close);

      var anchor = doc.getElementById("notifications-toolbar");
      if (anchor && anchor.parentNode === toolbox) {
        toolbox.insertBefore(bar, anchor.nextSibling);
      } else {
        toolbox.appendChild(bar);
      }
      try { Services.prefs.setIntPref("seafari.pulsar.notice.lastShown", nowSec); } catch(e) {}
      log("PulsarOS notice bar added");
    } catch(e) {
      log("setupPulsarNotice error: " + e);
    }
  }

  // --- Sailor About popup ------------------------------------------------
  // English: Replaces Firefox's stock About dialog with a small in-window panel
  // showing the Sailor/Firefox versions and the community links. A standalone
  // chrome window cannot render a file:// HTML page (it shows up blank), so the
  // popup is built with XUL elements inside the browser chrome.
  // Español: Sustituye el diálogo Acerca de Firefox por un panel dentro de la
  // ventana con las versiones de Sailor/Firefox y los enlaces. Una ventana
  // chrome suelta no puede pintar un HTML file:// (sale en blanco), así que el
  // popup se construye con elementos XUL dentro del chrome del navegador.
  function seafariAboutLogoURI() {
    var f = Services.dirsvc.get("ProfD", Components.interfaces.nsIFile);
    f.append("chrome");
    f.append("sailor.png");
    return Services.io.newFileURI(f).spec;
  }

  var seafariAboutOpenedAt = 0;

  function openSailorAbout(win) {
    try {
      if (!win || !win.document) {
        var wm = Components.classes["@mozilla.org/appshell/window-mediator;1"]
                           .getService(Components.interfaces.nsIWindowMediator);
        win = wm.getMostRecentWindow("navigator:browser");
      }
      if (!win || !win.document) return;
      var doc = win.document;
      var panel = doc.getElementById("seafari-about-panel");
      if (panel) {
        panel.openPopupAtScreen(
          Math.round((win.screenX || 0) + ((win.outerWidth || 800) - 320) / 2),
          Math.round((win.screenY || 0) + ((win.outerHeight || 600) - 300) / 2),
          false
        );
        return;
      }

      function xul(tag) {
        return doc.createXULElement ? doc.createXULElement(tag) : doc.createElement(tag);
      }

      panel = xul("panel");
      panel.id = "seafari-about-panel";
      panel.setAttribute("type", "arrow");
      panel.style.cssText = "width:330px;";

      var root = xul("vbox");
      root.setAttribute("align", "center");
      root.style.cssText = "padding:24px 24px 18px;gap:2px;";

      var logo = xul("image");
      logo.setAttribute("src", seafariAboutLogoURI());
      logo.style.cssText = "width:76px;height:76px;margin-bottom:10px;";
      root.appendChild(logo);

      var name = xul("label");
      name.setAttribute("value", "Sailor");
      name.style.cssText = "font-size:21px;font-weight:700;";
      root.appendChild(name);

      var ver = xul("label");
      ver.setAttribute("value", "Version " + (SEAFARI_VERSION || ""));
      ver.style.cssText = "font-size:12px;opacity:0.65;margin-top:3px;";
      root.appendChild(ver);

      var ffv = "";
      try { ffv = Services.appinfo.version || ""; } catch(e) {}
      var ff = xul("label");
      ff.setAttribute("value", "Firefox " + ffv);
      ff.style.cssText = "font-size:12px;opacity:0.65;";
      root.appendChild(ff);

      var sep = xul("separator");
      sep.style.cssText = "width:100%;margin:14px 0 10px;opacity:0.25;";
      root.appendChild(sep);

      var links = xul("hbox");
      links.setAttribute("align", "center");
      links.style.cssText = "gap:10px;";
      var linkDefs = [
        ["Discord", "https://link.inled.es/discord"],
        ["Telegram", "https://link.inled.es/telegram"],
        ["GitHub", "https://github.com/InledGroup/seafari"]
      ];
      linkDefs.forEach(function(def) {
        if (links.children.length > 0) {
          var dot = xul("label");
          dot.setAttribute("value", "\u00b7");
          dot.style.cssText = "opacity:0.4;";
          links.appendChild(dot);
        }
        var link = xul("label");
        link.className = "text-link";
        link.setAttribute("value", def[0]);
        link.style.cssText = "color:#0A5CFF;cursor:pointer;";
        link.addEventListener("click", function() {
          try { panel.hidePopup(); } catch(e) {}
          try {
            if (typeof win.openTrustedLinkIn === "function") win.openTrustedLinkIn(def[1], "tab");
            else win.openWebLinkIn(def[1], "tab");
          } catch(e) { log("openSailorAbout link error: " + e); }
        }, true);
        links.appendChild(link);
      });
      root.appendChild(links);

      // English: Windows gets a manual update check inside About. It shares the
      // same GitHub lookup as the startup notice; seafari.update.preview shows
      // it on other platforms for testing.
      // Español: Windows incluye un chequeo manual de updates en Acerca de.
      // Usa la misma consulta a GitHub que el aviso del arranque;
      // seafari.update.preview lo muestra en otras plataformas para probarlo.
      var showUpdater = false;
      try { showUpdater = Services.appinfo.OS === "WINNT"; } catch(e) {}
      try { if (Services.prefs.getBoolPref("seafari.update.preview", false)) showUpdater = true; } catch(e) {}

      if (showUpdater) {
        var upSep = xul("separator");
        upSep.style.cssText = "width:100%;margin:14px 0 10px;opacity:0.25;";
        root.appendChild(upSep);

        var upBtn = xul("button");
        upBtn.setAttribute("label", "Check for updates");
        upBtn.style.cssText = "min-width:180px;";
        root.appendChild(upBtn);

        // English: Download progress, fed by the shared updater state so it keeps
        // moving even if this popup is closed and reopened. Firefox dropped the
        // XUL progressmeter element, so this is a plain HTML <progress>, the same
        // control the add-on doorhanger uses.
        // Español: Progreso de la descarga, alimentado por el estado compartido
        // del updater para que siga avanzando aunque se cierre y se vuelva a
        // abrir este popup. Firefox eliminó el elemento XUL progressmeter, así
        // que esto es un <progress> HTML normal, el mismo que usa el aviso de addons.
        var upProgress = doc.createElementNS("http://www.w3.org/1999/xhtml", "progress");
        upProgress.setAttribute("max", "100");
        upProgress.setAttribute("value", "0");
        upProgress.style.cssText = "width:100%;height:6px;margin-top:10px;display:none;accent-color:#0A5CFF;";
        root.appendChild(upProgress);

        var upReason = xul("label");
        upReason.setAttribute("value", "");
        upReason.style.cssText = "font-size:11px;opacity:0.7;max-width:290px;margin-top:6px;display:none;";
        root.appendChild(upReason);

        // English: Lets the user read or copy the updater log from About, which
        // is what we need to diagnose a failed check or download on Windows.
        // Español: Permite leer o copiar el log del updater desde Acerca de, que
        // es lo necesario para diagnosticar un chequeo o descarga fallidos.
        var upLogLinks = xul("hbox");
        upLogLinks.setAttribute("align", "center");
        upLogLinks.style.cssText = "gap:10px;margin-top:6px;";
        var upOpenLog = xul("label");
        upOpenLog.className = "text-link";
        upOpenLog.setAttribute("value", "Open update log");
        upOpenLog.style.cssText = "color:#0A5CFF;cursor:pointer;font-size:11px;";
        upOpenLog.addEventListener("click", function() { openSailorUpdateLog(win); }, true);
        upLogLinks.appendChild(upOpenLog);
        var upCopyLog = xul("label");
        upCopyLog.className = "text-link";
        upCopyLog.setAttribute("value", "Copy log");
        upCopyLog.style.cssText = "color:#0A5CFF;cursor:pointer;font-size:11px;";
        upCopyLog.addEventListener("click", function() {
          copySailorUpdateLog(win);
          upCopyLog.setAttribute("value", "Copied");
        }, true);
        upLogLinks.appendChild(upCopyLog);
        root.appendChild(upLogLinks);

        // English: Paint the button, the bar and the byte counter from the
        // shared download state. phase=idle only hides the bar.
        // Español: Pinta el botón, la barra y el contador de bytes desde el estado
        // compartido de la descarga. phase=idle solo esconde la barra.
        var renderUpdater = function(state) {
          try {
            if (state.phase === "downloading") {
              upBtn.disabled = true;
              upBtn.setAttribute("label", "Downloading update..." +
                (state.percent >= 0 ? " " + state.percent + "%" : ""));
              upProgress.style.display = "block";
              if (state.percent >= 0) upProgress.setAttribute("value", String(state.percent));
              else upProgress.removeAttribute("value");
              upReason.setAttribute("value", state.total > 0
                ? seafariFormatSize(state.received) + " of " + seafariFormatSize(state.total)
                : seafariFormatSize(state.received) + " downloaded");
              upReason.style.display = "";
              return;
            }
            if (state.phase === "ready") {
              upBtn.disabled = true;
              upBtn.setAttribute("label", "Opening installer...");
              upProgress.style.display = "block";
              upProgress.setAttribute("value", "100");
              upReason.setAttribute("value", "Download complete");
              upReason.style.display = "";
              return;
            }
            if (state.phase === "error") {
              upBtn.disabled = false;
              upBtn.setAttribute("label", "Download failed - retry");
              upProgress.style.display = "none";
              upReason.setAttribute("value", state.error || "Download failed");
              upReason.style.display = "";
              return;
            }
            upProgress.style.display = "none";
          } catch(e) { log("renderUpdater error: " + e); }
        };
        seafariUpdateAddListener(renderUpdater);

        upBtn.addEventListener("click", function() {
          // English: A download in flight survives closing this popup, so the
          // button must not start a second one.
          // Español: Una descarga en curso sobrevive al cierre de este popup, así
          // que el botón no debe lanzar una segunda.
          if (seafariUpdateState.phase === "downloading") return;
          if (upBtn._seafariOpenOnly) {
            openUpdatePage(win, upBtn._seafariUpdateUrl);
            return;
          }
          if (upBtn._seafariUpdateUrl) {
            downloadSailorUpdate(win, upBtn._seafariUpdateUrl, upBtn._seafariUpdateVersion).catch(function(err) {
              updateLog("About download failed: " + err);
            });
            return;
          }
          upBtn.disabled = true;
          upBtn.setAttribute("label", "Checking for updates...");
          fetchUpdateInfo(win, function(info) {
            if (!info) {
              upBtn.disabled = false;
              upBtn.setAttribute("label", "Could not check for updates");
              upReason.setAttribute("value", "No response from GitHub");
              upReason.style.display = "";
              return;
            }
            if (!isNewerVersion(info.version, SEAFARI_VERSION)) {
              upBtn.setAttribute("label", "Sailor is up to date (" + SEAFARI_VERSION + ")");
              return;
            }
            if (!/\.exe(\?|$)/i.test(info.assetUrl || "")) {
              upBtn.disabled = false;
              upBtn._seafariOpenOnly = true;
              upBtn._seafariUpdateUrl = info.assetUrl;
              upBtn.setAttribute("label", "Open download page for " + info.version);
              return;
            }
            upBtn.disabled = false;
            upBtn._seafariUpdateUrl = info.assetUrl;
            upBtn._seafariUpdateVersion = info.version;
            upBtn.setAttribute("label", "Update to " + info.version);
          });
        }, true);
      }

      var close = xul("label");
      close.className = "text-link";
      close.setAttribute("value", "Close");
      close.style.cssText = "color:#0A5CFF;cursor:pointer;margin-top:18px;";
      close.addEventListener("click", function() {
        try { panel.hidePopup(); } catch(e) {}
      }, true);
      root.appendChild(close);

      panel.appendChild(root);
      doc.documentElement.appendChild(panel);
      panel.addEventListener("popuphidden", function() {
        // English: Stop painting the removed popup; the download itself is not
        // tied to it and keeps running.
        // Español: Dejar de pintar el popup ya eliminado; la descarga en sí no
        // depende de él y sigue en marcha.
        try { if (typeof renderUpdater === "function") seafariUpdateRemoveListener(renderUpdater); } catch(e) {}
        try { panel.remove(); } catch(e) {}
      });

      seafariAboutOpenedAt = Date.now();
      var anchor = doc.getElementById("PanelUI-menu-button") || doc.getElementById("nav-bar");
      if (anchor) {
        panel.openPopup(anchor, "bottomcenter topright", 0, 6, false, false);
      } else {
        panel.openPopupAtScreen(
          Math.round((win.screenX || 0) + ((win.outerWidth || 800) - 320) / 2),
          Math.round((win.screenY || 0) + ((win.outerHeight || 600) - 300) / 2),
          false
        );
      }
      log("About Sailor panel opened");
    } catch(e) {
      log("openSailorAbout error: " + e);
    }
  }

  function patchSailorAbout(win) {
    // English: Both the menubar item and the Help:About command end up calling
    // openAboutDialog(), so overriding it covers every entry point.
    // Español: Tanto el menú como el comando Help:About acaban llamando a
    // openAboutDialog(), así que sobrescribirlo cubre todas las entradas.
    try {
      win.openAboutDialog = function() { openSailorAbout(win); };
    } catch(e) {
      log("patchSailorAbout error: " + e);
    }
  }

  // --- Sailor updater (Windows only) -------------------------------------
  // English: One minute after the first browser window opens, ask GitHub for the
  // latest release and offer a one-click update.
  // Español: Un minuto después de abrir la primera ventana, pregunta a GitHub
  // por la última release y ofrece actualizar con un solo clic.
  var UPDATE_API = "https://api.github.com/repos/InledGroup/seafari/releases/latest";
  var updateCheckScheduled = false;
  var updateNoticeShown = false;

  // English: Shared download state. The transfer runs on the channel, not on the
  // About popup, so closing the popup does not cancel it: the UI only subscribes
  // to this state and re-renders when the popup is opened again.
  // Español: Estado compartido de la descarga. La transferencia corre en el
  // canal, no en el popup de Acerca de, así que cerrarlo no la cancela: la
  // interfaz solo se suscribe a este estado y se repinta al reabrir el popup.
  var seafariUpdateState = { phase: "idle", version: "", received: 0, total: 0, error: "" };
  var seafariUpdateListeners = [];
  var seafariDownloadPromise = null;

  function seafariUpdateSnapshot() {
    var s = {
      phase: seafariUpdateState.phase,
      version: seafariUpdateState.version,
      received: seafariUpdateState.received,
      total: seafariUpdateState.total,
      error: seafariUpdateState.error
    };
    s.percent = s.total > 0 ? Math.max(0, Math.min(100, Math.floor(s.received * 100 / s.total))) : -1;
    return s;
  }

  function seafariUpdateEmit() {
    var snapshot = seafariUpdateSnapshot();
    var list = seafariUpdateListeners.slice();
    for (var i = 0; i < list.length; i++) {
      try { list[i](snapshot); } catch(e) { log("update listener error: " + e); }
    }
  }

  function seafariUpdateSet(patch) {
    for (var key in patch) {
      if (Object.prototype.hasOwnProperty.call(patch, key)) seafariUpdateState[key] = patch[key];
    }
    seafariUpdateEmit();
  }

  function seafariUpdateAddListener(fn) {
    seafariUpdateListeners.push(fn);
    try { fn(seafariUpdateSnapshot()); } catch(e) { log("update listener error: " + e); }
    return fn;
  }

  function seafariUpdateRemoveListener(fn) {
    var index = seafariUpdateListeners.indexOf(fn);
    if (index >= 0) seafariUpdateListeners.splice(index, 1);
  }

  function seafariFormatSize(bytes) {
    if (!bytes || bytes < 0) return "0 MB";
    return (bytes / (1024 * 1024)).toFixed(1) + " MB";
  }

  // English: Updater diagnostics go to a plain text file so a failed check or
  // download can be inspected without the browser console. About has links to
  // open and copy it.
  // Español: El diagnóstico del updater va a un fichero de texto para poder
  // revisar un chequeo o una descarga fallida sin la consola del navegador.
  // Acerca de tiene enlaces para abrirlo y copiarlo.
  function seafariUpdateLogFile() {
    try {
      var dir = Services.dirsvc.get("LocalAppData", Components.interfaces.nsIFile);
      dir.append("Sailor");
      if (!dir.exists()) dir.create(Components.interfaces.nsIFile.DIRECTORY_TYPE, 0o755);
      dir.append("seafari-update.log");
      return dir;
    } catch(e) {
      try {
        var tmp = Services.dirsvc.get("TmpD", Components.interfaces.nsIFile);
        tmp.append("seafari-update.log");
        return tmp;
      } catch(e2) { return null; }
    }
  }

  function updateLog(msg) {
    try { log("UPD " + msg); } catch(e) {}
    try {
      var file = seafariUpdateLogFile();
      if (!file) return;
      // English: Keep the log small; start over once it passes 256 KB.
      if (file.exists() && file.fileSize > 256 * 1024) file.remove(false);
      var stream = Components.classes["@mozilla.org/network/file-output-stream;1"]
                             .createInstance(Components.interfaces.nsIFileOutputStream);
      // WRONLY | CREATE_FILE | APPEND
      stream.init(file, 0x02 | 0x08 | 0x10, 0o644, 0);
      var line = new Date().toISOString() + "  " + msg + "\n";
      stream.write(line, line.length);
      stream.close();
    } catch(e) {
      try { log("updateLog write error: " + e); } catch(e2) {}
    }
  }

  function openSailorUpdateLog(win) {
    try {
      var file = seafariUpdateLogFile();
      if (!file || !file.exists()) return;
      var proc = Components.classes["@mozilla.org/process/util;1"]
                           .createInstance(Components.interfaces.nsIProcess);
      // English: The log has no handler of its own, so open it in Notepad on
      // Windows; elsewhere xdg-open is enough.
      // Español: El log no tiene aplicación asociada, así que en Windows se abre
      // con Notepad; en el resto xdg-open es suficiente.
      var args = [file.path];
      if (Services.appinfo.OS === "WINNT") {
        var notepad = Services.dirsvc.get("SysD", Components.interfaces.nsIFile);
        notepad.append("notepad.exe");
        proc.init(notepad);
      } else {
        var opener = Components.classes["@mozilla.org/file/local;1"]
                               .createInstance(Components.interfaces.nsIFile);
        opener.initWithPath("/usr/bin/xdg-open");
        proc.init(opener);
      }
      proc.run(false, args, args.length);
    } catch(e) { log("openSailorUpdateLog error: " + e); }
  }

  function copySailorUpdateLog(win) {
    try {
      var file = seafariUpdateLogFile();
      if (!file || !file.exists()) return;
      var fstream = Components.classes["@mozilla.org/network/file-input-stream;1"]
                              .createInstance(Components.interfaces.nsIFileInputStream);
      fstream.init(file, -1, 0, 0);
      var text = NetUtilText(fstream);
      try { fstream.close(); } catch(e) {}
      Components.classes["@mozilla.org/widget/clipboardhelper;1"]
                .getService(Components.interfaces.nsIClipboardHelper)
                .copyString(text);
    } catch(e) { log("copySailorUpdateLog error: " + e); }
  }

  function NetUtilText(stream) {
    try {
      return ChromeUtils.importESModule("resource://gre/modules/NetUtil.sys.mjs").NetUtil
                       .readInputStreamToString(stream, stream.available(), { charset: "UTF-8" });
    } catch(e) { return ""; }
  }

  function versionParts(v) {
    return String(v || "").replace(/^v/i, "").split(/[.+-]/).map(function(p) {
      return parseInt(p, 10) || 0;
    });
  }

  function isNewerVersion(candidate, current) {
    var a = versionParts(candidate);
    var b = versionParts(current);
    var len = Math.max(a.length, b.length);
    for (var i = 0; i < len; i++) {
      var x = a[i] || 0;
      var y = b[i] || 0;
      if (x > y) return true;
      if (x < y) return false;
    }
    return false;
  }

  function scheduleUpdateCheck(win) {
    try {
      if (Services.appinfo.OS !== "WINNT") return;
      try { if (Services.prefs.getBoolPref("seafari.update.disabled", false)) return; } catch(e) {}
      if (updateCheckScheduled) return;
      updateCheckScheduled = true;
      later(function() { checkSailorUpdate(win); }, 60000);
      log("Update check scheduled in 60s");
    } catch(e) { log("scheduleUpdateCheck error: " + e); }
  }

  // English: GitHub lookup for both the startup notice and About. It runs on the
  // privileged network stack (NetUtil + system principal) instead of the window's
  // XHR/fetch: on Windows those came back empty or blocked by the chrome page's
  // CSP, which is why the check and the download failed there.
  // Español: Consulta a GitHub para el aviso del arranque y Acerca de. Usa la
  // pila de red privilegiada (NetUtil + principal de sistema) en vez del XHR/fetch
  // de la ventana: en Windows volvían vacíos o bloqueados por la CSP de chrome,
  // que es por lo que fallaban el chequeo y la descarga.
  function seafariNetUtil() {
    return ChromeUtils.importESModule("resource://gre/modules/NetUtil.sys.mjs").NetUtil;
  }

  function fetchUpdateInfoFromReleasePage(callback) {
    // English: Fallback: /releases/latest redirects to /releases/tag/vX.Y.Z.
    // The installer name is deterministic, so no API response is needed.
    // Español: Reserva: /releases/latest redirige a /releases/tag/vX.Y.Z.
    // El nombre del instalador es fijo, así que no hace falta la API.
    try {
      var NetUtil = seafariNetUtil();
      var channel = NetUtil.newChannel({
        uri: Services.io.newURI("https://github.com/InledGroup/seafari/releases/latest"),
        loadUsingSystemPrincipal: true
      });
      var seenUrl = "";
      channel.asyncOpen({
        onStartRequest: function(req) {
          try { seenUrl = req.QueryInterface(Components.interfaces.nsIHttpChannel).URI.spec; } catch(e) {}
          try { req.cancel(Components.results.NS_BINDING_ABORTED); } catch(e) {}
        },
        onDataAvailable: function() {},
        onStopRequest: function() {
          try {
            var m = seenUrl.match(/\/releases\/tag\/v?([0-9][^\/?#]*)/);
            if (!m) { updateLog("Fallback: no tag in " + seenUrl); callback(null); return; }
            var version = decodeURIComponent(m[1]);
            updateLog("Fallback found " + version + " via " + seenUrl);
            callback({
              version: version,
              assetUrl: "https://github.com/InledGroup/seafari/releases/download/v" + version +
                        "/Sailor-" + version + "-windows-x64-setup.exe"
            });
          } catch(e) { log("Update fallback error: " + e); callback(null); }
        }
      }, null);
    } catch(e) {
      log("Update fallback setup error: " + e);
      callback(null);
    }
  }

  function fetchUpdateInfo(win, callback) {
    var finished = false;
    function done(info) {
      if (finished) return;
      finished = true;
      try { callback(info); } catch(e) { log("fetchUpdateInfo callback error: " + e); }
    }
    function fallback() { fetchUpdateInfoFromReleasePage(done); }
    updateLog("Check started (current " + SEAFARI_VERSION + ")");
    try {
      var NetUtil = seafariNetUtil();
      NetUtil.asyncFetch({
        uri: Services.io.newURI(UPDATE_API),
        loadUsingSystemPrincipal: true
      }, function(stream, status) {
        try {
          if (!Components.isSuccessCode(status)) {
            updateLog("API fetch failed: 0x" + status.toString(16));
            fallback();
            return;
          }
          var text = NetUtil.readInputStreamToString(stream, stream.available(), { charset: "UTF-8" });
          var release = JSON.parse(text);
          var latest = String(release.tag_name || release.name || "").replace(/^v/i, "");
          if (!latest) { updateLog("API response had no tag"); fallback(); return; }
          var assetUrl = "";
          var assets = release.assets || [];
          for (var i = 0; i < assets.length; i++) {
            var n = assets[i].name || "";
            if (/windows.*setup\.exe$/i.test(n)) { assetUrl = assets[i].browser_download_url; break; }
          }
          if (!assetUrl) {
            assetUrl = "https://github.com/InledGroup/seafari/releases/download/v" + latest +
                       "/Sailor-" + latest + "-windows-x64-setup.exe";
          }
          updateLog("API ok: latest=" + latest + " asset=" + assetUrl);
          done({ version: latest, assetUrl: assetUrl });
        } catch(e) {
          updateLog("API parse error: " + e);
          fallback();
        }
      });
    } catch(e) {
      log("fetchUpdateInfo error: " + e);
      fallback();
    }
  }

  function checkSailorUpdate(win) {
    try {
      if (!win || win.closed) { updateCheckScheduled = false; return; }
      fetchUpdateInfo(win, function(info) {
        try {
          if (!info) return;
          if (!isNewerVersion(info.version, SEAFARI_VERSION)) {
            updateLog("Up to date (" + SEAFARI_VERSION + ")");
            return;
          }
          updateLog("Update available: " + info.version);
          showUpdateNotice(win, info.version, info.assetUrl);
        } catch(e) { log("checkSailorUpdate error: " + e); }
      });
    } catch(e) { log("checkSailorUpdate error: " + e); }
  }

  function showUpdateNotice(win, version, assetUrl) {
    try {
      var doc = win.document;
      var toolbox = doc.getElementById("navigator-toolbox");
      if (!toolbox || updateNoticeShown || doc.getElementById("seafari-update-notice")) return;
      updateNoticeShown = true;

      var bar = doc.createXULElement ? doc.createXULElement("hbox") : doc.createElement("hbox");
      bar.id = "seafari-update-notice";
      bar.setAttribute("align", "center");
      bar.style.cssText = "display:-moz-box;-moz-box-align:center;padding:6px 12px;background:linear-gradient(90deg,#0a63d6 0%,#0A5CFF 100%);color:#fff;";

      var label = doc.createXULElement ? doc.createXULElement("label") : doc.createElement("label");
      label.setAttribute("value", "Sailor " + version + " is available. You are on " + SEAFARI_VERSION + ".");
      label.style.cssText = "color:#fff;font-size:12.5px;-moz-box-flex:1;";
      bar.appendChild(label);

      var spacer = doc.createXULElement ? doc.createXULElement("spacer") : doc.createElement("spacer");
      spacer.setAttribute("flex", "1");
      bar.appendChild(spacer);

      var updateBtn = doc.createXULElement ? doc.createXULElement("label") : doc.createElement("label");
      updateBtn.className = "text-link";
      updateBtn.setAttribute("value", "Update now");
      updateBtn.style.cssText = "color:#fff;font-weight:600;cursor:pointer;margin-inline-end:10px;";
      updateBtn.addEventListener("click", function() {
        // English: Only a real installer asset can be downloaded and run; if the
        // release has none, open the release page instead.
        // Español: Solo se puede descargar y ejecutar un instalador real; si la
        // release no tiene ninguno, abre la página de la release.
        if (!/\.exe(\?|$)/i.test(assetUrl)) {
          openUpdatePage(win, assetUrl);
          return;
        }
        if (seafariUpdateState.phase === "downloading") return;
        downloadSailorUpdate(win, assetUrl, version).catch(function(err) {
          log("downloadSailorUpdate error: " + err);
        });
      }, true);
      bar.appendChild(updateBtn);

      // English: Follow the shared download state so this bar shows the same
      // percentage as About, and keeps it after the bar was hidden and shown.
      // Español: Sigue el estado compartido de la descarga para que esta barra
      // muestre el mismo porcentaje que Acerca de, y lo mantenga al ocultarla.
      var noticeRender = function(state) {
        try {
          if (state.phase === "downloading") {
            updateBtn.setAttribute("value", "Downloading update..." +
              (state.percent >= 0 ? " " + state.percent + "%" : ""));
          } else if (state.phase === "ready") {
            updateBtn.setAttribute("value", "Opening installer...");
          } else if (state.phase === "error") {
            updateBtn.setAttribute("value", "Download failed - retry");
          } else {
            updateBtn.setAttribute("value", "Update now");
          }
        } catch(e) {}
      };
      seafariUpdateAddListener(noticeRender);

      var close = doc.createXULElement ? doc.createXULElement("toolbarbutton") : doc.createElement("toolbarbutton");
      close.setAttribute("label", "\u2715");
      close.setAttribute("tooltiptext", "Hide");
      close.style.cssText = "color:#fff;opacity:0.8;cursor:pointer;min-width:20px;";
      close.addEventListener("click", function() {
        try { seafariUpdateRemoveListener(noticeRender); } catch(e) {}
        try { bar.remove(); } catch(e) {}
      }, true);
      bar.appendChild(close);

      var anchor = doc.getElementById("notifications-toolbar");
      if (anchor && anchor.parentNode === toolbox) {
        toolbox.insertBefore(bar, anchor.nextSibling);
      } else {
        toolbox.appendChild(bar);
      }
    } catch(e) { log("showUpdateNotice error: " + e); }
  }

  function openUpdatePage(win, url) {
    try {
      if (typeof win.openTrustedLinkIn === "function") win.openTrustedLinkIn(url, "tab");
      else win.openWebLinkIn(url, "tab");
    } catch(e) { log("openUpdatePage error: " + e); }
  }

  function downloadSailorUpdate(win, url, version) {
    // English: Stream the installer to %TEMP% on the privileged network stack,
    // then run it and quit so the setup can replace the locked files. The old
    // fetch+arrayBuffer path buffered ~120 MB in chrome and failed on Windows.
    // Progress goes to the shared state, so the UI can come and go while this
    // keeps transferring; a second call reuses the transfer already running.
    // Español: Descarga el instalador a %TEMP% en streaming con la pila
    // privilegiada, lo ejecuta y cierra para que el setup reemplace los archivos
    // bloqueados. El fetch+arrayBuffer anterior cargaba ~120 MB y fallaba en Windows.
    // El progreso va al estado compartido, así la interfaz puede abrirse y cerrarse
    // mientras la transferencia sigue; una segunda llamada reutiliza la que corre.
    if (seafariDownloadPromise) return seafariDownloadPromise;
    var PromiseCtor = (win && win.Promise) || Promise;
    seafariUpdateSet({ phase: "downloading", version: version || "", received: 0, total: 0, error: "" });

    var promise = new PromiseCtor(function(resolve, reject) {
      var lastProgressAt = 0;
      function fail(message) {
        seafariUpdateSet({ phase: "error", error: message });
        reject(new Error(message));
      }
      try {
        var NetUtil = seafariNetUtil();
        var tmp = Services.dirsvc.get("TmpD", Components.interfaces.nsIFile);
        var dest = tmp.clone();
        dest.append("Sailor-" + version + "-windows-x64-setup.exe");
        updateLog("Download start v" + version + " -> " + dest.path);
        updateLog("Download url " + url);

        var out = Components.classes["@mozilla.org/network/file-output-stream;1"]
                            .createInstance(Components.interfaces.nsIFileOutputStream);
        // WRONLY | CREATE_FILE | TRUNCATE
        out.init(dest, 0x02 | 0x08 | 0x20, 0o644, 0);

        var written = 0;
        var writeFailed = null;
        var bis = null;
        var channel = NetUtil.newChannel({ uri: Services.io.newURI(url), loadUsingSystemPrincipal: true });
        channel.asyncOpen({
          onStartRequest: function(req) {
            try {
              var http = req.QueryInterface(Components.interfaces.nsIHttpChannel);
              var clen = -1;
              try { clen = http.getResponseHeader("content-length"); } catch(e) {}
              updateLog("Response " + http.responseStatus + " " + http.URI.spec + " len=" + clen);
              var total = parseInt(clen, 10);
              if (total > 0) seafariUpdateSet({ total: total });
              if (http.responseStatus >= 400) {
                updateLog("HTTP error " + http.responseStatus + " for " + url);
                try { req.cancel(Components.results.NS_BINDING_ABORTED); } catch(e) {}
              }
            } catch(e) { updateLog("onStartRequest error: " + e); }
          },
          onDataAvailable: function(req, stream, offset, count) {
            // English: writeFrom() is not implemented on the file output stream
            // (NS_ERROR_NOT_IMPLEMENTED), so read fixed-size chunks and write
            // them. readBytes() gives a binary string that write() stores as-is.
            // Español: writeFrom() no está implementado en el stream de fichero
            // (NS_ERROR_NOT_IMPLEMENTED), así que se leen bloques y se escriben.
            // readBytes() devuelve una cadena binaria que write() guarda tal cual.
            try {
              if (!bis) {
                bis = Components.classes["@mozilla.org/binaryinputstream;1"]
                                .createInstance(Components.interfaces.nsIBinaryInputStream);
                bis.setInputStream(stream);
              }
              var remaining = count;
              while (remaining > 0) {
                var chunk = bis.readBytes(Math.min(remaining, 262144));
                if (!chunk || !chunk.length) break;
                out.write(chunk, chunk.length);
                remaining -= chunk.length;
                written += chunk.length;
              }
              // English: Repaint at most ~8 times per second; the stream delivers
              // many small chunks and redrawing each one would stall the download.
              // Español: Repintar como mucho ~8 veces por segundo; el stream entrega
              // muchos bloques pequeños y redibujar cada uno frenaría la descarga.
              var now = Date.now();
              if (now - lastProgressAt >= 120) {
                lastProgressAt = now;
                seafariUpdateSet({ received: written });
              }
            } catch(e) {
              writeFailed = String(e);
              updateLog("Write error after " + written + " bytes: " + e);
              try { req.cancel(Components.results.NS_BINDING_ABORTED); } catch(e2) {}
            }
          },
          onStopRequest: function(req, status) {
            try { out.close(); } catch(e) {}
            try {
              var size = dest.exists() ? dest.fileSize : 0;
              var httpStatus = 0;
              try { httpStatus = req.QueryInterface(Components.interfaces.nsIHttpChannel).responseStatus; } catch(e) {}
              updateLog("Download stop: status=0x" + status.toString(16) + " http=" + httpStatus +
                        " received=" + written + " file=" + size);
              if (httpStatus >= 400) { fail("HTTP " + httpStatus); return; }
              if (writeFailed) { fail("write: " + writeFailed); return; }
              if (!Components.isSuccessCode(status)) { fail("0x" + status.toString(16)); return; }
              if (size < 20 * 1024 * 1024) { fail("incomplete " + size + " bytes"); return; }
              updateLog("Download ok: " + dest.path + " (" + size + " bytes)");
              seafariUpdateSet({ phase: "ready", received: size, total: size });
              launchSailorInstaller(dest);
              resolve();
            } catch(e) {
              updateLog("Download finish error: " + e);
              fail(String(e));
            }
          }
        }, null);
      } catch(e) {
        updateLog("Download setup error: " + e);
        fail(String(e));
      }
    });

    // English: Keep the promise around while the transfer runs so a second click
    // (or a reopened About popup) joins it instead of starting another download.
    // Español: Mantener la promesa mientras dura la transferencia para que un
    // segundo clic (o reabrir Acerca de) se una a ella en vez de descargar otra vez.
    seafariDownloadPromise = promise;
    promise.then(function() { seafariDownloadPromise = null; },
                 function() { seafariDownloadPromise = null; });
    return promise;
  }

  function launchSailorInstaller(file) {
    try {
      var proc = Components.classes["@mozilla.org/process/util;1"]
                           .createInstance(Components.interfaces.nsIProcess);
      proc.init(file);
      proc.run(false, [], 0);
      log("Update installer launched: " + file.path);
      // English: Give the installer a moment, then quit so files unlock.
      // Español: Dar un momento al instalador y cerrar para liberar archivos.
      later(function() {
        try { Services.startup.quit(Components.interfaces.nsIAppStartup.eAttemptQuit); } catch(e) {}
      }, 2500);
    } catch(e) { log("launchSailorInstaller error: " + e); }
  }

  function setupOverlayUI(win) {
    try {
      var doc = win.document;
      patchSailorAbout(win);
      scheduleUpdateCheck(win);
      var toolbox = doc.getElementById("navigator-toolbox");
      if (!toolbox || win._seafariOverlayAdded) return;
      win._seafariOverlayAdded = true;
      setupPulsarNotice(win);

      var hidden = false;
      function setHidden(h) {
        h = !!h;
        if (h === hidden) return;
        hidden = h;
        try {
          if (h) {
            updateToolboxHeight();
            toolbox.classList.add("seafari-toolbox-hidden");
          } else {
            toolbox.classList.remove("seafari-toolbox-hidden");
          }
        } catch(e) {}
        log("OVERLAY-HIDE " + hidden);
      }

      function updateToolboxHeight() {
        try {
          if (!toolbox.classList.contains("seafari-toolbox-hidden")) {
            var rect = toolbox.getBoundingClientRect();
            if (rect.height > 20) {
              win.document.documentElement.style.setProperty("--seafari-toolbox-height", Math.round(rect.height) + "px");
            }
          }
        } catch(e) {}
      }
      later(updateToolboxHeight, 500);
      win.addEventListener("resize", function() { later(updateToolboxHeight, 100); });

      var urlbar = doc.getElementById("urlbar");

      function isTopProtected() {
        try {
          if (urlbar && doc.activeElement && urlbar.contains(doc.activeElement)) return true;
          var popups = doc.querySelectorAll("menupopup[open], panel[open], #widget-overflow[open]");
          if (popups && popups.length > 0) return true;
        } catch(e) {}
        return false;
      }

      // --- Instant Direction-Based Scroll Listener ---
      var scrollAccum = 0;
      var lastWheelTime = 0;
      win.addEventListener("wheel", function(ev) {
        try {
          if (isTopProtected()) {
            setHidden(false);
            return;
          }
          var now = Date.now();
          if (now - lastWheelTime > 250) scrollAccum = 0;
          lastWheelTime = now;

          if (ev.deltaY > 0) {
            scrollAccum = Math.max(0, scrollAccum) + ev.deltaY;
            if (scrollAccum >= 5 || ev.deltaY >= 6) {
              setHidden(true);
              scrollAccum = 0;
            }
          } else if (ev.deltaY < 0) {
            scrollAccum = Math.min(0, scrollAccum) + ev.deltaY;
            if (scrollAccum <= -3 || ev.deltaY <= -4) {
              setHidden(false);
              scrollAccum = 0;
            }
          }
        } catch(e) {}
      }, { capture: true, passive: true });

      // --- Keydown Scroll Listener ---
      win.addEventListener("keydown", function(ev) {
        try {
          if (isTopProtected()) return;
          var target = ev.target;
          var tag = target && target.tagName ? target.tagName.toLowerCase() : "";
          if (tag === "input" || tag === "textarea" || (target && target.isContentEditable)) return;

          if (ev.key === "PageDown" || ev.key === "ArrowDown" || (ev.key === " " && !ev.shiftKey)) {
            setHidden(true);
          } else if (ev.key === "PageUp" || ev.key === "ArrowUp" || ev.key === "Home" || (ev.key === " " && ev.shiftKey)) {
            setHidden(false);
          }
        } catch(e) {}
      }, { capture: true, passive: true });

      // --- Mouse near top edge (<45px) brings back toolbar ---
      win.addEventListener("mousemove", function(ev) {
        try {
          if (ev.clientY < 45) {
            setHidden(false);
            scrollAccum = 0;
          }
        } catch(e) {}
      }, { capture: true, passive: true });

      // --- Dynamic Adaptive Toolbar Luminance Detector ---
      function updateToolbarLuminance() {
        try {
          // English: Read the colour that is really painted: the first of nav-bar, tabs
          // toolbar and toolbox that is not (nearly) transparent, then the theme variables
          // the adaptive extension sets on the root. A transparent toolbox used to read as
          // black, which left dark text on a dark bar.
          // Español: Leer el color realmente pintado: el primero entre nav-bar, barra de
          // pestañas y toolbox que no sea (casi) transparente, y luego las variables del
          // tema que pone la extensión adaptativa en la raíz. Un toolbox transparente se
          // leía como negro y dejaba texto oscuro sobre barra oscura.
          var rgb = null;
          var parse = function(str) {
            var m = String(str || "").match(/rgba?\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)(?:[,\s/]+([\d.]+%?))?/);
            if (!m) return null;
            var al = 1;
            if (m[4] !== undefined) { al = m[4].slice(-1) === "%" ? parseFloat(m[4]) / 100 : parseFloat(m[4]); }
            return { r: parseFloat(m[1]), g: parseFloat(m[2]), b: parseFloat(m[3]), a: al };
          };
          var ids = ["nav-bar", "TabsToolbar"];
          var els = [];
          for (var i = 0; i < ids.length; i++) { var e = doc.getElementById(ids[i]); if (e) els.push(e); }
          els.push(toolbox);
          for (var k = 0; k < els.length && !rgb; k++) {
            var c = parse(win.getComputedStyle(els[k]).backgroundColor);
            if (c && c.a > 0.4) rgb = c;
          }
          if (!rgb) {
            var cs = win.getComputedStyle(doc.documentElement);
            var vars = ["--lwt-accent-color", "--toolbar-bgcolor"];
            for (var v = 0; v < vars.length && !rgb; v++) {
              var c2 = parse(cs.getPropertyValue(vars[v]));
              if (c2 && c2.a > 0.4) rgb = c2;
            }
          }
          if (!rgb) return;
          var lum = 0.299 * rgb.r + 0.587 * rgb.g + 0.114 * rgb.b;
          var themeVal = lum < 145 ? "dark" : "light";
          if (doc.documentElement.getAttribute("seafari-toolbar-theme") !== themeVal) {
            doc.documentElement.setAttribute("seafari-toolbar-theme", themeVal);
          }
        } catch(e) {}
      }

      updateToolbarLuminance();
      later(updateToolbarLuminance, 100);
      later(updateToolbarLuminance, 400);
      later(updateToolbarLuminance, 1000);
      later(updateToolbarLuminance, 2000);
      later(updateToolbarLuminance, 3500);
      later(updateToolbarLuminance, 5000);

      // --- Tab switch / Navigation brings back toolbar & updates luminance ---
      win.addEventListener("TabSelect", function() {
        setHidden(false);
        scrollAccum = 0;
        later(updateToolboxHeight, 100);
        later(updateToolbarLuminance, 50);
        later(updateToolbarLuminance, 250);
        later(updateToolbarLuminance, 800);
      }, true);

      try {
        var lumObserver = new win.MutationObserver(function() {
          updateToolbarLuminance();
        });
        lumObserver.observe(toolbox, { attributes: true, attributeFilter: ["style", "class"] });
        lumObserver.observe(doc.documentElement, { attributes: true, attributeFilter: ["style", "class"] });
        lumObserver.observe(toolbox, { subtree: true, childList: true });
      } catch(e) {}

      try {
        var lastLumCheck = 0;
        var lumPollId = null;
        function pollLuminance() {
          var now = Date.now();
          if (now - lastLumCheck > 300) {
            lastLumCheck = now;
            updateToolbarLuminance();
          }
        }
        // English: Keep checking for the whole life of the window (one cheap style read
        // every 700 ms) and on every theme update, so a colour that arrives late is caught.
        // Español: Seguir comprobando durante toda la vida de la ventana (una lectura de
        // estilo barata cada 700 ms) y en cada actualización de tema, para cazar un color tardío.
        function startLumPoll() {
          if (lumPollId) return;
          lumPollId = win.setInterval(pollLuminance, 700);
        }
        startLumPoll();
        win.addEventListener("unload", function() {
          if (lumPollId) { win.clearInterval(lumPollId); lumPollId = null; }
          try { Services.obs.removeObserver(themeObs, "lightweight-theme-styling-update"); } catch(e) {}
        }, { once: true });
        var themeObs = { observe: function() {
          later(updateToolbarLuminance, 30);
          later(updateToolbarLuminance, 300);
          later(updateToolbarLuminance, 1000);
        } };
        try { Services.obs.addObserver(themeObs, "lightweight-theme-styling-update"); } catch(e) {}
        win.addEventListener("TabSelect", function() { startLumPoll(); }, true);
      } catch(e) {}

      if (urlbar) {
        urlbar.addEventListener("focusin", function() { setHidden(false); updateToolbarLuminance(); });
        urlbar.addEventListener("focusout", function() { scrollAccum = 0; updateToolbarLuminance(); });
      }

    } catch(e) { log("setupOverlayUI error: " + e); }
  }

  var overlayObsSvc = Components.classes["@mozilla.org/observer-service;1"]
                                 .getService(Components.interfaces.nsIObserverService);
  var overlayObs = {
    observe: function(aSubject) {
      var w = aSubject;
      w.addEventListener("load", function() {
        if (w.location && w.location.href === "chrome://browser/content/browser.xhtml") {
          setupOverlayUI(w);
        }
      }, { once: true });
    }
  };
  overlayObsSvc.addObserver(overlayObs, "domwindowopened", false);

  // English: Safety net: if Firefox's native About dialog opens anyway (other
  // build/locale), close it and show the Sailor window instead.
  // Español: Red de seguridad: si el diálogo Acerca de nativo se abre de todas
  // formas (otra build/idioma), ciérralo y muestra la ventana de Sailor.
  overlayObsSvc.addObserver({
    observe: function(aSubject) {
      var w = aSubject;
      w.addEventListener("load", function() {
        try {
          var href = (w.location && w.location.href) || "";
          if (href.indexOf("aboutDialog.xhtml") === -1) return;
          try { w.close(); } catch(e) {}
          if (Date.now() - seafariAboutOpenedAt > 3000) {
            var parent = w.opener;
            openSailorAbout(parent && parent.document ? parent : null);
          }
        } catch(e) {}
      }, { once: true });
    }
  }, "domwindowopened", false);

  var overlayMediator = Components.classes["@mozilla.org/appshell/window-mediator;1"]
                                   .getService(Components.interfaces.nsIWindowMediator);
  var overlayWins = overlayMediator.getEnumerator("navigator:browser");
  while (overlayWins.hasMoreElements()) {
    var ow = overlayWins.getNext();
    if (ow.location && ow.location.href === "chrome://browser/content/browser.xhtml") {
      setupOverlayUI(ow);
    }
  }
} catch (e) {
  // Overlay UI is optional; never break startup
}
EOF

echo "Preparing Theme Folder..."
THEME_DIR="$FIREFOX_DIR/seafari-theme"
mkdir -p "$THEME_DIR"
cp -r MacTahoe icons userChrome.css userContent.css customChrome.css newtab.html welcome.html "$THEME_DIR/"
cp "sailor.png" "$THEME_DIR/sailor.png"

# English: Bake the build target into the new tab pages. The Safari user-agent
# override hides the real OS from JS, so the Windows PulsarOS promo cannot rely
# on navigator.userAgent at runtime.
# Español: Grabar el target del build en las páginas de nueva pestaña. El override
# del user-agent de Safari oculta el SO real a JS, así que el aviso de PulsarOS no
# puede depender de navigator.userAgent en runtime.
PLATFORM_VALUE="linux"
if [ "$TARGET_OS" == "windows" ]; then PLATFORM_VALUE="windows"; fi
sed -i "s/__SEAFARI_PLATFORM__/$PLATFORM_VALUE/g" \
    "$THEME_DIR/newtab.html" \
    "$FIREFOX_DIR/tab-overview/newtab.js"

cat <<EOF >> "$THEME_DIR/userContent.css"
@-moz-document url-prefix("about:welcome") {
    .section-secondary, .hero-image, .onboarding-hero-image, .page-header-image, .welcome-image, .fox-image, .illustration, .brand-logo, .logo-container {
        display: none !important;
    }
    .onboardingContainer {
        background: #1a1a1a !important;
        background-image: none !important;
    }
    .screen {
        display: flex !important;
        justify-content: center !important;
        align-items: center !important;
        background: transparent !important;
    }
    .section-main {
        width: 100% !important;
        max-width: 800px !important;
        margin: 0 auto !important;
        background: transparent !important;
        display: flex !important;
        flex-direction: column !important;
        align-items: center !important;
    }
    .main-content {
        max-width: 100% !important;
        margin: 0 !important;
        display: flex !important;
        flex-direction: column !important;
        align-items: center !important;
        justify-content: center !important;
        text-align: center !important;
        background-color: transparent !important;
    }
    h1, h2, p, span, label { color: white !important; }
}
@-moz-document url("about:home"), url("about:newtab") {
    body { background-color: #1a1a1a !important; }
    .activity-stream { background: transparent !important; }
    .search-wrapper, .wordmark { display: none !important; }

    .logo-and-wordmark {
        display: flex !important;
        justify-content: center !important;
        margin-top: 60px !important;
        margin-bottom: 20px !important;
    }
    .logo {
        background: url("sailor.png") no-repeat center !important;
        background-size: contain !important;
        width: 120px !important;
        height: 120px !important;
        display: block !important;
    }

    /* Titles */
    .section-title span { visibility: hidden !important; }
    .section-title span::before { visibility: visible !important; font-weight: 600 !important; font-size: 24px !important; color: white !important; }

    .top-sites .section-title span::before { content: "Favorites" !important; }
    .highlights .section-title span::before { content: "Frequently Visited" !important; }

    /* Top Sites (Favorites) */
    .top-site-outer .tile {
        background-color: rgba(255, 255, 255, 0.1) !important;
        border-radius: 12px !important;
        backdrop-filter: blur(10px) !important;
        width: 70px !important;
        height: 70px !important;
        box-shadow: 0 4px 15px rgba(0,0,0,0.2) !important;
    }
    .top-site-outer .title { color: white !important; font-weight: 500 !important; margin-top: 8px !important; }

    /* Highlights (Frequently Visited) */
    .highlights .card-outer {
        background: rgba(255, 255, 255, 0.05) !important;
        border-radius: 16px !important;
        overflow: hidden !important;
        border: 1px solid rgba(255, 255, 255, 0.1) !important;
        transition: transform 0.2s !important;
    }
    .highlights .card-outer:hover { transform: scale(1.02) !important; background: rgba(255, 255, 255, 0.08) !important; }
    .highlights .card-preview-image-outer { height: 120px !important; }
    .highlights .card-title { color: white !important; padding: 10px !important; }
    .highlights .card-context { display: none !important; }
}
@-moz-document url-prefix("about:") { .brand-logo, .logo { background: url("sailor.png") no-repeat center !important; background-size: contain !important; } }

/* English: Hide enterprise policy / managed warnings and organization updates notice in preferences */
/* Español: Ocultar advertencias de directiva empresarial / administración y aviso de actualizaciones de la organización en preferencias */
@-moz-document url-prefix("about:preferences") {
    #policies-container,
    #policies-container-content,
    .enterprise-controlled,
    .managed-box,
    #managed-box,
    #updateSettingsContainer .box-container,
    #updateApp .box-container,
    .box-container:has(span[id="label"]),
    .box-container:has(slot[name="actions-start"]) {
        display: none !important;
    }
}

/* English: Hide Waterfox's own theme controls. Sailor fixes the theme through
   policies, so letting the user change it would only break the look. */
/* Español: Ocultar los controles de tema de Waterfox. Sailor fija el tema con
   políticas, así que dejar que el usuario lo cambie solo rompería el aspecto. */
@-moz-document url-prefix("about:preferences") {
    setting-group[groupid="waterfoxBrowserStyle"],
    setting-group[groupid="waterfoxThemeColors"],
    setting-group[groupid="browserTheme"],
    #browser-theme-group,
    #web-appearance-manage-themes-link {
        display: none !important;
    }
}

/* Apple Safari layout variables and overrides */
@-moz-document url-prefix("about:"), url-prefix("chrome://"), url-prefix("resource://") {
    :root {
        --color-violet-10: #004da6 !important;
        --color-violet-20: #005dc2 !important;
        --color-violet-30: #0A5CFF !important;
        --color-violet-40: #0A5CFF !important;
        --color-violet-50: #0A5CFF !important;
        --color-violet-60: #0A5CFF !important;
        --color-violet-70: #004da6 !important;
        --color-violet-80: #005dc2 !important;
        --color-violet-90: #0A5CFF !important;
        --color-accent-primary: #0A5CFF !important;
        --color-accent-primary-hover: #005dc2 !important;
        --color-accent-primary-active: #004da6 !important;
        --button-background-color-primary: #0A5CFF !important;
        --button-background-color-primary-hover: #005dc2 !important;
        --button-background-color-primary-active: #004da6 !important;
        --in-content-primary-button-background: #0A5CFF !important;
        --in-content-primary-button-background-hover: #005dc2 !important;
        --in-content-primary-button-background-active: #004da6 !important;
        --newtab-primary-action-background: #0A5CFF !important;
        --theme-primary-color: #0A5CFF !important;
        --theme-primary-hover-color: #005dc2 !important;
        --theme-primary-active-color: #004da6 !important;
        --button-border-radius: 999px !important;
    }

    /* Style main-buttons globally to look like macOS Tahoe (Flat Blue) */
    moz-box-item,
    moz-box-button,
    moz-box-link,
    moz-box-group {
        --seafari-pill-radius: 7px;
    }

    button,
    .button,
    moz-button {
        border-radius: var(--seafari-pill-radius, 999px) !important;
        --button-border-radius: var(--seafari-pill-radius, 999px) !important;
        --button-border-radius-hover: var(--seafari-pill-radius, 999px) !important;
        --button-border-radius-active: var(--seafari-pill-radius, 999px) !important;
        --button-border-radius-large: var(--seafari-pill-radius, 999px) !important;
        --button-border-radius-medium: var(--seafari-pill-radius, 999px) !important;
        --button-border-radius-small: var(--seafari-pill-radius, 999px) !important;
        --button-background-color-primary: #0A5CFF !important;
        --button-background-color-primary-hover: #005dc2 !important;
        --button-background-color-primary-active: #004da6 !important;
        --button-text-color-primary: white !important;
    }

    moz-button[appearance="primary"]:hover,
    moz-button[appearance="primary"] button:hover,
    moz-button[appearance="primary"] .button-background:hover,
    moz-button[appearance="primary"] button:hover > .button-background {
        background-color: #005dc2 !important;
        border-color: #005dc2 !important;
        --button-background-color-primary-hover: #005dc2 !important;
        --color-accent-primary-hover: #005dc2 !important;
    }

    button.main-button,
    button[type="submit"],
    .button-primary,
    button.button-primary,
    button.primary,
    button.dialog-button[default="true"],
    .dialog-button-box button[default="true"],
    #updateSettingsContainer button:not(moz-button),
    #aboutwelcome-onboarding button:not(moz-button) {
        background-color: #0A5CFF !important;
        background-image: none !important;
        border: none !important;
        color: white !important;
        box-shadow: none !important;
        text-shadow: none !important;
        cursor: pointer !important;
    }

    button.main-button:hover,
    button[type="submit"]:hover,
    .button-primary:hover,
    button.button-primary:hover,
    button.primary:hover,
    button.dialog-button[default="true"]:hover,
    .dialog-button-box button[default="true"]:hover,
    #updateSettingsContainer button:hover:not(moz-button),
    #aboutwelcome-onboarding button:hover:not(moz-button) {
        background-color: #005dc2 !important;
        background-image: none !important;
        box-shadow: none !important;
    }

    button.main-button:active,
    button[type="submit"]:active,
    .button-primary:active,
    button.button-primary:active,
    button.primary:active,
    button.dialog-button[default="true"]:active,
    .dialog-button-box button[default="true"]:active,
    #updateSettingsContainer button:active:not(moz-button),
    #aboutwelcome-onboarding button:active:not(moz-button) {
        background-color: #004da6 !important;
        background-image: none !important;
        box-shadow: none !important;
    }

    #category-more-from-mozilla,
    .category[name="more-from-mozilla"] {
        display: none !important;
    }
}
EOF

echo "Binary Patching (Safe Zip Method)..."
# English: We patch omni.ja safely by unzipping, updating branding files, sed'ing only text files, and re-zipping
# Español: Parcheamos omni.ja de forma segura descomprimiendo, actualizando los archivos de branding, aplicando sed solo a archivos de texto y volviendo a comprimir
patch_ja() {
    local ja_file=$1
    echo "Patching $ja_file safely..."
    if [ ! -f "$ja_file" ]; then
        echo "Warning: $ja_file not found, skipping."
        return
    fi

    local temp_dir
    temp_dir=$(mktemp -d)
    local SEAFARI_PNG_B64=""
    if [ -f "$ROOT_DIR/sailor.png" ]; then
        SEAFARI_PNG_B64=$(base64 -w 0 "$ROOT_DIR/sailor.png" 2>/dev/null || true)
    fi

    # English: Extract the omni.ja file to a temporary directory using unzip. Ignore warnings (unzip exits with 1 or 2 for extra bytes) but verify files were actually extracted.
    # Español: Extraer el archivo omni.ja a un directorio temporal usando unzip. Ignorar advertencias (unzip sale con 1 o 2 por bytes extra) pero verificar que los archivos realmente se hayan extraído.
    unzip -q "$ja_file" -d "$temp_dir" || true
    if [ -z "$(ls -A "$temp_dir")" ]; then
        echo "Error: Extraction of $ja_file failed, temporary directory is empty."
        exit 1
    fi

    # English: Replace specific brand configurations to match Sailor and Inled Group in brand.properties (all locales)
    # Español: Reemplazar configuraciones de marca específicas para coincidir con Sailor e Inled Group en brand.properties (todos los idiomas)
    find "$temp_dir" -name "brand.properties" -exec sed -i -E '
        s/^brandShortName[[:space:]]*=[[:space:]]*.*/brandShortName=Sailor/g;
        s/^brandFullName[[:space:]]*=[[:space:]]*.*/brandFullName=Sailor Browser/g;
        s/^vendorShortName[[:space:]]*=[[:space:]]*.*/vendorShortName=Inled Group/g
    ' {} + 2>/dev/null || true

    # English: Replace specific brand entity declarations to match Sailor and Inled Group in brand.dtd (all locales)
    # Español: Reemplazar declaraciones de entidad de marca específicas para coincidir con Sailor e Inled Group en brand.dtd (todos los idiomas)
    find "$temp_dir" -name "brand.dtd" -exec sed -i -E '
        s/<!ENTITY[[:space:]]+brandShortName[[:space:]]+"[^"]*"[[:space:]]*>/<!ENTITY brandShortName        "Sailor">/g;
        s/<!ENTITY[[:space:]]+brandFullName[[:space:]]+"[^"]*"[[:space:]]*>/<!ENTITY brandFullName         "Sailor Browser">/g;
        s/<!ENTITY[[:space:]]+vendorShortName[[:space:]]+"[^"]*"[[:space:]]*>/<!ENTITY vendorShortName       "Inled Group">/g
    ' {} + 2>/dev/null || true

    # English: Replace specific brand configurations to match Sailor and Inled Group in brand.ftl (all locales)
    # Español: Reemplazar configuraciones de marca específicas para coincidir con Sailor e Inled Group en brand.ftl (todos los idiomas)
    find "$temp_dir" -name "brand.ftl" -exec sed -i -E '
        s/^-brand-shorter-name[[:space:]]*=[[:space:]]*.*/-brand-shorter-name = Sailor/g;
        s/^-brand-short-name[[:space:]]*=[[:space:]]*.*/-brand-short-name = Sailor/g;
        s/^-brand-shortcut-name[[:space:]]*=[[:space:]]*.*/-brand-shortcut-name = Sailor/g;
        s/^-brand-full-name[[:space:]]*=[[:space:]]*.*/-brand-full-name = Sailor Browser/g;
        s/^-brand-product-name[[:space:]]*=[[:space:]]*.*/-brand-product-name = Sailor/g;
        s/^-vendor-short-name[[:space:]]*=[[:space:]]*.*/-vendor-short-name = Inled Group/g
    ' {} + 2>/dev/null || true

    # English: Waterfox ships search partner ads enabled; Sailor disables them
    # in the shipped defaults so the value is false even before policies load.
    # Español: Waterfox trae activados los anuncios de socios de búsqueda;
    # Sailor los desactiva en los defaults para que el valor sea false incluso
    # antes de cargar las políticas.
    find "$temp_dir" -name "02-privacy.js" -exec perl -pi -e 's/(waterfox\.blocker\.allowSearchPartnerAds",\s*)true/${1}false/' {} + 2>/dev/null || true

    # English: Remove Waterfox text and wordmarks. Only text resources are
    # touched: replacing inside .js/.mjs would break identifiers such as
    # WaterfoxBlockerService, WaterfoxTheme or the blocker observer topic.
    # Español: Eliminar los textos y marcas de Waterfox. Solo se tocan recursos
    # de texto: reemplazar en .js/.mjs rompería identificadores como
    # WaterfoxBlockerService, WaterfoxTheme o el topic del observador.
    find "$temp_dir" -type f \( -name "*.properties" -o -name "*.dtd" -o -name "*.ftl" -o -name "*.json" -o -name "*.xhtml" -o -name "*.xml" -o -name "*.html" -o -name "*.css" -o -name "*.txt" \) -exec perl -pi -e 's|Waterfox|Sailor|g; s|BrowserWorks|Inled Group|g' {} + 2>/dev/null || true

    # English: Three product surfaces are removed or fixed at the source:
    # - No default bookmarks: Waterfox ships its own links, and the automatic
    #   rename left invalid URLs.
    # - Profile colour picker kept, with no random theme: the first option
    #   keeps Adaptive Bar Colour; any other fixes a colour for that profile.
    # - No "Search partner ads" setting: Sailor always blocks them.
    # Español: Se quitan o corrigen tres cosas en el origen:
    # - Sin marcadores predeterminados: Waterfox trae enlaces propios y el
    #   renombrado automático dejaba URLs rotas.
    # - Selector de color de perfil conservado, sin tema aleatorio: la primera
    #   opción mantiene Adaptive Bar Colour; otra fija un color para ese perfil.
    # - Sin ajuste «Search partner ads»: Sailor siempre los bloquea.
    python3 - "$temp_dir" <<'PYEOF_PROFILE_FIXES'
import os, re, sys
root = sys.argv[1]

empty_bookmarks = """<!DOCTYPE NETSCAPE-Bookmark-file-1>
<html>
<head>
    <meta charset="UTF-8">
    <title>Bookmarks</title>
</head>
<body>
<h1>Bookmarks</h1>
<dl><p>
</dl><p>
</body>
</html>
"""

for dirpath, _, filenames in os.walk(root):
    if "default-bookmarks.html" in filenames:
        path = os.path.join(dirpath, "default-bookmarks.html")
        with open(path, "w", encoding="utf-8") as f:
            f.write(empty_bookmarks)
        print("Cleared default bookmarks: " + path)

    if "new-profile-card.mjs" in filenames:
        path = os.path.join(dirpath, "new-profile-card.mjs")
        with open(path, encoding="utf-8") as f:
            source = f.read()
        fixed = source.replace("this.setRandomTheme(isInAutomation),", "Promise.resolve(),")
        # English: Ask for the search engine on this same page, under the theme.
        # The browser chrome applies it through a frame script event.
        # Español: Preguntar el buscador en esta misma página, bajo el tema. El
        # chrome del navegador lo aplica con un evento del frame script.
        if "seafari-engine-section" not in fixed:
            engine_code = """
  seafariEngines = ["Brave", "Startpage", "DuckDuckGo", "Qwant", "Google"];
  seafariEngine = "Brave";

  seafariSendEngine() {
    try {
      document.dispatchEvent(
        new CustomEvent("SailorSetEngine", { bubbles: true, detail: this.seafariEngine })
      );
    } catch (e) {}
  }

  onSailorEngine(name) {
    this.seafariEngine = name;
    this.seafariSendEngine();
    this.requestUpdate();
  }

  onDoneClick() {
    this.seafariSendEngine();
    super.onDoneClick();
  }

  themesTemplate() {
    return html`${super.themesTemplate()}
      <div class="seafari-engine-section">
        <h2 class="seafari-engine-title">Search engine</h2>
        <div class="seafari-engines">
          ${this.seafariEngines.map(
            name => html`<label class="seafari-engine">
              <input
                type="radio"
                name="seafari-engine"
                .value=${name}
                ?checked=${name === this.seafariEngine}
                @change=${() => this.onSailorEngine(name)}
              />
              <span>${name}</span>
            </label>`
          )}
        </div>
      </div>`;
  }

  headerTemplate() {"""
            fixed = fixed.replace("\n  headerTemplate() {", engine_code, 1)
        if fixed != source:
            with open(path, "w", encoding="utf-8") as f:
                f.write(fixed)
            print("Disabled random profile theme in " + path)

    if "edit-profile-card.css" in filenames:
        path = os.path.join(dirpath, "edit-profile-card.css")
        with open(path, encoding="utf-8") as f:
            css = f.read()
        if "seafari-engine-section" not in css:
            css += """
.seafari-engine-section { margin-block: 12px 4px; }
.seafari-engine-title { font-size: 1.15em; font-weight: 600; margin: 0 0 8px; }
.seafari-engines { display: flex; flex-wrap: wrap; gap: 8px; }
.seafari-engine {
  display: flex; align-items: center; gap: 6px;
  padding: 8px 14px; border-radius: 8px;
  border: 1px solid color-mix(in srgb, currentColor 22%, transparent);
  cursor: pointer;
}
.seafari-engine:has(input:checked) { border-color: AccentColor; }
.seafari-engine input { margin: 0; }
"""
            with open(path, "w", encoding="utf-8") as f:
                f.write(css)
            print("Added search engine picker styles to " + path)

    if "edit-profile-card.mjs" in filenames:
        path = os.path.join(dirpath, "edit-profile-card.mjs")
        with open(path, encoding="utf-8") as f:
            source = f.read()
        marker = "    return html`<moz-visual-picker\n      type=\"listbox\"\n      id=\"themes\""
        hint = (
            "    return html`<p class=\"seafari-theme-hint\" style=\"margin:0 0 8px;opacity:.75;font-size:13px\">"
            "Leave it on <b>System</b> if you want Sailor&rsquo;s adaptive colour, which follows each page. "
            "Picking any other colour fixes this profile&rsquo;s colour and turns adaptive colour off.</p><moz-visual-picker\n"
            "      type=\"listbox\"\n      id=\"themes\""
        )
        if marker in source and "seafari-theme-hint" not in source:
            source = source.replace(marker, hint, 1)
            with open(path, "w", encoding="utf-8") as f:
                f.write(source)
            print("Added adaptive/fixed colour hint to profile theme picker in " + path)

    if "waterfoxAdBlocking.mjs" in filenames:
        path = os.path.join(dirpath, "waterfoxAdBlocking.mjs")
        with open(path, encoding="utf-8") as f:
            source = f.read()
        source = source.replace(
            '  { id: "waterfox.blocker.allowSearchPartnerAds", type: "bool" },\n', ""
        )
        source = re.sub(
            r'Preferences\.addSetting\(\{\n  id: "waterfox-blocker-partner-ads",.*?\n\}\);[ \t]*\n\n',
            "",
            source,
            flags=re.S,
        )
        source = re.sub(
            r'      \{\n        id: "waterfox-blocker-partner-ads",.*?\n      \},\n',
            "",
            source,
            flags=re.S,
        )
        with open(path, "w", encoding="utf-8") as f:
            f.write(source)
        print("Removed search partner ads setting from " + path)
PYEOF_PROFILE_FIXES

    # English: Overwrite Firefox branding images and wordmarks with Sailor versions if branding directory exists
    # Español: Sobrescribir las imágenes y marcas de texto de Firefox con las versiones de Sailor si existe el directorio de branding
    local branding_dir="$temp_dir/chrome/browser/content/branding"
    if [ -d "$branding_dir" ]; then
        echo "Replacing Firefox branding images with Sailor..."
        for icon in icon16.png icon32.png icon48.png icon64.png icon128.png about.png about-logo.png about-logo@2x.png about-logo-private.png about-logo-private@2x.png; do
            if [ -f "$branding_dir/$icon" ]; then
                cp "$ROOT_DIR/sailor.png" "$branding_dir/$icon"
            fi
        done
        if [ -f "$branding_dir/about-logo.svg" ]; then
            cat <<EOF > "$branding_dir/about-logo.svg"
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">
  <image href="icon128.png" x="0" y="0" width="128" height="128"/>
</svg>
EOF
        fi
        if [ -f "$branding_dir/firefox-wordmark.svg" ]; then
            cat <<EOF > "$branding_dir/firefox-wordmark.svg"
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 30" width="120" height="30">
  <text x="0" y="22" font-family="system-ui, sans-serif" font-size="20" font-weight="bold" fill="white">Sailor</text>
</svg>
EOF
        fi
        if [ -f "$branding_dir/about-wordmark.svg" ]; then
            cat <<EOF > "$branding_dir/about-wordmark.svg"
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 30" width="120" height="30">
  <text x="0" y="22" font-family="system-ui, sans-serif" font-size="20" font-weight="bold" fill="white">Sailor</text>
</svg>
EOF
        fi
    fi


    # English: Startpage replaces Qwant/DuckDuckGo. It is added as a built-in
    # engine, gets an icon, and becomes the hardcoded default that Waterfox
    # picks on first run. No suggestions: Startpage has no stable public
    # suggestions endpoint without a partner code.
    # Español: Startpage sustituye a Qwant/DuckDuckGo. Se añade como motor
    # incluido, con icono, y pasa a ser el motor por defecto que Waterfox elige
    # en el primer arranque. Sin sugerencias: Startpage no tiene un endpoint
    # público estable sin código de socio.
    local search_json
    search_json=$(find "$temp_dir" -path "*browser/search/BrowserSearchEngines.json" | head -n1)
    if [ -n "$search_json" ]; then
        echo "Adding Startpage engine to $search_json..."
        python3 - "$search_json" <<'PYEOF_STARTPAGE'
import json, sys
path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    engines = json.load(f)
if not any(e.get("identifier") == "brave" for e in engines):
    engines.append({
        "aliases": ["brave"],
        "classification": "general",
        "identifier": "brave",
        "name": "Brave",
        "urls": {
            "search": {
                "base": "https://search.brave.com/search",
                "searchTermParamName": "q",
            }
        },
    })
if not any(e.get("identifier") == "startpage" for e in engines):
    engines.append({
        "aliases": ["startpage", "sp"],
        "classification": "general",
        "identifier": "startpage",
        "name": "Startpage",
        "urls": {
            "search": {
                "base": "https://www.startpage.com/sp/search",
                "searchTermParamName": "q",
            }
        },
    })
    with open(path, "w", encoding="utf-8") as f:
        json.dump(engines, f, indent=2, ensure_ascii=False)
        f.write("\n")
PYEOF_STARTPAGE

        local search_icons_json
        search_icons_json="$(dirname "$search_json")/BrowserSearchEngineIcons.json"
        if [ -f "$search_icons_json" ] && ! grep -q '"startpage"' "$search_icons_json"; then
            python3 - "$search_icons_json" <<'PYEOF_ICONS'
import json, sys
path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    icons = json.load(f)
if not any(entry[0] == "startpage" for entry in icons):
    icons.append(["startpage", "chrome://browser/content/search/icons/startpage.svg"])
    with open(path, "w", encoding="utf-8") as f:
        json.dump(icons, f, indent=2)
        f.write("\n")
PYEOF_ICONS
        fi
        mkdir -p "$(dirname "$search_json")/icons"
        cat > "$(dirname "$search_json")/icons/startpage.svg" <<'EOF_STARTPAGE_SVG'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16" width="16" height="16">
  <circle cx="8" cy="8" r="7" fill="#0d4a8f"/>
  <path d="M10.6 5.2a2.9 2.9 0 0 0-4.1 0c-1.1 1.1-1.1 2.9 0 4 1.1 1.1 2.9 1.1 4 0" fill="none" stroke="#fff" stroke-width="1.5" stroke-linecap="round"/>
  <path d="M9.9 9.9 12 12" stroke="#fff" stroke-width="1.5" stroke-linecap="round"/>
</svg>
EOF_STARTPAGE_SVG
    fi

    # English: Make Startpage the default engine. Waterfox hardcodes Qwant or
    # DuckDuckGo in this function, so the build fails if the patch stops
    # matching a future release.
    # Español: Hacer Startpage el motor por defecto. Waterfox fija Qwant o
    # DuckDuckGo en esta función, así que el build falla si el parche deja de
    # coincidir en una versión futura.
    local search_service
    search_service=$(find "$temp_dir" -name "SearchService.sys.mjs" | head -n1)
    if [ -n "$search_service" ]; then
        echo "Forcing Brave as the default engine in $search_service..."
        perl -0777 -pi -e 's/export function getWaterfoxDefaultSearchEngineId\(region\) \{.*?\n\}/export function getWaterfoxDefaultSearchEngineId(region) {\n  return "brave";\n}/s' "$search_service"
        if ! grep -q 'return "brave";' "$search_service"; then
            echo "ERROR: could not patch getWaterfoxDefaultSearchEngineId; Waterfox layout changed"
            exit 1
        fi
    fi

    # English: Mozilla's own blues (focus ring, primary buttons, links, hover and active
    # states) become the Sailor blue in every stylesheet of this archive.
    # Español: Los azules propios de Mozilla (anillo de foco, botones primarios, enlaces,
    # hover y activo) pasan al azul de Sailor en todas las hojas de estilo de este archivo.
    find "$temp_dir" -name "*.css" -type f -print0 | xargs -0 -r sed -i -E \
        's/#(0061e0|0060df|0090ed)/#0A5CFF/Ig; s/#(0250bb|0074e8)/#0848CC/Ig; s/#054096/#0638A6/Ig; s/#(0a84ff|45a1ff|00ddff)/#4D8DFF/Ig'

    # English: Paint Waterfox's default (blue) theme palette with the Sailor accent so the
    # toolbar, tab line, focus rings and in-page accents use #0A5CFF everywhere.
    # Español: Pintar la paleta azul por defecto del tema de Waterfox con el acento de
    # Sailor para que barra, línea de pestaña, anillos de foco y acentos usen #0A5CFF.
    theme_colors=$(find "$temp_dir" -name "WaterfoxThemeColors.sys.mjs" | head -n1)
    if [ -n "$theme_colors" ]; then
        python3 - "$theme_colors" <<'PYEOF_THEME'
import sys
path = sys.argv[1]
src = open(path, encoding="utf-8").read()
start = src.index("\n  default: {")
end = src.index("\n  smoke: {")
block = src[start:end]
for old, new in (("#09429f", "#0A5CFF"), ("#083578", "#0848CC"), ("#07295c", "#0638A6"),
                 ("#b1d3f5", "#4D8DFF"), ("#c5def6", "#7AA9FF")):
    block = block.replace(old, new)
if block == src[start:end]:
    sys.exit("ERROR: default palette not found in WaterfoxThemeColors.sys.mjs")
open(path, "w", encoding="utf-8").write(src[:start] + block + src[end:])
print("Sailor accent applied to the default theme palette")
PYEOF_THEME
    fi

    # English: Copy the frame script that feeds the new tab blocker numbers.
    # Español: Copiar el frame script que da a la nueva pestaña los números del
    # bloqueador.
    if [ -f "$ROOT_DIR/sailor-content.js" ]; then
        mkdir -p "$temp_dir/chrome/browser/content/browser"
        cp "$ROOT_DIR/sailor-content.js" "$temp_dir/chrome/browser/content/browser/sailor-content.js"
    fi

    # English: Replace splash-logo.svg with Sailor logo and smooth breathing pulse
    # Español: Reemplazar splash-logo.svg con el logo de Sailor y pulso suave
    find "$temp_dir" -name "splash-logo.svg" 2>/dev/null | while read -r splash_file; do
        echo "Replacing splash-logo.svg with Sailor breathing logo: $splash_file"
        cat <<EOF_SPLASH > "$splash_file"
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 500 500" width="500" height="500">
  <defs>
    <style>
      @keyframes pulse {
        0% { transform: scale(0.95); opacity: 0.92; }
        50% { transform: scale(1.05); opacity: 1; }
        100% { transform: scale(0.95); opacity: 0.92; }
      }
      .seafari-splash-img {
        transform-origin: center;
        animation: pulse 2.5s ease-in-out infinite;
      }
    </style>
  </defs>
  <image class="seafari-splash-img" href="data:image/png;base64,${SEAFARI_PNG_B64}" x="50" y="50" width="400" height="400"/>
</svg>
EOF_SPLASH
    done

    # English: Remove all fox/kit illustrations, mascots, and promotional artwork (make 1x1 transparent)
    # Español: Eliminar todas las ilustraciones y mascotas de zorros/kits y arte promocional (hacer transparentes 1x1)
    find "$temp_dir" -type f \( \
        -iname "*kit*.svg" -o -iname "*kit*.png" -o -iname "*kit*.ico" \
        -o -iname "*fox*.svg" -o -iname "*fox*.png" -o -iname "foxy.svg" \
        -o -iname "*mascot*.svg" -o -iname "*doodle*.svg" \
        -o -iname "*cpm-fox*.svg" \
        -o -iname "sync-illustration*.svg" -o -iname "sync-promo*.svg" \
        -o -iname "avatar-fox*.svg" \
    \) ! -iname "*waterfox*" ! -name "splash-logo.svg" ! -name "share-firefox.svg" ! -name "window-firefox.svg" ! -name "aboutdebugging-firefox*.svg" ! -name "sidebar-firefox.svg" ! -name "firefox.svg" ! -name "firefox-view.svg" 2>/dev/null | while read -r file; do
        echo "Making fox/kit/mascot illustration transparent: $file"
        case "$file" in
            *.svg)
                cat <<'EOF_ILL' > "$file"
<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1" viewBox="0 0 1 1"/>
EOF_ILL
                ;;
            *.png|*.ico)
                echo "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=" | base64 -d > "$file"
                ;;
        esac
    done

    # English: Disable image container in addons-promo component
    # Español: Desactivar el contenedor de imagen en el componente addons-promo
    find "$temp_dir" -name "addons-promo.mjs" 2>/dev/null | while read -r ap_file; do
        perl -0777 -pi -e 's|imageTemplate\(\)\s*\{[^}]*\}|imageTemplate() { return nothing; }|s' "$ap_file"
    done
    find "$temp_dir" -name "addons-promo.css" 2>/dev/null | while read -r apc_file; do
        echo -e "\n.image-container { display: none !important; }\n:host { --addons-promo-image-size: 0px !important; }" >> "$apc_file"
    done

    # English: Replace all fox branding logos with Sailor compass logo
    # Español: Reemplazar todos los logos de marca del zorro con el logo de Sailor
    find "$temp_dir" -type f \( -iname "*share*firefox*.svg" -o -iname "*window*firefox*.svg" -o -iname "*avatar*fox*.svg" -o -iname "*aboutdebugging*firefox*.svg" -o -iname "*aboutdebugging*firefox*logo*.svg" -o -iname "*sidebar*firefox*.svg" -o -iname "*pbm-logo.svg" \) 2>/dev/null | while read -r file; do
        echo "Replacing fox branding with Sailor logo: $file"
        cat <<EOF_LOGO > "$file"
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128">
  <image href="data:image/png;base64,${SEAFARI_PNG_B64}" x="0" y="0" width="128" height="128"/>
</svg>
EOF_LOGO
    done

    # English: Make the fox-ai.svg preference icon transparent
    # Español: Hacer transparente el icono de preferencias fox-ai.svg
    local fox_ai_svg="$temp_dir/chrome/browser/skin/classic/browser/preferences/fox-ai.svg"
    if [ -f "$fox_ai_svg" ]; then
        echo "Making fox-ai.svg transparent..."
        cat <<EOF > "$fox_ai_svg"
<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16"/>
EOF
    fi

    # English: Eliminate the first-run Terms of Use modal while keeping the intro splash animation
    # Español: Eliminar el modal de términos de uso manteniendo la animación de intro
    local onboarding_provider="$temp_dir/modules/asrouter/OnboardingMessageProvider.sys.mjs"
    if [ -f "$onboarding_provider" ]; then
        echo "Disabling TOU modal in OnboardingMessageProvider.sys.mjs..."
        perl -0777 -pi -e 's|id:\s*"NEW_USER_TOU_ONBOARDING",\s*enabled:\s*true|id: "NEW_USER_TOU_ONBOARDING", enabled: false|g' "$onboarding_provider"
        perl -0777 -pi -e 's|id:\s*"TOU_ONBOARDING",|id: "TOU_ONBOARDING", targeting: "false",|g' "$onboarding_provider"
    fi
    local splash_sys="$temp_dir/modules/asrouter/PreonboardingSplash.sys.mjs"
    if [ -f "$splash_sys" ]; then
        echo "Configuring PreonboardingSplash for Sailor breathing logo..."
        python3 -c "
with open('$splash_sys', 'r') as f:
    c = f.read()

idx1 = c.find('  _shouldShow() {')
if idx1 == -1:
    idx1 = c.find('_shouldShow() {')
idx2 = c.find('  async _show(screens)')
if idx2 == -1:
    idx2 = c.find('async _show(screens)')

if idx1 != -1 and idx2 != -1:
    rep = '''_shouldShow() {
    if (Services.prefs.getBoolPref(\"browser.preonboarding.splashShown\", false)) {
      return false;
    }
    return true;
  },

  _willShowAboutWelcome() {
    return true;
  },

  _getSplashScreens() {
    return [
      {
        id: \"TOU_ONBOARDING_LOADING\",
        advance_on_experiment_load: { minDisplayMs: 2500, maxDisplayMs: 4000 },
        force_hide_steps_indicator: true,
        content: {
          screen_style: { overflow: \"auto\", display: \"block\", padding: \"0\", width: \"100vw\", height: \"100vh\" },
          main_content_style: { display: \"none\" },
          logo: {
            imageURL: \"chrome://activity-stream/content/data/content/assets/splash-logo.svg\",
            height: \"500px\",
            width: \"500px\",
            style: { display: \"flex\", justifyContent: \"center\", alignItems: \"center\", flexGrow: \"1\" }
          }
        }
      }
    ];
  },

  '''
    c = c[:idx1] + rep + c[idx2:]
    with open('$splash_sys', 'w') as f:
        f.write(c)
"
    fi

    # English: Prevent CustomizableUI from removing new-tab-button when vertical tabs are toggled
    # Español: Evitar que CustomizableUI elimine new-tab-button al cambiar a pestañas verticales
    find "$temp_dir" -name "CustomizableUI.sys.mjs" 2>/dev/null | while read -r cui_file; do
        echo "Preserving new-tab-button in $cui_file..."
        perl -pi -e 's|this\.removeWidgetFromArea\("new-tab-button"\);|// this.removeWidgetFromArea("new-tab-button"); // Preserved by Sailor|g' "$cui_file"
    done

    # English: Preserve Sailor branding when language packs are installed
    # Español: Preservar la marca Sailor cuando se instalan paquetes de idioma
    local ext_sys="$temp_dir/modules/Extension.sys.mjs"
    if [ -f "$ext_sys" ]; then
        echo "Patching Extension.sys.mjs for multilingual branding preservation..."
        perl -pi -e 's|if \(typeof path === "string"\) \{|if (alias === "branding") continue;\n          if (typeof path === "string") {|g' "$ext_sys"
        perl -0777 -pi -e 's|(L10nRegistry\.getInstance\(\)\.registerSources\(fileSources\);)|try {\n      fileSources.push(new L10nFileSource("seafari-brand-" + langpackId, langpackId, this.startupData.languages, "resource:///localization/en-US/"));\n    } catch(e) {}\n    ${1}|g' "$ext_sys"
    fi

    # English: Remote Settings never talks to Mozilla. Firefox ignores the
    # services.settings.server preference on release builds, and pointing it away
    # also turns off the snapshots of the collections shipped in the package, so
    # instead the remote activity check always says "skip". Collections are then
    # served from the bundled snapshots and the local database only.
    # Español: Remote Settings no habla nunca con Mozilla. Firefox ignora la pref
    # services.settings.server en las builds de release, y desviarla además apaga
    # las copias de las colecciones que van en el paquete, así que en su lugar la
    # comprobación de actividad remota responde siempre "omitir". Las colecciones
    # se sirven solo desde las copias del paquete y la base de datos local.
    # English: Waterfox keeps most collections offline already and lets only a few
    # security ones sync (add-on blocklist, certificate revocation, tracking
    # lists). Sailor empties that list, so nothing syncs or downloads.
    # Español: Waterfox ya mantiene casi todas las colecciones sin red y deja
    # sincronizar solo unas pocas de seguridad (lista de bloqueo de extensiones,
    # revocación de certificados, listas de rastreo). Sailor vacía esa lista, así
    # que nada se sincroniza ni se descarga.
    local rs_policy="$temp_dir/modules/services-settings/WaterfoxSettingsPolicy.sys.mjs"
    if [ -f "$rs_policy" ]; then
        echo "Patching Waterfox settings policy to sync nothing..."
        perl -0777 -pi -e 's|new Set\(\["security-state", "blocklists"\]\)|new Set([])|; s|(const NETWORK_COLLECTIONS = new Set\()\[.*?\]\)|${1}[])|s' "$rs_policy"
        if ! perl -0777 -ne 'exit(!(/NETWORK_BUCKETS = new Set\(\[\]\)/ && /NETWORK_COLLECTIONS = new Set\(\[\]\)/))' "$rs_policy"; then
            echo "ERROR: could not patch the Waterfox settings policy; Waterfox layout changed"
            exit 1
        fi
    fi
    # English: Some features call downloadAsBytes directly, past the policy check.
    # Español: Algunas funciones llaman a downloadAsBytes directamente, saltándose la comprobación de la política.
    local rs_att="$temp_dir/modules/services-settings/Attachments.sys.mjs"
    if [ -f "$rs_att" ]; then
        echo "Patching Remote Settings attachments to stay offline..."
        perl -0777 -pi -e 's|(async downloadAsBytes\(record, options = \{\}\) \{)|${1}\n    if (!lazy.WaterfoxSettingsPolicy.canDownloadAttachments(this.bucketName, this.collectionName)) {\n      throw new Error("Sailor: attachment downloads are off for this collection");\n    }|' "$rs_att"
        if ! grep -q 'Sailor: attachment downloads are off' "$rs_att"; then
            echo "ERROR: could not patch Remote Settings attachments; Waterfox layout changed"
            exit 1
        fi
    fi
    local rs_utils="$temp_dir/modules/services-settings/Utils.sys.mjs"
    if [ -f "$rs_utils" ]; then
        echo "Patching Remote Settings to skip remote activity..."
        perl -0777 -pi -e 's|(get shouldSkipRemoteActivity\(\) \{)|${1}\n    return true;|' "$rs_utils"
        if ! perl -0777 -ne 'exit(!/get shouldSkipRemoteActivity\(\) \{\s*return true;/)' "$rs_utils"; then
            echo "ERROR: could not patch Remote Settings Utils; Waterfox layout changed"
            exit 1
        fi
    fi

    # English: Replicate Sailor brand.ftl across common locales in omni.ja
    # Español: Replicar brand.ftl de Sailor en idiomas comunes en omni.ja
    local us_branding="$temp_dir/localization/en-US/branding"
    if [ -d "$us_branding" ]; then
        echo "Replicating Sailor brand.ftl across common locales in omni.ja..."
        for loc in es-ES es-AR es-CL es-MX fr de it pt-BR pt-PT ca gl eu ru zh-CN ja pl nl; do
            local loc_dir="$temp_dir/localization/$loc/branding"
            mkdir -p "$loc_dir"
            cp -r "$us_branding"/* "$loc_dir/" 2>/dev/null || true
        done
    fi

    # English: Patch violet / purple tokens in design-system tokens-shared.css and tokens-brand.css
    # Español: Parchear tokens violeta / morados en tokens-shared.css y tokens-brand.css
    find "$temp_dir" -name "tokens-shared.css" 2>/dev/null | while read -r tok_file; do
        echo "Patching violet tokens in $tok_file..."
        perl -pi -e 's|--color-accent-primary-hover:\s*[^;]+;|--color-accent-primary-hover: #005dc2;|g' "$tok_file"
        perl -pi -e 's|--button-background-color-primary-hover:\s*[^;]+;|--button-background-color-primary-hover: #005dc2;|g' "$tok_file"
        perl -pi -e 's|--color-violet-60:\s*[^;]+;|--color-violet-60: #0A5CFF;|g' "$tok_file"
        perl -pi -e 's|--color-violet-20:\s*[^;]+;|--color-violet-20: #005dc2;|g' "$tok_file"
        perl -pi -e 's|--color-violet-desaturated-0:\s*[^;]+;|--color-violet-desaturated-0: #f2f2f7;|g' "$tok_file"
        perl -pi -e 's|--color-violet-desaturated-10:\s*[^;]+;|--color-violet-desaturated-10: #e5e5ea;|g' "$tok_file"
        perl -pi -e 's|--color-violet-desaturated-20:\s*[^;]+;|--color-violet-desaturated-20: #d1d1d6;|g' "$tok_file"
        perl -pi -e 's|--color-violet-desaturated-30:\s*[^;]+;|--color-violet-desaturated-30: #c7c7cc;|g' "$tok_file"
        perl -pi -e 's|--color-violet-desaturated-40:\s*[^;]+;|--color-violet-desaturated-40: #8e8e93;|g' "$tok_file"
        perl -pi -e 's|--color-violet-desaturated-50:\s*[^;]+;|--color-violet-desaturated-50: #636366;|g' "$tok_file"
        perl -pi -e 's|--color-violet-desaturated-60:\s*[^;]+;|--color-violet-desaturated-60: #48484a;|g' "$tok_file"
        perl -pi -e 's|--color-violet-desaturated-70:\s*[^;]+;|--color-violet-desaturated-70: #3a3a3c;|g' "$tok_file"
        perl -pi -e 's|--color-violet-desaturated-80:\s*[^;]+;|--color-violet-desaturated-80: #2c2c2e;|g' "$tok_file"
        perl -pi -e 's|--color-violet-desaturated-90:\s*[^;]+;|--color-violet-desaturated-90: #1c1c1e;|g' "$tok_file"
        perl -pi -e 's|rgba\(117, 102, 159,|rgba(100, 100, 100,|g' "$tok_file"
        perl -pi -e 's|rgba\(182, 170, 217,|rgba(200, 200, 200,|g' "$tok_file"
    done

    find "$temp_dir" -name "tokens-brand.css" 2>/dev/null | while read -r tb_file; do
        perl -pi -e 's|--button-background-color-hover:\s*light-dark\(var\(--color-violet-desaturated-20\),\s*var\(--color-violet-desaturated-50\)\);|--button-background-color-hover: light-dark(rgba(0, 0, 0, 0.08), rgba(255, 255, 255, 0.08));|g' "$tb_file"
        perl -pi -e 's|--button-background-color-active:\s*light-dark\(var\(--color-violet-desaturated-30\),\s*var\(--color-violet-desaturated-40\)\);|--button-background-color-active: light-dark(rgba(0, 0, 0, 0.12), rgba(255, 255, 255, 0.14));|g' "$tb_file"
    done

    find "$temp_dir" -name "moz-page-nav.tokens.css" 2>/dev/null | while read -r mpn_file; do
        perl -pi -e 's|--page-nav-button-background-color-hover:\s*[^;]+;|--page-nav-button-background-color-hover: rgba(255, 255, 255, 0.08);|g' "$mpn_file"
        perl -pi -e 's|--page-nav-button-background-color-active:\s*[^;]+;|--page-nav-button-background-color-active: rgba(255, 255, 255, 0.15);|g' "$mpn_file"
    done

    find "$temp_dir" -name "moz-page-nav-button.css" 2>/dev/null | while read -r mpnb_file; do
        echo -e "\nbutton:hover:not([selected]), a[href]:hover { background-color: rgba(255, 255, 255, 0.08) !important; border-color: transparent !important; }" >> "$mpnb_file"
    done

    # English: Replace all Mozilla mascot / fox drawings and illustrations across omni.ja with 1x1 transparent
    # Español: Reemplazar todos los dibujos e ilustraciones del zorro / mascotas de Mozilla en todo omni.ja con 1x1 transparente
    local empty_svg='<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1" viewBox="0 0 1 1"/>'
    for pat in "*kit-addons*.svg" "*fox-smiling*.svg" "*foxy*.svg" "*avatar-fox*.svg" "*puzzle-fox*.svg" "*cpm-fox*.svg" "*fox-tail*.svg" "*fox-ai*.svg" "*widget-privacy-kit*.svg" "*kit-in-circle*.svg" "*kit-circle-animated*.svg" "*kit-tabs-devices*.svg" "*kit-page-history*.svg" "*kit-history-import*.svg" "*kit-pbw*.svg" "*sync-illustration*.svg" "*sync-promo*.svg"; do
        find "$temp_dir" -name "$pat" 2>/dev/null | while read -r svg_f; do
            echo "$empty_svg" > "$svg_f"
        done
    done
    find "$temp_dir" -name "addons-promo.css" 2>/dev/null | while read -r ap_file; do
        echo -e "\n.image-container { display: none !important; } :host { --addons-promo-image-size: 0px !important; }" >> "$ap_file"
    done
    find "$temp_dir" -name "moz-promo.css" 2>/dev/null | while read -r mp_file; do
        echo -e "\n.image-container { display: none !important; } :host { --promo-image-size: 0px !important; }" >> "$mp_file"
    done

    # English: Replace Waterfox's round blocker icon with a plain shield
    # (Lucide style). The icon follows the toolbar text colour.
    # Español: Cambiar el icono redondo del bloqueador de Waterfox por un escudo
    # simple (estilo Lucide). El icono sigue el color del texto de la barra.
    find "$temp_dir" -path "*/blocker/waterfoxShield.svg" 2>/dev/null | while read -r shield_file; do
        cat > "$shield_file" <<'EOF_SHIELD'
<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 24 24">
  <path fill="context-fill" d="M12 2 4 5v7c0 4.9 3.4 8.4 8 10 4.6-1.6 8-5.1 8-10V5l-8-3Z"/>
</svg>
EOF_SHIELD
    done
    find "$temp_dir" -name "waterfoxBlockerPanel.css" 2>/dev/null | while read -r shield_css; do
        cat >> "$shield_css" <<'EOF_SHIELD_CSS'

/* Sailor: the blocker icon is a monochrome shield that follows the text
   colour of the toolbar. */
#waterfox-blocker-toolbar-button {
  -moz-context-properties: fill;
  fill: currentColor;
}
EOF_SHIELD_CSS
    done

    # English: Make all illustrations transparent in any folder named 'illustrations'
    # Español: Hacer transparentes todas las ilustraciones en cualquier carpeta llamada 'illustrations'
    find "$temp_dir" -type d -name "illustrations" | while read -r ill_dir; do
        echo "Found illustrations directory at: $ill_dir. Making all images transparent..."
        find "$ill_dir" -type f | while read -r file; do
            case "$file" in
                *.svg)
                    cat <<EOF > "$file"
<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1" viewBox="0 0 1 1"/>
EOF
                    ;;
                *.png)
                    echo "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=" | base64 -d > "$file"
                    ;;
                *)
                    echo -n "" > "$file"
                    ;;
            esac
        done
    done

    # English: Append Safari layout styles to global.css
    # Español: Adjuntar estilos de diseño de Safari a global.css
    local global_css="$temp_dir/chrome/toolkit/skin/classic/global/global.css"
    if [ -f "$global_css" ]; then
        echo "Appending Safari layout variables and styles to global.css..."
        cat <<'EOF' >> "$global_css"

/* Apple Safari layout variables and overrides */
:root {
    --color-violet-90: #0A5CFF !important;
    --color-violet-80: #005dc2 !important;
    --color-violet-70: #004da6 !important;
    --color-violet-60: #0A5CFF !important;
    --color-violet-desaturated-0: #f2f2f7 !important;
    --color-violet-desaturated-10: #e5e5ea !important;
    --color-violet-desaturated-20: #d1d1d6 !important;
    --color-violet-desaturated-30: #c7c7cc !important;
    --color-violet-desaturated-40: #8e8e93 !important;
    --color-violet-desaturated-50: #636366 !important;
    --color-violet-desaturated-60: #48484a !important;
    --color-violet-desaturated-70: #3a3a3c !important;
    --color-violet-desaturated-80: #2c2c2e !important;
    --color-violet-desaturated-90: #1c1c1e !important;
    --page-nav-button-background-color-hover: rgba(255, 255, 255, 0.08) !important;
    --page-nav-button-background-color-active: rgba(255, 255, 255, 0.15) !important;
    --button-background-color-hover: rgba(255, 255, 255, 0.08) !important;
    --button-background-color-ghost-hover: rgba(255, 255, 255, 0.08) !important;
    --button-background-color-primary: #0A5CFF !important;
    --button-background-color-primary-hover: #005dc2 !important;
    --button-background-color-primary-active: #004da6 !important;
    --in-content-primary-button-background: #0A5CFF !important;
    --in-content-primary-button-background-hover: #005dc2 !important;
    --in-content-primary-button-background-active: #004da6 !important;
    --newtab-primary-action-background: #0A5CFF !important;
    --theme-primary-color: #0A5CFF !important;
    --theme-primary-hover-color: #005dc2 !important;
    --theme-primary-active-color: #004da6 !important;
    --button-border-radius: 999px !important;
}

/* English: The selected section button keeps its blue text and tint; only the
   blue bar on its left edge is removed.
   Español: El botón de la sección seleccionada conserva el texto y el tinte
   azules; solo se quita la barra azul de su borde izquierdo. */
moz-page-nav-button {
  --page-nav-button-indicator-width: 0px !important;
}

:host(moz-page-nav-button) button::before {
  display: none !important;
}

moz-page-nav-button button:hover:not([selected]),
moz-page-nav-button a:hover {
    background-color: rgba(255, 255, 255, 0.08) !important;
    border-color: transparent !important;
}

addons-promo img,
addons-promo .image-container,
.addons-promo-image,
addons-promo [part="image"] {
    display: none !important;
}


button.main-button,
button[type="submit"],
.button-primary,
button.button-primary,
button.primary,
button.dialog-button[default="true"],
.dialog-button-box button[default="true"],
#updateSettingsContainer button:not(moz-button),
#aboutwelcome-onboarding button:not(moz-button) {
    background-color: #0A5CFF !important;
    background-image: none !important;
    border: none !important;
    color: white !important;
    box-shadow: none !important;
    text-shadow: none !important;
    cursor: pointer !important;
}

button.main-button:hover,
button[type="submit"]:hover,
.button-primary:hover,
button.button-primary:hover,
button.primary:hover,
button.dialog-button[default="true"]:hover,
.dialog-button-box button[default="true"]:hover,
#updateSettingsContainer button:hover:not(moz-button),
#aboutwelcome-onboarding button:hover:not(moz-button) {
    background-color: #005dc2 !important;
    background-image: none !important;
    box-shadow: none !important;
}

button.main-button:active,
button[type="submit"]:active,
.button-primary:active,
button.button-primary:active,
button.primary:active,
button.dialog-button[default="true"]:active,
.dialog-button-box button[default="true"]:active,
#updateSettingsContainer button:active:not(moz-button),
#aboutwelcome-onboarding button:active:not(moz-button) {
    background-color: #004da6 !important;
    background-image: none !important;
    box-shadow: none !important;
}

#category-more-from-mozilla,
.category[name="more-from-mozilla"] {
    display: none !important;
}
EOF
    fi

    # English: Append Safari layout styles to aboutNetError.css
    # Español: Adjuntar estilos de diseño de Safari a aboutNetError.css
    local net_error_css="$temp_dir/chrome/toolkit/skin/classic/global/aboutNetError.css"
    if [ -f "$net_error_css" ]; then
        echo "Appending Safari connection styles to aboutNetError.css..."
        cat <<'EOF' >> "$net_error_css"

/* Safari style for about:neterror */
body {
    background-color: #1a1a1a !important;
    color: #e0e0e0 !important;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif !important;
    display: flex !important;
    flex-direction: column !important;
    justify-content: center !important;
    align-items: center !important;
    height: 100vh !important;
    margin: 0 !important;
    padding: 20px !important;
    box-sizing: border-box !important;
    text-align: center !important;
}

#errorPageContainer {
    max-width: 600px !important;
    margin: 0 auto !important;
    display: flex !important;
    flex-direction: column !important;
    align-items: center !important;
    justify-content: center !important;
}

.illustration,
.error-illustration,
#errorPageContainer::before,
.title-icon {
    display: none !important;
}

h1,
.title {
    font-size: 22px !important;
    font-weight: 600 !important;
    color: #ffffff !important;
    margin-bottom: 12px !important;
    text-align: center !important;
}

@media (prefers-color-scheme: light) {
    body {
        background-color: #f5f5f7 !important;
        color: #1d1d1f !important;
    }
    h1, .title {
        color: #1d1d1f !important;
    }
    .description, p, #errorDescriptionContainer {
        color: #86868b !important;
    }
}

.description,
p,
#errorDescriptionContainer,
#errorShortDescText {
    font-size: 14px !important;
    line-height: 1.5 !important;
    color: #a1a1a6 !important;
    text-align: center !important;
    margin-bottom: 24px !important;
    max-width: 480px !important;
}

#netErrorButtonContainer {
    margin-top: 10px !important;
}

button,
.button,
#tryAgainButton {
    background-color: rgba(255, 255, 255, 0.1) !important;
    border: 1px solid rgba(255, 255, 255, 0.2) !important;
    color: white !important;
    border-radius: 6px !important;
    padding: 6px 16px !important;
    font-size: 13px !important;
    font-weight: 500 !important;
    cursor: pointer !important;
}

@media (prefers-color-scheme: light) {
    button, .button, #tryAgainButton {
        background-color: rgba(0, 0, 0, 0.05) !important;
        border: 1px solid rgba(0, 0, 0, 0.1) !important;
        color: #1d1d1f !important;
    }
}
EOF
    fi

    # Patch about-firefox.mjs to add Discord, Matrix and GitHub links in about:preferences#about
    local about_firefox_mjs="$temp_dir/chrome/browser/content/browser/preferences/config/about-firefox.mjs"
    if [ -f "$about_firefox_mjs" ]; then
        echo "Patching about-firefox.mjs..."
        # 1. Register the settings
        perl -0777 -pi -e 's|Preferences\.addSetting\(\{\s*id:\s*"supportShareIdeas",\s*\}\);|Preferences.addSetting({\n  id: "supportShareIdeas",\n});\nPreferences.addSetting({\n  id: "supportDiscord",\n});\nPreferences.addSetting({\n  id: "supportTelegram",\n});\nPreferences.addSetting({\n  id: "supportGithub",\n});|g' "$about_firefox_mjs"
        # 2. Add items to supportLinksGroup
        perl -0777 -pi -e 's|(\{\s*id:\s*"supportShareIdeas",\s*l10nId:\s*"support-share-ideas",\s*control:\s*"moz-box-link",\s*controlAttrs:\s*\{\s*href:\s*"https://connect\.mozilla\.org/",\s*\}\s*,?\s*\})|${1},\n          {\n            id: "supportDiscord",\n            control: "moz-box-link",\n            controlAttrs: {\n              href: "https://link.inled.es/discord",\n              label: "Join our Discord",\n            },\n          },\n          {\n            id: "supportTelegram",\n            control: "moz-box-link",\n            controlAttrs: {\n              href: "https://link.inled.es/telegram",\n              label: "Join our Telegram",\n            },\n          },\n          {\n            id: "supportGithub",\n            control: "moz-box-link",\n            controlAttrs: {\n              href: "https://github.com/InledGroup/seafari",\n              label: "GitHub Repository",\n            },\n          }|g' "$about_firefox_mjs"
    fi

    # Find and redirect native newtab pages to our extension's newtab (CSP-safe by modifying external JS)
    find "$temp_dir" -type f \( -name "newtab.xhtml" -o -name "newtab.html" -o -name "activity-stream.html" \) 2>/dev/null | while read -r ntp_file; do
        echo "Found native newtab file: $ntp_file"
        local ntp_dir
        ntp_dir=$(dirname "$ntp_file")
        
        local js_files_found=0
        # Prepend the redirect script to all JS files in the same directory (so it gets loaded by the page)
        find "$ntp_dir" -type f -name "*.js" 2>/dev/null | while read -r js_file; do
            echo "Prepending redirect script to JS file: $js_file"
            local tmp_js
            tmp_js=$(mktemp)
            echo "try {
              var prefURL = '';
              if (typeof Services !== 'undefined' && Services.prefs) {
                prefURL = Services.prefs.getStringPref('browser.newtabpage.url');
              } else {
                var prefService = Components.classes['@mozilla.org/preferences-service;1'].getService(Components.interfaces.nsIPrefBranch);
                prefURL = prefService.getCharPref('browser.newtabpage.url');
              }
              if (prefURL && prefURL.startsWith('moz-extension://')) {
                window.location.replace(prefURL);
              }
            } catch(e) {}" > "$tmp_js"
            cat "$js_file" >> "$tmp_js"
            mv "$tmp_js" "$js_file"
            js_files_found=1
        done
        
        # Fallback inline injection if no JS files were found in the same folder
        if [ "$js_files_found" -eq 0 ]; then
            echo "No JS files found in $ntp_dir, injecting inline fallback script..."
            local redirect_script="<script type=\"text/javascript\">try { var prefURL = \"\"; if (typeof Services !== \"undefined\" && Services.prefs) { prefURL = Services.prefs.getStringPref(\"browser.newtabpage.url\"); } else { var prefService = Components.classes[\"@mozilla.org/preferences-service;1\"].getService(Components.interfaces.nsIPrefBranch); prefURL = prefService.getCharPref(\"browser.newtabpage.url\"); } if (prefURL && prefURL.startsWith(\"moz-extension://\")) { window.location.replace(prefURL); } } catch(e) {}</script>"
            if grep -q "<head>" "$ntp_file"; then
                sed -i "s|<head>|<head>${redirect_script}|g" "$ntp_file"
            elif grep -q "<html>" "$ntp_file"; then
                sed -i "s|<html>|<html>${redirect_script}|g" "$ntp_file"
            elif grep -q "<html " "$ntp_file"; then
                sed -i "s|<html [^>]*>|&\n${redirect_script}|g" "$ntp_file"
            else
                local tmp_ntp
                tmp_ntp=$(mktemp)
                echo -e "${redirect_script}" > "$tmp_ntp"
                cat "$ntp_file" >> "$tmp_ntp"
                mv "$tmp_ntp" "$ntp_file"
            fi
        fi
    done

    find "$temp_dir" -type f \( -name "*.properties" -o -name "*.dtd" -o -name "*.ftl" -o -name "*.json" -o -name "*.js" -o -name "*.sys.mjs" -o -name "*.xhtml" -o -name "*.xml" -o -name "*.html" -o -name "*.css" \) -exec perl -pi -e 's|(?<!/)\bFirefox\b|Sailor|g' {} + 2>/dev/null || true

    # English: Re-compress the files back into the original omni.ja location
    # Español: Volver a comprimir los archivos en la ubicación del omni.ja original
    rm -f "$ja_file"
    (cd "$temp_dir" && zip -q -r "$ROOT_DIR/$ja_file" .)

    rm -rf "$temp_dir"
}

patch_ja "$FIREFOX_DIR/omni.ja"
patch_ja "$FIREFOX_DIR/browser/omni.ja"

echo "Patching application.ini..."
# English: Patch application.ini to configure the name, vendor, remoting name and ID for GNOME/Wayland desktop integration
# Español: Parchear application.ini para configurar el nombre, proveedor, nombre de remoting e ID para la integración de escritorio con GNOME/Wayland
patch_application_ini() {
    local ini_path=$1
    if [ -f "$ini_path" ]; then
        echo "Patching $ini_path..."
        sed -i 's/^Vendor=.*/Vendor=Inled Group/' "$ini_path"
        sed -i 's/^Name=.*/Name=Sailor/' "$ini_path"
        sed -i 's/^RemotingName=.*/RemotingName=sailor/' "$ini_path"
        sed -i 's/^ID=.*/ID=seafari@inledgroup/' "$ini_path"
        if ! grep -q "CodeName=" "$ini_path"; then
            sed -i '/^\[App\]/a CodeName=Sailor' "$ini_path"
        fi
    fi
}
patch_application_ini "$FIREFOX_DIR/application.ini"
patch_application_ini "$FIREFOX_DIR/browser/application.ini"

# English: The product name and the profile root are compiled into the binary;
# application.ini is not used for them. Rewrite the two NUL-terminated strings
# in place (same length or shorter, padded with NULs) and verify the result.
# This is what makes --version say Sailor and the profile live in ~/.seafari.
# Español: El nombre de producto y la raíz de perfiles están compilados en el
# binario; application.ini no se usa para eso. Se reescriben las dos cadenas
# terminadas en NUL en el mismo sitio (igual longitud o menor, rellenando con
# NUL) y se verifica el resultado. Esto hace que --version diga Sailor y que
# el perfil viva en ~/.seafari.
patch_binary_strings() {
    python3 - "$@" <<'PYEOF_BIN'
import sys

path = sys.argv[1]
pairs = []
for spec in sys.argv[2:]:
    old, new = spec.split("=", 1)
    pairs.append((old, new))

data = bytearray(open(path, "rb").read())
changed = 0
for old, new in pairs:
    o = old.encode("latin-1")
    n = new.encode("latin-1")
    if len(n) > len(o):
        sys.exit("ERROR: replacement longer than original string: %s" % old)
    found = 0
    i = data.find(o)
    while i != -1:
        end = i + len(o)
        if (i == 0 or data[i - 1] == 0) and (end >= len(data) or data[end] == 0):
            data[i:end] = n + b"\x00" * (len(o) - len(n))
            found += 1
        i = data.find(o, i + len(o))
    if found == 0:
        sys.exit("ERROR: string not found as a standalone value: %s" % old)
    changed += found
    print("  %s -> %s (%d)" % (old, new, found))

with open(path, "wb") as f:
    f.write(data)
print("  patched %d string(s) in %s" % (changed, path))
PYEOF_BIN
}

if [ "$TARGET_OS" != "windows" ]; then
    echo "Renaming and patching the browser binaries..."
    if [ -f "$FIREFOX_DIR/waterfox-bin" ]; then
        mv "$FIREFOX_DIR/waterfox-bin" "$FIREFOX_DIR/sailor-bin"
    fi
    if [ -f "$FIREFOX_DIR/waterfox" ]; then
        mv "$FIREFOX_DIR/waterfox" "$FIREFOX_DIR/sailor"
    fi
    if [ -f "$FIREFOX_DIR/sailor-bin" ]; then
        # English: Keep "Waterfox=Seafari": on Linux the lower-cased product name is the profile
        # root (~/.seafari). Changing it to Sailor makes ~/.sailor and hides existing profiles.
        # Español: Mantener "Waterfox=Seafari": en Linux el nombre en minúsculas es la raíz del
        # perfil (~/.seafari). Cambiarlo a Sailor crea ~/.sailor y oculta los perfiles existentes.
        patch_binary_strings "$FIREFOX_DIR/sailor-bin" "Waterfox=Seafari" "BrowserWorks=Inled Group" "waterfox=seafari"
        rm -f "$FIREFOX_DIR/sailor-bin.sig" "$FIREFOX_DIR/waterfox-bin.sig"
        rm -f "$FIREFOX_DIR/waterfox.sig" "$FIREFOX_DIR/sailor.sig"
        echo "  $( "$FIREFOX_DIR/sailor-bin" --version 2>/dev/null | head -n1 )"
    else
        echo "ERROR: waterfox-bin not found in the Linux tree"
        exit 1
    fi
fi

# English: Drop the Tor daemon next to the browser. Only the binary, its shared
# libraries and the GeoIP databases are needed; pluggable transports are left
# out to keep the installer small.
# Español: Copiar el demonio Tor junto al navegador. Solo hacen falta el binario,
# sus bibliotecas y las bases GeoIP; los transportes conectables se omiten para
# no engordar el instalador.
if [ -n "$TOR_BUNDLE" ] && [ -s "$TOR_BUNDLE" ]; then
    TOR_TMP=$(mktemp -d)
    if tar -xzf "$TOR_BUNDLE" -C "$TOR_TMP" tor data/geoip data/geoip6 2>/dev/null; then
        mkdir -p "$FIREFOX_DIR/tor"
        find "$TOR_TMP/tor" -maxdepth 1 -type f -exec cp -f {} "$FIREFOX_DIR/tor/" \;
        cp -f "$TOR_TMP/data/geoip" "$TOR_TMP/data/geoip6" "$FIREFOX_DIR/tor/" 2>/dev/null || true
        chmod +x "$FIREFOX_DIR/tor/tor" "$FIREFOX_DIR/tor/tor.exe" 2>/dev/null || true
        if [ "$TARGET_OS" != "windows" ]; then
            cat > "$FIREFOX_DIR/tor/start-tor.sh" <<'TORSH'
#!/bin/sh
# English: Tor needs its bundled OpenSSL/Libevent libraries from this folder.
# Español: Tor necesita las bibliotecas OpenSSL/Libevent incluidas en esta carpeta.
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
LD_LIBRARY_PATH="$DIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" exec "$DIR/tor" "$@"
TORSH
            chmod +x "$FIREFOX_DIR/tor/start-tor.sh"
        fi
        cat > "$FIREFOX_DIR/tor/README.txt" <<'TORTXT'
Tor Expert Bundle, (c) The Tor Project, Inc.
Licensed under the BSD 3-Clause license: https://www.torproject.org/
Bundled unmodified to let Sailor route traffic through the Tor network.
TORTXT
        echo "Tor bundled: $(du -sh "$FIREFOX_DIR/tor" | cut -f1)"
    else
        echo "WARNING: could not extract Tor; the Tor button will be hidden"
    fi
    rm -rf "$TOR_TMP"
fi

# English: Windows packaging — portable tree prepared the same way as on Linux,
# then wrapped in an NSIS installer (per-user, no admin rights needed).
# Español: Empaquetado de Windows — el árbol se prepara igual que en Linux y se
# envuelve en un instalador NSIS (por usuario, sin permisos de administrador).
if [ "$TARGET_OS" == "windows" ]; then
    echo "Preparing Windows tree..."

    if [ ! -f "$FIREFOX_DIR/waterfox.exe" ]; then
        echo "ERROR: waterfox.exe not found in the Windows tree"
        exit 1
    fi
    # English: Rename the executable so the process/shortcut reads as Sailor.
    # The embedded icon can only be changed by signing tools, so shortcuts use sailor.ico.
    mv "$FIREFOX_DIR/waterfox.exe" "$FIREFOX_DIR/sailor.exe"
    rm -f "$FIREFOX_DIR/sailor.exe.sig" "$FIREFOX_DIR/waterfox.exe.sig"

    # English: Waterfox keeps its product name and profile root as UTF-16 strings
    # inside the exe and xul.dll. Rewrite them so %APPDATA%\Seafari is used and
    # no Waterfox name is left in the binaries.
    # Español: Waterfox guarda el nombre de producto y la raíz de perfiles como
    # cadenas UTF-16 en el exe y en xul.dll. Se reescriben para usar
    # %APPDATA%\Seafari y no dejar el nombre Waterfox en los binarios.
    for wf_bin in "$FIREFOX_DIR/sailor.exe" "$FIREFOX_DIR/xul.dll"; do
        if [ -f "$wf_bin" ]; then
            python3 - "$wf_bin" <<'PYEOF_WINSTR'
import sys
path = sys.argv[1]
data = bytearray(open(path, "rb").read())
changed = 0
# English: Every wide string is replaced, not only NUL-terminated ones:
# registry paths, ProgIDs and toast IDs carry the name inside longer text.
# Español: Se sustituyen todas las cadenas anchas, no solo las terminadas en
# NUL: rutas de registro, ProgIDs e IDs de notificación llevan el nombre dentro
# de textos más largos.
for old, new in (
    ("Waterfox", "Sailor"),
    ("BrowserWorks", "Inled Group"),
    ("waterfox.exe", "sailor.exe"),
):
    o = old.encode("utf-16-le")
    n = new.encode("utf-16-le")
    if len(n) > len(o):
        continue
    i = data.find(o)
    while i != -1:
        end = i + len(o)
        data[i:end] = n + b"\x00" * (len(o) - len(n))
        changed += 1
        i = data.find(o, i + len(o))
print("  %d UTF-16 string(s) patched in %s" % (changed, path))
with open(path, "wb") as f:
    f.write(data)
PYEOF_WINSTR
        fi
    done

    # English: The same names also live as plain (narrow) C strings in the exe:
    # the product name and the profile root. Without this the data folder is
    # %APPDATA%\Waterfox\Profiles instead of %APPDATA%\Seafari\Profiles. Only
    # standalone NUL-delimited strings are rewritten, as on Linux.
    # Español: Los mismos nombres están también como cadenas C normales (estrechas)
    # en el exe: el nombre de producto y la raíz de perfiles. Sin esto la carpeta de
    # datos es %APPDATA%\Waterfox\Profiles en vez de %APPDATA%\Seafari\Profiles.
    # Solo se reescriben cadenas completas delimitadas por NUL, como en Linux.
    patch_binary_strings "$FIREFOX_DIR/sailor.exe" "Waterfox=Seafari" || echo "WARNING: Waterfox name not patched in sailor.exe"
    patch_binary_strings "$FIREFOX_DIR/sailor.exe" "BrowserWorks=Inled Group" || echo "WARNING: vendor not patched in sailor.exe"

    # English: Remove every Waterfox leftover: Start-menu tile manifests,
    # private-browsing helper, its own updater and uninstaller. Sailor ships its
    # own installer and updater.
    # Español: Quitar todos los restos de Waterfox: manifiestos del mosaico del
    # menú Inicio, el ayudante de navegación privada, su actualizador y su
    # desinstalador. Sailor trae su propio instalador y actualizador.
    rm -f "$FIREFOX_DIR/waterfox.VisualElementsManifest.xml"
    rm -f "$FIREFOX_DIR/private_browsing.VisualElementsManifest.xml"
    rm -rf "$FIREFOX_DIR/browser/VisualElements"
    rm -rf "$FIREFOX_DIR/uninstall"
    rm -f "$FIREFOX_DIR/updater.exe" "$FIREFOX_DIR/updater.ini" "$FIREFOX_DIR/update-settings.ini"
    rm -f "$FIREFOX_DIR/private_browsing.exe" "$FIREFOX_DIR/private_browsing.exe.sig"
    rm -f "$FIREFOX_DIR/xul.dll.sig"

    # English: The renamed binary still carries Firefox's VERSIONINFO (used by
    # the taskbar and the pin dialog) until rcedit runs at install time. If that
    # download fails, Windows keeps offering "Firefox"; rewrite the same-length
    # UTF-16 strings now so the shipped binary already identifies as Sailor.
    # Español: El binario renombrado aún lleva el VERSIONINFO de Firefox (lo usan
    # la taskbar y el diálogo de anclaje) hasta que rcedit se ejecuta al instalar.
    # Si esa descarga falla, Windows sigue ofreciendo "Firefox"; se reescriben ya
    # esas cadenas UTF-16 (misma longitud) para que el binario sea Sailor.
    perl -0777 -pi -e 's/F\x00i\x00r\x00e\x00f\x00o\x00x\x00/S\x00e\x00a\x00f\x00a\x00r\x00i\x00/g' "$FIREFOX_DIR/sailor.exe"
    perl -0777 -pi -e 's/f\x00i\x00r\x00e\x00f\x00o\x00x\x00\.\x00e\x00x\x00e\x00/s\x00e\x00a\x00f\x00a\x00r\x00i\x00\.\x00e\x00x\x00e\x00/g' "$FIREFOX_DIR/sailor.exe"

    # English: Remove the two Firefox leftovers that keep nagging after install:
    # the Start-menu tile manifest (keyed to firefox.exe, already renamed) and the
    # default-browser agent, which prompts to pin/restore "Firefox" and points at
    # Mozilla's identity. Sailor doesn't need either.
    # Español: Quitar los dos restos de Firefox que siguen dando la lata tras
    # instalar: el manifiesto del mosaico del menú Inicio (ligado a firefox.exe,
    # ya renombrado) y el agente de navegador predeterminado, que pide anclar o
    # restaurar "Firefox" y apunta a la identidad de Mozilla. Sailor no usa ninguno.
    rm -f "$FIREFOX_DIR/firefox.VisualElementsManifest.xml"
    rm -f "$FIREFOX_DIR/default-browser-agent.exe"

    # English: Keep the stock "set as default browser" prompt off: on Windows it
    # opens a small extra window with unthemed Firefox chrome on launch. Sailor
    # is still registered as a browser, the user can pick it in Windows Settings.
    # Español: Mantener apagado el aviso de "navegador predeterminado": en Windows
    # abre una ventana pequeña con el chrome de Firefox sin tema al arrancar.
    # Sailor sigue registrado como navegador, se elige desde Ajustes de Windows.
    sed -i 's/"browser.shell.checkDefaultBrowser": true/"browser.shell.checkDefaultBrowser": false/' "$DIST_DIR/policies.json"

    # English: Same preference defaults the Linux wrapper writes. Firefox only
    # reads user.js at startup, so it must contain everything: a partial file
    # (or none) is what made later launches fall back to the stock Firefox UI.
    # Español: Los mismos defaults que escribe el wrapper de Linux. Firefox solo
    # lee user.js al arrancar, así que debe estar completo: un archivo parcial
    # (o ausente) es lo que hacía que arranques posteriores perdieran estilos.
    cat <<'WINPREFS' > "$FIREFOX_DIR/sailor-prefs.js"
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
user_pref("keyword.enabled", true);
user_pref("browser.search.suggest.enabled", true);
user_pref("browser.urlbar.suggest.searches", true);
user_pref("browser.urlbar.showSearchSuggestionsFirst", true);
user_pref("browser.search.defaultEngine.US", "Brave");
user_pref("browser.search.order.1", "Brave");
user_pref("browser.fixup.alternate.enabled", false);
user_pref("browser.urlbar.dnsResolveSingleWordsAfterSearch", 0);
user_pref("browser.startup.page", 1);
user_pref("browser.startup.homepage", "about:newtab");
user_pref("browser.startup.homepage_override.mstone", "ignore");
user_pref("browser.tabs.inTitlebar", 1);
// English: No first-run onboarding or default-browser prompt on Windows: both
// open small windows with stock Firefox chrome before the theme is applied.
// Español: Sin onboarding de primer arranque ni aviso de navegador predeterminado:
// ambos abren ventanas pequeñas con el chrome de Firefox sin el tema.
user_pref("browser.aboutwelcome.enabled", false);
user_pref("browser.aboutwelcome.experimentsGate.enabled", false);
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.startup.windowsLaunchOnLogin", false);
// English: Firefox's startup promos silently pin/default the browser via shell
// actions that resolve the Firefox identity: on this renamed build they end up
// pinning an unpatched Firefox. Sailor pins itself from the installer instead.
// Español: Los avisos de arranque de Firefox anclan/predeterminan el navegador
// con acciones que resuelven la identidad de Firefox: en esta build renombrada
// acaban anclando un Firefox sin parchear. Sailor se ancla desde el instalador.
user_pref("browser.bypassAutoTriggerActions", true);
WINPREFS

    # English: Firefox copies defaults/profile into every new profile, so a
    # profile created without the launcher is still themed.
    # Español: Firefox copia defaults/profile en cada perfil nuevo, así que un
    # perfil creado sin el lanzador también queda con el tema.
    mkdir -p "$FIREFOX_DIR/defaults/profile/chrome"
    cp -r "$THEME_DIR/." "$FIREFOX_DIR/defaults/profile/chrome/"
    echo "$VERSION" > "$FIREFOX_DIR/defaults/profile/chrome/.seafari-theme-version"
    cp "$FIREFOX_DIR/sailor-prefs.js" "$FIREFOX_DIR/defaults/profile/user.js"

    # English: Windows titlebar: macOS traffic lights on the left, in reserved
    # space so they never sit on top of the back/forward buttons.
    # Español: Barra de título en Windows: semáforos de macOS a la izquierda, con
    # espacio reservado para que no se monten sobre los botones de navegación.
    cat <<'WINCSS' >> "$THEME_DIR/userChrome.css"

/* Windows: macOS-style window controls, on the left */
@media (-moz-platform: windows) {
  :root[tabsintitlebar] #nav-bar,
  :root[customtitlebar] #nav-bar {
    padding-left: 92px !important;
    padding-right: 8px !important;
  }

  #nav-bar > .titlebar-buttonbox-container {
    position: absolute !important;
    inset-inline-start: 12px !important;
    inset-inline-end: auto !important;
    top: 0 !important;
    bottom: 0 !important;
    display: flex !important;
    align-items: center !important;
    padding: 0 !important;
    margin: 0 !important;
  }

  #nav-bar .titlebar-buttonbox {
    display: flex !important;
    align-items: center !important;
    gap: 8px !important;
  }

  #nav-bar .titlebar-button {
    -moz-appearance: none !important;
    width: 13px !important;
    min-width: 13px !important;
    height: 13px !important;
    min-height: 13px !important;
    margin: 0 !important;
    padding: 0 !important;
    border: none !important;
    border-radius: 50% !important;
    background-color: #8e8e93 !important;
  }

  #nav-bar .titlebar-button .toolbarbutton-icon {
    display: none !important;
  }

  /* macOS order: close, minimize, maximize */
  #nav-bar .titlebar-button.titlebar-close { background-color: #ff5f57 !important; order: 1 !important; }
  #nav-bar .titlebar-button.titlebar-min   { background-color: #febc2e !important; order: 2 !important; }
  #nav-bar .titlebar-button.titlebar-max,
  #nav-bar .titlebar-button.titlebar-restore { background-color: #28c840 !important; order: 3 !important; }

  #nav-bar .titlebar-button:hover  { filter: brightness(0.92) !important; }
  #nav-bar .titlebar-button:active { filter: brightness(0.8) !important; }

  /* English: Optional setting (new tab → Customize → Window) for desktop
   * themes that draw their own titlebar: hide the traffic lights and give the
   * reserved space back to the toolbar.
   * Español: Ajuste opcional (nueva pestaña → Personalizar → Ventana) para
   * temas de escritorio que dibujan su propia barra de título: oculta los
   * semáforos y devuelve el espacio reservado a la barra de herramientas. */
  :root[seafari-hide-window-controls] #nav-bar,
  :root[seafari-hide-window-controls][customtitlebar] #nav-bar {
    padding-left: 8px !important;
  }

  :root[seafari-hide-window-controls] #nav-bar > .titlebar-buttonbox-container {
    display: none !important;
  }

  :root[inFullscreen] #nav-bar {
    padding-left: 8px !important;
  }
}
WINCSS

    # English: Launcher: creates an isolated profile in %APPDATA%\Seafari,
    # syncs the theme and prefs on every start, then launches Sailor.
    cat <<'WINCMD' > "$FIREFOX_DIR/Sailor.cmd"
@echo off
setlocal
set "ROOT=%~dp0"
rem English: Waterfox manages its own profiles under %APPDATA%\Seafari, and the
rem autoconfig script copies the theme and the prefs into every profile, so this
rem launcher does not force --profile or write user.js.
rem Español: Waterfox gestiona sus perfiles en %APPDATA%\Seafari, y el script de
rem autoconfig copia el tema y las prefs en cada perfil, así que este lanzador no
rem fuerza --profile ni escribe user.js.
if not exist "%APPDATA%\Seafari" mkdir "%APPDATA%\Seafari" >nul 2>&1
rem English: Show the welcome/beta notice only on the very first launch.
rem Español: Mostrar la bienvenida/aviso de beta solo en el primer arranque.
if not exist "%APPDATA%\Seafari\seafari-first-run.done" (
    wscript //nologo "%ROOT%SailorWelcome.vbs"
    echo done> "%APPDATA%\Seafari\seafari-first-run.done"
)
rem No -no-remote: links opened from Windows must hand off to the running instance.
start "" "%ROOT%sailor.exe" --name sailor %*
endlocal
WINCMD

    # English: Silent launcher for shortcuts (no console window flash).
    cat <<'WINVBS' > "$FIREFOX_DIR/Sailor.vbs"
Set fso = CreateObject("Scripting.FileSystemObject")
root = fso.GetParentFolderName(WScript.ScriptFullName)
args = ""
For Each a In WScript.Arguments
  args = args & " " & Chr(34) & a & Chr(34)
Next
CreateObject("WScript.Shell").Run Chr(34) & root & "\Sailor.cmd" & Chr(34) & args, 0, False
WINVBS

    # English: First-run welcome dialog with the beta warning.
    # Español: Diálogo de bienvenida del primer arranque con el aviso de beta.
    cat <<'WINWELCOME' > "$FIREFOX_DIR/SailorWelcome.vbs"
' Sailor first-run welcome (Windows)
Dim message
message = "Welcome to Sailor!" & vbCrLf & vbCrLf & _
  "Sailor is currently in beta: some features may still change or break." & vbCrLf & _
  "Thanks for trying it out. Report issues and follow the project on Discord, Telegram or GitHub." & vbCrLf & vbCrLf & _
  "Enjoy the browser!"
MsgBox message, vbInformation, "Welcome to Sailor (Beta)"
WINWELCOME

    # English: Profile reset helper for clean testing (Start Menu shortcut).
    # Español: Ayuda para borrar el perfil y probar desde cero (acceso en Inicio).
    cat <<'WINRESET' > "$FIREFOX_DIR/SailorReset.vbs"
' Sailor profile reset (Windows)
Dim sh, fso, profile, answer
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
profile = sh.ExpandEnvironmentStrings("%APPDATA%") & "\Seafari"
answer = MsgBox("This closes Sailor and deletes your whole Sailor profile " & _
  "(settings, history, cached theme files):" & vbCrLf & profile & vbCrLf & vbCrLf & _
  "Continue?", vbQuestion + vbYesNo + vbDefaultButton2, "Reset Sailor")
If answer = vbYes Then
  sh.Run "taskkill /IM sailor.exe /F", 0, True
  On Error Resume Next
  If fso.FolderExists(profile) Then fso.DeleteFolder profile, True
  If Err.Number <> 0 Then
    MsgBox "Could not delete the profile. Close Sailor completely and try again.", vbExclamation, "Sailor"
  Else
    MsgBox "Profile deleted. Sailor will start fresh next time.", vbInformation, "Sailor"
  End If
End If
WINRESET

    # English: Shortcut fixer run by the installer. Old builds created shortcuts
    # (and the taskbar pin) with --profile pointing at the old profile folder,
    # which skips Waterfox's profile system. Rewrite only those arguments, in
    # place, so Windows keeps the pin where it is.
    # Español: Reparador de accesos que ejecuta el instalador. Las builds viejas
    # creaban accesos (y el anclaje de la barra) con --profile apuntando a la
    # carpeta de perfil antigua, lo que se salta el sistema de perfiles de
    # Waterfox. Reescribe solo esos argumentos, en su sitio, para que Windows
    # mantenga el anclaje donde está.
    cat <<'WINFIXLNK' > "$FIREFOX_DIR/SailorFixShortcuts.vbs"
' Sailor shortcut fixer (Windows)
' Only the top level of each folder is read (plus the Sailor Start Menu
' folder): the desktop can hold shared folders with thousands of files.
Dim sh, fso, dirs, d, fixedAny
fixedAny = False
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
dirs = Array( _
  sh.ExpandEnvironmentStrings("%APPDATA%") & "\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar", _
  sh.ExpandEnvironmentStrings("%APPDATA%") & "\Microsoft\Windows\Start Menu\Programs", _
  sh.ExpandEnvironmentStrings("%APPDATA%") & "\Microsoft\Windows\Start Menu\Programs\Sailor", _
  sh.SpecialFolders("Desktop"), _
  sh.SpecialFolders("AllUsersDesktop"))
On Error Resume Next
For Each d In dirs
  If fso.FolderExists(d) Then FixFolder fso.GetFolder(d)
Next
If fixedAny Then
  sh.Popup "An old Sailor shortcut opened the old profile. It has been updated." & vbCrLf & vbCrLf & _
    "If your taskbar icon still opens the old profile, unpin it and pin Sailor again from the Start menu.", 15, "Sailor", 64
End If
Sub FixFolder(folder)
  Dim f, lnk, n
  n = 0
  For Each f In folder.Files
    n = n + 1
    If n > 200 Then Exit For
    If LCase(fso.GetExtensionName(f.Name)) = "lnk" And (LCase(Left(f.Name, 7)) = "seafari" Or LCase(Left(f.Name, 6)) = "sailor") Then
      Set lnk = sh.CreateShortcut(f.Path)
      If (LCase(fso.GetFileName(lnk.TargetPath)) = "sailor.exe" Or LCase(fso.GetFileName(lnk.TargetPath)) = "seafari.exe") And InStr(LCase(lnk.Arguments), "--profile") > 0 Then
        lnk.Arguments = "--name sailor"
        lnk.Save
        fixedAny = True
      End If
    End If
  Next
End Sub
WINFIXLNK

    # English: Seafari's taskbar pin survives deleting its shortcut (Windows keeps
    # pins in the registry) and shows a blank icon once seafari.exe is gone. Ask
    # Windows to unpin it first; best effort, it only ever touches Seafari shortcuts.
    # Español: El anclaje de Seafari sobrevive a borrar su acceso (Windows guarda los
    # anclajes en el registro) y sale con el icono en blanco al desaparecer
    # seafari.exe. Se le pide a Windows que lo desancle antes; es un intento, y solo
    # toca accesos de Seafari.
    cat <<'WINUNPIN' > "$FIREFOX_DIR/SailorUnpinOld.vbs"
' Unpin the old Seafari taskbar shortcut (Windows), best effort
Dim sh, fso, app, folder, item, v, name, dirPath
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
Set app = CreateObject("Shell.Application")
On Error Resume Next
dirPath = sh.ExpandEnvironmentStrings("%APPDATA%") & "\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar"
If fso.FolderExists(dirPath) Then
  Set folder = app.Namespace(dirPath)
  For Each item In folder.Items
    If LCase(Left(item.Name, 7)) = "seafari" Then
      item.InvokeVerb "taskbarunpin"
      For Each v In item.Verbs
        name = LCase(Replace(v.Name, "&", ""))
        If InStr(name, "unpin") > 0 Or InStr(name, "desanclar") > 0 Or InStr(name, "quitar de la barra") > 0 Then v.DoIt
      Next
    End If
  Next
End If
WINUNPIN

    # English: Firefox keeps a startup cache that is only rebuilt when the BuildID
    # changes, and the Seafari to Sailor rename did not change it. Delete the caches
    # at install time (they are rebuilt on the next start).
    # Español: Firefox guarda una caché de arranque que solo se reconstruye si cambia
    # el BuildID, y el cambio de Seafari a Sailor no lo cambió. Se borran las cachés
    # al instalar (se reconstruyen en el siguiente arranque).
    cat <<'WINPURGE' > "$FIREFOX_DIR/SailorPurgeCache.vbs"
' Delete Sailor's startup caches (Windows); they are rebuilt on the next start
Dim fso, sh
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
On Error Resume Next
Purge sh.ExpandEnvironmentStrings("%LOCALAPPDATA%") & "\Seafari", 0
Purge sh.ExpandEnvironmentStrings("%APPDATA%") & "\Seafari", 0
Sub Purge(path, depth)
  Dim f, n
  If depth > 3 Then Exit Sub
  If Not fso.FolderExists(path) Then Exit Sub
  For Each f In fso.GetFolder(path).SubFolders
    n = LCase(f.Name)
    If n = "startupcache" Then
      f.Delete True
    ElseIf n <> "cache2" And n <> "storage" And n <> "shader-cache" And n <> "thumbnails" And n <> "extensions" Then
      Purge f.Path, depth + 1
    End If
  Next
End Sub
WINPURGE

    cat <<'WINTXT' > "$FIREFOX_DIR/LEEME.txt"
Sailor para Windows
=====================

Sailor.cmd     Arranca Sailor con su propio perfil en %APPDATA%\Seafari.
Sailor.vbs     Lo mismo, sin abrir una ventana de consola (accesos directos).

Themes/updates: this is a portable tree generated from Mozilla Firefox.
Uninstall: delete this folder and %APPDATA%\Seafari.
WINTXT

    # English: Generate a proper .ico for shortcuts/installer when ImageMagick is available.
    ICON_DEFINES=""
    WIN_ICON_PATH='$INSTDIR\sailor.exe'
    if command -v convert >/dev/null 2>&1; then
        convert "$ROOT_DIR/sailor.png" -define icon:auto-resize=256,128,64,48,32,16 "$WORKSPACE/sailor.ico"
        cp "$WORKSPACE/sailor.ico" "$FIREFOX_DIR/sailor.ico"
        WIN_ICON_PATH='$INSTDIR\sailor.ico'
        ICON_DEFINES="!define MUI_ICON \"$WORKSPACE/sailor.ico\"
!define MUI_UNICON \"$WORKSPACE/sailor.ico\""
    fi

    # English: rcedit rewrites the icon and metadata of the renamed binary at
    # install time, so the taskbar, Alt-Tab and Task Manager show Sailor instead
    # of Firefox. It runs on the target Windows machine, so no Wine is needed.
    # Español: rcedit reescribe el icono y los metadatos del binario renombrado
    # durante la instalación, para que la barra de tareas, Alt-Tab y el
    # Administrador de tareas muestren Sailor y no Firefox. Se ejecuta en el
    # Windows de destino, así que no hace falta Wine.
    WIN_RCEDIT="$WORKSPACE/rcedit-x64.exe"
    RCEDIT_URL="https://github.com/electron/rcedit/releases/download/v2.0.0/rcedit-x64.exe"
    RCEDIT_SHA256="3e7801db1a5edbec91b49a24a094aad776cb4515488ea5a4ca2289c400eade2a"
    if [ ! -f "$WIN_RCEDIT" ]; then
        echo "Fetching rcedit (icon/metadata patcher)..."
        if curl -fsSL -o "$WIN_RCEDIT.tmp" "$RCEDIT_URL"; then
            mv "$WIN_RCEDIT.tmp" "$WIN_RCEDIT"
        else
            rm -f "$WIN_RCEDIT.tmp"
            echo "WARNING: could not download rcedit; the exe keeps the Firefox icon"
        fi
    fi
    if [ -f "$WIN_RCEDIT" ] && ! echo "$RCEDIT_SHA256  $WIN_RCEDIT" | sha256sum -c --status -; then
        echo "WARNING: rcedit checksum mismatch; discarding it"
        rm -f "$WIN_RCEDIT"
    fi

    # English: Optional installer artwork: replaces the stock NSIS photos.
    INSTALLER_ART_DEFINES=""
    if [ -f "$ROOT_DIR/installer/welcome.bmp" ] && [ -f "$ROOT_DIR/installer/header.bmp" ]; then
        INSTALLER_ART_DEFINES="!define MUI_WELCOMEFINISHPAGE_BITMAP \"$ROOT_DIR/installer/welcome.bmp\"
!define MUI_HEADERIMAGE
!define MUI_HEADERIMAGE_BITMAP \"$ROOT_DIR/installer/header.bmp\"
!define MUI_HEADERIMAGE_RIGHT"
    fi

    # English: Install-time exe patch (icon + product metadata).
    RCEDIT_NSIS=""
    if [ -f "$WIN_RCEDIT" ] && [ -f "$FIREFOX_DIR/sailor.ico" ]; then
        RCEDIT_NSIS="  InitPluginsDir
  SetOutPath \"\$PLUGINSDIR\"
  File \"$WIN_RCEDIT\"
  ExecWait '\"\$PLUGINSDIR\\rcedit-x64.exe\" \"\$INSTDIR\\sailor.exe\" --set-icon \"\$INSTDIR\\sailor.ico\" --set-version-string ProductName Sailor --set-version-string FileDescription \"Sailor browser\" --set-version-string CompanyName \"Inled Group\" --set-version-string LegalCopyright \"Inled Group\" --set-version-string OriginalFilename sailor.exe --set-file-version $VERSION --set-product-version $VERSION'
  Delete \"\$PLUGINSDIR\\rcedit-x64.exe\"
  SetOutPath \"\$INSTDIR\""
    fi

    if command -v makensis >/dev/null 2>&1; then
        echo "Building NSIS installer..."
        WIN_INSTALLER="$ROOT_DIR/Sailor-${VERSION}-windows-${WIN_PKG_ARCH}-setup.exe"
        cat <<EOF > "$WORKSPACE/sailor.nsi"
Unicode true
!include "MUI2.nsh"
!include "LogicLib.nsh"
Name "Sailor"
OutFile "$WIN_INSTALLER"
InstallDir "\$LOCALAPPDATA\\Programs\\Seafari"
InstallDirRegKey HKCU "Software\\Seafari" "InstallDir"
RequestExecutionLevel user
SetCompressor /SOLID lzma
SetCompressorDictSize 64
BrandingText "Sailor - Inled Group"
${ICON_DEFINES}
${INSTALLER_ART_DEFINES}

; English: A previous install turns this run into an in-place update: pages say
; "Update", the folder page is skipped and the running browser is closed before
; any file is overwritten.
; Español: Una instalación previa convierte esta ejecución en una actualización
; en el sitio: las páginas dicen "Actualizar", se salta la de carpeta y el
; navegador abierto se cierra antes de sobrescribir ningún archivo.
Var IS_UPDATE
Var INSTALLED_VERSION
Var OLD_SEAFARI

Function .onInit
  ReadRegStr \$INSTALLED_VERSION HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Seafari" "DisplayVersion"
  ReadRegStr \$0 HKCU "Software\\Seafari" "InstallDir"
  ; English: An install made while the browser was still called Seafari has
  ; seafari.exe instead of sailor.exe: it is still an in-place update.
  ; Español: Una instalación hecha cuando el navegador aún se llamaba Seafari
  ; tiene seafari.exe en vez de sailor.exe: sigue siendo una actualización en el sitio.
  StrCpy \$IS_UPDATE "0"
  StrCpy \$OLD_SEAFARI "0"
  \${If} \$0 != ""
    \${If} \${FileExists} "\$0\\seafari.exe"
      StrCpy \$OLD_SEAFARI "1"
    \${EndIf}
    \${If} \${FileExists} "\$0\\sailor.exe"
    \${OrIf} \${FileExists} "\$0\\seafari.exe"
      StrCpy \$IS_UPDATE "1"
      StrCpy \$INSTDIR \$0
    \${EndIf}
  \${EndIf}
FunctionEnd

Function DirectoryPagePre
  ; English: Updates always go to the existing folder, so asking for a path
  ; would only let the user break the install.
  ; Español: Las actualizaciones van siempre a la carpeta existente, así que
  ; pedir una ruta solo dejaría romper la instalación.
  \${If} \$IS_UPDATE == "1"
    Abort
  \${EndIf}
FunctionEnd

Function InstallPageShow
  \${If} \$IS_UPDATE == "1"
    !insertmacro MUI_HEADER_TEXT "Updating Sailor" "Closing the running browser and updating Sailor to ${VERSION}."
  \${Else}
    !insertmacro MUI_HEADER_TEXT "Installing Sailor" "Setup is installing Sailor ${VERSION} on your computer."
  \${EndIf}
FunctionEnd

!define MUI_WELCOMEPAGE_TITLE "Welcome to Sailor"
!define MUI_WELCOMEPAGE_TEXT "Sailor is a macOS-style browser built on Firefox.$\r$\n$\r$\nIt installs for your user only, so no administrator rights are needed.$\r$\n$\r$\nSailor will be installed in:$\r$\n%LOCALAPPDATA%\\Programs\\Seafari"
!define MUI_PAGE_CUSTOMFUNCTION_SHOW WelcomePageShow
!insertmacro MUI_PAGE_WELCOME
!define MUI_DIRECTORYPAGE_TEXT_TOP "Setup will install Sailor in the following folder. Click Next to continue."
!define MUI_PAGE_CUSTOMFUNCTION_PRE DirectoryPagePre
!insertmacro MUI_PAGE_DIRECTORY
!define MUI_PAGE_CUSTOMFUNCTION_SHOW InstallPageShow
!insertmacro MUI_PAGE_INSTFILES
; English: Exec cannot start a .vbs directly, so the finish page calls a
; function that launches it through wscript.exe.
; Español: Exec no puede iniciar un .vbs directamente, así que la página final
; llama a una función que lo lanza con wscript.exe.
!define MUI_FINISHPAGE_RUN
!define MUI_FINISHPAGE_RUN_TEXT "Launch Sailor"
!define MUI_FINISHPAGE_RUN_FUNCTION "LaunchSailor"
; English: Windows 10+ blocks programmatic default-browser changes (UserChoice
; hash). Correct flow: register the app, then open Settings so the user picks it.
; Español: Windows 10+ bloquea cambiar el navegador predeterminado por código
; (hash de UserChoice). Lo correcto: registrar la app y abrir Ajustes para que
; la persona la elija.
!define MUI_FINISHPAGE_SHOWREADME "ms-settings:defaultapps"
!define MUI_FINISHPAGE_SHOWREADME_TEXT "Set Sailor as my default browser"
!define MUI_FINISHPAGE_SHOWREADME_NOTCHECKED
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_LANGUAGE "English"

; English: The welcome page is created by nsDialogs, so its title and text are
; replaced at runtime for an update. Declared after the pages on purpose: that
; is where MUI2 declares $mui.WelcomePage.*.
; Español: La página de bienvenida se crea con nsDialogs, así que su título y su
; texto se cambian en ejecución cuando es una actualización. Se declara después
; de las páginas a propósito: ahí es donde MUI2 declara $mui.WelcomePage.*.
Function WelcomePageShow
  \${If} \$IS_UPDATE == "1"
    SendMessage \$mui.WelcomePage.Title \${WM_SETTEXT} 0 "STR:Update Sailor"
    StrCpy \$0 "Sailor"
    \${If} \$INSTALLED_VERSION != ""
      StrCpy \$0 "Sailor \$INSTALLED_VERSION"
    \${EndIf}
    StrCpy \$1 " is already installed, so Setup will update it to ${VERSION} in place.$\r$\n$\r$\nAny running Sailor window is closed when you click Next, and your profile, settings and tabs are kept.$\r$\n$\r$\nNo administrator rights are needed."
    StrCpy \$0 "\$0\$1"
    SendMessage \$mui.WelcomePage.Text \${WM_SETTEXT} 0 "STR:\$0"
  \${EndIf}
FunctionEnd

Function LaunchSailor
  Exec '"\$SYSDIR\\wscript.exe" "\$INSTDIR\\Sailor.vbs"'
FunctionEnd

Section "Install"
  SectionIn RO
  SetShellVarContext current

  ; English: A running Sailor keeps its own files locked. Close it as soon as
  ; the user clicks Next; /T is intentionally not used because the installer is
  ; launched by the browser and would kill itself.
  ; Español: Un Sailor abierto mantiene bloqueados sus propios archivos. Se
  ; cierra en cuanto se pulsa Siguiente; no se usa /T a propósito porque el
  ; instalador lo lanza el navegador y se mataría a sí mismo.
  nsExec::ExecToLog '"\$SYSDIR\taskkill.exe" /IM sailor.exe /F'
  Pop \$0
  nsExec::ExecToLog '"\$SYSDIR\taskkill.exe" /IM seafari.exe /F'
  Pop \$0
  Sleep 1500

  SetOutPath "\$INSTDIR"
  File /r "$ROOT_DIR/$FIREFOX_DIR/*"

  ; English: Older Sailor builds kept Mozilla's firefox.exe inside this folder,
  ; and Windows (or Firefox's own pin action) ended up pinning that unpatched
  ; binary. Drop the leftovers so only sailor.exe remains.
  ; Español: Builds antiguas de Sailor dejaban el firefox.exe de Mozilla en esta
  ; carpeta, y Windows (o la acción de anclar de Firefox) acababa anclando ese
  ; binario sin parchear. Se borran los restos para que solo quede sailor.exe.
  Delete "\$INSTDIR\\firefox.exe"
  Delete "\$INSTDIR\\firefox.exe.sig"
  Delete "\$INSTDIR\\firefox.ico"
  Delete "\$INSTDIR\\firefox.VisualElementsManifest.xml"
  Delete "\$INSTDIR\\default-browser-agent.exe"
  ; English: Seafari to Sailor rename: remove the old executable, icon, helper
  ; scripts, shortcuts and default-browser registration. The profile
  ; (%APPDATA%\\Seafari) and the Software\\Seafari\\InstallDir key are kept on purpose.
  ; Español: Cambio de nombre Seafari a Sailor: se borran el ejecutable, el icono,
  ; los scripts auxiliares, los accesos y el registro de navegador por defecto
  ; antiguos. El perfil (%APPDATA%\\Seafari) y la clave Software\\Seafari\\InstallDir
  ; se conservan a propósito.
  Delete "\$INSTDIR\\seafari.exe"
  Delete "\$INSTDIR\\seafari.ico"
  Delete "\$INSTDIR\\Seafari.vbs"
  Delete "\$INSTDIR\\SeafariWelcome.vbs"
  Delete "\$INSTDIR\\SeafariReset.vbs"
  Delete "\$INSTDIR\\SeafariFixShortcuts.vbs"
  ExecWait '"\$SYSDIR\\wscript.exe" //nologo //T:15 "\$INSTDIR\\SailorUnpinOld.vbs"'
  Delete "\$INSTDIR\\SailorUnpinOld.vbs"
  ExecWait '"\$SYSDIR\\wscript.exe" //nologo //T:30 "\$INSTDIR\\SailorPurgeCache.vbs"'
  Delete "\$INSTDIR\\SailorPurgeCache.vbs"
  Delete "\$DESKTOP\\Seafari.lnk"
  Delete "\$APPDATA\\Microsoft\\Internet Explorer\\Quick Launch\\User Pinned\\TaskBar\\Seafari.lnk"
  RMDir /r "\$SMPROGRAMS\\Seafari"
  DeleteRegValue HKCU "Software\\RegisteredApplications" "Seafari"
  DeleteRegValue HKCU "Software\\Classes\\.html\\OpenWithProgids" "SeafariHTML"
  DeleteRegValue HKCU "Software\\Classes\\.htm\\OpenWithProgids" "SeafariHTML"
  DeleteRegValue HKCU "Software\\Classes\\.xhtml\\OpenWithProgids" "SeafariHTML"
  DeleteRegValue HKCU "Software\\Classes\\.shtml\\OpenWithProgids" "SeafariHTML"
  DeleteRegKey HKCU "Software\\Classes\\SeafariHTML"
  DeleteRegKey HKCU "Software\\Classes\\SeafariURL"
  DeleteRegKey HKCU "Software\\Classes\\Applications\\seafari.exe"
  DeleteRegKey HKCU "Software\\Clients\\StartMenuInternet\\Seafari"
  DeleteRegKey HKCU "Software\\Seafari\\Capabilities"
  ; English: Older builds bundled uBlock Origin as a distribution add-on. The
  ; installer copies over the old folder, so that file survived and uBlock kept
  ; coming back. Waterfox has its own blocker; remove it.
  ; Español: Las builds antiguas empaquetaban uBlock Origin como complemento de
  ; distribución. El instalador copia sobre la carpeta vieja, así que ese archivo
  ; sobrevivía y uBlock seguía volviendo. Waterfox tiene su propio bloqueador.
  Delete "\$INSTDIR\\distribution\\extensions\\uBlock0@raymondhill.net.xpi"
${RCEDIT_NSIS}
  WriteUninstaller "\$INSTDIR\\Uninstall.exe"
  CreateDirectory "\$SMPROGRAMS\\Sailor"
  ; English: Point the Start Menu/Desktop shortcuts at the exe (not the VBS
  ; helper): Windows can only pin a real application, and a wscript target was
  ; what made the pin dialog look like Firefox.
  ; Español: Apuntar los accesos de Inicio/Escritorio al exe (no al VBS):
  ; Windows solo puede anclar una aplicación real, y un destino wscript era lo
  ; que hacía que el diálogo de anclaje pareciera Firefox.
  CreateShortcut "\$SMPROGRAMS\\Sailor\\Sailor.lnk" "\$INSTDIR\\sailor.exe" '--name sailor' "${WIN_ICON_PATH}" 0
  CreateShortcut "\$SMPROGRAMS\\Sailor\\Reset Sailor.lnk" "\$INSTDIR\\SailorReset.vbs" "" "${WIN_ICON_PATH}" 0
  CreateShortcut "\$DESKTOP\\Sailor.lnk" "\$INSTDIR\\sailor.exe" '--name sailor' "${WIN_ICON_PATH}" 0

  ; English: Windows blocks the shell "pin to taskbar" verb for installers, so a
  ; fresh install drops a shortcut in the pinned-taskbar folder instead. It
  ; points at sailor.exe with Sailor's own profile, so the pin opens Sailor
  ; (not a stray Firefox) and groups correctly in the taskbar.
  ; Español: Windows bloquea la acción "anclar a la barra de tareas" para
  ; instaladores, así que una instalación nueva deja un acceso en la carpeta de
  ; anclados. Apunta a sailor.exe con el perfil de Sailor, así el anclaje abre
  ; Sailor (y no un Firefox suelto) y se agrupa bien en la barra.
  ; English: Refresh it on updates too: an update used to skip this, so the
  ; only pin left was the manual one, which launches sailor.exe without
  ; --profile and ends up looking like a stock Firefox.
  ; Español: Refrescarlo también en actualizaciones: antes se saltaba, así que
  ; el único anclaje era el manual, que lanza sailor.exe sin --profile y acaba
  ; pareciendo un Firefox sin configurar.
  CreateDirectory "\$APPDATA\\Microsoft\\Internet Explorer\\Quick Launch\\User Pinned\\TaskBar"
  ; English: Only create the pin when it is missing. Rewriting a pin that Explorer
  ; already holds leaves a blank (white page) icon on the taskbar until Explorer
  ; restarts; an existing pin is repaired in place by SailorFixShortcuts.vbs.
  ; Español: Solo se crea el anclaje si falta. Reescribir uno que el Explorador ya
  ; tiene deja un icono en blanco (hoja) en la barra hasta reiniciar el Explorador;
  ; un anclaje existente lo repara en el sitio SailorFixShortcuts.vbs.
  \${IfNot} \${FileExists} "\$APPDATA\\Microsoft\\Internet Explorer\\Quick Launch\\User Pinned\\TaskBar\\Sailor.lnk"
    CreateShortcut "\$APPDATA\\Microsoft\\Internet Explorer\\Quick Launch\\User Pinned\\TaskBar\\Sailor.lnk" "\$INSTDIR\\sailor.exe" '--name sailor' "${WIN_ICON_PATH}" 0
  \${EndIf}
  ; English: Fix older shortcuts and pins that still force --profile.
  ; Español: Reparar accesos y anclajes antiguos que aún fuerzan --profile.
  ; English: Not waited for, and capped at 20 s, so it can never stall the installer.
  ; Español: No se espera y se limita a 20 s, para que nunca bloquee el instalador.
  Exec '"\$SYSDIR\\wscript.exe" //nologo //T:20 "\$INSTDIR\\SailorFixShortcuts.vbs"'

  ; English: A taskbar pin created from the live window runs sailor.exe with no
  ; arguments. Waterfox derives its profiles root from the patched product name,
  ; so that launch opens the user's Sailor profile (%APPDATA%\Seafari) and the
  ; autoconfig copies the theme into every profile it finds.
  ; Español: Un anclaje creado desde la ventana ejecuta sailor.exe sin
  ; argumentos. Waterfox deriva la raíz de perfiles del nombre de producto
  ; parcheado, así que ese arranque abre el perfil de Sailor (%APPDATA%\Seafari)
  ; y el autoconfig copia el tema en cada perfil que encuentra.
  WriteRegStr HKCU "Software\\Seafari" "InstallDir" "\$INSTDIR"
  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Seafari" "DisplayName" "Sailor"
  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Seafari" "DisplayVersion" "$VERSION"
  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Seafari" "Publisher" "Inled Group"
  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Seafari" "DisplayIcon" "${WIN_ICON_PATH}"
  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Seafari" "UninstallString" '"\$INSTDIR\\Uninstall.exe"'
  WriteRegDWORD HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Seafari" "NoModify" 1
  WriteRegDWORD HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Seafari" "NoRepair" 1

  ; English: Register Sailor's taskbar identity (the id the browser sets on its
  ; windows) with its name and icon, and drop Seafari's, so Windows never shows
  ; the old icon for a Sailor window.
  ; Español: Registrar la identidad de Sailor en la barra de tareas (el id que el
  ; navegador pone a sus ventanas) con su nombre e icono, y quitar la de Seafari,
  ; para que Windows no enseñe el icono antiguo en una ventana de Sailor.
  DeleteRegKey HKCU "Software\\Classes\\AppUserModelId\\InledGroup.Seafari"
  ; English: Firefox-based browsers register their taskbar id under this key with
  ; a display name and icon, and Windows keeps showing them for the window even
  ; after the browser is renamed ("Seafari Browser", old icon, "pinned Firefox").
  ; Remove every entry left by Seafari/Waterfox; Sailor registers its own.
  ; Español: Los navegadores basados en Firefox registran su id de la barra de
  ; tareas bajo esta clave con nombre e icono, y Windows los sigue mostrando para
  ; la ventana aunque se renombre el navegador ("Seafari Browser", icono antiguo,
  ; "ha anclado Firefox"). Se borran todas las entradas de Seafari/Waterfox; Sailor
  ; registra la suya.
  StrCpy \$1 0
  \${Do}
    EnumRegKey \$2 HKCU "Software\\Classes\\AppUserModelId" \$1
    \${If} \$2 == ""
      \${Break}
    \${EndIf}
    ReadRegStr \$3 HKCU "Software\\Classes\\AppUserModelId\\\$2" "DisplayName"
    StrCpy \$4 \$2 7
    StrCpy \$5 \$3 7
    \${If} \$4 == "Seafari"
    \${OrIf} \$5 == "Seafari"
    \${OrIf} \$4 == "Waterfo"
    \${OrIf} \$5 == "Waterfo"
      DeleteRegKey HKCU "Software\\Classes\\AppUserModelId\\\$2"
    \${Else}
      IntOp \$1 \$1 + 1
    \${EndIf}
  \${Loop}
  WriteRegStr HKCU "Software\\Classes\\AppUserModelId\\InledGroup.Sailor" "DisplayName" "Sailor"
  WriteRegStr HKCU "Software\\Classes\\AppUserModelId\\InledGroup.Sailor" "IconUri" "\$INSTDIR\\sailor.ico"
  WriteRegStr HKCU "Software\\Classes\\AppUserModelId\\InledGroup.Sailor" "IconBackgroundColor" "FFFFFFFF"

  ; ---- Default browser registration (per user, no admin needed) ----------
  ; ProgID for local HTML documents
  WriteRegStr HKCU "Software\\Classes\\SailorHTML" "" "Sailor HTML Document"
  WriteRegStr HKCU "Software\\Classes\\SailorHTML" "FriendlyTypeName" "Sailor HTML Document"
  WriteRegStr HKCU "Software\\Classes\\SailorHTML\\DefaultIcon" "" '"\$INSTDIR\\sailor.ico",0'
  WriteRegStr HKCU "Software\\Classes\\SailorHTML\\shell\\open\\command" "" '"\$INSTDIR\\sailor.exe" --name sailor -url "%1"'
  ; ProgID for URL protocols (http/https)
  WriteRegStr HKCU "Software\\Classes\\SailorURL" "" "Sailor URL"
  WriteRegStr HKCU "Software\\Classes\\SailorURL" "FriendlyTypeName" "Sailor URL"
  WriteRegStr HKCU "Software\\Classes\\SailorURL\\DefaultIcon" "" '"\$INSTDIR\\sailor.ico",0'
  WriteRegStr HKCU "Software\\Classes\\SailorURL\\shell\\open\\command" "" '"\$INSTDIR\\sailor.exe" --name sailor -url "%1"'
  ; "Open with" entries
  WriteRegStr HKCU "Software\\Classes\\.html\\OpenWithProgids" "SailorHTML" ""
  WriteRegStr HKCU "Software\\Classes\\.htm\\OpenWithProgids" "SailorHTML" ""
  WriteRegStr HKCU "Software\\Classes\\.xhtml\\OpenWithProgids" "SailorHTML" ""
  WriteRegStr HKCU "Software\\Classes\\.shtml\\OpenWithProgids" "SailorHTML" ""
  ; Capabilities: this is what Settings > Default apps reads
  WriteRegStr HKCU "Software\\Sailor\\Capabilities" "ApplicationName" "Sailor"
  WriteRegStr HKCU "Software\\Sailor\\Capabilities" "ApplicationDescription" "A macOS-style browser built on Firefox"
  WriteRegStr HKCU "Software\\Sailor\\Capabilities" "ApplicationIcon" "\$INSTDIR\\sailor.ico"
  WriteRegStr HKCU "Software\\Sailor\\Capabilities\\URLAssociations" "http" "SailorURL"
  WriteRegStr HKCU "Software\\Sailor\\Capabilities\\URLAssociations" "https" "SailorURL"
  WriteRegStr HKCU "Software\\Sailor\\Capabilities\\FileAssociations" ".html" "SailorHTML"
  WriteRegStr HKCU "Software\\Sailor\\Capabilities\\FileAssociations" ".htm" "SailorHTML"
  WriteRegStr HKCU "Software\\Sailor\\Capabilities\\FileAssociations" ".xhtml" "SailorHTML"
  WriteRegStr HKCU "Software\\Sailor\\Capabilities\\FileAssociations" ".shtml" "SailorHTML"
  WriteRegStr HKCU "Software\\RegisteredApplications" "Sailor" "Software\\Sailor\\Capabilities"
  ; Classic registration, used by older dialogs and some installers
  WriteRegStr HKCU "Software\\Clients\\StartMenuInternet\\Sailor" "" "Sailor"
  WriteRegStr HKCU "Software\\Clients\\StartMenuInternet\\Sailor\\Capabilities" "ApplicationName" "Sailor"
  WriteRegStr HKCU "Software\\Clients\\StartMenuInternet\\Sailor\\Capabilities" "ApplicationDescription" "A macOS-style browser built on Firefox"
  WriteRegStr HKCU "Software\\Clients\\StartMenuInternet\\Sailor\\Capabilities" "ApplicationIcon" "\$INSTDIR\\sailor.ico"
  WriteRegStr HKCU "Software\\Clients\\StartMenuInternet\\Sailor\\Capabilities\\URLAssociations" "http" "SailorURL"
  WriteRegStr HKCU "Software\\Clients\\StartMenuInternet\\Sailor\\Capabilities\\URLAssociations" "https" "SailorURL"
  WriteRegStr HKCU "Software\\Clients\\StartMenuInternet\\Sailor\\DefaultIcon" "" '"\$INSTDIR\\sailor.ico",0'
  WriteRegStr HKCU "Software\\Clients\\StartMenuInternet\\Sailor\\shell\\open\\command" "" '"\$INSTDIR\\sailor.exe" --name sailor'
  ; English: The "Open with" list shows the exe's own entry: name it Sailor.
  ; Español: La lista "Abrir con" muestra la entrada propia del exe: se llama Sailor.
  WriteRegStr HKCU "Software\\Classes\\Applications\\sailor.exe" "FriendlyAppName" "Sailor"
  WriteRegStr HKCU "Software\\Classes\\Applications\\sailor.exe\\shell\\open\\command" "" '"\$INSTDIR\\sailor.exe" --name sailor -url "%1"'

  ; English: Tell Explorer that icons changed (sailor.ico and sailor.exe were just
  ; replaced), so the taskbar and Start menu do not keep a blank or stale icon.
  ; Español: Avisar al Explorador de que los iconos cambiaron (sailor.ico y sailor.exe
  ; acaban de reemplazarse), para que la barra y el menú Inicio no se queden con un
  ; icono en blanco o antiguo.
  System::Call 'shell32::SHChangeNotify(i 0x08000000, i 0, p 0, p 0)'

  ; English: Coming from Seafari: the old taskbar icon cannot be reused. Tell the
  ; user once, in their Windows language (Spanish or English).
  ; Español: Viene de Seafari: el icono antiguo de la barra de tareas no se puede
  ; reutilizar. Se avisa una vez, en el idioma de Windows (español o inglés).
  \${If} \$OLD_SEAFARI == "1"
    System::Call 'kernel32::GetUserDefaultUILanguage() i .r1'
    IntOp \$1 \$1 & 0xFF
    \${If} \$1 == 10
      MessageBox MB_OK|MB_ICONINFORMATION "Seafari ahora se llama Sailor.$\r$\n$\r$\nSi tenías Seafari anclado en la barra de tareas, ese icono ya no sirve: haz clic derecho sobre él y elige Desanclar. Después abre Sailor desde el menú Inicio y ancla el icono nuevo (clic derecho en su icono de la barra > Anclar a la barra de tareas).$\r$\n$\r$\nSi algun icono sale en blanco, cierra sesion en Windows y vuelve a entrar.$\r$\n$\r$\nTus perfiles, extensiones y ajustes se mantienen." /SD IDOK
    \${Else}
      MessageBox MB_OK|MB_ICONINFORMATION "Seafari is now called Sailor.$\r$\n$\r$\nIf you had Seafari pinned to the taskbar, that icon no longer works: right-click it and choose Unpin. Then open Sailor from the Start menu and pin the new icon (right-click its taskbar icon > Pin to taskbar).$\r$\n$\r$\nIf an icon looks blank, sign out of Windows and back in.$\r$\n$\r$\nYour profiles, extensions and settings are kept." /SD IDOK
    \${EndIf}
  \${EndIf}
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  Delete "\$DESKTOP\\Sailor.lnk"
  Delete "\$APPDATA\\Microsoft\\Internet Explorer\\Quick Launch\\User Pinned\\TaskBar\\Sailor.lnk"
  RMDir /r "\$SMPROGRAMS\\Sailor"
  RMDir /r "\$INSTDIR"
  DeleteRegKey HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Seafari"
  DeleteRegValue HKCU "Software\\RegisteredApplications" "Sailor"
  DeleteRegValue HKCU "Software\\Classes\\.html\\OpenWithProgids" "SailorHTML"
  DeleteRegValue HKCU "Software\\Classes\\.htm\\OpenWithProgids" "SailorHTML"
  DeleteRegValue HKCU "Software\\Classes\\.xhtml\\OpenWithProgids" "SailorHTML"
  DeleteRegValue HKCU "Software\\Classes\\.shtml\\OpenWithProgids" "SailorHTML"
  DeleteRegKey HKCU "Software\\Classes\\SailorHTML"
  DeleteRegKey HKCU "Software\\Classes\\SailorURL"
  DeleteRegKey HKCU "Software\\Classes\\Applications\\sailor.exe"
  DeleteRegKey HKCU "Software\\Clients\\StartMenuInternet\\Sailor"
  DeleteRegKey HKCU "Software\\Sailor"
  DeleteRegKey HKCU "Software\\Classes\\AppUserModelId\\InledGroup.Sailor"
  ; English: User profile (%APPDATA%\\Seafari) is kept on purpose.
SectionEnd
EOF
        makensis -NOCD "$WORKSPACE/sailor.nsi"
        echo "Windows installer ready: $WIN_INSTALLER"
    else
        echo "WARNING: makensis not found; packaging a portable ZIP instead (install nsis for the installer)"
        WIN_ZIP="$ROOT_DIR/Sailor-${VERSION}-windows-${WIN_PKG_ARCH}.zip"
        rm -f "$WIN_ZIP"
        (cd "$WORKSPACE" && zip -q -r -9 "$WIN_ZIP" firefox)
        echo "Windows portable package ready: $WIN_ZIP"
    fi

    exit 0
fi

echo "Creating Wrapper Script..."
cat <<'EOF' > "$WORKSPACE/sailor.sh"
#!/bin/bash
HERE=$(dirname $(readlink -f $0))
if [ -d "$HERE/firefox" ]; then LIB_DIR="$HERE/firefox"; elif [ -d "$HERE/usr/lib/seafari" ]; then LIB_DIR="$HERE/usr/lib/seafari"; elif [ -d "/usr/lib/seafari" ]; then LIB_DIR="/usr/lib/seafari"; else LIB_DIR="$HERE/firefox"; fi
# English: No --profile and no user.js edits: Waterfox keeps its own
# profiles.ini under ~/.seafari, so every profile gets the theme, the prefs and
# the new tab page from the autoconfig script.
# Español: Sin --profile ni ediciones de user.js: Waterfox guarda su
# profiles.ini en ~/.seafari, así que todos los perfiles reciben el tema, las
# prefs y la nueva pestaña desde el script de autoconfig.
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/seafari"
mkdir -p "$STATE_DIR"
CRASH_LOG="$STATE_DIR/seafari_crash.log"
echo "=== Sailor Session Start: $(date) ===" > "$CRASH_LOG"

export MOZ_CRASHREPORTER_DISABLE=1
# English: No -no-remote: a second launch must hand off to the running
# instance instead of fighting over the profile.
# Español: Sin -no-remote: un segundo arranque debe entregar la URL a la
# instancia abierta en vez de pelearse por el perfil.
"$LIB_DIR/sailor" --name "sailor" --class "sailor" "$@" 2>&1 | tee -a "$CRASH_LOG"
EXIT_CODE=${PIPESTATUS[0]}

echo "=== Sailor Session End with exit code $EXIT_CODE ===" >> "$CRASH_LOG"

# Check if exited with crash signals (anything > 128 indicating a signal exit, except SIGINT/130 and SIGTERM/143)
if [ $EXIT_CODE -gt 128 ] && [ $EXIT_CODE -ne 130 ] && [ $EXIT_CODE -ne 143 ]; then
    echo "Sailor crashed (Exit Code: $EXIT_CODE). Launching custom crash handler..." >> "$CRASH_LOG"
    if command -v zenity &> /dev/null; then
        # Try to copy to clipboard in background
        CLIPBOARD_MSG=""
        if command -v wl-copy &> /dev/null; then
            wl-copy < "$CRASH_LOG" && CLIPBOARD_MSG="\n(The logs have been automatically copied to your clipboard)"
        elif command -v xclip &> /dev/null; then
            xclip -selection clipboard < "$CRASH_LOG" && CLIPBOARD_MSG="\n(The logs have been automatically copied to your clipboard)"
        elif command -v xsel &> /dev/null; then
            xsel --clipboard --input < "$CRASH_LOG" && CLIPBOARD_MSG="\n(The logs have been automatically copied to your clipboard)"
        fi

        # First alert the user and ask to open GitHub
        zenity --question \
            --title="Sailor Crash Handler" \
            --text="Sailor has closed unexpectedly (Exit Code: $EXIT_CODE).\n\nWould you like to open our GitHub issues page to report this crash?$CLIPBOARD_MSG\n\n(You can copy and view the crash logs on the next screen)" \
            --ok-label="Open GitHub & View Logs" \
            --cancel-label="Close" \
            --width=500 --height=180

        if [ $? -eq 0 ]; then
            # Open GitHub issues page in background
            xdg-open "https://github.com/InledGroup/seafari/issues" &
            
            # Show the crash log to let them inspect/copy it
            zenity --text-info \
                --title="Sailor Crash Log" \
                --filename="$CRASH_LOG" \
                --ok-label="Close" \
                --width=700 \
                --height=500
        fi
    else
        echo "=========================================================="
        echo "SEAFARI CRASHED (Exit Code: $EXIT_CODE)"
        echo "Please report the crash to: https://github.com/InledGroup/seafari"
        echo "Logs saved to: $CRASH_LOG"
        echo "=========================================================="
    fi
fi

exit $EXIT_CODE
EOF
chmod +x "$WORKSPACE/sailor.sh"

echo "Packaging .deb for $ARCH_TYPE..."
DEB_ROOT="$WORKSPACE/deb"
# English: The install dir stays /usr/lib/seafari ON PURPOSE: Firefox derives the
# installs.ini hash from it, and a new path would hide the default profile of
# existing users. Same for the compiled profile root (~/.seafari).
# Español: El directorio de instalación sigue siendo /usr/lib/seafari A PROPÓSITO:
# Firefox saca de él el hash de installs.ini, y otra ruta ocultaría el perfil por
# defecto de quien ya lo usa. Igual con la raíz de perfiles compilada (~/.seafari).
mkdir -p "$DEB_ROOT/usr/bin" "$DEB_ROOT/usr/lib/seafari" "$DEB_ROOT/usr/share/applications" "$DEB_ROOT/DEBIAN" \
    "$DEB_ROOT/usr/share/icons/hicolor/scalable/apps" \
    "$DEB_ROOT/usr/share/icons/hicolor/16x16/apps" \
    "$DEB_ROOT/usr/share/icons/hicolor/32x32/apps" \
    "$DEB_ROOT/usr/share/icons/hicolor/48x48/apps" \
    "$DEB_ROOT/usr/share/icons/hicolor/64x64/apps" \
    "$DEB_ROOT/usr/share/icons/hicolor/128x128/apps" \
    "$DEB_ROOT/usr/share/icons/hicolor/256x256/apps"
cp -r "$FIREFOX_DIR/"* "$DEB_ROOT/usr/lib/seafari/"
cp "$WORKSPACE/sailor.sh" "$DEB_ROOT/usr/bin/sailor"
# Compat: the old command keeps working for scripts and launchers made for Seafari.
ln -sf sailor "$DEB_ROOT/usr/bin/seafari"
# English: Install the Sailor icon in the standard hicolor locations so every
# desktop environment (GNOME, KDE Plasma, XFCE...) can find it. The PNG is placed
# both in scalable/apps (GTK fallback) and in fixed size dirs (preferred by KDE).
# If ImageMagick is available, generate proper resized copies; otherwise reuse the
# original PNG as a fallback.
# Español: Instalar el icono de Sailor en las ubicaciones hicolor estándar para
# que todos los entornos de escritorio (GNOME, KDE Plasma, XFCE...) puedan encontrarlo.
# El PNG se coloca tanto en scalable/apps (respaldo GTK) como en directorios de
# tamaño fijo (preferido por KDE). Si ImageMagick está disponible, se generan copias
# redimensionadas; si no, se reutiliza el PNG original como respaldo.
ICON_DIR="$DEB_ROOT/usr/share/icons/hicolor"
for SIZE in 16 32 48 64 128 256; do
    if command -v convert &> /dev/null; then
        convert "$ROOT_DIR/sailor.png" -resize "${SIZE}x${SIZE}" "$ICON_DIR/${SIZE}x${SIZE}/apps/sailor.png"
    else
        cp "$ROOT_DIR/sailor.png" "$ICON_DIR/${SIZE}x${SIZE}/apps/sailor.png"
    fi
done
cp "$ROOT_DIR/sailor.png" "$ICON_DIR/scalable/apps/sailor.png"
cat <<EOF > "$DEB_ROOT/usr/share/applications/sailor.desktop"
[Desktop Entry]
Name=Sailor
Exec=sailor %u
Icon=sailor
Terminal=false
Type=Application
Categories=Network;WebBrowser;
MimeType=text/html;text/xml;application/xhtml+xml;application/x-www-form-urlencoded;x-scheme-handler/http;x-scheme-handler/https;
StartupWMClass=sailor
EOF
cat <<EOF > "$DEB_ROOT/DEBIAN/control"
Package: sailor
Replaces: seafari (<< $VERSION)
Breaks: seafari (<< $VERSION)
Version: $VERSION
Architecture: $DEB_ARCH
Maintainer: Sailor Team
Description: Sailor - Safari styled browser.
EOF
# English: Post-install script shared by the .deb, .rpm and pacman packages.
# It regenerates the icon and desktop-file caches so the Sailor logo appears
# right after installation (fpm pacman/rpm packages do not refresh them by default).
# Español: Script post-instalación compartido por los paquetes .deb, .rpm y pacman.
# Regenera las cachés de iconos y archivos .desktop para que el logo de Sailor
# aparezca justo después de la instalación (los paquetes pacman/rpm de fpm no las
# refrescan por defecto).
POSTINSTALL="$WORKSPACE/sailor.postinst"
cat <<'EOF' > "$POSTINSTALL"
#!/bin/sh
# English: Right after installing, show one small window to every logged-in graphical
# user saying Seafari is now Sailor, in that user's language (own locale file first, then
# the system one; English if unknown). It is detached so the package manager never waits.
# Español: Justo tras instalar, mostrar una ventana pequeña a cada usuario con sesión
# gráfica diciendo que Seafari ahora es Sailor, en el idioma de ese usuario (primero su
# fichero de idioma, luego el del sistema; inglés si no se conoce). Va desligada para que
# el gestor de paquetes no espere.
sailor_text() {
    N_LANG=""
    for F in "$1/.config/locale.conf" /etc/locale.conf /etc/default/locale; do
        [ -r "$F" ] || continue
        N_LANG="$(sed -n 's/^LANG=//p' "$F" | head -n1 | tr -d '"')"
        [ -n "$N_LANG" ] && break
    done
    [ -n "$N_LANG" ] || N_LANG="${LANG:-en}"
    case "$N_LANG" in
        pt_BR*) N_TITLE="Seafari agora é Sailor"; N_TEXT="O Seafari agora se chama Sailor.\n\nSó o nome e o logo mudam: seus perfis, favoritos, senhas e configurações continuam iguais.\n\nFeche o navegador e abra-o novamente para ver o novo logo." ;;
        pt*) N_TITLE="Seafari agora é Sailor"; N_TEXT="O Seafari agora chama-se Sailor.\n\nApenas o nome e o logótipo mudam: os seus perfis, favoritos, palavras-passe e definições mantêm-se.\n\nFeche o navegador e abra-o novamente para ver o novo logótipo." ;;
        es*) N_TITLE="Seafari ahora es Sailor"; N_TEXT="Seafari se llama ahora Sailor.\n\nSolo cambian el nombre y el logo: tus perfiles, favoritos, contraseñas y ajustes siguen igual.\n\nCierra el navegador y vuelve a abrirlo para ver el logo nuevo." ;;
        fr*) N_TITLE="Seafari devient Sailor"; N_TEXT="Seafari s'appelle désormais Sailor.\n\nSeuls le nom et le logo changent : vos profils, favoris, mots de passe et réglages restent identiques.\n\nFermez le navigateur et rouvrez-le pour voir le nouveau logo." ;;
        de*) N_TITLE="Seafari heißt jetzt Sailor"; N_TEXT="Seafari heißt jetzt Sailor.\n\nNur Name und Logo ändern sich: Ihre Profile, Lesezeichen, Passwörter und Einstellungen bleiben unverändert.\n\nSchließen Sie den Browser und öffnen Sie ihn erneut, um das neue Logo zu sehen." ;;
        it*) N_TITLE="Seafari ora è Sailor"; N_TEXT="Seafari ora si chiama Sailor.\n\nCambiano solo il nome e il logo: profili, segnalibri, password e impostazioni restano invariati.\n\nChiudi il browser e riaprilo per vedere il nuovo logo." ;;
        ja*) N_TITLE="Seafari は Sailor になりました"; N_TEXT="Seafari は Sailor に名前が変わりました。\n\n変わるのは名前とロゴだけです。プロファイル、ブックマーク、パスワード、設定はそのまま引き継がれます。\n\n新しいロゴを表示するには、ブラウザーをいったん閉じてからもう一度開いてください。" ;;
        zh*) N_TITLE="Seafari 现为 Sailor"; N_TEXT="Seafari 现已更名为 Sailor。\n\n只有名称和徽标发生变化：您的配置文件、书签、密码和设置均保持不变。\n\n请关闭浏览器并重新打开，即可看到新徽标。" ;;
        ca*) N_TITLE="Seafari ara és Sailor"; N_TEXT="Seafari ara es diu Sailor.\n\nNomés canvien el nom i el logotip: els teus perfils, adreces d'interès, contrasenyes i paràmetres continuen igual.\n\nTanca el navegador i torna'l a obrir per veure el logotip nou." ;;
        gl*) N_TITLE="Seafari agora é Sailor"; N_TEXT="Seafari agora chámase Sailor.\n\nSó cambian o nome e o logotipo: os teus perfís, marcadores, contrasinais e axustes seguen igual.\n\nPecha o navegador e ábreo de novo para ver o novo logotipo." ;;
        eu*) N_TITLE="Seafari orain Sailor da"; N_TEXT="Seafari orain Sailor deitzen da.\n\nIzena eta logotipoa bakarrik aldatzen dira: zure profilak, laster-markak, pasahitzak eta ezarpenak berdin jarraitzen dute.\n\nItxi nabigatzailea eta ireki berriro logotipo berria ikusteko." ;;
        nl*) N_TITLE="Seafari is nu Sailor"; N_TEXT="Seafari heet nu Sailor.\n\nAlleen de naam en het logo veranderen: je profielen, bladwijzers, wachtwoorden en instellingen blijven zoals ze zijn.\n\nSluit de browser en open hem opnieuw om het nieuwe logo te zien." ;;
        pl*) N_TITLE="Seafari to teraz Sailor"; N_TEXT="Seafari nazywa się teraz Sailor.\n\nZmienia się tylko nazwa i logo: profile, zakładki, hasła i ustawienia pozostają bez zmian.\n\nZamknij przeglądarkę i otwórz ją ponownie, aby zobaczyć nowe logo." ;;
        ru*) N_TITLE="Seafari теперь Sailor"; N_TEXT="Seafari теперь называется Sailor.\n\nМеняются только название и логотип: ваши профили, закладки, пароли и настройки остаются прежними.\n\nЗакройте браузер и откройте его снова, чтобы увидеть новый логотип." ;;
        *) N_TITLE="Seafari is now Sailor"; N_TEXT="Seafari is now called Sailor.\n\nOnly the name and logo change: your profiles, bookmarks, passwords and settings stay as they are.\n\nClose the browser and open it again to see the new logo." ;;
    esac
}
sailor_notice() {
    for RT in /run/user/*; do
        [ -S "$RT/bus" ] || continue
        N_UID="${RT##*/}"
        [ "$N_UID" -ge 1000 ] 2>/dev/null || continue
        N_USER="$(id -nu "$N_UID" 2>/dev/null)" || continue
        N_HOME="$(getent passwd "$N_USER" | cut -d: -f6)"
        sailor_text "$N_HOME"
        N_ENV="DBUS_SESSION_BUS_ADDRESS=unix:path=$RT/bus XDG_RUNTIME_DIR=$RT DISPLAY=${DISPLAY:-:0}"
        for W in "$RT"/wayland-*; do
            case "$W" in *.lock) continue ;; esac
            [ -S "$W" ] && N_ENV="$N_ENV WAYLAND_DISPLAY=${W##*/}" && break
        done
        if command -v zenity >/dev/null 2>&1; then
            ( setsid runuser -u "$N_USER" -- env $N_ENV zenity --info --width=440 --title="Sailor" \
                --icon=/usr/share/icons/hicolor/128x128/apps/sailor.png \
                --text="<b>$N_TITLE</b>\n\n$N_TEXT" --ok-label="OK" >/dev/null 2>&1 & ) || true
        elif command -v notify-send >/dev/null 2>&1; then
            ( setsid runuser -u "$N_USER" -- env $N_ENV notify-send -a Sailor "$N_TITLE" "$N_TEXT" >/dev/null 2>&1 & ) || true
        fi
    done
}
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true
fi
if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database >/dev/null 2>&1 || true
fi
# Register Sailor as a browser so the OS offers it for web links.
# Only become the default if the user has not chosen another browser yet.
if command -v xdg-settings >/dev/null 2>&1; then
    CURRENT_DEFAULT="$(xdg-settings get default-web-browser 2>/dev/null || true)"
    if [ -z "$CURRENT_DEFAULT" ] || [ "$CURRENT_DEFAULT" = "unknown" ] || [ "$CURRENT_DEFAULT" = "firefox.desktop" ] || [ "$CURRENT_DEFAULT" = "seafari.desktop" ]; then
        xdg-settings set default-web-browser sailor.desktop >/dev/null 2>&1 || true
    fi
fi
if command -v xdg-mime >/dev/null 2>&1; then
    xdg-mime default sailor.desktop text/html text/xml application/xhtml+xml x-scheme-handler/http x-scheme-handler/https >/dev/null 2>&1 || true
fi
sailor_notice
exit 0
EOF
chmod +x "$POSTINSTALL"
cp "$POSTINSTALL" "$DEB_ROOT/DEBIAN/postinst"
dpkg-deb --build --root-owner-group "$DEB_ROOT" "sailor_${VERSION}_${DEB_ARCH}.deb"

# English: Transitional package: updating the old "seafari" package pulls in "sailor"
# (which replaces the old one). Built once, on the amd64 run, because it is arch-independent.
# Español: Paquete de transición: actualizar el paquete antiguo "seafari" instala "sailor"
# (que reemplaza al antiguo). Se construye una sola vez, en la ejecución amd64, por ser
# independiente de la arquitectura.
if [ "$ARCH_TYPE" = "amd64" ] && [ "$TARGET_OS" = "linux" ]; then
    TRANS_DIR="$WORKSPACE/seafari-transitional"
    rm -rf "$TRANS_DIR"
    mkdir -p "$TRANS_DIR/DEBIAN"
    cat <<EOF_TRANS > "$TRANS_DIR/DEBIAN/control"
Package: seafari
Version: $VERSION
Architecture: all
Maintainer: Sailor Team
Depends: sailor (>= $VERSION)
Section: oldlibs
Priority: optional
Description: Transitional package: Seafari is now called Sailor
 Seafari has been renamed Sailor. This empty package only pulls in the
 sailor package and can be removed once the update has finished.
EOF_TRANS
    dpkg-deb --build --root-owner-group "$TRANS_DIR" "seafari_${VERSION}_all.deb"
fi

if [ "$SKIP_RPM" == "true" ]; then
    echo "Skipping RPM and Arch Linux (pacman) packaging (--skip-rpm)..."
else
    echo "Packaging .rpm and .pkg.tar.zst..."

    # English: Arch Linux (pacman) package built with bsdtar + zstd (no fpm needed).
    # A .pkg.tar.zst is just a zstd-compressed tar, so these portable tools work on any distro.
    # Español: Paquete de Arch Linux (pacman) construido con bsdtar + zstd (sin necesidad de fpm).
    # Un .pkg.tar.zst es solo un tar comprimido con zstd, así que estas herramientas portables
    # funcionan en cualquier distribución.
    PKG_ROOT="$WORKSPACE/pkg"
    rm -rf "$PKG_ROOT"
    mkdir -p "$PKG_ROOT"
    cp -a "$DEB_ROOT/usr" "$PKG_ROOT/"
    PKG_SIZE=$(du -sk "$PKG_ROOT" | cut -f1)
    PKG_DATE=$(date -u +%s)
    cat > "$PKG_ROOT/.PKGINFO" <<EOF
pkgname = sailor
replaces = seafari
conflict = seafari
provides = seafari
pkgver = ${VERSION}-1
pkgdesc = Sailor - Safari styled browser.
url =
builddate = ${PKG_DATE}
packager = Unknown Packager
size = ${PKG_SIZE}
arch = ${RPM_ARCH}
license = MPL-2.0
EOF
    cat > "$PKG_ROOT/.INSTALL" <<'EOF'
# English: Right after installing, show one small window to every logged-in graphical
# user saying Seafari is now Sailor, in that user's language (own locale file first, then
# the system one; English if unknown). It is detached so the package manager never waits.
# Español: Justo tras instalar, mostrar una ventana pequeña a cada usuario con sesión
# gráfica diciendo que Seafari ahora es Sailor, en el idioma de ese usuario (primero su
# fichero de idioma, luego el del sistema; inglés si no se conoce). Va desligada para que
# el gestor de paquetes no espere.
sailor_text() {
    N_LANG=""
    for F in "$1/.config/locale.conf" /etc/locale.conf /etc/default/locale; do
        [ -r "$F" ] || continue
        N_LANG="$(sed -n 's/^LANG=//p' "$F" | head -n1 | tr -d '"')"
        [ -n "$N_LANG" ] && break
    done
    [ -n "$N_LANG" ] || N_LANG="${LANG:-en}"
    case "$N_LANG" in
        pt_BR*) N_TITLE="Seafari agora é Sailor"; N_TEXT="O Seafari agora se chama Sailor.\n\nSó o nome e o logo mudam: seus perfis, favoritos, senhas e configurações continuam iguais.\n\nFeche o navegador e abra-o novamente para ver o novo logo." ;;
        pt*) N_TITLE="Seafari agora é Sailor"; N_TEXT="O Seafari agora chama-se Sailor.\n\nApenas o nome e o logótipo mudam: os seus perfis, favoritos, palavras-passe e definições mantêm-se.\n\nFeche o navegador e abra-o novamente para ver o novo logótipo." ;;
        es*) N_TITLE="Seafari ahora es Sailor"; N_TEXT="Seafari se llama ahora Sailor.\n\nSolo cambian el nombre y el logo: tus perfiles, favoritos, contraseñas y ajustes siguen igual.\n\nCierra el navegador y vuelve a abrirlo para ver el logo nuevo." ;;
        fr*) N_TITLE="Seafari devient Sailor"; N_TEXT="Seafari s'appelle désormais Sailor.\n\nSeuls le nom et le logo changent : vos profils, favoris, mots de passe et réglages restent identiques.\n\nFermez le navigateur et rouvrez-le pour voir le nouveau logo." ;;
        de*) N_TITLE="Seafari heißt jetzt Sailor"; N_TEXT="Seafari heißt jetzt Sailor.\n\nNur Name und Logo ändern sich: Ihre Profile, Lesezeichen, Passwörter und Einstellungen bleiben unverändert.\n\nSchließen Sie den Browser und öffnen Sie ihn erneut, um das neue Logo zu sehen." ;;
        it*) N_TITLE="Seafari ora è Sailor"; N_TEXT="Seafari ora si chiama Sailor.\n\nCambiano solo il nome e il logo: profili, segnalibri, password e impostazioni restano invariati.\n\nChiudi il browser e riaprilo per vedere il nuovo logo." ;;
        ja*) N_TITLE="Seafari は Sailor になりました"; N_TEXT="Seafari は Sailor に名前が変わりました。\n\n変わるのは名前とロゴだけです。プロファイル、ブックマーク、パスワード、設定はそのまま引き継がれます。\n\n新しいロゴを表示するには、ブラウザーをいったん閉じてからもう一度開いてください。" ;;
        zh*) N_TITLE="Seafari 现为 Sailor"; N_TEXT="Seafari 现已更名为 Sailor。\n\n只有名称和徽标发生变化：您的配置文件、书签、密码和设置均保持不变。\n\n请关闭浏览器并重新打开，即可看到新徽标。" ;;
        ca*) N_TITLE="Seafari ara és Sailor"; N_TEXT="Seafari ara es diu Sailor.\n\nNomés canvien el nom i el logotip: els teus perfils, adreces d'interès, contrasenyes i paràmetres continuen igual.\n\nTanca el navegador i torna'l a obrir per veure el logotip nou." ;;
        gl*) N_TITLE="Seafari agora é Sailor"; N_TEXT="Seafari agora chámase Sailor.\n\nSó cambian o nome e o logotipo: os teus perfís, marcadores, contrasinais e axustes seguen igual.\n\nPecha o navegador e ábreo de novo para ver o novo logotipo." ;;
        eu*) N_TITLE="Seafari orain Sailor da"; N_TEXT="Seafari orain Sailor deitzen da.\n\nIzena eta logotipoa bakarrik aldatzen dira: zure profilak, laster-markak, pasahitzak eta ezarpenak berdin jarraitzen dute.\n\nItxi nabigatzailea eta ireki berriro logotipo berria ikusteko." ;;
        nl*) N_TITLE="Seafari is nu Sailor"; N_TEXT="Seafari heet nu Sailor.\n\nAlleen de naam en het logo veranderen: je profielen, bladwijzers, wachtwoorden en instellingen blijven zoals ze zijn.\n\nSluit de browser en open hem opnieuw om het nieuwe logo te zien." ;;
        pl*) N_TITLE="Seafari to teraz Sailor"; N_TEXT="Seafari nazywa się teraz Sailor.\n\nZmienia się tylko nazwa i logo: profile, zakładki, hasła i ustawienia pozostają bez zmian.\n\nZamknij przeglądarkę i otwórz ją ponownie, aby zobaczyć nowe logo." ;;
        ru*) N_TITLE="Seafari теперь Sailor"; N_TEXT="Seafari теперь называется Sailor.\n\nМеняются только название и логотип: ваши профили, закладки, пароли и настройки остаются прежними.\n\nЗакройте браузер и откройте его снова, чтобы увидеть новый логотип." ;;
        *) N_TITLE="Seafari is now Sailor"; N_TEXT="Seafari is now called Sailor.\n\nOnly the name and logo change: your profiles, bookmarks, passwords and settings stay as they are.\n\nClose the browser and open it again to see the new logo." ;;
    esac
}
sailor_notice() {
    for RT in /run/user/*; do
        [ -S "$RT/bus" ] || continue
        N_UID="${RT##*/}"
        [ "$N_UID" -ge 1000 ] 2>/dev/null || continue
        N_USER="$(id -nu "$N_UID" 2>/dev/null)" || continue
        N_HOME="$(getent passwd "$N_USER" | cut -d: -f6)"
        sailor_text "$N_HOME"
        N_ENV="DBUS_SESSION_BUS_ADDRESS=unix:path=$RT/bus XDG_RUNTIME_DIR=$RT DISPLAY=${DISPLAY:-:0}"
        for W in "$RT"/wayland-*; do
            case "$W" in *.lock) continue ;; esac
            [ -S "$W" ] && N_ENV="$N_ENV WAYLAND_DISPLAY=${W##*/}" && break
        done
        if command -v zenity >/dev/null 2>&1; then
            ( setsid runuser -u "$N_USER" -- env $N_ENV zenity --info --width=440 --title="Sailor" \
                --icon=/usr/share/icons/hicolor/128x128/apps/sailor.png \
                --text="<b>$N_TITLE</b>\n\n$N_TEXT" --ok-label="OK" >/dev/null 2>&1 & ) || true
        elif command -v notify-send >/dev/null 2>&1; then
            ( setsid runuser -u "$N_USER" -- env $N_ENV notify-send -a Sailor "$N_TITLE" "$N_TEXT" >/dev/null 2>&1 & ) || true
        fi
    done
}
post_install() {
    if command -v gtk-update-icon-cache >/dev/null 2>&1; then
        gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true
    fi
    if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database >/dev/null 2>&1 || true
    fi
    if command -v xdg-settings >/dev/null 2>&1; then
        CURRENT_DEFAULT="$(xdg-settings get default-web-browser 2>/dev/null || true)"
        if [ -z "$CURRENT_DEFAULT" ] || [ "$CURRENT_DEFAULT" = "unknown" ] || [ "$CURRENT_DEFAULT" = "firefox.desktop" ] || [ "$CURRENT_DEFAULT" = "seafari.desktop" ]; then
            xdg-settings set default-web-browser sailor.desktop >/dev/null 2>&1 || true
        fi
    fi
    if command -v xdg-mime >/dev/null 2>&1; then
        xdg-mime default sailor.desktop text/html text/xml application/xhtml+xml x-scheme-handler/http x-scheme-handler/https >/dev/null 2>&1 || true
    fi
    sailor_notice
}
post_upgrade() {
    post_install
}
post_remove() {
    if command -v gtk-update-icon-cache >/dev/null 2>&1; then
        gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true
    fi
    if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database >/dev/null 2>&1 || true
    fi
}
EOF
    ( cd "$PKG_ROOT" && bsdtar -cf - .PKGINFO .INSTALL usr ) | zstd -c -z -q -T0 -19 - > "sailor-${VERSION}-1-${RPM_ARCH}.pkg.tar.zst"
    echo "Created sailor-${VERSION}-1-${RPM_ARCH}.pkg.tar.zst"

    # English: RPM package built with rpmbuild (no fpm needed).
    # Español: Paquete RPM construido con rpmbuild (sin necesidad de fpm).
    if command -v rpmbuild &> /dev/null; then
        RPMBUILD_DIR="$(readlink -f "$WORKSPACE/rpmbuild")"
        rm -rf "$RPMBUILD_DIR"
        mkdir -p "$RPMBUILD_DIR"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}
        DEB_ROOT_ABS="$(readlink -f "$DEB_ROOT")"
        SPEC="$RPMBUILD_DIR/SPECS/sailor.spec"
        cat > "$SPEC" <<EOF
Name:           sailor
Obsoletes:      seafari
Provides:       seafari
Conflicts:      seafari
Version:        $VERSION
Release:        1
Summary:        Sailor - Safari styled browser
License:        MPL-2.0
URL:            https://github.com/InledGroup/seafari
AutoReqProv:    no
%global __os_install_post %{nil}

%description
Sailor - Safari styled browser.

%install
rm -rf %{buildroot}
mkdir -p %{buildroot}/usr
cp -a $DEB_ROOT_ABS/usr/. %{buildroot}/usr/

%post
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true
fi
if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database >/dev/null 2>&1 || true
fi
if command -v xdg-settings >/dev/null 2>&1; then
    CURRENT_DEFAULT="\$(xdg-settings get default-web-browser 2>/dev/null || true)"
    if [ -z "\$CURRENT_DEFAULT" ] || [ "\$CURRENT_DEFAULT" = "unknown" ] || [ "\$CURRENT_DEFAULT" = "firefox.desktop" ] || [ "\$CURRENT_DEFAULT" = "seafari.desktop" ]; then
        xdg-settings set default-web-browser sailor.desktop >/dev/null 2>&1 || true
    fi
fi
if command -v xdg-mime >/dev/null 2>&1; then
    xdg-mime default sailor.desktop text/html text/xml application/xhtml+xml x-scheme-handler/http x-scheme-handler/https >/dev/null 2>&1 || true
fi
exit 0

%postun
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true
fi
if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database >/dev/null 2>&1 || true
fi
exit 0

%files
EOF
        ( cd "$DEB_ROOT" && find usr -type f -print -o -type l -print | sed 's|^|/|' ) >> "$SPEC"
        rpmbuild --define "_topdir $RPMBUILD_DIR" --target "$RPM_ARCH" -bb "$SPEC"
        cp "$RPMBUILD_DIR/RPMS/$RPM_ARCH/sailor-${VERSION}-1.${RPM_ARCH}.rpm" .
        echo "Created sailor-${VERSION}-1.${RPM_ARCH}.rpm"
    else
        echo "WARNING: rpmbuild not found. Skipping RPM packaging."
    fi
fi

if [ "$ARCH_TYPE" == "amd64" ]; then
    echo "Packaging AppImage (AMD64 only)..."
    APPIMAGE_TOOL_URL="https://github.com/AppImage/AppImageKit/releases/download/continuous/appimagetool-x86_64.AppImage"
    wget -O appimagetool "$APPIMAGE_TOOL_URL"
    chmod +x appimagetool

    APPDIR="$WORKSPACE/Sailor.AppDir"
    mkdir -p "$APPDIR/usr/bin" "$APPDIR/usr/lib/seafari"
    cp -r "$FIREFOX_DIR/"* "$APPDIR/usr/lib/seafari/"
    cp "$WORKSPACE/sailor.sh" "$APPDIR/AppRun"
    chmod +x "$APPDIR/AppRun"
    cp "sailor.png" "$APPDIR/sailor.png"
    cp "$DEB_ROOT/usr/share/applications/sailor.desktop" "$APPDIR/"
    ln -sf sailor.png "$APPDIR/.DirIcon"

    ARCH="x86_64" ./appimagetool --appimage-extract-and-run "$APPDIR" "Sailor-x86_64.AppImage"
else
    echo "Skipping AppImage for $ARCH_TYPE (AMD64 only)."
fi

echo "Build complete for $ARCH_TYPE."




