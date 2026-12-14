/* English: Frame script. It runs in the content process and gives the new tab
   page the blocker numbers that only the browser chrome can read.
   Español: Frame script. Se ejecuta en el proceso de contenido y da a la nueva
   pestaña los números del bloqueador, que solo el chrome del navegador puede leer. */
(function (scope) {
  try {
    // English: A frame script has no "window"; its globals live on "this".
    // Español: Un frame script no tiene "window"; sus globales viven en "this".
    if (scope.__seafariContentBridge) {
      return;
    }
    scope.__seafariContentBridge = true;
    try { sendAsyncMessage("Seafari:FrameAlive", { href: "loaded", text: "loaded" }); } catch (e) {}

    addMessageListener("Seafari:PrivacyStats", function (message) {
      try {
        var win = content;
        var href = (win && win.location && win.location.href) || "";
        try { sendAsyncMessage("Seafari:FrameAlive", { href: href, text: "msg" }); } catch (e) {}
        if (href.indexOf("newtab.html") === -1) {
          return;
        }
        var data = message.data || {};
        var doc = win.document;

        // English: Copy the plain values into the page and tell it to redraw.
        // Español: Copiar los valores a la página y pedirle que se redibuje.
        var plain = { totalBlocked: Number(data.totalBlocked) || 0,
                      bytesSaved: Number(data.bytesSaved) || 0,
                      feeds: [] };
        if (Array.isArray(data.feeds)) {
          data.feeds.forEach(function (f) {
            if (f && typeof f.url === "string") {
              plain.feeds.push({ title: String(f.title || ""), url: f.url });
            }
          });
        }
        try {
          win.realPrivacyStats = plain;
        } catch (e) {}
        if (!doc) {
          return;
        }
        // English: A JSON string crosses the process boundary safely.
        // Español: Una cadena JSON cruza el límite de proceso sin problemas.
        var event = doc.createEvent("CustomEvent");
        event.initCustomEvent("SeafariPrivacyReady", true, true, JSON.stringify(plain));
        doc.dispatchEvent(event);

      } catch (e) {}
    });

    // English: The new profile page announces the search engine its user picked.
    // Español: La página de perfil nuevo anuncia el buscador que eligió el usuario.
    addEventListener("SeafariSetEngine", function (ev) {
      try {
        sendAsyncMessage("Seafari:SetEngine", { engine: String(ev.detail || "") });
      } catch (e) {}
    }, true, true);

    // English: When the new tab page has loaded, ask the browser for the
    // numbers instead of waiting for the next broadcast.
    // Español: Al cargar la nueva pestaña, pedir los números al navegador en
    // lugar de esperar a la siguiente difusión.
    // English: The page can also ask by itself, so the order of loading does not
    // matter. Untrusted events are accepted on purpose: the page fires them.
    // Español: La página también puede pedirlos por sí misma, así el orden de
    // carga no importa. Se aceptan eventos no confiables a propósito: los lanza la página.
    addEventListener("SeafariRequestStats", function () {
      try {
        var h = (content && content.location && content.location.href) || "";
        if (h.indexOf("newtab.html") !== -1) {
          sendAsyncMessage("Seafari:RequestStats", {});
        }
      } catch (e) {}
    }, true, true);

    addEventListener("DOMContentLoaded", function () {
      try {
        var href = (content && content.location && content.location.href) || "";
        if (href.indexOf("newtab.html") !== -1) {
          sendAsyncMessage("Seafari:RequestStats", {});
        }
      } catch (e) {}
    }, true);
  } catch (e) {}
})(this);
