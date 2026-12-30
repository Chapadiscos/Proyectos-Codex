#!/usr/bin/env python3
"""Fase 2: importa un Word a una copia de la maqueta base en InDesign.

    python3 importar.py "Documentos Word/Capitulo 5"
    python3 importar.py "Documentos Word/Capitulo 5" --solo-preparar   # sin abrir InDesign
    python3 importar.py texto.docx tablas.docx       # varios Word del mismo capítulo

Con varios Word, el de texto es el que más texto tiene; de los demás (tablas y figuras en un
Word aparte) se toman las tablas, las figuras y sus pies, y el resto de su texto va al final
con una duda. El nombre del capítulo es el de la carpeta de los Word.

Deja en salida/<capítulo>/ el .indd, los ICML y las imágenes que solo estaban dentro del
Word. Es una galerada: el texto va con los estilos de la maqueta (título y autores al
principio; la portadilla se monta a mano desde la Biblioteca); las dudas, resaltadas con
texto condicional (una condición por tipo); figuras y tablas, en la mesa de trabajo junto a
la página donde se citan por primera vez.
"""
import argparse
import glob
import html
import json
import os
import re
import subprocess
import sys
import tempfile
import tomllib
import unicodedata
import zipfile

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)

from formatear.docx import Documento, Trozo   # noqa: E402
from formatear.clasificar import Elemento, clasificar, renumerar_referencias, apartados_con_capitulo, \
    dudas_de_referencias    # noqa: E402
from formatear import figuras, icml, montaje, publicacion, videoarticulo, citas_fotos    # noqa: E402


def leer_words(docxs, conf):
    """Clasifica cada Word y los junta: primero el de texto (el que más texto tiene) y detrás los
    demás. De esos, lo que no es tabla ni figura va con una duda. Devuelve (elementos, modo,
    origen), con origen = {id(elemento): Documento} para sacar las imágenes de cada Word."""
    r = conf.get('reglas', {})
    opciones = dict(negritas_con_vineta=r.get('negritas_con_vineta', 'auto'),
                    ladillos_mayusculas=r.get('ladillos_mayusculas', False),
                    ladillos_estilo_word=r.get('ladillos_estilo_word', False),
                    ladillos_numerados=r.get('ladillos_numerados', False),
                    quitar_filiaciones=r.get('quitar_filiaciones', True),
                    capitulo_a_titulo=r.get('capitulo_a_titulo', False),
                    ladillos_sin_numero=r.get('ladillos_sin_numero', False),
                    casos_por_columnas=r.get('casos_por_columnas', False),
                    casos_por_figuras=r.get('casos_por_figuras', False),
                    ladillo1_si_falta=r.get('ladillo1_si_falta', False),
                    partes_en_pagina=r.get('partes_en_pagina', False),
                    pies_video=r.get('pies_video', False),
                    ladillos_mayusculas_negrita=r.get('ladillos_mayusculas_negrita', False),
                    autores_con_coma=r.get('autores_con_coma', False),
                    videoarticulo=r.get('videoarticulo', False),
                    claves_minusculas=r.get('claves_minusculas', False),
                    decimal_ingles=r.get('decimal_ingles', False),
                    enlaces_con_url=r.get('enlaces_con_url', False),
                    sustituciones=r.get('sustituciones', {}),
                    in_memoriam=r.get('in_memoriam', False),
                    noticias=r.get('noticias', False),
                    pie_filiaciones=bool(conf.get('portadilla', {}).get('tabla')))
    if r.get('varios_words') == 'seguidos':
        return words_seguidos(docxs, conf, opciones)
    leidos = []
    for d in docxs:
        doc = Documento(d)
        els, modo = clasificar(doc, **opciones)
        texto = sum(len(e.texto) for e in els if e.papel not in icml.FUERA_DEL_TEXTO)
        leidos.append((texto, d, doc, els, modo))
    leidos.sort(key=lambda x: -x[0])
    if r.get('cabecera'):
        # La cabecera del artículo (título, resumen…) solo en el Word de texto.
        texto, d, doc, _, _ = leidos[0]
        leidos[0] = (texto, d, doc) + clasificar(doc, cabecera=r['cabecera'], **opciones)
    elementos, origen = [], {}
    for k, (_, d, doc, els, _) in enumerate(leidos):
        for e in els:
            if k and e.papel not in icml.FUERA_DEL_TEXTO and e.texto.strip():
                e.dudas.append('Venía en el Word aparte «%s» (no es tabla ni figura): ¿dónde va?' % os.path.basename(d))
            origen[id(e)] = doc
        elementos += els
    return elementos, leidos[0][4], origen, [x[1] for x in leidos]


def _sin_tildes(x):
    return ''.join(c for c in unicodedata.normalize('NFD', x) if unicodedata.category(c) != 'Mn').lower()


def comentarista_de(docx, conf):
    """Nombre completo del comentarista según el nombre del Word («Dra Seijas.docx») y la tabla
    [comentaristas] de la configuración («Seijas» = "Dra. Olga Seijas Leal")."""
    archivo = os.path.splitext(os.path.basename(docx))[0]
    palabras = set(re.findall(r'\w+', _sin_tildes(archivo)))
    for clave, nombre in conf.get('comentaristas', {}).items():
        if set(re.findall(r'\w+', _sin_tildes(clave))) <= palabras:
            return {'archivo': archivo, 'nombre': nombre}
    return {'archivo': archivo, 'nombre': ''}


def words_seguidos(docxs, conf, opciones):
    """Varios Word que van uno detrás de otro, en el orden de sus nombres (los comentaristas de
    «Comentarios a la literatura»): cada uno con su cabecera, sin dudas de «Word aparte»."""
    r = conf.get('reglas', {})
    # Por apellido: sin el tratamiento del principio («Dra Seijas» → «seijas»)
    docxs = sorted(docxs, key=lambda d: re.sub(r'^(dra?|dr)\.?\s+', '', _sin_tildes(os.path.basename(d))))
    elementos, origen, modo = [], {}, 'auto'
    for d in docxs:
        doc = Documento(d)
        els, m = clasificar(doc, cabecera=r.get('cabecera', ''), comentarista=comentarista_de(d, conf), **opciones)
        modo = modo if elementos else m
        for e in els:
            origen[id(e)] = doc
        elementos += els
    return elementos, modo, origen, docxs


def docx_gemelo(doc):
    """El .docx con el mismo nombre que el .doc, en su carpeta (sin contar espacios al final:
    «Artículo    .doc» y «Artículo.docx»)."""
    base = os.path.splitext(os.path.basename(doc))[0].strip()
    carpeta = os.path.dirname(os.path.abspath(doc))
    return next((os.path.join(carpeta, f) for f in sorted(os.listdir(carpeta))
                 if f.lower().endswith('.docx') and not f.startswith(('~$', '.'))
                 and os.path.splitext(f)[0].strip() == base), None)


