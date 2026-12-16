// Lleva una sección maquetada con la app (la galerada) a su sitio en el .indd del número
// (llevar_al_numero.py, Acta Estrabológica). Argumentos: ["ver" | "aplicar", datos.json] con
//   datos = {galerada, numero (rutas), secciones: [{clave, nombre}] en el orden de la revista,
//            paginas_comunes, preparar: {inicio, variables}}
//
// El número empieza con las páginas comunes (portada, junta, staff, sumario) y va recibiendo
// las secciones: cada una que se lleva queda marcada (etiqueta «seccion» = clave en su sección
// de InDesign), así se sabe qué hay ya. Si la sección ya está, sus páginas se cambian por las de
// la galerada; si no, se colocan detrás de la anterior que ya esté (o de las páginas comunes).
// Cada una lleva también el nombre de su galerada (etiqueta «galerada»): una sección con varios
// artículos en galeradas distintas (Comunicaciones cortas) los recibe seguidos; solo se cambia
// el de la misma galerada.
// La sección de la galerada: su etiqueta «seccion» (la pone la importación) o, en galeradas de
// antes, el título de su portadilla (párrafo «…Seccion»).
//
// - Estilos: al pasar páginas mandan los del número; antes se cargan en él los de la galerada
//   (los de la maqueta, al día), sustituyendo a los del mismo nombre: así no cambia nada.
// - Páginas: se duplican todas de una vez delante del pliego que sigue al sitio; InDesign corta
//   el texto enlazado por pliegos: se vuelven a enlazar las columnas y se comprueba el texto.
// - Cornisa de la sección: en la galerada va en la maestra; en el número, como marco en cada
//   página interior (así está en la revista).
// - Foliación y variables: la primera sección del contenido empieza en preparar.inicio y las
//   demás siguen; variables del número. El contenido tiene que empezar en una página del mismo
//   lado que su número: si el número anterior acaba en par (42 → 43, impar) y las páginas
//   comunes son impares (5), va una página en blanco detrás de ellas (y se quita si sobra).
// Con «aplicar», todo en un paso de deshacer sobre el número abierto (o se abre), sin guardar.

var ARGS = arguments;
var ETIQUETA = "seccion";
var BLANCA = "pagina_blanca";
var GALERADA = "galerada";      // nombre de la galerada (sin «.indd») de cada sección llevada   // etiqueta de la página en blanco detrás de las comunes

function leerJSON(ruta) {
    var f = File(ruta);
    f.encoding = "UTF-8";
    f.open("r");
    var t = f.read();
    f.close();
    return eval("(" + t + ")");
}

// Misma ruta aunque una venga como «/var/…» y la otra como «/private/var/…» (carpeta temporal)
function mismaRuta(a, b) {
    function n(x) { return String(x).replace(/^\/private(?=\/(var|tmp|etc)\/)/, ""); }
    return n(a) == n(b);
}

function abierto(ruta) {
    for (var i = 0; i < app.documents.length; i++)
        // Por su id: app.documents[i] cuenta por posición y cambia al abrir otro documento
        try { if (mismaRuta(app.documents[i].fullName.fsName, File(ruta).fsName)) return app.documents.itemByID(app.documents[i].id); } catch (e) {}
    return null;
}

// ¿Lo ha abierto este script? Solo entonces se cierra al terminar (si ya estaba abierto,
// InDesign devuelve el mismo documento y cerrarlo perdería lo que no esté guardado).
function yaAbiertos() {
    var r = {};
    for (var i = 0; i < app.documents.length; i++) r[app.documents[i].id] = 1;
    return r;
}

function abrir(ruta, visible) {
    app.scriptPreferences.userInteractionLevel = UserInteractionLevels.NEVER_INTERACT;
    try { var d = app.open(File(ruta), visible); return app.documents.itemByID(d.id); }
    finally { app.scriptPreferences.userInteractionLevel = UserInteractionLevels.INTERACT_WITH_ALL; }
}

function seccionesOrdenadas(d) {
    var s = d.sections.everyItem().getElements();
    s.sort(function (a, b) { return a.pageStart.documentOffset - b.pageStart.documentOffset; });
    return s;
}

