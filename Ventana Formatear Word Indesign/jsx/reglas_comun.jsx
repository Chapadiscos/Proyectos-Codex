// Piezas comunes de las reglas ortotipográficas (publicaciones/ortotipografia.toml): las usan
// ortotipografia.jsx (simular / aplicar todo) y revisar_correcciones.jsx (una a una).

// «Grupo/Subgrupo/Estilo»; la barra del propio nombre va con «\» («Ladillo Resumen\/Abstract»).
function rutaEstilo(est) {
    function n(x) { return x.name.replace(/\//g, "\\/"); }
    var r = n(est), p = est.parent;
    while (p && p.constructor && p.constructor.name == "ParagraphStyleGroup") { r = n(p) + "/" + r; p = p.parent; }
    return r;
}

// ¿El estilo está en la lista? Vale el nombre completo («Tabla/Pie tabla»), el nombre solo
// («Pie tabla») o un grupo entero («Tabla» abarca todos los estilos del grupo Tabla).
function enLista(est, lista) {
    for (var k = 0; k < lista.length; k++)
        if (est == lista[k] || est.split("/").pop() == lista[k] || est.indexOf(lista[k] + "/") == 0) return true;
    return false;
}

// Estilo de carácter de la maqueta para un párrafo de ese estilo. `estilos` sale de
// maqueta-base.toml: {caracter: {cursiva: "46 Light Italic", ...}, por_grupo: {Grupo: {...}}}
// ("" en un grupo = no aplicar).
function estiloCaracter(d, estilos, estPar, clave) {
    var nombre = estilos.caracter[clave], grupo = estPar.indexOf("/") >= 0 ? estPar.split("/")[0] : estPar;
    var pg = estilos.por_grupo[grupo];
    if (pg && pg[clave] !== undefined) nombre = pg[clave];
    if (!nombre) return null;
    var todos = d.allCharacterStyles;
    for (var i = 0; i < todos.length; i++) if (todos[i].name == nombre) return todos[i];
    return null;
}

function opcionesGrep() {
    var op = app.findChangeGrepOptions;
    op.includeFootnotes = true; op.includeHiddenLayers = false; op.includeLockedLayersForFind = false;
    op.includeLockedStoriesForFind = false; op.includeMasterPages = false;
}

// Lo que encuentra una regla GREP y le toca cambiar: [{t: Text, ec: estilo de carácter (reglas
// con «estilo»)}], con los filtros solo / excluir / excluir_texto aplicados.
// ambito: dónde buscar (por defecto, todo el documento; un párrafo tras una corrección)
var RAIZ_REGLAS = File($.fileName).parent.parent;     // carpeta del proyecto (este .jsx está en jsx/)

// Texto en JSON (ExtendScript no trae JSON.stringify).
function enJSON(v) {
    if (v instanceof Array) { var a = []; for (var i = 0; i < v.length; i++) a.push(enJSON(v[i])); return "[" + a.join(",") + "]"; }
    if (v && typeof v == "object") { var a = []; for (var k in v) a.push(enJSON(String(k)) + ":" + enJSON(v[k])); return "{" + a.join(",") + "}"; }
    var s = String(v), o = '"';
    for (var i = 0; i < s.length; i++) {
        var c = s.charCodeAt(i);
        if (c == 34 || c == 92) o += "\\" + s.charAt(i);
        else if (c < 32 || c > 126) { var h = c.toString(16); while (h.length < 4) h = "0" + h; o += "\\u" + h; }
        else o += s.charAt(i);
    }
    return o + '"';
}

// Las excepciones de una regla (excluir_texto, excluir_antes, excluir_antes_nombre) para todos
// los casos de una vez, con Python (excepciones.py): en ExtendScript esas expresiones tardaban
// unos 90 ms cada una y alguna se quedaba horas con ciertos textos («(tabla 12.2 y figura…»
// con «Coma decimal») e InDesign se colgaba. casos: [{t: párrafo} y/o {a: lo de delante}].
// Devuelve [true si queda fuera, ...].
function excepcionesPython(rg, casos) {
    var tmp = Folder.temp.fsName, ent = File(tmp + "/formatear_word_excepciones.json"), sal = File(tmp + "/formatear_word_excepciones_res.json");
    ent.encoding = "UTF-8"; ent.open("w");
    ent.write(enJSON({ excluir_texto: rg.excluir_texto || [], excluir_antes: rg.excluir_antes || "",
                       excluir_antes_nombre: rg.excluir_antes_nombre || "", casos: casos }));
    ent.close();
    if (sal.exists) sal.remove();
    function q(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }
    var orden = q("/Library/Frameworks/Python.framework/Versions/3.14/bin/python3") + " -I " + q(RAIZ_REGLAS.fsName + "/excepciones.py") +
                " " + q(ent.fsName) + " " + q(sal.fsName) + " 2>&1";
    app.doScript('do shell script "' + orden.replace(/\\/g, "\\\\").replace(/"/g, '\\"') + '"', ScriptLanguage.APPLESCRIPT_LANGUAGE);
    sal.encoding = "UTF-8";
    if (!sal.open("r")) throw new Error("excepciones.py no ha dado resultado");
    var r = eval("(" + sal.read() + ")");
    sal.close();
    return r;
}

function hallazgos(d, rg, estilos, ambito) {
    var excl = rg.excluir || [], solo = rg.solo || [];
    // «excluir_texto»: expresiones sobre el párrafo; «excluir_antes» (sin distinguir mayúsculas)
    // y «excluir_antes_nombre»: sobre lo que va justo delante («Figura 4.1»: no es un decimal)
    var et = rg.excluir_texto || [];
    if (typeof et == "string") et = [et];
    var conTexto = et.length > 0, conAntes = !!(rg.excluir_antes || rg.excluir_antes_nombre);
    opcionesGrep();
    app.findGrepPreferences = NothingEnum.NOTHING;
    app.findGrepPreferences.findWhat = rg.buscar;
    var hallados = (ambito || d).findGrep(), res = [];
    app.findGrepPreferences = NothingEnum.NOTHING;
    var ests = [], fueras = [], casos = [], deCaso = [];
    for (var i = 0; i < hallados.length; i++) {
        var est = "";
        try { est = rutaEstilo(hallados[i].paragraphs[0].appliedParagraphStyle); } catch (e) {}
        var fuera = enLista(est, excl) || (solo.length && !enLista(est, solo));
        ests.push(est); fueras.push(fuera);
        if (fuera || !(conTexto || conAntes)) continue;
        var caso = {};
        try {
            var par = hallados[i].paragraphs[0], pc = String(par.contents);
            if (conTexto) caso.t = pc.replace(/\r$/, "");
            if (conAntes) { var o = hallados[i].index - par.index; caso.a = pc.substring(Math.max(0, o - 80), o); }
        } catch (e) {}
        casos.push(caso); deCaso.push(i);
    }
    if (casos.length) {
        var fr = excepcionesPython(rg, casos);
        for (var k = 0; k < deCaso.length; k++) if (fr[k]) fueras[deCaso[k]] = true;
    }
    for (var i = 0; i < hallados.length; i++) {
        var est = ests[i], ec = null, fuera = fueras[i];
        if (!fuera && rg.estilo) {
            // Regla de estilo de carácter: solo cuenta lo que aún no lo tiene.
            ec = estiloCaracter(d, estilos, est, rg.estilo);
            if (!ec || hallados[i].appliedCharacterStyle.id == ec.id) fuera = true;
        }
        if (!fuera) res.push({ t: hallados[i], ec: ec });
    }
    return res;
}

// Dos ladillos seguidos van sin separación: sin espacio después el de arriba y sin espacio
// antes el de abajo. Devuelve las parejas que aún tienen espacio: [[arriba, abajo], ...].
function ladillosPendientes(d, rg) {
    var res = [], grupo = rg.solo || ["Ladillos"];
    for (var s = 0; s < d.stories.length; s++) {
        var ps = d.stories[s].paragraphs.everyItem().getElements(), anterior = null;
        for (var i = 0; i < ps.length; i++) {
            var est = "";
            try { est = rutaEstilo(ps[i].appliedParagraphStyle); } catch (e) {}
            var es = enLista(est, grupo);
            if (es && anterior && (anterior.spaceAfter != 0 || ps[i].spaceBefore != 0)) res.push([anterior, ps[i]]);
            anterior = es ? ps[i] : null;
        }
    }
    return res;
}