def convertir_doc(doc, destino_dir):
    """Un .doc (Word 97-2003) pasado a .docx con textutil, de macOS (Word no: se quedaría
    esperando con un diálogo mientras se trabaja en él). textutil escribe los hipervínculos
    como texto («HYPERLINK "mailto:…"»): se quitan."""
    carpeta = os.path.join(destino_dir, 'Word convertido')
    os.makedirs(carpeta, exist_ok=True)
    destino = os.path.join(carpeta, os.path.splitext(os.path.basename(doc))[0] + '.docx')
    r = subprocess.run(['textutil', '-convert', 'docx', '-output', destino, doc], capture_output=True, text=True)
    if r.returncode or not os.path.exists(destino):
        sys.exit('No se pudo convertir %s: %s' % (os.path.basename(doc), r.stderr.strip()))
    with zipfile.ZipFile(destino) as z:
        partes = {n: z.read(n) for n in z.namelist()}
    xml = partes['word/document.xml'].decode('utf-8')
    # Algunos .doc (grandes, con muchas imágenes…) textutil no los entiende y los vuelca como
    # texto: la cabecera binaria del archivo («ÐÏà¡±á» leída como Mac Roman, «–œ‡°±·») al
    # principio y los acentos cambiados («ReuniÛn»).
    texto = ''.join(re.findall(r'<w:t[^>]*>([^<]*)', xml[:200000]))
    if '‡°±' in texto[:2000] or len(re.findall(r'[a-z][ÛÒÌÈ˙·][a-z]', texto)) > 20:
        os.unlink(destino)
        sys.exit('No se puede convertir «%s»: macOS no entiende este .doc y saldría sin formato y con los '
                 'acentos cambiados. Ábrelo en Word, guárdalo como .docx (Archivo > Guardar como > '
                 'Documento de Word .docx) e importa ese.' % os.path.basename(doc))
    xml = re.sub(r'(<w:t[^>]*>)\s*HYPERLINK\s+"[^"]*"(?:\s*\\\w\s*"[^"]*")*\s*(</w:t>)', r'\1\2', xml)
    partes['word/document.xml'] = xml.encode('utf-8')
    with zipfile.ZipFile(destino, 'w', zipfile.ZIP_DEFLATED) as z:
        for n, datos in partes.items():
            z.writestr(n, datos)
    return destino


def carpeta_del_numero(docxs, conf):
    """Revista con [salida] (Acta Estrabológica): el documento va a la carpeta del número en el
    servidor. El número sale de la ruta de los Word (alguna carpeta de encima se llama como
    «numero», p. ej. «ACTA ESTRABOLOGICA 2026 N.2») y la carpeta es <carpeta>/<ese nombre>.
    None si la publicación no lo pide; error si no se encuentra."""
    sal = conf.get('salida', {})
    if not sal.get('carpeta'):
        return None
    d = os.path.dirname(os.path.abspath(docxs[0]))
    while d != os.path.dirname(d):
        if re.fullmatch(sal.get('numero', '.+'), os.path.basename(d), re.I):
            destino = os.path.join(sal['carpeta'], os.path.basename(d))
            if not os.path.isdir(destino):
                sys.exit('No existe la carpeta del número en el servidor: %s' % destino)
            return destino
        d = os.path.dirname(d)
    sys.exit('Los Word no están dentro de la carpeta de un número («%s»): no sé dónde guardar el documento'
             % sal.get('numero', ''))


def apartar_anterior(ruta):
    """Si ya hay un documento con ese nombre (en la carpeta del número), a la Papelera."""
    if not os.path.exists(ruta):
        return
    r = subprocess.run(['osascript', '-e', 'tell application "Finder" to delete (POSIX file %s as alias)' % texto_applescript(ruta)],
                       capture_output=True, text=True)
    if r.returncode:
        sys.exit('Ya existe %s y no lo he podido mandar a la Papelera: %s' % (ruta, r.stderr.strip()))
    print('El documento anterior con ese nombre está en la Papelera: %s' % os.path.basename(ruta))


# Papeles de la cabecera del artículo que van a la tabla de la portadilla ([portadilla] tabla)
CABECERA = ('titulo', 'titulo_ing', 'autores', 'centro', 'comunicacion', 'titulo_resumen', 'resumen',
            'abstract', 'palabras_clave', 'palabras_clave_en')
PARTICULAS = {'de', 'del', 'la', 'las', 'los', 'y', 'i', 'da', 'do', 'dos', 'das', 'van', 'von', 'di', 'el'}


def un_parrafo(els):
    """Las filiaciones en un solo párrafo, separadas por salto de línea forzado (U+2028 en el
    ICML): el estilo del pie de la portadilla lleva filete encima y saldría en cada una. Los datos
    del envío (financiación, conflicto de intereses…) van delante, con una línea en blanco."""
    if len(els) < 2:
        return els
    trozos = []
    for k, e in enumerate(els):
        if k:
            # Tras un dato del envío, línea en blanco (así en 2025 N.2)
            trozos.append(Trozo('\u2028\u2028' if els[k - 1].datos.get('envio') else '\u2028'))
        trozos += e.trozos
    return [Elemento(els[0].papel, trozos, origen=els[0].origen, procedencia=els[0].procedencia,
                     dudas=[d for e in els for d in e.dudas], notas=['filiaciones juntadas con salto de línea forzado'])]


def abreviar_autores(e):
    """Autores de la cornisa, como en la revista: «José Alberto Reche Sainz¹, Federico G. Velez⁵»
    → «J. A. Reche Sainz, F. G. Velez». Nombres de pila = las palabras de delante (las iniciales
    siempre) mientras queden más de dos apellidos posibles (el último con guion cuenta por dos);
    las partículas («de Molina») van con el apellido. Cada nombre va sin cortes (espacios de no separación)."""
    texto = ''.join(t.texto for t in e.trozos if t.pos != 'sup')
    res = []
    for nombre in re.split(r'\s*,\s*|\s+y\s+|\s*;\s*', texto.strip().rstrip('.')):
        pal = nombre.split()
        if not pal:
            continue
        pila = [pal[0]]
        k = 1
        while k < len(pal) - 1:
            resto = [p for p in pal[k:] if p.lower() not in PARTICULAS]
            # El último con guion son los dos apellidos («José Alberto Reche-Sainz» → «J. A.»)
            n_apellidos = len(resto) + (1 if '-' in pal[-1].strip('-') else 0)
            if re.fullmatch(r'[A-ZÁÉÍÓÚÑ]\.(?:-?[A-ZÁÉÍÓÚÑ]\.)?', pal[k]) or n_apellidos > 2:
                pila.append(pal[k])
                k += 1
            else:
                break
        iniciales = ' '.join(p if p.endswith('.') else '-'.join(x[0] + '.' for x in p.split('-')) for p in pila)
        # Dentro de cada nombre, espacios de no separación: la línea solo se parte tras una coma
        # («…, S. Machado,» / «N. Fernandes, P. Lino»), nunca entre la inicial y el apellido.
        res.append('\u00a0'.join(iniciales.split(' ') + pal[k:]))
    return ', '.join(res)


