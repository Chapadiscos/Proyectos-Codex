"""Montaje del autor para una figura compuesta («5.7 edit.png»: las partes 5.7A…E ya colocadas,
en baja resolución, SEG cap. 5, 2026-12-29). Se separa en paneles por sus juntas (una línea
blanca o un salto brusco de una foto a otra) y se busca qué parte va en cada panel y qué trozo
de ella se ve (el autor recorta). Con eso importar.jsx compone la figura igual, con las partes
en alta resolución."""
import itertools
import site
import sys

try:
    from PIL import Image, ImageChops, ImageStat
except ImportError:
    # La app lanza el motor con «python3 -I», que deja fuera los paquetes del usuario (donde
    # está Pillow): solo para esto, se añaden y se vuelve a probar
    try:
        sys.path.append(site.getusersitepackages())
        from PIL import Image, ImageChops, ImageStat
    except ImportError:
        Image = None

LADO = 600          # el montaje se analiza con este lado mayor (px)
MINIATURA = 40      # lado mayor de cada panel al compararlo con las partes
ERROR_GIRO = 15     # diferencia media (0-255) por encima de la cual se prueban las partes giradas


def _cargar(ruta, lado, modo='L'):
    im = Image.open(ruta)
    im.draft('RGB', (lado * 2, lado * 2))       # los JPEG grandes, ya reducidos al abrir
    im = im.convert(modo)
    w, h = im.size
    z = min(1.0, lado / max(w, h))
    return im.resize((max(1, round(w * z)), max(1, round(h * z))), Image.BOX) if z < 1 else im


