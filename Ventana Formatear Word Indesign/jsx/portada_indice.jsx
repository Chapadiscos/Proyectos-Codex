// Portada (sumario de la página 1) e índice de contenidos del .indd del número (portada_indice.py,
// Acta Estrabológica). Argumentos: ["ver" | "aplicar", datos.json] con
//   datos = {numero (ruta), plurales: {singular: plural}, estilos: {…}, maestra}
//
// Los datos salen del propio número, de la portadilla de cada sección (página con la maestra
// «…Portadilla»): el párrafo «Seccion», el «Titulo español», los «Autores» (sin superíndices ni
// «Dr./Dra.») y, en Foro y Comentarios, el moderador o coordinador y los panelistas («Centro» o
// «Panelistas Comentario», uno por línea). La página es la de la portadilla.
// Secciones seguidas con el mismo nombre van bajo un solo encabezado, en plural
// («Comunicación corta» ×2 → «Comunicaciones cortas»).
//
// La portada y el índice se rehacen enteros a partir de sus propios párrafos de muestra
// (sección, título, autores y los de rótulo «Moderador:»/«Panelistas:»), que se duplican y se
// rellenan: así conservan sus estilos y sus retoques (cursiva del rótulo, sangría «hasta aquí»,
// tabulador a la derecha antes de la página del índice). Las cabeceras fijas del índice
// («Índice de Contenidos», «Junta Directiva…») no se tocan. Si una de las dos no cabe, se baja por
// igual el espacio antes de sus párrafos (hasta la mitad); si aun así no cabe, aviso.
// En los títulos ninguna línea acaba en «y», «de», «la», «los»… ni en un número («16 pacientes»), y
// ningún nombre de autor se parte entre dos líneas (espacios de no separación). Con «aplicar», un paso de deshacer en el número abierto (o se abre), sin guardar.
// Hipervínculos: cada párrafo de la portada y del índice (sección, título, autores, rótulos)
// lleva con un vínculo invisible a la portadilla de su trabajo, como en el VLIVN2. Se ponen
// también si el texto no cambia (portada e índice ya corregidos a mano) y se rehacen si faltan o
// apuntan a otra página.

var ARGS = arguments;

function leerJSON(ruta) {
    var f = File(ruta);
    f.encoding = "UTF-8";
    f.open("r");
    var t = f.read();
    f.close();
    return eval("(" + t + ")");
}

function mismaRuta(a, b) {
    function n(x) { return String(x).replace(/^\/private(?=\/(var|tmp|etc)\/)/, ""); }
    return n(a) == n(b);
}

function abierto(ruta) {
    for (var i = 0; i < app.documents.length; i++)
        try { if (mismaRuta(app.documents[i].fullName.fsName, File(ruta).fsName)) return app.documents.itemByID(app.documents[i].id); } catch (e) {}
    return null;
}

function abrir(ruta, visible) {
    app.scriptPreferences.userInteractionLevel = UserInteractionLevels.NEVER_INTERACT;
    try { var d = app.open(File(ruta), visible); return app.documents.itemByID(d.id); }
    finally { app.scriptPreferences.userInteractionLevel = UserInteractionLevels.INTERACT_WITH_ALL; }
}

function limpio(t) { return String(t).replace(/[\r\u0007\u0008﻿]/g, "").replace(/\s+$/, ""); }
function corto(t) { t = limpio(t).replace(/[\n ]/g, " "); return t.length > 60 ? t.substring(0, 57) + "…" : t; }

// ---- los datos de las portadillas -------------------------------------------------------

// Párrafos de una página en orden de lectura: los de cada marco (y los de sus tablas)
function parrafosDePagina(p) {
    var marcos = [], r = [];
    var its = p.allPageItems;
    for (var i = 0; i < its.length; i++) if (its[i] instanceof TextFrame) marcos.push(its[i]);
    marcos.sort(function (a, b) { return a.geometricBounds[0] - b.geometricBounds[0] || a.geometricBounds[1] - b.geometricBounds[1]; });
    for (var m = 0; m < marcos.length; m++) {
        var ps = marcos[m].paragraphs;
        for (var k = 0; k < ps.length; k++) r.push(ps[k]);
        var tb = marcos[m].tables;
        for (var t = 0; t < tb.length; t++) {
            var cs = tb[t].cells;
            for (var c = 0; c < cs.length; c++) { var q = cs[c].paragraphs; for (var k = 0; k < q.length; k++) r.push(q[k]); }
        }
    }
    return r;
}

