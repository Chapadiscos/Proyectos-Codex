// Foliación y variables de un número de revista (preparar_numero.py, Acta Estrabológica).
// Argumentos:
//   ["ultima", ruta]  → nombre de la última página de ese .indd (se abre oculto y se cierra;
//                        preparar_numero.py le pasa una copia, para no tocar el original)
//   ["ver" | "aplicar", ruta, datos.json] → estado actual y, con «aplicar», los cambios:
//       datos = {inicio, seccion (n.º de orden de la sección del contenido, 1 = la primera),
//                variables: {nombre: texto}}
// Con «aplicar» trabaja sobre el documento abierto (o lo abre, visible), todo en un paso de
// deshacer, y no lo guarda. Con «ver», si no está abierto, lo abre oculto y lo cierra.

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

// Secciones en el orden de sus páginas (la colección de InDesign no lo garantiza)
function secciones(d) {
    var s = d.sections.everyItem().getElements();
    s.sort(function (a, b) { return a.pageStart.documentOffset - b.pageStart.documentOffset; });
    return s;
}

function estado(d, n) {
    var o = [], s = secciones(d), sc = s[n - 1];
    o.push("Páginas: " + d.pages.length + " (de la «" + d.pages[0].name + "» a la «" + d.pages[d.pages.length - 1].name + "»)");
    if (sc) o.push("Primera página del contenido: «" + sc.pageStart.name + "» (página " + (sc.pageStart.documentOffset + 1) +
                   " del documento, " + (sc.continueNumbering ? "sigue la numeración" : "empieza en " + sc.pageNumberStart) + ")");
    return o;
}

(function () {
    if (app.modalState) return "ERROR: InDesign tiene un cuadro de diálogo abierto";
    var modo = ARGS[0], ruta = ARGS[1];
    if (modo == "ultima") {
        var d0 = abrir(ruta, false);
        try { return "ULTIMA\t" + d0.pages[d0.pages.length - 1].name; }
        finally { d0.close(SaveOptions.NO); }
    }
    var datos = leerJSON(ARGS[2]);
    var d = abierto(ruta), cerrar = false;
    if (!d) {
        d = abrir(ruta, modo == "aplicar");
        cerrar = modo != "aplicar";
    }
    var o = [];
    try {
        var s = secciones(d), sc = s[datos.seccion - 1];
        if (!sc) return "ERROR: el documento no tiene la sección " + datos.seccion + " (tiene " + s.length + ")";
        var cambios = [];
        // Si sigue la numeración y ya cae en esa página, no hay nada que cambiar
        var cambiaInicio = sc.continueNumbering ? sc.pageStart.name != String(datos.inicio) : sc.pageNumberStart != datos.inicio;
        if (cambiaInicio)
            cambios.push("Primera página del contenido: «" + sc.pageStart.name + "» → «" + datos.inicio + "»");
        for (var nombre in datos.variables) {
            var v = d.textVariables.itemByName(nombre);
            if (!v.isValid) { o.push("⚠ No hay variable «" + nombre + "»"); continue; }
            if (v.variableType != VariableTypes.CUSTOM_TEXT_TYPE) { o.push("⚠ «" + nombre + "» no es de texto personalizado"); continue; }
            if (v.variableOptions.contents != datos.variables[nombre])
                cambios.push("Variable «" + nombre + "»: «" + v.variableOptions.contents + "» → «" + datos.variables[nombre] + "»");
        }
        o = o.concat(estado(d, datos.seccion));
        if (!cambios.length) { o.push("Ya está preparado: no hay nada que cambiar."); return o.join("\n"); }
        o.push((modo == "aplicar" ? "Cambiado:" : "Cambiaría:"));
        for (var i = 0; i < cambios.length; i++) o.push("  " + cambios[i]);
        if (modo == "aplicar") {
            app.doScript(function () {
                if (cambiaInicio) {
                    sc.continueNumbering = false;
                    sc.pageNumberStart = datos.inicio;
                }
                for (var nombre in datos.variables) {
                    var v = d.textVariables.itemByName(nombre);
                    if (v.isValid && v.variableType == VariableTypes.CUSTOM_TEXT_TYPE) v.variableOptions.contents = datos.variables[nombre];
                }
            }, ScriptLanguage.JAVASCRIPT, [], UndoModes.ENTIRE_SCRIPT, "Preparar número");
            o.push("Páginas ahora: de la «" + d.pages[0].name + "» a la «" + d.pages[d.pages.length - 1].name + "». Sin guardar: revísalo y guárdalo (un Cmd+Z lo deshace).");
        }
    } finally {
        if (cerrar) d.close(SaveOptions.NO);
    }
    return o.join("\n");
})();