def paneles(im, n):
    """n rectángulos (x0, y0, x1, y1) en px de im (gris). Se parte siempre por la junta más
    clara hasta tener n; None si no salen n paneles creíbles."""
    W, H = im.size
    px = im.load()
    MIN = 0.15 * min(W, H)          # ningún panel más estrecho que esto (los blancos de una foto)

    def linea(r, c, vert):
        x0, y0, x1, y1 = r
        return [px[c, y] for y in range(y0, y1)] if vert else [px[x, c] for x in range(x0, x1)]

    def blanca(r, c, vert, umbral=236):
        v = linea(r, c, vert)
        return sum(1 for p in v if p >= umbral) / len(v)

    def recortar(r):
        x0, y0, x1, y1 = r
        while x1 - x0 > 4 and blanca((x0, y0, x1, y1), x0, True) > 0.9:
            x0 += 1
        while x1 - x0 > 4 and blanca((x0, y0, x1, y1), x1 - 1, True) > 0.9:
            x1 -= 1
        while y1 - y0 > 4 and blanca((x0, y0, x1, y1), y0, False) > 0.9:
            y0 += 1
        while y1 - y0 > 4 and blanca((x0, y0, x1, y1), y1 - 1, False) > 0.9:
            y1 -= 1
        return (x0, y0, x1, y1)

    def corte(r, vert):
        x0, y0, x1, y1 = r
        a, b = (x0, x1) if vert else (y0, y1)
        m = max(int(MIN), int((b - a) * 0.12))
        # Línea de blanco puro de lado a lado (la piel clara de una foto ronda 250: no vale)
        bl = [c for c in range(a + m, b - m) if blanca(r, c, vert, 253) > 0.97]
        if bl:
            grupos, g = [], [bl[0]]
            for c in bl[1:]:
                if c == g[-1] + 1:
                    g.append(c)
                else:
                    grupos.append(g)
                    g = [c]
            grupos.append(g)
            g = max(grupos, key=len)
            return (100 + len(g), g[0], g[-1] + 1)
        # Salto brusco: dos fotos pegadas
        sal = []
        for c in range(a + m, b - m):
            d = [abs(u - v) for u, v in zip(linea(r, c - 1, vert), linea(r, c, vert))]
            sal.append((sum(d) / len(d), sum(1 for e in d if e > 6) / len(d), c))
        if not sal:
            return None
        med = sorted(s[0] for s in sal)[len(sal) // 2] or 0.5
        media, frac, c = max(sal)
        return (media / med, c, c) if frac > 0.5 else None

    ps = [recortar((0, 0, W, H))]
    while len(ps) < n:
        opciones = []
        for i, r in enumerate(ps):
            for vert in (True, False):
                c = corte(r, vert)
                if c:
                    opciones.append((c[0], i, vert, c))
        if not opciones:
            return None
        fuerza, i, vert, c = max(opciones)
        if fuerza < 3:
            return None
        x0, y0, x1, y1 = ps.pop(i)
        ps[i:i] = [(x0, y0, c[1], y1), (c[2], y0, x1, y1)] if vert else [(x0, y0, x1, c[1]), (x0, c[2], x1, y1)]
    return ps


def _ajustar(ps, W, H):
    """Rectángulos en fracciones del montaje, sin los huecos de las juntas: dos bordes enfrentados
    a menos de 2 % se juntan en el medio, y los de fuera van al borde de la figura."""
    xs = sorted({v for p in ps for v in (p[0], p[2])})
    ys = sorted({v for p in ps for v in (p[1], p[3])})
    x0, y0 = min(p[0] for p in ps), min(p[1] for p in ps)
    x1, y1 = max(p[2] for p in ps), max(p[3] for p in ps)

    def grupos(vs, tol):
        res, g = {}, [vs[0]]
        for v in vs[1:]:
            if v - g[-1] <= tol:
                g.append(v)
            else:
                for u in g:
                    res[u] = sum(g) / len(g)
                g = [v]
        for u in g:
            res[u] = sum(g) / len(g)
        return res
    gx, gy = grupos(xs, 0.02 * W), grupos(ys, 0.02 * H)
    ax, ay = gx[x0], gy[y0]
    bx, by = gx[x1], gy[y1]
    return [((gx[p[0]] - ax) / (bx - ax), (gy[p[1]] - ay) / (by - ay),
             (gx[p[2]] - ax) / (bx - ax), (gy[p[3]] - ay) / (by - ay)) for p in ps], (bx - ax) / (by - ay)


def _mejor_recorte(panel, parte):
    """Trozo de la parte (fracciones x, y, ancho, alto) que más se parece al panel, y su error."""
    pw, ph = panel.size
    W, H = parte.size
    cw_max = min(W, H * pw / ph)
    mejor = None

    def prueba(cw, x, y):
        ch = cw * ph / pw
        if cw < 4 or x < 0 or y < 0 or x + cw > W + 0.5 or y + ch > H + 0.5:
            return None
        trozo = parte.crop((round(x), round(y), round(x + cw), round(y + ch))).resize((pw, ph), Image.BILINEAR)
        return sum(ImageStat.Stat(ImageChops.difference(trozo, panel)).mean) / 3

    for k in range(16):
        cw = cw_max * (0.15 ** (k / 15))
        ch = cw * ph / pw
        paso = max(1.0, cw / 12)
        nx, ny = int((W - cw) / paso) + 1, int((H - ch) / paso) + 1
        for i in range(nx):
            for j in range(ny):
                e = prueba(cw, i * paso, j * paso)
                if e is not None and (mejor is None or e < mejor[0]):
                    mejor = (e, cw, i * paso, j * paso)
    # Afinar alrededor del mejor
    e, cw, x, y = mejor
    for paso in (cw / 24, cw / 48):
        for dcw in (0.97, 1.0, 1.03):
            for dx in (-2, -1, 0, 1, 2):
                for dy in (-2, -1, 0, 1, 2):
                    c2 = cw * dcw
                    r = prueba(c2, x + dx * paso, y + dy * paso)
                    if r is not None and r < e:
                        e, cw, x, y = r, c2, x + dx * paso, y + dy * paso
    ch = cw * ph / pw
    return e, (x / W, y / H, cw / W, ch / H)


def componer(ruta_montaje, partes):
    """{'proporcion': ancho/alto, 'error': …, 'paneles': [{'parte': i, 'caja': [x0, y0, x1, y1],
    'recorte': [x, y, ancho, alto], 'giro': 0|90|180|270}]} (fracciones; el recorte, de la parte ya
    girada; el giro, en grados en sentido antihorario, como en InDesign), o None si el montaje no
    se entiende."""
    if Image is None:
        return None             # sin Pillow: compuesta en fila, con aviso
    n = len(partes)
    gris = _cargar(ruta_montaje, LADO)
    ps = paneles(gris, n)
    if not ps:
        return None
    color = _cargar(ruta_montaje, LADO, 'RGB')
    mins = []
    for p in ps:
        trozo = color.crop(p)
        z = MINIATURA / max(trozo.size)
        mins.append(trozo.resize((max(2, round(trozo.width * z)), max(2, round(trozo.height * z))), Image.BOX))
    imgs = [_cargar(a, 160, 'RGB') for a in partes]
    tabla = [[_mejor_recorte(m, im) + (0,) for im in imgs] for m in mins]
    # El autor a veces gira una parte (5.8A, 90°): solo si el panel no encaja con ninguna sin girar
    for i, m in enumerate(mins):
        if min(t[0] for t in tabla[i]) > ERROR_GIRO:
            for j, im in enumerate(imgs):
                for giro in (90, 270, 180):
                    e, rec = _mejor_recorte(m, im.rotate(giro, expand=True))
                    if e < tabla[i][j][0]:
                        tabla[i][j] = (e, rec, giro)
    if n <= 7:
        orden = min(itertools.permutations(range(n)), key=lambda o: sum(tabla[i][o[i]][0] for i in range(n)))
    else:
        libres, orden = set(range(n)), []
        for i in range(n):
            j = min(libres, key=lambda j: tabla[i][j][0])
            orden.append(j)
            libres.discard(j)
    cajas, proporcion = _ajustar(ps, *gris.size)
    errores = [tabla[i][orden[i]][0] for i in range(n)]
    return {'proporcion': proporcion,
            'error': round(max(errores), 1),
            'paneles': [{'parte': orden[i], 'caja': [round(v, 4) for v in cajas[i]],
                         'recorte': [round(v, 4) for v in tabla[i][orden[i]][1]],
                         'giro': tabla[i][orden[i]][2]} for i in range(n)]}
