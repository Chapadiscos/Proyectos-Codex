#!/usr/bin/env python3
"""Ficha de un gráfico BdE: lo que necesita Illustrator para dibujarlo, sacado del EXCEL terminado.

Uso: python3 ficha.py «G_… EXCEL.xlsx» [salida.json]
Sin salida, escribe la ficha por la salida estándar.

Solo lee el Excel. Usa las funciones del motor de «Graficos Excel BdE» (no lo modifica): la clasificación de los
textos, el orden de las series, la escala que pone Excel y los estilos de la guía. Las medidas no van en la ficha:
las pone la plantilla de Illustrator.
"""
import datetime
import html
import json
import os
import re
import sys
import zipfile
from pathlib import Path

MOTOR = Path(os.environ.get("MOTOR_GRAFICOS", Path(__file__).resolve().parent.parent / "Graficos Excel BdE" / "motor"))
sys.path.insert(0, str(MOTOR))
import maquetar_excel as M  # noqa: E402

VERSION_FICHA = 1
# Los 7 estilos de la guía, en el orden de ESTILOS_SERIES del motor y de LEGEND_FORMATS del script de Illustrator
NOMBRES_ESTILO = ["Negro", "Verde", "Amarillo", "Naranja", "Azul", "Rosa", "Marrón"]
RE_NUMERO = re.compile(r'\s*(?:Gr[áa]fico|Chart|Figure)\s+(\S+?)(\s*\((?:cont\.?|cont[\'’]d)\))?\s*$', re.I)


# ---------------------------------------------------------------- textos con su formato

def trozos(ancla):
    """Párrafos del cuadro de texto: [[{t, b, i, u, sup, sub}]] (solo las marcas que van puestas)."""
    cuerpo = re.search(r'<xdr:txBody>.*?</xdr:txBody>', ancla, re.S)
    out = []
    for linea in M.lineas_de(cuerpo.group(0) if cuerpo else ""):
        parrafo = []
        for rpr, t in linea:
            r = {"t": t}
            if re.search(r'\bb="1"', rpr):
                r["b"] = True
            if re.search(r'\bi="1"', rpr):
                r["i"] = True
            if re.search(r'\bu="(?!none)\w+"', rpr):
                r["u"] = True
            base = re.search(r'\bbaseline="(-?\d+)"', rpr)
            if base and int(base.group(1)) > 0:
                r["sup"] = True
            elif base and int(base.group(1)) < 0:
                r["sub"] = True
            # Trozos seguidos con el mismo formato, juntos
            if parrafo and {k: v for k, v in parrafo[-1].items() if k != "t"} == {k: v for k, v in r.items() if k != "t"}:
                parrafo[-1]["t"] += t
            else:
                parrafo.append(r)
        out.append(parrafo)
    # Sin párrafos vacíos al final
    while out and not out[-1]:
        out.pop()
    return out


def plano(parrafos):
    return "\n".join("".join(r["t"] for r in p) for p in parrafos)


# ---------------------------------------------------------------- series

def estilo_por_colores(relleno_xml, linea_xml, clase):
    """El estilo de la guía (nombre) que corresponde a la trama o línea de la serie (o de un punto), o None."""
    estilos = M.ESTILOS_SERIES.get("BdE_2026", [])
    if clase == "trama":
        patt = re.search(r'<a:pattFill prst="(\w+)">.*?<a:fgClr>\s*<a:srgbClr val="([0-9A-Fa-f]{6})"', relleno_xml, re.S)
        lleno = re.search(r'<a:solidFill>\s*<a:srgbClr val="([0-9A-Fa-f]{6})"', relleno_xml)
        for k, e in enumerate(estilos):
            if patt and e.get("trama") and (patt.group(1), patt.group(2).upper()) == (e["trama"][0], e["trama"][1].upper()):
                return NOMBRES_ESTILO[k]
        for k, e in enumerate(estilos):   # mismo color de primer plano, otra trama
            if patt and e.get("trama") and patt.group(2).upper() == e["trama"][1].upper():
                return NOMBRES_ESTILO[k]
            if lleno and e.get("trama") and lleno.group(1).upper() == e["trama"][1].upper():
                return NOMBRES_ESTILO[k]
        return None
    color = re.search(r'<a:srgbClr val="([0-9A-Fa-f]{6})"', linea_xml)
    guion = re.search(r'<a:prstDash val="(\w+)"', linea_xml)
    guion = guion.group(1) if guion else "solid"
    if not color:
        return None
    for k, e in enumerate(estilos):
        if (color.group(1).upper(), guion) == (e["linea"][0].upper(), e["linea"][1]):
            return NOMBRES_ESTILO[k]
    for k, e in enumerate(estilos):
        if color.group(1).upper() == e["linea"][0].upper():
            return NOMBRES_ESTILO[k]
    return None


def partes_sppr(sppr):
    ln = re.search(r'<a:ln\b[^>]*>.*?</a:ln>|<a:ln\b[^>]*/>', sppr, re.S)
    ln = ln.group(0) if ln else ""
    return sppr.replace(ln, ""), ln


def valores_de(ser, etiqueta):
    m = re.search(rf'<c:{etiqueta}>.*?</c:{etiqueta}>', ser, re.S)
    if not m:
        return []
    cuenta = re.search(r'<c:ptCount val="(\d+)"', m.group(0))
    n = int(cuenta.group(1)) if cuenta else 0
    vals = [None] * n
    for i, v in re.findall(r'<c:pt idx="(\d+)"[^>]*>\s*<c:v>([^<]*)</c:v>', m.group(0)):
        i = int(i)
        if i >= len(vals):
            vals += [None] * (i + 1 - len(vals))
        try:
            vals[i] = float(v)
        except ValueError:
            pass
    return vals


