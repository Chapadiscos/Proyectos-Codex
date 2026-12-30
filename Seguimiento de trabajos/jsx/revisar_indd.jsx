// «Seguimiento de trabajos»: lee de cada .indd páginas, desbordes, vínculos, marcas (texto
// condicional de dudas) y menciones de «código QR». SOLO LECTURA:
// - Si el documento ya está abierto en InDesign, se lee el abierto y no se toca ni se cierra.
// - Si no, se abre sin ventana y se cierra sin guardar.
// - Si está abierto en otro equipo (hay un .idlk y no está en este InDesign), se salta.
// - No usa Buscar/Cambiar (no toca las preferencias de búsqueda del usuario).
// - Solo cuenta lo que está en las páginas de los pliegos: lo que hay fuera (zona gris) o en las maestras no se
//   imprime tal cual y no se revisa (petición del usuario, 2026-12-14: «solo lo maquetado en los pliegos»).
// - Número de revista («Llevar al número» de Crear Publicación etiqueta cada sección de InDesign con su clave,
//   extractLabel("seccion")): además del total, devuelve lo de cada sección en «secciones», con la clave de la
//   sección («comunicacion»; si se repite, la segunda por orden de páginas es «comunicacion#2»).
// - Enlaces de los vídeos: cada pie «Vídeo N.M:» de las páginas, con el hipervínculo de su grupo (pie + QR), de su QR
//   o de su texto. Falta si no tiene, si dice «PENDIENTE» o si repite el de un vídeo anterior (el QR copiado del
//   anterior mientras llega el enlace nuevo).
// Argumentos (app.doScript): [archivo con una ruta por línea, archivo JSON de salida].