function escapar(t) { return t.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"); }

// ¿Lleva la página el título de la sección (párrafo de estilo «…Seccion»)?
function tituloEn(p, nombre) {
    var re = new RegExp("^\\s*" + escapar(nombre), "i");
    for (var j = 0; j < p.textFrames.length; j++) {
        var ps = p.textFrames[j].paragraphs;
        for (var k = 0; k < ps.length && k < 3; k++)
            if (/Seccion$/.test(ps[k].appliedParagraphStyle.name) && re.test(ps[k].contents)) return true;
    }
    return false;
}

// «Grupo/Estilo» de un estilo de párrafo
function rutaEstilo(e) {
    var r = e.name, p = e.parent;
    while (p && p.constructor && p.constructor.name == "ParagraphStyleGroup") { r = p.name + "/" + r; p = p.parent; }
    return r;
}

function historiaPrincipal(p) {
    for (var j = 0; j < p.textFrames.length; j++)
        if (!p.textFrames[j].label && (p.textFrames[j].nextTextFrame || p.textFrames[j].previousTextFrame)) return p.textFrames[j].parentStory;
    return null;
}

// La de la primera página que la tenga (en una Monografía con la cabecera larga, el texto
// empieza en la página 2: la portadilla solo lleva la tabla)
function historiaDesde(paginas, desde, hasta) {
    for (var i = desde; i < hasta; i++) { var h = historiaPrincipal(paginas[i]); if (h) return h; }
    return null;
}

// Trozos del texto principal sueltos: marcos sin etiqueta, primeros de su historia y con texto,
// en las páginas del texto (desde la primera del hilo) y alineados con alguna de sus columnas.
// Un hilo cortado (la columna siguiente no enlazada) deja la historia en dos y el resto del
// texto no se comprobaría; un marco aparte (el Abstract en otra tabla) suele ir en otro sitio.
function trozosSueltos(paginas, desde, hasta, h) {
    var r = [];
    if (!h) return r;
    var tc = h.textContainers, xs = [], prim = hasta;
    for (var i = 0; i < tc.length; i++) {
        try {
            var pg = tc[i].parentPage, b = tc[i].geometricBounds;
            xs.push(b[1] - pg.bounds[1]);
            if (pg.documentOffset < prim) prim = pg.documentOffset;
        } catch (e) {}
    }
    for (var i = Math.max(desde, prim); i < hasta; i++) {
        var fs = paginas[i].textFrames.everyItem().getElements();
        for (var j = 0; j < fs.length; j++) {
            var f = fs[j];
            if (f.label || f.previousTextFrame || f.parentStory.id == h.id) continue;
            if (String(f.parentStory.contents).length < 200) continue;
            var x = f.geometricBounds[1] - f.parentPage.bounds[1], alineado = false;
            for (var k = 0; k < xs.length && !alineado; k++) if (Math.abs(xs[k] - x) <= 1) alineado = true;
            if (alineado) r.push(f);
        }
    }
    return r;
}

// Nombre para comparar: sin tildes ni mayúsculas. El de un archivo puede venir con la tilde
// aparte («i» + «´») o junta («í») según el disco, y entonces «Caso clínico…» no casaba con el
// de la etiqueta y la galerada se añadía otra vez en vez de cambiarse.
function comparable(t) {
    var de = "áàäâéèëêíìïîóòöôúùüûñçÁÀÄÂÉÈËÊÍÌÏÎÓÒÖÔÚÙÜÛÑÇ", a = "aaaaeeeeiiiioooouuuuncaaaaeeeeiiiioooouuuunc";
    t = String(t || "").replace(/[\u0300-\u036f]/g, "");
    var r = "";
    for (var i = 0; i < t.length; i++) { var k = de.indexOf(t.charAt(i)); r += k >= 0 ? a.charAt(k) : t.charAt(i); }
    return r.toLowerCase();
}

// Pliegos en pares, como en la revista: al duplicar las páginas de la galerada cada sección
// queda con su primera página (derecha) y su última (izquierda) en pliegos sueltos, y una
// sección nueva no se junta sola con el pliego de delante. Una izquierda suelta seguida de una
// derecha suelta pasan a un mismo pliego (sin reordenar esos pliegos, o InDesign los separa
// otra vez al principio de cada sección). Las páginas no se mueven dentro de la página.
function unirPliegos(d) {
    var n = 0;
    for (var s = 0; s < d.spreads.length - 1; s++) {
        var a = d.spreads[s], b = d.spreads[s + 1];
        if (a.pages.length == 1 && b.pages.length == 1 && a.pages[0].side == PageSideOptions.LEFT_HAND &&
            b.pages[0].side == PageSideOptions.RIGHT_HAND) {
            a.allowPageShuffle = false;
            b.allowPageShuffle = false;
            b.pages[0].move(LocationOptions.AT_END, a);
            n++;
        }
    }
    return n;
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

// Estilos de párrafo y carácter del número que la galerada cambiaría (mismo nombre, otra
// definición) y los que añadiría
function diferenciasDeEstilos(n, g) {
    var props = ["appliedFont", "fontStyle", "pointSize", "leading", "spaceBefore", "spaceAfter", "firstLineIndent",
                 "leftIndent", "rightIndent", "justification", "capitalization", "tracking", "hyphenation"];
    function valor(e, p) {
        try {
            var v = e[p];
            if (typeof v == "number") return String(Math.round(v * 100) / 100);
            return (v && v.name !== undefined) ? v.name : String(v);
        } catch (x) { return ""; }
    }
    function ruta(e) { var r = e.name, p = e.parent; while (p && p.constructor && /Group$/.test(p.constructor.name)) { r = p.name + "/" + r; p = p.parent; } return r; }
    function mapa(col) { var m = {}; for (var i = 0; i < col.length; i++) m[ruta(col[i])] = col[i]; return m; }
    var cambian = [], nuevos = [];
    // Las medidas, en puntos para el script: cada documento puede trabajar en sus unidades (el
    // número en pt, la galerada en mm: 14,173 pt y 5 mm son la misma sangría)
    var unidad = app.scriptPreferences.measurementUnit;
    app.scriptPreferences.measurementUnit = MeasurementUnits.POINTS;
    try {
        var pares = [[mapa(n.allParagraphStyles), mapa(g.allParagraphStyles)], [mapa(n.allCharacterStyles), mapa(g.allCharacterStyles)]];
        for (var t = 0; t < pares.length; t++) {
            var en = pares[t][0], eg = pares[t][1];
            for (var k in eg) {
                if (/^\[/.test(k)) continue;
                if (!en[k]) { nuevos.push(k); continue; }
                for (var i = 0; i < props.length; i++)
                    if (valor(en[k], props[i]) != valor(eg[k], props[i])) { cambian.push(k); break; }
            }
        }
    } finally { app.scriptPreferences.measurementUnit = unidad; }
    return { cambian: cambian, nuevos: nuevos };
}

(function () {
    if (app.modalState) return "ERROR: InDesign tiene un cuadro de diálogo abierto";
    var modo = ARGS[0], datos = leerJSON(ARGS[1]);
    var antes0 = yaAbiertos();
    var g = abierto(datos.galerada) || abrir(datos.galerada, false), cerrarG = !antes0[g.id];
    var n = abierto(datos.numero), cerrarN = false;
    if (!n) { n = abrir(datos.numero, modo == "aplicar"); cerrarN = modo != "aplicar" && !antes0[n.id]; }
    var o = [];
    try {
        // ---- la sección de la galerada -----------------------------------------------
        var orden = {}, nombres = {};
        for (var i = 0; i < datos.secciones.length; i++) { orden[datos.secciones[i].clave] = i; nombres[datos.secciones[i].clave] = datos.secciones[i].nombre; }
        var clave = g.extractLabel(ETIQUETA);
        if (!clave) for (var i = 0; i < datos.secciones.length; i++) if (tituloEn(g.pages[0], datos.secciones[i].nombre)) clave = datos.secciones[i].clave;
        if (!clave || orden[clave] === undefined)
            return "ERROR: no sé qué sección de la revista es «" + g.name + "» (no lleva la etiqueta de la importación ni el título de una sección en su primera página)";
        // Los estilos se cargan desde el archivo de la galerada: lo que no esté guardado no entraría
        var guardarG = g.modified;

        // ---- lo que ya hay en el número ------------------------------------------------
        // Secciones marcadas: [{clave, ini, fin}] (offsets de página); las páginas de delante de
        // la primera son las comunes.
        var ss = seccionesOrdenadas(n), hay = [];
        for (var k = 0; k < ss.length; k++) {
            var c = ss[k].extractLabel(ETIQUETA);
            if (!c) continue;
            var ini = ss[k].pageStart.documentOffset;
            var fin = (k + 1 < ss.length ? ss[k + 1].pageStart.documentOffset : n.pages.length) - 1;
            // Una sección de InDesign sin etiqueta detrás (subsecciones de la galerada) sigue siendo suya
            for (var k2 = k + 1; k2 < ss.length && !ss[k2].extractLabel(ETIQUETA); k2++)
                fin = (k2 + 1 < ss.length ? ss[k2 + 1].pageStart.documentOffset : n.pages.length) - 1;
            hay.push({ clave: c, ini: ini, fin: fin, galerada: ss[k].extractLabel(GALERADA) });
        }
        var comunes = hay.length ? hay[0].ini : n.pages.length;
        // Página en blanco detrás de las comunes: la marcada o, si alguien la puso a mano, una
        // página vacía justo detrás de las comunes
        var pc = datos.paginas_comunes || comunes, blanca = null;
        for (var i = 0; i < comunes; i++) if (n.pages[i].extractLabel(BLANCA)) blanca = n.pages[i];
        if (!blanca && comunes == pc + 1 && !n.pages[pc].allPageItems.length) blanca = n.pages[pc];
        var hacenFalta = (pc + 1) % 2 != datos.preparar.inicio % 2;     // ¿empezaría en el lado contrario?
        if (!hay.length && datos.paginas_comunes && n.pages.length > datos.paginas_comunes + (blanca ? 1 : 0))
            return "ERROR: «" + n.name + "» tiene " + n.pages.length + " páginas y ninguna sección llevada con la app: el número tiene que empezar " +
                   "solo con las " + datos.paginas_comunes + " páginas comunes (portada, junta, staff y sumario)";
        var viejas = [], anterior = null, misma = null, gnombre = String(g.name).replace(/\.indd$/i, "");
        // La misma: su clave y su galerada (las llevadas antes de marcar la galerada, por la clave)
        for (var i = 0; i < hay.length; i++) if (hay[i].clave == clave && (!hay[i].galerada || comparable(hay[i].galerada) == comparable(gnombre))) misma = hay[i];
        var hermanas = 0;       // otros artículos de la misma sección ya en el número
        for (var i = 0; i < hay.length; i++) if (hay[i].clave == clave && hay[i] !== misma) hermanas++;
        function nombreDe(h) { return (nombres[h.clave] || h.clave) + (h.galerada && h.clave == clave ? " (" + h.galerada + ")" : ""); }
        if (misma) {
            for (var i = misma.ini; i <= misma.fin; i++) viejas.push(n.pages[i].id);
            anterior = misma.ini > 0 ? n.pages[misma.ini - 1].id : null;
        } else {
            // Detrás de la última que va antes en la revista; si no hay, de las páginas comunes
            var tras = comunes - 1;
            // (y detrás de los otros artículos de su misma sección)
            for (var i = 0; i < hay.length; i++) if (orden[hay[i].clave] !== undefined && orden[hay[i].clave] <= orden[clave]) tras = hay[i].fin;
            anterior = tras >= 0 ? n.pages[tras].id : null;
        }

        // ---- resumen ---------------------------------------------------------------------
        var pr = datos.preparar, est = diferenciasDeEstilos(n, g), nDudas = dudasEn(g);
        var ya = []; for (var i = 0; i < hay.length; i++) ya.push(nombreDe(hay[i]));
        o.push("Número: «" + n.name + "» · páginas comunes: " + comunes + " · secciones ya en el número: " + (ya.length ? ya.join(", ") : "ninguna"));
        if (misma) o.push("«" + nombres[clave] + "» ya está (págs. «" + n.pages[misma.ini].name + "»–«" + n.pages[misma.fin].name + "»): sus " +
                          viejas.length + " páginas se cambian por las " + g.pages.length + " de «" + g.name + "»");
        else o.push("«" + nombres[clave] + "» se coloca detrás de la página «" + (anterior ? n.pages.itemByID(anterior).name : "-") + "»: " + g.pages.length + " páginas de «" + g.name + "»" +
                    (hermanas ? " (detrás de " + (hermanas == 1 ? "la otra de la sección, que se queda)" : "las otras " + hermanas + " de la sección, que se quedan)") : ""));
        if (hacenFalta && !blanca) o.push("Página en blanco detrás de las " + pc + " comunes: se añade (el contenido empieza en la " + pr.inicio +
                                          ", impar: tiene que caer en página impar)");
        else if (!hacenFalta && blanca) o.push("Página en blanco detrás de las comunes: se quita (el contenido empieza en la " + pr.inicio + ", par)");
        else if (blanca) o.push("Página en blanco detrás de las comunes: ya está");
        o.push("Foliación: el contenido empieza en la " + pr.inicio + "; variables " + (function () { var a = []; for (var v in pr.variables) a.push(v + " = " + pr.variables[v]); return a.join(", "); })());
        o.push("Estilos de la galerada que se cargan en el número: " + (est.cambian.length ? est.cambian.length + " cambian" : "ninguno cambia") +
               (est.nuevos.length ? "; " + est.nuevos.length + " nuevos (" + est.nuevos.join(", ") + ")" : ""));
        // Un estilo del número que cambia afecta también a las demás secciones ya llevadas
        if (est.cambian.length) o.push("Aviso: estilos del número que cambian con los de la galerada (afecta también a las demás secciones): " +
                                       est.cambian.join(", "));
        var sueltosG = trozosSueltos(g.pages, 0, g.pages.length, historiaDesde(g.pages, 0, g.pages.length));
        for (var i = 0; i < sueltosG.length; i++)
            o.push("Aviso: en la galerada, el texto sigue en un marco que no está enlazado con el anterior (pág. " + sueltosG[i].parentPage.name +
                   ", «" + String(sueltosG[i].contents).substring(0, 30).replace(/[\r\n\u0016]/g, " ") + "…»): enlázalo en la galerada y vuelve a llevarla" +
                   " ⟦marco:" + g.name + "|" + sueltosG[i].id + "⟧");
        if (nDudas) o.push("Aviso: la galerada aún tiene " + nDudas + " dudas marcadas (texto condicional «Duda…»): pasarán al número");
        if (guardarG) o.push("«" + g.name + "» tiene cambios sin guardar: se guardará antes de llevarla");
        if (modo != "aplicar") return o.join("\n");
        if (guardarG) {
            try { g.save(); } catch (e) { return "ERROR: no se ha podido guardar «" + g.name + "»: " + e; }
            o.push("Guardada «" + g.name + "».");
        }

        // ---- aplicar ---------------------------------------------------------------------
        var origenN = n.viewPreferences.rulerOrigin, origenG = g.viewPreferences.rulerOrigin;
        n.viewPreferences.rulerOrigin = RulerOrigin.SPREAD_ORIGIN;
        g.viewPreferences.rulerOrigin = RulerOrigin.SPREAD_ORIGIN;
        // Las medidas, todas en puntos: el número y la galerada pueden trabajar en unidades
        // distintas (y entonces las posiciones de los marcos no casarían)
        var unidadScript = app.scriptPreferences.measurementUnit;
        app.scriptPreferences.measurementUnit = MeasurementUnits.POINTS;
        var desde = -1;
        try {
            app.doScript(function () {
                var archivo = File(datos.galerada), pisar = GlobalClashResolutionStrategy.LOAD_ALL_WITH_OVERWRITE;
                // Al pisar un estilo de objeto, InDesign se lo vuelve a aplicar a todos los marcos
                // del número que lo usan: «Marco 80» lleva la anchura (80 mm) y los de doble
                // columna se quedaban en 80. Se guarda el tamaño de cada marco con estilo (y el de
                // su imagen) y se restaura después.
                var medidas = [], todos = n.allPageItems;
                for (var i = 0; i < todos.length; i++) {
                    try {
                        var it = todos[i];
                        if (it.appliedObjectStyle.id == n.objectStyles[0].id) continue;     // [Ninguno]
                        var gr = null;
                        try { if (it.graphics.length) gr = it.graphics[0]; } catch (e) {}
                        medidas.push({ it: it, gb: it.geometricBounds, gr: gr, grb: gr ? gr.geometricBounds : null });
                    } catch (e) {}
                }
                n.importStyles(ImportFormat.TEXT_STYLES_FORMAT, archivo, pisar);
                n.importStyles(ImportFormat.TABLE_AND_CELL_STYLES_FORMAT, archivo, pisar);
                n.importStyles(ImportFormat.OBJECT_STYLES_FORMAT, archivo, pisar);
                function igual(a, b) { for (var q = 0; q < 4; q++) if (Math.abs(a[q] - b[q]) > 0.01) return false; return true; }
                var restaurados = 0;
                for (var i = 0; i < medidas.length; i++) {
                    var md = medidas[i], cambio = false;
                    try {
                        if (!igual(md.it.geometricBounds, md.gb)) { md.it.geometricBounds = md.gb; cambio = true; }
                        if (md.gr && md.gr.isValid && !igual(md.gr.geometricBounds, md.grb)) { md.gr.geometricBounds = md.grb; cambio = true; }
                    } catch (e) {}
                    if (cambio) restaurados++;
                }
                if (restaurados) o.push("Marcos del número que el estilo de objeto cargado cambiaba de tamaño (p. ej. «Marco 80» a 80 mm): " + restaurados + ", devueltos a como estaban");

                // Página en blanco detrás de las comunes, si hace falta (o fuera, si sobra)
                var ultimaComun = n.pages[pc - 1].getElements()[0];
                if (hacenFalta && !blanca) {
                    blanca = n.pages.add(LocationOptions.AFTER, ultimaComun);
                    try { blanca.appliedMaster = NothingEnum.NOTHING; } catch (e) {}
                } else if (!hacenFalta && blanca) {
                    blanca.remove();
                    blanca = null;
                }
                if (blanca) blanca.insertLabel(BLANCA, "1");
                // Sin secciones delante, la nueva va detrás de las comunes (y de la blanca)
                if (!misma) {
                    var hayAntes = false;
                    for (var i = 0; i < hay.length; i++) if (orden[hay[i].clave] <= orden[clave]) hayAntes = true;
                    if (!hayAntes) anterior = (blanca || ultimaComun).id;
                }

                // Páginas: delante del pliego que sigue a la página «anterior» («detrás de» un
                // pliego los dejaría al revés)
                var todos = g.spreads.itemByRange(g.spreads[0], g.spreads[g.spreads.length - 1]);
                var sig = anterior ? n.pages.itemByID(anterior).parent.index + 1 : 0;
                if (sig < n.spreads.length) todos.duplicate(LocationOptions.BEFORE, n.spreads[sig]);
                else todos.duplicate(LocationOptions.AT_END, n);
                for (var i = viejas.length - 1; i >= 0; i--) n.pages.itemByID(viejas[i]).remove();
                desde = anterior ? n.pages.itemByID(anterior).documentOffset + 1 : 0;
                var nuevas = [];
                for (var i = desde; i < desde + g.pages.length; i++) nuevas.push(n.pages[i].getElements()[0]);

                // Pliegos de dos desde aquí (los de delante, portada…, como estén)
                var desdeS = nuevas[0].parent.index > 0 ? nuevas[0].parent.index - 1 : 0;
                for (var i = desdeS; i < n.spreads.length; i++) try { n.spreads[i].allowPageShuffle = true; } catch (e) {}

                // Columnas otra vez enlazadas
                // Solo los marcos que en la galerada eran del hilo del texto principal (misma página y
                // posición): un marco aparte (p. ej. el Abstract en otra tabla, puesto a mano) no se
                // encadena; si se encadenara, su historia se juntaría con el texto y el primer párrafo
                // («Introducción») tomaría el estilo del último de ese marco.
                // Cada marco del hilo de la galerada: su página, su posición respecto a la página y su
                // texto. Un marco del número es del hilo si en su página hay uno de la galerada en el
                // mismo sitio (±1 pt: al duplicar, las posiciones pueden moverse unas milésimas y un
                // redondeo exacto lo perdía) o con el mismo texto (al duplicar, cada trozo del hilo
                // conserva el suyo).
                var gh = historiaDesde(g.pages, 0, g.pages.length), delHilo = {};
                function posMarco(f) {
                    var b = f.geometricBounds, pb = f.parentPage.bounds;
                    return [b[0] - pb[0], b[1] - pb[1], b[2] - pb[0], b[3] - pb[1]];
                }
                if (gh) {
                    var tc = gh.textContainers;
                    for (var i = 0; i < tc.length; i++) {
                        try {
                            var pi = tc[i].parentPage.documentOffset;
                            (delHilo[pi] = delHilo[pi] || []).push({ pos: posMarco(tc[i]), texto: String(tc[i].contents) });
                        } catch (e) {}
                    }
                }
                function esDelHilo(pi, f) {
                    var l = delHilo[pi];
                    if (!l) return false;
                    var p = posMarco(f), t = String(f.contents);
                    for (var k = 0; k < l.length; k++) {
                        var igual = true;
                        for (var q = 0; q < 4 && igual; q++) if (Math.abs(l[k].pos[q] - p[q]) > 1) igual = false;
                        if (igual || (t.length > 20 && t == l[k].texto)) return true;
                    }
                    return false;
                }
                var cols = [];
                for (var i = 0; i < nuevas.length; i++) {
                    var c = [];
                    var nf = nuevas[i].textFrames.everyItem().getElements();
                    for (var j = 0; j < nf.length; j++) {
                        var f = nf[j];
                        if (f.label) continue;                    // portadilla, cornisa, filiación…
                        if (esDelHilo(i, f)) c.push(f);        // las columnas del texto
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

                // Cornisa de la sección (de la maestra de la galerada) en las páginas interiores
                var mg = g.pages.length > 1 ? g.pages[1].appliedMaster : null, re = new RegExp("^\\s*" + escapar(nombres[clave]), "i");
                if (mg) for (var i = 1; i < nuevas.length; i++) {
                    var p = nuevas[i], izq = p.side == PageSideOptions.LEFT_HAND;
                    var mp = mg.pages[izq ? 0 : mg.pages.length - 1], mb = mp.bounds, pb = p.bounds;
                    for (var j = 0; j < mp.textFrames.length; j++) {
                        var f = mp.textFrames[j];
                        if (!re.test(f.contents)) continue;
                        var gb = f.geometricBounds, dup = f.duplicate(p);
                        dup.geometricBounds = [gb[0] - mb[0] + pb[0], gb[1] - mb[1] + pb[1], gb[2] - mb[0] + pb[0], gb[3] - mb[1] + pb[1]];
                    }
                }

                // La sección nueva queda marcada
                var sn = null, ss2 = seccionesOrdenadas(n);
                for (var k = 0; k < ss2.length; k++) if (ss2[k].pageStart.documentOffset == desde) sn = ss2[k];
                if (!sn) sn = n.sections.add(nuevas[0]);
                sn.insertLabel(ETIQUETA, clave);
                sn.insertLabel(GALERADA, gnombre);

                // Foliación: la primera sección marcada empieza en «inicio»; las de detrás siguen
                ss2 = seccionesOrdenadas(n);
                var primera = true;
                for (var k = 0; k < ss2.length; k++) {
                    var marcada = !!ss2[k].extractLabel(ETIQUETA);
                    if (primera && !marcada) continue;          // páginas comunes: como estén
                    if (primera) { ss2[k].continueNumbering = false; ss2[k].pageNumberStart = pr.inicio; primera = false; }
                    else ss2[k].continueNumbering = true;
                }
                for (var nombre in pr.variables) {
                    var v = n.textVariables.itemByName(nombre);
                    if (v.isValid && v.variableType == VariableTypes.CUSTOM_TEXT_TYPE) v.variableOptions.contents = pr.variables[nombre];
                }
                unirPliegos(n);
            }, ScriptLanguage.JAVASCRIPT, [], UndoModes.ENTIRE_SCRIPT, "Llevar «" + nombres[clave] + "» al número");
        } finally {
            try { n.viewPreferences.rulerOrigin = origenN; } catch (e) {}
            try { g.viewPreferences.rulerOrigin = origenG; } catch (e) {}
            app.scriptPreferences.measurementUnit = unidadScript;
        }

        var h = historiaDesde(n.pages, desde, desde + g.pages.length), gh2 = historiaDesde(g.pages, 0, g.pages.length);
        var igual = h && gh2 && String(h.contents) == String(gh2.contents);
        o.push("Hecho: «" + nombres[clave] + "» va de la «" + n.pages[desde].name + "» a la «" + n.pages[desde + g.pages.length - 1].name +
               "»; el número, de la «" + n.pages[0].name + "» a la «" + n.pages[n.pages.length - 1].name + "».");
        o.push(igual ? "Texto comprobado: igual que en la galerada (" + h.paragraphs.length + " párrafos, enlazado en " + h.textContainers.length + " marcos)."
                     : "Aviso: el texto no ha quedado igual que en la galerada: revísalo (Cmd+Z lo deshace todo)" +
                       (h ? " ⟦marco:" + n.name + "|" + h.textContainers[0].id + "⟧" : ""));
        // Y párrafo a párrafo, el mismo estilo de párrafo que en la galerada (si casan uno a uno, sin
        // contar las anclas de tabla: así se ve también un marco ajeno juntado con el texto)
        var pn = h && gh2 ? h.paragraphs.everyItem().getElements() : [], pgal = gh2 ? gh2.paragraphs.everyItem().getElements() : [];
        var casan = pn.length && pn.length == pgal.length;
        for (var i = 0; casan && i < pn.length; i++)
            if (String(pn[i].contents).replace(/\u0016/g, "") != String(pgal[i].contents).replace(/\u0016/g, "")) casan = false;
        if (casan) {
            var distintos = [];
            for (var i = 0; i < pn.length; i++) {
                var en = rutaEstilo(pn[i].appliedParagraphStyle), eg = rutaEstilo(pgal[i].appliedParagraphStyle);
                if (en != eg) distintos.push({ p: pn[i], antes: eg, ahora: en });
            }
            for (var i = 0; i < distintos.length && i < 10; i++) {
                var x = distintos[i], pag = "";
                try { pag = x.p.parentTextFrames[0].parentPage.name; } catch (e) {}
                o.push("Aviso: estilo de párrafo distinto del de la galerada" + (pag ? " (pág. " + pag + ")" : "") + ": «" +
                       String(x.p.contents).substring(0, 40).replace(/[\r\n\u0016]/g, " ") + "…»: ⟪" + x.antes + "⟫ → ⟪" + x.ahora + "⟫" +
                       (pag ? " ⟦pagina:" + n.name + "|" + pag + "⟧" : ""));
            }
            if (distintos.length > 10) o.push("Aviso: y " + (distintos.length - 10) + " párrafos más con el estilo distinto del de la galerada");
        }
        var sueltosN = trozosSueltos(n.pages, desde, desde + g.pages.length, h);
        for (var i = 0; i < sueltosN.length; i++)
            o.push("Aviso: marco del texto sin enlazar con el anterior (pág. " + sueltosN[i].parentPage.name + ", «" +
                   String(sueltosN[i].contents).substring(0, 30).replace(/[\r\n\u0016]/g, " ") + "…») ⟦marco:" + n.name + "|" + sueltosN[i].id + "⟧");
        var ultimoN = h ? h.textContainers[h.textContainers.length - 1] : null;
        if (ultimoN && ultimoN.overflows) o.push("Aviso: sobra texto al final de la sección ⟦marco:" + n.name + "|" + ultimoN.id + "⟧");
        o.push("Sin guardar: revisa el número y guárdalo (un Cmd+Z lo deshace todo).");
    } catch (e) {
        o.push("ERROR: " + e + " (línea " + e.line + ")");
    } finally {
        if (cerrarN) n.close(SaveOptions.NO);
        if (cerrarG) g.close(SaveOptions.NO);
    }
    return o.join("\n");
})();
