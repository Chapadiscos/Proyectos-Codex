#target illustrator
/*
 * Dibuja en Illustrator un gráfico BdE desde su ficha (la que saca ficha.py del EXCEL terminado).
 *
 * Solo ExtendScript: funciona igual en el Illustrator del Mac y en el de Windows.
 * Abre la plantilla, dibuja textos, ejes, rejilla, barras y barras de error con las muestras y estilos de la
 * plantilla y guarda el .ai. Las medidas son las de la plantilla (retícula de 172 mm); de Excel solo se toma el
 * alto del área del gráfico.
 *
 * Para usarlo desde otro script o desde la app: $.global.BDE_FICHA (ruta del .json), $.global.BDE_PLANTILLA y
 * $.global.BDE_SALIDA (.ai). Sin ellas, lo pide con ventanas. $.global.BDE_PRUEBA = true: sin avisos en pantalla
 * (el resultado vuelve como texto).
 *
 * Fase 2 (2026-12-10): un panel de barras verticales agrupadas, con barras de error (Rec_IA2025_2.1_G1), o de barras
 * horizontales con una trama por barra, etiquetas de datos y las unidades al final del eje (Rec_MemoriaSupervision_3.2_G2).
 */
(function () {
    var PT = 72 / 25.4;               // puntos por mm
    var registro = [];

    // ------------------------------------------------------------ medidas de la plantilla (mm)
    var M = {
        anchoReticula: 172,
        interlineaTitulo: 3.387,      // 9,6 pt
        tituloDesdeNumero: 3.38,      // «Gráfico N» → título
        panelDesdeTitulo: 7.51,       // título (1.ª línea) → título del panel
        unidadesDesdePanel: 5.89,     // título del panel → unidades
        trazadoDesdeUnidades: 3.71,   // unidades → arriba del área del gráfico
        etiquetasCatDesdeTrazado: 1.76,
        fuenteDesdeEtiquetasCat: 9.37,
        huecoEtiquetasValores: 2.27,  // del texto de los valores al eje
        unidadesAntesDelEje: 0.19,
        marcaValores: 0.76,           // marca del eje de valores («in»)
        marcaCategorias: 1.57,        // marca del eje de categorías («cross», centrada)
        remateError: 1.61,            // ancho del remate de las barras de error
        trazadoSinUnidades: 9.36,     // última línea del título → arriba del área, sin unidades encima (barras horizontales)
        huecoEtiquetaDatos: 2.1,      // final de la barra → etiqueta de datos («outEnd»)
        huecoAnotacion: 1,
        huecoLeyendaFila: 3,          // leyenda en fila: texto de una entrada → muestra de la siguiente
        huecoLeyenda: 2.23,           // texto de una leyenda → el de la siguiente (plantilla: 4,94 entre líneas de 2,71)            // punto → anotación (por defecto, a la derecha), antes del desplazamiento del Excel
        unidadesFinalDesdeValores: 3.85 // números del eje de abajo → unidades al final del eje (debajo, a la derecha)
    };
    var CUERPO = {numero: 8, titulo: 8, panel: 8, unidades: 7, ejes: 7, etiquetas: 6.5, fuente: 7.5};
    var ESPACIO_PORCENTAJE = "\u200a";   // espacio fino antes de «%» (regla de todos los gráficos y cuadros)
    var GROSOR = {eje: 0.5, rejilla: 0.3, error: 1, guia: 0.5};
    var TRACKING_FUENTE = 10;
    var SANGRIA_NOTA = 8.5;

    // Estilo de la guía → estilo gráfico de la plantilla (tramas) y estilo de línea
    var TRAMAS = {
        "Negro": ["Trama franjas horizontales"], "Verde": ["Trama puntos"],
        "Amarillo": ["Trama lineas oblicuas", "Trama lineas oblicuas arriba"], "Naranja": ["Trama zigzag"],
        "Azul": ["Trama lineas verticales"], "Rosa": ["Trama lineas oblicua abajo", "Trama lineas oblicuas abajo"],
        "Marrón": ["Trama franjas verticales"]
    };

    // «Color del tema» de la plantilla según la pastilla del Excel (la publicación). Valores del V3 de «Graficos
    // Illus BdE» (THEME_COLORS); pastillas del archivo de retículas («maquetar_excel.py publicaciones»).
    var COLOR_TEMA = {
        "FFE0C9": {nombre: "Naranja (DO)", mode: "CMYK", values: [9.18, 71.85, 98.2, 1.36]},
        "F3CED3": {nombre: "Rojo/Cobre", mode: "CMYK", values: [29, 76, 46, 26]},
        "CECDB7": {nombre: "Marrón (Biblioteca)", mode: "CMYK", values: [21.2, 72.67, 70.61, 10.57]},
        "D9D9D9": {nombre: "Gris", mode: "Lab", values: [42, 2, 5]},
        "BAFFFC": {nombre: "Celeste", mode: "CMYK", values: [81.52, 24.61, 36.62, 7.49]},
        "B3D9FF": {nombre: "Azul", mode: "Lab", values: [30, -10, -28]}
    };

    function ponerColorTema(doc, ficha, avisos) {
        var t = ficha.color_pastilla ? COLOR_TEMA[ficha.color_pastilla] : null;
        if (!t) {
            avisos.push(ficha.color_pastilla ? "Pastilla de color " + ficha.color_pastilla + " sin color del tema conocido: queda el de la plantilla"
                                             : "El Excel no tiene pastilla: queda el color del tema de la plantilla");
            return;
        }
        var c;
        if (t.mode === "CMYK") { c = new CMYKColor(); c.cyan = t.values[0]; c.magenta = t.values[1]; c.yellow = t.values[2]; c.black = t.values[3]; }
        else { c = new LabColor(); c.l = t.values[0]; c.a = t.values[1]; c.b = t.values[2]; }
        try { doc.spots.getByName("Color del tema").color = c; log("Color del tema: " + t.nombre); }
        catch (e) { avisos.push("No he podido poner el color del tema (" + t.nombre + "): " + e.message); }
    }

    function log(t) { registro.push(t); }
    function mm(v) { return v * PT; }

    function avisar(t) {
        if ($.global.BDE_PRUEBA) { log("AVISO: " + t); } else { alert(t); }
    }

    // ------------------------------------------------------------ ficha
    function leerFicha(ruta) {
        var f = new File(ruta);
        f.encoding = "UTF-8";
        if (!f.open("r")) { throw new Error("No puedo abrir la ficha: " + ruta); }
        var t = f.read();
        f.close();
        return eval("(" + t + ")");   // la ficha la escribe ficha.py (JSON propio)
    }

    function textoPlano(parrafos) {
        var out = [], i, j, s;
        if (!parrafos) { return ""; }
        for (i = 0; i < parrafos.length; i++) {
            s = "";
            for (j = 0; j < parrafos[i].length; j++) { s += parrafos[i][j].t; }
            out.push(s);
        }
        return out.join("\r");
    }

    // ------------------------------------------------------------ colores y letras
    function cmyk(c, m, y, k) {
        var col = new CMYKColor();
        col.cyan = c; col.magenta = m; col.yellow = y; col.black = k;
        return col;
    }
    var NEGRO_TEXTO = cmyk(0, 0, 0, 100);
    var COLOR_EJE = cmyk(50, 39, 39, 21);
    var COLOR_REJILLA = cmyk(37, 29, 29, 8);

    function colorMuestra(doc, nombre, defecto) {
        try { return doc.swatches.getByName(nombre).color; } catch (e) { return defecto; }
    }

    function letra(nombre) {
        try { return app.textFonts.getByName(nombre); } catch (e) { log("Falta la letra " + nombre); return null; }
    }
    var ROBOTO = {};
    function roboto(peso, cursiva) {
        var n = "Roboto-" + (peso === "Regular" && cursiva ? "Italic" : peso + (cursiva ? "Italic" : ""));
        if (!ROBOTO[n]) { ROBOTO[n] = letra(n) || letra("Roboto-" + peso); }
        return ROBOTO[n];
    }

    // Pone el texto con sus trozos (cursivas, negritas, superíndices) en un cuadro ya creado
    function ponerTrozos(tf, parrafos, peso, cuerpo, pesoNegrita) {
        var contenido = [], marcas = [], pos = 0, i, j, r;
        for (i = 0; i < parrafos.length; i++) {
            for (j = 0; j < parrafos[i].length; j++) {
                r = parrafos[i][j];
                marcas.push({ini: pos, n: r.t.length, i: !!r.i, b: !!r.b, sup: !!r.sup, sub: !!r.sub});
                contenido.push(r.t);
                pos += r.t.length;
            }
            if (i < parrafos.length - 1) { contenido.push("\r"); pos += 1; }
        }
        tf.contents = contenido.join("");
        var todo = tf.textRange.characterAttributes;
        todo.textFont = roboto(peso, false);
        todo.size = cuerpo;
        todo.fillColor = NEGRO_TEXTO;
        todo.tracking = 0;
        for (i = 0; i < marcas.length; i++) {
            if (!marcas[i].n || !(marcas[i].i || marcas[i].b || marcas[i].sup || marcas[i].sub)) { continue; }
            for (j = marcas[i].ini; j < marcas[i].ini + marcas[i].n; j++) {
                var ca = tf.characters[j].characterAttributes;
                ca.textFont = roboto(marcas[i].b ? (pesoNegrita || "Medium") : peso, marcas[i].i);
                if (marcas[i].sup) { ca.baselinePosition = FontBaselineOption.SUPERSCRIPT; }
                if (marcas[i].sub) { ca.baselinePosition = FontBaselineOption.SUBSCRIPT; }
            }
        }
    }

    function textoPunto(capa, parrafos, x, y, peso, cuerpo, alineacion) {
        var tf = capa.textFrames.pointText([x, y]);
        ponerTrozos(tf, typeof parrafos === "string" ? [[{t: parrafos}]] : parrafos, peso, cuerpo);
        // (un texto vacío, como una categoría en blanco, no admite alineación: «Illegal Argument», G_DO2624_02 b)
        if (alineacion && tf.contents.length) { tf.textRange.paragraphAttributes.justification = alineacion; }
        return tf;
    }

    // Coloca un cuadro por su borde de arriba (y, en pt de documento) y su x (izquierda, centro o derecha)
    function colocar(tf, x, yArriba, modo) {
        var b = tf.geometricBounds, w = b[2] - b[0];
        var dx = modo === "centro" ? x - (b[0] + w / 2) : (modo === "derecha" ? x - b[2] : x - b[0]);
        tf.translate(dx, yArriba - b[1]);
    }

    function cuadroArea(capa, parrafos, x, yArriba, ancho, peso, cuerpo, interlineado) {
        var r = capa.pathItems.rectangle(yArriba, x, ancho, mm(200));
        var tf = capa.textFrames.areaText(r);
        ponerTrozos(tf, parrafos, peso, cuerpo);
        tf.textRange.paragraphAttributes.hyphenation = false;
        if (interlineado) {
            tf.textRange.characterAttributes.autoLeading = false;
            tf.textRange.characterAttributes.leading = interlineado;
        }
        ajustarAlto(tf);
        return tf;
    }

    function ajustarAlto(tf) {
        // Alto justo para sus líneas (primero muy alto: Illustrator solo cuenta las líneas que caben)
        var r0 = tf.textPath, top0 = r0.top;
        r0.height = mm(200);
        r0.top = top0;
        var lineas = tf.lines.length, ca = tf.textRange.characterAttributes;
        var inter = ca.autoLeading ? ca.size * 1.2 : ca.leading;
        var r = tf.textPath, top = r.top;
        r.height = lineas * inter + ca.size * 0.4;
        r.top = top;
        return lineas;
    }

    // ------------------------------------------------------------ trazados
    function linea(grupo, x1, y1, x2, y2, color, grosor) {
        var p = grupo.pathItems.add();
        p.setEntirePath([[x1, y1], [x2, y2]]);
        p.filled = false;
        p.stroked = true;
        p.strokeColor = color;
        p.strokeWidth = grosor;
        p.strokeCap = StrokeCap.BUTTENDCAP;
        return p;
    }

    function aplicarTrama(doc, item, estilo) {
        var nombres = TRAMAS[estilo] || [], i;
        // La muestra de trama como relleno, sin trazo (como en los .ai publicados); el estilo gráfico del mismo
        // nombre pone la trama en el trazo (es el de las leyendas), solo si no hay muestra
        for (i = 0; i < nombres.length; i++) {
            try { item.fillColor = doc.swatches.getByName(nombres[i]).color; item.filled = true; item.stroked = false; return true; } catch (e2) {}
        }
        for (i = 0; i < nombres.length; i++) {
            try { doc.graphicStyles.getByName(nombres[i]).applyTo(item); return true; } catch (e) {}
        }
        log("Sin trama para el estilo «" + estilo + "»");
        return false;
    }

    // ------------------------------------------------------------ números con el formato de Excel
    function conFormato(v, formato, idioma, sinPct) {
        var f = (formato || "General").split(";")[0].replace(/\[[^\]]*\]|"[^"]*"|\\/g, "");
        var dec = /\.(0+)/.exec(f), n = dec ? dec[1].length : 0, pct = f.indexOf("%") >= 0;
        if (pct) { v = v * 100; }
        if (/general/i.test(f)) { n = Math.round(v) === v ? 0 : 2; }
        var neg = v < 0, s = Math.abs(v).toFixed(n), partes = s.split("."), ent = partes[0];
        if (f.indexOf(",") >= 0) {
            var sep = idioma === "es" ? "." : ",";
            ent = ent.replace(/\B(?=(\d{3})+(?!\d))/g, sep);
        }
        s = ent + (partes.length > 1 ? (idioma === "es" ? "," : ".") + partes[1] : "");
        s = (neg && parseFloat(s.replace(",", ".")) !== 0 ? "-" : "") + s;
        return pct && !sinPct ? s + (idioma === "en" ? "" : ESPACIO_PORCENTAJE) + "%" : s;
    }

    // Estilo de la guía → estilo gráfico de línea de la plantilla
    var ESTILOS_LINEA = {
        "Negro": ["Negro línea", "Negro linea"], "Verde": ["Verde linea"], "Amarillo": ["Amarillo linea"],
        "Naranja": ["Naranja linea"], "Azul": ["Azul linea"], "Rosa": ["Rosa linea"], "Marrón": ["Marron linea", "Marrón linea"]
    };
    function aplicarLinea(doc, item, estilo) {
        var nombres = ESTILOS_LINEA[estilo] || [], i;
        for (i = 0; i < nombres.length; i++) {
            try { doc.graphicStyles.getByName(nombres[i]).applyTo(item); item.filled = false; return true; } catch (e) {}
        }
        item.filled = false; item.stroked = true; item.strokeColor = NEGRO_TEXTO; item.strokeWidth = 1;
        log("Sin estilo de línea para «" + estilo + "»");
        return false;
    }

    // Marcador de Excel (tamaño en pt = el ancho de su caja), centrado en x, y, relleno del color del estilo
    function marcador(doc, grupo, forma, tam, x, y, estilo) {
        var t = tam * 1, h = t / 2, p;
        if (forma === "diamond") {
            p = grupo.pathItems.add();
            p.setEntirePath([[x, y + h], [x + h, y], [x, y - h], [x - h, y]]);
            p.closed = true;
        } else if (forma === "dash") {
            p = grupo.pathItems.rectangle(y + t * 0.15, x - h, t, t * 0.3);
        } else if (forma === "circle") {
            p = grupo.pathItems.ellipse(y + h, x - h, t, t);
        } else if (forma === "triangle") {
            p = grupo.pathItems.add();
            p.setEntirePath([[x, y + h], [x + h, y - h], [x - h, y - h]]);
            p.closed = true;
        } else {
            p = grupo.pathItems.rectangle(y + h, x - h, t, t);
        }
        p.filled = true;
        p.stroked = false;
        var nombres = ESTILOS_LINEA[estilo] || [], col = null, i;
        for (i = 0; i < nombres.length && !col; i++) { col = colorMuestra(doc, nombres[i], null); }
        p.fillColor = col || colorMuestra(doc, "Negro linea", NEGRO_TEXTO);
        return p;
    }

    // ------------------------------------------------------------ dibujo de un panel vertical (barras y líneas)
    // geo (opcional): {xEje, xFin} ya colocados (plantilla de Gráficos, desde el Excel); sin él, el eje va tras los
    // números del eje de valores y el panel ocupa todo el ancho
    function dibujarPanel(doc, capa, panel, ficha, x0, yTop, ancho, geo) {
        if (panel.grupos[0] && panel.grupos[0].tipo === "scatterChart" && geo) { return dibujarDispersion(doc, capa, panel, ficha, yTop, geo); }
        if (panel.grupos[0] && panel.grupos[0].direccion === "bar") { return dibujarPanelH(doc, capa, panel, ficha, x0, yTop, ancho); }
        var avisos = [];
        var grupo = capa.groupItems.add();
        grupo.name = "Gráfico panel " + panel.n;
        var ec = panel.eje_categorias, k, tf, b;
        var ev = null, ed = null;
        for (k = 0; k < panel.ejes_valores.length; k++) {
            if (panel.ejes_valores[k].lado === "derecho") { ed = panel.ejes_valores[k]; } else if (!ev) { ev = panel.ejes_valores[k]; }
        }
        ev = ev || panel.ejes_valores[0];
        var conDerecho = !!(ed && ed.visible && ed.min !== null && ed.max !== null && ed.paso);
        var vmin = ev.min, vmax = ev.max, paso = ev.paso;
        var alto = mm(panel.trazado_mm ? panel.trazado_mm[3] : 39);
        var sinPct = pctEnUnidades(panel);

        // Números del eje de valores (su ancho dice dónde empieza el eje, si no viene colocado)
        var etiquetasV = [], v, maxAncho = 0;
        for (v = vmin, k = 0; v <= vmax + paso / 1000 && k < 100; k++, v = vmin + k * paso) {
            var vv = Math.round(v * 1e9) / 1e9;   // desde el mínimo, como Excel (−50, −30…: G_IA2025_1.15)
            tf = textoPunto(grupo, conFormato(vv, ev.formato, ficha.idioma, sinPct), 0, 0, "Regular", CUERPO.ejes, Justification.RIGHT);
            etiquetasV.push({v: vv, tf: tf});
            maxAncho = Math.max(maxAncho, tf.geometricBounds[2] - tf.geometricBounds[0]);
        }
        var xEje = geo ? geo.xEje : x0 + maxAncho + mm(M.huecoEtiquetasValores);
        var xFin = geo ? geo.xFin : x0 + ancho;
        var W = xFin - xEje, yBase = yTop - alto;
        function escala(eje) { return function (valor) { return yBase + (valor - eje.min) / (eje.max - eje.min) * alto; }; }
        var Y = escala(ev);
        for (k = 0; k < etiquetasV.length; k++) {
            tf = etiquetasV[k].tf;
            b = tf.geometricBounds;
            colocar(tf, xEje - mm(M.huecoEtiquetasValores), Y(etiquetasV[k].v) + (b[1] - b[3]) / 2, "derecha");
            tf.name = "Valor " + tf.contents;
            if (ev.visible === false || ev.etiquetas === "none") { tf.remove(); }   // eje oculto: sin números (G_IA2025_1.17)
        }

        // Categorías: de texto (por posición) o de fechas (por su valor, como Excel)
        var fecha = ec.tipo === "fecha", entre = ec.entre_marcas !== false;
        var n = fecha ? (ec.valores ? ec.valores.length : 0) : (ec.etiquetas.length || (panel.series.length ? panel.series[0].valores.length : 0));
        // Eje de fechas: en unidades de su base (días, meses o años), como Excel (G_IA2025_1.31 b, base meses)
        function uBase(serial) {
            if (!fecha || ec.base === "days" || !ec.base) { return serial; }
            var d = new Date(1899, 11, 30 + Math.floor(serial));
            return ec.base === "years" ? d.getFullYear() : d.getFullYear() * 12 + d.getMonth();
        }
        var span = fecha ? (uBase(ec.max) - uBase(ec.min) + (entre ? 1 : 0)) : 0;
        var anchoCat = fecha ? W / span : W / Math.max(n, 1);
        function Xf(valor) { return xEje + (uBase(valor) - uBase(ec.min) + (entre ? 0.5 : 0)) / span * W; }
        function Xk(i) {
            if (fecha) { return Xf(ec.valores[i]); }
            return entre ? xEje + (i + 0.5) * anchoCat : xEje + (n > 1 ? i / (n - 1) * W : W / 2);
        }

        var vCruce = ev.cruce_en !== null && ev.cruce_en !== undefined ? ev.cruce_en
            : (ev.cruce === "max" ? vmax : (ev.cruce === "min" ? vmin : (vmin <= 0 && vmax >= 0 ? 0 : vmin)));
        vCruce = Math.max(Math.min(vmin, vmax), Math.min(Math.max(vmin, vmax), vCruce));   // fuera de la escala: Excel lo pone en el extremo (G_DO2628_03: cruza en 0, escala de 6 a 9)

        // Rejilla (sin la línea que coincide con el eje de categorías)
        var rejilla = grupo.groupItems.add();
        rejilla.name = "Rejilla";
        if (ev.rejilla) {
            for (k = 0; k < etiquetasV.length; k++) {
                if (Math.abs(etiquetasV[k].v - vCruce) < paso / 1000) { continue; }
                linea(rejilla, xEje, Y(etiquetasV[k].v), xFin, Y(etiquetasV[k].v), COLOR_REJILLA, GROSOR.rejilla);
            }
        }

        // Ejes y marcas
        var ejes = grupo.groupItems.add();
        ejes.name = "Ejes";
        if (ev.visible !== false) { linea(ejes, xEje, yTop, xEje, yBase, COLOR_EJE, GROSOR.eje); }
        for (k = 0; k < etiquetasV.length && ev.visible !== false; k++) {
            var ym = Y(etiquetasV[k].v);
            if (ev.marcas === "in") { linea(ejes, xEje, ym, xEje + mm(M.marcaValores), ym, COLOR_EJE, GROSOR.eje); }
            else if (ev.marcas === "out") { linea(ejes, xEje - mm(M.marcaValores), ym, xEje, ym, COLOR_EJE, GROSOR.eje); }
            else if (ev.marcas === "cross") { linea(ejes, xEje - mm(M.marcaValores) / 2, ym, xEje + mm(M.marcaValores) / 2, ym, COLOR_EJE, GROSOR.eje); }
        }
        // Eje derecho: línea, marcas y números a la derecha del área (escala propia)
        if (conDerecho) {
            var Yd = escala(ed), sinPctD = pctEnUnidades(panel);
            linea(ejes, xFin, yTop, xFin, yBase, COLOR_EJE, GROSOR.eje);
            for (k = 0, v = ed.min; v <= ed.max + ed.paso / 1000 && k < 100; k++, v = ed.min + k * ed.paso) {
                var vd = Math.round(v * 1e9) / 1e9, yd = Yd(vd);
                if (ed.marcas === "in") { linea(ejes, xFin - mm(M.marcaValores), yd, xFin, yd, COLOR_EJE, GROSOR.eje); }
                else if (ed.marcas === "out") { linea(ejes, xFin, yd, xFin + mm(M.marcaValores), yd, COLOR_EJE, GROSOR.eje); }
                else if (ed.marcas === "cross") { linea(ejes, xFin - mm(M.marcaValores) / 2, yd, xFin + mm(M.marcaValores) / 2, yd, COLOR_EJE, GROSOR.eje); }
                if (ed.etiquetas === "none") { continue; }
                tf = textoPunto(grupo, conFormato(vd, ed.formato, ficha.idioma, sinPctD), 0, 0, "Regular", CUERPO.ejes, Justification.LEFT);
                b = tf.geometricBounds;
                colocar(tf, xFin + mm(M.huecoEtiquetasValores), yd + (b[1] - b[3]) / 2, "izquierda");
                tf.name = "Valor dcha " + tf.contents;
            }
        }
        var yCat = Y(vCruce);
        linea(ejes, xEje, yCat, xFin, yCat, COLOR_EJE, GROSOR.eje);
        var marcasX = [];
        if (fecha) {
            // En las fechas de las etiquetas (con «entre marcas», al empezar su hueco)
            for (k = 0; k < ec.etiquetas.length; k++) { marcasX.push(Xf(ec.etiquetas[k].valor) - (entre ? anchoCat / 2 : 0)); }
        } else {
            for (k = 0; k <= n; k++) { marcasX.push(entre ? xEje + k * anchoCat : (k < n ? Xk(k) : null)); }
        }
        for (k = 0; k < marcasX.length; k++) {
            var xm = marcasX[k], lm = mm(M.marcaCategorias);
            if (xm === null) { continue; }
            if (ec.marcas === "cross") { linea(ejes, xm, yCat + lm / 2, xm, yCat - lm / 2, COLOR_EJE, GROSOR.eje); }
            else if (ec.marcas === "out") { linea(ejes, xm, yCat, xm, yCat - lm / 2, COLOR_EJE, GROSOR.eje); }
            else if (ec.marcas === "in") { linea(ejes, xm, yCat, xm, yCat + lm / 2, COLOR_EJE, GROSOR.eje); }
        }

        // Series: barras (agrupadas), líneas y anotaciones
        var barrasSeries = [], lineasSeries = [], marcadoresSeries = [], areasSeries = [], s, si;
        for (k = 0; k < panel.series.length; k++) {
            s = panel.series[k];
            if (s.tipo === "barra" && s.clase === "trama") { barrasSeries.push(s); }
            else if (s.tipo === "linea" && s.clase === "linea") { lineasSeries.push(s); }
            else if ((s.tipo === "linea" || s.tipo === "dispersion") && s.clase === "marcador") { marcadoresSeries.push(s); }
            else if (s.tipo === "area") { areasSeries.push(s); }
            else if (s.clase !== "invisible") { avisos.push("Serie «" + s.nombre + "» (" + s.tipo + "): aún no se dibuja"); }
        }
        function ejeDe(serie) {
            var g = panel.grupos[serie.grupo || 0];
            return g && g.eje_secundario && ed ? ed : ev;
        }
        var g0 = panel.grupos[0] || {}, hueco = (g0.hueco !== undefined ? g0.hueco : 150) / 100;
        var apilado = g0.agrupacion === "stacked" || g0.agrupacion === "percentStacked", porCiento = g0.agrupacion === "percentStacked";
        var solape = apilado ? 1 : (g0.solape || 0) / 100, ns = barrasSeries.length;
        var anchoBarra = anchoCat / (ns - (ns - 1) * solape + hueco);
        // Apiladas: cada serie desde lo acumulado en su categoría (positivos hacia arriba, negativos hacia abajo,
        // desde 0, en el orden de las series: la primera abajo); al 100 %, sobre el total de la categoría
        var sumaPos = [], sumaNeg = [], totalAbs = [];
        if (apilado) {
            for (si = 0; si < ns; si++) {
                for (k = 0; k < barrasSeries[si].valores.length; k++) {
                    totalAbs[k] = (totalAbs[k] || 0) + Math.abs(barrasSeries[si].valores[k] || 0);
                    sumaPos[k] = 0; sumaNeg[k] = 0;
                }
            }
        }
        var barras = grupo.groupItems.add();
        barras.name = "Barras";
        var errores = grupo.groupItems.add();
        errores.name = "Barras de error";
        var negroLinea = colorMuestra(doc, "Negro linea", cmyk(91, 79, 62, 97));
        var etiquetasD = grupo.groupItems.add();
        etiquetasD.name = "Etiquetas de datos";

        for (si = 0; si < ns; si++) {
            s = barrasSeries[si];
            var Ys = escala(ejeDe(s));
            for (k = 0; k < s.valores.length; k++) {
                if (s.valores[k] === null) { continue; }
                if (fecha && (ec.valores[k] === null || ec.valores[k] === undefined)) { continue; }
                var centro = fecha ? Xf(ec.valores[k]) : xEje + (k + 0.5) * anchoCat;
                var xb = centro - (ns - (ns - 1) * solape) * anchoBarra / 2 + si * anchoBarra * (1 - solape);
                var y1 = Ys(vCruce), y2 = Ys(s.valores[k]), vTope = s.valores[k];
                if (apilado) {
                    var vs = porCiento ? (totalAbs[k] ? s.valores[k] / totalAbs[k] : 0) : s.valores[k];
                    var desde = vs >= 0 ? sumaPos[k] : sumaNeg[k];
                    if (vs >= 0) { sumaPos[k] += vs; } else { sumaNeg[k] += vs; }
                    y1 = Ys(desde); y2 = Ys(desde + vs); vTope = desde + vs;
                }
                var r = barras.pathItems.rectangle(Math.max(y1, y2), xb, anchoBarra, Math.abs(y2 - y1));
                r.name = s.nombre.substr(0, 30) + " " + textoCategoria(ec.etiquetas[k] || k);
                aplicarTrama(doc, r, (s.estilos_por_punto && s.estilos_por_punto[String(k)]) || s.estilo);
                // Etiqueta de datos: por fuera del final de la barra, centrada (arriba; abajo si es negativa)
                var edat = s.etiquetas_datos;
                if (edat) {
                    var fmtD = edat.formato || ("#,##0" + (edat.decimales ? "." + new Array(edat.decimales + 1).join("0") : ""));
                    tf = textoPunto(etiquetasD, conFormato(s.valores[k], fmtD, ficha.idioma, pctEnUnidades(panel)), 0, 0, "Regular", CUERPO.etiquetas, Justification.CENTER);
                    b = tf.geometricBounds;
                    var negD = y2 < y1, yFinB = apilado ? Ys(vTope) : y2;
                    if (edat.posicion && edat.posicion !== "outEnd" && !apilado) { avisos.push("Etiquetas de datos «" + edat.posicion + "»: puestas al final de la barra, por fuera"); }
                    if (apilado) {
                        colocar(tf, xb + anchoBarra / 2, (y1 + y2) / 2 + (b[1] - b[3]) / 2, "centro");   // apiladas: en el centro del trozo
                    } else {
                        colocar(tf, xb + anchoBarra / 2, negD ? yFinB - mm(M.huecoEtiquetaDatos) : yFinB + mm(M.huecoEtiquetaDatos) + (b[1] - b[3]), "centro");
                    }
                    tf.name = "Etiqueta " + tf.contents;
                }
                var eb = s.barras_error;
                if (eb) {
                    var mas = eb.tipo === "cust" ? (eb.mas ? eb.mas[k] : 0) : eb.valor;
                    var menos = eb.tipo === "cust" ? (eb.menos ? eb.menos[k] : 0) : eb.valor;
                    var xc = xb + anchoBarra / 2, va = vTope + (eb.direccion === "minus" ? 0 : (mas || 0));
                    var vb = vTope - (eb.direccion === "plus" ? 0 : (menos || 0));
                    var ge = errores.groupItems.add();
                    linea(ge, xc, Ys(va), xc, Ys(vb), negroLinea, GROSOR.error);
                    if (!eb.sin_remate) {
                        var rem = mm(M.remateError) / 2;
                        linea(ge, xc - rem, Ys(va), xc + rem, Ys(va), negroLinea, GROSOR.error);
                        linea(ge, xc - rem, Ys(vb), xc + rem, Ys(vb), negroLinea, GROSOR.error);
                    }
                }
            }
        }
        // Áreas (apiladas o no; las invisibles solo suman: la base de una banda), recortadas por el área del gráfico
        var areas = grupo.groupItems.add();
        areas.name = "Áreas";
        var acum = [];
        for (si = 0; si < areasSeries.length; si++) {
            s = areasSeries[si];
            var ga = panel.grupos[s.grupo || 0] || {}, apilA = ga.agrupacion === "stacked" || ga.agrupacion === "percentStacked";
            var Ya2 = escala(ejeDe(s)), abajo = [], arriba = [];
            for (k = 0; k < s.valores.length; k++) {
                if (s.valores[k] === null || s.valores[k] === undefined) { continue; }
                var base0 = apilA ? (acum[k] || 0) : vCruce, tope = apilA ? base0 + s.valores[k] : s.valores[k];
                abajo.push([Xk(k), Ya2(base0)]);
                arriba.push([Xk(k), Ya2(tope)]);
                if (apilA) { acum[k] = tope; }
            }
            if (s.clase === "invisible" || arriba.length < 2) { continue; }
            abajo.reverse();
            var pa = areas.pathItems.add();
            pa.setEntirePath(arriba.concat(abajo));
            pa.closed = true;
            pa.name = s.nombre.substr(0, 40);
            if (s.clase === "trama" && s.estilo) { aplicarTrama(doc, pa, s.estilo); }
            else { pa.filled = true; pa.stroked = false; pa.fillColor = COLOR_REJILLA; avisos.push("Área «" + s.nombre + "» sin estilo de la guía: en gris"); }
        }
        if (areas.pageItems.length) {
            var mascA = areas.pathItems.rectangle(yTop, xEje, W, alto);
            mascA.move(areas, ElementPlacement.PLACEATBEGINNING);
            areas.clipped = true;
        }
        // Líneas, recortadas por el área del gráfico (como Excel: los datos fuera de la escala no se ven)
        var lineas = grupo.groupItems.add();
        lineas.name = "Líneas";
        for (si = lineasSeries.length - 1; si >= 0; si--) {
            s = lineasSeries[si];
            var Yl = escala(ejeDe(s)), tramo = [], tramos = [];
            for (k = 0; k < s.valores.length; k++) {
                if (s.valores[k] === null || s.valores[k] === undefined || (fecha && (ec.valores[k] === null || ec.valores[k] === undefined))) {
                    if (tramo.length) { tramos.push(tramo); tramo = []; }
                    continue;
                }
                tramo.push([Xk(k), Yl(s.valores[k])]);
            }
            if (tramo.length) { tramos.push(tramo); }
            for (var t = 0; t < tramos.length; t++) {
                if (tramos[t].length < 2) { continue; }
                var p = lineas.pathItems.add();
                p.setEntirePath(tramos[t]);
                p.closed = false;
                p.name = s.nombre.substr(0, 40);
                aplicarLinea(doc, p, s.estilo);
                if (s.ancho_pt) { p.strokeWidth = s.ancho_pt; }   // el grosor del Excel (2,25 pt, como los publicados)
            }
        }
        if (lineas.pageItems.length) {
            var mascara = lineas.pathItems.rectangle(yTop, xEje, W, alto);
            mascara.move(lineas, ElementPlacement.PLACEATBEGINNING);
            lineas.clipped = true;
        }
        // Solo marcadores (sin línea), encima de las barras
        var marcas = grupo.groupItems.add();
        marcas.name = "Marcadores";
        for (si = 0; si < marcadoresSeries.length; si++) {
            s = marcadoresSeries[si];
            var Ym = escala(ejeDe(s));
            for (k = 0; k < s.valores.length; k++) {
                if (s.valores[k] === null || s.valores[k] === undefined) { continue; }
                var ymk = Ym(s.valores[k]);
                if (ymk > yTop + 0.01 || ymk < yBase - 0.01) { continue; }   // fuera de la escala no se ve (Excel)
                marcador(doc, marcas, s.marcador, s.tamano_marcador || 5, Xk(k), ymk, s.estilo).name = s.nombre.substr(0, 30) + " " + textoCategoria(ec.etiquetas[k] || k);
            }
        }
        // Anotaciones (etiquetas de un rango de celdas): en su punto, a la derecha, más el desplazamiento del Excel;
        // con línea guía si se apartan
        var notasG = grupo.groupItems.add();
        notasG.name = "Anotaciones";
        var anchoG = mm(panel.caja_mm ? panel.caja_mm[2] : 160), altoG = mm(panel.caja_mm ? panel.caja_mm[3] : 50);
        for (k = 0; k < panel.series.length; k++) {
            s = panel.series[k];
            if (!s.anotaciones) { continue; }
            var Ya = escala(ejeDe(s));
            for (var ai = 0; ai < s.anotaciones.length; ai++) {
                var an = s.anotaciones[ai], val = s.valores[an.i];
                if (val === null || val === undefined) { continue; }
                var px = Xk(an.i), py = Ya(val);
                tf = textoPunto(notasG, an.texto, 0, 0, "Regular", CUERPO.etiquetas);
                b = tf.geometricBounds;
                colocar(tf, px + mm(M.huecoAnotacion) + an.dx * anchoG, py + (b[1] - b[3]) / 2 - an.dy * altoG, "izquierda");
                tf.name = "Anotación " + an.texto.substr(0, 30);
                b = tf.geometricBounds;
                if (Math.abs(an.dx) > 0.01 || Math.abs(an.dy) > 0.01) {
                    // Al punto del cuadro más cercano
                    var qx = Math.max(b[0], Math.min(px, b[2])), qy = Math.max(b[3], Math.min(py, b[1]));
                    linea(notasG, px, py, qx, qy, COLOR_EJE, GROSOR.guia);
                }
            }
        }

        // Etiquetas del eje de categorías (debajo del área del gráfico con «low»; si no, junto al eje)
        var yEtq = (ec.posicion_etiquetas === "low" ? yBase : yCat) - mm(M.etiquetasCatDesdeTrazado);
        var etiquetasC = grupo.groupItems.add();
        etiquetasC.name = "Categorías";
        var yBajo = yEtq;
        if (fecha) {
            for (k = 0; k < ec.etiquetas.length; k++) {
                tf = textoPunto(etiquetasC, ec.etiquetas[k].texto, 0, 0, "Regular", CUERPO.ejes, Justification.CENTER);
                if (ec.giro_etiquetas) { tf.rotate(-ec.giro_etiquetas); }   // −90 de Excel: de abajo arriba
                colocar(tf, Xf(ec.etiquetas[k].valor), yEtq, "centro");
                yBajo = Math.min(yBajo, tf.geometricBounds[3]);
            }
        } else {
            for (k = 0; k < n; k += (ec.salto_etiquetas || 1)) {
                tf = textoPunto(etiquetasC, textoCategoria(ec.etiquetas[k]), 0, 0, "Regular", CUERPO.ejes, Justification.CENTER);
                if (ec.giro_etiquetas) { tf.rotate(-ec.giro_etiquetas); } else { partirAlAncho(tf, anchoCat * (ec.salto_etiquetas || 1) - mm(1)); }
                colocar(tf, Xk(k), yEtq, "centro");
                yBajo = Math.min(yBajo, tf.geometricBounds[3]);
            }
            // Categorías de varios niveles: cada grupo centrado debajo de las suyas; separadores (del eje hacia
            // abajo) entre categorías hasta el final de su nivel y entre grupos hasta el final del último
            if (ec.niveles && ec.niveles.length && entre) {
                var finNivel = [yBajo], yN = yBajo, nv, gi, gr;
                for (nv = 0; nv < ec.niveles.length; nv++) {
                    var bajoN = yN;
                    for (gi = 0; gi < ec.niveles[nv].length; gi++) {
                        gr = ec.niveles[nv][gi];
                        tf = textoPunto(etiquetasC, gr.texto, 0, 0, "Regular", CUERPO.ejes, Justification.CENTER);
                        colocar(tf, xEje + (gr.desde + gr.hasta + 1) / 2 * anchoCat, yN - mm(M.etiquetasCatDesdeTrazado), "centro");
                        bajoN = Math.min(bajoN, tf.geometricBounds[3]);
                    }
                    yN = bajoN;
                    finNivel.push(yN);
                }
                var yFinTodo = yN - mm(M.etiquetasCatDesdeTrazado) / 2;
                for (k = 0; k <= n; k++) {
                    var hasta = finNivel[0] - mm(M.etiquetasCatDesdeTrazado) / 2;
                    for (nv = 0; nv < ec.niveles.length; nv++) {
                        for (gi = 0; gi < ec.niveles[nv].length; gi++) {
                            if (ec.niveles[nv][gi].desde === k || ec.niveles[nv][gi].hasta + 1 === k) { hasta = nv === ec.niveles.length - 1 ? yFinTodo : finNivel[nv + 1] - mm(M.etiquetasCatDesdeTrazado) / 2; }
                        }
                    }
                    linea(ejes, xEje + k * anchoCat, yCat, xEje + k * anchoCat, hasta, COLOR_EJE, GROSOR.eje);
                }
                yBajo = yN;
            }
        }
        rejilla.zOrder(ZOrderMethod.SENDTOBACK);
        areas.zOrder(ZOrderMethod.BRINGTOFRONT);
        ejes.zOrder(ZOrderMethod.BRINGTOFRONT);
        lineas.zOrder(ZOrderMethod.BRINGTOFRONT);
        errores.zOrder(ZOrderMethod.BRINGTOFRONT);
        etiquetasD.zOrder(ZOrderMethod.BRINGTOFRONT);
        marcas.zOrder(ZOrderMethod.BRINGTOFRONT);
        notasG.zOrder(ZOrderMethod.BRINGTOFRONT);
        return {xEje: xEje, xFin: xFin, yBase: yBase, yEtiquetas: yEtq, yBajo: yBajo, avisos: avisos};
    }

    // Dispersión (G_IA2025_1.31 a): eje X de valores abajo, eje Y a la izquierda; cada eje cruza al otro donde dice
    // el Excel; números «low» en el borde del área; marcadores (con su estilo por punto), líneas (la diagonal),
    // anotaciones con guía y títulos de los ejes donde estaban. geo: {xEje, xFin, chart: {x, y, w, h}}
    function dibujarDispersion(doc, capa, panel, ficha, yTop, geo) {
        var avisos = [], grupo = capa.groupItems.add(), k, tf, b, v;
        grupo.name = "Gráfico panel " + panel.n;
        var ex = null, ey = null;
        for (k = 0; k < panel.ejes_valores.length; k++) {
            var e = panel.ejes_valores[k];
            if ((e.lado === "abajo" || e.lado === "arriba") && !ex) { ex = e; } else if (!ey) { ey = e; }
        }
        if (!ex || !ey) { return {xEje: geo.xEje, yBase: yTop, yBajo: yTop, avisos: ["Dispersión sin sus dos ejes de valores"]}; }
        var xEje = geo.xEje, xFin = geo.xFin, W = xFin - xEje, alto = mm(panel.trazado_mm ? panel.trazado_mm[3] : 39), yBase = yTop - alto;
        function X(val) { return xEje + (val - ex.min) / (ex.max - ex.min) * W; }
        function Y(val) { return yBase + (val - ey.min) / (ey.max - ey.min) * alto; }
        function marcasDe(eje) { var out = []; for (var i = 0, w = eje.min; w <= eje.max + eje.paso / 1000 && i < 200; i++, w = eje.min + i * eje.paso) { out.push(Math.round(w * 1e9) / 1e9); } return out; }
        var vx = marcasDe(ex), vy = marcasDe(ey);
        var xCruce = ey.cruce_en !== null && ey.cruce_en !== undefined ? ey.cruce_en : (ex.min <= 0 && ex.max >= 0 ? 0 : ex.min);   // dónde va el eje Y (en X)
        var yCruce = ex.cruce_en !== null && ex.cruce_en !== undefined ? ex.cruce_en : (ey.min <= 0 && ey.max >= 0 ? 0 : ey.min);   // dónde va el eje X (en Y)
        // (cruce_en de un eje = dónde lo cruza el otro, en unidades de este: ver ficha.eje_valores)
        xCruce = ex.cruce_en !== null && ex.cruce_en !== undefined ? ex.cruce_en : xCruce;
        yCruce = ey.cruce_en !== null && ey.cruce_en !== undefined ? ey.cruce_en : yCruce;
        // Cruce fuera de la escala (cruza en 0 con la escala de 40 a 140: G_DO2628_01 1.c): Excel lo pone en el extremo
        xCruce = Math.max(ex.min, Math.min(ex.max, xCruce));
        yCruce = Math.max(ey.min, Math.min(ey.max, yCruce));
        var rejilla = grupo.groupItems.add(), ejes = grupo.groupItems.add();
        rejilla.name = "Rejilla"; ejes.name = "Ejes";
        if (ey.rejilla) { for (k = 0; k < vy.length; k++) { if (Math.abs(vy[k] - yCruce) > 1e-9) { linea(rejilla, xEje, Y(vy[k]), xFin, Y(vy[k]), COLOR_REJILLA, GROSOR.rejilla); } } }
        if (ex.rejilla) { for (k = 0; k < vx.length; k++) { if (Math.abs(vx[k] - xCruce) > 1e-9) { linea(rejilla, X(vx[k]), yTop, X(vx[k]), yBase, COLOR_REJILLA, GROSOR.rejilla); } } }
        var lm = mm(M.marcaValores);
        if (ex.visible !== false) {
            linea(ejes, xEje, Y(yCruce), xFin, Y(yCruce), COLOR_EJE, GROSOR.eje);
            for (k = 0; k < vx.length; k++) {
                var dxm = ex.marcas === "cross" ? [lm / 2, -lm / 2] : (ex.marcas === "in" ? [lm, 0] : (ex.marcas === "out" ? [0, -lm] : null));
                if (dxm) { linea(ejes, X(vx[k]), Y(yCruce) + dxm[0], X(vx[k]), Y(yCruce) + dxm[1], COLOR_EJE, GROSOR.eje); }
                if (ex.etiquetas === "none") { continue; }
                tf = textoPunto(grupo, conFormato(vx[k], ex.formato, ficha.idioma, pctEnUnidades(panel)), 0, 0, "Regular", CUERPO.ejes, Justification.CENTER);
                colocar(tf, X(vx[k]), (ex.etiquetas === "low" ? yBase : Y(yCruce)) - mm(M.etiquetasCatDesdeTrazado), "centro");
            }
        }
        if (ey.visible !== false) {
            linea(ejes, X(xCruce), yTop, X(xCruce), yBase, COLOR_EJE, GROSOR.eje);
            for (k = 0; k < vy.length; k++) {
                var dym = ey.marcas === "cross" ? [-lm / 2, lm / 2] : (ey.marcas === "in" ? [0, lm] : (ey.marcas === "out" ? [-lm, 0] : null));
                if (dym) { linea(ejes, X(xCruce) + dym[0], Y(vy[k]), X(xCruce) + dym[1], Y(vy[k]), COLOR_EJE, GROSOR.eje); }
                if (ey.etiquetas === "none") { continue; }
                tf = textoPunto(grupo, conFormato(vy[k], ey.formato, ficha.idioma, pctEnUnidades(panel)), 0, 0, "Regular", CUERPO.ejes, Justification.RIGHT);
                b = tf.geometricBounds;
                colocar(tf, (ey.etiquetas === "low" ? xEje : X(xCruce)) - mm(M.huecoEtiquetasValores), Y(vy[k]) + (b[1] - b[3]) / 2, "derecha");
            }
        }
        // Series: líneas (recortadas) y marcadores
        var lineas = grupo.groupItems.add(), marcas = grupo.groupItems.add(), notas = grupo.groupItems.add(), s, i;
        lineas.name = "Líneas"; marcas.name = "Marcadores"; notas.name = "Anotaciones";
        for (k = 0; k < panel.series.length; k++) {
            s = panel.series[k];
            var xs = s.valores_x || [], pts = [];
            for (i = 0; i < s.valores.length; i++) {
                if (s.valores[i] === null || s.valores[i] === undefined || xs[i] === null || xs[i] === undefined) { continue; }
                pts.push([X(xs[i]), Y(s.valores[i]), i]);
            }
            if (s.clase === "linea" && pts.length > 1) {
                var pl = lineas.pathItems.add(), cam = [];
                for (i = 0; i < pts.length; i++) { cam.push([pts[i][0], pts[i][1]]); }
                pl.setEntirePath(cam); pl.closed = false; pl.name = s.nombre.substr(0, 40);
                aplicarLinea(doc, pl, s.estilo);
                if (s.ancho_pt) { pl.strokeWidth = s.ancho_pt; }
            }
            if (s.marcador && s.marcador !== "none") {
                for (i = 0; i < pts.length; i++) {
                    if (pts[i][0] < xEje - 0.01 || pts[i][0] > xFin + 0.01 || pts[i][1] > yTop + 0.01 || pts[i][1] < yBase - 0.01) { continue; }
                    marcador(doc, marcas, s.marcador, s.tamano_marcador || 5, pts[i][0], pts[i][1], (s.estilos_por_punto && s.estilos_por_punto[String(pts[i][2])]) || s.estilo);
                }
            }
            if (s.anotaciones) {
                for (i = 0; i < s.anotaciones.length; i++) {
                    var an = s.anotaciones[i];
                    if (s.valores[an.i] === null || s.valores[an.i] === undefined || xs[an.i] === null || xs[an.i] === undefined) { continue; }
                    var px = X(xs[an.i]), py = Y(s.valores[an.i]);
                    tf = textoPunto(notas, an.texto, 0, 0, "Regular", CUERPO.etiquetas);
                    b = tf.geometricBounds;
                    colocar(tf, px + mm(M.huecoAnotacion) + an.dx * geo.chart.w, py + (b[1] - b[3]) / 2 - an.dy * geo.chart.h, "izquierda");
                    tf.name = "Anotación " + an.texto.substr(0, 30);
                    b = tf.geometricBounds;
                    if (Math.abs(an.dx) > 0.01 || Math.abs(an.dy) > 0.01) {
                        var qx = Math.max(b[0], Math.min(px, b[2])), qy = Math.max(b[3], Math.min(py, b[1]));
                        linea(notas, px, py, qx, qy, COLOR_EJE, GROSOR.guia);
                    }
                }
            }
        }
        if (lineas.pageItems.length) {
            var masc = lineas.pathItems.rectangle(yTop, xEje, W, alto);
            masc.move(lineas, ElementPlacement.PLACEATBEGINNING);
            lineas.clipped = true;
        }
        // Títulos de los ejes, donde estaban en el Excel (esquina de arriba a la izquierda de su caja)
        var yBajo = yBase - mm(M.etiquetasCatDesdeTrazado) - mm(3);
        var ejesT = [ex, ey];
        for (k = 0; k < 2; k++) {
            var et = ejesT[k];
            if (!et.titulo) { continue; }
            tf = textoPunto(grupo, et.titulo, 0, 0, "Regular", CUERPO.ejes);
            tf.name = "Título del eje " + et.titulo;
            if (et.titulo_giro) { tf.rotate(-et.titulo_giro); }
            if (et.titulo_rel) {
                b = tf.geometricBounds;
                tf.translate(geo.chart.x + et.titulo_rel[0] * geo.chart.w - b[0], geo.chart.y - et.titulo_rel[1] * geo.chart.h - b[1]);
            } else if (k === 0) { colocar(tf, xFin, yBase - mm(M.etiquetasCatDesdeTrazado) - mm(4), "derecha"); }
            else { b = tf.geometricBounds; tf.translate(xEje - mm(10) - b[0], (yTop + yBase) / 2 + (b[1] - b[3]) / 2 - b[1]); }
            yBajo = Math.min(yBajo, tf.geometricBounds[3]);
        }
        rejilla.zOrder(ZOrderMethod.SENDTOBACK);
        ejes.zOrder(ZOrderMethod.BRINGTOFRONT);
        lineas.zOrder(ZOrderMethod.BRINGTOFRONT);
        marcas.zOrder(ZOrderMethod.BRINGTOFRONT);
        notas.zOrder(ZOrderMethod.BRINGTOFRONT);
        return {xEje: xEje, xFin: xFin, yBase: yBase, yBajo: yBajo, avisos: avisos};
    }

    // Tarta o anillo (G_IA2025_1.10): porciones desde las 12 (más el ángulo de la primera), en el sentido de las
    // agujas, cada una con su trama; etiquetas en el centro del aro (o a medio radio en la tarta) más su
    // desplazamiento del Excel (fracciones del gráfico). geo: área del trazado en pt y tamaño del gráfico
    function dibujarTarta(doc, capa, panel, ficha, geo) {
        var avisos = [], grupo = capa.groupItems.add(), k;
        grupo.name = "Gráfico panel " + panel.n;
        var s = null;
        for (k = 0; k < panel.series.length; k++) { if (panel.series[k].valores && panel.series[k].valores.length) { s = panel.series[k]; break; } }
        if (!s) { return {xEje: geo.xUnidades, yBase: geo.y - geo.h, yBajo: geo.y - geo.h, avisos: ["Tarta sin datos"]}; }
        if (panel.series.length > 1) { avisos.push("Tarta con varias series: solo se dibuja la primera"); }
        var R = Math.min(geo.w, geo.h) / 2, cx = geo.x + geo.w / 2, cy = geo.y - geo.h / 2;
        var r0 = R * (s.agujero || 0) / 100, total = 0, a0 = (s.angulo || 0);
        for (k = 0; k < s.valores.length; k++) { total += Math.abs(s.valores[k] || 0); }
        function punto(rad, grados) { var t = (90 - grados) * Math.PI / 180; return [cx + rad * Math.cos(t), cy + rad * Math.sin(t)]; }
        var porciones = grupo.groupItems.add(), etiquetas = grupo.groupItems.add(), yBajo = cy - R;
        porciones.name = "Porciones"; etiquetas.name = "Etiquetas de datos";
        var ed = s.etiquetas_datos, sinPct = pctEnUnidades(panel);
        for (k = 0; k < s.valores.length; k++) {
            var v = Math.abs(s.valores[k] || 0);
            if (!v) { continue; }
            var a1 = a0 + v / total * 360, pts = [], g;
            for (g = a0; g < a1; g += 1) { pts.push(punto(R, g)); }
            pts.push(punto(R, a1));
            if (r0 > 0) { for (g = a1; g > a0; g -= 1) { pts.push(punto(r0, g)); } pts.push(punto(r0, a0)); }
            else { pts.push([cx, cy]); }
            var pp = porciones.pathItems.add();
            pp.setEntirePath(pts);
            pp.closed = true;
            pp.name = (s.categorias ? s.categorias[k] : "Porción " + k);
            aplicarTrama(doc, pp, (s.estilos_por_punto && s.estilos_por_punto[String(k)]) || s.estilo);
            if (ed && !(ed.sueltas && ed.sueltas[String(k)] === null)) {
                var fmt = ed.formato || ("#,##0" + (ed.decimales ? "." + new Array(ed.decimales + 1).join("0") : ""));
                var tf = textoPunto(etiquetas, conFormato(s.valores[k], fmt, ficha.idioma, sinPct), 0, 0, "Regular", CUERPO.etiquetas, Justification.CENTER);
                var c = punto(r0 > 0 ? (R + r0) / 2 : R * 0.6, (a0 + a1) / 2), d = ed.sueltas && ed.sueltas[String(k)];
                var b = tf.geometricBounds;
                colocar(tf, c[0] + (d ? d[0] * geo.anchoG : 0), c[1] - (d ? d[1] * geo.altoG : 0) + (b[1] - b[3]) / 2, "centro");
                tf.name = "Etiqueta " + tf.contents;
                yBajo = Math.min(yBajo, tf.geometricBounds[3]);
            }
            a0 = a1;
        }
        if (sinPct && ed && /%/.test(ed.formato || "")) { avisos.push("«%» quitado de las cifras de la tarta: ya va en las unidades"); }
        return {xEje: geo.xUnidades, yBase: cy - R, yBajo: yBajo, avisos: avisos};
    }

    // Series de barras con trama (las demás, aviso: aún no se dibujan)
    function seriesDeBarras(panel, avisos) {
        var out = [], k, s;
        for (k = 0; k < panel.series.length; k++) {
            s = panel.series[k];
            if (s.tipo === "barra" && s.clase === "trama") { out.push(s); }
            else if (s.clase !== "invisible") { avisos.push("Serie «" + s.nombre + "» (" + s.tipo + "): aún no se dibuja"); }
        }
        return out;
    }

    // Con «%» en las unidades, las cifras con formato de porcentaje van sin él (en Excel no se puede quitar sin tocar
    // los datos del autor: el motor lo deja y avisa de quitarlo en Illustrator; decisión del usuario, 2026-11-26)
    function pctEnUnidades(panel) { return /%/.test(textoPlano(panel.unidades) + textoPlano(panel.unidades_derecha)); }

    // Como Excel: una etiqueta de categoría más ancha que su hueco se parte por los espacios (G_IA2025_1.15)
    function partirAlAncho(tf, ancho) {
        var b = tf.geometricBounds;
        if (b[2] - b[0] <= ancho) { return; }
        var parrafos = tf.contents.split("\r"), out = [], i, j;
        for (i = 0; i < parrafos.length; i++) {
            var palabras = parrafos[i].split(" "), actual = "";
            for (j = 0; j < palabras.length; j++) {
                var prueba = actual ? actual + " " + palabras[j] : palabras[j];
                tf.contents = prueba;
                if (actual && tf.geometricBounds[2] - tf.geometricBounds[0] > ancho) { out.push(actual); actual = palabras[j]; }
                else { actual = prueba; }
            }
            out.push(actual);
        }
        tf.contents = out.join("\r");
    }

    function textoCategoria(t) {
        var s = typeof t === "string" ? t : (t ? t.texto : "");
        // Entidades sin convertir («S&amp;P») y espacios del autor al empezar o acabar cada línea (G_IA2025_1.15)
        s = String(s).replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"');
        var lineas = s.split(/\r\n|\r|\n/), i;
        for (i = 0; i < lineas.length; i++) { lineas[i] = lineas[i].replace(/^\s+|\s+$/g, ""); }
        return lineas.join("\r");
    }

    // ------------------------------------------------------------ dibujo de un panel de barras horizontales
    function dibujarPanelH(doc, capa, panel, ficha, x0, yTop, ancho) {
        var avisos = [];
        var grupo = capa.groupItems.add();
        grupo.name = "Gráfico panel " + panel.n;
        var ev = panel.ejes_valores[0], ec = panel.eje_categorias;
        var vmin = ev.min, vmax = ev.max, paso = ev.paso, k, tf, b;
        var alto = mm(panel.trazado_mm ? panel.trazado_mm[3] : 39);
        var series = seriesDeBarras(panel, avisos);
        if (pctEnUnidades(panel) && /%/.test((ev.formato || "") + (series.length && series[0].etiquetas_datos ? series[0].etiquetas_datos.formato || "" : ""))) {
            avisos.push("«%» quitado de las cifras: ya va en las unidades");
        }
        var n = ec.etiquetas.length || (series.length ? series[0].valores.length : 0);

        // Categorías a la izquierda, alineadas a la derecha: su ancho dice dónde va el eje
        var etiquetasC = grupo.groupItems.add();
        etiquetasC.name = "Categorías";
        var tfsC = [], maxAncho = 0;
        for (k = 0; k < n; k++) {
            tf = textoPunto(etiquetasC, textoCategoria(ec.etiquetas[k]), 0, 0, "Regular", CUERPO.ejes, Justification.RIGHT);
            tfsC.push(tf);
            maxAncho = Math.max(maxAncho, tf.geometricBounds[2] - tf.geometricBounds[0]);
        }
        var xEje = x0 + maxAncho + mm(M.huecoEtiquetasValores);
        var xFin = x0 + ancho, W = xFin - xEje, yBase = yTop - alto, hCat = alto / n;
        function X(valor) { return xEje + (valor - vmin) / (vmax - vmin) * W; }
        // Excel: la primera categoría abajo (arriba con el eje al revés)
        function Yc(i) { return ec.al_reves ? yTop - (i + 0.5) * hCat : yBase + (i + 0.5) * hCat; }
        for (k = 0; k < n; k++) {
            b = tfsC[k].geometricBounds;
            colocar(tfsC[k], xEje - mm(M.huecoEtiquetasValores), Yc(k) + (b[1] - b[3]) / 2, "derecha");
        }

        // Números del eje de valores, debajo, centrados en su marca
        var etiquetasV = grupo.groupItems.add();
        etiquetasV.name = "Valores";
        var valores = [], v, yEtq = yBase - mm(M.etiquetasCatDesdeTrazado), yBajo = yEtq;
        for (v = vmin, k = 0; v <= vmax + paso / 1000 && k < 100; v += paso, k++) { valores.push(Math.round(v / paso) * paso); }
        for (k = 0; k < valores.length; k++) {
            tf = textoPunto(etiquetasV, conFormato(valores[k], ev.formato, ficha.idioma, pctEnUnidades(panel)), 0, 0, "Regular", CUERPO.ejes, Justification.CENTER);
            colocar(tf, X(valores[k]), yEtq, "centro");
            yBajo = Math.min(yBajo, tf.geometricBounds[3]);
        }

        var vCruce = ev.cruce_en !== null && ev.cruce_en !== undefined ? ev.cruce_en
            : (ev.cruce === "max" ? vmax : (ev.cruce === "min" ? vmin : (vmin <= 0 && vmax >= 0 ? 0 : vmin)));
        vCruce = Math.max(Math.min(vmin, vmax), Math.min(Math.max(vmin, vmax), vCruce));   // fuera de la escala: Excel lo pone en el extremo (G_DO2628_03: cruza en 0, escala de 6 a 9)

        // Rejilla vertical (sin la línea del eje de categorías)
        var rejilla = grupo.groupItems.add();
        rejilla.name = "Rejilla";
        if (ev.rejilla) {
            for (k = 0; k < valores.length; k++) {
                if (Math.abs(valores[k] - vCruce) < paso / 1000) { continue; }
                linea(rejilla, X(valores[k]), yTop, X(valores[k]), yBase, COLOR_REJILLA, GROSOR.rejilla);
            }
        }

        // Ejes y marcas: el de categorías, vertical en el cruce; el de valores, abajo
        var ejes = grupo.groupItems.add();
        ejes.name = "Ejes";
        var xCat = X(vCruce), lv = mm(M.marcaValores);
        linea(ejes, xCat, yTop, xCat, yBase, COLOR_EJE, GROSOR.eje);
        linea(ejes, xEje, yBase, xFin, yBase, COLOR_EJE, GROSOR.eje);
        for (k = 0; k < valores.length; k++) {
            var xm = X(valores[k]);
            if (ev.marcas === "in") { linea(ejes, xm, yBase, xm, yBase + lv, COLOR_EJE, GROSOR.eje); }
            else if (ev.marcas === "out") { linea(ejes, xm, yBase - lv, xm, yBase, COLOR_EJE, GROSOR.eje); }
            else if (ev.marcas === "cross") { linea(ejes, xm, yBase - lv / 2, xm, yBase + lv / 2, COLOR_EJE, GROSOR.eje); }
        }
        for (k = 0; k <= n; k++) {
            var ym = yBase + k * hCat;
            if (ec.marcas === "in") { linea(ejes, xCat, ym, xCat + lv, ym, COLOR_EJE, GROSOR.eje); }
            else if (ec.marcas === "out") { linea(ejes, xCat - lv, ym, xCat, ym, COLOR_EJE, GROSOR.eje); }
            else if (ec.marcas === "cross") { linea(ejes, xCat - mm(M.marcaCategorias) / 2, ym, xCat + mm(M.marcaCategorias) / 2, ym, COLOR_EJE, GROSOR.eje); }
        }

        // Barras (agrupadas; en Excel la primera serie, la más baja del grupo) y etiquetas de datos
        var g0 = panel.grupos[0] || {}, hueco = (g0.hueco !== undefined ? g0.hueco : 150) / 100;
        var solape = (g0.solape || 0) / 100, ns = series.length;
        var grueso = hCat / (ns - (ns - 1) * solape + hueco);
        var barras = grupo.groupItems.add();
        barras.name = "Barras";
        var etiquetasD = grupo.groupItems.add();
        etiquetasD.name = "Etiquetas de datos";
        for (var si = 0; si < ns; si++) {
            var s = series[si], ed = s.etiquetas_datos;
            for (k = 0; k < s.valores.length; k++) {
                if (s.valores[k] === null) { continue; }
                var abajo = Yc(k) - (ns - (ns - 1) * solape) * grueso / 2 + si * grueso * (1 - solape);
                var xa = X(vCruce), xb = X(s.valores[k]);
                var r = barras.pathItems.rectangle(abajo + grueso, Math.min(xa, xb), Math.abs(xb - xa), grueso);
                r.name = s.nombre.substr(0, 30) + " " + textoCategoria(ec.etiquetas[k]);
                aplicarTrama(doc, r, (s.estilos_por_punto && s.estilos_por_punto[String(k)]) || s.estilo);
                if (ed) {
                    var formato = ed.formato || ("#,##0" + (ed.decimales ? "." + new Array(ed.decimales + 1).join("0") : ""));
                    tf = textoPunto(etiquetasD, conFormato(s.valores[k], formato, ficha.idioma, pctEnUnidades(panel)), 0, 0, "Regular", CUERPO.etiquetas);
                    b = tf.geometricBounds;
                    var negativo = xb < xa;
                    if (ed.posicion && ed.posicion !== "outEnd") { avisos.push("Etiquetas de datos «" + ed.posicion + "»: puestas al final de la barra, por fuera"); ed.posicion = "outEnd"; }
                    colocar(tf, negativo ? xb - mm(M.huecoEtiquetaDatos) : xb + mm(M.huecoEtiquetaDatos),
                            abajo + grueso / 2 + (b[1] - b[3]) / 2, negativo ? "derecha" : "izquierda");
                }
            }
        }

        // Unidades al final del eje (abajo a la derecha, debajo de los números)
        if (panel.unidades && panel.unidades_al_final_del_eje) {
            tf = textoPunto(grupo, panel.unidades, 0, 0, "Regular", CUERPO.unidades);
            tf.name = "Unidades panel " + panel.n;
            colocar(tf, xFin, yEtq - mm(M.unidadesFinalDesdeValores), "derecha");
            yBajo = Math.min(yBajo, tf.geometricBounds[3]);
        }
        rejilla.zOrder(ZOrderMethod.SENDTOBACK);
        ejes.zOrder(ZOrderMethod.BRINGTOFRONT);
        return {xEje: xEje, yBase: yBase, yEtiquetas: yEtq, yBajo: yBajo, avisos: avisos, unidadesPuestas: !!panel.unidades_al_final_del_eje};
    }

    // ------------------------------------------------------------ FUENTE y notas
    function ponerFuente(capa, ficha, x, yArriba, ancho) {
        var parrafos = [], i;
        if (ficha.fuente) { for (i = 0; i < ficha.fuente.length; i++) { parrafos.push(ficha.fuente[i]); } }
        if (ficha.notas && ficha.notas.length) {
            parrafos.push([{t: ""}]);
            for (i = 0; i < ficha.notas.length; i++) { parrafos.push(ficha.notas[i]); }
        }
        var tf = cuadroArea(capa, parrafos, x, yArriba, ancho, "Light", CUERPO.fuente, null);
        tf.name = "FUENTE";
        tf.textRange.characterAttributes.tracking = TRACKING_FUENTE;
        tf.textRange.paragraphAttributes.hyphenation = false;
        // Rótulo («FUENTE:», «FUENTES:», «SOURCE:»…) y letras de las notas en Medium; sangría de las notas
        for (i = 0; i < tf.paragraphs.length; i++) {
            var p = tf.paragraphs[i], t = p.contents, m;
            if (!t) { continue; }
            m = /^((?:FUENTES?|SOURCES?|NOTAS?|NOTES?)\s*:)/.exec(t);
            if (m) {
                for (var j = 0; j < m[1].length; j++) { p.characters[j].characterAttributes.textFont = roboto("Medium", false); }
            }
            if (/^[a-z]\t/.test(t)) {
                p.characters[0].characterAttributes.textFont = roboto("Medium", false);
                p.paragraphAttributes.leftIndent = SANGRIA_NOTA;
                p.paragraphAttributes.firstLineIndent = -SANGRIA_NOTA;
                var tab = new TabStopInfo();
                tab.position = SANGRIA_NOTA;
                tab.alignment = TabStopAlignment.Left;
                p.paragraphAttributes.tabStops = [tab];
            }
        }
        ajustarAlto(tf);
        return tf;
    }

    // ------------------------------------------------------------ plantilla de Gráficos (capa «GRÁFICOS-CUADROS»)
    // Sin «Gráfico N» ni título (van en InDesign). Cada panel en su capa «Panel N», con el título de panel y las
    // leyendas de la plantilla (sus estilos y su x); las posiciones verticales, las del Excel colocado por el motor,
    // contadas desde el título del panel 1 de la plantilla. La FUENTE en su marco «FUENTE: SIN BOTÓN».
    function buscarTexto(contenedor, prueba) {
        var i, it, r;
        for (i = 0; i < contenedor.pageItems.length; i++) {
            it = contenedor.pageItems[i];
            if (it.typename === "TextFrame" && prueba(it)) { return it; }
            if (it.typename === "GroupItem") { r = buscarTexto(it, prueba); if (r) { return r; } }
        }
        return null;
    }

    function estiloTituloPanel(texto) {
        var m = /^\s*(A?)(\d+(?:\.\d+)*)\.[a-z]/.exec(texto), largo;
        if (!m) { return "Título panel X.a"; }
        largo = m[2].length > 1;   // «1.1.a», «12.a» → XX.a
        return "Título panel " + (m[1] ? "A" : "") + (largo ? "XX.a" : "X.a");
    }

    function aplicarEstiloParrafo(doc, rango, nombre) {
        try { doc.paragraphStyles.getByName(nombre).applyTo(rango, true); return true; } catch (e) { log("Sin estilo de párrafo «" + nombre + "»"); return false; }
    }

    function aplicarEstiloCaracter(doc, rango, nombre) {
        try { doc.characterStyles.getByName(nombre).applyTo(rango, true); return true; } catch (e) { return false; }
    }

    // Texto con sus trozos sin tocar el estilo del cuadro (solo cursivas, negritas, superíndices)
    function ponerTextoEstilo(doc, tf, parrafos) {
        var contenido = [], marcas = [], pos = 0, i, j, r;
        for (i = 0; i < parrafos.length; i++) {
            for (j = 0; j < parrafos[i].length; j++) {
                r = parrafos[i][j];
                marcas.push({ini: pos, n: r.t.length, i: !!r.i, b: !!r.b, sup: !!r.sup, sub: !!r.sub});
                contenido.push(r.t);
                pos += r.t.length;
            }
            if (i < parrafos.length - 1) { contenido.push("\r"); pos += 1; }
        }
        tf.contents = contenido.join("");
        for (i = 0; i < marcas.length; i++) {
            if (!marcas[i].n || !(marcas[i].i || marcas[i].b || marcas[i].sup || marcas[i].sub)) { continue; }
            for (j = marcas[i].ini; j < marcas[i].ini + marcas[i].n; j++) {
                var ch = tf.characters[j];
                if (marcas[i].i) { aplicarEstiloCaracter(doc, ch, marcas[i].b ? "Cursiva Bold" : "Cursiva"); }
                else if (marcas[i].b) { aplicarEstiloCaracter(doc, ch, "Medium"); }
                if (marcas[i].sup) { ch.characterAttributes.baselinePosition = FontBaselineOption.SUPERSCRIPT; }
                if (marcas[i].sub) { ch.characterAttributes.baselinePosition = FontBaselineOption.SUBSCRIPT; }
            }
        }
    }

    // Dónde acaba de verdad el texto (un cuadro de área mide todo su ancho): con una copia en contornos
    function derechaTexto(tf) {
        try { var c = tf.duplicate().createOutline(), x = c.geometricBounds[2]; c.remove(); return x; } catch (e) { return tf.geometricBounds[2]; }
    }

    // Capa «Panel n» (n > 3) copiada de la «Panel 3» de la plantilla: su título («X.c» → «X.d»…) y sus leyendas
    function capaPanelExtra(raiz, n) {
        try { raiz.layers.getByName("Panel " + n); return; } catch (e) {}
        var modelo = raiz.layers.getByName("Panel 3"), nueva = raiz.layers.add(), i, j, it;
        modelo.locked = false;
        nueva.name = "Panel " + n;
        nueva.move(modelo, ElementPlacement.PLACEAFTER);
        for (i = modelo.pageItems.length - 1; i >= 0; i--) {
            it = modelo.pageItems[i];
            if (it.parent !== modelo || /^Texto\+flecha/.test(it.name)) { continue; }
            it.duplicate(nueva, ElementPlacement.PLACEATBEGINNING);
        }
        var t = buscarTexto(nueva, function (x) { return /^X\.c/.test(x.contents); });
        if (t) { t.contents = t.contents.replace(/^X\.c/, "X." + "abcdefghij".charAt(n - 1)); }
        for (i = 0; i < modelo.layers.length; i++) {
            var sub = modelo.layers[i], subN = nueva.layers.add();
            sub.locked = false;
            subN.name = sub.name.replace(/3$/, String(n));
            for (j = sub.pageItems.length - 1; j >= 0; j--) { sub.pageItems[j].duplicate(subN, ElementPlacement.PLACEATBEGINNING); }
        }
    }

    function moverArriba(item, yArriba) { item.translate(0, yArriba - item.geometricBounds[1]); }

    function principalGraficos(doc, ficha) {
        var raiz = doc.layers.getByName("GRÁFICOS-CUADROS");
        raiz.locked = false;
        raiz.visible = true;
        var capaF = raiz.layers.getByName("FUENTES");
        capaF.locked = false;
        var tfF = capaF.textFrames.getByName("FUENTE: SIN BOTÓN");
        var L = tfF.geometricBounds[0];
        var avisos = [], n, i, k;
        // Más de 3 paneles (G_DO2628_01, 2×2): capas «Panel 4»… copiadas de la «Panel 3» de la plantilla
        var nPaneles = Math.max(3, ficha.paneles.length);
        for (n = 4; n <= nPaneles; n++) { capaPanelExtra(raiz, n); }

        // Origen vertical: el título del panel 1 de la plantilla ↔ el del Excel
        var capa1 = raiz.layers.getByName("Panel 1");
        var tit1 = buscarTexto(capa1, function (t) { return /^X\.a/.test(t.contents); });
        if (!tit1) { throw new Error("No encuentro «X.a  Título del panel 1» en la capa «Panel 1»"); }
        var p1 = ficha.paneles[0];
        ponerColorTema(doc, ficha, avisos);
        var basePanel = bandaTitulo(doc, raiz, ficha, avisos);
        if (basePanel !== null) { tit1.translate(0, basePanel); }
        var y0 = tit1.geometricBounds[1];
        var yExcel0 = p1.titulo_caja_mm ? p1.titulo_caja_mm[1] : (p1.caja_mm[1] - 10);
        function Yai(ymm) { return y0 - mm(ymm - yExcel0); }
        function Xai(xmm) { return L + mm(xmm); }
        var yFinal = null;

        for (n = 1; n <= nPaneles; n++) {
            var capa = raiz.layers.getByName("Panel " + n), panel = ficha.paneles[n - 1];
            capa.locked = false;
            if (!panel) { capa.visible = false; continue; }
            capa.visible = true;
            var letra_ = "abcdefghij".charAt(n - 1);
            var tTit = buscarTexto(capa, function (t) { return new RegExp("^X\\." + letra_).test(t.contents); });
            if (tTit) {
                if (panel.titulo) {
                    ponerTextoEstilo(doc, tTit, panel.titulo);
                    aplicarEstiloParrafo(doc, tTit.textRange, estiloTituloPanel(textoPlano(panel.titulo)));
                    ponerTextoEstilo(doc, tTit, panel.titulo);   // (el estilo de párrafo quita las cursivas: otra vez)
                    tTit.name = "Título panel " + n;
                    moverArriba(tTit, Yai(panel.titulo_caja_mm ? panel.titulo_caja_mm[1] : panel.caja_mm[1] - 10));
                    // Paneles lado a lado: el título, en su columna (la plantilla los trae todos en la primera)
                    if (panel.titulo_caja_mm && p1.titulo_caja_mm) { tTit.translate(mm(panel.titulo_caja_mm[0] - p1.titulo_caja_mm[0]), 0); }
                } else {
                    tTit.hidden = true;
                }
            }
            // Área del gráfico, como en el Excel
            var tr = panel.trazado_mm, cj = panel.caja_mm;
            var xEje = Xai(cj[0] + tr[0]), yTop = Yai(cj[1] + tr[1]);
            var dib = panel.tarta
                ? dibujarTarta(doc, capa, panel, ficha, {x: Xai(cj[0] + tr[0]), y: Yai(cj[1] + tr[1]), w: mm(tr[2]), h: mm(tr[3]),
                    anchoG: mm(cj[2]), altoG: mm(cj[3]), xUnidades: panel.unidades_caja_mm ? Xai(panel.unidades_caja_mm[0]) + mm(M.unidadesAntesDelEje) : Xai(cj[0])})
                : dibujarPanel(doc, capa, panel, ficha, L, yTop, 0, {xEje: xEje, xFin: xEje + mm(tr[2]),
                    chart: {x: Xai(cj[0]), y: Yai(cj[1]), w: mm(cj[2]), h: mm(cj[3])}});
            avisos = avisos.concat(dib.avisos);
            // Líneas dibujadas dentro del gráfico (una fecha, un umbral): donde estaban en el Excel
            if (panel.lineas_dibujadas) {
                var gLd = capa.groupItems.add();
                gLd.name = "Líneas dibujadas panel " + n;
                for (k = 0; k < panel.lineas_dibujadas.length; k++) {
                    var ld = panel.lineas_dibujadas[k], rl = ld.rel;
                    var pl = linea(gLd, Xai(cj[0] + rl[0] * cj[2]), Yai(cj[1] + rl[1] * cj[3]), Xai(cj[0] + rl[2] * cj[2]), Yai(cj[1] + rl[3] * cj[3]),
                        colorMuestra(doc, "Negro linea", NEGRO_TEXTO), ld.ancho_pt || 1);
                    if (ld.trazo && ld.trazo !== "solid") {
                        // Guiones de Excel en múltiplos del grosor (guion, hueco)
                        var gd = {dash: [4, 3], sysDash: [3, 1], sysDot: [1, 1], dot: [1, 3], lgDash: [8, 3], sysDashDot: [3, 1, 1, 1], dashDot: [4, 3, 1, 3], lgDashDot: [8, 3, 1, 3], lgDashDotDot: [8, 3, 1, 3, 1, 3]}[ld.trazo] || [3, 1];
                        var wd = ld.ancho_pt || 1, dd = [];
                        for (var q = 0; q < gd.length; q++) { dd.push(gd[q] * wd); }
                        pl.strokeDashes = dd;
                    }
                    if (ld.flecha) { avisos.push("Panel " + n + ": línea dibujada con flecha (la punta aún no se dibuja)"); }
                }
            }
            if (panel.unidades) {
                var tU = textoPunto(capa, panel.unidades, 0, 0, "Regular", CUERPO.unidades);
                tU.name = "Unidades panel " + n;
                colocar(tU, dib.xEje - mm(M.unidadesAntesDelEje), yTop + mm(M.trazadoDesdeUnidades), "izquierda");
            }
            // Leyenda: los elementos de la plantilla, desde arriba del área del gráfico, uno debajo de otro
            ponerLeyenda(doc, capa, panel, n, yTop, avisos, {x: Xai(cj[0]), y: Yai(cj[1]), w: mm(cj[2]), h: mm(cj[3])});
            yFinal = dib.yBajo;
        }

        // FUENTE y notas en su marco, donde la puso el motor
        var parrafos = [];
        if (ficha.fuente) { for (i = 0; i < ficha.fuente.length; i++) { parrafos.push(ficha.fuente[i]); } }
        if (ficha.notas && ficha.notas.length) {
            parrafos.push([{t: ""}]);
            for (i = 0; i < ficha.notas.length; i++) { parrafos.push(ficha.notas[i]); }
        }
        ponerTextoEstilo(doc, tfF, parrafos.length ? parrafos : [[{t: ""}]]);
        for (i = 0; i < tfF.paragraphs.length; i++) {
            var pa = tfF.paragraphs[i], t = pa.contents, m;
            if (/^[a-z]\t/.test(t)) {
                aplicarEstiloParrafo(doc, pa, "Notas");
                aplicarEstiloCaracter(doc, pa.characters[0], "Medium");
            } else {
                aplicarEstiloParrafo(doc, pa, "Fuente");
                m = /^((?:FUENTES?|SOURCES?|NOTAS?|NOTES?)\s*:)/.exec(t);
                if (m) { for (k = 0; k < m[1].length; k++) { aplicarEstiloCaracter(doc, pa.characters[k], "Medium"); } }
            }
        }
        tfF.textRange.paragraphAttributes.hyphenation = false;
        var yF = ficha.fuente_caja_mm ? Yai(ficha.fuente_caja_mm[1]) : yFinal - mm(M.fuenteDesdeEtiquetasCat);
        moverArriba(tfF, yF);
        ajustarAlto(tfF);
        // El filete inferior, con su guía «Límite texto» al final de la FUENTE
        try {
            var filete = capaF.groupItems.getByName("Filete Inferior");
            var limite = null;
            for (i = 0; i < filete.pathItems.length; i++) { if (filete.pathItems[i].name === "Límite texto") { limite = filete.pathItems[i]; } }
            filete.translate(0, tfF.geometricBounds[3] - (limite ? limite.geometricBounds[1] : filete.geometricBounds[1]));
        } catch (e) { avisos.push("No he podido mover el filete inferior: " + e.message); }
        return avisos;
    }

    // Banda de título: «Gráfico N» y título en sus cuadros; el fondo de 1, 2 o 3 líneas según las del título, y su
    // marca «Base del título del panel» (su extremo de abajo: la línea base) dice dónde va el título del panel 1.
    // Devuelve cuánto baja esa marca respecto a la del fondo de 1 línea (la plantilla viene así), o null
    function bandaTitulo(doc, raiz, ficha, avisos) {
        var grupo = null, i;
        for (i = 0; i < raiz.groupItems.length; i++) { if (raiz.groupItems[i].name === "Título") { grupo = raiz.groupItems[i]; } }
        if (!grupo) { avisos.push("Sin el grupo «Título» (banda de título) en la plantilla"); return null; }
        var tNum = buscarTexto(grupo, function (t) { return /^(Gráfico|Chart)\s/.test(t.contents); });
        var tTit = buscarTexto(grupo, function (t) { return t.kind === TextType.AREATEXT && /^Título/.test(t.contents); });
        if (tNum) {
            tNum.contents = (ficha.idioma === "en" ? "Chart " : "Gráfico ") + (ficha.numero || "X")
                + (ficha.continuacion ? (ficha.idioma === "en" ? " (cont'd)" : " (cont.)") : "");
        }
        var lineas = 1;
        if (tTit && ficha.titulo) {
            ponerTextoEstilo(doc, tTit, ficha.titulo);
            tTit.textRange.paragraphAttributes.hyphenation = false;
            lineas = ajustarAlto(tTit);
        }
        if (lineas > 3) { avisos.push("El título ocupa " + lineas + " líneas: la plantilla tiene fondo para 3 como mucho"); }
        var nombres = ["Fondo Título 1 Línea", "Fondo Título 2 líneas", "Fondo Titulo 3 líneas"], base = null, base1 = null;
        for (i = 0; i < grupo.groupItems.length; i++) {
            var g = grupo.groupItems[i], k;
            for (k = 0; k < nombres.length; k++) {
                if (g.name !== nombres[k]) { continue; }
                var marca = buscarGrupo(g, "Base del título del panel");
                var yb = marca ? guiaHorizontal(marca) : null;
                if (k === 0) { base1 = yb; }
                g.hidden = (k + 1) !== Math.min(lineas, 3);
                if (!g.hidden) { base = yb; }
            }
        }
        if (base === null || base1 === null) { avisos.push("No encuentro la marca «Base del título del panel» del fondo de " + lineas + " líneas"); return null; }
        return base - base1;
    }

    // La guía de una marca: su trazado horizontal más largo (la marca del fondo de 1 línea trae además un
    // trazado suelto de longitud cero muy abajo, así que sus límites no sirven)
    function guiaHorizontal(marca) {
        var mejor = null, largo = 0, i, b;
        for (i = 0; i < marca.pathItems.length; i++) {
            b = marca.pathItems[i].geometricBounds;
            if (Math.abs(b[1] - b[3]) < 0.5 && (b[2] - b[0]) > largo) { largo = b[2] - b[0]; mejor = b[1]; }
        }
        return mejor;
    }

    function buscarGrupo(contenedor, nombre) {
        var i, g, r;
        for (i = 0; i < contenedor.groupItems.length; i++) {
            g = contenedor.groupItems[i];
            if (g.name === nombre) { return g; }
            r = buscarGrupo(g, nombre);
            if (r) { return r; }
        }
        return null;
    }

    // Orden de la leyenda como Excel: con la leyenda a un lado (vertical), las barras apiladas van al revés (la
    // de arriba primero, como se ven); lo demás, en su orden (G_IA2025_1.20)
    function ordenLeyenda(panel, entradas) {
        var pos = panel.leyenda ? panel.leyenda.posicion : null, k, g;
        if (pos !== "r" && pos !== "l") { return entradas; }
        var apiladas = [], resto = [], primero = -1;
        for (k = 0; k < entradas.length; k++) {
            g = panel.grupos[entradas[k].grupo || 0] || {};
            if (entradas[k].tipo === "barra" && (g.agrupacion === "stacked" || g.agrupacion === "percentStacked")) {
                if (primero < 0) { primero = k; }
                apiladas.push(entradas[k]);
            } else { resto.push(entradas[k]); }
        }
        if (!apiladas.length) { return entradas; }
        apiladas.reverse();
        return resto.slice(0, primero).concat(apiladas, resto.slice(primero));
    }

    // Muestra de leyenda de una barra: la muestra de la plantilla es un trazado abierto; el estilo gráfico
    // «<Estilo> trama» de la plantilla pone la trama en su trazo
    function tramaLeyenda(doc, item, estilo) {
        var nombres = [estilo + " trama", estilo + " trama ", (estilo === "Marrón" ? "Marron trama" : "")], i;
        for (i = 0; i < nombres.length; i++) {
            if (!nombres[i]) { continue; }
            try { doc.graphicStyles.getByName(nombres[i]).applyTo(item); return true; } catch (e) {}
        }
        return aplicarTrama(doc, item, estilo);
    }

    function ponerLeyenda(doc, capa, panel, n, yTop, avisos, chart) {
        var capaL;
        try { capaL = capa.layers.getByName("leyendas panel " + n); } catch (e) { avisos.push("Sin la capa «leyendas panel " + n + "»"); return; }
        capaL.locked = false;
        var entradas = [], k, s;
        var vistos = {}, nombresL = {}, conLista = panel.leyenda && panel.leyenda.entradas;
        if (conLista) { for (k = 0; k < panel.leyenda.entradas.length; k++) { nombresL[panel.leyenda.entradas[k]] = true; } }
        for (k = 0; k < panel.series.length; k++) {
            s = panel.series[k];
            // Las de la leyenda de Excel (sin las borradas), cada nombre una vez (el mismo en los dos ejes: G_IA2025_1.15)
            if (s.clase === "invisible" || vistos[s.nombre]) { continue; }
            if (conLista ? nombresL[s.nombre] : s.en_leyenda) { entradas.push(s); vistos[s.nombre] = true; }
        }
        if (panel.tarta) {
            // Tarta: una entrada por porción (las categorías), con su trama
            entradas = [];
            var st = panel.series[0];
            if (st && st.categorias) {
                for (k = 0; k < st.categorias.length; k++) {
                    if (conLista && !nombresL[st.categorias[k]]) { continue; }
                    entradas.push({nombre: st.categorias[k], tipo: "barra", clase: "trama", estilo: (st.estilos_por_punto && st.estilos_por_punto[String(k)]) || st.estilo});
                }
            }
        }
        if (!panel.leyenda) { entradas = []; }
        entradas = ordenLeyenda(panel, entradas);
        var y = yTop, usados = 0;
        // Leyenda debajo del trazado (paneles lado a lado: G_DO2628_01 1.d): las entradas en fila, de izquierda a
        // derecha y después hacia abajo, desde donde la tiene el Excel
        var rl = panel.leyenda && panel.leyenda.rel, enFila = !!(rl && chart && rl[1] > 0.5);
        var xFila0 = enFila ? chart.x + rl[0] * chart.w : 0, xFilaFin = enFila ? chart.x + (rl[0] + rl[2]) * chart.w : 0, xFila = xFila0, yFilaSig = null;
        if (enFila) { y = chart.y - rl[1] * chart.h; }
        for (k = 1; k <= 20; k++) {
            var muestra = null, texto = null, j;
            for (j = 0; j < capaL.pageItems.length; j++) {
                var it = capaL.pageItems[j];
                if (it.name === "Leyenda " + k && it.typename === "PathItem") { muestra = it; }
                if (it.name === "Texto leyenda " + k && it.typename === "TextFrame") { texto = it; }
            }
            if (!muestra || !texto) { break; }
            if (k > entradas.length) { muestra.hidden = true; texto.hidden = true; continue; }
            s = entradas[k - 1];
            var desfase = muestra.geometricBounds[1] - texto.geometricBounds[1];   // la muestra, en la 1.ª línea
            ponerTextoEstilo(doc, texto, [[{t: s.nombre}]]);
            moverArriba(texto, y);
            ajustarAlto(texto);
            if (s.tipo === "barra") { tramaLeyenda(doc, muestra, s.estilo); } else if (s.clase !== "marcador") { aplicarLinea(doc, muestra, s.estilo); }
            muestra.translate(0, (y + desfase) - muestra.geometricBounds[1]);
            if (enFila) {
                var dxF = xFila - muestra.geometricBounds[0], dTxt = derechaTexto(texto) - texto.geometricBounds[2];
                if (usados > 0 && texto.geometricBounds[2] + dTxt + dxF > xFilaFin + mm(1)) {
                    // No cabe: a la línea siguiente
                    texto.translate(0, yFilaSig - y); muestra.translate(0, yFilaSig - y);
                    y = yFilaSig; xFila = xFila0; dxF = xFila - muestra.geometricBounds[0];
                }
                texto.translate(dxF, 0); muestra.translate(dxF, 0);
            }
            if (s.clase === "marcador") {
                // Solo marcador: el marcador en el centro de la muestra (que se oculta)
                var bm = muestra.geometricBounds;
                marcador(doc, capaL, s.marcador, s.tamano_marcador || 5, (bm[0] + bm[2]) / 2, (bm[1] + bm[3]) / 2, s.estilo).name = "Marcador leyenda " + k;
                muestra.hidden = true;
            }
            if (enFila) {
                xFila = derechaTexto(texto) + mm(M.huecoLeyendaFila);
                var ySig = texto.geometricBounds[3] - mm(M.huecoLeyenda);
                yFilaSig = yFilaSig === null || usados === 0 || ySig < yFilaSig ? ySig : yFilaSig;
            } else { y = texto.geometricBounds[3] - mm(M.huecoLeyenda); }
            usados++;
        }
        if (usados < entradas.length) { avisos.push("Panel " + n + ": la plantilla tiene " + usados + " leyendas y hacen falta " + entradas.length); }
    }

    // ------------------------------------------------------------ principal
    function marcoReticula(doc) {
        // El rectángulo de fondo de la retícula de recuadros (172 mm de ancho)
        var capa = doc.layers.getByName("BdeE Reticula Oficial"), i, it, b;
        for (i = 0; i < capa.pathItems.length; i++) {
            it = capa.pathItems[i];
            b = it.geometricBounds;
            if (it.closed && Math.abs((b[2] - b[0]) - mm(M.anchoReticula)) < 1 && it.filled) { return b; }
        }
        throw new Error("No encuentro el marco de la retícula (172 mm) en la capa «BdeE Reticula Oficial»");
    }

    // Fuera de la mesa de trabajo, nada a la vista (petición del usuario, 2026-12-16): la plantilla trae un gráfico
    // pegado de un PDF a la izquierda y las guías «Texto+flecha Titulo» de los paneles. Se quita todo lo de las capas
    // visibles que quede entero fuera de la mesa, y las subcapas que se queden vacías por eso; las capas ocultas de la
    // plantilla (Colores, Lineas y tramas, RECUADRO) son herramientas y no se ven: se quedan.
    function limpiarFueraDeMesa(doc) {
        var ab = doc.artboards[0].artboardRect, quitados = 0;
        function fuera(b) { return b[2] < ab[0] || b[0] > ab[2] || b[3] > ab[1] || b[1] < ab[3]; }
        function limpiar(capa) {
            if (!capa.visible) { return false; }
            var bloqueada = capa.locked;
            capa.locked = false;
            for (var i = capa.pageItems.length - 1; i >= 0; i--) {
                var it = capa.pageItems[i];
                if (it.parent !== capa) { continue; }
                var b;
                try { b = it.visibleBounds; } catch (e) { continue; }
                if (fuera(b)) {
                    try { it.locked = false; it.hidden = false; it.remove(); quitados++; } catch (e2) {}
                }
            }
            for (var j = capa.layers.length - 1; j >= 0; j--) {
                var sub = capa.layers[j], antes = sub.pageItems.length;
                if (limpiar(sub) && antes > 0 && sub.pageItems.length === 0 && sub.layers.length === 0) { sub.remove(); }
            }
            capa.locked = bloqueada;
            return true;
        }
        for (var k = 0; k < doc.layers.length; k++) { limpiar(doc.layers[k]); }
        if (quitados) { log("Fuera de la mesa de trabajo: quitados " + quitados + " objetos de la plantilla"); }
    }

    function principal() {
        var rutaFicha = $.global.BDE_FICHA, rutaPlantilla = $.global.BDE_PLANTILLA, rutaSalida = $.global.BDE_SALIDA;
        if (!rutaFicha) { var f = File.openDialog("Elige la ficha (.json) del gráfico", "*.json"); if (!f) { return "cancelado"; } rutaFicha = f.fsName; }
        if (!rutaPlantilla) { var p = File.openDialog("Elige la plantilla (.ai o .ait)"); if (!p) { return "cancelado"; } rutaPlantilla = p.fsName; }
        var ficha = leerFicha(rutaFicha);
        if (!rutaSalida) { rutaSalida = rutaFicha.replace(/( ficha)?\.json$/i, ".ai"); }

        var doc = app.open(new File(rutaPlantilla));
        var esGraficos = false;
        try { doc.layers.getByName("GRÁFICOS-CUADROS"); esGraficos = true; } catch (eG) {}
        if (esGraficos) {
            var avisosG = principalGraficos(doc, ficha).concat(ficha.avisos || []);
            limpiarFueraDeMesa(doc);
            var opG = new IllustratorSaveOptions();
            opG.pdfCompatible = true;
            doc.saveAs(new File(rutaSalida), opG);
            for (var iG = 0; iG < avisosG.length; iG++) { log("Aviso: " + avisosG[iG]); }
            log("Guardado: " + rutaSalida);
            return registro.join("\n");
        }
        var capa = doc.layers.getByName("CASTELLANO");
        capa.locked = false;
        capa.visible = true;
        var marco = marcoReticula(doc);
        var L = marco[0], T = marco[1], ancho = mm(M.anchoReticula);

        if (ficha.paneles.length !== 1) { avisar("De momento solo se dibuja el primer panel (la ficha tiene " + ficha.paneles.length + ")"); }
        var panel = ficha.paneles[0];

        // «Gráfico N» y título
        var tNum = textoPunto(capa, (ficha.idioma === "en" ? "Chart " : "Gráfico ") + ficha.numero + (ficha.continuacion ? (ficha.idioma === "en" ? " (cont'd)" : " (cont.)") : ""), 0, 0, "Regular", CUERPO.numero);
        tNum.name = "Gráfico N";
        colocar(tNum, L, T, "izquierda");
        var yTitulo = T - mm(M.tituloDesdeNumero);
        var tTit = cuadroArea(capa, ficha.titulo || [[{t: ""}]], L, yTitulo, ancho, "Regular", CUERPO.titulo, M.interlineaTitulo * PT);
        tTit.name = "Título";
        var lineasTitulo = tTit.lines.length;
        // Título del panel
        var yPanel = yTitulo - mm(M.panelDesdeTitulo) - (lineasTitulo - 1) * mm(M.interlineaTitulo);
        var lineasPanel = 0, tPanel = null;
        if (panel.titulo) {
            tPanel = cuadroArea(capa, panel.titulo, L, yPanel, ancho, "Regular", CUERPO.panel, M.interlineaTitulo * PT);
            tPanel.name = "Título panel " + panel.n;
            lineasPanel = tPanel.lines.length;
        }
        var yUnidades = yPanel - (tPanel ? mm(M.unidadesDesdePanel) + (lineasPanel - 1) * mm(M.interlineaTitulo) : 0);
        var yTrazado = yUnidades - mm(M.trazadoDesdeUnidades);
        if (!panel.unidades || panel.unidades_al_final_del_eje) {
            // Sin unidades encima: el área del gráfico, a su distancia de la última línea del título (o del panel)
            var yUltima = tPanel ? yPanel - (lineasPanel - 1) * mm(M.interlineaTitulo)
                                 : yTitulo - (lineasTitulo - 1) * mm(M.interlineaTitulo);
            yTrazado = yUltima - mm(M.trazadoSinUnidades);
        }

        var dib = dibujarPanel(doc, capa, panel, ficha, L, yTrazado, ancho);
        if (panel.unidades && !dib.unidadesPuestas) {
            var tU = textoPunto(capa, panel.unidades, 0, 0, "Regular", CUERPO.unidades);
            tU.name = "Unidades panel " + panel.n;
            colocar(tU, dib.xEje - mm(M.unidadesAntesDelEje), yUnidades, "izquierda");
        }
        var tF = ponerFuente(capa, ficha, L, dib.yEtiquetas - mm(M.fuenteDesdeEtiquetasCat), ancho);

        var opciones = new IllustratorSaveOptions();
        opciones.pdfCompatible = true;
        doc.saveAs(new File(rutaSalida), opciones);
        var avisos = dib.avisos.concat(ficha.avisos || []);
        for (var i = 0; i < avisos.length; i++) { log("Aviso: " + avisos[i]); }
        log("Guardado: " + rutaSalida);
        return registro.join("\n");
    }

    try {
        var r = principal();
        if (!$.global.BDE_PRUEBA && registro.length) { alert(registro.join("\n")); }
        return r;
    } catch (e) {
        var msg = "No se ha podido dibujar el gráfico: " + e.message + (e.line ? " (línea " + e.line + ")" : "");
        if ($.global.BDE_PRUEBA) { return msg + "\n" + registro.join("\n"); }
        alert(msg);
    }
}());
