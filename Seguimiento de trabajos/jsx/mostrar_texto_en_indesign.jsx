// «Seguimiento de trabajos»: muestra en InDesign un trozo de texto de un .indd (p. ej. una referencia a otro
// capítulo pendiente de enlazar): abre el documento si no está abierto (con ventana, para trabajar en él),
// selecciona el texto y lo encaja en la ventana, para crear ahí el hipervínculo. No modifica el documento.
// No usa Buscar/Cambiar (no toca las preferencias de búsqueda del usuario).
// Argumentos: [ruta del .indd, texto, contexto (el texto con lo que lo rodea), página donde estaba].
// El texto se busca de nuevo (el documento puede haber cambiado desde la revisión): gana la aparición
// cuyo entorno coincide con el contexto; si no, la de la página; si no, la primera.
(function (ARGS) {
    var f = File(ARGS[0]), texto = String(ARGS[1]), contexto = String(ARGS[2]), pagina = String(ARGS[3]), d = null;
    function limpio(s) { return String(s).replace(/[\r\n\t]+/g, " "); }
    for (var i = 0; i < app.documents.length; i++) {
        try { if (app.documents[i].fullName.fsName == f.fsName) { d = app.documents[i]; break; } } catch (e) {}
    }
    if (!d) {
        if (!f.exists) return "No existe el documento";
        // Sin cuadros de diálogo al abrir (vínculos o fuentes que faltan): si no, el script se queda esperando
        var nivel0 = app.scriptPreferences.userInteractionLevel;
        app.scriptPreferences.userInteractionLevel = UserInteractionLevels.NEVER_INTERACT;
        try { d = app.open(f, true); } finally { app.scriptPreferences.userInteractionLevel = nivel0; }
    }
    // Historias, celdas de tabla y notas al pie de una lista de historias
    function contenedoresDe(historias) {
        var r = [];
        for (var s = 0; s < historias.length; s++) {
            r.push(historias[s]);
            try {
                for (var t = 0; t < historias[s].tables.length; t++) {
                    var cs = historias[s].tables[t].cells.everyItem().getElements();
                    for (var c = 0; c < cs.length; c++) r.push(cs[c].texts[0]);
                }
            } catch (e) {}
            try { for (var n = 0; n < historias[s].footnotes.length; n++) r.push(historias[s].footnotes[n].texts[0]); } catch (e) {}
        }
        return r;
    }
    var ctx = limpio(contexto), mejor = null, nivel = 0;
    function buscarEn(conts) {
        for (var k = 0; k < conts.length && nivel < 3; k++) {
            var cont = conts[k], todo;
            try { todo = String(cont.contents); } catch (e) { continue; }
            var desde = 0, at;
            while ((at = todo.indexOf(texto, desde)) >= 0) {
                desde = at + 1;
                var alrededor = limpio(todo.substr(Math.max(0, at - 45), texto.length + 90));
                var este = 1;
                if (alrededor == ctx) este = 3;
                else { try { if (cont.characters[at].parentTextFrames[0].parentPage.name == pagina) este = 2; } catch (e) {} }
                if (este > nivel) { nivel = este; mejor = { cont: cont, at: at }; }
                if (nivel == 3) break;
            }
        }
    }
    // Primero, las historias que pasan por la página donde estaba; si no aparece igual, todo el documento
    var enPagina = [], vistas = {};
    try {
        var pg = d.pages.itemByName(pagina);
        if (pg.isValid) {
            var its = pg.allPageItems;
            for (var q = 0; q < its.length; q++) {
                if (!(its[q] instanceof TextFrame)) continue;
                var st = its[q].parentStory;
                if (!vistas[st.id]) { vistas[st.id] = true; enPagina.push(st); }
            }
        }
    } catch (e) {}
    buscarEn(contenedoresDe(enPagina));
    if (nivel < 3) {
        var resto = [], ss = d.stories.everyItem().getElements();
        for (var s2 = 0; s2 < ss.length; s2++) if (!vistas[ss[s2].id]) resto.push(ss[s2]);
        buscarEn(contenedoresDe(resto));
    }
    if (!mejor) return "No encuentro «" + texto + "» en el documento (¿ha cambiado desde la revisión?)";
    var rango = mejor.cont.characters.itemByRange(mejor.at, mejor.at + texto.length - 1);
    app.activeDocument = d;
    try { d.layoutWindows[0].bringToFront(); } catch (e) {}   // su ventana, delante
    try {
        var marco = mejor.cont.characters[mejor.at].parentTextFrames[0];
        var sp = marco; while (sp && !(sp instanceof Spread) && !(sp instanceof MasterSpread)) sp = sp.parent;
        if (sp) app.activeWindow.activeSpread = sp;
    } catch (e) {}
    d.select(rango);
    try { app.menuActions.itemByID(118790).invoke(); } catch (e) {}   // Encajar selección en ventana
    try { app.activeWindow.zoomPercentage = Math.min(app.activeWindow.zoomPercentage, 400); } catch (e) {}
    return "ok";
})(arguments);