(function (ARGS) {
    // Condiciones que no son dudas: «Risk word» y las de ajuste a mano del panel Viudas Huérfanas («VH · Apretado 1»…)
    function ignorar(n) { return n == "Risk word" || /^VH\s*\u00B7/.test(n); }
    var RE_QR = /c[oó]digos?\s+QR/gi;
    // Referencias a otros capítulos: «capítulo 12», «capítulos 5 y 6», «cap. 3» (no los títulos «CAPÍTULO 3»)
    // Y también (2026-12-30): apartados («apartado 12.7.3»), figuras, tablas y vídeos con número de capítulo
    // («Figura 7.6», «Vídeo 13.3»; la app deja solo las de otros capítulos) y anexos.
    var RE_REFS = [
        { tipo: "capitulo", re: /\b(cap[íi]tulos?|cap\.)\s+(\d+)((\s*(,|y|e|-|–|a)\s*\d+)*)/gi },
        { tipo: "apartado", re: /\b(apartados?|secci[oó]n|secciones|ep[ií]grafes?)\s+(\d+(\.\d+)*)((\s*(,|y|e|-|–|a)\s*\d+(\.\d+)*)*)/gi },
        { tipo: "figura", re: /\b(figuras?|figs?\.|tablas?|v[íi]deos?)\s+(\d+\.\d+[a-zA-Z]?)((\s*(,|y|e|-|–|a)\s*(\d+\.)?\d+[a-zA-Z]?)*)/gi },
        { tipo: "anexo", re: /\b(anexos?)\b(\s+([IVX]+|\d+|[A-Z])\b)?/gi }
    ];
    // Números de capítulo a los que apunta una referencia: «12.7.3» → 12; «7.6 y 7.8» → 7; «apartado 9» → ninguno
    function capitulosDe(tipo, m) {
        var r = [];
        if (tipo == "capitulo") {
            var ns = (m[2] + m[3]).match(/\d+/g);
            for (var i = 0; i < ns.length; i++) r.push(parseInt(ns[i], 10));
        } else if (tipo == "apartado" || tipo == "figura") {
            var todos = m[0].match(/\d+\.\d+/g) || [];
            for (var j = 0; j < todos.length; j++) {
                var n = parseInt(todos[j], 10), ya = false;
                for (var k = 0; k < r.length; k++) if (r[k] == n) ya = true;
                if (!ya) r.push(n);
            }
        }
        return r;
    }
    // «figura», «tabla» o «video» según la palabra
    function tipoDe(tipo, palabra) {
        if (tipo != "figura") return tipo;
        if (/^tab/i.test(palabra)) return "tabla";
        if (/^v/i.test(palabra)) return "video";
        return "figura";
    }

    function json(v) {
        if (v === null || v === undefined) return "null";
        if (typeof v == "number") return isFinite(v) ? String(v) : "null";
        if (typeof v == "boolean") return v ? "true" : "false";
        if (typeof v == "string") {
            var r = "";
            for (var i = 0; i < v.length; i++) {
                var c = v.charAt(i), n = v.charCodeAt(i);
                if (c == "\"") r += "\\\""; else if (c == "\\") r += "\\\\";
                else if (n < 32 || n == 0x2028 || n == 0x2029) { var h = n.toString(16); r += "\\u" + "0000".substr(h.length) + h; }
                else r += c;
            }
            return "\"" + r + "\"";
        }
        if (v instanceof Array) { var a = []; for (var i = 0; i < v.length; i++) a.push(json(v[i])); return "[" + a.join(",") + "]"; }
        var o = [];
        for (var k in v) if (v.hasOwnProperty(k)) o.push(json(k) + ":" + json(v[k]));
        return "{" + o.join(",") + "}";
    }
    function lista(x) { return x instanceof Array ? x : [x]; }

    function bloqueadoFuera(f) {
        var raiz = "~" + decodeURI(f.name).replace(/\.indd$/i, "").toLowerCase() + "~";
        var ls = Folder(f.parent).getFiles("*.idlk");
        for (var i = 0; i < ls.length; i++) if (decodeURI(ls[i].name).toLowerCase().indexOf(raiz) == 0) return true;
        return false;
    }

    function abierto(f) {
        for (var i = 0; i < app.documents.length; i++) {
            try { if (app.documents[i].fullName.fsName == f.fsName) return app.documents[i]; } catch (e) {}
        }
        return null;
    }

    // Página de un objeto. Dentro de grupos, parentPage puede venir vacío aunque esté en una página:
    // se sube al objeto de primer nivel y, si hace falta, se mira con qué página se solapa.
    // Fuera de las páginas: «mesa»; en una página maestra: «maestra X».
    function paginaDe(obj) { var p = paginaY(obj); return typeof p == "string" ? p : p.name; }
    // La página (objeto Page) o el texto «mesa» / «maestra X»
    function paginaY(obj) {
        try { if (obj.parentPage) return obj.parentPage; } catch (e) {}
        var top = obj;
        try {
            while (top.parent && !(top.parent instanceof Spread) && !(top.parent instanceof MasterSpread)) {
                if (top.parent instanceof Character || top.parent instanceof Story || top.parent instanceof Document) break;
                top = top.parent;
            }
        } catch (e) {}
        try { if (top.parentPage) return top.parentPage; } catch (e) {}
        try {
            var sp = top.parent, gb = top.geometricBounds;
            for (var i = 0; i < sp.pages.length; i++) {
                var b = sp.pages[i].bounds;
                if (gb[1] < b[3] && gb[3] > b[1] && gb[0] < b[2] && gb[2] > b[0])
                    return sp instanceof MasterSpread ? "maestra " + sp.pages[i].name : sp.pages[i];
            }
            if (sp instanceof MasterSpread) return "maestra " + sp.name;
        } catch (e) {}
        return "mesa";
    }

    function enPagina(obj) {
        var p = paginaDe(obj);
        return p != "mesa" && p != "?" && p.indexOf("maestra") != 0;
    }

    // La historia se ve en alguna página (alguno de sus marcos está en una página)
    function historiaEnPagina(st) {
        try {
            var tc = st.textContainers;
            for (var k = 0; k < tc.length; k++) if (enPagina(tc[k])) return true;
        } catch (e) {}
        return false;
    }

    // Todos los textos que se ven en las páginas: historias, celdas de tabla y notas al pie.
    function contenedores(d) {
        var r = [], ss = d.stories.everyItem().getElements();
        for (var s = 0; s < ss.length; s++) {
            if (!historiaEnPagina(ss[s])) continue;
            r.push(ss[s]);
            for (var t = 0; t < ss[s].tables.length; t++) {
                var cs = ss[s].tables[t].cells.everyItem().getElements();
                for (var c = 0; c < cs.length; c++) r.push(cs[c].texts[0]);
            }
            for (var f = 0; f < ss[s].footnotes.length; f++) r.push(ss[s].footnotes[f].texts[0]);
        }
        return r;
    }

    // Secciones etiquetadas del número: [{clave, paginas, primera, ultima, …}] por índice de sección de InDesign
    // (null si el documento no tiene ninguna sección etiquetada).
    function seccionesDe(d) {
        var hay = false, orden = [], r = [];
        for (var i = 0; i < d.sections.length; i++) {
            var se = d.sections[i], et = "";
            try { et = se.extractLabel("seccion"); } catch (e) {}
            if (et) hay = true;
            var ini = se.pageStart, ult = null;
            try { ult = d.pages[ini.documentOffset + se.length - 1]; } catch (e) {}
            r.push({ clave: et, paginas: se.length, primera: ini.name, ultima: ult ? ult.name : "",
                     desbordes: [], perdidos: [], modificados: [], marcas: {}, qr: [], referencias: [], videos: [] });
            orden.push({ i: i, offset: ini.documentOffset });
        }
        if (!hay) return null;
        // Claves repetidas: «#2», «#3»… por orden de páginas (el índice de InDesign no sigue las páginas)
        orden.sort(function (a, b) { return a.offset - b.offset; });
        var cuenta = {};
        for (var k = 0; k < orden.length; k++) {
            var x = r[orden[k].i];
            if (!x.clave) continue;
            cuenta[x.clave] = (cuenta[x.clave] || 0) + 1;
            if (cuenta[x.clave] > 1) x.clave += "#" + cuenta[x.clave];
        }
        return r;
    }

    // Objeto de primer nivel del pliego (sube por los grupos)
    function primerNivel(o) {
        var t = o;
        try {
            while (t.parent && !(t.parent instanceof Spread) && !(t.parent instanceof MasterSpread)) {
                if (t.parent instanceof Character || t.parent instanceof Story || t.parent instanceof Document) break;
                t = t.parent;
            }
        } catch (e) {}
        return t;
    }
    function numeroVideo(a, b) {
        var x = a.split("."), y = b.split(".");
        for (var i = 0; i < Math.max(x.length, y.length); i++) {
            var p = parseInt(x[i] || "0", 10), q = parseInt(y[i] || "0", 10);
            if (p != q) return p - q;
        }
        return 0;
    }
    function enlacesVideos(d, r, sec) {
        var porObjeto = {}, textos = [];
        var hs = d.hyperlinks;
        for (var i = 0; i < hs.length; i++) {
            var u = "", s = null;
            try { var x = hs[i].destination; u = x instanceof HyperlinkURLDestination ? String(x.destinationURL) : String(x.name); } catch (e) {}
            try { s = hs[i].source; } catch (e) { continue; }
            try {
                if (s instanceof HyperlinkPageItemSource) {
                    var pi = s.sourcePageItem, top = primerNivel(pi);
                    porObjeto[pi.id] = u;
                    if (!porObjeto[top.id]) porObjeto[top.id] = u;
                } else if (s instanceof HyperlinkTextSource) {
                    var st = s.sourceText;
                    textos.push({ c: st.parent.toSpecifier(), a: st.index, b: st.index + st.length, u: u });
                }
            } catch (e) {}
        }
        // Pies: párrafos que empiezan por «Vídeo N.M:» (en su propio marco junto al QR, o aún dentro del texto)
        var pies = [], vistos = {}, cs = contenedores(d), RE = /(^|\r)[ \t]*V[íi]deo\s+(\d+(?:\.\d+)*)\s*[:.]/gi;
        for (var k = 0; k < cs.length; k++) {
            var cont = cs[k], texto, spec;
            try { texto = String(cont.contents); spec = cont instanceof Story ? cont.toSpecifier() : cont.parent.toSpecifier(); } catch (e) { continue; }
            RE.lastIndex = 0;
            var m;
            while ((m = RE.exec(texto)) !== null) {
                var ini = m.index + m[1].length, fin = texto.indexOf("\r", ini); if (fin < 0) fin = texto.length;
                var mq = null;
                try { mq = cont.characters[ini].parentTextFrames[0]; } catch (e) {}
                if (!mq || !enPagina(mq) || vistos[m[2]]) continue;
                vistos[m[2]] = true;
                var top = primerNivel(mq), u = porObjeto[mq.id] || porObjeto[top.id] || "";
                for (var t = 0; t < textos.length && !u; t++) if (textos[t].c == spec && textos[t].a < fin && textos[t].b > ini) u = textos[t].u;
                if (!u && top instanceof Group) {
                    try { var hijos = top.allPageItems; for (var h = 0; h < hijos.length && !u; h++) u = porObjeto[hijos[h].id] || ""; } catch (e) {}
                }
                pies.push({ v: m[2], pagina: paginaDe(mq), url: u, obj: mq });
            }
        }
        pies.sort(function (a, b) { return numeroVideo(a.v, b.v); });
        var primero = {};
        for (var i = 0; i < pies.length; i++) {
            var p = pies[i], o = { video: p.v, pagina: p.pagina, url: p.url, estado: "ok" };
            if (!p.url) o.estado = "sin_enlace";
            else if (/pendiente/i.test(p.url)) o.estado = "pendiente";
            else if (primero[p.url]) { o.estado = "repetido"; o.repite = primero[p.url]; }
            else primero[p.url] = p.v;
            r.videos.push(o);
            var sx = sec(p.obj); if (sx) sx.videos.push(o);
        }
    }

    function leer(d, deUsuario) {
        var secs = seccionesDe(d);
        // Sección (del número) en la que está un objeto, o null
        function sec(obj) {
            if (!secs || !obj) return null;
            try { var p = paginaY(obj); if (typeof p != "string") return secs[p.appliedSection.index]; } catch (e) {}
            return null;
        }
        var r = { abierto: deUsuario, sinGuardar: false, paginas: d.pages.length,
                  primera: "", ultima: "", desbordes: [], perdidos: [], modificados: [], marcas: {}, qr: [], referencias: [], videos: [] };
        try { r.sinGuardar = deUsuario && d.modified; } catch (e) {}
        if (d.pages.length) { r.primera = d.pages[0].name; r.ultima = d.pages[d.pages.length - 1].name; }

        // Desbordes: caracteres que no caben en el último marco de la historia
        var ss = d.stories.everyItem().getElements();
        for (var s = 0; s < ss.length; s++) {
            var st = ss[s];
            try {
                if (!st.overflows) continue;
                var tc = st.textContainers, dentro = 0, ultimo = tc[tc.length - 1];
                if (!enPagina(ultimo)) continue;
                for (var k = 0; k < tc.length; k++) dentro += tc[k].characters.length;
                var sobran = st.characters.length - dentro;
                var muestra = "";
                try { muestra = String(st.characters.itemByRange(dentro, Math.min(dentro + 60, st.characters.length - 1)).contents); } catch (e) {}
                var dsb = { pagina: paginaDe(ultimo), caracteres: sobran, texto: muestra.replace(/[\r\n]+/g, " "), id: ultimo.id };
                r.desbordes.push(dsb);
                var sx = sec(ultimo); if (sx) sx.desbordes.push(dsb);
            } catch (e) {}
        }

        // Vínculos
        var ls = d.links.everyItem().getElements();
        for (var i = 0; i < ls.length; i++) {
            try {
                // ¿Dónde está lo vinculado? Imagen → su marco; texto colocado → su historia
                var pad = ls[i].parent, visible = true, donde = null;
                if (pad instanceof Story) {
                    visible = historiaEnPagina(pad);
                    try { donde = pad.textContainers[0]; } catch (e) {}
                } else if (pad && pad.parent) { visible = enPagina(pad.parent); donde = pad.parent; }
                if (!visible) continue;
                var stt = ls[i].status, sl = sec(donde);
                if (stt == LinkStatus.LINK_MISSING || stt == LinkStatus.LINK_INACCESSIBLE) {
                    r.perdidos.push(ls[i].name); if (sl) sl.perdidos.push(ls[i].name);
                } else if (stt == LinkStatus.LINK_OUT_OF_DATE) {
                    r.modificados.push(ls[i].name); if (sl) sl.modificados.push(ls[i].name);
                }
            } catch (e) {}
        }

        // Marcas (tramos seguidos de texto condicional, por condición) y «código QR»
        var hayCondiciones = false;
        for (var c = 0; c < d.conditions.length; c++) if (!ignorar(d.conditions[c].name)) hayCondiciones = true;
        // Orígenes de hipervínculos de texto y de referencias cruzadas: [contenedor, inicio, fin]
        var fuentes = [];
        function anotarFuentes(col) {
            for (var i = 0; i < col.length; i++) {
                try { var st = col[i].sourceText; fuentes.push({ c: st.parent.toSpecifier(), a: st.index, b: st.index + st.length }); } catch (e) {}
            }
        }
        anotarFuentes(d.hyperlinkTextSources);
        try { anotarFuentes(d.crossReferenceSources); } catch (e) {}
        // ¿Hay un origen de hipervínculo sobre [a, b) del contenedor? (historia, o celda / nota: su padre)
        function enlazada(cont, a, b) {
            var c;
            try { c = cont instanceof Story ? cont.toSpecifier() : cont.parent.toSpecifier(); } catch (e) { return false; }
            for (var i = 0; i < fuentes.length; i++) if (fuentes[i].c == c && fuentes[i].a < b && fuentes[i].b > a) return true;
            return false;
        }
        var cs = contenedores(d);
        for (var k = 0; k < cs.length; k++) {
            var cont = cs[k], texto;
            try { texto = String(cont.contents); } catch (e) { continue; }
            RE_QR.lastIndex = 0;
            var m;
            while ((m = RE_QR.exec(texto)) !== null) {
                var pg = "?", mq = null;
                try { mq = cont.characters[m.index].parentTextFrames[0]; pg = paginaDe(mq); } catch (e) {}
                if (pg != "mesa" && pg.indexOf("maestra") != 0) {
                    r.qr.push(pg);
                    var sq = sec(mq); if (sq) sq.qr.push(pg);
                }
            }
            // Referencias (capítulos, apartados, figuras/tablas/vídeos, anexos): ¿tienen ya hipervínculo o referencia cruzada?
            for (var rr = 0; rr < RE_REFS.length; rr++) {
                var RE = RE_REFS[rr].re, tipo0 = RE_REFS[rr].tipo;
                RE.lastIndex = 0;
                while ((m = RE.exec(texto)) !== null) {
                    if (m[1] == m[1].toUpperCase() && m[1].length > 4) continue;   // «CAPÍTULO 3», «ANEXO»: un título
                    // Citas de la bibliografía («Springer; 2006. Capítulo 2», «En: …»): no son capítulos de este libro
                    // (en ExtendScript, "".split() da [] y pop() undefined: de ahí el || "")
                    var antes = texto.substring(Math.max(0, m.index - 160), m.index).split(/[\r\n]/).pop() || "";
                    if (/\b(1[89]|20)\d{2}[a-z]?\s*[.;:,)]\s*$/.test(antes) || /(\bEn:|\bIn:|\bEds?\.|\bpp\.|\bed\.)/i.test(antes)) continue;
                    try { if (/biblio|referenc|lectura/i.test(cont.characters[m.index].appliedParagraphStyle.name)) continue; } catch (e) {}
                    if (tipo0 == "anexo") {
                        // Un párrafo que es solo «Anexo 1» es el título del anexo, no una referencia
                        var despues = texto.substring(m.index + m[0].length).split(/[\r\n]/)[0] || "";
                        // (y «Anexo. Catálogo de…» al principio del párrafo, también)
                        if (antes.replace(/\s/g, "") == "" && (despues.replace(/[\s.:]/g, "").length < 3 || /^[.:]/.test(despues))) continue;
                    }
                    var pgr = "?", enl = false, mr = null;
                    try {
                        mr = cont.characters[m.index].parentTextFrames[0];
                        pgr = paginaDe(mr);
                        enl = enlazada(cont, m.index, m.index + m[0].length);
                    } catch (e) {}
                    if (pgr == "mesa" || pgr.indexOf("maestra") == 0) continue;
                    var ref = { tipo: tipoDe(tipo0, m[1]), texto: m[0], capitulos: capitulosDe(tipo0, m), pagina: pgr, enlazado: enl,
                                contexto: texto.substr(Math.max(0, m.index - 45), m[0].length + 90).replace(/[\r\n\t]+/g, " ") };
                    r.referencias.push(ref);
                    var sr = sec(mr); if (sr) sr.referencias.push(ref);
                }
            }
            if (!hayCondiciones) continue;
            var tr = cont.textStyleRanges, n;
            try { n = tr.length; } catch (e) { continue; }
            if (!n) continue;
            var conds;
            if (n == 1) conds = [tr[0].appliedConditions]; else conds = tr.everyItem().appliedConditions;
            var previa = "";
            for (var i = 0; i < n; i++) {
                var cc = conds[i], nombres = [];
                for (var j = 0; j < cc.length; j++) if (!ignorar(cc[j].name)) nombres.push(cc[j].name);
                var clave = nombres.sort().join("|");
                if (clave && clave != previa) {
                    var sm = null;
                    if (secs) { try { sm = sec(tr[i].parentTextFrames[0]); } catch (e) {} }
                    for (var j = 0; j < nombres.length; j++) {
                        r.marcas[nombres[j]] = (r.marcas[nombres[j]] || 0) + 1;
                        if (sm) sm.marcas[nombres[j]] = (sm.marcas[nombres[j]] || 0) + 1;
                    }
                }
                previa = clave;
            }
        }
        enlacesVideos(d, r, sec);
        if (secs) r.secciones = secs;
        return r;
    }

    var fl = File(ARGS[0]), salida = File(ARGS[1]);
    fl.encoding = "UTF-8"; fl.open("r"); var rutas = fl.read().split("\n"); fl.close();
    var antes = app.scriptPreferences.userInteractionLevel;
    app.scriptPreferences.userInteractionLevel = UserInteractionLevels.NEVER_INTERACT;
    var res = [];
    try {
        for (var i = 0; i < rutas.length; i++) {
            var ruta = rutas[i];
            if (!ruta) continue;
            var f = File(ruta), item = { ruta: ruta };
            if (!f.exists) { item.error = "No existe"; res.push(item); continue; }
            var d = abierto(f), mio = false;
            if (!d) {
                if (bloqueadoFuera(f)) { item.error = "Abierto en otro equipo: no se abre"; res.push(item); continue; }
                try { d = app.open(f, false); mio = true; } catch (e) { item.error = "No se pudo abrir: " + e; res.push(item); continue; }
            }
            try {
                var r = leer(d, !mio);
                for (var k in r) if (r.hasOwnProperty(k)) item[k] = r[k];
            } catch (e) { item.error = "Error al leer: " + e + " (línea " + e.line + ")"; }
            if (mio) { try { d.close(SaveOptions.NO); } catch (e) {} }
            res.push(item);
        }
    } finally {
        app.scriptPreferences.userInteractionLevel = antes;
    }
    salida.encoding = "UTF-8";
    salida.open("w"); salida.write(json(res)); salida.close();
    return "ok " + res.length;
})(arguments);