def preparar(docxs, conf, destino_dir, nombre, carpeta_indd=None):
    """carpeta_indd: dónde van el documento y sus imágenes (Enlaces) si no es destino_dir (el
    ICML y el manifiesto se quedan siempre en destino_dir)."""
    os.makedirs(destino_dir, exist_ok=True)
    enlaces = os.path.join(carpeta_indd or destino_dir, 'Enlaces')
    carpeta = os.path.dirname(os.path.abspath(docxs[0]))      # la de los Word originales: figuras
    convertidos = {}
    for k, d in enumerate(docxs):
        gemelo = d.lower().endswith('.doc') and docx_gemelo(d)
        if gemelo:
            print('Hay un .docx con el mismo nombre: se importa ese, no el .doc (%s)' % os.path.basename(gemelo))
            docxs[k] = gemelo
    for d in docxs:
        if d.lower().endswith('.doc'):
            convertidos[convertir_doc(d, destino_dir)] = d
    docxs = [next((c for c, o in convertidos.items() if o == d), d) for d in docxs]
    elementos, modo, origen, docxs = leer_words(docxs, conf)
    # Figuras y tablas con el número del capítulo actual (el de la carpeta: «Capitulo 15»), aunque
    # el Word traiga el de antes; los archivos de imagen se buscan con el número del Word.
    viejo = nuevo = None
    m_cap = re.search(r'\d+', nombre or '')
    if conf.get('reglas', {}).get('renumerar_figuras') and m_cap:
        nuevo = m_cap.group(0)
        viejo = renumerar_referencias(elementos, nuevo)
        if viejo:
            print('Aviso: figuras y tablas: el Word las numera como capítulo ⟪%s⟫; renumeradas como ⟪%s⟫.x' % (viejo, nuevo))
    # Citas de apartados numerados por el autor («apartado 7.3»): el libro numera los ladillos con
    # el capítulo delante (12.7.3)
    if conf.get('reglas', {}).get('ladillos_sin_numero') and m_cap:
        hechos = apartados_con_capitulo(elementos, m_cap.group(0))
        if hechos:
            print('Aviso: citas de apartados con el número del capítulo delante (la maqueta numera así los '
                  'ladillos): %s' % ', '.join('⟪%s⟫' % h for h in hechos))
    for aviso in dudas_de_referencias(elementos, viejo, nuevo):
        print('Aviso: ' + aviso)

    def numero_nuevo(n):
        return nuevo + n[len(viejo):] if viejo and n.startswith(viejo + '.') else n
    gen = icml.Generador(conf)
    por_id = figuras.indice_archivos(carpeta)
    montajes = figuras.montajes(carpeta)
    cache_montajes = os.path.join(destino_dir, 'montajes.json')
    try:
        with open(cache_montajes, encoding='utf-8') as fc:
            montajes_hechos = json.load(fc)
    except (OSError, ValueError):
        montajes_hechos = {}

    def montaje_de(archivos, avisos):
        """Figura compuesta con montaje del autor («5.7 edit.png»): paneles, parte de cada uno,
        recorte y giro (formatear/montaje.py), para componerla igual en InDesign."""
        m = figuras.RE_NUM.match(figuras.id_archivo(os.path.basename(archivos[0])) or '')
        ruta = montajes.get(m.group(0)) if m else None
        if not ruta:
            return None
        clave = '|'.join('%s:%d' % (a, os.path.getmtime(a)) for a in [ruta] + archivos)
        if clave not in montajes_hechos:
            r = montaje.componer(ruta, archivos)
            montajes_hechos[clave] = r if r and r['error'] <= 20 else None
            try:
                with open(cache_montajes, 'w', encoding='utf-8') as fc:
                    json.dump(montajes_hechos, fc, ensure_ascii=False)
            except OSError:
                pass
        r = montajes_hechos[clave]
        nombre = os.path.basename(ruta)
        avisos[:] = [a for a in avisos if '¿compuesta o hay que elegir?' not in a]
        if r is None:
            avisos.append('Figura %s: hay montaje del autor (%s), pero no se ha podido seguir: compuesta en fila'
                          % (m.group(0), nombre))
            return None
        giros = [os.path.basename(archivos[p['parte']]) for p in r['paneles'] if p['giro']]
        avisos.append('Figura %s: compuesta como el montaje del autor (%s)%s' % (
            m.group(0), nombre, ', con %s girada' % ', '.join(giros) if giros else ''))
        return r

    def escribir(nombre_archivo, contenido):
        ruta = os.path.join(destino_dir, nombre_archivo)
        with open(ruta, 'w', encoding='utf-8') as f:
            f.write(contenido)
        return ruta

    def extraer(e, prefijo):
        """Las imágenes incrustadas de un elemento, sacadas de su Word a Enlaces/."""
        os.makedirs(enlaces, exist_ok=True)
        doc, res = origen[id(e)], []
        for k, r in enumerate(e.imagenes):
            if not r:                   # imagen perdida al convertir el .doc
                continue
            ext = os.path.splitext(r)[1] or '.png'
            destino = os.path.join(enlaces, '%s_%d%s' % (prefijo, k + 1, ext))
            while os.path.exists(destino) and destino in usados:      # dos Word con el mismo párrafo
                destino = destino.replace(ext, '_b' + ext)
            usados.add(destino)
            with open(destino, 'wb') as f:
                f.write(doc.imagen(r))
            res.append(destino)
        return res

    usados = set()

    # Archivos sueltos sin «Figura N» en el nombre: se reparten por su nombre entre las figuras
    # sin número y las imágenes sin pie (figuras.por_nombre), cada uno una sola vez.
    # (Sin el PDF del propio Word, que suele venir en la carpeta.)
    propios = [os.path.splitext(os.path.basename(d))[0].strip() for d in docxs]
    libres = [a for a in por_id.get(None, []) if os.path.splitext(a)[0].strip() not in propios]
    # Información Oftalmológica: «image.png», «image001.png» son logos de la firma del correo con
    # el que llegó el Word (el de la agencia, «inese»): no son fotos de la noticia.
    logos_correo = []
    if conf.get('figuras', {}).get('fotos_de_la_carpeta'):
        logos_correo = [a for a in libres if re.fullmatch(r'(?i)image\d*\.(png|jpe?g|gif)', a)]
        libres = [a for a in libres if a not in logos_correo]
        # Las fotos sin número de las subcarpetas también («03-06 Fotos», «07 Premios» de la SOM,
        # 2026): figuras.indice_archivos solo toma de ellas las numeradas. Las de originales, no.
        for sub in sorted(x for x in os.listdir(carpeta) if not x.startswith('.') and os.path.isdir(os.path.join(carpeta, x))
                          and not figuras.RE_ORIGINALES.search(x)):
            libres += [os.path.join(sub, f) for f in figuras.archivos_imagen(os.path.join(carpeta, sub))
                       if figuras.id_archivo(f, solo_numero=False) is None]

    def texto_vecino(k, paso):
        """El párrafo de texto anterior (paso -1) o siguiente (+1) al elemento k."""
        k += paso
        while 0 <= k < len(elementos):
            if elementos[k].papel not in icml.FUERA_DEL_TEXTO and elementos[k].texto.strip():
                return elementos[k].texto.strip()
            k += paso
        return ''

    def misma_en_carpeta(ruta):
        """El archivo suelto de la carpeta idéntico (byte a byte) a una imagen sacada del Word."""
        import hashlib
        def md5(r):
            with open(r, 'rb') as fh:
                return hashlib.md5(fh.read()).hexdigest()
        h = md5(ruta)
        return next((x for x in libres if os.path.getsize(os.path.join(carpeta, x)) == os.path.getsize(ruta)
                     and md5(os.path.join(carpeta, x)) == h), None)

    def foto_numerada(n, rotulo):
        """Pie «Fotografía 3. …» (Información Oftalmológica): la foto de la carpeta con ese número
        en el nombre («Fotografía 3.jpg»); si hay varias, la que lleva la palabra del pie."""
        def plano(x):
            return unicodedata.normalize('NFKD', x).encode('ascii', 'ignore').decode().lower()
        cand = [a for a in libres if re.search(r'(?i)\.(jpe?g|png|tiff?|psd|pdf|webp)$', a)
                and re.search(r'(?<!\d)0*%d(?!\d)' % n, os.path.splitext(a)[0])]
        if len(cand) > 1 and rotulo:
            r = plano(rotulo)[:4]
            cand = [a for a in cand if r in plano(a)] or cand
        if not cand:
            return [], []
        # Foto compuesta: «Foto 6a», «Foto 6b»… (mismo nombre salvo la letra final) → todas, en orden
        bases = {re.sub(r'(?i)(?<=\d)\s*[a-h]$', '', os.path.splitext(x)[0]).strip().lower() for x in cand}
        if len(cand) > 1 and len(bases) == 1:
            elegidas = sorted(cand)
        else:
            elegidas = [sorted(cand)[0]]
        for a in elegidas:
            libres.remove(a)
        aviso = 'Foto elegida por el número del pie (%s): compruébala' % ', '.join(elegidas)
        if len(elegidas) > 1:
            aviso = 'Foto compuesta elegida por el número del pie (%s): compruébala' % ', '.join(elegidas)
        elif len(cand) > 1:
            aviso += '; había otras con el mismo número (%s)' % ', '.join(x for x in sorted(cand) if x != elegidas[0])
        return [os.path.join(carpeta, a) for a in elegidas], [aviso]

    def por_nombre(textos):
        archivos, empate = figuras.por_nombre(libres, textos)
        for a in archivos:
            libres.remove(a)
        if not archivos:
            return [], []
        aviso = 'Archivo elegido por su nombre (%s): compruébalo' % ', '.join(archivos)
        if empate:
            aviso += '; había otros con la misma coincidencia'
        return [os.path.join(carpeta, a) for a in archivos], [aviso]
    # [portadilla] tabla = true (Acta Estrabológica): la cabecera del artículo (sección, títulos,
    # autores, resumen…) no va al principio del texto sino en la tabla de la portadilla de la
    # maqueta; las filiaciones numeradas, en el pie de la portadilla; y la cornisa, con los autores
    # abreviados y el título.
    # Avisos del clasificador (lo que ha cambiado del Word: «Aviso: …» en la salida)
    avisos_texto = [a for e in elementos for a in e.datos.get('avisos', [])]
    if logos_correo:
        avisos_texto.append('sin usar %s: parece el logo de la firma del correo, no una foto' % ', '.join(logos_correo))
    portadilla = None
    if conf.get('portadilla', {}).get('tabla'):
        cab = [e for e in elementos if e.papel in CABECERA]
        fil = [e for e in elementos if e.papel == 'filiacion']
        if cab:
            elementos = [e for e in elementos if e.papel not in CABECERA and e.papel != 'filiacion']
            nombre_sec = conf['portadilla'].get('seccion') or conf.get('nombre', '')
            sec = [Elemento('seccion_portadilla', [Trozo(nombre_sec)])] if nombre_sec else []
            tit = next((e for e in cab if e.papel == 'titulo'), None)
            aut = next((e for e in cab if e.papel == 'autores'), None)
            portadilla = {
                'icml': escribir('portadilla.icml', gen.historia(sec + cab)),
                'filiacion': escribir('filiacion.icml', gen.historia(un_parrafo(fil))) if fil else '',
                # [portadilla] cornisa: texto fijo en lugar de los autores («Foro de casos clínicos»)
                'cornisa': {'autores': conf['portadilla'].get('cornisa') or (abreviar_autores(aut) if aut else ''),
                            # el «Título abreviado» del autor, si lo manda; si no, el título
                            'titulo': (tit.datos.get('titulo_corto') or tit.texto.strip()) if tit else ''},
                # [portadilla] una_caja: las columnas de la portadilla, una sola caja con sus columnas
                'una_caja': bool(conf['portadilla'].get('una_caja')),
                # [portadilla] filete: grosor (pt) del filete negro bajo la cabecera (borde de abajo de la tabla)
                'filete': float(conf['portadilla'].get('filete') or 0),
            }
    # In memoriam: la banda «IN MEMORIAM: DR. …» no va en el texto sino en los marcos «banda» de la
    # maqueta (en la maestra, arriba de cada página: Información Oftalmológica).
    b = next((e for e in elementos if e.datos.get('banda')), None)
    banda = b.texto.strip() if b else ''
    if b:
        elementos = [e for e in elementos if e is not b]
    historia = escribir('historia.icml', gen.historia(elementos))

    cap = next((e for e in elementos if e.papel == 'capitulo'), None)
    autores = next((e for e in elementos if e.papel == 'autores'), None)

    # Figuras: cada pie con sus archivos (los pies partidos en dos párrafos se juntan).
    lista_fig, ultimo = [], None
    for k, e in enumerate(elementos):
        if e.papel != 'pie_figura':
            continue
        if 'figuras' not in e.datos and not e.datos.get('sin_numero') and ultimo is not None:
            ultimo['extra'].append(e)
            continue
        ultimo = {'pie': e, 'extra': [], 'k': k}
        lista_fig.append(ultimo)
    salida_fig = []
    # [figuras] citas_por_pie (Información Oftalmológica): dónde se cita cada foto, por su pie
    citar = conf.get('figuras', {}).get('citas_por_pie')
    CABECERA_NOT = ('antetitulo', 'titulo', 'entradilla')
    cuerpo_txt = '\n'.join(x.texto for x in elementos if x.papel not in ('pie_figura', 'imagen', 'autor_noticia') + CABECERA_NOT
                           and x.texto.strip()) if citar else ''
    cabecera_txt = ' '.join(x.texto for x in elementos if x.papel in CABECERA_NOT) if citar else ''
    for n, f in enumerate(lista_fig):
        e, ids = f['pie'], f['pie'].datos.get('figuras', [])
        archivos, avisos = [], []
        if not ids:
            # Pie sin número: el archivo suelto por el nombre (en el pie o, si no, en el texto de
            # alrededor de la imagen).
            pie_entero = ' '.join([e.texto] + [x.texto for x in f['extra']])
            # El archivo que dice el Word para este pie («Foto 1 (…): Foto_1_….jpg», In memoriam)
            archivos, avisos = por_nombre([e.datos['archivo']]) if e.datos.get('archivo') else ([], [])
            if not archivos and e.datos.get('numero_foto'):
                archivos, avisos = foto_numerada(e.datos['numero_foto'], e.datos.get('rotulo_foto', ''))
            if not archivos:
                archivos, avisos = por_nombre([pie_entero, texto_vecino(f['k'] - 1, -1), texto_vecino(f['k'], 1)])
        for fid in ids:
            encontrados, aviso = figuras.buscar_archivos(fid, e.texto, por_id)
            archivos += [os.path.join(carpeta, a) for a in encontrados if os.path.join(carpeta, a) not in archivos]
            if aviso and encontrados:
                avisos.append('Figura %s: %s' % (fid, aviso))
        # Figura compuesta: de izquierda a derecha («izq» antes que «dcha»; si no, A, B…).
        archivos.sort(key=lambda a: (0 if re.search(r'izq', a, re.I) else 1 if re.search(r'dch|der', a, re.I) else 0, a))
        if not archivos:
            # Imagen incrustada junto al pie (delante o detrás).
            vecinas = [x for x in elementos[max(f['k'] - 1, 0):f['k'] + 2] if x.papel == 'imagen']
            if vecinas:
                archivos = extraer(vecinas[0], 'figura_%s' % (ids[0] if ids else 'p%d' % e.origen))
            iguales = [misma_en_carpeta(a) for a in archivos]
            if archivos and all(iguales):
                # La misma imagen está suelta en la carpeta (fotos sacadas de un PowerPoint): esa
                for x in iguales:
                    libres.remove(x)
                archivos = [os.path.join(carpeta, x) for x in iguales]
                avisos.append('Imagen del Word = %s de la carpeta: se usa el archivo' % ', '.join(iguales))
            elif archivos:
                avisos.append('Sin archivo suelto: imagen sacada del Word (puede tener poca resolución)')
            else:
                avisos.append('No se ha encontrado ninguna imagen para esta figura')
        compuesta = montaje_de(archivos, avisos) if len(archivos) > 1 else None
        pie = e
        if f['extra']:
            from dataclasses import replace
            trozos = list(e.trozos)
            for x in f['extra']:
                trozos += [replace(x.trozos[0], texto=' ')] + list(x.trozos)
            pie = replace(e, trozos=trozos)
        salida_fig.append({
            # Número de la figura para buscar su cita con GREP en InDesign («16.10» → «16\.10»)
            'buscar': numero_nuevo(re.match(r'\d+(?:\.\d+)*', ids[0]).group(0)).replace('.', '\\.') if ids else '',
            # Sin número no hay cita «Figura N»: va a la página del párrafo de antes de la imagen
            # (con número, también, si su cita no está en el texto: el Foro de Acta las numera por orden).
            'buscar_texto': texto_vecino(f['k'] - 1, -1)[:40],
            'nombre': 'Figura ' + ', '.join(numero_nuevo(i) for i in ids) if ids else 'Figura sin número (párrafo %d)' % e.origen,
            'archivos': archivos,
            'montaje': compuesta,
            'pie': escribir('figura_%02d.icml' % (n + 1), gen.pie_figura(pie)),
            'avisos': avisos + e.dudas,
            'citas': citas_fotos.citas(' '.join([e.texto] + [x.texto for x in f['extra']]), cuerpo_txt, cabecera_txt)
                     if citar else [],
        })

    # Imágenes incrustadas sin pie (p. ej. un algoritmo dentro del texto).
    sueltas = []
    for k, e in enumerate(elementos):
        if e.papel != 'imagen':
            continue
        # Varias imágenes seguidas antes (o después) de un pie son partes de la misma figura
        # («[IMG] [IMG] Figura 14.5: …», SEG cap. 13): se mira lo que hay al final de la serie
        i, j = k, k
        while i > 0 and elementos[i - 1].papel == 'imagen':
            i -= 1
        while j + 1 < len(elementos) and elementos[j + 1].papel == 'imagen':
            j += 1
        vecinos = [x.papel for x in elementos[max(i - 1, 0):j + 2] if x.papel != 'imagen']
        if 'pie_figura' in vecinos or 'etiqueta_imagen' in vecinos:
            continue
        siguiente = next((x for x in elementos[k + 1:] if x.texto.strip() and x.papel not in icml.FUERA_DEL_TEXTO), None)
        avisos = ['Imagen del Word sin pie (párrafo %d)' % e.origen]
        archivos, aviso = por_nombre([texto_vecino(k, -1), texto_vecino(k, 1)])
        avisos += aviso
        if not archivos:
            archivos = extraer(e, 'imagen_parrafo_%d' % e.origen)
            if libres:
                avisos.append('Archivos de la carpeta sin usar: ' + ', '.join(libres))
        if not archivos:
            print('Aviso: imagen del Word perdida al convertir el .doc y sin archivo suelto (párrafo %d): no se ha colocado' % e.origen)
            continue
        sueltas.append({
            'archivos': archivos,
            'buscar_texto': siguiente.texto.strip()[:40] if siguiente else '',
            'avisos': avisos,
        })

    # [figuras] fotos_de_la_carpeta = true (Información Oftalmológica): las fotos de la carpeta que
    # no se han usado van también a la mesa, para colocarlas a mano. Si su nombre lleva el
    # apellido de quien firma una colaboración («FOTO EN EL OBITUARIO DE J. GARCIA SANCHEZ»),
    # junto a esa firma; si no, en la última página.
    if conf.get('figuras', {}).get('fotos_de_la_carpeta'):
        def sin_tildes(x):
            return unicodedata.normalize('NFKD', x).encode('ascii', 'ignore').decode().lower()
        firmas = [e.texto.strip() for e in elementos if e.papel == 'autores' and e.texto.strip()]
        import hashlib

        def huella(r):
            with open(r, 'rb') as fh:
                return hashlib.md5(fh.read()).hexdigest()
        # La misma foto con dos nombres («Fotografía 1.jpg» y «Curso … 1.jpg»): una sola vez
        usadas = set()
        for x in [r for f in salida_fig for r in f['archivos']] + [r for su in sueltas for r in su['archivos']]:
            try:
                usadas.add(huella(x))
            except OSError:
                pass
        for a in sorted(libres):
            if not re.search(r'(?i)\.(jpe?g|png|tiff?|psd|pdf)$', a):
                continue
            h = huella(os.path.join(carpeta, a))
            if h in usadas:
                print('Aviso: sin usar «%s»: es la misma foto que otra de la carpeta' % a)
                continue
            usadas.add(h)
            nombre_foto = sin_tildes(os.path.splitext(a)[0])
            firma = next((f for f in firmas
                          if sum(1 for w in re.findall(r'[a-z]{4,}', sin_tildes(f)) if w not in ('prof', 'dres', 'dras') and w in nombre_foto) >= 2), '')
            # Un nombre que describe la foto («La Dra. Victoria de Rojas, en un momento de su
            # Conferencia.jpg», SOM 2026) hace de pie provisional, y con él se buscan sus citas
            # ([figuras] citas_por_pie); «IMG_1234», «DSC0042», no
            pie_nombre = unicodedata.normalize('NFC', os.path.splitext(os.path.basename(a))[0]).strip()
            resto = re.sub(r'(?i)^(?:fotograf[ií]a|foto|imagen|image|img|dscn?|dji|pxl|msg)[\s_.-]*\d*[\s_.-]*', '', pie_nombre)
            if not re.search(r'[A-Za-zÁÉÍÓÚÑáéíóúñü]{4,}', resto):
                pie_nombre = ''
            cit = citas_fotos.citas(pie_nombre, cuerpo_txt, cabecera_txt) if citar and pie_nombre else []
            sueltas.append({
                'archivos': [os.path.join(carpeta, a)],
                'buscar_texto': firma[:40],
                'pie_texto': pie_nombre,
                'citas': cit,
                'avisos': ['Foto de la carpeta sin pie en el Word: colócala a mano' +
                           (' (por su nombre, de la colaboración que firma «%s»)' % firma if firma else '') +
                           (' · pie provisional: el nombre del archivo' if pie_nombre else '') +
                           (' · su cita en el texto, con la condición del pie' if cit else '')],
            })
        libres[:] = []

    # Tablas: título + tabla + notas.
    salida_tab = []
    for k, e in enumerate(elementos):
        if e.papel != 'tabla':
            continue
        titulo = elementos[k - 1] if k and elementos[k - 1].papel == 'titulo_tabla' else None
        pies = []
        for x in elementos[k + 1:]:
            if x.papel != 'pie_tabla':
                break
            pies.append(x)
        numero = titulo.datos.get('numero') if titulo else None
        salida_tab.append({
            'buscar': (numero or '').replace('.', '\\.'),      # para el GREP: «16.1» → «16\.1»
            'nombre': 'Tabla %s' % (numero or '(sin título)'),
            'icml': escribir('tabla_%02d.icml' % (len(salida_tab) + 1),
                             gen.tabla(titulo, e.tabla, pies, conf['tabla']['ancho'])),
            'avisos': [] if titulo else ['Tabla sin título en el Word'],
            'titulo': titulo is not None,       # en la primera fila de la tabla (celda_titulo)
        })

    # Motivo de cada duda, para la ventana «Recorrer marcas» de InDesign.
    marca_fig = icml.condicion('figura').replace('-', ' ')
    marcas = list(gen.registro)
    for f in salida_fig:
        if f['avisos']:
            marcas.append({'condicion': marca_fig, 'texto': f['nombre'], 'motivo': ' · '.join(f['avisos'])})
    for t in salida_tab:
        if t['avisos']:
            marcas.append({'condicion': marca_fig, 'texto': t['nombre'], 'motivo': ' · '.join(t['avisos'])})
    for su in sueltas:
        marcas.append({'condicion': marca_fig, 'texto': 'Imagen sin pie', 'motivo': ' · '.join(su['avisos'])})
    os.makedirs(os.path.join(AQUI, 'informes'), exist_ok=True)
    with open(os.path.join(AQUI, 'informes', nombre + '-marcas.json'), 'w', encoding='utf-8') as f:
        json.dump({'documento': nombre + '.indd', 'marcas': marcas}, f, ensure_ascii=False, indent=1)

    nombre_indd = os.path.join(carpeta_indd or destino_dir, nombre + '.indd')
    # Información Oftalmológica: color del artículo (no en los In memoriam, que van en negro)
    color = color_articulo(conf, carpeta) if conf.get('color_articulo') and not banda else None
    # [fondo] (Información Oftalmológica, usuario 2026-12-19): la noticia a 2 columnas sobre un
    # fondo del color del artículo (tinte) con filete del mismo color; lo pide la app (--fondo) o
    # el Word («FONDO DE COLOR»)
    fondo = None
    if conf.get('_fondo') or any(e.datos.get('fondo') for e in elementos):
        if not conf.get('fondo') or not conf.get('columnas', {}).get('separadas'):
            avisos_texto.append('fondo de color: esta publicación no lo tiene configurado ([fondo] y columnas separadas): maquetación normal')
        else:
            fondo = dict(conf['fondo'], muestra=color or conf['fondo'].get('muestra', ''))
            if not fondo['muestra']:
                avisos_texto.append('fondo de color: no hay color del artículo ni muestra en [fondo]: maquetación normal')
                fondo = None
    # [cuadros] (Información Oftalmológica, usuario 2026-12-21): cada «CUADRO n» del Word, en su
    # caja en la mesa, con el color del artículo
    cuadros = None
    if any(e.datos.get('cuadro') for e in elementos):
        if not conf.get('cuadros'):
            avisos_texto.append('cuadros: esta publicación no tiene [cuadros]: se quedan en el texto')
        else:
            cuadros = dict(conf['cuadros'], muestra=color or conf['cuadros'].get('muestra', ''),
                           titulo=conf['parrafo'].get('cuadro_titulo', ''),
                           estilos=[conf['parrafo'].get(k, '') for k in ('cuadro_titulo', 'cuadro_rotulo', 'cuadro_texto')])
    # Hipervínculos del Word del autor: se crean en InDesign (icml.Generador.enlace); se avisa de
    # cuántos hay y de los que no han llegado a la maqueta (el texto se quitó o se movió).
    en_word = set()
    for d in docxs:
        en_word |= direcciones_de_enlaces(convertidos.get(d, d))
    creados = {u for _, u in gen.enlaces}
    if en_word or creados:
        avisos_texto.append('hipervínculos del Word: %d %s, creados en InDesign%s' % (
            len(en_word), 'dirección' if len(en_word) == 1 else 'direcciones', ' (estilo «%s»)' % conf['caracter']['hipervinculo']
            if conf['caracter'].get('hipervinculo') else ''))
    for u in sorted(en_word - creados):
        avisos_texto.append('hipervínculo del Word sin crear en InDesign (ponlo a mano): %s' % u)
    manifiesto = {
        'maqueta': os.path.join(AQUI, conf['maqueta']),
        'destino': nombre_indd,
        'historia': historia,
        'banda': banda,
        'abarcan': list(conf.get('columnas', {}).get('abarcan', [])),
        'columnas_separadas': bool(conf.get('columnas', {}).get('separadas')),
        # [sumario] caja: el párrafo «SUMARIO» del Word sale de la columna y va dentro de la caja
        # de la Biblioteca (comillas y filetes), copiada en la mesa de la maqueta con esa etiqueta
        # (Información Oftalmológica, usuario 2026-12-19)
        # [ofertas]: las ofertas de empleo, cada una en su caja en la mesa (Información Oftalmológica)
        'ofertas': dict(conf['ofertas'], titulo=conf['parrafo'].get('oferta_titulo', ''),
                        estilos=[conf['parrafo'].get(k, '') for k in ('oferta_titulo', 'oferta_texto', 'oferta_rotulo', 'oferta_guion')])
                   if conf.get('ofertas') else None,
        'sumario_caja': {'etiqueta': conf['sumario']['caja'], 'estilo': conf['parrafo'].get('sumario', '')}
                        if conf.get('sumario', {}).get('caja') else None,
        'fondo': fondo,
        'cuadros': cuadros,
        'por_paginas': bool(conf.get('paginas', {}).get('por_paginas')),
        # Publicaciones por páginas: las páginas que da el planillo, del nombre de la carpeta del
        # Word («08-10 Canarias Oftalmologia» → 3; «17 Jornada…» → 1). La galerada lleva al menos
        # esas, aunque el texto ocupe menos (el resto, para las fotos) (usuario 2026-12-18).
        'paginas_planillo': paginas_planillo(carpeta) if conf.get('paginas', {}).get('por_paginas') else 0,
        'filete_columnas': {'grosor': float(conf.get('columnas', {}).get('filete', 0) or 0),
                            'color': color or conf.get('columnas', {}).get('color_filete', 'Black')},
        # Color del artículo en el título y la capitular del primer párrafo (y el filete, arriba)
        'color_articulo': {'muestra': color, 'titulo': conf['parrafo'].get('capitulo_titulo', ''),
                           'capitular': conf['parrafo'].get('primer_texto', '')} if color else None,
        'capitulo': {
            'numero': cap.datos['numero'] if cap else '',
            'titulo': cap.datos['titulo'] if cap else '',
            'autores': autores.texto.strip() if autores else '',
            # Número de capítulo del documento (lo usan los ladillos «^H.^#»: la maqueta base
            # trae el de su capítulo de muestra). Solo si se renumera con el de la carpeta (SEG).
            'numero_documento': nuevo or '',
        },
        'figura': conf['figuras'],
        'tabla': {k: conf['tabla'].get(k, '') for k in ('ancho', 'estilo', 'celda_titulo', 'celda_cabecera', 'celda', 'celda_pie')},
        'figuras': salida_fig,
        'tablas': salida_tab,
        'sueltas': sueltas,
        'dudas_en_texto': gen.n_dudas,
        'condicion_figuras': icml.condicion('figura'),
        'notas': gen.con_notas,
        'modo': modo,
        'words': [convertidos.get(d, d) for d in docxs],
        'convertidos': list(convertidos.values()),
        'avisos': avisos_texto,
        'seccion': conf.get('seccion', ''),     # sección de la publicación ([secciones.<clave>])
    }
    if portadilla:
        manifiesto['portadilla'] = portadilla
    if conf.get('video'):
        manifiesto['video'] = dict(conf['video'])     # videoartículo: rótulo y marco del fotograma
        # La dirección del vídeo (en el número, hipervínculo en toda la imagen, como 2026 N.1)
        url, archivo = videoarticulo.enlace(carpeta)
        if url:
            manifiesto['video']['enlace'] = url
            avisos_texto.append('vídeo: hipervínculo de la imagen a %s (de «%s»)' % (url, archivo))
        else:
            avisos_texto.append('vídeo: no hay enlace del vídeo en la carpeta del Word (.rtf/.txt con la dirección): '
                                'la imagen va sin hipervínculo')
    # Cabecera de la sección con la lista de los comentaristas («Panelistas: …»)
    panel = conf.get('comentarios', {}).get('panelistas')
    if panel:
        nombres = [c['nombre'] or c['archivo'] for c in (comentarista_de(d, conf) for d in docxs)]
        manifiesto['panelistas'] = {'estilo': panel, 'nombres': nombres}
    ruta = escribir('manifiesto.json', json.dumps(manifiesto, ensure_ascii=False, indent=1))
    return ruta, manifiesto


