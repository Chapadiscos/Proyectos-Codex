// Textos que se ven en un .ai (para compararlos con el Excel del autor: comparar_ai.py).
// Uso (desde la app): $.global.BDE_AI = ruta del .ai, $.global.BDE_TEXTOS = ruta del .json que escribe.
// Si el .ai está abierto, lo lee tal cual (con lo que se haya cambiado a mano sin guardar); si no, lo abre y
// lo cierra sin tocarlo. Solo los textos de las capas visibles dentro de la mesa de trabajo, cada marco una vez,
// con sus saltos de línea como espacios.
(function () {
    var ruta = $.global.BDE_AI, salida = $.global.BDE_TEXTOS;
    var archivo = new File(ruta), doc = null, abierto = false;
    for (var i = 0; i < app.documents.length; i++) {
        try {
            if (app.documents[i].fullName.fsName === archivo.fsName) { app.documents[i].activate(); abierto = true; break; }
        } catch (e) {}
    }
    // (por el documento activo: la referencia de app.documents[i] se perdía, «The document is no longer open»)
    if (!abierto) { app.open(archivo); }
    doc = app.activeDocument;
    var ab = doc.artboards[0].artboardRect, textos = [];
    function dentro(b) { return !(b[2] < ab[0] || b[0] > ab[2] || b[3] > ab[1] || b[1] < ab[3]); }
    function visible(it) {
        var p = it;
        while (p && p.typename !== "Document") {
            if (p.typename === "Layer" && !p.visible) { return false; }
            if (p.typename !== "Layer" && p.hidden) { return false; }
            p = p.parent;
        }
        return true;
    }
    function esc(s) {
        return s.replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/[\r\n\u0003]/g, " ").replace(/\t/g, " ");
    }
    for (var k = 0; k < doc.textFrames.length; k++) {
        var tf = doc.textFrames[k];
        try {
            if (!visible(tf) || !dentro(tf.visibleBounds)) { continue; }
            var t = tf.contents;
            if (t.replace(/\s+/g, "") === "") { continue; }
            textos.push('"' + esc(t) + '"');
        } catch (e2) {}
    }
    if (!abierto) { doc.close(SaveOptions.DONOTSAVECHANGES); }
    var f = new File(salida);
    f.encoding = "UTF-8";
    f.open("w");
    f.write("[" + textos.join(",") + "]");
    f.close();
    return "Textos del .ai: " + textos.length;
})();
