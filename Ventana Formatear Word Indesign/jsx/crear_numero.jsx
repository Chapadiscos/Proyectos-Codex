// Deja una copia del número anterior como documento base del número nuevo (crear_numero.py):
// solo las páginas comunes (portada, junta, staff, sumario) y las variables del número nuevo.
// Argumentos: [ruta de la copia, datos.json] con datos = {paginas_comunes, variables: {nombre: texto}}.
// La copia se abre oculta, se cambia, se guarda y se cierra.

var ARGS = arguments;

function leerJSON(ruta) {
    var f = File(ruta);
    f.encoding = "UTF-8";
    f.open("r");
    var t = f.read();
    f.close();
    return eval("(" + t + ")");
}

(function () {
    if (app.modalState) return "ERROR: InDesign tiene un cuadro de diálogo abierto";
    var datos = leerJSON(ARGS[1]);
    app.scriptPreferences.userInteractionLevel = UserInteractionLevels.NEVER_INTERACT;
    var d;
    try { d = app.open(File(ARGS[0]), false); }
    finally { app.scriptPreferences.userInteractionLevel = UserInteractionLevels.INTERACT_WITH_ALL; }
    var o = [];
    try {
        var antes = d.pages.length;
        while (d.pages.length > datos.paginas_comunes) d.pages[d.pages.length - 1].remove();
        // Fuera lo que quedara del número anterior en la mesa de trabajo
        for (var s = 0; s < d.spreads.length; s++) {
            var its = d.spreads[s].pageItems.everyItem().getElements();
            for (var k = 0; k < its.length; k++) if (!its[k].parentPage) try { its[k].locked = false; its[k].remove(); } catch (e) {}
        }
        o.push("Páginas: " + antes + " → " + d.pages.length + " (las comunes)");
        for (var nombre in datos.variables) {
            var v = d.textVariables.itemByName(nombre);
            if (!v.isValid || v.variableType != VariableTypes.CUSTOM_TEXT_TYPE) { o.push("Aviso: no hay variable de texto «" + nombre + "» en el documento: no se ha puesto"); continue; }
            o.push("Variable «" + nombre + "»: «" + v.variableOptions.contents + "» → «" + datos.variables[nombre] + "»");
            v.variableOptions.contents = datos.variables[nombre];
        }
        d.save();
    } catch (e) {
        o.push("ERROR: " + e + " (línea " + e.line + ")");
    } finally {
        d.close(SaveOptions.NO);
    }
    return o.join("\n");
})();
