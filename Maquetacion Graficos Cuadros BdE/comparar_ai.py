#!/usr/bin/env python3
"""Compara los textos del .ai con los del Excel del autor: lo que falta, lo que cambia y lo nuevo (petición del
usuario, 2026-12-16: «que avisara si se ha producido pérdida o cambio de texto con respecto al original»).

Uso: python3 comparar_ai.py «original del autor.xlsx» «textos del .ai.json»
El .json lo escribe textos_ai.jsx (Illustrator): la lista de textos que se ven dentro de la mesa de trabajo.
Escribe por la salida estándar {"ok": true, "comparacion": [líneas]} con las mismas líneas que la comparación del
Excel en la app («Aviso: falta…», «Cambio de…», «Texto nuevo…»).

Del autor cuenta lo que se ve en la hoja del gráfico: los cuadros de texto, los títulos y textos de los gráficos,
los nombres de serie de las leyendas (sin las entradas borradas) y las categorías de los ejes (cada nivel). Las
cifras de los ejes no están en el Excel (las calcula Excel): las del .ai que no estén en el autor no cuentan.
"""
import html
import json
import os
import re
import sys
import zipfile
from collections import Counter
from pathlib import Path

MOTOR = Path(os.environ.get("MOTOR_GRAFICOS", Path(__file__).resolve().parent.parent / "Graficos Excel BdE" / "motor"))
sys.path.insert(0, str(MOTOR))
sys.path.insert(0, str(Path(__file__).resolve().parent))   # ficha.py (la app lo llama con «python3 -I»)
import maquetar_excel as M  # noqa: E402
import ficha as F  # noqa: E402  (los niveles de las categorías, como los dibuja el .ai)

RE_CIFRA = re.compile(r'[\s\-−–+(]*[\d.,\s  ]+\s*%?\)?\s*')


def limpio(t):
    t = html.unescape(t).replace("­", "")
    return re.sub(r'[\s    ]+', " ", t).strip()


def parrafos(cuerpo):
    # (las etiquetas pueden llevar atributos: <a:p xmlns:a="…"> en las formas de dentro de los gráficos)
    return " ".join("".join(html.unescape(x) for x in re.findall(r'<a:t(?:\s[^>]*)?>([^<]*)</a:t>', p))
                    for p in re.findall(r'<a:p(?:\s[^>]*)?>.*?</a:p>', cuerpo, re.S))


def textos_grafico(z, ruta):
    xml = z.read(ruta).decode("utf-8")
    textos = [parrafos(r) for r in re.findall(r'<c:rich>(.*?)</c:rich>', xml, re.S)]
    # Leyenda: los nombres de las series que salen en ella (el idx de legendEntry es la posición en la leyenda)
    if "<c:legend>" in xml:
        leyenda = re.search(r'<c:legend>.*?</c:legend>', xml, re.S).group(0)
        borradas = {int(i) for i, cuerpo in re.findall(r'<c:legendEntry><c:idx val="(\d+)"/>(.*?)</c:legendEntry>', leyenda, re.S)
                    if '<c:delete val="1"/>' in cuerpo}
        for k, ser in enumerate(M.orden_leyenda(xml)):
            nombre = M.nombre_serie(ser)
            if k not in borradas and nombre.strip():
                textos.append(nombre)
    # Categorías como las saca la ficha: las de dentro (con los niveles juntos si el eje los junta) y, aparte, un
    # texto por grupo de los niveles de fuera (también los que Excel toma del rango filtrado: G_DO2624_01 b)
    textos += [html.unescape(e) for e in M.etiquetas_categorias(xml)]
    cat = re.search(r'<c:cat>.*?</c:cat>', xml, re.S)
    eje = next((m.group(0) for m in re.finditer(r'<c:(catAx|dateAx)>.*?</c:\1>', xml, re.S)), "")
    if cat:
        for nivel in F.niveles_categorias(cat.group(0), eje):
            textos += [g["texto"] for g in nivel]
    for tipo, destino in M.rels(z, ruta).values():
        if tipo.endswith("/chartUserShapes") and destino in z.namelist():
            textos += [parrafos(c) for c in re.findall(r'<cdr:txBody>(.*?)</cdr:txBody>', z.read(destino).decode("utf-8"), re.S)]
    return textos


def textos_autor(archivo):
    with zipfile.ZipFile(archivo) as z:
        M.NUMERO_HOJA = M.numero_hoja_de(["comparar", str(archivo)]) if hasattr(M, "numero_hoja_de") else None
        dibujo = M.dibujo_de_hoja(z, M.HOJA_GRAFICO)
        xml = z.read(dibujo).decode("utf-8")
        relaciones = M.rels(z, dibujo)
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
        F.LEER_CELDA = leer_celda
        # Lo que el autor dejó fuera de la retícula (a su derecha o debajo: «Texto opcional de MÁS INFO…» de la
        # plantilla) no va al .ai
        partes = list(M.partes_dibujo(xml))
        caja = M.medidas_hoja(z, xml)
        ret = next((a for a in partes if M.ANCLA.fullmatch(a) and M.es_reticula(a)), None)
        limite = caja(ret) if ret else None

        def fuera(a):
            if not limite:
                return False
            x, y, _, _ = caja(a)
            return x >= limite[0] + limite[2] or y >= limite[1] + limite[3]
        textos = []
        for ancla in (m.group(0) for m in M.ANCLA.finditer(xml)):
            if fuera(ancla):
                continue
            textos += [parrafos(c) for c in re.findall(r'<xdr:txBody>(.*?)</xdr:txBody>', ancla, re.S)]
            for rid in re.findall(r'<c:chart\b[^>]*\br:id="([^"]+)"', ancla):
                if rid in relaciones and relaciones[rid][1] in z.namelist():
                    textos += textos_grafico(z, relaciones[rid][1])
    return [t for t in (limpio(t) for t in textos) if t]


def comparar(autor, textos_ai):
    to = textos_autor(autor)
    tf = [t for t in (limpio(t) for t in textos_ai) if t]
    # Las cifras de los ejes del .ai (no están en el autor) no cuentan
    quedan = Counter(to)
    tf2 = []
    for t in tf:
        if quedan[t]:
            quedan[t] -= 1
            tf2.append(t)
        elif not RE_CIFRA.fullmatch(t):
            tf2.append(t)
    faltan, cambios, info = [], [], []
    M.comparar_textos(to, tf2, faltan, cambios, info)
    lineas = [f"Aviso: en el .ai {f}" for f in faltan]
    if cambios:
        lineas.append(f"Aviso: {len(cambios)} cambio(s) de textos o cifras del .ai respecto al Excel del autor; revísalos:")
        lineas += [f"Cambio de {c}" for c in cambios]
    lineas += info
    if not faltan and not cambios:
        lineas.insert(0, "En el .ai no falta ningún texto del Excel del autor y no ha cambiado ninguno")
    return lineas


def main(args):
    if len(args) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        textos_ai = json.loads(Path(args[1]).read_text(encoding="utf-8"))
        print(json.dumps({"ok": True, "comparacion": comparar(args[0], textos_ai)}, ensure_ascii=False))
        return 0
    except (M.Fallo, OSError, zipfile.BadZipFile, KeyError, ValueError) as e:
        print(json.dumps({"ok": False, "error": str(e)}, ensure_ascii=False))
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
