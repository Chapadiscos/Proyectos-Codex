// Fase 2: monta un capítulo en una copia de la maqueta base a partir del manifiesto que
// prepara importar.py. Se llama con la ruta del manifiesto como argumento.
//
// Es una galerada: la portadilla y la maquetación fina se hacen a mano.
// - Texto: se coloca historia.icml (título y autores al principio) y se añaden páginas
//   con la maestra de interior hasta que no sobre texto.
// - Figuras, tablas e imágenes sin pie: en la mesa de trabajo, junto a la página donde se
//   citan por primera vez. Sus avisos, con la condición «Duda figura».

#target indesign

var ACCION_PIE_ESTATICO = 132651;   // Objeto > Pie de ilustración > Generar pie de ilustración estático
function accionPie() {
    var a = app.menuActions.itemByID(ACCION_PIE_ESTATICO);
    if (a.isValid) return a;
    var nombres = ["Generar pie de ilustración estático", "Generate Static Caption"];
    for (var i = 0; i < nombres.length; i++) { a = app.menuActions.itemByName(nombres[i]); if (a.isValid) return a; }
    return null;
}
var MANIFIESTO = (typeof arguments != "undefined" && arguments.length) ? arguments[0] : "";

function leerJSON(ruta) {
    var f = File(ruta);
    f.encoding = "UTF-8";
    f.open("r");
    var t = f.read();
    f.close();
    return eval("(" + t + ")");
}

// Colocar un ICML deja el artículo vinculado a InCopy y bloqueado: se desvincula para
// que sea texto normal de InDesign (editable y visible para Buscar/Cambiar).
function colocarICML(marco, ruta) {
    marco.place(File(ruta));
    var st = marco.parentStory;
    try { if (st.itemLink && st.itemLink.isValid) st.itemLink.unlink(); } catch (e) {}
    return st;
}

// Duda en una pieza de la mesa de trabajo: texto condicional y, si se pide, nota.
function marcarDuda(d, texto, motivo, nombre, conNota) {
    var c = d.conditions.itemByName(nombre);
    if (!c.isValid) c = d.conditions.add({ name: nombre, indicatorMethod: ConditionIndicatorMethod.USE_HIGHLIGHT, indicatorColor: UIColors.CYAN });
    try { texto.texts[0].appliedConditions = [c]; } catch (e) {}
    if (conNota) {
        try { texto.insertionPoints[0].notes.add().texts[0].contents = motivo; } catch (e) {}
    }
}

// Primer marco de la historia más larga de una página (el de las columnas).
function primerMarco(pagina) {
    var mejor = null;
    for (var i = 0; i < pagina.textFrames.length; i++) {
        var f = pagina.textFrames[i];
        if (f.label) continue;          // marcos con nombre de la maqueta: portadilla, cornisa…
        if (!f.previousTextFrame && (f.nextTextFrame || !mejor)) mejor = f;
    }
    return mejor;
}

// Marcos de la maqueta con nombre (etiqueta de script): «portadilla», «filiacion», «cornisa»
function marcosCon(contenedor, etiqueta) {
    var r = [], fs = contenedor.textFrames.everyItem().getElements();
    for (var i = 0; i < fs.length; i++) if (fs[i].label == etiqueta) r.push(fs[i]);
    return r;
}

// Texto de un ICML dentro de una celda (la de la tabla de la portadilla): se coloca en un marco
// provisional y se pasa a la celda, que queda solo con él.
function icmlEnCelda(d, pagina, celda, ruta) {
    var tmp = pagina.textFrames.add({ geometricBounds: [0, -300, 400, -100] });
    var st = colocarICML(tmp, ruta);
    celda.contents = "";
    st.texts[0].duplicate(LocationOptions.AT_BEGINNING, celda.insertionPoints[0]);
    tmp.remove();
    // sin el retorno del final
    var c = celda.characters;
    while (c.length && /^[\r\n]$/.test(c[c.length - 1].contents)) c[c.length - 1].remove();
}

// Avisos (como en Gráficos y Cuadros Excel BdE): «Aviso: …» lo que se aparta de lo del autor o pide
// mano; al final, la marca de dónde está en InDesign, para que la app lleve allí.
function marcaMarco(d, f) { try { return " ⟦marco:" + d.name + "|" + f.id + "⟧"; } catch (e) { return ""; } }

// Cornisa del artículo: 1.er párrafo los autores abreviados, 2.º el título (se conserva el formato)
// La última viñeta de cada lista lleva espacio después igual a su interlineado: el ICML trae la
// marca 0,0123 pt (icml.ESPACIO_INTERLINEADO), porque allí no se sabe el interlineado del estilo
function espacioInterlineado(historia) {
    var antes = app.scriptPreferences.measurementUnit, n = 0;
    app.scriptPreferences.measurementUnit = MeasurementUnits.POINTS;
    try {
        var ps = historia.paragraphs.everyItem().getElements();
        for (var i = 0; i < ps.length; i++) {
            var p = ps[i];
            if (Math.abs(p.spaceAfter - 0.0123) > 0.001) continue;
            var il = p.leading;
            if (il == Leading.AUTO || typeof il != "number") il = p.pointSize * p.autoLeading / 100;
            p.spaceAfter = il;
            n++;
        }
    } finally { app.scriptPreferences.measurementUnit = antes; }
    return n;
}

// Cabecera independiente y columnas separadas ([columnas] separadas, Información Oftalmológica):
// cada marco de varias columnas pasa a un marco por columna, enlazados; la cabecera de la noticia
// (párrafos que abarcan las columnas, arriba del marco) va a un marco propio que se ajusta a su
// alto, y el texto empieza a la misma distancia que antes. El filete del medianil, desde debajo de
// la cabecera. De atrás adelante, para encontrar cada cabecera antes de mover nada.
function separarColumnas(d, st, res) {
    var marcos = st.textContainers, nCab = 0, nCol = 0, piezas = [];
    function prefs(fr, tfp) {
        fr.textFramePreferences.properties = { textColumnCount: 1, insetSpacing: tfp.insetSpacing, firstBaselineOffset: tfp.firstBaselineOffset,
            minimumFirstBaselineOffset: tfp.minimumFirstBaselineOffset, verticalJustification: VerticalJustification.TOP_ALIGN };
    }
    for (var k = marcos.length - 1; k >= 0; k--) {
        var F = marcos[k];
        if (F.constructor.name != "TextFrame" || F.textFramePreferences.textColumnCount != 2) continue;
        var g = F.geometricBounds, pg = F.parentPage, tfp = F.textFramePreferences, gut = tfp.textColumnGutter;
        if (!pg) continue;
        var colW = (g[3] - g[1] - gut) / 2, props = { appliedObjectStyle: F.appliedObjectStyle };
        var ps = F.paragraphs.everyItem().getElements(), n = 0;
        // en el primer marco, las notas que haya delante de la cabecera («5 fotos con los pies
        // debajo») van con ella a su marco
        if (!F.previousTextFrame) while (n < ps.length && n < 4 && ps[n].spanColumnType != SpanColumnTypeOptions.SPAN_COLUMNS) n++;
        if (n && (n >= ps.length || ps[n].spanColumnType != SpanColumnTypeOptions.SPAN_COLUMNS)) n = 0;
        while (n < ps.length && ps[n].spanColumnType == SpanColumnTypeOptions.SPAN_COLUMNS && ps[n].insertionPoints[0].parentTextFrames[0].id == F.id) n++;
        if (n && ps[n - 1].spanColumnType != SpanColumnTypeOptions.SPAN_COLUMNS) n = 0;
        var yC = g[0], H = null;
        if (n && n < ps.length) {
            var ult = ps[n - 1], hueco = ps[n].lines[0].baseline - ult.lines[-1].baseline;
            H = pg.textFrames.add(props);
            H.geometricBounds = [g[0], g[1], g[0] + 60, g[3]];
            prefs(H, tfp);
            st.characters.itemByRange(ps[0].characters[0], ult.characters[-1]).move(LocationOptions.AT_BEGINNING, H.parentStory);
            var hs = H.parentStory;
            if (hs.characters[-1].contents == "\r") hs.characters[-1].remove();
            hs.paragraphs.everyItem().spanColumnType = SpanColumnTypeOptions.SINGLE_COLUMN;
            H.textFramePreferences.autoSizingReferencePoint = AutoSizingReferenceEnum.TOP_CENTER_POINT;
            H.textFramePreferences.autoSizingType = AutoSizingTypeEnum.HEIGHT_ONLY;
            yC = H.geometricBounds[2] + 3;
            nCab++;
        }
        F.textFramePreferences.textColumnCount = 1;
        F.geometricBounds = [yC, g[1], g[2], g[1] + colW];
        var C2 = pg.textFrames.add(props);
        C2.geometricBounds = [yC, g[1] + colW + gut, g[2], g[3]];
        prefs(C2, tfp);
        var sig = F.nextTextFrame;
        if (sig) F.nextTextFrame = NothingEnum.NOTHING;
        F.nextTextFrame = C2;
        if (sig) C2.nextTextFrame = sig;
        nCol++;
        piezas.unshift({ pg: pg, cab: H, cols: [F, C2], top: g[0], izq: g[1], der: g[3], bajo: g[2] });
        if (H) {     // misma distancia que antes entre la cabecera y la primera línea del texto
            try {
                var dlt = hueco - (F.lines[0].baseline - H.parentStory.lines[-1].baseline);
                yC += dlt;
                F.geometricBounds = [yC, g[1], g[2], g[1] + colW];
                C2.geometricBounds = [yC, g[1] + colW + gut, g[2], g[3]];
            } catch (e) {}
            var xm = g[1] + colW + gut / 2, ls = pg.graphicLines.everyItem().getElements();
            for (var i = 0; i < ls.length; i++) {
                var b = ls[i].geometricBounds;
                if (Math.abs(b[1] - b[3]) < 0.1 && Math.abs(b[1] - xm) < 1 && b[0] < yC + 5 && b[2] > yC) ls[i].geometricBounds = [yC, b[1], b[2], b[3]];
            }
        }
    }
    if (nCol) res.push("Columnas en marcos separados: " + nCol + " páginas; cabeceras en su marco: " + nCab);
    return piezas;
}

