// Lleva las páginas de una sección maquetada con la app (la galerada) al .indd del número
// (llevar_al_numero.py, Acta Estrabológica). Argumentos: ["ver" | "aplicar", datos.json] con
//   datos = {galerada, numero (rutas), seccion (título de la sección en su portadilla:
//            «Comentarios a la literatura»), preparar: {inicio, seccion, variables} (foliación
//            y variables del número, como preparar_numero.jsx)}
// En el número, la sección es la de InDesign cuya primera página lleva ese título en un párrafo
// de estilo «…Seccion»; sus páginas (las del número anterior) se cambian por las de la galerada.
// Las páginas se duplican de una vez (InDesign corta el texto enlazado por pliegos: se vuelven a
// enlazar las columnas en orden) y las páginas interiores llevan la cornisa de la sección como
// marco suelto, como en la revista (en la galerada va en la maestra). Con «aplicar», todo en un
// paso de deshacer sobre el número abierto (o se abre, visible), sin guardar.

var ARGS = arguments;

function leerJSON(ruta) {
    var f = File(ruta);
    f.encoding = "UTF-8";
    f.open("r");
    var t = f.read();
    f.close();
    return eval("(" + t + ")");
}

function abierto(ruta) {
    for (var i = 0; i < app.documents.length; i++)
        try { if (app.documents[i].fullName.fsName == File(ruta).fsName) return app.documents[i]; } catch (e) {}
    return null;
}

function abrir(ruta, visible) {
    app.scriptPreferences.userInteractionLevel = UserInteractionLevels.NEVER_INTERACT;
    try { return app.open(File(ruta), visible); }
    finally { app.scriptPreferences.userInteractionLevel = UserInteractionLevels.INTERACT_WITH_ALL; }
}

function secciones(d) {
    var s = d.sections.everyItem().getElements();
    s.sort(function (a, b) { return a.pageStart.documentOffset - b.pageStart.documentOffset; });
    return s;
}

// ¿Lleva la página el título de la sección (párrafo de estilo «…Seccion»)?
function esPortadilla(p, titulo) {
    var re = new RegExp("^\\s*" + titulo.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "i");
    for (var j = 0; j < p.textFrames.length; j++) {
        var ps = p.textFrames[j].paragraphs;
        for (var k = 0; k < ps.length && k < 3; k++)
            if (/Seccion$/.test(ps[k].appliedParagraphStyle.name) && re.test(ps[k].contents)) return true;
    }
    return false;
}

// Primer marco de la historia principal de una página (el de columnas: enlazado)
function historiaPrincipal(p) {
    for (var j = 0; j < p.textFrames.length; j++)
        if (p.textFrames[j].nextTextFrame || p.textFrames[j].previousTextFrame) return p.textFrames[j].parentStory;
    return null;
}

function dudasEn(d) {
    var n = 0;
    for (var i = 0; i < d.conditions.length; i++) {
        if (d.conditions[i].name.indexOf("Duda") != 0) continue;
        app.findTextPreferences = NothingEnum.NOTHING;
        app.findTextPreferences.appliedConditions = [d.conditions[i]];
        n += d.findText().length;
        app.findTextPreferences = NothingEnum.NOTHING;
    }
    return n;
}

