// Guarda un documento abierto en su sitio definitivo (el capítulo del libro, en el servidor):
// «Guardar como» sobre esa ruta, así que el documento abierto pasa a ser el del libro.
// Argumentos: [0] nombre del documento abierto, [1] ruta de destino (.indd).
// Devuelve «|ok<TAB>nombre nuevo<TAB>libros abiertos que lo tienen (separados por «, »)|» o
// «ERROR: …». No guarda nada si otro documento abierto ocupa ya esa ruta.

var ARGS = arguments;      // dentro de una función, «arguments» son los de la función

(function () {
    var d = app.documents.itemByName(ARGS[0]), destino = File(ARGS[1]);
    if (!d.isValid) return "ERROR: «" + ARGS[0] + "» no está abierto en InDesign";
    for (var i = 0; i < app.documents.length; i++) {
        var o = app.documents[i];
        try {
            if (o.id != d.id && o.saved && o.fullName.fsName == destino.fsName)
                return "ERROR: «" + o.name + "» está abierto en InDesign: ciérralo antes de sustituirlo";
        } catch (e) {}
    }
    d.save(destino);
    var libros = [];
    for (var b = 0; b < app.books.length; b++) {
        var l = app.books[b];
        for (var c = 0; c < l.bookContents.length; c++) {
            try { if (l.bookContents[c].fullName.fsName == d.fullName.fsName) { libros.push(l.name); break; } } catch (e) {}
        }
    }
    return "|ok\t" + d.name + "\t" + libros.join(", ") + "|";
})();
