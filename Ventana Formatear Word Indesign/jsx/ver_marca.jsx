// Lleva en InDesign a lo que señala la marca de un aviso del motor (la diana de la app, como en
// Gráficos y Cuadros Excel BdE, que seleccionan en Excel):
//   «marco:<documento>|<id>»      el marco (o cualquier objeto) con ese id: se selecciona
//   «pagina:<documento>|<nombre>» la página con ese nombre
// Argumento: la marca, sin «⟦ ⟧». Devuelve «ok» o «ERROR: …». No cambia nada del documento.
#target indesign

var ARGS = typeof arguments != "undefined" ? arguments : [];

(function () {
    var marca = String(ARGS.length ? ARGS[0] : app.scriptArgs.getValue("marca"));
    var dos = marca.indexOf(":"), tipo = marca.substring(0, dos), resto = marca.substring(dos + 1);
    var barra = resto.lastIndexOf("|");
    if (dos < 0 || barra < 0) return "ERROR: marca sin entender: " + marca;
    var nombre = resto.substring(0, barra), valor = resto.substring(barra + 1);

    var d = null;
    for (var i = 0; i < app.documents.length; i++) if (app.documents[i].name == nombre) d = app.documents[i];
    if (!d) return "ERROR: «" + nombre + "» no está abierto en InDesign";
    if (!d.layoutWindows.length) return "ERROR: «" + nombre + "» está abierto sin ventana";
    app.activeDocument = d;
    var w = d.layoutWindows[0];

    if (tipo == "marco") {
        var obj = null;
        try { obj = d.pageItems.itemByID(Number(valor)); if (!obj.isValid || obj.geometricBounds === undefined) obj = null; } catch (e) { obj = null; }
        if (!obj) {
            var todos = d.allPageItems;
            for (var i = 0; i < todos.length; i++) if (todos[i].id == Number(valor)) { obj = todos[i]; break; }
        }
        if (!obj) return "ERROR: ya no está en «" + nombre + "» (se ha borrado o rehecho)";
        var pag = null;
        try { pag = obj.parentPage; } catch (e) {}
        if (pag) w.activePage = pag;
        try { w.zoom(ZoomOptions.FIT_PAGE); } catch (e) {}
        try { app.select(obj); } catch (e) { return "ERROR: no se puede seleccionar (" + e + ")"; }
        app.activate();
        return "ok";
    }
    if (tipo == "pagina") {
        var p = d.pages.itemByName(valor);
        if (!p.isValid) return "ERROR: «" + nombre + "» no tiene la página «" + valor + "»";
        w.activePage = p;
        try { w.zoom(ZoomOptions.FIT_PAGE); } catch (e) {}
        app.activate();
        return "ok";
    }
    return "ERROR: tipo de marca desconocido: " + tipo;
})();