def texto_applescript(x):
    """Cadena de AppleScript entre comillas. No json.dumps: escribe «í» como \\u00ed, que
    AppleScript no entiende (error -2741 con capítulos como «4.1 Trabeculectomía…»)."""
    return '"%s"' % str(x).replace('\\', '\\\\').replace('"', '\\"')


def lanzar_indesign(manifiesto):
    jsx = os.path.join(AQUI, 'jsx', 'importar.jsx')
    script = ('with timeout of 1800 seconds\n'
              'tell application id "com.adobe.InDesign" to do script (POSIX file %s) '
              'language javascript with arguments {%s}\nend timeout') % (
                  texto_applescript(jsx), texto_applescript(manifiesto))
    r = subprocess.run(['osascript', '-e', script], capture_output=True, text=True)
    return (r.stdout + r.stderr).replace('\r', '\n').strip()


def resaltar(documento, conf):
    """Resalta las palabras de [resaltar] de la publicación (Tabla, Figura…) en un documento abierto."""
    r = conf.get('resaltar', {})
    if not r.get('palabras'):
        return ''
    jsx = os.path.join(AQUI, 'jsx', 'resaltar_palabras.jsx')
    script = ('with timeout of 600 seconds\n'
              'tell application id "com.adobe.InDesign" to do script (POSIX file "%s") '
              'language javascript with arguments {"%s", "%s", "%s", "%s"}\nend timeout') % tuple(
                  x.replace('\\', '\\\\').replace('"', '\\"')
                  for x in (jsx, '|'.join(r['palabras']), documento, r.get('condicion', 'Risk word'),
                            r.get('color', 'GREEN')))
    res = subprocess.run(['osascript', '-e', script], capture_output=True, text=True)
    return (res.stdout + res.stderr).replace('\r', '\n').strip()