def barras_error(ser):
    e = re.search(r'<c:errBars>.*?</c:errBars>', ser, re.S)
    if not e:
        return None
    x = e.group(0)
    tipo = re.search(r'<c:errValType val="(\w+)"', x)
    out = {"tipo": tipo.group(1) if tipo else None,
           "direccion": (re.search(r'<c:errBarType val="(\w+)"', x) or [None, "both"])[1]}
    if out["tipo"] == "cust":
        out["mas"], out["menos"] = valores_de(x, "plus"), valores_de(x, "minus")
    else:
        v = re.search(r'<c:val val="([^"]+)"', x)
        out["valor"] = float(v.group(1)) if v else None
    out["sin_remate"] = '<c:noEndCap val="1"/>' in x
    return out


TARTAS = ("pieChart", "pie3DChart", "doughnutChart", "ofPieChart")


def serie(tipo, grupo, ser, oculta):
    base = M.ficha_serie(tipo, ser, oculta)
    clase = M.clase_serie(tipo, ser, '<c:scatterStyle val="marker"/>' in grupo)
    h = M.hijos(ser)
    relleno, ln = partes_sppr(M.hijo(h, "spPr") or "")
    s = {
        "nombre": base["nombre"],
        "tipo": {"barChart": "barra", "bar3DChart": "barra", "lineChart": "linea", "areaChart": "area",
                 "scatterChart": "dispersion", "pieChart": "tarta", "doughnutChart": "anillo"}.get(tipo, tipo),
        "clase": clase or "invisible",
        "en_leyenda": not oculta,
        "estilo": estilo_por_colores(relleno, ln, "trama" if clase == "trama" else "linea") if clase in ("trama", "linea") else None,
        "color": base["color"], "trazo": base["trazo"], "ancho_pt": base["ancho"],
        "marcador": base["marcador"], "tamano_marcador": base["tamano"],
        "valores": valores_de(ser, "val") or valores_de(ser, "yVal"),
    }
    if tipo == "scatterChart":
        s["valores_x"] = valores_de(ser, "xVal")
    if clase == "marcador" and not s["marcador"]:
        s["marcador"] = M.forma_marcador(ser)[0]
    if clase == "marcador" and s["color"]:
        # Solo marcadores: el estilo de la guía por el color (el de su línea en la guía)
        s["estilo"] = estilo_por_colores("", f'<a:srgbClr val="{s["color"]}"/>', "linea")
    # Estilos punto a punto (barras con otra trama en algunos puntos: Rec_MemoriaSupervision_3.2_G2)
    puntos = {}
    for dpt in re.findall(r'<c:dPt>.*?</c:dPt>', ser, re.S):
        idx = int(re.search(r'<c:idx val="(\d+)"', dpt).group(1))
        sppr = re.search(r'<c:spPr>.*?</c:spPr>', dpt, re.S)
        if sppr:
            r, l = partes_sppr(sppr.group(0))
            e = estilo_por_colores(r, l, "trama" if clase == "trama" or tipo in TARTAS else "linea")
            if e and e != s["estilo"]:
                puntos[str(idx)] = e
    if puntos:
        s["estilos_por_punto"] = puntos
    if tipo in TARTAS:
        # Tartas y anillos (G_IA2025_1.10): cada porción con su trama (dPt), sus categorías, agujero y ángulo
        if puntos and s["clase"] == "invisible":
            s["clase"] = "trama"
        cat = re.search(r'<c:cat>.*?</c:cat>', ser, re.S)
        if cat:
            n = int((re.search(r'<c:ptCount val="(\d+)"', cat.group(0)) or [None, "0"])[1])
            cats = [""] * n
            for i, v in re.findall(r'<c:pt idx="(\d+)"[^>]*>\s*<c:v>([^<]*)</c:v>', cat.group(0)):
                if int(i) < n:
                    cats[int(i)] = html.unescape(v)
            s["categorias"] = cats
        hole = re.search(r'<c:holeSize val="(\d+)"', grupo)
        ang = re.search(r'<c:firstSliceAng val="(\d+)"', grupo)
        s["agujero"] = int(hole.group(1)) if hole else (50 if tipo == "doughnutChart" else 0)
        s["angulo"] = int(ang.group(1)) if ang else 0
    # Etiquetas tomadas de un rango de celdas (anotaciones: «Eventos» del G_IA2025_1.1 b)
    rango = re.search(r'<c15:dlblRangeCache>.*?</c15:dlblRangeCache>', ser, re.S)
    if rango and "showDataLabelsRange" in ser:
        textos_r = {i: html.unescape(t) for i, t in re.findall(r'<c:pt idx="(\d+)"[^>]*>\s*<c:v>([^<]*)</c:v>', rango.group(0)) if t.strip()}
        if textos_r:
            s["etiquetas_rango"] = textos_r
            s["anotaciones"] = anotaciones(ser, textos_r)
    eb = barras_error(ser)
    if eb:
        s["barras_error"] = eb
    dl = re.search(r'<c:dLbls>.*?</c:dLbls>', ser, re.S)
    if dl and '<c:showVal val="1"/>' in dl.group(0):
        pos = re.search(r'<c:dLblPos val="(\w+)"', dl.group(0))
        # (lo de cada etiqueta suelta, <c:dLbl>, no cuenta: el formato y el cuerpo de todas)
        todas = re.sub(r'<c:dLbl>.*?</c:dLbl>', "", dl.group(0), flags=re.S)
        fmt = re.search(r'<c:numFmt formatCode="([^"]*)"', todas)
        sz = re.search(r'<a:defRPr\b[^>]*\bsz="(\d+)"', todas)
        s["etiquetas_datos"] = {"posicion": pos.group(1) if pos else None, "decimales": base["decimales"],
                                "formato": html.unescape(fmt.group(1)) if fmt else None,
                                "cuerpo": int(sz.group(1)) / 100 if sz else None}
        # Cada etiqueta movida a mano (x, y en fracciones del gráfico) o borrada (None)
        sueltas = {}
        for d in re.findall(r'<c:dLbl>.*?</c:dLbl>', dl.group(0), re.S):
            i = re.search(r'<c:idx val="(\d+)"', d).group(1)
            if '<c:delete val="1"/>' in d:
                sueltas[i] = None
                continue
            lay = re.search(r'<c:manualLayout>(.*?)</c:manualLayout>', d, re.S)
            if lay:
                v = dict(re.findall(r'<c:(x|y) val="([^"]+)"', lay.group(1)))
                sueltas[i] = [round(float(v.get("x", 0)), 5), round(float(v.get("y", 0)), 5)]
        if sueltas:
            s["etiquetas_datos"]["sueltas"] = sueltas
    return s


