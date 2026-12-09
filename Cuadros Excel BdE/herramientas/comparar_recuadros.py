"""comparar_rec.py <carpeta de trabajos> <Cuadros PDF> <nombre…> : primera tabla del recuadro, fila a fila, app vs publicado
(nivel, letra, fondo de la 1.ª columna, línea de debajo en la 1.ª columna y en las cifras, alto)."""
import sys, json, re, zipfile, subprocess, pathlib, collections
S = pathlib.Path(__file__).parent  # (el binario: swiftc -O -o /tmp/filas_recuadro_pdf herramientas/filas_recuadro_pdf.swift)
TRAB, PDFS = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])

def col_num(l):
    n = 0
    for ch in l: n = n * 26 + ord(ch) - 64
    return n

def excel(nombre):
    est = json.load(open(TRAB / f"{nombre} maquetado (pasos)" / "estado.json"))
    cu = next(p["cuadro"] for p in reversed(est["pasos"]) if p.get("cuadro"))
    cu = (cu.get("tablas") or [cu])[0]
    z = zipfile.ZipFile(TRAB / f"{nombre} maquetado.xlsx")
    wb = z.read("xl/workbook.xml").decode(); rels = z.read("xl/_rels/workbook.xml.rels").decode()
    hojas = re.findall(r'<sheet [^>]*name="([^"]+)"[^>]*r:id="([^"]+)"', wb)
    rid = next(i for n, i in hojas if n == est.get("hoja")) if est.get("hoja") in [n for n, _ in hojas] else hojas[0][1]
    destino = re.search(rf'Id="{rid}"[^>]*Target="([^"]+)"|Target="([^"]+)"[^>]*Id="{rid}"', rels)
    ruta = "xl/" + (destino.group(1) or destino.group(2)).lstrip("/").replace("xl/", "")
    x = z.read(ruta).decode(); st = z.read("xl/styles.xml").decode()
    ss = [re.sub(r"<rPh.*?</rPh>", "", s) for s in re.findall(r"<si>(.*?)</si>", z.read("xl/sharedStrings.xml").decode(), re.S)]
    ss = [re.sub(r"<[^>]+>", "", s).replace("&amp;", "&").replace("&lt;", "<").replace("&gt;", ">") for s in ss]
    fills = re.findall(r"<fill>.*?</fill>|<fill/>", re.search(r"<fills[^>]*>(.*?)</fills>", st, re.S).group(1), re.S)
    fonts = re.findall(r"<font\b.*?</font>|<font/>", re.search(r"<fonts[^>]*>(.*?)</fonts>", st, re.S).group(1), re.S)
    borders = re.findall(r"<border\b.*?</border>|<border/>", re.search(r"<borders[^>]*>(.*?)</borders>", st, re.S).group(1), re.S)
    xfs = re.findall(r"<xf [^>]*?(?:/>|>.*?</xf>)", re.search(r"<cellXfs[^>]*>(.*?)</cellXfs>", st, re.S).group(1), re.S)
    celdas, altos, ocultas = {}, {}, set()
    for row in re.findall(r"<row\b[^>]*?(?:/>|>.*?</row>)", x, re.S):
        a = row[:row.find(">") + 1]; f = int(re.search(r'\br="(\d+)"', a).group(1))
        h = re.search(r'\bht="([\d.]+)"', a); altos[f] = float(h.group(1)) if h else 15
        if 'hidden="1"' in a: ocultas.add(f)
        for c in re.findall(r"<c\b[^>]*?(?:/>|>.*?</c>)", row, re.S):
            m = re.search(r'\br="([A-Z]+)(\d+)"', c); s = re.search(r'\ss="(\d+)"', c)
            v = re.search(r"<v>(.*?)</v>", c, re.S); t = ""
            if v: t = ss[int(v.group(1))] if 't="s"' in c else v.group(1)
            ist = re.search(r"<is>(.*?)</is>", c, re.S)
            if ist: t = re.sub(r"<[^>]+>", "", ist.group(1))
            celdas[(col_num(m.group(1)), int(m.group(2)))] = (t, xfs[int(s.group(1))] if s else "")
    def prop(xf, lista, clave):
        m = re.search(rf'{clave}="(\d+)"', xf); return lista[int(m.group(1))] if m else ""
    def color(b, lado):
        m = re.search(rf'<{lado} style="(\w+)">(.*?)</{lado}>', b, re.S)
        if not m: return "-"
        rgb = re.search(r'rgb="\w\w(\w{6})"', m.group(2))
        return (rgb.group(1) if rgb else re.sub(r"\s+", " ", m.group(2))[:20])
    p = cu["primera"]; datos = p + 1
    while (datos, cu["fin_cabecera"]) in celdas and False: datos += 1
    filas = []
    for f in range(cu["fin_cabecera"] + 1, cu["f2"] + 1):
        if f in ocultas: continue
        t, xf = celdas.get((p, f), ("", ""))
        td, xfd = celdas.get((datos, f), ("", ""))
        fo = prop(xf, fonts, "fontId"); fi = prop(xf, fills, "fillId")
        fc = re.search(r'fgColor rgb="\w\w(\w{6})"', fi)
        filas.append({"f": f, "t": t, "nivel": (len(t) - len(t.lstrip(" "))) // 4,
                      "letra": "Medium" if "Medium" in fo or "<b/>" in fo else "Light", "fondo": fc.group(1) if fc else "-",
                      "linea1": color(prop(xf, borders, "borderId"), "bottom"), "linead": color(prop(xfd, borders, "borderId"), "bottom"),
                      "alto": altos.get(f, 15)})
    return filas