(function () {
    if (app.modalState) return "ERROR: InDesign tiene un cuadro de diálogo abierto";
    var modo = ARGS[0], datos = leerJSON(ARGS[1]);
    var g = abierto(datos.galerada), cerrarG = !g;
    if (!g) g = abrir(datos.galerada, false);
    var n = abierto(datos.numero), cerrarN = false;
    if (!n) { n = abrir(datos.numero, modo == "aplicar"); cerrarN = modo != "aplicar"; }
    var o = [];
    try {
        app.scriptPreferences.measurementUnit = MeasurementUnits.MILLIMETERS;
        // ---- foliación y variables del número -----------------------------------------
        var pr = datos.preparar, ss = secciones(n), sc = ss[pr.seccion - 1], cambiosNum = [];
        var cambiaInicio = sc && (sc.continueNumbering ? sc.pageStart.name != String(pr.inicio) : sc.pageNumberStart != pr.inicio);
        if (cambiaInicio) cambiosNum.push("Primera página del contenido: «" + sc.pageStart.name + "» → «" + pr.inicio + "»");
        for (var nombre in pr.variables) {
            var v = n.textVariables.itemByName(nombre);
            if (v.isValid && v.variableType == VariableTypes.CUSTOM_TEXT_TYPE && v.variableOptions.contents != pr.variables[nombre])
                cambiosNum.push("Variable «" + nombre + "»: «" + v.variableOptions.contents + "» → «" + pr.variables[nombre] + "»");
        }
        // ---- la sección en el número -----------------------------------------------------
        var ini = -1, fin = -1;
        for (var k = 0; k < ss.length; k++)
            if (esPortadilla(ss[k].pageStart, datos.seccion)) {
                ini = ss[k].pageStart.documentOffset;
                fin = (k + 1 < ss.length ? ss[k + 1].pageStart.documentOffset : n.pages.length) - 1;
            }
        if (ini < 0) return "ERROR: en «" + n.name + "» no encuentro la sección «" + datos.seccion + "» (una página que empiece una sección con ese título)";
        var pIni = n.pages[ini];
        var anterior = ini > 0 ? n.pages[ini - 1].id : null;    // las nuevas van detrás de esta página
        if (!esPortadilla(g.pages[0], datos.seccion))
            return "ERROR: la primera página de «" + g.name + "» no es la portadilla de «" + datos.seccion + "»";
        var viejas = [];
        for (var i = ini; i <= fin; i++) viejas.push(n.pages[i].id);
        var nDudas = dudasEn(g), queda = ss.length - 1 > 0 && fin < n.pages.length - 1;

        o.push("Número: «" + n.name + "»");
        if (cambiosNum.length) { o.push("Foliación y variables del número:"); for (var i = 0; i < cambiosNum.length; i++) o.push("  " + cambiosNum[i]); }
        else o.push("Foliación y variables del número: ya están bien");
        o.push("Sección «" + datos.seccion + "»: sus " + viejas.length + " páginas actuales (de la «" + pIni.name + "» a la «" + n.pages[fin].name +
               "») se cambian por las " + g.pages.length + " de «" + g.name + "»");
        if (nDudas) o.push("⚠ La galerada aún tiene " + nDudas + " dudas marcadas (texto condicional «Duda…»): pasarán al número");
        if (queda && (g.pages.length - viejas.length) % 2) o.push("⚠ Cambia en un número impar de páginas: las secciones de detrás pasan de par a impar");
        if (modo != "aplicar") return o.join("\n");

        // Medidas por pliego en los dos documentos (en las maquetas de la revista son por página:
        // la cornisa copiada caía en la página de al lado)
        var origenN = n.viewPreferences.rulerOrigin, origenG = g.viewPreferences.rulerOrigin;
        n.viewPreferences.rulerOrigin = RulerOrigin.SPREAD_ORIGIN;
        g.viewPreferences.rulerOrigin = RulerOrigin.SPREAD_ORIGIN;
        try {
        app.doScript(function () {
            if (cambiaInicio) { sc.continueNumbering = false; sc.pageNumberStart = pr.inicio; }
            for (var nombre in pr.variables) {
                var v = n.textVariables.itemByName(nombre);
                if (v.isValid && v.variableType == VariableTypes.CUSTOM_TEXT_TYPE) v.variableOptions.contents = pr.variables[nombre];
            }
            // Detrás del pliego de la página anterior a la sección (cambiar la foliación puede
            // haber cambiado los pliegos: la sección ya no tiene por qué empezar uno). Si ese
            // pliego también tiene la primera página de la sección, da igual: las viejas se quitan.
            // Delante del pliego siguiente: «detrás de» uno coloca cada pliego justo detrás de la
            // referencia y quedarían al revés.
            var todos = g.spreads.itemByRange(g.spreads[0], g.spreads[g.spreads.length - 1]);
            var sig = anterior ? n.pages.itemByID(anterior).parent.index + 1 : 0;
            if (sig < n.spreads.length) todos.duplicate(LocationOptions.BEFORE, n.spreads[sig]);
            else todos.duplicate(LocationOptions.AT_END, n);
            for (var i = viejas.length - 1; i >= 0; i--) n.pages.itemByID(viejas[i]).remove();
            // Las páginas, otra vez en pliegos de dos (al insertar y quitar quedan pliegos sueltos):
            // solo desde la sección; los de delante (portada…) se quedan como estén
            var desdeS = anterior ? n.pages.itemByID(anterior).parent.index : 0;
            for (var i = desdeS; i < n.spreads.length; i++) try { n.spreads[i].allowPageShuffle = true; } catch (e) {}
            var nuevas = [], desde = anterior ? n.pages.itemByID(anterior).documentOffset + 1 : 0;
            for (var i = desde; i < desde + g.pages.length; i++) nuevas.push(n.pages[i].getElements()[0]);
            // Columnas de la historia principal, en orden, otra vez enlazadas
            var gh = historiaPrincipal(g.pages[0]), alto = 0;
            if (gh) { var b0 = gh.textContainers[0].geometricBounds; alto = (b0[2] - b0[0]) * 0.5; }
            var cols = [];
            for (var i = 0; i < nuevas.length; i++) {
                var c = [];
                for (var j = 0; j < nuevas[i].textFrames.length; j++) {
                    var f = nuevas[i].textFrames[j], b = f.geometricBounds;
                    if (b[2] - b[0] >= alto) c.push(f);      // las columnas: marcos altos
                }
                c.sort(function (a, b) { return a.geometricBounds[1] - b.geometricBounds[1]; });
                cols = cols.concat(c);
            }
            for (var i = 1; i < cols.length; i++) {
                if (cols[i].previousTextFrame) continue;
                var ult = cols[i - 1];
                while (ult.nextTextFrame) ult = ult.nextTextFrame;
                if (ult.parentStory.id != cols[i].parentStory.id) ult.nextTextFrame = cols[i];
            }
            // Cornisa de la sección en las páginas interiores (de la maestra de la galerada)
            var mg = g.pages.length > 1 ? g.pages[1].appliedMaster : null;
            if (mg) {
                for (var i = 1; i < nuevas.length; i++) {
                    var p = nuevas[i], izq = p.side == PageSideOptions.LEFT_HAND;
                    var mp = mg.pages[izq ? 0 : mg.pages.length - 1], mb = mp.bounds, pb = p.bounds;
                    for (var j = 0; j < mp.textFrames.length; j++) {
                        var f = mp.textFrames[j];
                        if (!new RegExp("^\\s*" + datos.seccion, "i").test(f.contents)) continue;
                        var gb = f.geometricBounds, dup = f.duplicate(p);
                        dup.geometricBounds = [gb[0] - mb[0] + pb[0], gb[1] - mb[1] + pb[1], gb[2] - mb[0] + pb[0], gb[3] - mb[1] + pb[1]];
                    }
                }
            }
        }, ScriptLanguage.JAVASCRIPT, [], UndoModes.ENTIRE_SCRIPT, "Llevar «" + datos.seccion + "» al número");
        } finally {
            try { n.viewPreferences.rulerOrigin = origenN; } catch (e) {}
            try { g.viewPreferences.rulerOrigin = origenG; } catch (e) {}
        }

        var h = historiaPrincipal(n.pages[ini]), gh2 = historiaPrincipal(g.pages[0]);
        var igual = h && gh2 && String(h.contents) == String(gh2.contents);
        o.push("Hecho: la sección va de la «" + n.pages[ini].name + "» a la «" + n.pages[ini + g.pages.length - 1].name + "»; el número, de la «" +
               n.pages[0].name + "» a la «" + n.pages[n.pages.length - 1].name + "».");
        o.push(igual ? "Texto comprobado: igual que en la galerada (" + h.paragraphs.length + " párrafos, enlazado en " + h.textContainers.length + " marcos)."
                     : "⚠ El texto no ha quedado igual que en la galerada: revísalo (Cmd+Z lo deshace todo)");
        if (h && h.textContainers[h.textContainers.length - 1].overflows) o.push("⚠ Sobra texto al final de la sección");
        o.push("Sin guardar: revisa el número y guárdalo (un Cmd+Z lo deshace todo).");
    } finally {
        app.scriptPreferences.measurementUnit = AutoEnum.AUTO_VALUE;
        if (cerrarN) n.close(SaveOptions.NO);
        if (cerrarG) g.close(SaveOptions.NO);
    }
    return o.join("\n");
})();
