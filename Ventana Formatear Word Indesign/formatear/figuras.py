"""Inventario de figuras: pies encontrados en el Word frente a los archivos de imagen
sueltos de la carpeta del capítulo (se prefieren a los incrustados en el .docx)."""
import os
import re
import unicodedata

EXTENSIONES = ('.jpg', '.jpeg', '.png', '.tif', '.tiff', '.psd', '.eps', '.ai', '.pdf')
# «Figura 15.10A.jpg», «Figura 9.10AB.jpg» (dos partes en un archivo): el número entero, sin
# recortarlo («9.10AB» no es la 9.1), y la letra o letras pegadas; también «Figura_04_Goniolentes»
# (guion bajo, cero delante y sin el número del capítulo)
RE_ARCHIVO = re.compile(r'fig(?:ura)?[\s_]*\.?[\s_]*(\d+(?:\.\d+)*)(?![.]?\d)(?:\s*([a-z])|([a-z]{2,3}))?(?![a-z])', re.I)
RE_NUM = re.compile(r'\d+(?:\.\d+)*')
# Nombre que es solo el número de la figura, con capítulo: «10.1 a.jpg», «10.3.jpg», «10.11b.tif»
# (SEG cap. 10, 2026-12-16). Sin capítulo («4.jpg») no: puede ser cualquier cosa numerada. Solo en
# la carpeta del capítulo: en las subcarpetas suelen estar los originales con la numeración antigua
# («FOTOS originales/16.2 a.JPG», SEG cap. 15).
RE_ARCHIVO_NUMERO = re.compile(r'^(\d+(?:\.\d+)+)(?:[\s._-]*([a-z]))?$', re.I)


# Firmas de los formatos de imagen, para los archivos que llegan sin extensión («Figura 1»)
FIRMAS = (b'\xff\xd8\xff', b'\x89PNG', b'II*\x00', b'MM\x00*', b'8BPS', b'%PDF')


def _imagen_sin_extension(ruta):
    if os.path.splitext(ruta)[1] or not os.path.isfile(ruta):
        return False
    try:
        with open(ruta, 'rb') as f:
            return f.read(4).startswith(FIRMAS)
    except OSError:
        return False


def archivos_imagen(carpeta):
    return sorted(f for f in os.listdir(carpeta) if not f.startswith('.') and
                  (f.lower().endswith(EXTENSIONES) or _imagen_sin_extension(os.path.join(carpeta, f))))


def id_archivo(nombre, solo_numero=True):
    base = os.path.splitext(nombre)[0]
    m = RE_ARCHIVO.search(base)
    if m:
        num = '.'.join(str(int(x)) for x in m.group(1).split('.'))      # «04» → «4»
        return num + (m.group(2) or m.group(3) or '').upper()
    m = RE_ARCHIVO_NUMERO.match(base.strip()) if solo_numero else None
    if m:
        return '.'.join(str(int(x)) for x in m.group(1).split('.')) + (m.group(2) or '').upper()
    if 'algoritmo' in base.lower():
        return 'algoritmo'
    return None


RE_ORIGINALES = re.compile(r'original', re.I)
# Montaje del autor de una figura compuesta, con las partes ya colocadas: «5.7 edit.png»,
# «Figura 5.7 montaje.jpg» (SEG cap. 5, 2026-12-29). Solo si la figura también viene por partes
# (5.7A, 5.7B…): entonces no es una figura, guía la composición. «Figura 2.1 Editada.jpg» es la
# figura corregida, no un montaje.
RE_MONTAJE = re.compile(r'^(?:fig(?:ura)?[\s_.]*)?(\d+(?:\.\d+)*)[\s_-]*(?:edit|montaje|composici[oó]n)\b', re.I)


def _montaje(f, nombres):
    """Número de la figura si f es su montaje (con partes en nombres), o None."""
    m = RE_MONTAJE.match(os.path.splitext(f)[0].strip())
    if not m:
        return None
    num = '.'.join(str(int(x)) for x in m.group(1).split('.'))
    partes = [k for k in (id_archivo(x) for x in nombres) if k and k != num and _numero(k) == num]
    return num if partes else None


def montajes(carpeta):
    """{número de figura: ruta} de los montajes del autor en la carpeta del capítulo."""
    nombres = archivos_imagen(carpeta)
    return {num: os.path.join(carpeta, f) for f in nombres for num in [_montaje(f, nombres)] if num}