def anotaciones(ser, textos_r):
    """Las etiquetas de un rango de celdas que se ven: [{i, texto, dx, dy}]. dx, dy: el desplazamiento manual de la
    etiqueta desde su sitio por defecto (a la derecha del punto), en fracciones del gráfico; las borradas no van y un
    texto escrito en la etiqueta manda sobre el de la celda (G_IA2025_1.1 b: «Aranceles a China, Canadá y Mexico»)."""
    dl = re.search(r'<c:dLbls>.*?</c:dLbls>', ser, re.S)
    sueltas = {}
    for d in re.findall(r'<c:dLbl>.*?</c:dLbl>', dl.group(0) if dl else "", re.S):
        i = re.search(r'<c:idx val="(\d+)"', d).group(1)
        sueltas[i] = d
    out = []
    for i, texto in sorted(textos_r.items(), key=lambda t: int(t[0])):
        d = sueltas.get(i, "")
        if '<c:delete val="1"/>' in d:
            continue
        lay = re.search(r'<c:layout>\s*<c:manualLayout>(.*?)</c:manualLayout>', d, re.S)
        v = dict(re.findall(r'<c:(x|y) val="([^"]+)"', lay.group(1))) if lay else {}
        rico = re.search(r'<c:tx>\s*<c:rich>.*?</c:rich>', d, re.S)
        if rico and 'type="CELLRANGE"' not in rico.group(0):
            escrito = "".join(html.unescape(t) for t in re.findall(r'<a:t>([^<]*)</a:t>', rico.group(0)))
            texto = escrito or texto
        out.append({"i": int(i), "texto": texto, "dx": float(v.get("x", 0)), "dy": float(v.get("y", 0))})
    return out


def extras_eje(e, vertical):
    """Título del eje (texto, posición x, y en fracciones del gráfico si la tiene, giro en grados) y giro de sus
    etiquetas (G_IA2025_1.31: «Promedio 2002-2007» en vertical; fechas a −90°)."""
    out = {}
    t = re.search(r'<c:title>.*?</c:title>', e, re.S)
    if t:
        texto = "".join(html.unescape(x) for x in re.findall(r'<a:t>([^<]*)</a:t>', t.group(0)))
        if texto.strip():
            lay = dict(re.findall(r'<c:(x|y) val="([^"]+)"', t.group(0)))
            rot = re.search(r'<a:bodyPr\b[^>]*\brot="(-?\d+)"', t.group(0))
            out["titulo"] = texto
            out["titulo_rel"] = [round(float(lay["x"]), 4), round(float(lay["y"]), 4)] if "x" in lay and "y" in lay else None
            out["titulo_giro"] = int(rot.group(1)) / 60000 if rot else (-90 if vertical else 0)
    txpr = re.search(r'<c:txPr>.*?</c:txPr>', re.sub(r'<c:title>.*?</c:title>', "", e, flags=re.S), re.S)
    rot = txpr and re.search(r'<a:bodyPr\b[^>]*\brot="(-?\d+)"', txpr.group(0))
    if rot and int(rot.group(1)) not in (0, -60000000):
        out["giro_etiquetas"] = int(rot.group(1)) / 60000
    return out


