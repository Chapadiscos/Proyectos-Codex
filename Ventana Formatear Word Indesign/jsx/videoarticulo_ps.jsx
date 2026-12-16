// Photoshop: monta la imagen del videoartículo (formatear/videoarticulo.py). Recibe ARGS (lo
// antepone el Python): captura (PNG ya a su tamaño), psd (la tira de película con el botón de
// play, «Videoarticulo Original.psd»), salida_psd, salida_jpg, x, y (esquina de la captura) y
// capa (nombre). La captura va en la capa de abajo (debajo de la tira, que tiene el centro
// transparente, y del play); se guarda el PSD con capas y el JPG (CMYK, calidad 12), como el
// del número anterior. Los originales no se tocan.
(function () {
    app.displayDialogs = DialogModes.NO;
    var antes = app.preferences.rulerUnits;
    app.preferences.rulerUnits = Units.PIXELS;
    var c = app.open(File(ARGS.captura));
    try { c.colorProfileName = "sRGB IEC61966-2.1"; } catch (e) {}
    c.selection.selectAll(); c.selection.copy(); c.close(SaveOptions.DONOTSAVECHANGES);
    var d = app.open(File(ARGS.psd));
    // La capa de abajo si está vacía; si no, una nueva debajo de todo
    var abajo = d.layers[d.layers.length - 1], capa = null;
    try {
        var b = abajo.bounds;
        if (abajo.typename == "ArtLayer" && b[2].as("px") - b[0].as("px") <= 0) capa = abajo;
    } catch (e) {}
    if (!capa) {
        capa = d.artLayers.add();
        capa.move(d.layers[d.layers.length - 1], ElementPlacement.PLACEAFTER);
    }
    d.activeLayer = capa;
    d.paste();                          // en una capa vacía activa, el pegado entra en ella
    capa = d.activeLayer;
    var bb = capa.bounds;
    capa.translate(ARGS.x - bb[0].as("px"), ARGS.y - bb[1].as("px"));
    capa.name = ARGS.capa;
    bb = capa.bounds;
    var ps = new PhotoshopSaveOptions(); ps.layers = true; ps.embedColorProfile = true;
    d.saveAs(File(ARGS.salida_psd), ps, false, Extension.LOWERCASE);
    var j = d.duplicate("jpg", true);
    if (j.mode != DocumentMode.CMYK) j.changeMode(ChangeMode.CMYK);
    var op = new JPEGSaveOptions(); op.quality = 12; op.embedColorProfile = true;
    op.formatOptions = FormatOptions.STANDARDBASELINE; op.matte = MatteType.NONE;
    j.saveAs(File(ARGS.salida_jpg), op, true, Extension.LOWERCASE);
    var info = "OK " + j.width.as("px") + "x" + j.height.as("px") + " " + j.mode + " captura " +
               [bb[0].as("px"), bb[1].as("px"), bb[2].as("px"), bb[3].as("px")].join(",");
    j.close(SaveOptions.DONOTSAVECHANGES);
    d.close(SaveOptions.DONOTSAVECHANGES);
    app.preferences.rulerUnits = antes;
    return info;
})();