def indice_archivos(carpeta):
    """{id: [archivos]} de la carpeta del capítulo y de sus subcarpetas («Capitulo 8 Editadas/…»,
    con la ruta relativa). Si una figura está en una subcarpeta de originales y en otra (las
    editadas), se usa la otra."""
    por_id = {}
    nombres = archivos_imagen(carpeta)
    for f in nombres:
        if _montaje(f, nombres):
            continue                    # montaje del autor (montajes()), no una figura
        por_id.setdefault(id_archivo(f), []).append(f)
    subs = sorted(d for d in os.listdir(carpeta) if not d.startswith('.') and os.path.isdir(os.path.join(carpeta, d)))
    extra = {}
    for d in subs:
        for f in archivos_imagen(os.path.join(carpeta, d)):
            k = id_archivo(f, solo_numero=False)
            if k is not None:           # los sueltos sin número de las subcarpetas, no
                extra.setdefault(k, []).append((d, os.path.join(d, f)))
    for k, fs in extra.items():
        if por_id.get(k):
            continue                    # el de la carpeta del capítulo manda
        buenos = [f for d, f in fs if not RE_ORIGINALES.search(d)] or [f for d, f in fs]
        por_id[k] = buenos
    return por_id


def _numero(k):
    """«9.10AB» → «9.10»; None si el archivo no lleva número."""
    m = RE_NUM.match(k or '')
    return m.group(0) if m else None


def _partes(num, por_id):
    """Archivos de las partes de la figura num («9.10AB», «9.10C» para la 9.10)."""
    return [f for k, fs in por_id.items() if k and k != num and _numero(k) == num for f in fs]


def _otro_capitulo(fid, por_id):
    """«16.10A» → «15.10A» si todos los archivos numerados llevan el mismo capítulo (15) y no es el
    del Word; «13.4» → «4» si ningún archivo lleva el capítulo («Figura_04_…»); si no, None."""
    if '.' not in fid:
        return None
    numerados = [k for k in por_id if k and k != 'algoritmo']
    if numerados and not any('.' in k for k in numerados):
        return fid[fid.index('.') + 1:]
    capitulos = {k.split('.')[0] for k in por_id if k and '.' in k}
    if len(capitulos) != 1:
        return None
    cap = capitulos.pop()
    return None if fid.split('.')[0] == cap else cap + fid[fid.index('.'):]


# Preferencia cuando la misma imagen está en varios formatos: los de imagen antes que el PDF
# (que suele ser la exportación de la presentación del autor)
PREFERENCIA = ('.tif', '.tiff', '.psd', '.jpg', '.jpeg', '.png', '.eps', '.ai', '.pdf')


def _mismo_en_varios_formatos(encontrados, aviso):
    """«Figura 4.7.jpg» y «Figura 4.7.pdf»: es la misma figura en dos formatos, no una compuesta;
    se usa uno, con aviso."""
    grupos = {}
    for f in encontrados:
        grupos.setdefault(os.path.splitext(f)[0].strip().lower(), []).append(f)
    if all(len(g) == 1 for g in grupos.values()):
        return encontrados, aviso
    res, dobles = [], []
    for f in encontrados:
        g = grupos[os.path.splitext(f)[0].strip().lower()]
        if len(g) == 1:
            res.append(f)
        elif f not in dobles and not any(x in res for x in g):
            elegido = min(g, key=lambda x: PREFERENCIA.index(os.path.splitext(x)[1].lower())
                          if os.path.splitext(x)[1].lower() in PREFERENCIA else len(PREFERENCIA))
            res.append(elegido)
            dobles += g
            aviso = (aviso + '; ' if aviso else '') + 'la misma imagen en varios formatos (%s): uso %s' % (
                ', '.join(g), elegido)
    return res, aviso


