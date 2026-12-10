// Inventario de un documento de Illustrator: capas y objetos (recursivo) a un archivo de texto.
// Uso: $.global.INV_ENTRADA = ruta; $.global.INV_SALIDA = ruta; luego evaluar este archivo.
(function () {
    var MM = 25.4 / 72;
    var out = [];
    function r(v) { return Math.round(v * MM * 100) / 100; }
    function rn(a){var o=[];for(var i=0;i<a.length;i++)o.push(Math.round(a[i]));return o.join(",");}
    function col(c) {
        if (!c) return "-";
        var t = c.typename;
        if (t === "NoColor") return "no";
        if (t === "CMYKColor") return "cmyk(" + rn([c.cyan, c.magenta, c.yellow, c.black]) + ")";
        if (t === "RGBColor") return "rgb(" + rn([c.red, c.green, c.blue]) + ")";
        if (t === "GrayColor") return "gray(" + Math.round(c.gray) + ")";
        if (t === "SpotColor") return "spot[" + c.spot.name + "]" + Math.round(c.tint);
        if (t === "PatternColor") return "pattern[" + c.pattern.name + "]";
        return t;
    }
    function bnds(it) {
        try { var b = it.geometricBounds; return "x" + r(b[0]) + " y" + r(-b[1]) + " w" + r(b[2] - b[0]) + " h" + r(b[1] - b[3]); } catch (e) { return "?"; }
    }
    function item(it, d) {
        var p = new Array(d + 1).join("  ");
        var t = it.typename, s = p + t + " «" + it.name + "» " + bnds(it);
        try { if (it.hidden) s += " OCULTO"; if (it.locked) s += " BLOQ"; } catch (e) {}
        if (t === "PathItem") {
            s += " pts" + it.pathPoints.length + (it.closed ? " cerr" : " abie");
            if (it.clipping) s += " MASCARA";
            if (it.guides) s += " GUIA";
            s += " fill=" + (it.filled ? col(it.fillColor) : "no") + " stroke=" + (it.stroked ? col(it.strokeColor) + "/" + Math.round(it.strokeWidth * 100) / 100 + "pt" : "no");
            try { if (it.strokeDashes && it.strokeDashes.length) s += " dash[" + it.strokeDashes.join(",") + "]"; } catch (e) {}
        } else if (t === "CompoundPathItem") {
            s += " sub" + it.pathItems.length;
            try { var q = it.pathItems[0]; s += " fill=" + (q.filled ? col(q.fillColor) : "no") + " stroke=" + (q.stroked ? col(q.strokeColor) + "/" + q.strokeWidth + "pt" : "no"); } catch (e) {}
        } else if (t === "TextFrame") {
            var tr = it.textRange, f = "?", z = "?";
            try { f = tr.characterAttributes.textFont.name; z = Math.round(tr.characterAttributes.size * 100) / 100; } catch (e) {}
            s += " " + it.kind + " " + f + " " + z + "pt fill=" + (function(){try{return col(tr.characterAttributes.fillColor);}catch(e){return "?";}})() + " «" + it.contents.replace(/[\r\n\u0003]/g, "⏎") + "»";
        } else if (t === "GroupItem") {
            s += " n" + it.pageItems.length + (it.clipped ? " RECORTADO" : "");
        } else if (t === "PlacedItem") {
            try { s += " archivo=" + it.file.fsName; } catch (e) { s += " archivo=?"; }
        }
        out.push(s);
        if (t === "GroupItem") for (var i = 0; i < it.pageItems.length; i++) item(it.pageItems[i], d + 1);
        if (t === "CompoundPathItem" && d < 3) { /* subtrazados no se listan */ }
    }
    function layer(l, d) {
        var p = new Array(d + 1).join("  ");
        out.push(p + "CAPA «" + l.name + "»" + (l.visible ? "" : " INVISIBLE") + (l.locked ? " BLOQ" : "") + " objetos=" + l.pageItems.length);
        for (var i = 0; i < l.layers.length; i++) layer(l.layers[i], d + 1);
        for (var j = 0; j < l.pageItems.length; j++) item(l.pageItems[j], d + 1);
    }
    var doc = app.open(new File($.global.INV_ENTRADA));
    out.push("DOC " + doc.name + " mesas=" + doc.artboards.length + " modo=" + doc.documentColorSpace);
    for (var a = 0; a < doc.artboards.length; a++) { var ab = doc.artboards[a].artboardRect; out.push("MESA " + doc.artboards[a].name + " w" + r(ab[2] - ab[0]) + " h" + r(ab[1] - ab[3])); }
    for (var k = 0; k < doc.layers.length; k++) layer(doc.layers[k], 0);
    var fo = new File($.global.INV_SALIDA); fo.encoding = "UTF-8"; fo.lineFeed = "Unix"; fo.open("w"); fo.write(out.join("\n")); fo.close();
    return "ok " + out.length;
}());
