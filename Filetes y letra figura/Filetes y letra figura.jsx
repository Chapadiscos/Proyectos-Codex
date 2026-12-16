//@target indesign
/*
  Filetes y letra figura
  ----------------------
  Con varias imágenes seleccionadas (marcos, imágenes por selección directa
  o el grupo que las contiene):
    1. Traza un filete en cada borde compartido entre imágenes contiguas
       (los tramos en la misma línea se unen en un solo filete).
    2. Coloca en la esquina superior izquierda de cada imagen el elemento
       «Letra Figura» de la biblioteca abierta y escribe la letra que indica
       el nombre del archivo («6.9 a.jpg» → A, «Figura 6.2D - Editada.jpg» → D).
  Diálogo: grosor del filete (0,5–2 pt), color del filete y color de la letra.
  Todo se deshace con un solo Cmd+Z.
*/

var NOMBRE_ELEMENTO = "Letra Figura";
var TOLERANCIA_HUECO = 3;     // mm: separación máxima entre imágenes para considerarlas contiguas
var TOLERANCIA_LINEA = 0.5;   // mm: para unir tramos en la misma línea

(function () {
    if (app.documents.length === 0) { alert("No hay ningún documento abierto."); return; }
    var doc = app.activeDocument;

    var marcos = marcosSeleccionados(app.selection);
    if (marcos.length === 0) {
        alert("Selecciona las imágenes (o el grupo que las contiene) antes de ejecutar el script.");
        return;
    }

    var elemento = buscarElemento(NOMBRE_ELEMENTO);
    if (!elemento) {
        alert("No encuentro el elemento «" + NOMBRE_ELEMENTO + "» en ninguna biblioteca abierta.\nAbre la biblioteca y vuelve a intentarlo.");
        return;
    }

    var opciones = app.scriptArgs.isDefined("flf_prueba") ? opcionesPrueba(doc) : pedirOpciones(doc);
    if (!opciones) return;

    var avisos = [];
    app.doScript(function () {
        avisos = procesar(doc, marcos, elemento, opciones);
    }, ScriptLanguage.JAVASCRIPT, undefined, UndoModes.ENTIRE_SCRIPT, "Filetes y letra figura");

    if (app.scriptArgs.isDefined("flf_prueba")) app.scriptArgs.setValue("flf_avisos", avisos.join(" // "));
    else if (avisos.length) alert(avisos.join("\n"));
})();

// ---------------------------------------------------------------------------

function procesar(doc, marcos, elemento, op) {
    var avisos = [];
    var vp = doc.viewPreferences;
    var guardado = {
        unidades: app.scriptPreferences.measurementUnit,
        origen: vp.rulerOrigin,
        cero: doc.zeroPoint
    };
    app.scriptPreferences.measurementUnit = MeasurementUnits.MILLIMETERS;
    vp.rulerOrigin = RulerOrigin.SPREAD_ORIGIN;
    doc.zeroPoint = [0, 0];

    try {
        var pliego = marcos[0].parentPage ? marcos[0].parentPage.parent : spreadDe(marcos[0]);
        var contenedor = contenedorComun(marcos);
        var nuevos = [];

        // --- Filetes -------------------------------------------------------
        var tramos = bordesCompartidos(marcos);
        var lineas = unirTramos(tramos);
        var sinEstilo = doc.objectStyles.itemByName("$ID/[None]");
        for (var i = 0; i < lineas.length; i++) {
            var L = lineas[i];
            var linea = pliego.graphicLines.add();
            try { linea.appliedObjectStyle = sinEstilo; } catch (e) {}
            if (L.dir === "v") linea.paths[0].entirePath = [[L.c, L.a], [L.c, L.b]];
            else               linea.paths[0].entirePath = [[L.a, L.c], [L.b, L.c]];
            linea.strokeWeight = op.grosor + "pt";
            linea.strokeColor = op.colorFilete;
            linea.strokeTint = 100;
            linea.fillColor = doc.swatches.itemByName("None");
            linea.strokeAlignment = StrokeAlignment.CENTER_ALIGNMENT;
            linea.endCap = EndCap.BUTT_END_CAP;
            nuevos.push(linea);
        }

        // --- Letras --------------------------------------------------------
        var orden = marcos.slice(0).sort(function (p, q) {
            var a = p.geometricBounds, b = q.geometricBounds;
            if (Math.abs(a[0] - b[0]) > TOLERANCIA_HUECO) return a[0] - b[0];
            return a[1] - b[1];
        });
        var plantilla = colocarElemento(doc, elemento);
        if (!plantilla) {
            avisos.push("No se pudo colocar el elemento «" + NOMBRE_ELEMENTO + "»: no se han añadido las letras.");
        } else {
            for (var k = 0; k < orden.length; k++) {
                var m = orden[k];
                var nombre = nombreImagen(m);
                var letra = letraDeNombre(nombre);
                if (!letra) {
                    letra = String.fromCharCode(65 + k);
                    avisos.push("«" + nombre + "»: el nombre no indica letra; se ha puesto " + letra + " por su posición.");
                }
                var copia = plantilla.duplicate(pliego);
                var gb = m.geometricBounds;
                copia.move([gb[1], gb[0]]);
                ponerLetra(copia, letra, op.colorTexto);
                nuevos.push(copia);
            }
            plantilla.remove();
        }

        // --- Agrupar -------------------------------------------------------
        agrupar(pliego, contenedor, marcos, nuevos, avisos);
    } finally {
        doc.zeroPoint = guardado.cero;
        vp.rulerOrigin = guardado.origen;
        app.scriptPreferences.measurementUnit = guardado.unidades;
    }
    return avisos;
}

