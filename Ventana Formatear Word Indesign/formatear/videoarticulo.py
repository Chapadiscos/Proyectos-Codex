"""Imagen del videoartículo (Acta Estrabológica, desde 2026 N.2): la tira de película con el
botón de play («Videoarticulo Original.psd», en la carpeta del Word) con una captura del vídeo
debajo, guardada como «Videoarticulo V<volumen>N<número>.jpg» (y su .psd con capas) en la misma
carpeta, como la del número anterior (2026 N.1: la captura en la capa de abajo, a todo el ancho
entre las perforaciones).

El fotograma se elige solo: el vídeo se mira cada medio segundo y se descartan los fundidos, los
negros y los que llevan texto (subtítulos, rótulos: filas con muchos trazos blancos cortos); de
los limpios se coge el del centro del tramo seguido más largo. Si la imagen ya existe no se rehace
(así se respeta la que se haya hecho o cambiado a mano): para rehacerla, borrarla y reimportar.

Los fotogramas, su análisis y la captura recortada salen de herramientas/fotogramas.swift
(AVFoundation y CoreGraphics; sin librerías de Python: la app lanza Python aislado, «-I»),
compilado la primera vez en ~/Library/Caches/Formatear Word/. La composición, el CMYK y el JPG, con Photoshop 2027
(jsx/videoarticulo_ps.jsx).
"""
import glob
import json
import os
import re
import shutil
import subprocess
import tempfile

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


def _ejecutar(*args):
    r = subprocess.run([_herramienta()] + [str(a) for a in args], capture_output=True, text=True)
    m = re.search(r'duracion ([\d.]+) (\d+) (\d+)', r.stdout)
    if not m:
        raise RuntimeError('no he podido leer el vídeo: ' + (r.stdout + r.stderr)[-300:])
    return float(m.group(1)), (int(m.group(2)), int(m.group(3))), r.stdout


def limpio(media, desv, filas):
    """Ni fundido ni negro ni con texto incrustado (subtítulos, rótulos)."""
    return 35 < media < 210 and desv > 25 and filas == 0


def elegir_fotograma(video, paso=0.5):
    """(segundo, duración, tamaño, bueno): el del centro del tramo limpio más largo (entre el 5 %
    y el 95 % del vídeo: fuera, cabecera y créditos)."""
    dur, tam, _ = _ejecutar('analizar', video)
    seg = [round(dur * 0.05 + k * paso, 2) for k in range(int(dur * 0.9 / paso) + 1)]
    _, _, salida = _ejecutar('analizar', video, *['%.2f' % x for x in seg])
    vistos = {}
    for m in re.finditer(r'^f ([\d.]+) ([\d.]+) ([\d.]+) (\d+)$', salida, re.M):
        vistos[round(float(m.group(1)), 2)] = limpio(float(m.group(2)), float(m.group(3)), int(m.group(4)))
    ok = [vistos.get(x, False) for x in seg]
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
        return round(dur / 2, 2), dur, tam, False
    return seg[(mejor[0] + mejor[1] - 1) // 2], dur, tam, True


def captura(video, segundo, ancho, alto, salida):
    """El fotograma sin barras negras, a ancho×alto (llenando y recortando centrado):
    (bandas (izq, arr, der, abj), escala, % recortado)."""
    _, _, sal = _ejecutar('captura', video, '%.2f' % segundo, ancho, alto, salida)
    m = re.search(r'bandas (\d+) (\d+) (\d+) (\d+) escala ([\d.]+) perdido (-?[\d.]+)', sal)
    if not m or not os.path.exists(salida):
        raise RuntimeError('no he podido sacar el fotograma: ' + sal[-300:])
    return tuple(int(m.group(k)) for k in range(1, 5)), float(m.group(5)), float(m.group(6))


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
            s, dur, tam, bueno = elegir_fotograma(videos[0])
            ruta_cap = os.path.join(tmp, 'captura.png')
            bandas, escala, perdido = captura(videos[0], s, x1 - x0, y1 - y0, ruta_cap)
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
