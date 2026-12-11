"""Imagen del videoartículo (Acta Estrabológica, desde 2026 N.2): la tira de película con el
botón de play («Videoarticulo Original.psd», en la carpeta del Word) con una captura del vídeo
debajo, guardada como «Videoarticulo V<volumen>N<número>.jpg» (y su .psd con capas) en la misma
carpeta, como la del número anterior (2026 N.1: la captura en la capa de abajo, a todo el ancho
entre las perforaciones).

El fotograma se elige solo: el vídeo se mira cada medio segundo y se descartan los fundidos, los
negros y los que llevan texto (subtítulos, rótulos: filas con muchos trazos blancos cortos); de
los limpios se coge el del centro del tramo seguido más largo. Si la imagen ya existe no se rehace
(así se respeta la que se haya hecho o cambiado a mano): para rehacerla, borrarla y reimportar.

Los fotogramas salen con herramientas/fotogramas.swift (AVFoundation), compilado la primera vez en
~/Library/Caches/Formatear Word/. La composición, el CMYK y el JPG, con Photoshop 2027
(jsx/videoarticulo_ps.jsx).
"""
import glob
import json
import os
import re
import shutil
import subprocess
import tempfile

from PIL import Image, ImageStat

AQUI = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FUENTE = os.path.join(AQUI, 'herramientas', 'fotogramas.swift')
CACHE = os.path.expanduser('~/Library/Caches/Formatear Word')
PHOTOSHOP = 'Adobe Photoshop 2027'
VIDEOS = ('.mp4', '.mov', '.m4v')


def _herramienta():
    """El extractor de fotogramas compilado (se recompila si el .swift es más nuevo)."""
    binario = os.path.join(CACHE, 'fotogramas')
    if os.path.exists(binario) and os.path.getmtime(binario) >= os.path.getmtime(FUENTE):
        return binario
    os.makedirs(CACHE, exist_ok=True)
    r = subprocess.run(['xcrun', 'swiftc', '-O', '-o', binario, FUENTE], capture_output=True, text=True)
    if r.returncode:
        raise RuntimeError('no he podido compilar el extractor de fotogramas: ' + (r.stderr or r.stdout)[-400:])
    return binario


def _fotogramas(video, carpeta, segundos):
    r = subprocess.run([_herramienta(), video, carpeta] + ['%.2f' % s for s in segundos],
                       capture_output=True, text=True)
    m = re.search(r'duracion ([\d.]+) (\d+) (\d+)', r.stdout)
    if not m:
        raise RuntimeError('no he podido leer el vídeo: ' + (r.stdout + r.stderr)[-300:])
    return float(m.group(1)), (int(m.group(2)), int(m.group(3)))


def filas_con_texto(im, umbral=180):
    """Filas (una de cada dos) con 10 o más trazos claros de 1 a 7 px: texto incrustado."""
    w, h = im.size
    px, n = im.load(), 0
    for y in range(0, h, 2):
        trazos = largo = 0
        for x in range(w):
            if px[x, y] > umbral:
                largo += 1
            else:
                if 1 <= largo <= 7:
                    trazos += 1
                largo = 0
        if trazos >= 10:
            n += 1
    return n


def limpio(ruta):
    im = Image.open(ruta).convert('L')
    st = ImageStat.Stat(im)
    return 35 < st.mean[0] < 210 and st.stddev[0] > 25 and filas_con_texto(im) == 0


