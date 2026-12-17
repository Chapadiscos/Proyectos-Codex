// Revista con un .indd por página (Información Oftalmológica): guarda la galerada en la carpeta
// del número como «PAGINA NN[-MM] Tema.indd» y la añade a su libro (.indb) en orden de página.
// Argumentos:
//   «paginas», nombre del documento → «|ok<TAB>nº de páginas|»
//   «guardar», nombre del documento, destino (.indd), libro (.indb), primera página
//     → «|ok<TAB>nombre nuevo<TAB>libro<TAB>quitados del libro<TAB>folios distintos del nombre|» o «ERROR: …»
// Numeración automática (usuario 2026-12-17: por si cambia el orden a última hora): el documento
// sigue la del libro y el libro pagina solo; al final los folios tienen que coincidir con el
// planillo, que es el nombre «PAGINA NN-MM»: se devuelven los que no coinciden. Si el libro no
// existe se crea con las «PAGINA NN …» que ya haya en la carpeta. Del libro se quitan (solo del
// libro: el archivo no se toca) las páginas con otro nombre que ocupen los mismos folios.

var ARGS = arguments;      // dentro de una función, «arguments» son los de la función

function folios(nombre) {
    var m = /^PAGINA\s+(\d+)(?:\s*-\s*(\d+))?/i.exec(nombre);
    if (!m) return null;
    return [Number(m[1]), Number(m[2] || m[1])];
}

(function () {
    var d = app.documents.itemByName(ARGS[1]);
    if (!d.isValid) return "ERROR: «" + ARGS[1] + "» no está abierto en InDesign";
    if (ARGS[0] == "paginas") return "|ok\t" + d.pages.length + "|";

    var destino = File(ARGS[2]), fLibro = File(ARGS[3]), primera = Number(ARGS[4]);
    for (var i = 0; i < app.documents.length; i++) {
        var o = app.documents[i];
        try {
            if (o.id != d.id && o.saved && o.fullName.fsName == destino.fsName)
                return "ERROR: «" + o.name + "» está abierto en InDesign: ciérralo antes de sustituirlo";
        } catch (e) {}
    }
    // Numeración automática: la del libro
    try { d.sections[0].continueNumbering = true; } catch (e) {}
    d.save(destino);

    var libro = null, nuevo = false;
    for (var i = 0; i < app.books.length; i++) if (app.books[i].fullName.fsName == fLibro.fsName) libro = app.books[i];
    if (!libro && fLibro.exists) libro = app.open(fLibro);
    if (!libro) {
        libro = app.books.add(fLibro);
        nuevo = true;
        libro.automaticPagination = true;
        libro.insertBlankPage = false;
        var otras = Folder(fLibro.path).getFiles(function (f) {
            return f instanceof File && /\.indd$/i.test(f.name) && folios(decodeURI(f.name)) && f.fsName != destino.fsName;
        });
        otras.sort(function (a, b) { return folios(decodeURI(a.name))[0] - folios(decodeURI(b.name))[0]; });
        for (var i = 0; i < otras.length; i++) libro.bookContents.add(otras[i]);
    }

    // Fuera del libro las otras páginas con los mismos folios
    var mios = folios(destino.displayName) || [primera, primera + d.pages.length - 1], quitados = [];
    for (var i = libro.bookContents.length - 1; i >= 0; i--) {
        var c = libro.bookContents[i];
        if (c.fullName.fsName == destino.fsName) continue;
        var f = folios(c.name);
        if (f && f[0] <= mios[1] && f[1] >= mios[0]) { quitados.push(c.name); c.remove(); }
    }
    // En su sitio: delante de la primera página que empiece después
    var hay = false;
    for (var i = 0; i < libro.bookContents.length; i++)
        if (libro.bookContents[i].fullName.fsName == destino.fsName) hay = true;
    if (!hay) libro.bookContents.add(destino);
    // (referencias recién sacadas: tras añadir, las de antes ya no valen para move)
    var cs = libro.bookContents.everyItem().getElements(), esta = null, antes = null;
    for (var i = 0; i < cs.length; i++) {
        if (cs[i].fullName.fsName == destino.fsName) { esta = cs[i]; if (!antes) break; continue; }
        var f = folios(cs[i].name);
        if (!antes && f && f[0] > mios[0]) antes = cs[i];
    }
    if (esta && antes) esta.move(LocationOptions.BEFORE, antes);
    try { libro.repaginate(); } catch (e) {}
    libro.save();
    // Folios del libro que no coinciden con el nombre (el planillo)
    var distintos = [];
    for (var i = 0; i < libro.bookContents.length; i++) {
        var c = libro.bookContents[i], f = folios(c.name), r = String(c.documentPageRange);
        if (!f) continue;
        var esperado = f[0] == f[1] ? String(f[0]) : f[0] + "-" + f[1];
        if (r != esperado) distintos.push(c.name.replace(/\.indd$/i, "") + " (sale " + r + ")");
    }
    return "|ok\t" + d.name + "\t" + libro.name + (nuevo ? " (nuevo)" : "") + "\t" + quitados.reverse().join(", ") + "\t" + distintos.join("; ") + "|";
})();