// El texto sin superíndices (llamadas de afiliación «1», «3,4»)
function sinVolados(par) {
    var cs = par.characters, s = "";
    var pos = cs.everyItem().position, est = cs.everyItem().appliedCharacterStyle, txt = cs.everyItem().contents;
    function volado(i) {
        var nombre = "";
        try { nombre = est[i].name; } catch (e) {}
        return pos[i] == Position.SUPERSCRIPT || pos[i] == Position.OT_SUPERSCRIPT || /super|volad/i.test(nombre);
    }
    for (var i = 0; i < txt.length; i++) {
        var c = typeof txt[i] == "string" ? txt[i] : " ";
        // Fuera las cifras voladas y la coma entre ellas («3,4»); la coma entre autores, aunque
        // vaya volada con la llamada («Barbosa¹,»), se queda
        if (volado(i) && (/[\d*†‡§]/.test(c) || (c == "," && i + 1 < txt.length && volado(i + 1) && /\d/.test(txt[i + 1])))) continue;
        s += c;
    }
    return s;
}

function sinTratamiento(t) { return t.replace(/(^|[\s,:])Dra?\.\s*/g, "$1"); }
function nombres(t) {   // «Panelistas: Dra. A⏎Dr. B» → «A, B»
    t = sinTratamiento(limpio(t).replace(/^[^:]{0,20}:\s*/, ""));
    var v = t.split(/\s*[\n\u2028]\s*|\s*,\s*/), r = [];
    for (var i = 0; i < v.length; i++) if (v[i].replace(/\s/g, "")) r.push(v[i].replace(/^\s+|\s+$/g, ""));
    return r.join(", ");
}
function autores(par) {
    var t = limpio(sinVolados(par)).replace(/[\n\u2028]/g, " ");
    t = sinTratamiento(t).replace(/\s+,/g, ",").replace(/,\s*,/g, ",").replace(/\s{2,}/g, " ").replace(/^\s+|[\s,]+$/g, "");
    return t;
}

function leerPortadillas(d, E, maestra) {
    var r = [];
    for (var i = 0; i < d.pages.length; i++) {
        var p = d.pages[i];
        if (!p.appliedMaster || p.appliedMaster.name.indexOf(maestra) < 0) continue;
        var ps = parrafosDePagina(p), x = null;
        for (var k = 0; k < ps.length; k++) {
            var est = ps[k].appliedParagraphStyle.name, t = limpio(ps[k].contents);
            if (!x) { if (est == E.seccion && t) x = { seccion: t, pagina: p.name, indice: i, titulo: "", autores: "", rotulos: [] }; continue; }
            if (est == E.seccion) break;
            // Moderador, coordinador y panelistas por su rótulo, con el estilo que sea (en las
            // portadillas antiguas, «03-autores» y «04-centro de trabajo»)
            var m = t.match(/^(Moderador|Moderadora|Coordinador|Coordinadora|Panelistas)\s*:/);
            if (est == E.titulo && !x.titulo) x.titulo = t.replace(/[\n\u2028\s]+/g, " ");
            else if (m) { if (x.rotulos.length < 2) x.rotulos.push({ rotulo: m[1] + ":", texto: nombres(t) }); }
            else if ((est == E.autores || /autores/i.test(est)) && !x.autores && !x.rotulos.length) x.autores = autores(ps[k]);
        }
        if (x) r.push(x);
    }
    return r;
}