def eje_valores(xml):
    out = []
    for e, info in zip(re.findall(r'<c:valAx>.*?</c:valAx>', xml, re.S), M.ejes_de_valores(xml)):
        fmt = re.search(r'<c:numFmt formatCode="([^"]*)"', e)
        auto = info.get("auto")
        axid = (re.search(r'<c:axId val="(\d+)"', e) or [None, ""])[1]
        otro = next((x.group(0) for x in re.finditer(r'<c:(catAx|dateAx|valAx|serAx)>.*?</c:\1>', xml, re.S)
                     if re.search(rf'<c:crossAx val="{axid}"/>', x.group(0))), "")
        num = lambda v: float(v) if v not in (None, "") else None
        out.append({
            "lado": info["lado"], "visible": info["visible"],
            "min": num(info["min"]) if info["min"] is not None else (num(auto[0]) if auto else None),
            "max": num(info["max"]) if info["max"] is not None else (num(auto[1]) if auto else None),
            "paso": num(info["salto"]) if info["salto"] is not None else (num(auto[2]) if auto and len(auto) > 2 else None),
            "formato": html.unescape(fmt.group(1)) if fmt else None,
            "rejilla": "<c:majorGridlines" in e,
            "al_reves": '<c:orientation val="maxMin"/>' in e,
            # Dónde lo cruza el eje perpendicular: lo dice ese otro eje («crosses/crossesAt» van en las unidades
            # del eje que se cruza; el «crossesAt» de este eje es una categoría, no un valor: G_IA2025_1.20)
            "cruce": (re.search(r'<c:crosses val="(\w+)"', otro) or [None, None])[1],
            "cruce_en": float(re.search(r'<c:crossesAt val="([^"]+)"', otro).group(1)) if "<c:crossesAt " in otro else None,
            "etiquetas": (re.search(r'<c:tickLblPos val="(\w+)"', e) or [None, "nextTo"])[1],
            "marcas": (re.search(r'<c:majorTickMark val="(\w+)"', e) or [None, "out"])[1],
        })
        out[-1].update(extras_eje(e, info["lado"] in ("izquierdo", "derecho")))
    return out


MESES = {"es": ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"],
         "en": ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]}
ORIGEN_EXCEL = datetime.date(1899, 12, 30)


def fecha_de(serial):
    return ORIGEN_EXCEL + datetime.timedelta(days=int(serial))


def serial_de(f):
    return (f - ORIGEN_EXCEL).days


def con_formato(v, codigo, lengua):
    """El texto de una categoría numérica o de fecha según su formato (lo que se usa en los ejes BdE)."""
    limpio = re.sub(r'\[[^\]]*\]|"[^"]*"|\\', "", (codigo or "").split(";")[0]).lower()
    if v is None:
        return ""
    if re.search(r'[ymd]', limpio) and "general" not in limpio:
        f = fecha_de(v)
        out = limpio
        out = re.sub(r'mmmm', "\x01", out)
        out = re.sub(r'mmm', "\x02", out)
        out = re.sub(r'yyyy', str(f.year), out)
        out = re.sub(r'yy', f"{f.year % 100:02d}", out)
        out = re.sub(r'dd', f"{f.day:02d}", out)
        out = re.sub(r'(?<![a-z])d(?![a-z])', str(f.day), out)
        out = re.sub(r'mm', f"{f.month:02d}", out)
        out = re.sub(r'(?<![a-z])m(?![a-z])', str(f.month), out)
        return out.replace("\x02", MESES[lengua][f.month - 1]).replace("\x01", MESES[lengua][f.month - 1])
    dec = re.search(r'\.(0+)', limpio)
    if "general" in limpio or not limpio:
        return str(int(v)) if float(v).is_integer() else str(v).replace(".", "," if lengua == "es" else ".")
    n = len(dec.group(1)) if dec else 0
    t = f"{v:,.{n}f}" if "," in limpio else f"{v:.{n}f}"
    if lengua == "es":
        t = t.replace(",", " ").replace(".", ",").replace(" ", ".")
    return t