// Noticia sobre fondo de color ([fondo], Información Oftalmológica, usuario 2026-12-19; como Topcon
// en 2022 N.2 p.40): en cada página de la noticia, un rectángulo de margen a margen detrás de la
// cabecera y las columnas, del color del artículo al «tinte» % y con filete del mismo color. El
// texto entra «margen» mm desde el borde; donde la noticia termina, las dos columnas se equilibran
// y el fondo acaba bajo el texto (las fotos, desde la mesa: agrándalo si van dentro).
function fondoColor(d, piezas, f, res) {
    var col = d.swatches.itemByName(f.muestra);
    if (!col.isValid) { res.push("Aviso: fondo de color: no está la muestra «" + f.muestra + "» en el documento: maquetación normal"); return; }
    var mg = Number(f.margen) || 0, n = 0, equil = 0;
    for (var k = 0; k < piezas.length; k++) {
        var p = piezas[k], F = p.cols[0], C2 = p.cols[1], H = p.cab, st = F.parentStory;
        var y0 = F.geometricBounds[0], yC = y0 + mg;
        if (H) {
            var hb = H.geometricBounds, hueco = y0 - hb[2];
            H.geometricBounds = [hb[0] + mg, p.izq + mg, hb[2] + mg, p.der - mg];
            yC = H.geometricBounds[2] + hueco;
        }
        var fb = F.geometricBounds, cb = C2.geometricBounds, abajo = p.bajo - mg;
        F.geometricBounds = [yC, p.izq + mg, abajo, fb[3]];
        C2.geometricBounds = [yC, cb[1], abajo, p.der - mg];
        // ¿Termina aquí la noticia? (el último carácter en una de las dos columnas)
        function acaba() {
            var ip = st.insertionPoints[-1].parentTextFrames;
            return ip.length > 0 && (ip[0].id == F.id || ip[0].id == C2.id);
        }
        var y = abajo;
        if (acaba()) {
            var lo = yC + 5, hi = abajo;
            for (var it = 0; it < 14 && hi - lo > 0.3; it++) {
                var mid = (lo + hi) / 2;
                F.geometricBounds = [yC, p.izq + mg, mid, fb[3]];
                C2.geometricBounds = [yC, cb[1], mid, p.der - mg];
                if (acaba()) hi = mid; else lo = mid;
            }
            y = Math.min(abajo, hi + 0.5);
            F.geometricBounds = [yC, p.izq + mg, y, fb[3]];
            C2.geometricBounds = [yC, cb[1], y, p.der - mg];
            if (!acaba()) { y = abajo; F.geometricBounds = [yC, p.izq + mg, y, fb[3]]; C2.geometricBounds = [yC, cb[1], y, p.der - mg]; }
            else equil++;
        }
        // el filete del medianil, dentro del fondo
        var xm = (F.geometricBounds[3] + C2.geometricBounds[1]) / 2, ls = p.pg.graphicLines.everyItem().getElements();
        for (var i = 0; i < ls.length; i++) {
            var b = ls[i].geometricBounds;
            if (Math.abs(b[1] - b[3]) < 0.1 && Math.abs(b[1] - xm) < 1 && b[2] > yC) ls[i].geometricBounds = [yC, b[1], y, b[3]];
        }
        var r = p.pg.rectangles.add(F.itemLayer, LocationOptions.AT_END);
        r.geometricBounds = [p.top, p.izq, y + mg, p.der];
        try { r.appliedObjectStyle = d.objectStyles.itemByName("$ID/[None]"); } catch (e) {}
        r.fillColor = col; r.fillTint = Number(f.tinte);
        r.strokeColor = col; r.strokeTint = 100; r.strokeWeight = f.trazo + "pt";
        try { r.textWrapPreferences.textWrapMode = TextWrapModes.NONE; } catch (e) {}
        try { r.label = "fondo de color"; } catch (e) {}
        r.sendToBack();
        n++;
    }
    if (n) res.push("Fondo de color: " + f.muestra + " al " + f.tinte + " % con filete de " + String(f.trazo).replace(".", ",") + " pt (" + n + " página" + (n > 1 ? "s" : "") + ")" +
                    (equil ? "; columnas equilibradas y fondo hasta el final del texto (agrándalo si las fotos van dentro)" : ""));
    else res.push("Aviso: fondo de color: no he encontrado las columnas de la noticia: maquetación normal");
}

function rellenarCornisa(marco, lineas) {
    var ps = marco.parentStory.paragraphs;     // los de la historia: si los autores desbordan, el título no está en el marco
    for (var i = 0; i < lineas.length && i < ps.length; i++) {
        var p = ps[i], tx = String(p.contents), fin = tx.length - (/\r$/.test(tx) ? 1 : 0);
        if (fin > 0) p.characters.itemByRange(0, fin - 1).contents = lineas[i];
        else p.insertionPoints[0].contents = lineas[i];
        // Autores: sin dividir por guiones (la línea solo se parte tras una coma)
        if (i == 0) try { ps[0].hyphenation = false; } catch (e) {}
    }
    // Sin título (los autores ocupan las 3 líneas): fuera también su párrafo, para que no quede
    // una línea vacía debajo
    if (lineas.length > 1 && lineas[1] === "") {
        var st = marco.parentStory, ini = ps[0].characters[-1].index;
        if (String(ps[0].characters[-1].contents) == "\r")
            st.characters.itemByRange(ini, st.characters.length - 1).remove();
    }
}