def clase(c):
    return {"-": "-", "FFFFFF": "blanca", "808080": "oscura", "D9D9D9": "gris", "A6A6A6": "oscura"}.get(c, c)

FONDOS = {("E4E4E3", "D9D9D9"), ("F6F6F6", "F2F2F2"), ("E4E4E3", "BFBFBF")}

def letras(t):
    return collections.Counter(ch for ch in t.lower() if ch.isalnum())

for nombre in sys.argv[3:]:
    pdf = PDFS / f"{nombre}.pdf"
    pub = json.loads(subprocess.run([str(pathlib.Path("/tmp/filas_recuadro_pdf")), str(pdf)], capture_output=True, text=True).stdout)["filas"]
    app = excel(nombre)
    print(f"=== {nombre}: app {len(app)} filas, publicado {len(pub)}")
    if not pub:
        print("   (no se leen filas en el publicado)"); continue
    base = min(p["sangria"] for p in pub)
    nivel_pub = lambda p: round((p["sangria"] - base) / 7.3)
    for i in range(max(len(app), len(pub))):
        a = app[i] if i < len(app) else None; p = pub[i] if i < len(pub) else None
        if not a or not p:
            print("  ", i, "SOBRA", (a or {}).get("t", "")[:40], (p or {}).get("t", "")[:40]); continue
        dif = []
        la, lp = letras(a["t"]), letras(p["t"])
        comun = sum((la & lp).values()) / max(1, max(sum(la.values()), sum(lp.values())))
        if comun < 0.8: dif.append(f"texto ({comun:.0%})")
        npub = nivel_pub(p)
        if npub != a["nivel"]: dif.append(f"nivel app {a['nivel']} / pub {npub}")
        lpub = "Medium" if "Medium" in p["fuente"] or "Bold" in p["fuente"] else "Light"
        if lpub != a["letra"]: dif.append(f"letra app {a['letra']} / pub {lpub}")
        if (p["fondo"], a["fondo"]) not in FONDOS: dif.append(f"fondo app {a['fondo']} / pub {p['fondo']}")
        if "linea1" in p and i + 1 < len(app):
            if clase(a["linea1"]) != p["linea1"]: dif.append(f"línea 1.ª col app {clase(a['linea1'])} / pub {p['linea1']}")
            if clase(a["linead"]) != p["linead"]: dif.append(f"línea cifras app {clase(a['linead'])} / pub {p['linead']}")
        print("  ", "OK " if not dif else "≠  ", f"{a['f']:>3}", f"{a['t'].strip()[:38]:<38}", f"alto {a['alto']:.1f}/{p['alto']:.1f}", "; ".join(dif))