// --- Selección --------------------------------------------------------------

function marcosSeleccionados(sel) {
    var res = [], vistos = {};
    function anadir(m) {
        if (!m || !m.isValid) return;
        if (vistos[m.id]) return;
        vistos[m.id] = true;
        res.push(m);
    }
    function explorar(obj) {
        var c = obj.constructor.name;
        if (c === "Image" || c === "PDF" || c === "EPS" || c === "PICT" || c === "WMF" || c === "ImportedPage") {
            anadir(obj.parent);
        } else if (c === "Rectangle" || c === "Polygon" || c === "Oval") {
            if (obj.allGraphics.length) anadir(obj);
        } else if (c === "Group") {
            var items = obj.pageItems.everyItem().getElements();
            for (var j = 0; j < items.length; j++) explorar(items[j]);
        }
    }
    for (var i = 0; i < sel.length; i++) explorar(sel[i]);
    return res;
}

function contenedorComun(marcos) {
    var p = marcos[0].parent;
    for (var i = 1; i < marcos.length; i++) if (marcos[i].parent !== p && marcos[i].parent.id !== p.id) return null;
    return p.constructor.name === "Group" ? p : null;
}

function spreadDe(obj) {
    var p = obj.parent;
    while (p && p.constructor.name !== "Spread" && p.constructor.name !== "MasterSpread") p = p.parent;
    return p;
}

function nombreImagen(marco) {
    try { return marco.allGraphics[0].itemLink.name; } catch (e) { return "(sin vínculo)"; }
}

// «6.9 a.jpg» → A · «Figura 6.2D - Editada.jpg» → D · «6.3. d.tiff» → D · «6.4b.JPG» → B
function letraDeNombre(nombre) {
    var base = nombre.replace(/\.[A-Za-z0-9]{2,5}$/, "");
    var m = base.match(/\d+(?:\.\d+)+\.?\s*([A-Za-z])(?![A-Za-z])/);
    return m ? m[1].toUpperCase() : null;
}

// --- Filetes ------------------------------------------------------------------

// Devuelve tramos {dir:"v"|"h", c: coordenada, a, b: extremos}
function bordesCompartidos(marcos) {
    var tramos = [];
    for (var i = 0; i < marcos.length; i++) {
        for (var j = 0; j < marcos.length; j++) {
            if (i === j) continue;
            var A = marcos[i].geometricBounds, B = marcos[j].geometricBounds; // [y1,x1,y2,x2]
            // B a la derecha de A
            var hueco = B[1] - A[3];
            if (Math.abs(hueco) <= TOLERANCIA_HUECO && B[1] > A[1] && B[3] > A[3]) {
                var a = Math.max(A[0], B[0]), b = Math.min(A[2], B[2]);
                if (b - a > TOLERANCIA_HUECO) tramos.push({ dir: "v", c: (A[3] + B[1]) / 2, a: a, b: b });
            }
            // B debajo de A
            hueco = B[0] - A[2];
            if (Math.abs(hueco) <= TOLERANCIA_HUECO && B[0] > A[0] && B[2] > A[2]) {
                var a2 = Math.max(A[1], B[1]), b2 = Math.min(A[3], B[3]);
                if (b2 - a2 > TOLERANCIA_HUECO) tramos.push({ dir: "h", c: (A[2] + B[0]) / 2, a: a2, b: b2 });
            }
        }
    }
    return tramos;
}

function unirTramos(tramos) {
    var res = [];
    tramos.sort(function (p, q) {
        if (p.dir !== q.dir) return p.dir < q.dir ? -1 : 1;
        if (Math.abs(p.c - q.c) > TOLERANCIA_LINEA) return p.c - q.c;
        return p.a - q.a;
    });
    for (var i = 0; i < tramos.length; i++) {
        var t = tramos[i], unido = false;
        for (var k = 0; k < res.length; k++) {
            var r = res[k];
            if (r.dir === t.dir && Math.abs(r.c - t.c) <= TOLERANCIA_LINEA &&
                t.a <= r.b + TOLERANCIA_LINEA && t.b >= r.a - TOLERANCIA_LINEA) {
                r.a = Math.min(r.a, t.a);
                r.b = Math.max(r.b, t.b);
                unido = true;
                break;
            }
        }
        if (!unido) res.push({ dir: t.dir, c: t.c, a: t.a, b: t.b });
    }
    return res;
}