def sumar_meses(f, n):
    """La misma fecha n meses después (el día, recortado al final del mes: 31-ene + 3 → 30-abr)."""
    m = f.month - 1 + n
    a, mes = f.year + m // 12, m % 12 + 1
    ultimo = (datetime.date(a + mes // 12, mes % 12 + 1, 1) - datetime.timedelta(days=1)).day
    return datetime.date(a, mes, min(f.day, ultimo))


def niveles_categorias(cat, eje):
    """Categorías de varios niveles (multiLvlStrRef: «UEM, ESP…» debajo «Zona del euro», «Resto»): los niveles de
    fuera, del más cercano al eje al más lejano; cada grupo con la primera y la última categoría que abarca."""
    if "<c:multiLvlStrCache>" not in cat or '<c:noMultiLvlLbl val="1"/>' in eje:
        return []
    n = int((re.search(r'<c:ptCount val="(\d+)"', cat) or [None, "0"])[1])
    niveles = []
    for lvl in re.findall(r'<c:lvl>(.*?)</c:lvl>', cat, re.S)[1:]:
        pts = [(int(i), html.unescape(v)) for i, v in re.findall(r'<c:pt idx="(\d+)"[^>]*><c:v>([^<]*)</c:v></c:pt>', lvl)]
        grupos = []
        for k, (i, v) in enumerate(pts):
            fin = (pts[k + 1][0] if k + 1 < len(pts) else n) - 1
            grupos.append({"texto": v, "desde": i, "hasta": fin})
        niveles.append(grupos)
    # Con filas quitadas por el filtro del gráfico, Excel no guarda los niveles de fuera (la caché va vacía) pero
    # los enseña: los toma del rango completo (c15:fullRef), la celda con texto más cercana por encima de cada
    # categoría (G_DO2624_01 panel b: «PYMEs» en J5, «Grandes empresas» en J10)
    if not any(niveles) and LEER_CELDA and "c15:fullRef" in cat:
        de_celdas = niveles_del_rango_completo(cat, n)
        if de_celdas:
            return de_celdas
    return niveles


LEER_CELDA = None   # (hoja, «J5») → texto de la celda; lo pone ficha() con el libro abierto


def niveles_del_rango_completo(cat, n):
    completo = re.search(r'<c15:sqref>([^<]*)</c15:sqref>', cat)
    f = re.search(r'<c:f>([^<]*)</c:f>', cat)
    if not completo or not f:
        return []
    m = re.fullmatch(r"(?:'([^']+)'|([^!]+))!\$?([A-Z]+)\$?(\d+):\$?([A-Z]+)\$?(\d+)", html.unescape(completo.group(1)))
    if not m:
        return []
    hoja = m.group(1) or m.group(2)
    c1, r1, c2 = M.columna_num(m.group(3)), int(m.group(4)), M.columna_num(m.group(5))
    # Las filas de las categorías que se ven, en orden (las categorías van en filas: un nivel por columna)
    filas = []
    for a, b in re.findall(r"!\$?[A-Z]+\$?(\d+)(?::\$?[A-Z]+\$?(\d+))?", html.unescape(f.group(1))):
        filas += list(range(int(a), int(b or a) + 1))
    if len(filas) != n or c2 <= c1:
        return []
    niveles = []
    for col in range(c2 - 1, c1 - 1, -1):          # del más cercano al eje al más lejano
        letra = M.columna_letras(col)
        grupos, origen = [], None
        for i, r in enumerate(filas):
            arriba = next((k for k in range(r, r1 - 1, -1) if (LEER_CELDA(hoja, f"{letra}{k}") or "").strip()), None)
            if arriba is None:
                continue
            if arriba != origen:
                grupos.append({"texto": LEER_CELDA(hoja, f"{letra}{arriba}").strip(), "desde": i, "hasta": i})
                origen = arriba
            else:
                grupos[-1]["hasta"] = i
        if grupos:
            niveles.append(grupos)
    return niveles


def eje_categorias(xml, lengua):
    m = next(re.finditer(r'<c:(catAx|dateAx)>.*?</c:\1>', xml, re.S), None)
    if not m:
        return None
    e, clase = m.group(0), m.group(1)
    salto = re.search(r'<c:tickLblSkip val="(\d+)"', e)
    marcas = re.search(r'<c:tickMarkSkip val="(\d+)"', e)
    out = {
        "tipo": "texto",
        "visible": '<c:delete val="1"/>' not in e,
        "salto_etiquetas": int(salto.group(1)) if salto else 1,
        "salto_marcas": int(marcas.group(1)) if marcas else 1,
        "al_reves": '<c:orientation val="maxMin"/>' in e,
        "posicion_etiquetas": (re.search(r'<c:tickLblPos val="(\w+)"', e) or [None, "nextTo"])[1],
        "marcas": (re.search(r'<c:majorTickMark val="(\w+)"', e) or [None, None])[1],
        "lado": (re.search(r'<c:axPos val="(\w)"', e) or [None, None])[1],
        "entre_marcas": '<c:crossBetween val="midCat"/>' not in xml,
    }
    out.update(extras_eje(e, False))
    textos = M.etiquetas_categorias(xml)
    cat = re.search(r'<c:cat>.*?</c:cat>', xml, re.S)
    if textos or not cat:
        out["etiquetas"] = textos
        niveles = niveles_categorias(cat.group(0) if cat else "", e)
        if niveles:
            out["niveles"] = niveles
        return out
    # Categorías numéricas (años) o fechas: con el formato del eje (o el de los datos si va vinculado)
    nf = re.search(r'<c:numFmt formatCode="([^"]*)"[^>]*sourceLinked="(\d)"', e)
    cache = re.search(r'<c:formatCode>([^<]*)</c:formatCode>', cat.group(0))
    codigo = html.unescape(nf.group(1)) if nf and nf.group(2) == "0" else (html.unescape(cache.group(1)) if cache else "General")
    valores = valores_de(xml[xml.index(cat.group(0)):], "cat")
    out["formato"] = codigo
    if clase == "dateAx" and valores:
        # Eje de fechas: cada punto en su fecha (escala de tiempo), las etiquetas cada «majorUnit» «majorTimeUnit»
        base = (re.search(r'<c:baseTimeUnit val="(\w+)"', e) or [None, "days"])[1]
        paso = re.search(r'<c:majorUnit val="([^"]+)"', e)
        unidad = (re.search(r'<c:majorTimeUnit val="(\w+)"', e) or [None, None])[1]
        sc_min = re.search(r'<c:min val="([^"]+)"', e)
        sc_max = re.search(r'<c:max val="([^"]+)"', e)
        vals = [v for v in valores if v is not None]
        amin = float(sc_min.group(1)) if sc_min else min(vals)
        amax = float(sc_max.group(1)) if sc_max else max(vals)
        supuesto = False
        if not unidad:
            # Sin unidad: Excel la elige; con base en días y más de un año de datos, meses (comprobado con el
            # G_IA2025_1.1 b publicado: «majorUnit 2» sin unidad → cada dos meses)
            unidad, supuesto = ("months" if base == "days" and amax - amin > 366 else base), True
        n = float(paso.group(1)) if paso else 1
        etiquetas, f = [], fecha_de(amin)
        if unidad in ("months", "years"):
            # Desde la fecha mínima del eje, sumando meses (G_IA2025_1.1 a: mínimo 31-ene-24 → ene-24, abr-24…)
            k, g = 0, f
            while serial_de(g) <= amax:
                etiquetas.append({"valor": serial_de(g), "texto": con_formato(serial_de(g), codigo, lengua)})
                k += 1
                g = sumar_meses(f, k * int(n) * (12 if unidad == "years" else 1))
        else:
            v = amin
            while v <= amax:
                etiquetas.append({"valor": v, "texto": con_formato(v, codigo, lengua)})
                v += n
        out.update({"tipo": "fecha", "base": base, "paso": n, "unidad_paso": unidad, "unidad_supuesta": supuesto,
                    "min": amin, "max": amax, "valores": valores, "etiquetas": etiquetas})
        return out
    out["tipo"] = "numero"
    out["etiquetas"] = [con_formato(v, codigo, lengua) for v in valores]
    return out


def grupos(xml):
    out = []
    for g in M.GRUPOS.finditer(xml):
        t = g.group(0)
        d = {"tipo": g.group(1)}
        for clave, etiqueta in (("direccion", "barDir"), ("agrupacion", "grouping"), ("hueco", "gapWidth"),
                                ("solape", "overlap")):
            m = re.search(rf'<c:{etiqueta} val="([^"]+)"', t)
            if m:
                d[clave] = int(m.group(1)) if clave in ("hueco", "solape") else m.group(1)
        d["eje_secundario"] = False
        out.append(d)
    # Grupos en el eje secundario: los que no comparten los axId del primero
    if out:
        ids = [sorted(re.findall(r'<c:axId val="(\d+)"/>', g.group(0))) for g in M.GRUPOS.finditer(xml)]
        for d, i in zip(out, ids):
            d["eje_secundario"] = i != ids[0]
    return out


def panel(xml, lengua):
    borradas = {int(i) for i in re.findall(r'<c:legendEntry><c:idx val="(\d+)"/><c:delete val="1"/>', xml)}
    lista = []
    for k, g in enumerate(M.GRUPOS.finditer(xml)):
        for s in re.findall(r'<c:ser>.*?</c:ser>', g.group(0), re.S):
            lista.append(serie(g.group(1), g.group(0), s, len(lista) in borradas))
            lista[-1]["grupo"] = k
    leyenda = None
    if "<c:legend>" in xml:
        pos = re.search(r'<c:legend>.*?<c:legendPos val="(\w+)"', xml, re.S)
        leyenda = {"posicion": pos.group(1) if pos else None,
                   "entradas": [t for t, _ in M.entradas_leyenda(xml) if t.strip()]}
        ley = re.search(r'<c:legend>.*?</c:legend>', xml, re.S)
        lay = ley and re.search(r'<c:manualLayout>(.*?)</c:manualLayout>', ley.group(0), re.S)
        if lay:
            v = dict(re.findall(r'<c:(x|y|w|h) val="([^"]+)"', lay.group(1)))
            if all(k in v for k in "xywh"):
                leyenda["rel"] = [round(float(v[k]), 4) for k in "xywh"]
    return {"grupos": grupos(xml), "series": lista, "ejes_valores": eje_valores(xml),
            "eje_categorias": eje_categorias(xml, lengua), "leyenda": leyenda, "tarta": M.es_tarta(xml)}


def formas_del_grafico(z, ruta_graf):
    """Los cuadros de texto dibujados dentro del gráfico (userShapes): [{texto, rel: [x, y, w, h]}] en fracciones del
    gráfico. Las unidades suelen ir aquí («Tasa de variación, en %»)."""
    destino = next((d for t, d in M.rels(z, ruta_graf).values() if t.endswith("/chartUserShapes")), None)
    if not destino:
        return []
    x = z.read(destino).decode("utf-8")
    out = []
    for a in re.findall(r'<cdr:relSizeAnchor\b.*?</cdr:relSizeAnchor>', x, re.S):
        if "<cdr:txBody>" not in a:
            continue
        de = [float(v) for v in re.findall(r'<cdr:(?:x|y)>([^<]+)</cdr:(?:x|y)>', a)]
        cuerpo = a.replace("cdr:txBody", "xdr:txBody")
        par = trozos(cuerpo)
        if not plano(par).strip() or len(de) < 4:
            continue
        out.append({"texto": par, "rel": [round(de[0], 4), round(de[1], 4), round(de[2] - de[0], 4), round(de[3] - de[1], 4)]})
    return out


def lineas_del_grafico(z, ruta_graf):
    """Las líneas dibujadas dentro del gráfico (userShapes: conectores y formas de línea; la línea vertical de una
    fecha en el G_IA2025_1.7): [{rel: [x1, y1, x2, y2], ancho_pt, color, trazo, flecha}] en fracciones del gráfico."""
    destino = next((d for t, d in M.rels(z, ruta_graf).values() if t.endswith("/chartUserShapes")), None)
    if not destino:
        return []
    x = z.read(destino).decode("utf-8")
    out = []
    for a in re.findall(r'<cdr:relSizeAnchor\b.*?</cdr:relSizeAnchor>', x, re.S):
        if not re.search(r'prst="(line|straightConnector1)"', a):
            continue
        ln = re.search(r'<a:ln\b[^>]*/>|<a:ln\b.*?</a:ln>', a, re.S)
        ln = ln.group(0) if ln else ""
        if re.search(r'<a:ln\b[^>]*>\s*<a:noFill/>', ln):
            continue
        de = [float(v) for v in re.findall(r'<cdr:(?:x|y)>([^<]+)</cdr:(?:x|y)>', a)]
        if len(de) < 4:
            continue
        x1, y1, x2, y2 = de
        if 'flipH="1"' in a:
            x1, x2 = x2, x1
        if 'flipV="1"' in a:
            y1, y2 = y2, y1
        w = re.search(r'<a:ln\b[^>]*\bw="(\d+)"', ln)
        color = re.search(r'<a:srgbClr val="([0-9A-Fa-f]{6})"', ln)
        trazo = re.search(r'<a:prstDash val="(\w+)"', ln)
        out.append({"rel": [round(v, 4) for v in (x1, y1, x2, y2)], "ancho_pt": round(int(w.group(1)) / 12700, 2) if w else 0.75,
                    "color": color.group(1).upper() if color else "000000", "trazo": trazo.group(1) if trazo else "solid",
                    "flecha": M.es_flecha(ln)})
    return out


# ---------------------------------------------------------------- la ficha

def ficha(archivo):
    archivo = Path(archivo)
    M.NUMERO_HOJA = M.numero_hoja_de(["ficha", str(archivo)]) if hasattr(M, "numero_hoja_de") else None
    ret = M.CONFIG["reticula"]
    with zipfile.ZipFile(M.PROYECTO / ret["archivo"]) as zr:
        dibujo_ret = zr.read(M.dibujo_de_hoja(zr, ret["hoja"])).decode("utf-8")
    anclas_ret = {M.nombre_forma(a.group(0)): a.group(0) for a in M.ANCLA.finditer(dibujo_ret)}
    ancho_ret = M.tamano(anclas_ret[ret["grupo"]], escala_grupo=True)[0]
    alto_pastilla = M.tamano(anclas_ret[ret["pastilla_modelo"]])[1]

    avisos = []
    global LEER_CELDA
    with zipfile.ZipFile(archivo) as z:
        compartidos = M.textos_compartidos(z)
        hojas_xml = {}

        def leer_celda(hoja, ref):
            try:
                ruta_h = M.hoja_de(z, hoja)
            except Exception:
                return None
            if ruta_h not in hojas_xml:
                hojas_xml[ruta_h] = z.read(ruta_h).decode("utf-8")
            c = M.celda(hojas_xml[ruta_h], ref)
            return M.texto_de_celda(c, compartidos) if c else None
        LEER_CELDA = leer_celda
        ruta = M.dibujo_de_hoja(z, M.HOJA_GRAFICO)
        dibujo = z.read(ruta).decode("utf-8")
        partes = list(M.partes_dibujo(dibujo))
        caja = M.medidas_hoja(z, dibujo)
        relaciones = M.rels(z, ruta)
        textos_hoja = [a for a in partes if M.ANCLA.fullmatch(a) and "<xdr:txBody>" in a]
        recuadro = (bool(re.match(r'(?i)Rec', archivo.name))
                    or any(M.RE_CABECERA_RECUADRO.match(html.unescape(M.texto_forma(a))) for a in textos_hoja))
        tipos = M.clasificar_textos(partes, caja, alto_pastilla, ancho_ret, recuadro)
        fuera = M.fuera_de_reticula(partes, caja)
        # Paneles: los gráficos de la retícula, de arriba abajo y de izquierda a derecha (como el motor)
        graficos = sorted((caja(a)[1], caja(a)[0], i) for i, a in enumerate(partes)
                          if M.ANCLA.fullmatch(a) and "<c:chart " in a and not fuera(a))
        n_panel = {i: n for n, (_, _, i) in enumerate(graficos, 1)}
        paneles = []
        for n, (_, _, i) in enumerate(graficos, 1):
            rid = re.search(r'<c:chart\b[^>]*\br:id="([^"]+)"', partes[i]).group(1)
            xml = z.read(relaciones[rid][1]).decode("utf-8")
            p = {"n": n, **panel(xml, M.idioma(archivo.name))}
            # Medidas de Excel solo como referencia (el ancho lo pone la plantilla; el alto del trazado sale de aquí)
            _, _, gw, gh = caja(partes[i])
            p["marco_mm"] = [round(gw / 36000, 2), round(gh / 36000, 2)]
            # Dónde lo colocó el motor en la hoja (mm): las posiciones verticales del .ai salen de aquí
            p["caja_mm"] = [round(v / 36000, 2) for v in caja(partes[i])]
            lay = re.search(r'<c:plotArea>\s*<c:layout>\s*<c:manualLayout>(.*?)</c:manualLayout>', xml, re.S)
            if lay:
                d = dict(re.findall(r'<c:(x|y|w|h) val="([^"]+)"', lay.group(1)))
                if all(k in d for k in "xywh"):
                    p["trazado_mm"] = [round(float(d["x"]) * gw / 36000, 2), round(float(d["y"]) * gh / 36000, 2),
                                       round(float(d["w"]) * gw / 36000, 2), round(float(d["h"]) * gh / 36000, 2)]
                    p["trazado_interior"] = "<c:layoutTarget val=\"inner\"/>" in lay.group(1)
            if M.es_solo_leyenda(xml, caja(partes[i])[3]):
                p["solo_leyenda"] = True
            lineas = lineas_del_grafico(z, relaciones[rid][1])
            if lineas:
                p["lineas_dibujadas"] = lineas
            for f in formas_del_grafico(z, relaciones[rid][1]):
                x0, y0, w0, _ = f["rel"]
                if y0 < 0.2 and x0 < 0.3 and "unidades" not in p:
                    p["unidades"] = f["texto"]
                    p["unidades_rel"] = f["rel"]
                elif y0 < 0.2 and x0 + w0 > 0.7 and "unidades_derecha" not in p and any(
                        e["lado"] == "derecho" and e["visible"] for e in p["ejes_valores"]):
                    p["unidades_derecha"] = f["texto"]
                elif y0 > 0.8 and x0 > 0.85 and "unidades" not in p and any(
                        g.get("direccion") == "bar" for g in p["grupos"]):
                    # Barras horizontales: las unidades al final del eje de valores, abajo a la derecha
                    p["unidades"] = f["texto"]
                    p["unidades_al_final_del_eje"] = True
                else:
                    p.setdefault("interiores", []).append({**f, "en": "grafico"})
            paneles.append(p)

        def caja_mm(i):
            x, y, w, h = caja(partes[i])
            return [round(v / 36000, 2) for v in (x, y, w, h)]

        out = {"version_ficha": VERSION_FICHA, "archivo": archivo.name, "tipo": "grafico", "recuadro": recuadro,
               "idioma": M.idioma(archivo.name), "numero": None, "continuacion": False, "titulo": None,
               "cabecera_recuadro": None, "paneles": paneles, "fuente": None, "notas": [], "otros_textos": [],
               "avisos": avisos}
        # Color de la pastilla (el de la publicación): el script pone con él el «Color del tema» de la plantilla
        pastilla = next((a for a in partes if M.ANCLA.fullmatch(a) and M.es_pastilla(a)), None)
        out["color_pastilla"] = (M.color_de(pastilla) or "").upper() or None if pastilla else None
        titulo_con_numero = None
        for i, (tipo, gi) in sorted(tipos.items()):
            a = partes[i]
            par = trozos(a)
            texto = plano(par)
            if tipo == "grafico":
                m = RE_NUMERO.match(texto)
                out["numero"] = m.group(1) if m else texto
                out["continuacion"] = bool(m and m.group(2))
            elif tipo == "titulo":
                out["titulo"] = par
            elif tipo == "cabecera":
                out["cabecera_recuadro"] = par
            elif tipo in ("fuentes", "notas"):
                if out["fuente"] is None and tipo == "fuentes":
                    out["fuente"] = par
                    out["fuente_caja_mm"] = caja_mm(i)
                else:
                    out["notas"] += par
            elif tipo == "panel":
                # El panel del gráfico que tiene debajo (el más cercano que se le solape a lo ancho)
                x, y, w, h = caja(partes[i])
                debajo = [(caja(partes[j])[1] - (y + h), n) for (gy, gx, j), n in zip(graficos, range(1, len(graficos) + 1))
                          if caja(partes[j])[1] + 5 * 36000 >= y + h
                          and caja(partes[j])[0] < x + w and x < caja(partes[j])[0] + caja(partes[j])[2]]
                if debajo:
                    n = min(debajo)[1]
                    m = RE_NUMERO.match("".join(r["t"] for r in par[0])) if par else None
                    if m and len(par) > 1:
                        # Recuadros: «Gráfico N⏎título» encima del gráfico: el número y el título del gráfico
                        # (no un título de panel; Rec_MemoriaSupervision_3.2_G2)
                        out["numero"] = out["numero"] or m.group(1)
                        titulo_con_numero = titulo_con_numero or par[1:]
                        continue
                    if "titulo" not in paneles[n - 1]:
                        paneles[n - 1]["titulo"] = par
                        paneles[n - 1]["titulo_caja_mm"] = caja_mm(i)
                else:
                    avisos.append(f"Título de panel sin gráfico debajo: «{texto[:60]}»")
                    out["otros_textos"].append({"tipo": tipo, "texto": par, "caja_mm": caja_mm(i)})
            elif tipo in ("unidades", "unidades_derecha", "interior") and gi in n_panel:
                p = paneles[n_panel[gi] - 1]
                if tipo.startswith("unidades"):
                    clave = "unidades" if tipo == "unidades" else "unidades_derecha"
                    if clave not in p:
                        p[clave] = par
                        p[clave + "_caja_mm"] = caja_mm(i)
                else:
                    gx, gy, gw, gh = caja(partes[gi])
                    x, y, w, h = caja(partes[i])
                    # Posición relativa al marco del gráfico (0-1): las medidas finales las pone la plantilla
                    p.setdefault("interiores", []).append(
                        {"en": "hoja", "texto": par, "rel": [round((x - gx) / gw, 4), round((y - gy) / gh, 4),
                                               round(w / gw, 4), round(h / gh, 4)]})
            elif tipo not in ("fuera", "dibujo"):
                out["otros_textos"].append({"tipo": tipo, "texto": par, "caja_mm": caja_mm(i)})
        if titulo_con_numero:
            if out["titulo"] and out["titulo"] != titulo_con_numero:
                # El otro «título» va con la cabecera del recuadro («Recuadro 3.2⏎título del recuadro»)
                out["cabecera_recuadro"] = (out["cabecera_recuadro"] or []) + out["titulo"]
                avisos.append("Título del gráfico: el de «Gráfico N⏎título»; «" + plano(out["titulo"])[:60]
                              + "» va como título del recuadro")
            out["titulo"] = titulo_con_numero
        # Las notas: separar la fuente de las notas si van en el mismo cuadro (FUENTE ⏎ ⏎ a … ⏎ b …)
        if out["fuente"]:
            primeras, notas = [], []
            for p in out["fuente"]:
                t = "".join(r["t"] for r in p)
                (notas if notas or (M.NOTA_LETRA.match(t) and primeras) else primeras).append(p)
            while primeras and not "".join(r["t"] for r in primeras[-1]).strip():
                primeras.pop()
            out["fuente"] = primeras
            out["notas"] = [p for p in notas + out["notas"] if "".join(r["t"] for r in p).strip()]
        for p in paneles:
            if not p.get("titulo") and len(paneles) > 1 and not p.get("solo_leyenda"):
                avisos.append(f"Panel {p['n']}: sin título")
    return out


def main(args):
    if not args:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        f = ficha(args[0])
    except M.Fallo as e:
        print(json.dumps({"error": str(e)}, ensure_ascii=False))
        return 1
    texto = json.dumps(f, ensure_ascii=False, indent=1)
    if len(args) > 1:
        Path(args[1]).write_text(texto, encoding="utf-8")
    else:
        print(texto)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