// Bloques de la portada/índice: [{seccion, pagina (la primera), trabajos: [{titulo, autores, rotulos, pagina}]}]
function agrupar(lista, plurales) {
    var r = [];
    for (var i = 0; i < lista.length; i++) {
        var x = lista[i], u = r.length ? r[r.length - 1] : null;
        var t = { titulo: x.titulo, autores: x.autores, rotulos: x.rotulos, pagina: x.pagina, indice: x.indice };
        if (u && u.base.toLowerCase() == x.seccion.toLowerCase()) u.trabajos.push(t);
        else r.push({ base: x.seccion, seccion: x.seccion, trabajos: [t] });
    }
    for (var i = 0; i < r.length; i++) {
        if (r[i].trabajos.length < 2) continue;
        for (var s in plurales) if (s.toLowerCase() == r[i].base.toLowerCase()) {
            var pl = plurales[s];
            // Con la mayúscula de la portadilla («Monografía Breve» → «Monografías Breves»)
            if (/ [A-ZÁÉÍÓÚÑ]/.test(r[i].base)) pl = pl.replace(/ ([a-záéíóúñ])/g, function (a, b) { return " " + b.toUpperCase(); });
            r[i].seccion = pl;
        }
    }
    return r;
}

// ---- la portada y el índice ------------------------------------------------------------

function historiaCon(d, estilo) {
    for (var s = 0; s < d.stories.length; s++) {
        var ps = d.stories[s].paragraphs, n = 0;
        if (ps.length < 3 || ps.length > 200) continue;
        for (var k = 0; k < ps.length; k++) if (ps[k].appliedParagraphStyle.name == estilo) n++;
        if (n) return d.stories[s];
    }
    return null;
}

// Índices de los párrafos de muestra de una historia
function muestras(st, E) {
    var ps = st.paragraphs, m = { primero: -1 };
    for (var k = 0; k < ps.length; k++) {
        var est = ps[k].appliedParagraphStyle.name, t = String(ps[k].contents);
        if (est == E.seccion) { if (m.primero < 0) m.primero = k; if (m.seccion === undefined && limpio(t)) m.seccion = k; }
        else if (est == E.titulo && limpio(t) && m.titulo === undefined) m.titulo = k;
        else if (est == E.autor && limpio(t) && t.indexOf("\n") < 0) {
            var rot = /^[^:\u0007]{2,20}:/.test(t);
            if (!rot && m.autor === undefined) m.autor = k;
            if (rot && t.indexOf("\u0007") >= 0 && m.rotuloSangria === undefined) m.rotuloSangria = k;
            if (rot && t.indexOf("\u0007") < 0 && m.rotulo === undefined) m.rotulo = k;
        }
    }
    if (m.rotulo === undefined) m.rotulo = m.rotuloSangria;
    if (m.rotuloSangria === undefined) m.rotuloSangria = m.rotulo;
    if (m.rotulo === undefined) m.rotulo = m.rotuloSangria = m.autor;
    return m;
}

