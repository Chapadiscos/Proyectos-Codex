// «Seguimiento de trabajos»: muestra en InDesign un objeto de un .indd (p. ej. el marco que desborda):
// abre el documento si no está abierto (con ventana, para trabajar en él), lo selecciona y lo encaja en
// la ventana. No modifica el documento. Argumentos: [ruta del .indd, id del objeto].
(function (ARGS) {
    var f = File(ARGS[0]), id = Number(ARGS[1]), d = null;
    for (var i = 0; i < app.documents.length; i++) {
        try { if (app.documents[i].fullName.fsName == f.fsName) { d = app.documents[i]; break; } } catch (e) {}
    }
    if (!d) {
        if (!f.exists) return "No existe el documento";
        d = app.open(f, true);
    }
    var obj = null, todos = d.allPageItems;
    for (var k = 0; k < todos.length; k++) if (todos[k].id == id) { obj = todos[k]; break; }
    if (!obj) return "No encuentro el objeto (¿ha cambiado el documento desde la revisión?)";
    app.activeDocument = d;
    try { d.layoutWindows[0].bringToFront(); } catch (e) {}   // su ventana, delante
    var sp = obj; while (sp && !(sp instanceof Spread) && !(sp instanceof MasterSpread)) sp = sp.parent;
    try { if (sp) app.activeWindow.activeSpread = sp; } catch (e) {}
    d.select(obj);
    try { app.menuActions.itemByID(118790).invoke(); } catch (e) {}   // Encajar selección en ventana
    try { app.activeWindow.zoomPercentage = Math.min(app.activeWindow.zoomPercentage, 800); } catch (e) {}
    return "ok";
})(arguments);