function importar(m) {
    app.scriptPreferences.measurementUnit = MeasurementUnits.MILLIMETERS;
    var destino = File(m.destino);
    for (var i = 0; i < app.documents.length; i++) {
        if (app.documents[i].saved && app.documents[i].fullName.fsName == destino.fsName)
            return "ERROR: " + destino.name + " está abierto en InDesign. Ciérralo y vuelve a lanzar la importación.";
    }
    if (destino.exists) destino.remove();
    if (!File(m.maqueta).copy(destino)) return "ERROR: no se pudo copiar la maqueta a " + destino.fsName;

    // Visible desde el principio: los pies de ilustración nativos se generan con una orden
    // de menú, que necesita el documento activo y el marco seleccionado.
    var d = app.open(destino, true);
    var res = [];
    // Con el origen de las reglas «por página» (el de las maquetas de SEG) cada objeto se mide
    // desde su página: las figuras de la mesa caían corridas una página, encima del texto.
    var origen = d.viewPreferences.rulerOrigin;
    try {
        d.viewPreferences.rulerOrigin = RulerOrigin.SPREAD_ORIGIN;
        d.viewPreferences.horizontalMeasurementUnits = MeasurementUnits.MILLIMETERS;
        d.viewPreferences.verticalMeasurementUnits = MeasurementUnits.MILLIMETERS;

        // ---- número de capítulo ------------------------------------------------
        // Galerada: la portadilla se monta a mano desde la Biblioteca de la publicación.
        // Solo se pone el número (marcador de sección) para que la cornisa diga «Capítulo N».
        // Las páginas no se numeran aquí: numeración automática, la pone el libro.
        if (m.capitulo.numero) d.sections[0].marker = m.capitulo.numero;
        // Número de capítulo del documento (ladillos «12.1»): la maqueta base trae el de su
        // capítulo de muestra (SEG: 9). Solo con renumerar_figuras.
        if (m.capitulo.numero_documento) {
            try {
                d.chapterNumberPreferences.chapterNumberSource = ChapterNumberSources.USER_DEFINED;
                d.chapterNumberPreferences.chapterNumber = parseInt(m.capitulo.numero_documento, 10);
            } catch (e) {}
        }
        // Sección de la publicación (Acta Estrabológica): la lee «Llevar al número»
        if (m.seccion) d.insertLabel("seccion", m.seccion);
        d.sections[0].continueNumbering = true;
        var p1 = d.pages[0];

        // ---- portadilla del artículo (Acta Estrabológica) ------------------------
        // La cabecera (sección, títulos, autores, resumen…) en la tabla del marco «portadilla»;
        // las filiaciones en el marco «filiacion» (abajo); las columnas de la página, entre los dos.
        // La cornisa («cornisa»: autores abreviados y título), en todas las páginas.
        if (m.portadilla) {
            var marcoP = marcosCon(p1, "portadilla")[0], marcoF = marcosCon(p1, "filiacion")[0];
            // Por su id (getElements): las referencias por posición cambian al colocar texto
            var colsP = [], todos = p1.textFrames.everyItem().getElements();
            for (var i = 0; i < todos.length; i++) if (!todos[i].label) colsP.push(todos[i]);
            var abajo = null, arriba = colsP.length ? colsP[0].geometricBounds[2] : 0;
            if (marcoP && marcoP.parentStory.tables.length) {
                icmlEnCelda(d, p1, marcoP.parentStory.tables[0].cells[0], m.portadilla.icml);
                marcoP.recompose();
                abajo = marcoP.geometricBounds[2] + 10;
                res.push("Portadilla: cabecera del artículo en la tabla");
                if (m.portadilla.filete) {
                    // Filete negro bajo la cabecera: el borde de abajo de la celda (como en el Foro de 2026 N.1)
                    var celda = marcoP.parentStory.tables[0].cells[0];
                    celda.bottomEdgeStrokeWeight = m.portadilla.filete + "pt";
                    try { celda.bottomEdgeStrokeColor = d.swatches.itemByName("Black"); } catch (e) {}
                    try { celda.bottomEdgeStrokeType = d.strokeStyles.itemByName("$ID/Solid"); } catch (e) {}
                    celda.bottomEdgeStrokeTint = 100;
                    res.push("Portadilla: filete negro de " + String(m.portadilla.filete).replace(".", ",") + " pt bajo la cabecera");
                }
                if (marcoP.overflows || marcoP.parentStory.tables[0].cells[0].overflows)
                    res.push("Aviso: portadilla: la cabecera no cabe en la página (sobra texto en la tabla): ajústala a mano" + marcaMarco(d, marcoP));
            } else res.push("Aviso: portadilla: no encuentro en la maqueta el marco «portadilla» con su tabla: la cabecera no se ha puesto");
            if (marcoF && m.portadilla.filiacion) {
                colocarICML(marcoF, m.portadilla.filiacion);
                marcoF.recompose();
                arriba = marcoF.geometricBounds[0] - 5;
                res.push("Filiaciones: al pie de la portadilla");
            } else if (marcoF) marcoF.remove();
            if (abajo !== null && marcoF && marcoF.isValid && marcoP.geometricBounds[2] > marcoF.geometricBounds[0])
                res.push("Aviso: portadilla: la cabecera es tan larga que se monta sobre las filiaciones: ajústala a mano" + marcaMarco(d, marcoP));
            if (abajo !== null && arriba - abajo < 30) {
                // Sin sitio para el texto debajo de la cabecera: empieza en la página 2
                for (var i = 0; i < colsP.length; i++) colsP[i].remove();
                colsP = [];
                res.push("Aviso: portadilla: la cabecera ocupa casi toda la página; el texto empieza en la página 2 (ajústalo a mano)" + marcaMarco(d, marcoP));
            }
            for (var i = 0; i < colsP.length; i++) {
                var g = colsP[i].geometricBounds;
                colsP[i].geometricBounds = [abajo !== null ? abajo : g[0], g[1], arriba, g[3]];
            }
            // [portadilla] una_caja: las columnas de la portadilla, una sola caja con tantas
            // columnas como marcos (mismo medianil); las demás se quitan y el hilo sigue en la página 2
            if (m.portadilla.una_caja && colsP.length > 1) {
                colsP.sort(function (a, b) { return a.geometricBounds[1] - b.geometricBounds[1]; });
                var g0 = colsP[0].geometricBounds, g1 = colsP[1].geometricBounds, gn = colsP[colsP.length - 1].geometricBounds;
                var medianil = g1[1] - g0[3], n = colsP.length;
                for (var i = n - 1; i > 0; i--) colsP[i].remove();
                colsP = [colsP[0]];
                colsP[0].geometricBounds = [g0[0], g0[1], g0[2], gn[3]];
                colsP[0].textFramePreferences.textColumnCount = n;
                colsP[0].textFramePreferences.textColumnGutter = medianil;
                res.push("Portadilla: el texto, en una caja a " + n + " columnas");
            }
            // Autores (todos, abreviados) y título; si no cabe en el marco (3 líneas), se recorta el
            // título: primero se quita el subtítulo y luego palabras del final, con «…». Si los
            // autores solos ya ocupan las 3 líneas, va sin título (ni el abreviado).
            var lineas = [m.portadilla.cornisa.autores, m.portadilla.cornisa.titulo];
            var c0 = marcosCon(p1, "cornisa")[0];
            if (c0) {
                var completo = lineas[1];
                rellenarCornisa(c0, lineas);
                var cabe = function () { c0.recompose(); return !c0.overflows && c0.lines.length <= 3; };
                c0.recompose();
                var lineasAutores = c0.paragraphs[0].lines.length;
                if (lineasAutores >= 3 && completo) {
                    lineas[1] = "";
                    rellenarCornisa(c0, lineas);
                    res.push("Aviso: cornisa: los autores ocupan las 3 líneas: va sin el título «⟪" + completo + "⟫»" + marcaMarco(d, c0));
                    if (!cabe()) res.push("Aviso: cornisa: los autores solos no caben en 3 líneas: ajústala a mano en la primera y cópiala" + marcaMarco(d, c0));
                } else if (!cabe()) {
                    var corte = completo.search(/\.\s/);
                    if (corte > 0) { lineas[1] = completo.substring(0, corte); rellenarCornisa(c0, lineas); }
                    var pal = lineas[1].split(" ");
                    while (!cabe() && pal.length > 1) {
                        pal.pop();
                        lineas[1] = pal.join(" ").replace(/[\s,.;:–-]+$/, "") + "…";
                        rellenarCornisa(c0, lineas);
                    }
                    var quitado = lineas[1].replace(/…$/, "");
                    quitado = completo.substring(quitado.length).replace(/^[\s.]+/, "");
                    res.push((cabe() ? "Aviso: cornisa: título recortado para que quepa en 3 líneas: «" + lineas[1] + "» (sin «⟪" + quitado + "⟫»)"
                                     : "Aviso: cornisa: los autores solos no caben en 3 líneas: ajústala a mano en la primera y cópiala") + marcaMarco(d, c0));
                }
            }
            for (var pg = 0; pg < d.pages.length; pg++) {
                var cs = marcosCon(d.pages[pg], "cornisa");
                for (var i = 0; i < cs.length; i++) rellenarCornisa(cs[i], lineas);
            }
        }

        // ---- banda de la maestra (In memoriam de Información Oftalmológica) -----
        // Marcos «banda» de la maestra: las columnas de la maqueta empiezan debajo si hay banda
        // (al final, en cada página, la banda con su texto); sin banda se quitan.
        var bandas = [];
        for (var i = 0; i < d.masterSpreads.length; i++) {
            var its = d.masterSpreads[i].pageItems.everyItem().getElements();
            for (var j = 0; j < its.length; j++) if (its[j].label == "banda") bandas.push(its[j]);
        }
        if (bandas.length && m.banda) {
            var bajo = 0;
            for (var i = 0; i < bandas.length; i++) bajo = Math.max(bajo, bandas[i].geometricBounds[2]);
            for (var pg = 0; pg < d.pages.length; pg++) {
                var tf = d.pages[pg].textFrames.everyItem().getElements();
                for (var j = 0; j < tf.length; j++) {
                    var g = tf[j].geometricBounds;
                    if (!tf[j].label && g[0] < bajo + 8) tf[j].geometricBounds = [bajo + 8, g[1], g[2], g[3]];
                }
            }
        } else if (m.banda) res.push("Aviso: la maqueta no tiene marcos «banda» en la maestra: la banda «" + m.banda + "» no se ha colocado");

        // ---- texto -------------------------------------------------------------
        var plantilla = [];          // columnas de la página de interior, relativas a la página
        var estilosCol = [];         // y su estilo de objeto («Justificar vertical» en Acta)
        var columnasCol = [];        // y sus columnas (Información Oftalmológica: un marco a 2 columnas)
        var pInt = d.pages[1], bi = pInt.bounds;
        var cols = [];
        var fijos = [];              // marcos con nombre de la página de interior (la cornisa): se copian
        for (var i = 0; i < pInt.textFrames.length; i++) {
            if (pInt.textFrames[i].label) { fijos.push(pInt.textFrames[i]); continue; }
            cols.push(pInt.textFrames[i]);
        }
        cols.sort(function (a, b) { return a.geometricBounds[1] - b.geometricBounds[1]; });
        for (var i = 0; i < cols.length; i++) {
            var g = cols[i].geometricBounds;
            plantilla.push([g[0] - bi[0], g[1] - bi[1], g[2] - bi[0], g[3] - bi[1]]);
            estilosCol.push(cols[i].appliedObjectStyle);
            columnasCol.push([cols[i].textFramePreferences.textColumnCount, cols[i].textFramePreferences.textColumnGutter]);
        }
        var maestra = pInt.appliedMaster;

        var primero = primerMarco(p1) || primerMarco(d.pages[1]);
        var historia = colocarICML(primero, m.historia);
        espacioInterlineado(historia);
        // Cabecera de las noticias (antetítulo, título, entradilla…: [columnas] abarcan) sobre las
        // columnas del marco
        if (m.abarcan && m.abarcan.length) {
            var nAb = 0, psH = historia.paragraphs.everyItem().getElements();
            for (var i = 0; i < psH.length; i++) {
                var nom = psH[i].appliedParagraphStyle.name;
                for (var j = 0; j < m.abarcan.length; j++) if (nom == m.abarcan[j]) {
                    try { psH[i].spanColumnType = SpanColumnTypeOptions.SPAN_COLUMNS; psH[i].spanColumnMinSpaceAfter = 5; nAb++; } catch (e) {}
                    break;
                }
            }
            if (nAb) res.push("Cabeceras sobre las dos columnas: " + nAb + " párrafos");
            // Columnas separadas: cada noticia que empieza a mitad del texto, arriba de un marco
            // (salto de marco al final de la anterior), para darle luego su marco de cabecera
            if (m.columnas_separadas) {
                var nSalto = 0, primeraCab = true;     // la primera cabecera no (puede llevar notas delante)
                if (psH.length && psH[0].spanColumnType == SpanColumnTypeOptions.SPAN_COLUMNS) primeraCab = false;
                for (var i = 1; i < psH.length; i++) {
                    if (psH[i].spanColumnType != SpanColumnTypeOptions.SPAN_COLUMNS || psH[i - 1].spanColumnType == SpanColumnTypeOptions.SPAN_COLUMNS) continue;
                    if (primeraCab) { primeraCab = false; continue; }
                    var fin = psH[i - 1].characters[-1];
                    if (fin.contents == "\r") { fin.contents = SpecialCharacters.FRAME_BREAK; nSalto++; }
                }
                if (nSalto) res.push("Noticias que empiezan en página nueva: " + nSalto);
            }
        }
        // Sumario en su caja ([sumario] caja, Información Oftalmológica): los párrafos con el estilo
        // del sumario salen de la columna; se meten luego en copias de la caja de la Biblioteca que
        // la maqueta tiene en la mesa con esa etiqueta (sin la caja, se quedan en la columna)
        var cajaSumario = null, sumarios = [];
        if (m.sumario_caja) {
            var its0 = d.pageItems.everyItem().getElements();
            for (var i = 0; i < its0.length; i++) if (its0[i].label == m.sumario_caja.etiqueta && !its0[i].parentPage) {
                if (!cajaSumario) cajaSumario = its0[i]; else its0[i].remove();
            }
            if (cajaSumario && m.sumario_caja.estilo) {
                var psS = historia.paragraphs.everyItem().getElements();
                for (var i = psS.length - 1; i >= 0; i--) {
                    if (psS[i].appliedParagraphStyle.name != m.sumario_caja.estilo) continue;
                    var txS = String(psS[i].contents).replace(/[\r\u0003]+$/, "");
                    if (!/\S/.test(txS)) continue;
                    var antS = i > 0 ? String(psS[i - 1].contents).replace(/^\s+/, "").substr(0, 30) : "";
                    sumarios.unshift({ texto: txS, antes: antS });
                    if (i == psS.length - 1 && i > 0) {
                        // el último: también el retorno del anterior, que no quede un párrafo vacío
                        var ini = psS[i].index - 1;
                        historia.characters.itemByRange(ini, historia.characters.length - 1).remove();
                    } else psS[i].remove();
                }
            }
        }
        // Ofertas de empleo ([ofertas], Información Oftalmológica): cada una (de su puesto a la
        // siguiente) sale del texto a su caja, como en la revista (2026 N.4 p.33): una columna, fondo
        // y filete del color de la configuración. Se colocan luego en la mesa.
        var cajasOferta = [];
        if (m.ofertas && m.ofertas.titulo) {
            var esOf = {};
            for (var i = 0; i < m.ofertas.estilos.length; i++) if (m.ofertas.estilos[i]) esOf[m.ofertas.estilos[i]] = true;
            var psO = historia.paragraphs.everyItem().getElements(), grupos = [], actual = null;
            for (var i = 0; i < psO.length; i++) {
                var nmO = psO[i].appliedParagraphStyle.name;
                if (!esOf[nmO]) { actual = null; continue; }
                if (nmO == m.ofertas.titulo || !actual) { actual = { ini: psO[i].index, fin: 0 }; grupos.push(actual); }
                actual.fin = psO[i].index + psO[i].characters.length - 1;
            }
            var pliegoO = d.pages[0].parent, colO = null;
            try { colO = d.swatches.itemByName(m.ofertas.relleno); if (!colO.isValid) colO = null; } catch (e) {}
            if (grupos.length && !colO) res.push("Aviso: ofertas: no está la muestra «" + m.ofertas.relleno + "» en el documento: cajas sin color");
            for (var g = grupos.length - 1; g >= 0; g--) {
                var b0 = d.pages[0].bounds;
                var nf = pliegoO.textFrames.add({ geometricBounds: [b0[0], b0[1] - 20 - m.ofertas.ancho, b0[0] + 60, b0[1] - 20] });
                try {
                    if (colO) {
                        nf.fillColor = colO; nf.fillTint = m.ofertas.tinte;
                        nf.strokeColor = colO; nf.strokeTint = 100;
                    }
                    nf.strokeWeight = m.ofertas.trazo + "pt";
                    nf.textFramePreferences.insetSpacing = m.ofertas.sangrias;
                    nf.textFramePreferences.autoSizingReferencePoint = AutoSizingReferenceEnum.TOP_CENTER_POINT;
                    nf.textFramePreferences.autoSizingType = AutoSizingTypeEnum.HEIGHT_ONLY;
                } catch (e) {}
                historia.characters.itemByRange(grupos[g].ini, grupos[g].fin).move(LocationOptions.AT_BEGINNING, nf.parentStory);
                var stO = nf.parentStory;
                while (stO.characters.length && stO.characters[-1].contents == "\r") stO.characters[-1].remove();
                // un rótulo justo debajo del puesto («Se ofrece:»), sin su espacio de antes (el puesto ya lleva el suyo después)
                try { if (stO.paragraphs.length > 1 && stO.paragraphs[1].appliedParagraphStyle.name == m.ofertas.estilos[2]) stO.paragraphs[1].spaceBefore = 0; } catch (e) {}
                // correos y direcciones web, sin partir con guion (patrón simple, sin cuantificadores anidados)
                try {
                    app.findGrepPreferences = NothingEnum.NOTHING;
                    app.findGrepPreferences.findWhat = "\\S+@\\S+|https?://\\S+|www\\.\\S+";
                    var enl = stO.findGrep();
                    for (var k = 0; k < enl.length; k++) enl[k].noBreak = true;
                } catch (e) {}
                app.findGrepPreferences = NothingEnum.NOTHING;
                cajasOferta.unshift(nf);
            }
            // el retorno de delante de la primera oferta, si iban al final
            while (historia.characters.length && historia.characters[-1].contents == "\r") historia.characters[-1].remove();
        }
        // Cuadros de una noticia ([cuadros], Información Oftalmológica, usuario 2026-12-21: «CUADRO 1»
        // del Word, en la SOM los premios, las firmas y la Junta Directiva): cada uno (de su título
        // al siguiente) sale del texto a su caja, a todo el ancho de la mancha, con fondo del color
        // del artículo al tinte % y filete del mismo color; el título, en ese color. Se colocan
        // luego en la mesa, para montarlos a mano.
        var cajasCuadro = [];
        if (m.cuadros && m.cuadros.titulo) {
            var esCu = {};
            for (var i = 0; i < m.cuadros.estilos.length; i++) if (m.cuadros.estilos[i]) esCu[m.cuadros.estilos[i]] = true;
            var psC = historia.paragraphs.everyItem().getElements(), gruposC = [], actualC = null;
            for (var i = 0; i < psC.length; i++) {
                var nmC = psC[i].appliedParagraphStyle.name;
                if (!esCu[nmC]) { actualC = null; continue; }
                if (nmC == m.cuadros.titulo || !actualC) { actualC = { ini: psC[i].index, fin: 0 }; gruposC.push(actualC); }
                actualC.fin = psC[i].index + psC[i].characters.length - 1;
            }
            var pgC = d.pages[0], bC = pgC.bounds, mpC = pgC.marginPreferences;
            var anchoC = (bC[3] - bC[1]) - mpC.left - mpC.right, colC = null;
            try { colC = d.swatches.itemByName(m.cuadros.muestra); if (!colC.isValid) colC = null; } catch (e) {}
            if (gruposC.length && !colC) res.push("Aviso: cuadros: no está la muestra «" + m.cuadros.muestra + "» en el documento: cajas sin color");
            for (var g = gruposC.length - 1; g >= 0; g--) {
                var nc = pgC.parent.textFrames.add({ geometricBounds: [bC[0], bC[1] - 20 - anchoC, bC[0] + 60, bC[1] - 20] });
                try {
                    if (colC) {
                        nc.fillColor = colC; nc.fillTint = m.cuadros.tinte;
                        nc.strokeColor = colC; nc.strokeTint = 100;
                    }
                    nc.strokeWeight = m.cuadros.trazo + "pt";
                    nc.textFramePreferences.insetSpacing = m.cuadros.sangrias;
                    nc.textFramePreferences.autoSizingReferencePoint = AutoSizingReferenceEnum.TOP_CENTER_POINT;
                    nc.textFramePreferences.autoSizingType = AutoSizingTypeEnum.HEIGHT_ONLY;
                    nc.label = "cuadro";
                } catch (e) {}
                historia.characters.itemByRange(gruposC[g].ini, gruposC[g].fin).move(LocationOptions.AT_BEGINNING, nc.parentStory);
                var stC = nc.parentStory;
                while (stC.characters.length && stC.characters[-1].contents == "\r") stC.characters[-1].remove();
                try {
                    var p0 = stC.paragraphs[0];
                    p0.spaceBefore = 0;
                    if (colC && p0.appliedParagraphStyle.name == m.cuadros.titulo) p0.fillColor = colC;
                } catch (e) {}
                cajasCuadro.unshift(nc);
            }
            // retornos que quedan en el texto donde estaban los cuadros: fuera los párrafos vacíos dobles y el del final
            while (historia.characters.length && historia.characters[-1].contents == "\r") historia.characters[-1].remove();
        }
        var ultimo = historia.textContainers[historia.textContainers.length - 1];
        // Páginas que hagan falta al final para que quepa el texto (también después de acortar
        // columnas al colocar figuras y tablas en las páginas)
        function paginasHastaQueQuepa() {
        ultimo = historia.textContainers[historia.textContainers.length - 1];
        var vueltas = 0;
        while (ultimo.overflows && vueltas < 300) { anadirPagina(); vueltas++; }
        }
        // Una página más al final, con las columnas de la maqueta enlazadas a la última
        function anadirPagina() {
            ultimo = historia.textContainers[historia.textContainers.length - 1];
            var np = d.pages.add(LocationOptions.AT_END, { appliedMaster: maestra });
            var bn = np.bounds;
            for (var c = 0; c < fijos.length; c++) {
                var fg = fijos[c].geometricBounds, dup = fijos[c].duplicate(np);
                dup.geometricBounds = [fg[0] - bi[0] + bn[0], fg[1] - bi[1] + bn[1], fg[2] - bi[0] + bn[0], fg[3] - bi[1] + bn[1]];
            }
            for (var c = 0; c < plantilla.length; c++) {
                var t = plantilla[c];
                var nf = np.textFrames.add({ geometricBounds: [bn[0] + t[0], bn[1] + t[1], bn[0] + t[2], bn[1] + t[3]] });
                try { nf.appliedObjectStyle = estilosCol[c]; } catch (e) {}
                if (columnasCol[c][0] > 1) {
                    nf.textFramePreferences.textColumnCount = columnasCol[c][0];
                    nf.textFramePreferences.textColumnGutter = columnasCol[c][1];
                }
                ultimo.nextTextFrame = nf;
                ultimo = nf;
            }
        }
        paginasHastaQueQuepa();
        // Páginas sobrantes al final (si el texto ocupa menos que la maqueta): sin texto ni
        // figuras o tablas colocadas en ellas. La segunda (la de interior de la maqueta) se queda,
        // salvo en las publicaciones por páginas (Información Oftalmológica: las dos son iguales y
        // una noticia de una página no debe llevar otra vacía).
        function quitarPaginasSobrantes() {
            for (var i = d.pages.length - 1; i > (m.por_paginas ? 0 : 1); i--) {
                if (m.paginas_planillo && d.pages.length <= m.paginas_planillo) break;   // las del planillo se quedan
                var pg = d.pages[i], usada = false, its = pg.pageItems.everyItem().getElements();
                for (var j = 0; j < its.length && !usada; j++) {
                    var it = its[j];
                    if (it.label) continue;
                    if (it.constructor.name != "TextFrame" || it.characters.length) usada = true;
                }
                if (usada) break;
                pg.remove();
            }
            ultimo = historia.textContainers[historia.textContainers.length - 1];
        }
        quitarPaginasSobrantes();
        // Publicaciones por páginas: tantas como da el planillo (nombre de la carpeta del Word)
        function paginasDelPlanillo() {
            if (!m.paginas_planillo) return;
            var n0 = d.pages.length;
            while (d.pages.length < m.paginas_planillo) anadirPagina();
            if (d.pages.length > n0) res.push("Páginas del planillo: " + m.paginas_planillo + " (" + (d.pages.length - n0) + " añadida" + (d.pages.length - n0 > 1 ? "s" : "") + " para las fotos)");
            else if (d.pages.length > m.paginas_planillo) res.push("Aviso: el texto ocupa " + d.pages.length + " páginas y el planillo le da " + m.paginas_planillo);
        }
        paginasDelPlanillo();
        res.push("Páginas: " + d.pages.length);

        // ---- panelistas --------------------------------------------------------
        // Cabecera de una sección con la lista de sus autores (Comentarios a la literatura de
        // Acta Estrabológica: «Panelistas: ⇥Dra. … ↵Dr. …»): los nombres, los de los Word
        // importados, uno por línea detrás de la sangría «hasta aquí» o de los dos puntos.
        if (m.panelistas) {
            var puesto = false;
            for (var s = 0; s < d.stories.length && !puesto; s++) {
                if (d.stories[s].id == historia.id) continue;
                var pars = d.stories[s].paragraphs;
                for (var k = 0; k < pars.length && !puesto; k++) {
                    var q = pars[k];
                    if (q.appliedParagraphStyle.name != m.panelistas.estilo) continue;
                    var tx = String(q.contents), ini = tx.indexOf("\u0007");
                    if (ini < 0) ini = tx.indexOf(":");
                    var fin = tx.length - (/\r$/.test(tx) ? 1 : 0);
                    if (ini < 0 || fin <= ini + 1) continue;
                    q.characters.itemByRange(ini + 1, fin - 1).contents = m.panelistas.nombres.join("\n");
                    puesto = true;
                }
            }
            res.push(puesto ? "Panelistas: " + m.panelistas.nombres.length
                            : "Aviso: panelistas: no encuentro en la maqueta el párrafo «" + m.panelistas.estilo + "»: no se han puesto");
        }

        // ---- mesa de trabajo ---------------------------------------------------
        // Las piezas van en dos columnas junto a la página: la mesa solo se ensancha lo justo
        // para ellas (o para una tabla, que ocupa las dos); su altura no se toca.
        var SEP = 10, MARGEN = 15, anchoCol = m.figura.ancho;
        var mesa = d.pasteboardPreferences.pasteboardMargins;
        d.pasteboardPreferences.pasteboardMargins = [Math.max(mesa[0], MARGEN + Math.max(2 * anchoCol + SEP, m.tabla.ancho) + 25), mesa[1]];
        var huecos = {};             // altura ya ocupada en la mesa de cada página

        function paginaDeCita(regex) {
            app.findGrepPreferences = NothingEnum.NOTHING;
            app.findGrepPreferences.findWhat = regex;
            var r = historia.findGrep();
            app.findGrepPreferences = NothingEnum.NOTHING;
            for (var i = 0; i < r.length; i++) {
                try { var pf = r[i].parentTextFrames[0]; if (pf && pf.parentPage) return pf.parentPage; } catch (e) {}
            }
            return d.pages[d.pages.length - 1];
        }
        // Las piezas van en dos columnas junto a la página donde se citan (la columna 0 es la
        // más cercana a la página); una pieza más ancha que una columna ocupa las dos. Si ya
        // no cabe en la mesa de esa página, pasa a la otra página del pliego y después a las
        // siguientes: la mesa no se alarga.
        function columnas(pagina) {
            if (!huecos[pagina.id]) huecos[pagina.id] = [pagina.bounds[0], pagina.bounds[0]];
            return huecos[pagina.id];
        }
        function sitio(pagina, ancho, alto, forzar) {
            var b = pagina.bounds, izq = pagina.side == PageSideOptions.LEFT_HAND;
            var col = columnas(pagina), doble = ancho > anchoCol, k, y;
            if (doble) { k = 0; y = Math.max(col[0], col[1]); }
            else { k = col[1] < col[0] ? 1 : 0; y = col[k]; }
            if (!forzar && y + alto > b[2] + mesa[1]) return null;
            var x = izq ? b[1] - MARGEN - (doble ? ancho : anchoCol) - k * (anchoCol + SEP)
                        : b[3] + MARGEN + k * (anchoCol + SEP);
            return { y: y, x: x, pagina: pagina, cols: doble ? [0, 1] : [k] };
        }
        function candidatas(pagina) {
            var lista = [pagina], pl = pagina.parent.pages;
            for (var i = 0; i < pl.length; i++) if (pl[i].id != pagina.id) lista.push(pl[i]);
            for (var i = pagina.documentOffset + 1; i < d.pages.length; i++) if (d.pages[i].parent.id != pagina.parent.id) lista.push(d.pages[i]);
            for (var i = pagina.documentOffset - 1; i >= 0; i--) if (d.pages[i].parent.id != pagina.parent.id) lista.push(d.pages[i]);
            return lista;
        }
        // Lleva la pieza ya montada al primer sitio libre donde quepa entera.
        function acomodar(pieza, pagina, ancho) {
            var gb = pieza.geometricBounds, alto = gb[2] - gb[0], lista = candidatas(pagina), h = null;
            for (var i = 0; i < lista.length && !h; i++) h = sitio(lista[i], ancho, alto);
            if (!h) h = sitio(pagina, ancho, alto, true); // no cabe en ninguna: donde se cita, aunque se salga de la mesa
            if (h.pagina.parent.id != pieza.parent.id) pieza.move(h.pagina.parent);
            pieza.move([h.x, h.y]);
            for (var i = 0; i < h.cols.length; i++) columnas(h.pagina)[h.cols[i]] = h.y + alto + 8;
        }
        // Posición provisional para montar una pieza antes de acomodarla.
        function provisional(pagina) { var b = pagina.bounds; return { x: b[3] + MARGEN, y: b[0] }; }

        // ---- figuras y tablas en las páginas ([figuras] colocar = "pagina": Acta) ----------
        // Como en la revista: cada pieza arriba o abajo de una columna (o de la página, si va a
        // todo el ancho), lo más cerca de su primera cita: en su página, en la columna siguiente
        // o en la página siguiente, nunca antes de la página de la cita. Las columnas de texto
        // se acortan (sin ceñir el texto) y dejan «separacion» mm con la pieza. Se colocan en el
        // orden de las citas; lo que no encuentra sitio (o no se cita) va a la mesa, con aviso.
        var enPagina = m.figura.colocar == "pagina";
        var ANCHO_PAGINA = m.figura.ancho_pagina || 0;
        var SEPARA = m.figura.separacion || 9.5;
        var ALTO_MIN_IMAGEN = m.figura.alto_minimo_imagen || 30;     // a una columna, más baja: a todo el ancho
        var ALTO_MIN_TEXTO = m.figura.alto_minimo_texto || 25;       // lo que queda de columna, como poco
        var COLS_TABLA_COLUMNA = m.figura.columnas_tabla_estrecha || 3;
        var ANCHO_MIN_AL_LADO = m.figura.ancho_minimo_al_lado || 50;  // mm de texto junto a una pieza estrecha (una columna)
        var PAGINAS_DESPUES = 2;                                       // de la cita, como mucho
        var piezas = [];
        // Lo más alto que puede ser una pieza en una columna: que quede texto en ella
        function altoMaximo() { var t = plantilla[0]; return t ? (t[2] - t[0]) - SEPARA - ALTO_MIN_TEXTO : 1e9; }
        function apuntar(pieza, ancho, cita, pagina, avisos) {
            piezas.push({ pieza: pieza, ancho: ancho, re: cita.re, nombre: cita.nombre, pagina: pagina });
        }
        // Primera cita en el texto: {car, pagina (offset), col, y} o null
        function citaEn(re) {
            app.findGrepPreferences = NothingEnum.NOTHING;
            app.findGrepPreferences.findWhat = re;
            var r = historia.findGrep();
            app.findGrepPreferences = NothingEnum.NOTHING;
            for (var i = 0; i < r.length; i++) {
                try {
                    var f = r[i].parentTextFrames[0];
                    if (!f || !f.parentPage) continue;
                    return { indice: r[i].index, marco: f, pagina: f.parentPage.documentOffset, y: r[i].baseline };
                } catch (e) {}
            }
            return null;
        }
        // Columnas del texto principal en una página, de izquierda a derecha
        function columnasDe(pagina) {
            var c = [], tc = historia.textContainers;
            for (var i = 0; i < tc.length; i++) {
                try { if (tc[i].parentPage && tc[i].parentPage.id == pagina.id) c.push(tc[i]); } catch (e) {}
            }
            c.sort(function (a, b) { return a.geometricBounds[1] - b.geometricBounds[1]; });
            return c;
        }
        // Orden de lectura de un punto: página, columna y altura
        function lectura(pagina, col, y) { return (pagina * 10 + col) * 1000 + y; }
        // Huecos posibles para una pieza de «alto» y «ancho» en una página
        function huecosEn(pagina, ancho, alto) {
            var cols = columnasDe(pagina), res = [], pb = pagina.bounds;
            if (!cols.length) return res;
            var doble = ancho > m.figura.ancho + 1;
            if (doble) {
                if (cols.length < 2) return res;
                var arriba = -1e9, abajo = 1e9;
                for (var i = 0; i < cols.length; i++) { arriba = Math.max(arriba, cols[i].geometricBounds[0]); abajo = Math.min(abajo, cols[i].geometricBounds[2]); }
                var x = cols[0].geometricBounds[1];
                res.push({ pagina: pagina, cols: cols, x: x, y: arriba, lado: "arriba", orden: lectura(pagina.documentOffset, 0, arriba - pb[0]) });
                res.push({ pagina: pagina, cols: cols, x: x, y: abajo - alto, lado: "abajo", orden: lectura(pagina.documentOffset, cols.length - 1, abajo - pb[0]) });
            } else {
                for (var i = 0; i < cols.length; i++) {
                    var g = cols[i].geometricBounds;
                    res.push({ pagina: pagina, cols: [cols[i]], x: g[1], y: g[0], lado: "arriba", orden: lectura(pagina.documentOffset, i, g[0] - pb[0]) });
                    res.push({ pagina: pagina, cols: [cols[i]], x: g[1], y: g[2] - alto, lado: "abajo", orden: lectura(pagina.documentOffset, i, g[2] - pb[0]) });
                }
            }
            // Que quede texto suficiente en las columnas acortadas
            var buenos = [];
            for (var k = 0; k < res.length; k++) {
                var h = res[k], ok = true;
                // En la primera página, arriba van el título y la cabecera del capítulo: solo abajo
                if (h.lado == "arriba" && pagina.documentOffset == 0) ok = false;
                for (var i = 0; i < h.cols.length && ok; i++) {
                    var g = h.cols[i].geometricBounds;
                    var queda = h.lado == "arriba" ? g[2] - (h.y + alto + SEPARA) : (h.y - SEPARA) - g[0];
                    if (queda < ALTO_MIN_TEXTO) ok = false;
                }
                if (ok) buenos.push(h);
            }
            return buenos;
        }
        function colocarEnPaginas() {
            var lista = [];
            for (var i = 0; i < piezas.length; i++) {
                var c = citaEn(piezas[i].re);
                piezas[i].indice = c ? c.indice : 1e12;
                lista.push(piezas[i]);
            }
            lista.sort(function (a, b) { return a.indice - b.indice; });
            var enPag = 0, aMesa = [];
            for (var n = 0; n < lista.length; n++) {
                var pz = lista[n], cita = citaEn(pz.re);
                if (!cita) { acomodar(pz.pieza, pz.pagina, pz.ancho); aMesa.push(pz.nombre + " (no encuentro su cita)"); continue; }
                var gb = pz.pieza.geometricBounds, alto = gb[2] - gb[0];
                // Huecos de la página de la cita y de las siguientes (no en la portadilla)
                // Si la cita está en las últimas páginas, las siguientes, vacías (las que no se
                // usen se quitan al final)
                while (d.pages.length < cita.pagina + PAGINAS_DESPUES + 1) anadirPagina();
                var cand = [];
                for (var pg = cita.pagina; pg < Math.min(d.pages.length, cita.pagina + PAGINAS_DESPUES + 1); pg++) {
                    if (m.portadilla && pg == 0) continue;
                    cand = cand.concat(huecosEn(d.pages[pg], pz.ancho, alto));
                }
                var cols0 = columnasDe(d.pages[cita.pagina]), ci = 0;
                for (var i = 0; i < cols0.length; i++) if (cols0[i].id == cita.marco.id) ci = i;
                var oc = lectura(cita.pagina, ci, cita.y - d.pages[cita.pagina].bounds[0]);
                // Más cerca, mejor; lo que va antes de la cita cuenta el doble de lejos
                for (var i = 0; i < cand.length; i++) { var dd = cand[i].orden - oc; cand[i].dist = dd >= 0 ? dd : -2 * dd; }
                cand.sort(function (a, b) { return a.dist - b.dist; });
                var puesto = null;
                for (var i = 0; i < cand.length && !puesto; i++) {
                    var h = cand[i], antes = [];
                    for (var k = 0; k < h.cols.length; k++) antes.push(h.cols[k].geometricBounds);
                    if (h.pagina.parent.id != pz.pieza.parent.id) pz.pieza.move(h.pagina.parent);
                    pz.pieza.move([h.x, h.y]);
                    // A una sola columna, una pieza estrecha que deja sitio al lado: el texto la
                    // rodea (ceñido al marco), como en la revista GHHO; la columna no se acorta
                    var g0 = h.cols[0].geometricBounds;
                    var cenir = h.cols.length == 1 && (g0[3] - g0[1]) - pz.ancho - SEPARA >= ANCHO_MIN_AL_LADO;
                    if (cenir) {
                        pz.pieza.textWrapPreferences.textWrapMode = TextWrapModes.BOUNDING_BOX_TEXT_WRAP;
                        pz.pieza.textWrapPreferences.textWrapOffset = h.lado == "arriba" ? [0, 0, SEPARA, SEPARA] : [SEPARA, 0, 0, SEPARA];
                    }
                    for (var k = 0; k < h.cols.length && !cenir; k++) {
                        var g = h.cols[k].geometricBounds;
                        h.cols[k].geometricBounds = h.lado == "arriba" ? [h.y + alto + SEPARA, g[1], g[2], g[3]] : [g[0], g[1], h.y - SEPARA, g[3]];
                    }
                    historia.recompose();
                    paginasHastaQueQuepa();
                    // La cita no puede quedar en una página posterior a la pieza
                    var c2 = citaEn(pz.re);
                    if (c2 && c2.pagina <= h.pagina.documentOffset) puesto = h;
                    else {
                        if (cenir) pz.pieza.textWrapPreferences.textWrapMode = TextWrapModes.NONE;
                        for (var k = 0; k < h.cols.length; k++) h.cols[k].geometricBounds = antes[k];
                        historia.recompose();
                    }
                }
                if (puesto) {
                    enPag++;
                    if (puesto.pagina.documentOffset > cita.pagina + 1)
                        res.push("Aviso: " + pz.nombre + ": no cabía en su página ni en la siguiente; va en la «" + puesto.pagina.name + "»" + marcaMarco(d, pz.pieza));
                } else {
                    acomodar(pz.pieza, d.pages[Math.min(cita.pagina, d.pages.length - 1)], pz.ancho);
                    aMesa.push(pz.nombre + " (no cabe cerca de su cita)");
                }
            }
            res.push("Figuras y tablas en las páginas: " + enPag + (aMesa.length ? "" : " (todas)"));
            if (aMesa.length) res.push("Aviso: en la mesa de trabajo, para colocarlas a mano: " + aMesa.join(", "));
        }

        // Imágenes de una figura en una fila de «ancho» mm: cada una ocupa su parte, todas a
        // la misma altura (recortadas en proporción si hace falta) y separadas por un filete
        // blanco. La altura sale de la proporción real de la imagen, sin ajustes automáticos
        // (el estilo de objeto rellena el marco y FRAME_TO_CONTENT lo hacía crecer hacia arriba).
        function colocarImagenes(pliego, x0, y, ancho, archivos, avisos, montaje) {
            if (montaje) return colocarMontaje(pliego, x0, y, ancho, archivos, avisos, montaje);
            var n = archivos.length, w = ancho / n, rects = [], ratios = [];
            for (var i = 0; i < n; i++) {
                var caja = [y, x0 + i * w, y + w * 0.75, x0 + (i + 1) * w];
                var r = pliego.rectangles.add({ geometricBounds: caja });
                try { r.appliedObjectStyle = d.objectStyles.itemByName(m.figura.estilo_objeto); } catch (e) {}
                // [figuras] sin_trazo (Información Oftalmológica: las fotos van sin filete; en la
                // portada sí lo llevan, a mano): sin trazo ni relleno; si no, el marco cogía el
                // trazo por defecto del documento (0,5 pt negro)
                if (m.figura.sin_trazo) try {
                    r.strokeWeight = 0;
                    r.strokeColor = d.swatches.itemByName("None");
                    r.fillColor = d.swatches.itemByName("None");
                } catch (e) {}
                try { r.frameFittingOptions.autoFit = false; } catch (e) {}
                r.geometricBounds = caja;
                var ratio = 0.75;
                try {
                    var g = r.place(File(archivos[i]))[0];
                    var gb = g.geometricBounds;
                    ratio = (gb[2] - gb[0]) / (gb[3] - gb[1]);
                } catch (e) { avisos.push("No se pudo colocar " + File(archivos[i]).name + ": " + e); }
                rects.push(r);
                ratios.push(ratio);
            }
            var h = w * Math.min.apply(null, ratios);
            for (var i = 0; i < n; i++) {
                rects[i].geometricBounds = [y, x0 + i * w, y + h, x0 + (i + 1) * w];
                try {
                    rects[i].fit(n > 1 ? FitOptions.FILL_PROPORTIONALLY : FitOptions.PROPORTIONALLY);
                    rects[i].fit(FitOptions.CENTER_CONTENT);
                } catch (e) {}
            }
            var objetos = rects.slice(0);
            for (var i = 1; i < n; i++) {
                // Los puntos, después de crearla: con geometricBounds en add() algunos filetes
                // aparecían un ancho de página a la izquierda y el grupo invadía la página.
                var l = pliego.graphicLines.add();
                l.paths[0].entirePath = [[x0 + i * w, y], [x0 + i * w, y + h]];
                l.strokeWeight = m.figura.filete + "pt";
                try { l.strokeColor = d.swatches.itemByName("Paper"); } catch (e) {}
                objetos.push(l);
            }
            return { objetos: objetos, alto: h };
        }
        // Compuesta como el montaje del autor («5.7 edit.png», formatear/montaje.py): cada parte en
        // su panel (fracciones de la figura), con el trozo que se ve en el montaje (recorte, en
        // fracciones de la parte ya girada) y su giro; filetes blancos en las juntas.
        function colocarMontaje(pliego, x0, y, ancho, archivos, avisos, mt) {
            var alto = ancho / mt.proporcion, objetos = [], lineas = [];
            for (var i = 0; i < mt.paneles.length; i++) {
                var p = mt.paneles[i], c = p.caja;
                var caja = [y + c[1] * alto, x0 + c[0] * ancho, y + c[3] * alto, x0 + c[2] * ancho];
                var r = pliego.rectangles.add({ geometricBounds: caja });
                try { r.appliedObjectStyle = d.objectStyles.itemByName(m.figura.estilo_objeto); } catch (e) {}
                if (m.figura.sin_trazo) try {
                    r.strokeWeight = 0;
                    r.strokeColor = d.swatches.itemByName("None");
                    r.fillColor = d.swatches.itemByName("None");
                } catch (e) {}
                try { r.frameFittingOptions.autoFit = false; } catch (e) {}
                r.geometricBounds = caja;
                try {
                    var g = r.place(File(archivos[p.parte]))[0];
                    if (p.giro) g.absoluteRotationAngle = p.giro;
                    var gb = g.geometricBounds;
                    var anchoG = (caja[3] - caja[1]) / p.recorte[2];
                    var k = anchoG / (gb[3] - gb[1]);
                    g.horizontalScale = g.horizontalScale * k;
                    g.verticalScale = g.verticalScale * k;
                    gb = g.geometricBounds;
                    var altoG = gb[2] - gb[0];
                    g.move(undefined, [caja[1] - p.recorte[0] * anchoG - gb[1], caja[0] - p.recorte[1] * altoG - gb[0]]);
                } catch (e) { avisos.push("No se pudo colocar " + File(archivos[p.parte]).name + ": " + e); }
                objetos.push(r);
                // Juntas: el borde derecho y el de abajo de cada panel, si no son los de la figura
                if (c[2] < 0.999) lineas.push([[caja[3], caja[0]], [caja[3], caja[2]]]);
                if (c[3] < 0.999) lineas.push([[caja[1], caja[2]], [caja[3], caja[2]]]);
            }
            for (var i = 0; i < lineas.length; i++) {
                var l = pliego.graphicLines.add();
                l.paths[0].entirePath = lineas[i];
                l.strokeWeight = m.figura.filete + "pt";
                try { l.strokeColor = d.swatches.itemByName("Paper"); } catch (e) {}
                objetos.push(l);
            }
            return { objetos: objetos, alto: alto };
        }
        // Pie de ilustración nativo (Objeto > Pie de ilustración > Generar pie de ilustración
        // estático): lo coloca según la configuración de pie de ilustración de la maqueta (pegado
        // bajo la imagen, estilo Pie Figura) y lo agrupa con ella. Devuelve el marco del pie.
        function pieNativo(marco) {
            app.select(marco);
            try { accionPie().invoke(); } catch (e) {}
            app.select(NothingEnum.NOTHING);
            if (marco.parent.constructor.name == "Group" && marco.parent.textFrames.length)
                return marco.parent.textFrames[0];
            // Si InDesign no lo genera, un marco pegado bajo la imagen.
            var b = marco.geometricBounds;
            return marco.parent.textFrames.add({ geometricBounds: [b[2], b[1], b[2] + 10, b[3]] });
        }
        // Figura: imágenes + pie nativo, todo en un grupo. En las compuestas el pie se genera
        // con la primera imagen (todas tienen la misma altura) y se ensancha a toda la figura.
        function colocarFigura(pagina, archivos, pieICML, textoPie, avisos, cita, montaje) {
            var ancho = m.figura.ancho, h = provisional(pagina), pliego = pagina.parent;
            var im = colocarImagenes(pliego, h.x, h.y, ancho, archivos, avisos, montaje);
            if (cita && ANCHO_PAGINA && (im.alto < ALTO_MIN_IMAGEN || im.alto + 15 > altoMaximo())) {
                // A una columna quedaría demasiado baja (compuesta en fila, muy apaisada): a todo el ancho
                for (var i = im.objetos.length - 1; i >= 0; i--) im.objetos[i].remove();
                ancho = ANCHO_PAGINA;
                im = colocarImagenes(pliego, h.x, h.y, ancho, archivos, avisos, montaje);
            }
            if (cita && im.alto + 15 > altoMaximo()) {
                // Más alta que la página (con su pie y algo de texto): más estrecha, en proporción
                var ancho2 = Math.floor(ancho * (altoMaximo() - 15) / im.alto);
                // A una sola columna, que quepa texto al lado (el texto la rodea)
                if (!ANCHO_PAGINA) ancho2 = Math.min(ancho2, Math.floor(ancho - SEPARA - ANCHO_MIN_AL_LADO));
                for (var i = im.objetos.length - 1; i >= 0; i--) im.objetos[i].remove();
                avisos.push("reducida a " + ancho2 + " mm de ancho (a " + ancho + " no cabía de alto en la página)");
                ancho = ancho2;
                im = colocarImagenes(pliego, h.x, h.y, ancho, archivos, avisos, montaje);
            }
            var tf = pieNativo(im.objetos[0]);
            var tb = tf.geometricBounds;
            if (tf.parent.constructor.name == "Group") tf.parent.ungroup();
            // Bajo la figura entera (en un montaje la primera imagen puede no ser la de abajo)
            var bajo = h.y + im.alto + (tb[0] - im.objetos[0].geometricBounds[2]);
            tf.geometricBounds = [bajo, h.x, bajo + (tb[2] - tb[0]), h.x + ancho];
            tf.contents = "";
            if (pieICML) colocarICML(tf, pieICML);
            else tf.contents = textoPie;
            try {
                tf.textFramePreferences.autoSizingReferencePoint = AutoSizingReferenceEnum.TOP_CENTER_POINT;
                tf.textFramePreferences.autoSizingType = AutoSizingTypeEnum.HEIGHT_ONLY;
            } catch (e) {}
            if (avisos.length) marcarDuda(d, tf.parentStory, avisos.join(" · "), m.condicion_figuras, m.notas);
            // la «Foto N» de sus citas, después de la duda (que sustituye las condiciones)
            if (typeof condicionPie != "undefined" && condicionPie) try { tf.parentStory.texts[0].applyConditions([condicionPie], false); } catch (e) {}
            tf.recompose();
            var grupo = pliego.groups.add(im.objetos.concat([tf]));
            if (cita) return apuntar(grupo, ancho, cita, pagina, avisos);
            acomodar(grupo, pagina, ancho);
        }
        // Tabla (o pie suelto): marco de texto que crece hasta que no sobre texto.
        function colocarTabla(pagina, tablaICML, avisos, anchoMarco, conTitulo, cita) {
            var ancho = anchoMarco || m.tabla.ancho, h = provisional(pagina);
            var tf = pagina.parent.textFrames.add({ geometricBounds: [h.y, h.x, h.y + 20, h.x + ancho] });
            colocarICML(tf, tablaICML);
            var tablas = tf.parentStory.tables;
            for (var k = 0; k < tablas.length; k++) {
                var tbl = tablas[k];
                try { tbl.appliedTableStyle = d.tableStyles.itemByName(m.tabla.estilo); } catch (e) {}
                try { tbl.rows[0].rowType = RowTypes.HEADER_ROW; } catch (e) {}
                for (var c = 0; c < tbl.cells.length; c++) {
                    var celda = tbl.cells[c];
                    // Sin ternarios encadenados: ExtendScript evalúa mal «a ? x : b ? y : z» (las filas de
                    // cabecera salían con el estilo del pie).
                    var tipo = celda.parentRow.rowType, est = m.tabla.celda;
                    if (tipo == RowTypes.HEADER_ROW) est = m.tabla.celda_cabecera;
                    else if (tipo == RowTypes.FOOTER_ROW) est = m.tabla.celda_pie;
                    // El título de la tabla, en la primera fila («Encabezado»).
                    if (conTitulo && m.tabla.celda_titulo && celda.parentRow.index == 0) est = m.tabla.celda_titulo;
                    try { celda.appliedCellStyle = d.cellStyles.itemByName(est); } catch (e) {}
                }
            }
            if (cita && tablas.length && tablas[0].columns.length <= COLS_TABLA_COLUMNA && ancho > m.figura.ancho) {
                // Tabla estrecha (hasta 3 columnas): a una columna, como en la revista
                var f = m.figura.ancho / ancho;
                for (var c = 0; c < tablas[0].columns.length; c++) tablas[0].columns[c].width = tablas[0].columns[c].width * f;
                ancho = m.figura.ancho;
                var gc = tf.geometricBounds;
                tf.geometricBounds = [gc[0], gc[1], gc[2], gc[1] + ancho];
            }
            var gt = tf.geometricBounds, altoT = 20;
            while (tf.overflows && altoT < 600) { altoT += 10; tf.geometricBounds = [gt[0], gt[1], gt[0] + altoT, gt[3]]; }
            if (cita) {
                tf.fit(FitOptions.FRAME_TO_CONTENT);
                var gq = tf.geometricBounds;
                if (ancho < (m.tabla.ancho || ANCHO_PAGINA) && gq[2] - gq[0] > altoMaximo()) {
                    // A una columna no deja texto en ella: a todo el ancho
                    var f2 = (m.tabla.ancho || ANCHO_PAGINA) / ancho;
                    for (var c = 0; c < tablas[0].columns.length; c++) tablas[0].columns[c].width = tablas[0].columns[c].width * f2;
                    ancho = m.tabla.ancho || ANCHO_PAGINA;
                    tf.geometricBounds = [gq[0], gq[1], gq[0] + 600, gq[1] + ancho];
                    tf.fit(FitOptions.FRAME_TO_CONTENT);
                }
            }
            if (tf.overflows) avisos.push("La tabla no cabe en el marco");
            if (avisos.length) {
                // En una tabla la condición no se ve en la historia (queda en un tramo vacío tras
                // la tabla): va en la primera celda con texto.
                var marcado = tf.parentStory;
                if (tablas.length) {
                    for (var c = 0; c < tablas[0].cells.length; c++) {
                        if (tablas[0].cells[c].texts[0].length) { marcado = tablas[0].cells[c].texts[0]; break; }
                    }
                }
                marcarDuda(d, marcado, avisos.join(" · "), m.condicion_figuras, m.notas);
            }
            if (cita) return apuntar(tf, ancho, cita, pagina, avisos);
            acomodar(tf, pagina, ancho);
        }

        // Página de un párrafo por su comienzo (figuras sin número e imágenes sin pie).
        function paginaDeTexto(texto) {
            var pag = d.pages[d.pages.length - 1];
            if (!texto) return pag;
            app.findTextPreferences = NothingEnum.NOTHING;
            app.findTextPreferences.findWhat = texto.substr(0, 30);
            var r = historia.findText();
            app.findTextPreferences = NothingEnum.NOTHING;
            // Sin página (texto en un marco fuera de las páginas): la última, como si no se encontrara
            if (r.length && r[0].parentTextFrames.length && r[0].parentTextFrames[0].parentPage)
                pag = r[0].parentTextFrames[0].parentPage;
            return pag;
        }
        // GREP que encuentra un texto tal cual (los espacios, también los de no separación)
        function grepLiteral(texto) {
            return texto.replace(/[\\^$.|?*+()\[\]{}~]/g, "\\$&").replace(/\s+/g, "\\s");
        }
        function hayEnTexto(regex) {
            app.findGrepPreferences = NothingEnum.NOTHING;
            app.findGrepPreferences.findWhat = regex;
            var n = historia.findGrep().length;
            app.findGrepPreferences = NothingEnum.NOTHING;
            return n > 0;
        }
        // Citas de cada foto por su pie ([figuras] citas_por_pie): condición «Foto N» en los trozos
        // del texto que nombra el pie y en el pie; búsqueda literal (los patrones colgaban InDesign).
        // Se quitan al finalizar (Cierre). Sin aviso: si no se encuentra nada, no se marca.
        var COLORES_FOTO = [UIColors.RED, UIColors.BLUE, UIColors.GREEN, UIColors.ORANGE, UIColors.VIOLET, UIColors.CYAN,
                            UIColors.MAGENTA, UIColors.BROWN, UIColors.LIGHT_BLUE, UIColors.GOLD, UIColors.TEAL, UIColors.PINK];
        var condicionPie = null;
        function citasFoto(n, citas) {
            if (!citas || !citas.length) return null;
            var nombre = "Foto " + n, cond = d.conditions.itemByName(nombre), hechas = 0;
            if (!cond.isValid) cond = d.conditions.add({ name: nombre, indicatorMethod: ConditionIndicatorMethod.USE_HIGHLIGHT,
                                                         indicatorColor: COLORES_FOTO[(n - 1) % COLORES_FOTO.length] });
            for (var c = 0; c < citas.length; c++) {
                app.findTextPreferences = NothingEnum.NOTHING;
                app.findChangeTextOptions.caseSensitive = true;
                app.findChangeTextOptions.wholeWord = false;
                app.findTextPreferences.findWhat = citas[c].texto.replace(/\^/g, "^^");
                var hs = historia.findText(), buenas = [];
                app.findTextPreferences = NothingEnum.NOTHING;
                for (var h = 0; h < hs.length; h++) {     // las del texto, no las de la cabecera
                    var est = hs[h].paragraphs[0].appliedParagraphStyle.name, enCab = false;
                    for (var a = 0; a < (m.abarcan || []).length; a++) if (est == m.abarcan[a]) enCab = true;
                    if (!enCab) buenas.push(hs[h]);
                }
                var t = buenas[citas[c].vez] || buenas[0];
                if (t) { t.applyConditions([cond], false); hechas++; }
            }
            if (!hechas) { cond.remove(); return null; }
            return cond;
        }
        for (var i = 0; i < m.figuras.length; i++) {
            var fg = m.figuras[i];
            condicionPie = citasFoto(i + 1, fg.citas);
            var re = fg.buscar ? "(?i)\\bfig(?:uras?|s)?\\.?\\s*(?:\\d+(?:\\.\\d+)?[a-z]?\\s*(?:,|y|e|-|–)\\s*)*" + fg.buscar + "(?![\\d])" : null;
            // Figura con número pero sin cita en el texto (Foro de Acta: numeradas por orden): junto
            // al párrafo que tenía encima en el Word
            if (re && fg.buscar_texto && !hayEnTexto(re)) {
                var reT = grepLiteral(fg.buscar_texto.substr(0, 30));
                re = hayEnTexto(reT) ? reT : null;
            }
            var pag = re ? paginaDeCita(re) : paginaDeTexto(fg.buscar_texto);
            var cita = enPagina && re && fg.archivos.length ? { re: re, nombre: fg.nombre || ("Figura " + fg.buscar) } : null;
            if (fg.archivos.length) colocarFigura(pag, fg.archivos, fg.pie, "", fg.avisos.slice(0), cita, fg.montaje);
            else colocarTabla(pag, fg.pie, fg.avisos.slice(0), m.figura.ancho);   // pie solo, sin imagen
        }
        condicionPie = null;
        for (var i = 0; i < m.tablas.length; i++) {
            var tb = m.tablas[i];
            var re = tb.buscar ? "(?i)\\btablas?\\s+(?:\\d+(?:\\.\\d+)?\\s*(?:,|y|e|-|–)\\s*)*" + tb.buscar + "(?!\\d)" : null;
            var pag = re ? paginaDeCita(re) : d.pages[d.pages.length - 1];
            colocarTabla(pag, tb.icml, tb.avisos.slice(0), 0, tb.titulo, enPagina && re ? { re: re, nombre: tb.nombre || ("Tabla " + tb.buscar) } : null);
        }
        for (var i = 0; i < m.sueltas.length; i++) {
            var su = m.sueltas[i];
            // Fotos de la carpeta con un nombre que las describe: el nombre como pie provisional y
            // sus citas con «Foto N», como las figuras (N sigue a las de las figuras)
            condicionPie = citasFoto(m.figuras.length + i + 1, su.citas);
            colocarFigura(paginaDeTexto(su.buscar_texto), su.archivos, "", su.pie_texto || "Imagen sin pie", su.avisos.slice(0));
        }
        condicionPie = null;
        // Cada sumario, en una copia de la caja de la Biblioteca (comillas y filetes con su formato):
        // el texto en lugar de «Sumario»; en la mesa, junto a la página del párrafo que tenía encima
        if (cajaSumario) {
            for (var i = 0; i < sumarios.length; i++) {
                var cj = cajaSumario.duplicate();
                cj.label = "";
                var pcs = cj.parentStory.paragraphs.everyItem().getElements(), dest = null;
                for (var k = 0; k < pcs.length && !dest; k++) if (/^\s*Sumario\s*$/i.test(pcs[k].contents)) dest = pcs[k];
                for (var k = 0; k < pcs.length && !dest; k++) if (/[A-Za-z]/.test(pcs[k].contents)) dest = pcs[k];
                if (!dest) { cj.remove(); res.push("Aviso: la caja del sumario de la maqueta no tiene el texto «Sumario»: el sumario no se ha puesto"); continue; }
                var finD = dest.characters.length - (/\r$/.test(dest.contents) ? 2 : 1);
                dest.characters.itemByRange(0, finD).contents = sumarios[i].texto;
                try {
                    cj.textFramePreferences.autoSizingReferencePoint = AutoSizingReferenceEnum.TOP_CENTER_POINT;
                    cj.textFramePreferences.autoSizingType = AutoSizingTypeEnum.HEIGHT_ONLY;
                } catch (e) {}
                cj.recompose();
                var pagS = paginaDeTexto(sumarios[i].antes), gS = cj.geometricBounds;
                acomodar(cj, pagS, gS[3] - gS[1]);
                res.push("Sumario: en su caja (la de la Biblioteca), en la mesa junto a la página " + pagS.name + ": «" + sumarios[i].texto.substr(0, 50) + "…»");
            }
            cajaSumario.remove();
        }
        // Las ofertas de empleo, cada una en su caja, en la mesa junto a la última página
        for (var i = 0; i < cajasOferta.length; i++) {
            var cf = cajasOferta[i];
            cf.recompose();
            var gO = cf.geometricBounds;
            acomodar(cf, d.pages[d.pages.length - 1], gO[3] - gO[1]);
        }
        if (cajasOferta.length) res.push("Ofertas de empleo: " + cajasOferta.length + ", cada una en su caja en la mesa (coloca las que quepan)");
        // Los cuadros, cada uno en su caja, en la mesa junto a la última página
        for (var i = 0; i < cajasCuadro.length; i++) {
            var cc = cajasCuadro[i];
            cc.recompose();
            var gC = cc.geometricBounds;
            acomodar(cc, d.pages[d.pages.length - 1], gC[3] - gC[1]);
        }
        if (cajasCuadro.length) res.push("Cuadros: " + cajasCuadro.length + ", cada uno en su caja en la mesa (colócalos a mano)");
        // Videoartículo: el vídeo, a todo el ancho, con su rótulo («VIDEOARTÍCULO», Times Bold 10 pt
        // centrado) y el marco vacío del fotograma (imagen montada a mano: 2025 N.2, 2026 N.1)
        if (m.video) {
            var v = m.video, anchoV = ANCHO_PAGINA || m.tabla.ancho || 167, pv = d.pages[d.pages.length - 1];
            var hv = provisional(pv), objV = [];
            var tv = pv.parent.textFrames.add({ geometricBounds: [hv.y, hv.x, hv.y + 4, hv.x + anchoV] });
            tv.contents = v.rotulo || "VIDEOARTÍCULO";
            var txv = tv.parentStory.texts[0];
            try { txv.applyCharacterStyle(d.characterStyles[0]); } catch (e) {}
            try { txv.appliedFont = app.fonts.itemByName(v.fuente || "Times New Roman\tBold"); } catch (e) {}
            try { txv.pointSize = (v.cuerpo || 10) + "pt"; txv.justification = Justification.CENTER_ALIGN; txv.fillColor = d.swatches.itemByName("Black"); } catch (e) {}
            try {
                tv.textFramePreferences.insetSpacing = [0, 0, 0, 0];
                tv.textFramePreferences.autoSizingReferencePoint = AutoSizingReferenceEnum.TOP_CENTER_POINT;
                tv.textFramePreferences.autoSizingType = AutoSizingTypeEnum.HEIGHT_ONLY;
            } catch (e) {}
            try { tv.fillColor = d.swatches.itemByName("None"); tv.strokeWeight = 0; } catch (e) {}
            var wv = v.ancho || 126, altoV = v.alto || 84, xv = hv.x + (anchoV - wv) / 2;
            var rv = pv.parent.rectangles.add({ geometricBounds: [hv.y + 5, xv, hv.y + 5 + altoV, xv + wv] });
            try { rv.appliedObjectStyle = d.objectStyles[1]; } catch (e) {}     // [Marco gráfico básico]
            try { rv.fillColor = d.swatches.itemByName("None"); rv.strokeWeight = 0; } catch (e) {}
            var bt = tv.geometricBounds;
            rv.geometricBounds = [bt[2] + 1.5, xv, bt[2] + 1.5 + altoV, xv + wv];
            // La imagen (tira de película + captura, hecha con Photoshop por importar.py) y, sobre
            // toda ella, un hipervínculo invisible al vídeo, como en 2026 N.1
            var puesta = false;
            if (v.imagen && File(v.imagen).exists) {
                try {
                    rv.place(File(v.imagen));
                    rv.fit(FitOptions.FILL_PROPORTIONALLY);
                    rv.fit(FitOptions.CENTER_CONTENT);
                    puesta = true;
                } catch (e) { res.push("Aviso: vídeo: no he podido colocar «" + File(v.imagen).name + "»: " + e); }
            }
            if (!puesta)
                res.push("Aviso: vídeo: falta el fotograma (imagen con la tira de película y el botón, como la del 2026 N.1): ponlo en su marco" + marcaMarco(d, rv));
            else res.push("Vídeo: imagen «" + decodeURI(File(v.imagen).name) + "» en su marco");
            if (v.enlace) {
                try {
                    var nomH = puesta ? decodeURI(File(v.imagen).name) : "Videoartículo";
                    var dh = d.hyperlinkURLDestinations.add(v.enlace, { hidden: true });
                    var sh = d.hyperlinkPageItemSources.add(rv);
                    var hh = d.hyperlinks.add(sh, dh);
                    try { hh.name = nomH; } catch (e) {}
                    hh.visible = false;
                    res.push("Vídeo: hipervínculo de la imagen a " + v.enlace);
                } catch (e) { res.push("Aviso: vídeo: no he podido crear el hipervínculo de la imagen: " + e); }
            }
            var gv = pv.parent.groups.add([tv, rv]);
            if (enPagina) apuntar(gv, anchoV, { re: "(?i)\\bv[ií]deos?\\b", nombre: "Vídeo" }, pv, []);
            else acomodar(gv, pv, anchoV);
        }
        if (enPagina) {
            colocarEnPaginas();
            quitarPaginasSobrantes();
            paginasDelPlanillo();
            res.push("Páginas (con las figuras y tablas): " + d.pages.length);
        }
        // Marcos de texto con alineación superior, no con justificación vertical (usuario,
        // 2026-12-11: si hace falta, la pone a mano). Los alineados abajo o al centro a propósito
        // (el pie de filiaciones de la portadilla) se quedan como están.
        var todosTF = d.allPageItems, nJust = 0;
        for (var i = 0; i < todosTF.length; i++) {
            try {
                if (todosTF[i].constructor.name != "TextFrame") continue;
                var tfp = todosTF[i].textFramePreferences;
                if (String(tfp.verticalJustification) == String(VerticalJustification.JUSTIFY_ALIGN)) {
                    tfp.verticalJustification = VerticalJustification.TOP_ALIGN;
                    nJust++;
                }
            } catch (e) {}
        }
        if (ultimo.overflows) res.push("Aviso: sigue sobrando texto al final: faltan páginas" + marcaMarco(d, ultimo));
        res.push("Figuras: " + m.figuras.length + " · Tablas: " + m.tablas.length + " · Imágenes sin pie: " + m.sueltas.length);

        // Filete entre columnas ([columnas] filete, Información Oftalmológica): vertical en el centro
        // de cada medianil de los marcos de varias columnas con texto, desde arriba del marco hasta
        // abajo, cortado donde hay párrafos sobre todas las columnas (la cabecera de una noticia).
        // Color del artículo ([color_articulo], Información Oftalmológica): título y capitular del
        // primer párrafo (el filete lo lleva en filete_columnas)
        if (m.color_articulo && m.color_articulo.muestra) {
            var colArt = d.swatches.itemByName(m.color_articulo.muestra), hechoT = false, hechoC = false;
            if (!colArt.isValid) res.push("Aviso: no está la muestra «" + m.color_articulo.muestra + "» en el documento");
            else {
                var hs = d.stories.everyItem().getElements();
                for (var s = 0; s < hs.length && !(hechoT && hechoC); s++) {
                    var ps = hs[s].paragraphs.everyItem().getElements();
                    for (var i = 0; i < ps.length && !(hechoT && hechoC); i++) {
                        var nm = ps[i].appliedParagraphStyle.name;
                        var conTexto = /[0-9A-Za-z\u00C0-\u024F]/.test(ps[i].contents);    // no el hueco de título (un marcador) que se quita luego
                        if (!conTexto) continue;
                        if (!hechoT && nm == m.color_articulo.titulo) { ps[i].fillColor = colArt; hechoT = true; }
                        else if (!hechoC && nm == m.color_articulo.capitular) {
                            var nCap = Math.max(ps[i].dropCapCharacters, 1);
                            ps[i].characters.itemByRange(0, Math.min(nCap, ps[i].characters.length) - 1).fillColor = colArt;
                            hechoC = true;
                        }
                    }
                }
                res.push("Color del artículo: " + m.color_articulo.muestra + (hechoT ? "" : " (sin título)") + (hechoC ? "" : " (sin capitular)"));
            }
        }
        if (m.filete_columnas && m.filete_columnas.grosor) {
            var nFil = 0, colorFil = null;
            try { colorFil = d.swatches.itemByName(m.filete_columnas.color || "Black"); if (!colorFil.isValid) colorFil = null; } catch (e) {}
            for (var pg = 0; pg < d.pages.length; pg++) {
                var tfs = d.pages[pg].textFrames.everyItem().getElements();
                for (var j = 0; j < tfs.length; j++) {
                    var tf = tfs[j], tp = tf.textFramePreferences;
                    if (tf.label || tp.textColumnCount < 2 || !tf.lines.length) continue;
                    var g = tf.geometricBounds, med = tp.textColumnGutter, n = tp.textColumnCount;
                    var anchoCol = (g[3] - g[1] - med * (n - 1)) / n;
                    // Huecos: los párrafos sobre todas las columnas que hay en este marco
                    var huecos = [], pars = tf.paragraphs.everyItem().getElements();
                    for (var k = 0; k < pars.length; k++) {
                        var pk = pars[k];
                        if (pk.spanColumnType != SpanColumnTypeOptions.SPAN_COLUMNS) continue;
                        var ls = pk.lines.everyItem().getElements(), arriba = 1e9, abajo = -1e9;
                        for (var q = 0; q < ls.length; q++) {
                            if (!ls[q].parentTextFrames.length || ls[q].parentTextFrames[0].id != tf.id) continue;
                            arriba = Math.min(arriba, ls[q].baseline - ls[q].pointSize * 0.3528);
                            abajo = Math.max(abajo, ls[q].baseline + 1);
                        }
                        if (abajo > arriba) huecos.push([arriba - 3, abajo + 4 + (pk.spanColumnMinSpaceAfter || 0)]);
                    }
                    huecos.sort(function (x, y) { return x[0] - y[0]; });
                    var tramos = [], y0 = g[0];
                    for (var k = 0; k < huecos.length; k++) {
                        if (huecos[k][0] > y0) tramos.push([y0, huecos[k][0]]);
                        y0 = Math.max(y0, huecos[k][1]);
                    }
                    if (g[2] > y0) tramos.push([y0, g[2]]);
                    for (var c = 1; c < n; c++) {
                        var x = g[1] + c * anchoCol + (c - 0.5) * med;
                        for (var k = 0; k < tramos.length; k++) {
                            if (tramos[k][1] - tramos[k][0] < 10) continue;
                            var ln = d.pages[pg].graphicLines.add({ geometricBounds: [tramos[k][0], x, tramos[k][1], x] });
                            ln.strokeWeight = m.filete_columnas.grosor + "pt";
                            if (colorFil) ln.strokeColor = colorFil;
                            try { ln.label = "filete columnas"; } catch (e) {}
                            nFil++;
                        }
                    }
                }
            }
            if (nFil) res.push("Filetes entre columnas: " + nFil);
        }
        if (m.columnas_separadas) {
            // la historia del Word (no la más larga: una caja de oferta puede tener más párrafos)
            var stP = historia && historia.isValid ? historia : null;
            if (!stP) for (var s = 0; s < d.stories.length; s++) if (!stP || d.stories[s].paragraphs.length > stP.paragraphs.length) stP = d.stories[s];
            var piezasC = [];
            try { piezasC = separarColumnas(d, stP, res); } catch (e) { res.push("Aviso: no he podido separar las columnas: " + e + " (línea " + e.line + ")"); }
            if (m.fondo) try { fondoColor(d, piezasC, m.fondo, res); } catch (e) { res.push("Aviso: fondo de color: " + e + " (línea " + e.line + ")"); }
        }

        // Banda con el texto del Word: en la variable «Banda» de la maestra, así también la llevan
        // las páginas que se añadan después (sin la variable, maqueta antigua: sobrescrita en cada
        // página). Sin banda, fuera de la maestra: tampoco sale en las páginas nuevas.
        var varBanda = d.textVariables.itemByName("Banda");
        if (bandas.length && m.banda && varBanda.isValid) {
            varBanda.variableOptions.contents = m.banda;
            res.push("Banda: «" + m.banda + "» arriba de cada página (variable «Banda» de la maestra)");
        } else if (bandas.length && !m.banda) {
            for (var i = bandas.length - 1; i >= 0; i--) bandas[i].remove();
        } else if (bandas.length) {
            for (var pg = 0; pg < d.pages.length; pg++) {
                var pag = d.pages[pg];
                for (var i = 0; i < bandas.length; i++) {
                    if (bandas[i].parentPage == null || !pag.appliedMaster || pag.appliedMaster.name != bandas[i].parent.name) continue;
                    if (bandas[i].parentPage.side != pag.side && pag.side != PageSideOptions.SINGLE_SIDED) continue;
                    var ov = bandas[i].override(pag);
                    if (m.banda) ov.contents = m.banda; else ov.remove();
                }
            }
            if (m.banda) res.push("Banda: «" + m.banda + "» arriba de cada página");
        }

        // El ICML no admite espacios en los nombres de condición: «Duda-estilo» → «Duda estilo».
        for (var i = 0; i < d.conditions.length; i++) {
            var cr = d.conditions[i];
            if (cr.name.indexOf("Duda-") == 0) try { cr.name = cr.name.replace("Duda-", "Duda "); } catch (e) {}
        }
        var dudas = [];
        for (var i = 0; i < d.conditions.length; i++) {
            var cn = d.conditions[i];
            if (cn.name.indexOf("Duda") != 0) continue;
            app.findTextPreferences = NothingEnum.NOTHING;
            app.findTextPreferences.appliedConditions = [cn];
            var nd = d.findText().length;
            app.findTextPreferences = NothingEnum.NOTHING;
            if (nd) dudas.push(cn.name.replace("Duda ", "") + " " + nd);
        }
        res.push(dudas.length ? "Aviso: dudas marcadas en el texto: " + dudas.join(" · ") + " (revísalas con «Recorrer marcas…»)"
                              : "Dudas marcadas: ninguna");
        try { d.conditionalTextPreferences.showConditionIndicators = ConditionIndicatorMode.SHOW_INDICATORS; } catch (e) {}
        try { d.viewPreferences.rulerOrigin = origen; } catch (e) {}
        d.save(destino);
    } catch (e) {
        res.push("ERROR: " + e + " (línea " + e.line + ")");
        try { d.close(SaveOptions.NO); } catch (e2) {}
    }
    return res.join("\n");
}

app.scriptPreferences.userInteractionLevel = UserInteractionLevels.NEVER_INTERACT;
var salida;
try {
    salida = MANIFIESTO ? importar(leerJSON(MANIFIESTO)) : "ERROR: falta la ruta del manifiesto";
} finally {
    app.scriptPreferences.userInteractionLevel = UserInteractionLevels.INTERACT_WITH_ALL;
    app.scriptPreferences.measurementUnit = AutoEnum.AUTO_VALUE;
}
salida;