// Último carácter del párrafo sin su retorno
function fin(par) { var s = par.contents; return s.charAt(s.length - 1) == "\r" ? s.length - 2 : s.length - 1; }
function poner(par, desde, hasta, txt) {
    if (hasta >= desde) par.characters.itemByRange(desde, hasta).contents = txt;
    else par.insertionPoints[desde].contents = txt;
}
// Títulos: ninguna línea acaba en una palabra corta («y», «de», «la», «los»…) ni en un número
// («16 / pacientes»): espacio de no separación detrás (usuario, 2026-12-13)
var CORTAS = /^(y|e|o|u|ni|de|del|la|las|el|los|lo|un|una|unos|unas|al|a|en|con|por|para|sin|tras|sobre|entre|que|se|su|sus|desde|hacia|hasta|ante|bajo|según|como|the|of|and|in|an|to|for|with|on|or|\d+)$/i;
function noSeparar(t) {
    var v = t.split(" "), r = v[0];
    for (var i = 1; i < v.length; i++) {
        var antes = v[i - 1].replace(/^.*[ («“¿¡]/, "");
        r += (CORTAS.test(antes) ? " " : " ") + v[i];
    }
    return r;
}
// Autores: ningún nombre se parte entre dos líneas (espacio de no separación dentro de cada
// nombre; las comas y la «y» entre nombres siguen cortando)
function nombresSinCorte(t) {
    var v = t.split(/(,\s*|\s+(?:y|e|and)\s+)/), r = "";
    for (var i = 0; i < v.length; i++) r += i % 2 ? v[i] : v[i].replace(/^\s+|\s+$/g, "").replace(/\s+/g, " ");
    return r;
}

function rellenar(par, linea) {
    var s = String(par.contents);
    if (linea.tipo == "titulo") {
        var tab = s.indexOf("\u0008");
        if (tab >= 0) {
            poner(par, tab + 1, fin(par), linea.pagina);
            poner(par, 0, tab - 1, linea.texto);
            // El estilo del índice pone la negrita con un estilo anidado «hasta el primer número»
            // (el de la página): un número dentro del título la cortaba («de 16 pacientes»)
            var cifra = linea.texto.search(/\d/);
            if (cifra >= 0) par.characters.itemByRange(cifra, linea.texto.length - 1).fontStyle = par.characters[0].fontStyle;
        }
        else poner(par, 0, fin(par), linea.texto);
    } else if (linea.tipo == "rotulo") {
        var k = s.indexOf("\u0007"), conSangria = k >= 0;
        if (k < 0) { k = s.indexOf(":"); if (s.charAt(k + 1) == " ") k++; }
        if (k < 0) { poner(par, 0, fin(par), linea.rotulo + " " + linea.texto); return; }
        poner(par, k + 1, fin(par), linea.texto);
        var dos = s.indexOf(":");
        poner(par, 0, dos, linea.rotulo);      // el rótulo con sus dos puntos (en cursiva)
    } else poner(par, 0, fin(par), linea.texto);
}

// Líneas de una página (portada o índice) a partir de los bloques
function lineas(bloques, conPagina) {
    var r = [];
    for (var b = 0; b < bloques.length; b++) {
        r.push({ tipo: "seccion", texto: bloques[b].seccion });
        for (var j = 0; j < bloques[b].trabajos.length; j++) {
            var t = bloques[b].trabajos[j];
            if (t.titulo) r.push({ tipo: "titulo", texto: noSeparar(t.titulo), pagina: t.pagina });
            if (t.autores) r.push({ tipo: "autor", texto: nombresSinCorte(t.autores) });
            for (var k = 0; k < t.rotulos.length; k++)
                r.push({ tipo: "rotulo", rotulo: t.rotulos[k].rotulo, texto: nombresSinCorte(t.rotulos[k].texto), sangria: t.rotulos[k].rotulo == "Panelistas:" });
        }
    }
    return r;
}

function rehacer(st, E, ls) {
    var m = muestras(st, E);
    var falta = [];
    if (m.primero < 0 || m.seccion === undefined) falta.push(E.seccion);
    if (m.titulo === undefined) falta.push(E.titulo);
    if (m.autor === undefined) falta.push(E.autor);
    if (falta.length) throw "no encuentro párrafos de muestra con " + falta.join(", ");
    // Que todas las muestras acaben en retorno (la última de la historia no lo lleva)
    var ultimo = st.characters[-1].contents;
    if (ultimo != "\r") st.insertionPoints[-1].contents = "\r";
    var base = m.primero, k = 0;
    for (var i = 0; i < ls.length; i++) {
        var l = ls[i];
        // (con if: los ternarios encadenados de ExtendScript daban la muestra equivocada)
        var orig;
        if (l.tipo == "seccion") orig = m.seccion;
        else if (l.tipo == "titulo") orig = m.titulo;
        else if (l.tipo == "autor") orig = m.autor;
        else if (l.sangria) orig = m.rotuloSangria;
        else orig = m.rotulo;
        var src = st.paragraphs[orig + k];
        src.duplicate(LocationOptions.BEFORE, st.paragraphs[base + k].insertionPoints[0]);
        rellenar(st.paragraphs[base + k], l);
        k++;
    }
    // Fuera lo de antes (desde detrás de lo nuevo hasta el final) y el último retorno
    var desde = st.paragraphs[base + k].insertionPoints[0].index;
    st.characters.itemByRange(desde - 1, st.characters.length - 1).remove();
}

// Si no cabe, baja por igual el espacio antes (desde el del estilo) de lo rehecho (desde el
// párrafo «desde»: la cabecera fija del índice lleva sus retoques y no se toca) hasta que quepa
function encajar(st, desde) {
    var ps = st.paragraphs, base = [];
    for (var q = 0; q < ps.length; q++) base.push(q < desde ? ps[q].spaceBefore : ps[q].appliedParagraphStyle.spaceBefore);
    for (var q = desde; q < ps.length; q++) ps[q].spaceBefore = base[q];
    if (!st.overflows) return 100;
    for (var f = 95; f >= 50; f -= 5) {
        for (var q = Math.max(desde, 1); q < ps.length; q++) ps[q].spaceBefore = Math.round(base[q] * f) / 100;
        if (!st.overflows) return f;
    }
    for (var q = desde; q < ps.length; q++) ps[q].spaceBefore = base[q];
    return 0;
}

// Títulos con la última línea de una sola palabra
function viudas(st, E) {
    var r = [], ps = st.paragraphs;
    for (var q = 0; q < ps.length; q++) {
        if (ps[q].appliedParagraphStyle.name != E.titulo) continue;
        var ln = ps[q].lines;
        if (ln.length < 2) continue;
        var u = limpio(String(ln[-1].contents).replace(/\u0008[\s\S]*$/, "")).replace(/^\s+|\s+$/g, "");
        if (u && !/\s/.test(u)) r.push(u);
    }
    return r;
}

// ---- hipervínculos (usuario, 2026-12-28; como el VLIVN2) ---------------------------------
// Cada párrafo de la portada y del índice lleva, con un vínculo invisible, a la portadilla de su
// trabajo; el de la sección, a la de su primer trabajo. Valen los párrafos que haya (también
// los corregidos a mano): se recorren en orden contra los bloques de las portadillas.

// [{q: párrafo, pagina: índice de la página en el documento}]
function destinosPorParrafo(st, E, bloques) {
    var ps = st.paragraphs, desde = muestras(st, E).primero, r = [], b = -1, j = -1;
    if (desde < 0) throw "no encuentro el primer párrafo «" + E.seccion + "»";
    for (var q = desde; q < ps.length; q++) {
        var est = ps[q].appliedParagraphStyle.name;
        if (!limpio(ps[q].contents)) continue;
        if (est == E.seccion) {
            b++; j = -1;
            if (b >= bloques.length) throw "tiene más secciones que portadillas hay en el número";
            r.push({ q: q, pagina: bloques[b].trabajos[0].indice });
            continue;
        }
        if (b < 0) continue;
        if (est == E.titulo) {
            j++;
            if (j >= bloques[b].trabajos.length) throw "«" + bloques[b].seccion + "» tiene más títulos que portadillas";
        }
        r.push({ q: q, pagina: bloques[b].trabajos[j < 0 ? 0 : j].indice });
    }
    if (b != bloques.length - 1) throw "tiene " + (b + 1) + " secciones y el número " + bloques.length;
    return r;
}

function enlacesDe(n, st) {
    var r = [], hs = n.hyperlinks;
    for (var i = 0; i < hs.length; i++) {
        try {
            var s = hs[i].source;
            if (s instanceof HyperlinkTextSource && s.sourceText.parentStory.id == st.id) r.push(hs[i]);
        } catch (e) {}
    }
    return r;
}

// ¿Tiene ya un vínculo cada párrafo, a su página?
function enlacesBien(n, st, E, bloques) {
    try {
        var ds = destinosPorParrafo(st, E, bloques), hs = enlacesDe(n, st), ps = st.paragraphs, a = {};
        if (hs.length != ds.length) return false;
        for (var i = 0; i < hs.length; i++) a[hs[i].source.sourceText.paragraphs[0].index] = hs[i].destination.destinationPage.documentOffset;
        for (var i = 0; i < ds.length; i++) if (a[ps[ds[i].q].index] !== ds[i].pagina) return false;
        return true;
    } catch (e) { return false; }
}

function quitarEnlaces(n, st) {
    var hs = enlacesDe(n, st);
    for (var i = hs.length - 1; i >= 0; i--) { var s = hs[i].source; hs[i].remove(); try { s.remove(); } catch (e) {} }
    var ts = n.hyperlinkTextSources;
    for (var i = ts.length - 1; i >= 0; i--) try { if (ts[i].sourceText.parentStory.id == st.id) ts[i].remove(); } catch (e) {}
}

function destino(n, indice) {
    var p = n.pages[indice], nombre = "Portadilla pag. " + p.name;
    var d = n.hyperlinkPageDestinations.itemByName(nombre);
    if (d.isValid) { if (d.destinationPage.id == p.id) return d; d.remove(); }
    return n.hyperlinkPageDestinations.add(p, { name: nombre });
}

function enlazar(n, st, E, bloques) {
    quitarEnlaces(n, st);
    var ds = destinosPorParrafo(st, E, bloques), ps = st.paragraphs;
    for (var i = 0; i < ds.length; i++) {
        var par = ps[ds[i].q];
        var src = n.hyperlinkTextSources.add(par.characters.itemByRange(0, fin(par)));
        n.hyperlinks.add(src, destino(n, ds[i].pagina), { visible: false });
    }
    return ds.length;
}

function textoActual(st, desde) {
    var ps = st.paragraphs, r = [];
    for (var q = desde; q < ps.length; q++) {
        var t = String(ps[q].contents);
        if (t.indexOf("\n") >= 0) { var v = t.split("\n"); for (var k = 0; k < v.length; k++) r.push(limpio(v[k])); }   // «Coordinadora…⏎Panelistas…» en uno
        else r.push(limpio(t));
    }
    for (var i = 0; i < r.length; i++) r[i] = r[i].replace(/\u0007/g, "").replace(/:\s+/, ": ").replace(/,\s+/g, ", ");
    return r.join("|");
}

function textoNuevo(ls) {
    var r = [];
    for (var i = 0; i < ls.length; i++) {
        var l = ls[i];
        if (l.tipo == "rotulo") r.push(l.rotulo + " " + l.texto);
        else if (l.tipo == "titulo" && l.conPagina) r.push(l.texto + l.pagina);
        else r.push(l.texto);
    }
    return r.join("|");
}

(function () {
    if (app.modalState) return "ERROR: InDesign tiene un cuadro de diálogo abierto";
    var modo = ARGS[0], datos = leerJSON(ARGS[1]);
    var n = abierto(datos.numero), cerrar = false;
    if (!n) { n = abrir(datos.numero, modo == "aplicar"); cerrar = modo != "aplicar"; }
    var o = [], E = datos.estilos;
    try {
        var lista = leerPortadillas(n, E.portadilla, datos.maestra);
        if (!lista.length) return "ERROR: no encuentro ninguna portadilla en «" + n.name + "» (páginas con la maestra «" + datos.maestra + "» y un párrafo «" + E.portadilla.seccion + "»)";
        var bloques = agrupar(lista, datos.plurales);
        o.push("Secciones del número (de sus portadillas):");
        for (var b = 0; b < bloques.length; b++) {
            o.push("  " + bloques[b].seccion);
            for (var j = 0; j < bloques[b].trabajos.length; j++) {
                var t = bloques[b].trabajos[j];
                o.push("    pág. " + t.pagina + (t.titulo ? "  «" + corto(t.titulo) + "»" : ""));
                if (t.autores) o.push("      " + corto(t.autores));
                for (var k = 0; k < t.rotulos.length; k++) o.push("      " + t.rotulos[k].rotulo + " " + corto(t.rotulos[k].texto));
                if (!t.titulo && !t.rotulos.length) o.push("Aviso: la portadilla de la pág. " + t.pagina + " no tiene título ⟦pagina:" + n.name + "|" + t.pagina + "⟧");
                if (t.titulo && !t.autores && !t.rotulos.length) o.push("Aviso: la portadilla de la pág. " + t.pagina + " no tiene autores ⟦pagina:" + n.name + "|" + t.pagina + "⟧");
            }
        }
        var stP = historiaCon(n, E.portada.seccion), stI = historiaCon(n, E.indice.seccion);
        if (!stP) o.push("Aviso: no encuentro la portada (párrafos «" + E.portada.seccion + "»): no se toca");
        if (!stI) o.push("Aviso: no encuentro el índice (párrafos «" + E.indice.seccion + "»): no se toca");
        var lsP = lineas(bloques), lsI = lineas(bloques);
        // Comentarios a la literatura y demás sin título: en el índice tampoco llevan página
        var cambia = [], cambiaP = false, cambiaI = false;
        if (stP && textoActual(stP, muestras(stP, E.portada).primero) != textoNuevo(lsP)) { cambiaP = true; cambia.push("la portada"); }
        if (stI) { for (var i = 0; i < lsI.length; i++) lsI[i].conPagina = true; if (textoActual(stI, muestras(stI, E.indice).primero) != textoNuevo(lsI)) { cambiaI = true; cambia.push("el índice"); } }
        // Hipervínculos a las secciones: faltan si cambia el texto o si no está cada uno en su sitio
        if (datos.solo_vinculos) { cambiaP = cambiaI = false; cambia = []; }
        var vinculos = [];
        if (stP && (cambiaP || !enlacesBien(n, stP, E.portada, bloques))) vinculos.push("la portada");
        if (stI && (cambiaI || !enlacesBien(n, stI, E.indice, bloques))) vinculos.push("el índice");
        if (!cambia.length && !vinculos.length) { o.push("La portada y el índice ya tienen estos contenidos y sus hipervínculos a las secciones: no cambia nada."); return o.join("\n"); }
        if (modo != "aplicar") {
            if (cambia.length) o.push("Cambiaría: " + cambia.join(" y ") + " de «" + n.name + "».");
            if (vinculos.length) o.push("Pondría los hipervínculos a las secciones en " + vinculos.join(" y ") + ".");
            return o.join("\n");
        }

        var res = {};
        app.doScript(function () {
            if (stP) {
                if (cambiaP) { quitarEnlaces(n, stP); var dP = muestras(stP, E.portada).primero; rehacer(stP, E.portada, lsP); res.p = encajar(stP, dP); }
                res.vp = enlazar(n, stP, E.portada, bloques);
            }
            if (stI) {
                if (cambiaI) { quitarEnlaces(n, stI); var dI = muestras(stI, E.indice).primero; rehacer(stI, E.indice, lsI); res.i = encajar(stI, dI); }
                res.vi = enlazar(n, stI, E.indice, bloques);
            }
        }, ScriptLanguage.JAVASCRIPT, undefined, UndoModes.ENTIRE_SCRIPT, "Portada e índice");
        var pags = [[stP, res.p, "La portada", E.portada, "rehecha", cambiaP, res.vp], [stI, res.i, "El índice", E.indice, "rehecho", cambiaI, res.vi]];
        for (var i = 0; i < pags.length; i++) {
            var st = pags[i][0];
            if (!st) continue;
            var marco = st.textContainers[0], pg = "";
            try { pg = marco.parentPage.name; } catch (e) {}
            var donde = " ⟦marco:" + n.name + "|" + marco.id + "⟧";
            o.push(pags[i][2] + " (pág. " + pg + ") " + (pags[i][5] ? pags[i][4] : "sin cambios de texto") + "; " + pags[i][6] + " hipervínculos a las secciones.");
            if (!pags[i][5]) continue;
            if (pags[i][1] === 0) o.push("Aviso: " + pags[i][2].toLowerCase() + " no cabe ni con la mitad de espacio entre párrafos: sobra texto" + donde);
            else if (pags[i][1] < 100) o.push("Aviso: " + pags[i][2].toLowerCase() + " no cabía: espacio antes de sus párrafos al ⟪" + pags[i][1] + " %⟫" + donde);
            var v = viudas(st, pags[i][3]);
            for (var k = 0; k < v.length; k++) o.push("Aviso: " + pags[i][2].toLowerCase() + ": un título acaba en una línea con una sola palabra («⟪" + v[k] + "⟫»)" + donde);
        }
        o.push("Sin guardar: revisa la portada y el índice y guarda el número (un Cmd+Z lo deshace todo).");
    } catch (e) {
        o.push("ERROR: " + e + (e.line ? " (línea " + e.line + ")" : ""));
    } finally {
        if (cerrar) n.close(SaveOptions.NO);
    }
    return o.join("\n");
})();
