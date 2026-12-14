// English: Translates the new tab page into the languages offered in the first
// run setup. The page is written in English; every visible string is matched
// by its exact text, so cards drawn later by newtab.js are translated too.
// Español: Traduce la página de nueva pestaña a los idiomas del asistente
// inicial. La página está escrita en inglés; cada texto visible se busca por su
// contenido exacto, así que las tarjetas que dibuja newtab.js después también
// se traducen.
(function () {
  var STRINGS = {
    "Favorites": { es: "Favoritos", fr: "Favoris", de: "Favoriten", it: "Preferiti", pt: "Favoritos", ja: "お気に入り", zh: "收藏夹" },
    "Frequently Visited": { es: "Visitados con frecuencia", fr: "Sites les plus visités", de: "Häufig besucht", it: "Visitati di frequente", pt: "Visitados com frequência", ja: "よくアクセスするサイト", zh: "常去的网站" },
    "Privacy Report": { es: "Informe de privacidad", fr: "Rapport de confidentialité", de: "Datenschutzbericht", it: "Resoconto sulla privacy", pt: "Relatório de privacidade", ja: "プライバシーレポート", zh: "隐私报告" },
    "Reading List": { es: "Lista de lectura", fr: "Liste de lecture", de: "Leseliste", it: "Lista di lettura", pt: "Lista de leitura", ja: "リーディングリスト", zh: "阅读列表" },
    "Seafari prevents trackers from profiling you.": { es: "Seafari impide que los rastreadores elaboren tu perfil.", fr: "Seafari empêche les traqueurs de vous profiler.", de: "Seafari verhindert, dass Tracker ein Profil von dir erstellen.", it: "Seafari impedisce ai tracker di profilarti.", pt: "O Seafari impede que rastreadores criem o seu perfil.", ja: "Seafari はトラッカーによるプロファイリングを防ぎます。", zh: "Seafari 会阻止跟踪器对你进行画像。" },
    "Trackers Prevented": { es: "Rastreadores bloqueados", fr: "Traqueurs bloqués", de: "Blockierte Tracker", it: "Tracker bloccati", pt: "Rastreadores bloqueados", ja: "ブロックしたトラッカー", zh: "已阻止的跟踪器" },
    "Data saved": { es: "Datos ahorrados", fr: "Données économisées", de: "Eingesparte Daten", it: "Dati risparmiati", pt: "Dados economizados", ja: "節約したデータ", zh: "节省的数据" },
    "Customize Page": { es: "Personalizar página", fr: "Personnaliser la page", de: "Seite anpassen", it: "Personalizza pagina", pt: "Personalizar página", ja: "ページをカスタマイズ", zh: "自定义页面" },
    "Sections": { es: "Secciones", fr: "Sections", de: "Bereiche", it: "Sezioni", pt: "Seções", ja: "セクション", zh: "版块" },
    "Window": { es: "Ventana", fr: "Fenêtre", de: "Fenster", it: "Finestra", pt: "Janela", ja: "ウインドウ", zh: "窗口" },
    "Hide window buttons": { es: "Ocultar botones de ventana", fr: "Masquer les boutons de fenêtre", de: "Fensterschaltflächen ausblenden", it: "Nascondi i pulsanti della finestra", pt: "Ocultar botões da janela", ja: "ウインドウボタンを隠す", zh: "隐藏窗口按钮" },
    "For desktop themes that draw their own titlebar (Windows)": { es: "Para temas de escritorio que dibujan su propia barra de título (Windows)", fr: "Pour les thèmes de bureau qui dessinent leur propre barre de titre (Windows)", de: "Für Desktop-Designs mit eigener Titelleiste (Windows)", it: "Per i temi del desktop che disegnano la propria barra del titolo (Windows)", pt: "Para temas de desktop que desenham a própria barra de título (Windows)", ja: "独自のタイトルバーを描画するデスクトップテーマ向け (Windows)", zh: "适用于自行绘制标题栏的桌面主题 (Windows)" },
    "Background Style": { es: "Estilo de fondo", fr: "Style d’arrière-plan", de: "Hintergrundstil", it: "Stile dello sfondo", pt: "Estilo de fundo", ja: "背景スタイル", zh: "背景样式" },
    "Upload Custom Image...": { es: "Subir imagen personalizada...", fr: "Importer une image personnalisée...", de: "Eigenes Bild hochladen...", it: "Carica immagine personalizzata...", pt: "Enviar imagem personalizada...", ja: "カスタム画像をアップロード...", zh: "上传自定义图片..." },
    "Upload Background Video...": { es: "Subir vídeo de fondo...", fr: "Importer une vidéo d’arrière-plan...", de: "Hintergrundvideo hochladen...", it: "Carica video di sfondo...", pt: "Enviar vídeo de fundo...", ja: "背景ビデオをアップロード...", zh: "上传背景视频..." },
    "Remove Video": { es: "Quitar vídeo", fr: "Supprimer la vidéo", de: "Video entfernen", it: "Rimuovi video", pt: "Remover vídeo", ja: "ビデオを削除", zh: "移除视频" },
    "Add Favorite": { es: "Añadir favorito", fr: "Ajouter un favori", de: "Favorit hinzufügen", it: "Aggiungi preferito", pt: "Adicionar favorito", ja: "お気に入りを追加", zh: "添加收藏" },
    "NAME": { es: "NOMBRE", fr: "NOM", de: "NAME", it: "NOME", pt: "NOME", ja: "名前", zh: "名称" },
    "TITLE": { es: "TÍTULO", fr: "TITRE", de: "TITEL", it: "TITOLO", pt: "TÍTULO", ja: "タイトル", zh: "标题" },
    "DESCRIPTION (OPTIONAL)": { es: "DESCRIPCIÓN (OPCIONAL)", fr: "DESCRIPTION (FACULTATIVE)", de: "BESCHREIBUNG (OPTIONAL)", it: "DESCRIZIONE (FACOLTATIVA)", pt: "DESCRIÇÃO (OPCIONAL)", ja: "説明 (任意)", zh: "描述 (可选)" },
    "Cancel": { es: "Cancelar", fr: "Annuler", de: "Abbrechen", it: "Annulla", pt: "Cancelar", ja: "キャンセル", zh: "取消" },
    "Add": { es: "Añadir", fr: "Ajouter", de: "Hinzufügen", it: "Aggiungi", pt: "Adicionar", ja: "追加", zh: "添加" },
    "Add to Reading List": { es: "Añadir a la lista de lectura", fr: "Ajouter à la liste de lecture", de: "Zur Leseliste hinzufügen", it: "Aggiungi alla lista di lettura", pt: "Adicionar à lista de leitura", ja: "リーディングリストに追加", zh: "添加到阅读列表" },
    "Remove from list": { es: "Quitar de la lista", fr: "Retirer de la liste", de: "Aus der Liste entfernen", it: "Rimuovi dalla lista", pt: "Remover da lista", ja: "リストから削除", zh: "从列表中移除" },
    "No description available.": { es: "Sin descripción disponible.", fr: "Aucune description disponible.", de: "Keine Beschreibung verfügbar.", it: "Nessuna descrizione disponibile.", pt: "Nenhuma descrição disponível.", ja: "説明はありません。", zh: "暂无描述。" },
    "Customize start page": { es: "Personalizar página de inicio", fr: "Personnaliser la page d’accueil", de: "Startseite anpassen", it: "Personalizza pagina iniziale", pt: "Personalizar página inicial", ja: "スタートページをカスタマイズ", zh: "自定义起始页" },
    "Remove favorite": { es: "Quitar favorito", fr: "Supprimer le favori", de: "Favorit entfernen", it: "Rimuovi preferito", pt: "Remover favorito", ja: "お気に入りを削除", zh: "移除收藏" },
    "Don't show again": { es: "No volver a mostrar", fr: "Ne plus afficher", de: "Nicht mehr anzeigen", it: "Non mostrare più", pt: "Não mostrar novamente", ja: "今後表示しない", zh: "不再显示" },
    "News": { es: "Noticias", fr: "Actualités", de: "Nachrichten", it: "Notizie", pt: "Notícias", ja: "ニュース", zh: "新闻" },
    "News settings": { es: "Ajustes de noticias", fr: "Réglages des actualités", de: "Nachrichten-Einstellungen", it: "Impostazioni notizie", pt: "Ajustes de notícias", ja: "ニュースの設定", zh: "新闻设置" },
    "Your feeds": { es: "Tus feeds", fr: "Vos flux", de: "Deine Feeds", it: "I tuoi feed", pt: "Seus feeds", ja: "あなたのフィード", zh: "你的订阅" },
    "All your feeds are hidden. Turn one on in the Customize panel.": { es: "Todos tus feeds están ocultos. Activa uno en el panel Personalizar.", fr: "Tous vos flux sont masqués. Activez-en un dans le panneau Personnaliser.", de: "Alle Feeds sind ausgeblendet. Aktiviere einen im Anpassen-Bereich.", it: "Tutti i feed sono nascosti. Attivane uno nel pannello Personalizza.", pt: "Todos os feeds estão ocultos. Ative um no painel Personalizar.", ja: "すべてのフィードが非表示です。カスタマイズパネルでオンにしてください。", zh: "所有订阅源均已隐藏。请在自定义面板中开启一个。", ru: "Все ленты скрыты. Включите одну в панели настройки." },
    "No feeds yet. Subscribe in Seafari's Feeds reader and they will show up here.": { es: "Aún no hay feeds. Suscríbete en el lector de Feeds de Seafari y aparecerán aquí.", fr: "Aucun flux pour l’instant. Abonnez-vous dans le lecteur de flux de Seafari et ils apparaîtront ici.", de: "Noch keine Feeds. Abonniere im Feeds-Reader von Seafari und sie erscheinen hier.", it: "Ancora nessun feed. Iscriviti nel lettore di feed di Seafari e compariranno qui.", pt: "Ainda não há feeds. Assine no leitor de feeds do Seafari e eles aparecerão aqui.", ja: "フィードはまだありません。Seafari のフィードリーダーで登録するとここに表示されます。", zh: "还没有订阅。在 Seafari 的订阅阅读器中订阅后会显示在这里。" },
    "Country": { es: "País", fr: "Pays", de: "Land", it: "Paese", pt: "País", ja: "国", zh: "国家/地区" },
    "Sources": { es: "Fuentes", fr: "Sources", de: "Quellen", it: "Fonti", pt: "Fontes", ja: "ソース", zh: "来源" },
    "Automatic": { es: "Automático", fr: "Automatique", de: "Automatisch", it: "Automatico", pt: "Automático", ja: "自動", zh: "自动" },
    "That is not a valid feed address.": { es: "Esa no es una dirección de feed válida.", fr: "Ce n’est pas une adresse de flux valide.", de: "Das ist keine gültige Feed-Adresse.", it: "Questo non è un indirizzo di feed valido.", pt: "Esse não é um endereço de feed válido.", ja: "有効なフィードのアドレスではありません。", zh: "这不是有效的订阅地址。" },
    "Restore default sources": { es: "Restaurar fuentes por defecto", fr: "Rétablir les sources par défaut", de: "Standardquellen wiederherstellen", it: "Ripristina le fonti predefinite", pt: "Restaurar fontes padrão", ja: "既定のソースに戻す", zh: "恢复默认来源" },
    "New wallpaper every time": { es: "Fondo nuevo cada vez", fr: "Nouveau fond d’écran à chaque fois", de: "Jedes Mal ein neuer Hintergrund", it: "Nuovo sfondo ogni volta", pt: "Novo papel de parede a cada vez", ja: "開くたびに新しい壁紙", zh: "每次打开使用新壁纸" },
    "A different free photo each time you open a tab": { es: "Una foto libre distinta cada vez que abres una pestaña", fr: "Une photo libre différente à chaque ouverture d’onglet", de: "Bei jedem neuen Tab ein anderes freies Foto", it: "Una foto libera diversa a ogni nuova scheda", pt: "Uma foto livre diferente cada vez que abre uma aba", ja: "タブを開くたびに別のフリー写真を表示", zh: "每次打开标签页都使用不同的免费照片" },
    "Lorem Picsum (random photos)": { es: "Lorem Picsum (fotos aleatorias)", fr: "Lorem Picsum (photos aléatoires)", de: "Lorem Picsum (zufällige Fotos)", it: "Lorem Picsum (foto casuali)", pt: "Lorem Picsum (fotos aleatórias)", ja: "Lorem Picsum (ランダム写真)", zh: "Lorem Picsum (随机照片)" },
    "Wallhaven (random landscapes)": { es: "Wallhaven (paisajes aleatorios)", fr: "Wallhaven (paysages aléatoires)", de: "Wallhaven (zufällige Landschaften)", it: "Wallhaven (paesaggi casuali)", pt: "Wallhaven (paisagens aleatórias)", ja: "Wallhaven (ランダムな風景)", zh: "Wallhaven (随机风景)" },
    "Bing (recent daily photos)": { es: "Bing (fotos diarias recientes)", fr: "Bing (photos du jour récentes)", de: "Bing (aktuelle Tagesfotos)", it: "Bing (foto del giorno recenti)", pt: "Bing (fotos diárias recentes)", ja: "Bing (最近の日替わり写真)", zh: "Bing (近期每日图片)" },
    "Loading more…": { es: "Cargando más…", fr: "Chargement…", de: "Lädt weitere…", it: "Caricamento…", pt: "Carregando mais…", ja: "さらに読み込み中…", zh: "正在加载更多…" }
  };

  // English: Strings the page used to carry in Spanish, mapped to the same keys.
  // Español: Textos que la página llevaba en español, ligados a las mismas claves.
  var ALIASES = {
    "Personalizar start page": "Customize start page",
    "Eliminar favorito": "Remove favorite",
    "No volver a mostrar": "Don't show again"
  };

  var SUPPORTED = ["en", "es", "fr", "de", "it", "pt", "ja", "zh"];

  function pageLanguage() {
    var tag = "";
    try { tag = navigator.language || ""; } catch (e) {}
    if (!tag) {
      try { tag = browser.i18n.getUILanguage() || ""; } catch (e) {}
    }
    var base = (tag.split("-")[0] || "en").toLowerCase();
    return SUPPORTED.indexOf(base) !== -1 ? base : "en";
  }

  var LANG = pageLanguage();
  try { document.documentElement.lang = LANG; } catch (e) {}

  // English: t("text") returns the translation, or the text when there is none.
  // Español: t("texto") devuelve la traducción, o el propio texto si no existe.
  function t(text) {
    var key = ALIASES[text] || text;
    var entry = STRINGS[key];
    if (LANG === "en") return key;
    return (entry && entry[LANG]) || key;
  }

  function translateNode(node) {
    if (node.nodeType === 3) {
      var raw = node.nodeValue;
      var trimmed = raw.trim();
      if (!trimmed) return;
      var out = t(trimmed);
      if (out !== trimmed) node.nodeValue = raw.replace(trimmed, out);
      return;
    }
    if (node.nodeType !== 1) return;
    var tag = node.tagName;
    if (tag === "SCRIPT" || tag === "STYLE") return;
    ["title", "aria-label"].forEach(function (attr) {
      var value = node.getAttribute(attr);
      if (value) {
        var out = t(value);
        if (out !== value) node.setAttribute(attr, out);
      }
    });
    for (var child = node.firstChild; child; child = child.nextSibling) {
      translateNode(child);
    }
  }

  function start() {
    translateNode(document.body);
    // English: Cards are drawn after load; translate whatever is added.
    // Español: Las tarjetas se dibujan después de cargar; traducir lo añadido.
    new MutationObserver(function (mutations) {
      mutations.forEach(function (m) {
        m.addedNodes.forEach(translateNode);
        if (m.type === "characterData") translateNode(m.target);
      });
    }).observe(document.body, { childList: true, subtree: true, characterData: true });
  }

  window.seafariT = t;
  window.seafariLang = LANG;
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", start);
  } else {
    start();
  }
})();