def cabecera(documento, conf):
    """Cabecera de la portadilla desde la Biblioteca de la publicación ([portadilla]), con el
    título y los autores del capítulo (jsx/colocar_cabecera.jsx)."""
    p = conf.get('portadilla', {})
    if not p.get('biblioteca'):
        return ''
    datos = {'biblioteca': p['biblioteca'], 'elemento': p.get('elemento', 'Cabecera'), 'y': p.get('y', 20),
             'texto_desde': p.get('texto_desde', 0),
             'estilos': {'titulo': conf['parrafo'].get('capitulo_titulo', ''), 'autores': conf['parrafo'].get('autores', ''),
                         'caracter_titulo': p.get('estilo_caracter_titulo', '')}}
    with tempfile.NamedTemporaryFile('w', suffix='.json', delete=False, encoding='utf-8') as f:
        json.dump(datos, f, ensure_ascii=False)
    jsx = os.path.join(AQUI, 'jsx', 'colocar_cabecera.jsx')
    script = ('with timeout of 600 seconds\n'
              'tell application id "com.adobe.InDesign" to do script (POSIX file "%s") '
              'language javascript with arguments {"%s", "%s"}\nend timeout') % tuple(
                  x.replace('\\', '\\\\').replace('"', '\\"') for x in (jsx, documento, f.name))
    res = subprocess.run(['osascript', '-e', script], capture_output=True, text=True)
    os.unlink(f.name)
    return (res.stdout + res.stderr).replace('\r', '\n').strip()