def elegir_fotograma(video, tmp, paso=0.5):
    """(segundo, ruta del PNG, duración, tamaño): el del centro del tramo limpio más largo
    (entre el 5 % y el 95 % del vídeo: fuera, cabecera y créditos)."""
    dur, tam = _fotogramas(video, tmp, [])
    seg = [round(dur * 0.05 + k * paso, 2) for k in range(int(dur * 0.9 / paso) + 1)]
    _fotogramas(video, tmp, seg)
    ok = []
    for s in seg:
        ruta = os.path.join(tmp, 'f_%.2f.png' % s)
        ok.append(os.path.exists(ruta) and limpio(ruta))
    mejor, ini = None, None
    for k in range(len(seg) + 1):
        if k < len(seg) and ok[k]:
            if ini is None:
                ini = k
        elif ini is not None:
            if mejor is None or k - ini > mejor[1] - mejor[0]:
                mejor = (ini, k)
            ini = None
    if mejor is None:       # ninguno limpio: el del centro del vídeo, con aviso
        s = round(dur / 2, 2)
        _fotogramas(video, tmp, [s])
        return s, os.path.join(tmp, 'f_%.2f.png' % s), dur, tam, False
    s = seg[(mejor[0] + mejor[1] - 1) // 2]
    return s, os.path.join(tmp, 'f_%.2f.png' % s), dur, tam, True


def sin_bandas_negras(im):
    """Quita las barras negras de los bordes (columnas y filas casi negras), hasta un 10 % por lado."""
    g = im.convert('L')
    w, h = g.size

    def media(caja):
        return ImageStat.Stat(g.crop(caja)).mean[0]
    x0 = 0
    while x0 < w * 0.1 and media((x0, 0, x0 + 1, h)) < 12:
        x0 += 1
    x1 = w
    while w - x1 < w * 0.1 and media((x1 - 1, 0, x1, h)) < 12:
        x1 -= 1
    y0 = 0
    while y0 < h * 0.1 and media((0, y0, w, y0 + 1)) < 12:
        y0 += 1
    y1 = h
    while h - y1 < h * 0.1 and media((0, y1 - 1, w, y1)) < 12:
        y1 -= 1
    if (x0, y0, x1, y1) != (0, 0, w, h):
        # un píxel más: el borde de la barra suele ir fundido
        x0, y0 = x0 + (1 if x0 else 0), y0 + (1 if y0 else 0)
        x1, y1 = x1 - (1 if x1 < w else 0), y1 - (1 if y1 < h else 0)
    return im.crop((x0, y0, x1, y1)), (x0, y0, w - x1, h - y1)


def a_su_tamano(im, ancho, alto):
    """Escala para llenar ancho×alto y recorta lo que sobra, centrado. (imagen, escala, % recortado)."""
    e = max(ancho / im.size[0], alto / im.size[1])
    g = im.resize((round(im.size[0] * e), round(im.size[1] * e)), Image.LANCZOS)
    x, y = (g.size[0] - ancho) // 2, (g.size[1] - alto) // 2
    perdido = 100 * (1 - ancho * alto / (g.size[0] * g.size[1]))
    return g.crop((x, y, x + ancho, y + alto)), e, perdido


def _photoshop(args):
    jsx = open(os.path.join(AQUI, 'jsx', 'videoarticulo_ps.jsx'), encoding='utf-8').read()
    with tempfile.NamedTemporaryFile('w', suffix='.jsx', delete=False, encoding='utf-8') as f:
        f.write('var ARGS = %s;\n' % json.dumps(args, ensure_ascii=False) + jsx)
        ruta = f.name
    try:
        r = subprocess.run(['osascript', '-e', 'tell application "%s" to activate' % PHOTOSHOP,
                            '-e', 'with timeout of 600 seconds',
                            '-e', 'tell application "%s" to do javascript (read POSIX file "%s" as «class utf8»)'
                            % (PHOTOSHOP, ruta), '-e', 'end timeout'], capture_output=True, text=True)
    finally:
        os.unlink(ruta)
    salida = (r.stdout + r.stderr).strip()
    if not salida.startswith('OK'):
        raise RuntimeError('Photoshop: ' + salida[-400:])
    return salida


def montar(carpeta, video_conf, nombre):
    """Crea la imagen en la carpeta del Word si no está. Devuelve (ruta del JPG o None, avisos)."""
    jpg = os.path.join(carpeta, nombre)
    if os.path.exists(jpg):
        return jpg, ['Vídeo: imagen «%s» ya hecha (no se rehace: para rehacerla, bórrala y reimporta)' % nombre]
    psds = [p for p in glob.glob(os.path.join(carpeta, '*.psd'))
            if os.path.splitext(os.path.basename(p))[0] != os.path.splitext(nombre)[0]]
    psds.sort(key=lambda p: (0 if re.search(r'original', os.path.basename(p), re.I) else 1, p))
    videos = sorted((p for p in glob.glob(os.path.join(carpeta, '*')) if p.lower().endswith(VIDEOS)),
                    key=os.path.getsize, reverse=True)
    if not psds or not videos:
        falta = ' y '.join(x for x, l in (('el .psd de la tira de película', psds), ('el vídeo', videos)) if not l)
        return None, ['Aviso: vídeo: no hago la imagen «%s»: falta en la carpeta del Word %s' % (nombre, falta)]
    x0, y0, x1, y1 = video_conf.get('captura', [0, 26, 1824, 1189])
    avisos = []
    with tempfile.TemporaryDirectory() as tmp:
        try:
            s, png, dur, tam, bueno = elegir_fotograma(videos[0], tmp)
            im = Image.open(png).convert('RGB')
            im, bandas = sin_bandas_negras(im)
            cap, escala, perdido = a_su_tamano(im, x1 - x0, y1 - y0)
            ruta_cap = os.path.join(tmp, 'captura.png')
            cap.save(ruta_cap)
            _photoshop({'captura': ruta_cap, 'psd': psds[0], 'salida_psd': os.path.splitext(jpg)[0] + '.psd',
                        'salida_jpg': jpg, 'x': x0, 'y': y0, 'capa': 'Captura del vídeo (seg. %g)' % s})
        except Exception as e:      # sin imagen, el marco queda vacío como antes
            return None, ['Aviso: vídeo: no he podido hacer la imagen «%s»: %s' % (nombre, e)]
    m, ss = divmod(int(s), 60)
    detalle = 'fotograma del %d:%02d (de %d:%02d), %s' % (m, ss, *divmod(int(dur), 60),
                                                       'el centro del tramo más largo sin rótulos ni subtítulos' if bueno
                                                       else 'el del centro: no hay ninguno sin texto')
    avisos.append('Aviso: vídeo: imagen «%s» hecha con «%s» y el %s; si prefieres otro momento, '
                  'bórrala, dime el segundo o cámbiala a mano' % (nombre, os.path.basename(psds[0]), detalle))
    if any(bandas):
        avisos.append('Vídeo: quitadas las barras negras del vídeo (izq. %d, arr. %d, der. %d, abj. %d px)' % bandas)
    if escala > 1.5:
        avisos.append('Aviso: vídeo: el vídeo es pequeño (%d×%d px): la captura va ampliada ×%.1f' % (tam[0], tam[1], escala))
    if perdido > 1:
        avisos.append('Vídeo: para llenar la tira se recorta un %.0f %% del fotograma (centrado)' % perdido)
    return jpg, avisos


RE_URL = re.compile(r'https?://[^\s"<>\\{}]+')


def enlace(carpeta):
    """La dirección del vídeo (el «Enlace Videoarticulo.rtf» de la carpeta, o un .txt/.webloc/.url):
    en el número, la imagen entera es un hipervínculo a ella (2026 N.1). (url, archivo) o (None, None)."""
    for p in sorted(glob.glob(os.path.join(carpeta, '*'))):
        ext = os.path.splitext(p)[1].lower()
        if ext not in ('.rtf', '.rtfd', '.txt', '.webloc', '.url') or os.path.basename(p).startswith('~$'):
            continue
        if ext.startswith('.rtf'):
            r = subprocess.run(['textutil', '-convert', 'txt', '-stdout', p], capture_output=True, text=True)
            texto = r.stdout
        else:
            texto = open(p, encoding='utf-8', errors='replace').read()
        m = RE_URL.search(texto)
        if m:
            return m.group(0).rstrip('.,;)'), os.path.basename(p)
    return None, None


def nombre_imagen(video_conf, conf, carpeta_numero):
    """«Videoarticulo VLVN2.jpg»: [video] imagen con el volumen (romano) y el número de la carpeta
    del número («ACTA ESTRABOLOGICA 2026 N.2»)."""
    from preparar_numero import romano
    num = conf.get('numero', {})
    m = re.fullmatch(num.get('patron', '$^'), os.path.basename(carpeta_numero or ''), re.I)
    if not m:
        return None
    anio, n = int(m.group('anio')), int(m.group('numero'))
    vol = romano(num['volumen'] + anio - num['volumen_anio']) if num.get('volumen') else ''
    return video_conf.get('imagen', 'Videoarticulo V{volumen}N{numero}.jpg').format(volumen=vol, numero=n, anio=anio)