// --- Letra Figura -------------------------------------------------------------

function buscarElemento(nombre) {
    for (var i = 0; i < app.libraries.length; i++) {
        var a = app.libraries[i].assets.itemByName(nombre);
        if (a.isValid) return a;
    }
    return null;
}

// placeAsset coloca en el documento ACTIVO: nos aseguramos de que sea «doc».
function colocarElemento(doc, elemento) {
    if (app.activeDocument !== doc) app.activeDocument = doc;
    var colocados = elemento.placeAsset(doc);
    if (!colocados || !colocados.length) return null;
    var item = colocados[0];
    for (var i = 1; i < colocados.length; i++) { try { colocados[i].remove(); } catch (e) {} }
    return item;
}

function ponerLetra(item, letra, color) {
    var marcosTexto = item.constructor.name === "TextFrame" ? [item] : item.textFrames.everyItem().getElements();
    for (var i = 0; i < marcosTexto.length; i++) {
        var txt = marcosTexto[i].parentStory.texts[0];
        txt.contents = letra;
        txt.fillColor = color;
    }
}

// --- Agrupar --------------------------------------------------------------------

function agrupar(pliego, grupo, marcos, nuevos, avisos) {
    if (!nuevos.length) return;
    if (grupo) {
        // Rehacer el grupo existente con los elementos nuevos encima
        var dentro = grupo.pageItems.everyItem().getElements();
        var nombre = grupo.name;
        var padre = grupo.parent;
        if (padre.constructor.name !== "Spread") {
            avisos.push("Las imágenes están en un grupo dentro de otro grupo o anclado: los filetes y letras se han dejado sueltos encima.");
            return;
        }
        grupo.ungroup();
        var g = pliego.groups.add(dentro.concat(nuevos));
        try { if (nombre) g.name = nombre; } catch (e) {}
    } else {
        pliego.groups.add(marcos.concat(nuevos));
    }
}

// --- Diálogo -------------------------------------------------------------------

function pedirOpciones(doc) {
    var grosores = [0.5, 1, 1.5, 2];
    var etiquetasGrosor = ["0,5 pt", "1 pt", "1,5 pt", "2 pt"];

    var muestras = [], etiquetas = [], iPapel = 0;
    var sw = doc.swatches.everyItem().getElements();
    for (var i = 0; i < sw.length; i++) {
        var s = sw[i];
        if (s.name === "None" || s.name === "Registration") continue;
        if (s.constructor.name === "Gradient") continue;
        var et = s.name;
        if (s.name === "Paper") et = "[Papel]";
        else if (s.name === "Black") et = "[Negro]";
        if (s.name === "Paper") iPapel = muestras.length;
        muestras.push(s);
        etiquetas.push(et);
    }

    var dlg = app.dialogs.add({ name: "Filetes y letra figura", canCancel: true });
    var col = dlg.dialogColumns.add();
    var p1 = col.borderPanels.add().dialogColumns.add();
    p1.staticTexts.add({ staticLabel: "Filete entre imágenes" });
    var r1 = p1.dialogRows.add();
    r1.staticTexts.add({ staticLabel: "Grosor:", minWidth: 60 });
    var ddGrosor = r1.dropdowns.add({ stringList: etiquetasGrosor, minWidth: 160 });
    ddGrosor.selectedIndex = 0;
    var r2 = p1.dialogRows.add();
    r2.staticTexts.add({ staticLabel: "Color:", minWidth: 60 });
    var ddFilete = r2.dropdowns.add({ stringList: etiquetas, minWidth: 160 });
    ddFilete.selectedIndex = iPapel;

    var p2 = col.borderPanels.add().dialogColumns.add();
    p2.staticTexts.add({ staticLabel: "Letra Figura" });
    var r3 = p2.dialogRows.add();
    r3.staticTexts.add({ staticLabel: "Color:", minWidth: 60 });
    var ddTexto = r3.dropdowns.add({ stringList: etiquetas, minWidth: 160 });
    ddTexto.selectedIndex = iPapel;

    var ok = dlg.show();
    var res = null;
    if (ok) {
        res = {
            grosor: grosores[Math.max(0, ddGrosor.selectedIndex)],
            colorFilete: muestras[ddFilete.selectedIndex < 0 ? iPapel : ddFilete.selectedIndex],
            colorTexto: muestras[ddTexto.selectedIndex < 0 ? iPapel : ddTexto.selectedIndex]
        };
    }
    dlg.destroy();
    return res;
}

// Solo para pruebas automáticas (sin diálogo): app.scriptArgs «flf_prueba» = "grosor|colorFilete|colorTexto"
function opcionesPrueba(doc) {
    var v = app.scriptArgs.getValue("flf_prueba").split("|");
    return { grosor: parseFloat(v[0]), colorFilete: doc.swatches.itemByName(v[1]), colorTexto: doc.swatches.itemByName(v[2]) };
}