def _lab(cmyk):
    """CMYK (0-100) → Lab aproximado (sin perfil), para comparar colores."""
    c, m, y, k = [v / 100 for v in cmyk]
    rgb = [(1 - c) * (1 - k), (1 - m) * (1 - k), (1 - y) * (1 - k)]
    lin = [((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in rgb]
    X = (0.4124 * lin[0] + 0.3576 * lin[1] + 0.1805 * lin[2]) / 0.95047
    Y = 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]
    Z = (0.0193 * lin[0] + 0.1192 * lin[1] + 0.9505 * lin[2]) / 1.08883
    f = lambda t: t ** (1 / 3) if t > 0.008856 else 7.787 * t + 16 / 116
    return (116 * f(Y) - 16, 500 * (f(X) - f(Y)), 200 * (f(Y) - f(Z)))


def _distancia_color(a, b):
    return sum((x - y) ** 2 for x, y in zip(_lab(a), _lab(b))) ** .5


def color_articulo(conf, carpeta):
    """Color del artículo ([color_articulo], Información Oftalmológica): no igual ni parecido a los
    de las páginas cercanas del número y, entre los que valen, uno de los menos usados (rotan), al
    azar. Se apunta en el registro de la carpeta del número; si la página ya tiene color, se repite."""
    import random
    ca = conf.get('color_articulo') or {}
    muestras = ca.get('muestras') or {}
    if not muestras:
        return None
    nombre = os.path.basename(os.path.normpath(carpeta))
    m = re.match(r'\s*(\d{1,3})(?:\s*-\s*(\d{1,3}))?(?!\d)', nombre)
    # carpeta del número: «06-NOVIEMBRE-DICIEMBRE 2026», por encima de la del Word
    numero, c = None, os.path.abspath(carpeta)
    while os.path.dirname(c) != c:
        if re.match(r'^\d{1,2}-\D+\d{4}$', os.path.basename(c)):
            numero = c
            break
        c = os.path.dirname(c)
    registro = os.path.join(numero, ca.get('registro', 'Colores.json')) if numero and m else None
    datos = {}
    if registro and os.path.exists(registro):
        try:
            with open(registro, encoding='utf-8') as f:
                datos = json.load(f)
        except (OSError, ValueError) as e:
            print('Aviso: no he podido leer el registro de colores (%s): %s' % (os.path.basename(registro), e))
            datos = {}
    if m:
        a = int(m.group(1)); b = int(m.group(2) or a)
        clave = '%02d' % a
        if clave in datos and datos[clave].get('color') in muestras:
            print('Color del artículo: %s (el que ya tenía la página %s en el registro)' % (datos[clave]['color'], clave))
            return datos[clave]['color']
    else:
        a = b = None
    cerca, parecido = ca.get('cerca', 4), ca.get('parecido', 35)
    vecinos = [v for k, v in datos.items() if a is not None and k != '%02d' % a and v.get('cmyk')
               and v.get('desde', 0) - b <= cerca and a - v.get('hasta', 0) <= cerca]
    usos = {n: sum(1 for v in datos.values() if v.get('color') == n) for n in muestras}
    validos = [n for n, cmyk in muestras.items()
               if all(_distancia_color(cmyk, v['cmyk']) >= parecido for v in vecinos)]
    if validos:
        menos = min(usos[n] for n in validos)
        elegido = random.choice([n for n in validos if usos[n] == menos])
    else:       # ninguno lo bastante distinto: el más alejado de los vecinos
        elegido = max(muestras, key=lambda n: min(_distancia_color(muestras[n], v['cmyk']) for v in vecinos))
        print('Aviso: todos los colores se parecen a alguno de las páginas cercanas: %s, el más distinto' % elegido)
    if registro:
        datos['%02d' % a] = {'color': elegido, 'cmyk': muestras[elegido], 'desde': a, 'hasta': b,
                             'tema': re.sub(r'^\s*\d+(\s*-\s*\d+)?\s*', '', nombre)}
        try:
            with open(registro, 'w', encoding='utf-8') as f:
                # una página por línea, para corregirlo a mano si hace falta
                f.write('{\n' + ',\n'.join(' %s: %s' % (json.dumps(k), json.dumps(v, ensure_ascii=False))
                                             for k, v in sorted(datos.items())) + '\n}\n')
        except OSError as e:
            print('Aviso: no he podido guardar el registro de colores: %s' % e)
    print('Color del artículo: %s%s' % (elegido, ' (páginas cercanas: %s)' % ', '.join(
        '%s %s' % (k, v['color']) for k, v in sorted(datos.items()) if v in vecinos) if vecinos else ''))
    return elegido


def paginas_planillo(carpeta):
    """«08-10 Canarias Oftalmologia» → 3, «17 Jornada Refraccion» → 1; sin número delante, 0."""
    m = re.match(r'\s*(\d{1,3})(?:\s*-\s*(\d{1,3}))?(?!\d)', os.path.basename(os.path.normpath(carpeta)))
    if not m:
        return 0
    a, b = int(m.group(1)), int(m.group(2) or m.group(1))
    return b - a + 1 if 0 < b - a + 1 <= 16 else 0


def direcciones_de_enlaces(ruta):
    """Direcciones externas (http, https, mailto) de los hipervínculos de un .docx: los w:hyperlink
    del cuerpo, las notas y los cuadros de texto, y los campos HYPERLINK."""
    from formatear.docx import _url_de_campo
    res = set()
    try:
        z = zipfile.ZipFile(ruta)
    except (OSError, zipfile.BadZipFile):
        return res
    with z:
        for nombre in z.namelist():
            if not re.match(r'word/(document|footnotes|endnotes)\.xml$', nombre):
                continue
            xml = z.read(nombre).decode('utf-8', 'replace')
            rels_n = 'word/_rels/%s.rels' % nombre.split('/')[-1]
            rels = {}
            if rels_n in z.namelist():
                for m in re.finditer(r'<Relationship [^>]*>', z.read(rels_n).decode('utf-8', 'replace')):
                    i, t = re.search(r'Id="([^"]+)"', m.group(0)), re.search(r'Target="([^"]+)"', m.group(0))
                    if i and t:
                        rels[i.group(1)] = html.unescape(t.group(1))
            for m in re.finditer(r'<w:hyperlink [^>]*r:id="([^"]+)"', xml):
                res.add(rels.get(m.group(1), ''))
            for m in re.finditer(r'w:instr="([^"]*)"', xml):
                res.add(_url_de_campo(html.unescape(m.group(1))))
            instr = ''.join(re.findall(r'<w:instrText[^>]*>([^<]*)</w:instrText>', xml))
            for m in re.finditer(r'HYPERLINK\s+"[^"]+"', html.unescape(instr)):
                res.add(_url_de_campo(m.group(0)))
    return {u for u in res if u.startswith(('http://', 'https://', 'mailto:'))}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('rutas', nargs='+', help='carpeta del capítulo (con un solo Word) o los Word (.docx o .doc) del capítulo')
    ap.add_argument('--publicacion', default=os.path.join(AQUI, 'publicaciones', 'maqueta-base.toml'))
    ap.add_argument('--salida', default=os.path.join(AQUI, 'salida'))
    ap.add_argument('--solo-preparar', action='store_true', help='genera los ICML sin abrir InDesign')
    ap.add_argument('--seccion', default='', help='sección de la publicación, si tiene ([secciones.<clave>])')
    ap.add_argument('--fondo', action='store_true', help='la noticia sobre fondo de color ([fondo]; también con «FONDO DE COLOR» en el Word)')
    args = ap.parse_args()

    conf = publicacion.cargar(args.publicacion, args.seccion)
    conf['_fondo'] = args.fondo
    if len(args.rutas) == 1 and os.path.isdir(args.rutas[0]):
        carpeta = args.rutas[0]
        docs = sorted(d for d in glob.glob(os.path.join(carpeta, '*.doc')) + glob.glob(os.path.join(carpeta, '*.docx'))
                      if not os.path.basename(d).startswith('~$'))
        docs = [d for d in docs if not (d.lower().endswith('.doc') and docx_gemelo(d))]   # mejor el .docx
        seguidos = conf.get('reglas', {}).get('varios_words') == 'seguidos'
        if not docs or len(docs) != 1 and not seguidos:
            sys.exit('En %s hay %d Word: elige cuáles importar (%s)' % (
                carpeta, len(docs), ', '.join(os.path.basename(d) for d in docs)))
    else:
        docs = args.rutas
        carpetas = {os.path.dirname(os.path.abspath(d)) for d in docs}
        if len(carpetas) != 1:
            sys.exit('Los Word de un capítulo tienen que estar en la misma carpeta')
        carpeta = carpetas.pop()
    nombre = os.path.basename(os.path.normpath(carpeta))
    numero = carpeta_del_numero(docs, conf)
    if numero and not args.solo_preparar:
        apartar_anterior(os.path.join(numero, nombre + '.indd'))
    ruta, m = preparar(docs, conf, os.path.join(args.salida, nombre), nombre, numero)
    if numero:
        print('Documento: %s' % m['destino'])
    seguidos = conf.get('reglas', {}).get('varios_words') == 'seguidos'
    print('Word: ' + ' + '.join('%s%s' % (os.path.basename(d), ' (texto)' if k == 0 and len(m['words']) > 1 and not seguidos else '')
                                for k, d in enumerate(m['words'])))
    if m['convertidos']:
        print('Aviso: convertido de .doc a .docx con textutil (%s): las imágenes incrustadas y las notas al pie del '
              '.doc pueden perderse; si el autor manda .docx, mejor ese' % ', '.join(os.path.basename(d) for d in m['convertidos']))
    for a in m.get('avisos', []):
        print('Aviso: ' + a)
    print('Preparado: %s (%d dudas en el texto, %d figuras, %d tablas, %d imágenes sin pie)' % (
        os.path.relpath(ruta, AQUI), m['dudas_en_texto'], len(m['figuras']), len(m['tablas']), len(m['sueltas'])))
    if not args.solo_preparar and m.get('video') and numero:
        # Imagen del videoartículo (tira de película + captura del vídeo), con Photoshop: solo al
        # importar de verdad (con --solo-preparar no se abre Photoshop)
        nombre_img = videoarticulo.nombre_imagen(m['video'], conf, numero)
        if nombre_img:
            img, avs = videoarticulo.montar(carpeta, m['video'], nombre_img)
            for a in avs:
                print(a if a.startswith(('Aviso:', 'Vídeo:')) else 'Aviso: ' + a)
            if img:
                m['video']['imagen'] = img
                with open(ruta, 'w', encoding='utf-8') as f:
                    json.dump(m, f, ensure_ascii=False, indent=1)
    if not args.solo_preparar:
        print(lanzar_indesign(ruta))
        print(resaltar(nombre + '.indd', conf))
        hecho = cabecera(nombre + '.indd', conf)
        if hecho:
            print(hecho)


if __name__ == '__main__':
    main()