def buscar_archivos(fid, texto_pie, por_id):
    """Archivos sueltos para la figura fid ('5A', '4', '16.10A'...) y aviso, si lo hay."""
    otro = _otro_capitulo(fid, por_id)
    if otro and not por_id.get(fid) and not _partes(fid, por_id):
        # El Word numera con otro capítulo que los archivos («Figura 16.10» ↔ «Figura 15.10.jpg»)
        encontrados, aviso = buscar_archivos(otro, texto_pie, por_id)
        if '.' not in otro:             # archivos sin el capítulo: es lo normal, sin aviso
            return encontrados, aviso
        return encontrados, ('el Word dice %s y el archivo es de la figura %s; ' % (fid, otro) + aviso).rstrip('; ')
    num = RE_NUM.match(fid).group(0)
    encontrados, aviso = por_id.get(fid, []), ''
    if not encontrados and fid != num:
        encontrados = por_id.get(num, [])
        aviso = 'no hay archivo %s; uso el de la figura %s' % (fid, num) if encontrados else ''
    if fid == num and _partes(num, por_id):
        if encontrados:
            # «Figura 9.10.jpg» entera y también «9.10AB», «9.10C» por partes: van todos
            aviso = 'hay archivo de la figura entera (%s) y por partes (%s): elige' % (
                ', '.join(encontrados), ', '.join(_partes(num, por_id)))
        encontrados = encontrados + _partes(num, por_id)
    encontrados, aviso = _mismo_en_varios_formatos(encontrados, aviso)
    if not encontrados and 'algoritmo' in texto_pie.lower():
        encontrados = por_id.get('algoritmo', [])
    if not encontrados:
        aviso = 'sin archivo suelto: se usará la imagen incrustada en el Word'
    elif len(encontrados) > 1:
        aviso = aviso or '%d archivos para una figura: ¿compuesta o hay que elegir?' % len(encontrados)
    return encontrados, aviso


# Palabras del nombre de archivo que no sirven para reconocerlo en el texto.
VACIAS = {'figura', 'fig', 'imagen', 'img', 'foto', 'jpg', 'del', 'las', 'los', 'con', 'por', 'para'}


def _palabras(texto):
    s = unicodedata.normalize('NFD', texto)
    s = ''.join(c for c in s if not unicodedata.combining(c)).lower()
    return re.findall(r'[a-z]+', s)


def _serie(nombre):
    """«Ventana 2.jpg» → «ventana»: archivos numerados de una misma figura."""
    base = os.path.splitext(nombre)[0]
    return re.sub(r'[\s_-]*\d+$', '', base).lower() if re.search(r'\d+$', base) else None


def por_nombre(libres, textos):
    """Archivos sueltos sin «Figura N» en el nombre para una imagen sin número: el primero de
    los textos (el pie, el párrafo de antes, el de después) en el que salga alguna palabra del
    nombre («Mario Padre.jpg» ↔ «Mario padre y Mario hijo»; «Ventana 1.jpg» ↔ «ventanal»).
    Gana el nombre con más palabras encontradas y, a igualdad, el que sale antes en el texto.
    Si es de una serie («Ventana 1», «Ventana 2»…), van todos. Devuelve (archivos, empate)."""
    for texto in textos:
        palabras = _palabras(texto or '')
        puntos = []
        for f in libres:
            nombre = [w for w in _palabras(os.path.splitext(f)[0]) if len(w) >= 3 and w not in VACIAS]
            pos = [next((i for i, p in enumerate(palabras) if p.startswith(w)), None) for w in nombre]
            hechas = [i for i in pos if i is not None]
            if hechas:
                puntos.append(((len(hechas) / len(nombre), len(hechas), -min(hechas)), f))
        if not puntos:
            continue
        mejor = max(c for c, _ in puntos)
        elegidos = [f for c, f in puntos if c == mejor]
        serie = _serie(elegidos[0])
        if serie:
            return sorted((f for f in libres if _serie(f) == serie), key=lambda f: int(re.search(r'(\d+)\.\w+$', f).group(1))), False
        return elegidos[:1], len(elegidos) > 1
    return [], False


def inventario(elementos, carpeta):
    """Lista de (figura, pie, archivos, aviso) y archivos sin pie."""
    archivos = archivos_imagen(carpeta)
    por_id = indice_archivos(carpeta)
    usados, filas = set(), []
    for e in elementos:
        if e.papel != 'pie_figura' or 'figuras' not in e.datos:
            continue
        for fid in e.datos['figuras']:
            encontrados, aviso = buscar_archivos(fid, e.texto, por_id)
            usados.update(encontrados)
            filas.append((fid, e.texto, encontrados, aviso))
    sobrantes = [f for f in archivos if f not in usados]
    # Imágenes incrustadas sin un pie pegado (ni delante ni detrás).
    for k, e in enumerate(elementos):
        vecinos = [x.papel for x in elementos[max(k - 1, 0):k + 2] if x is not e]
        if e.papel == 'imagen' and 'pie_figura' not in vecinos and 'etiqueta_imagen' not in vecinos:
            filas.append(('¿?', '(imagen incrustada sin pie, párrafo %d del Word)' % e.origen, [],
                          'sin pie: ¿algoritmo u otra figura? Archivos sin pie: %s' % (', '.join(sobrantes) or 'ninguno')))
    return filas, sobrantes
