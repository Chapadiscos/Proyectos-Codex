"""Clasificación de los párrafos de un Word en papeles (ladillo, texto, viñeta,
bibliografía, pie de figura...). Solo reglas: lo que no está claro se marca como dudoso.
"""
import re
from dataclasses import dataclass, field, replace

from .docx import Parrafo, Tabla, Trozo

RE_CAPITULO = re.compile(r'^\s*Cap[ií]tulo\s+(\d+)\s*[.:\-–]?\s*(.*)$', re.I | re.S)
RE_AUTORES = re.compile(r'^\s*Autor(?:es|as|a)?\s*:\s*', re.I)
# También con el número del ladillo escrito delante: «5. BIBLIOGRAFÍA»
RE_BIBLIO = re.compile(r'^\s*(?:\d+(?:\.\d+)*\.?\s+)?(bibliograf[ií]a(\s+recomendada|\s+de\s+consulta)?|referencias?(\s+bibliogr[aá]ficas?)?)\s*\.?\s*:?\s*$', re.I)
RE_IDEAS = re.compile(r'^\s*(ideas\s+b[aá]sicas|ideas\s+clave|puntos\s+clave|key\s+points)', re.I)
RE_MATERIAL = re.compile(r'^\s*((leyendas?|pies?)(\s+de\s+(las\s+)?(figuras?|im[aá]genes|ilustraciones))?|figuras(\s+y\s+(tablas|leyendas))?|'
                         r'tablas(\s+y\s+figuras)?|ilustraciones)\s*\.?\s*:?\s*$', re.I)
RE_FIGURA = re.compile(r'^\s*Fig(?:ura|s)?\.?\s*(\d+(?:\.\d+)*)\s*([A-Za-z])?\b', re.I)   # «Figura 3», «Figura 16.10A»
RE_ETIQUETAS = re.compile(r'^\s*(Fig(?:ura)?\.?\s*\d+(?:\.\d+)*\s*[A-Za-z]?\s*)+$', re.I)
RE_TABLA = re.compile(r'^\s*Tabla\s+(\d+(?:\.\d+)*)', re.I)   # «Tabla 4», «Tabla 16.1»
RE_TABLA_TITULO = re.compile(r'^\s*Tabla\s+\d+\s*[.:\-–—]', re.I)   # «Tabla 2. …», no «Tabla 2 resume…»
RE_VINETA_FALSA = re.compile(r'^\s*([-–—•·▪]|\.(?=\S))\s*')
RE_NUM_MANUAL = re.compile(r'^\s*(\d{1,3})\s*[.)\-]?\s*')


@dataclass
class Elemento:
    papel: str
    trozos: list = field(default_factory=list)
    nivel: int = 0                      # viñetas: 1..4
    dudas: list = field(default_factory=list)
    notas: list = field(default_factory=list)   # cambios hechos al texto, para el informe
    origen: int = 0                     # nº de párrafo en el Word
    procedencia: str = 'cuerpo'
    tabla: object = None
    imagenes: list = field(default_factory=list)
    datos: dict = field(default_factory=dict)

    @property
    def texto(self):
        return ''.join(t.texto for t in self.trozos)


# ---- utilidades sobre trozos ---------------------------------------------
def _letras(trozos, cond):
    """Proporción de letras que cumplen cond, sin contar lo que va entre paréntesis
    (llamadas a figuras o citas que el autor no puso en negrita)."""
    total = si = prof = 0
    for t in trozos:
        for c in t.texto:
            prof += (c == '(') - (c == ')')
            if c.isalnum() and prof <= 0 and not t.pos:
                total += 1
                si += bool(cond(t))
    return si / total if total else 0.0


def negrita(trozos):
    return _letras(trozos, lambda t: t.b)


def cuerpo_max(trozos):
    return max((t.pt for t in trozos if t.texto.strip()), default=0)


def mayusculas(texto):
    letras = [c for c in texto if c.isalpha()]
    return sum(c.isupper() for c in letras) / len(letras) if letras else 0


def quitar_inicio(trozos, n):
    """Quita los n primeros caracteres de la lista de trozos."""
    res = []
    for t in trozos:
        if n >= len(t.texto):
            n -= len(t.texto)
            continue
        res.append(replace(t, texto=t.texto[n:]) if n else t)
        n = 0
    return res


def limpiar_bordes(trozos):
    """Quita espacios y tabuladores al principio y al final del párrafo."""
    texto = ''.join(t.texto for t in trozos)
    ini = len(texto) - len(texto.lstrip(' \t '))
    trozos = quitar_inicio(trozos, ini)
    while trozos and not trozos[-1].texto.rstrip(' \t '):
        trozos = trozos[:-1]
    if trozos:
        trozos[-1] = replace(trozos[-1], texto=trozos[-1].texto.rstrip(' \t '))
    return trozos, ini


def partir_lineas(trozos):
    """Separa los trozos por saltos de línea manuales (Mayús+Intro en Word)."""
    lineas, actual = [], []
    for t in trozos:
        partes = t.texto.split('\n')
        for k, p in enumerate(partes):
            if k:
                lineas.append(actual)
                actual = []
            if p:
                actual.append(replace(t, texto=p))
    lineas.append(actual)
    return lineas


# ---- clasificación ---------------------------------------------------------
def _tabla_de_figuras(tabla):
    """Tabla de Word usada para colocar figuras: lleva imágenes y pies «Figura N»."""
    ps = [p for fila in tabla.filas for celda in fila for p in celda]
    return any(p.imagenes for p in ps) and any(RE_FIGURA.match(p.texto) for p in ps)


def _expandir_figuras(bloques):
    """Las tablas de figuras se deshacen en sus párrafos, columna a columna (imagen y su pie
    debajo: «imagen 1, Figura 1, imagen 2, Figura 2»), para que salgan como figuras. Sus
    párrafos van con las columnas de la sección de la tabla (casos clínicos del cap. 5 de SEG:
    recuadros de una celda con título, texto, imagen y pie, en secciones a una columna)."""
    res = []
    for b in bloques:
        if not (isinstance(b, Tabla) and _tabla_de_figuras(b)):
            res.append(b)
            continue
        for c in range(max(len(f) for f in b.filas)):
            for fila in b.filas:
                for p in (fila[c] if c < len(fila) else []):
                    p.indice = b.indice
                    if not p.columnas:
                        p.columnas = getattr(b, 'columnas', 0)
                    res.append(p)
    return res


def clasificar(doc, negritas_con_vineta='auto', cabecera='', ladillos_mayusculas=False,
               ladillos_estilo_word=False, ladillos_numerados=False, quitar_filiaciones=True,
               capitulo_a_titulo=False, ladillos_sin_numero=False, casos_por_columnas=False,
               casos_por_figuras=False, comentarista='', pies_video=False, ladillos_mayusculas_negrita=False,
               autores_con_coma=False, pie_filiaciones=False, videoarticulo=False, claves_minusculas=False,
               enlaces_con_url=False, partes_en_pagina=False, sustituciones=None,
               in_memoriam=False, noticias=False, decimal_ingles=False, ladillo1_si_falta=False):
    """Devuelve (elementos, modo): modo es cómo se han tratado las negritas con viñeta.
    cabecera="articulo": el Word empieza con título, autores, resumen… de un artículo de revista.
    cabecera="comentarios": el Word es de un comentarista de «Comentarios a la literatura»
    (Acta Estrabológica): varios artículos, cada uno con su título en inglés, su cita y el
    comentario; delante va «Comentarios de <comentarista>».
    ladillos_mayusculas: una línea corta toda en mayúsculas, aunque no vaya en negrita, es ladillo.
    ladillos_mayusculas_negrita: una línea corta en negrita y toda en mayúsculas es ladillo 1 aunque
    acabe en «:» («RESULTADOS:»; sin los dos puntos), y las de minúscula, ladillo 2 (Acta).
    autores_con_coma: autores separados por coma, como en la revista («A¹; B²» → «A¹, B²») y sin
    la coma volada de más del final de las llamadas («B¹˒²˒;»).
    pie_filiaciones: la cabecera va en la portadilla con las filiaciones al pie (Acta): los
    párrafos que empiezan por su llamada volada («¹ Escola…») y el de correspondencia van al pie,
    y «Título abreviado: …» es el título de la cornisa.
    ladillos_estilo_word: los párrafos con estilo «Título 2/3/4» de Word son ladillos 1/2/3
    aunque no vayan en negrita; ladillos_numerados: con su número de Word («1. Indicación»).
    quitar_filiaciones: de los autores solo quedan nombres y apellidos (sin llamadas voladas ni
    centro de trabajo, ni los párrafos de filiación de debajo).
    capitulo_a_titulo: «CAPÍTULO 15» (con o sin el título detrás) no va en el texto: el título
    del capítulo es el suyo o el párrafo siguiente, y los autores el de después.
    ladillos_sin_numero: los ladillos numerados a mano («3.1 INTRODUCCIÓN», «1.- …») van sin el
    número y con el nivel que dice («3.1» ladillo 1 y «3.1.1» ladillo 2 si todos empiezan por el
    número del capítulo; si no, «1.-» ladillo 1 y «1.1» ladillo 2).
    casos_por_columnas: en un Word con secciones de dos columnas (el texto), lo que va a una
    columna con título propio, imagen y texto es un caso clínico (titulo_caso, texto_caso).
    casos_por_figuras: si cada figura numerada lleva detrás un solo párrafo que la describe
    (capítulo-atlas), cada figura con su descripción es un caso clínico.
    pies_video: «Vídeo 1. …» es el pie de un vídeo (estilo del pie de figura, con duda).
    claves_minusculas: palabras clave del resumen y del abstract en minúscula salvo la primera y
    separadas por coma (Acta, 2026-12-11).
    decimal_ingles: en el abstract, el título en inglés y las keywords, punto decimal («−0,5» →
    «−0.5»); en español sigue la coma (Acta, 2026-12-23).
    videoarticulo: la «Leyenda del vídeo» del final no va (en la revista, el vídeo va sin
    leyenda: 2025 N.2, 2026 N.1); se quita con aviso.
    cabecera="foro": Foro de casos clínicos (Acta): «Moderador: …» y «Panelistas: …» a la
    portadilla, la discusión de los recuadros del Word (tablas de una celda) como texto, con
    las preguntas y los nombres de los panelistas de ladillo, y las figuras numeradas.
    enlaces_con_url: un párrafo con hipervínculo («Enlace a vídeo cover test») va seguido de
    la dirección, en su párrafo (en papel no se puede pinchar: así en 2026 N.1).
    in_memoriam: un Word que empieza por «IN MEMORIAM: DR. …» (Información Oftalmológica) se
    estructura por su texto, porque llega sin formato: banda, colaboraciones con su título y su
    firma, ladillos, notas para la maquetación y pies de foto sugeridos (_in_memoriam).
    noticias: Word de noticias de Información Oftalmológica, sin formato: antetítulo, título,
    entradilla, autor, ladillos, sumario, notas para la maquetación y pies de foto (_noticias)."""
    elementos = []
    zona = 'texto'          # 'texto' | 'ideas' | 'bibliografia' | 'material'
    bloques = _expandir_figuras(doc.bloques)
    if cabecera == 'foro':
        bloques = _abrir_recuadros(bloques)
    hubo_capitulo = False
    contadores = {}         # numId → {nivel: cuenta}, para el número que pone Word a cada párrafo
    titulo_word, rango_titulos = _titulos_word(bloques) if ladillos_estilo_word else (None, {})
    if cabecera == 'foro' and titulo_word is not None:
        # El título del foro es la línea en mayúsculas de arriba; el primer «Título 1» es un apartado
        titulo_word = None
        rango_titulos = _rango_titulos([b for b in bloques if isinstance(b, Parrafo) and b.texto.strip()], None)

    def siguiente_es_tabla(k):
        for b in bloques[k + 1:]:
            if isinstance(b, Tabla):
                return True
            if b.texto.strip() or b.imagenes:
                return False
        return False

    for k, b in enumerate(bloques):
        if isinstance(b, Tabla):
            elementos.append(Elemento('tabla', origen=b.indice, procedencia=b.origen, tabla=b,
                                      datos={'columnas': getattr(b, 'columnas', 0)}))
            continue
        vacio = not b.texto.strip()
        if vacio and not b.imagenes:
            if zona == 'ideas':
                zona = 'texto'
            continue
        if b.imagenes:
            elementos.append(Elemento('imagen', origen=b.indice, procedencia=b.origen,
                                      imagenes=list(b.imagenes), datos={'columnas': b.columnas}))
            if b.recuadro:
                elementos[-1].datos['recuadro'] = b.recuadro
            if vacio:
                continue

        if zona == 'carta':
            # La carta al editor del final del Word: no va (se dice en un aviso)
            carta.datos['carta'].append(b.texto.strip())
            continue
        if RE_CARTA_EDITOR.match(b.texto):
            carta = Elemento('rotulo_material', limpiar_bordes(b.trozos)[0], origen=b.indice, procedencia=b.origen,
                             datos={'carta': []})
            elementos.append(carta)
            zona = 'carta'
            continue

        lineas = partir_lineas(b.trozos)
        for n_linea, linea in enumerate(lineas):
            linea, sangrado = limpiar_bordes(linea)
            texto = ''.join(t.texto for t in linea)
            if not texto.strip():
                continue
            el = Elemento('texto', linea, origen=b.indice, procedencia=b.origen)
            el.datos['columnas'] = b.columnas
            if n_linea and RE_VINETA_FALSA.match(texto):
                el.notas.append('venía en el párrafo anterior, tras un salto de línea')
            elif n_linea:
                el.dudas.append('venía en el mismo párrafo que el anterior, separado con salto de línea')
            if sangrado and '\t' in ''.join(t.texto for t in b.trozos)[:sangrado + 1]:
                el.notas.append('quitado el sangrado con tabuladores/espacios')
            el.datos['lista'] = b.lista if not n_linea else None
            el.datos['sangria'] = b.sangria
            if b.lista and not n_linea:
                el.datos['etiqueta_word'] = _etiqueta_word(b.lista, contadores)
            # Estilos de título de Word: el del capítulo, o el nivel de ladillo que le toca
            if b is titulo_word and not n_linea:
                el.datos['titulo_word'] = True
            el.datos['nivel_titulo'] = rango_titulos.get(_nivel_titulo(b.estilo_word), 0)
            el.datos['estilo_word'] = b.estilo_word
            _papel(el, b, texto, zona, hubo_capitulo, siguiente_es_tabla(k), elementos, ladillos_mayusculas,
                   ladillos_mayusculas_negrita)
            if el.papel == 'capitulo':
                hubo_capitulo = True
            elif el.papel == 'titulo_bibliografia':
                zona = 'bibliografia'
            elif el.papel == 'titulo_ideas':
                zona = 'ideas'
            elif el.papel == 'rotulo_material':
                zona = 'material'
            elif zona == 'bibliografia' and el.papel in ('ladillo1', 'ladillo2', 'ladillo3'):
                zona = 'texto'
            if b.recuadro:
                el.datos['recuadro'] = b.recuadro
            elementos.append(el)
            if 'detras' in el.datos:            # p. ej. los autores que venían con el título
                elementos.append(el.datos.pop('detras'))
        if enlaces_con_url and b.enlaces:
            _url_de_enlaces(b, elementos)

    for e in elementos:
        if 'carta' in e.datos:
            c = e.datos.pop('carta')
            e.datos.setdefault('avisos', []).append(
                'quitada la carta al editor del final del Word (%d párrafos): «⟪%s⟫»'
                % (len(c), (' '.join(c[:2])[:90] + '…') if c else ''))
    if cabecera == 'articulo':
        elementos[:] = _cabecera_articulo(elementos, autores_con_coma, pie_filiaciones, claves_minusculas)
    if claves_minusculas:
        _claves_sueltas(elementos)
    if decimal_ingles:
        _decimal_ingles(elementos)
    if cabecera == 'foro':
        elementos[:] = _cabecera_foro(elementos)
    if videoarticulo:
        _leyenda_videoarticulo(elementos)
    elif cabecera == 'comentarios':
        elementos[:] = _cabecera_comentarios(elementos, comentarista)
    _tablas_qr(elementos)
    _notas_de_maquetacion(elementos)
    if capitulo_a_titulo:
        _capitulo_a_titulo(elementos)
    if ladillos_sin_numero:
        _ladillos_sin_numero(elementos)
    if quitar_filiaciones:
        _quitar_filiaciones(elementos)
    _titulo_capitulo(elementos)
    if in_memoriam:
        _in_memoriam(elementos, {b.indice for b in doc.bloques if isinstance(b, Parrafo)
                                 and re.match(r'(?i)\s*(heading|t[ií]tulo)\s*[1-9]', b.estilo_word or '')})
    if noticias and not any(e.datos.get('banda') for e in elementos):
        _noticias(elementos)
    if casos_por_columnas:
        _casos_por_columnas(elementos)
    if casos_por_figuras:
        _casos_por_figuras(elementos)
    if ladillo1_si_falta:
        _ladillo1_si_falta(elementos)
    if partes_en_pagina:
        _partes_en_pagina(elementos)
    _huecos_bibliografia(elementos)
    _fig_abreviada(elementos)
    _citas_en_mayusculas(elementos)
    _citas_entre_parentesis(elementos)
    _video_con_tilde(elementos)
    _ortotipografia_autor(elementos, sustituciones or {})
    _pies_sin_rotulo(elementos)
    _pies_continuados(elementos)
    if pies_video:
        _pies_video(elementos)
    _titulos_bajo_tabla(elementos)
    _tabla_sin_numero_de_capitulo(elementos)
    _saltos_sobrantes(elementos)
    if ladillos_numerados:
        _ladillos_de_su_lista(elementos)
    _ladillos_en_listas(elementos)
    modo = _negritas_con_vineta(elementos, negritas_con_vineta)
    _caja_ladillos(elementos)
    if ladillos_numerados:
        _numerar_ladillos(elementos)
    _numeradas_a_mano(elementos)
    _niveles_vinetas(elementos, modo)
    _ladillos_sin_mayusculas_por_palabra(elementos)
    _ladillos_sin_signo_final(elementos)
    return elementos, modo


def _es_title(estilo):
    """Estilo «Title» / «Título» (sin número) de Word: el título del documento."""
    return bool(re.match(r'^\s*(title|t[ií]tulo)\s*$', estilo or '', re.I))


# Frase final de un pie toda en mayúsculas, detrás del punto de la anterior
RE_NOTA_EN_PIE = re.compile(r'(?<=[.)\]»”])\s+([^a-záéíóúüñ]{20,})$')
RE_NOTA_MAQUETA = re.compile(r'(?i)\bc[oó]digos?\s+QR\b|\bal\s+maquetar\b|\bespacio\s+para\b')


def _tablas_qr(elementos):
    """Tabla con «QR» en una celda de cada fila y en las demás lo que enlaza («Vídeo 13.1: …»,
    «Anexo. Catálogo de goniolentes…»): es el sitio de un código QR por fila. Puede tener
    celdas vacías («QR | | VIDEO 14.1: …», SEG cap. 13) y varias filas (un vídeo por fila). Sale
    de tabla: queda el texto de cada fila, con una duda (el código lo pone quien maqueta). Norma
    para todas las publicaciones."""
    for k in range(len(elementos) - 1, -1, -1):
        e = elementos[k]
        if e.papel != 'tabla' or not e.tabla or not e.tabla.filas:
            continue
        filas = []
        for fila in e.tabla.filas:
            celdas = [''.join(p.texto for p in c).strip() for c in fila]
            qr = [i for i, t in enumerate(celdas) if re.fullmatch(r'(?i)(c[oó]digo\s+)?QR\.?', t)]
            resto = [i for i, t in enumerate(celdas) if t and i not in qr]
            if len(qr) != 1 or not resto:
                filas = None
                break
            filas.append(([p for i in resto for p in fila[i] if p.texto.strip()], ' '.join(celdas[i] for i in resto)))
        if not filas:
            continue
        nuevos = []
        for parrafos, texto in filas:
            for n_p, p in enumerate(parrafos):
                n = Elemento('texto', limpiar_bordes(list(p.trozos))[0], origen=e.origen, procedencia=e.procedencia)
                n.datos['nota_maqueta'] = True
                if n_p == 0:
                    n.dudas.append('código QR: en el Word, tabla «QR | %s…»; el código lo pone quien maqueta'
                                   % texto[:40])
                    n.notas.append('tabla «QR | …» del Word: queda su texto')
                nuevos.append(n)
        elementos[k:k + 1] = nuevos


def _notas_de_maquetacion(elementos):
    """Notas del autor para quien maqueta («ESPACIO PARA EL CÓDIGO QR DEL VIDEO 3.2», «AL MAQUETAR
    HAY QUE DEJAR…»): no son ladillos; se quedan como texto con una duda (norma para todas).
    «Nota: …» entre la imagen y su pie numerado sale del texto y va de duda en la figura."""
    for k in range(len(elementos) - 2, -1, -1):
        e, sig = elementos[k], elementos[k + 1]
        if e.papel == 'pie_figura' and e.datos.get('sin_numero') and re.match(r'(?i)\s*nota\s*:', e.texto) \
                and sig.papel == 'pie_figura' and sig.datos.get('figuras'):
            sig.dudas.append('nota del autor: «%s»' % e.texto.strip())
            del elementos[k]
    for e in elementos:
        # «… cámara anterior estrecha (B). ESTAS DOS IMAGENES: SI ES POSIBLE UNA AL LADO DE OTRA…»
        # al final del pie: indicación para quien maqueta, fuera del pie y como duda de la figura
        m = e.papel == 'pie_figura' and RE_NOTA_EN_PIE.search(e.texto.rstrip())
        if m and len(re.findall(r'[^\W\d_]{2,}', m.group(1))) >= 4:
            nota = m.group(1).strip()
            e.trozos = _quitar_final(e.trozos, len(nota))
            e.dudas.append('nota del autor: «%s»' % nota)
    for e in elementos:
        if e.papel in ('ladillo1', 'ladillo2', 'ladillo3', 'texto') and RE_NOTA_MAQUETA.search(e.texto) \
                and (mayusculas(e.texto) > 0.5 or e.papel != 'texto'):
            e.papel = 'texto'
            e.datos['nota_maqueta'] = True
            e.dudas.append('nota del autor para la maquetación: ¿qué hay que poner aquí?')


RE_IN_MEMORIAM = re.compile(r'(?i)^\s*in\s+memori[ae][mn]\b')
RE_ARCHIVO_FOTO = re.compile(r'(?i)^\s*foto\b[^:]*:\s*(\S.*?\.(?:jpe?g|png|tiff?|psd|pdf))\s*$')


def _in_memoriam(elementos, encabezados=()):
    """In memoriam de Información Oftalmológica (2026-12-17). El Word llega sin formato (todo en
    «Normal»), así que se estructura por el texto y la posición, como se maqueta en la revista:
    - «IN MEMORIAM: DR. …» del principio es la banda (título); las que repite el Word al empezar
      otra colaboración («In Memoriam: Dr. …», «In Memoriam») se quitan, con aviso: en la
      maqueta la banda va arriba de cada página.
    - Cada colaboración: título (línea corta sin punto, detrás de la banda o de la firma
      anterior), texto (el primer párrafo con capitular) y firma (las líneas cortas del final:
      nombre y cargo). Una línea corta suelta entre párrafos (o con estilo de título en Word)
      es un ladillo.
    - Líneas en mayúsculas («HAY 5 FOTOS», «FALTAN PIES DE FOTO…»): notas para la maquetación,
      con duda.
    - «PIES DE FOTO SUGERIDOS…» al final: cada «Foto N (…): archivo.jpg» + «Pie de foto
      sugerido:» + pie pasa a pie de foto de ese archivo (con duda); el resto del bloque se quita."""
    textos = [e for e in elementos if e.texto.strip()]
    if not any(RE_IN_MEMORIAM.match(e.texto) for e in textos[:3]):
        return
    LINEA = ('texto', 'ladillo1', 'ladillo2', 'ladillo3', 'titulo', 'autores')

    def nota(e):
        t = e.texto.strip()
        return mayusculas(t) > 0.8 and len(re.findall(r'[^\W\d_]{2,}', t)) >= 2 and not RE_IN_MEMORIAM.match(t)

    def corta(e):
        t = e.texto.strip()
        return e.papel in LINEA and 0 < len(t) <= 120 and not re.search(r'[.:;,]$', t) and not nota(e)

    # Pies de foto sugeridos, al final
    k_pies = next((k for k, e in enumerate(elementos) if nota(e) and re.search(r'(?i)\bpies?\s+de\s+fotos?\b', e.texto)), None)
    if k_pies is not None:
        cabecera, archivo, rotulo, nuevos, quitados = elementos[k_pies].texto.strip(), None, '', [], 0
        for e in elementos[k_pies + 1:]:
            t = e.texto.strip()
            m = RE_ARCHIVO_FOTO.match(t)
            if m:
                archivo, rotulo = m.group(1), t[:m.start(1)].rstrip(' :')
                quitados += 1
            elif not t or re.fullmatch(r'[=_\-–—*·.\s]+', t) or re.fullmatch(r'(?i)pies?\s+de\s+fotos?(\s+sugeridos?)?\s*:?', t):
                quitados += 1
            elif nota(e) or archivo is None:
                nuevos.append(e)            # notas sueltas («FALTAN PIES…»): siguen como notas
            else:
                e.papel = 'pie_figura'
                e.datos['sin_numero'] = True
                e.datos['archivo'] = archivo
                e.dudas.append('pie sugerido en el Word («%s», %s: %s): colócalo con su foto' % (cabecera, rotulo, archivo))
                nuevos.append(e)
                archivo = None
        n = sum(1 for e in nuevos if e.papel == 'pie_figura')
        elementos[k_pies:] = nuevos
        if nuevos or quitados:
            (nuevos or textos)[0].datos.setdefault('avisos', []).append(
                'In memoriam: «%s» del final del Word: %d pies de foto con su archivo; quitados el rótulo y %d líneas de '
                'indicaciones («Foto 1 (…): archivo», «Pie de foto sugerido:», «====»)' % (cabecera, n, quitados))
    # Notas para la maquetación
    for e in elementos:
        if e.papel in LINEA and nota(e):
            e.papel = 'texto'
            e.datos['nota_maqueta'] = True
            e.dudas.append('nota para la maquetación: ¿qué hay que hacer?')
    # Banda: la primera; las repetidas se quitan (cortan una colaboración de la siguiente)
    bandas = [k for k, e in enumerate(elementos) if e.papel in LINEA and RE_IN_MEMORIAM.match(e.texto)
              and len(e.texto.strip()) <= 120]
    if not bandas:
        return
    banda = elementos[bandas[0]]
    banda.papel = 'titulo'
    banda.datos['mantener_caja'] = True         # va en mayúsculas, como en la revista
    banda.datos['banda'] = True                 # el importador la lleva a los marcos «banda» de la maqueta
    if banda.texto != banda.texto.upper():
        banda.trozos = [replace(t, texto=t.texto.upper()) for t in banda.trozos]
        banda.notas.append('In memoriam: banda en mayúsculas, como en la revista')
    banda.notas.append('In memoriam: banda «IN MEMORIAM: …» (en la maqueta, blanco sobre gris arriba de cada página)')
    cortes = set()
    for k in reversed(bandas[1:]):
        e = elementos[k]
        banda.datos.setdefault('avisos', []).append(
            'In memoriam: quitada la banda repetida «%s» (párrafo %d del Word): en la maqueta va arriba de cada página'
            % (e.texto.strip(), e.origen))
        del elementos[k]
        cortes = {c - 1 if c > k else c for c in cortes} | {k}
    # Tramos entre la banda, las bandas quitadas y el final (o los pies): títulos, ladillos y firmas
    limites = [bandas[0] + 1] + sorted(cortes) + [len(elementos)]
    for ini, fin in zip(limites, limites[1:]):
        tramo = [e for e in elementos[ini:fin] if e.papel not in FUERA_DEL_TEXTO_CLASIF and not e.datos.get('nota_maqueta')
                 and e.texto.strip()]
        k = 0
        while k < len(tramo):
            if not corta(tramo[k]):
                k += 1
                continue
            j = k
            while j < len(tramo) and corta(tramo[j]):
                j += 1
            serie = tramo[k:j]
            al_principio, al_final = k == 0, j == len(tramo)
            if al_final and not al_principio:
                _firma_con_cargo(serie)
            elif al_principio:
                for e in serie:
                    e.papel = 'ladillo1'
                    e.notas.append('In memoriam: título de la colaboración')
            elif len(serie) == 1 or all(e.origen in encabezados for e in serie):
                for e in serie:
                    e.papel = 'ladillo3'        # estilo propio: a la izquierda, sin subrayar
                    e.notas.append('In memoriam: ladillo')
            else:
                _firma_con_cargo(serie[:-1])
                serie[-1].papel = 'ladillo1'
                serie[-1].notas.append('In memoriam: título de la colaboración siguiente')
            k = j
    # Primer párrafo de cada colaboración: con capitular
    previo = None
    for e in elementos:
        if e.papel == 'texto' and previo == 'ladillo1' and not e.datos.get('nota_maqueta'):
            e.papel = 'primer_texto'
        if e.texto.strip() and e.papel not in FUERA_DEL_TEXTO_CLASIF:
            previo = e.papel
    _firma_bajo_titulo(elementos)


def _firma_bajo_titulo(elementos):
    """In memoriam: la firma (nombre y cargo), que en el Word va al final de cada colaboración,
    pasa debajo de su título, como en la revista (el estándar; usuario 2026-12-18, «In memoriam -
    Informacion Oftalmologica.pdf» págs. 11-13). Si la colaboración no tiene título, se queda."""
    k = 0
    while k < len(elementos):
        if elementos[k].papel != 'autores':
            k += 1
            continue
        firma, j = [], k
        while j < len(elementos) and (elementos[j].papel == 'autores' or not elementos[j].texto.strip()):
            if elementos[j].papel == 'autores':
                firma.append(elementos[j])
            j += 1
        t = k - 1
        while t >= 0 and elementos[t].papel not in ('ladillo1', 'autores'):
            t -= 1
        if t < 0 or elementos[t].papel != 'ladillo1' or t == k - 1:
            k = j
            continue
        for e in firma:
            elementos.remove(e)
            e.notas = [n.replace('firma (final de la colaboración)', 'firma (al final en el Word; va debajo del título)')
                       for n in e.notas]
        elementos[t + 1:t + 1] = firma
        k = j


RE_PAG_WORD = re.compile(r'(?i)^\s*(textos?\s+)?p[a-zá]{0,4}[.,]?\s*\d+(\s*[-y]\s*\d+)*\s*$')
RE_INDICACION = re.compile(r'(?i)\b(hay|lleva[ns]?|va[ns]?|ir|deber[ií]a|fotos?|fotograf[ií]as?|im[aá]gen(es)?|pi[eé]s?|'
                           r'sumarios?|cartel|logos?|p[aá]gina|recuadros?|cuadros?|cintillo|noticias?|te\s+he|entiendo|'
                           r'archivo|maquet\w*|staff|te\s+paso)\b')
RE_PIES_RO = re.compile(r'(?i)^\s*pi[eé]s?\s+de\s+(foto|fotograf[ií]a|imagen)\w*\s*:?\s*$')
RE_PIE_NUM = re.compile(r'(?i)^\s*(?:(foto(?:graf[ií]a)?|fig(?:ura)?|imagen)\.?\s*[-–]?\s*)?(\d{1,2})\s*(?:\.-|[.:)\-–—])\s*(\S.*)$')
RE_HUECO_FOTO = re.compile(r'(?i)^\s*(foto(?:graf[ií]a)?|fig(?:ura)?)\.?\s*[-–]?\s*\d{1,2}\s*$')
RE_SUMARIO = re.compile(r'(?i)^\s*sumarios?\s*:?\s*$')
# Ofertas de empleo (Información Oftalmológica): «OFERTAS DE TRABAJO (LAS QUE TE ENTREN AQUÍ…)» y sus rótulos
RE_OFERTAS = re.compile(r'(?i)^\s*ofertas?\s+de\s+(trabajo|empleo)\b')
RE_OFERTA_ROT = re.compile(r'(?i)^\s*(se\s+ofrecen?|se\s+exigen?|se\s+requiere|se\s+valorar[aá]n?|requisitos|funciones|'
                           r'perfil|interesad[@oa]s?|contacto)\s*:?\s*$')
# «CUADRO 1», «CUADRO 3 (DE RELLENO…)» (usuario 2026-12-21, SOM de Información Oftalmológica)
RE_CUADRO = re.compile(r'(?i)^\s*cuadro\s+(\d+)\b\s*[.:\-–—]?\s*(.*)$')
RE_PARENTESIS_FINAL = re.compile(r'\s*\(([^()]*)\)\s*$')
# «FONDO DE COLOR» (usuario 2026-12-19): la noticia va sobre un fondo del color del artículo
RE_FONDO = re.compile(r'(?i)^\s*[(\[]?\s*((sobre|con|en)\s+)?fondo\s+de\s+color\s*[)\].]?\s*$')
RE_CORTADO = re.compile(r'(?i)(\b(del?|y|e|o|u|a|al|en|con|para|por|la|el|los|las|su|sus)|[+&/–-])\s*$')
_MINUSCULAS_NOMBRE = {'de', 'del', 'la', 'las', 'los', 'y', 'i', 'e', 'van', 'von', 'da', 'do', 'dos'}


def _es_persona(t):
    """«Dr. José Augusto Abreu», «Carlos Lozano Trotonda. Carmen Manzanares López»"""
    t = t.strip()
    if re.match(r'(?i)(dr|dra|dres|dras|prof|profa|profs?)\.?\s', t):
        return True
    pal = re.findall(r"[^\s.,;]+", t)
    if len(pal) < 3 or re.search(r'\d', t):
        return False
    if not all(w.lower() in _MINUSCULAS_NOMBRE or re.fullmatch(r"[A-ZÁÉÍÓÚÜÑ][a-záéíóúüñ'’]+(-[A-ZÁÉÍÓÚÜÑ][a-záéíóúüñ]+)?|[A-Z]\.?|M\.ª", w)
               for w in pal):
        return False
    # Cada persona (separadas por punto, coma o «y») con 5 palabras como mucho, sin las partículas:
    # «Intensa Reunión Anual de la Sociedad Oftalmológica de Madrid» es un título, no un nombre
    # (usuario 2026-12-21, SOM de Información Oftalmológica)
    for parte in re.split(r'\.\s+|,\s*|;\s*|\s+y\s+', t):
        if len([w for w in re.findall(r"[^\s.,;]+", parte) if w.lower() not in _MINUSCULAS_NOMBRE]) > 5:
            return False
    return True


def _noticias(elementos):
    """Noticias de Información Oftalmológica (2026-12-17). El Word llega sin formato («PAG. 17»,
    notas en mayúsculas, antetítulo, título, entradilla, texto, ladillos, «SUMARIO» y «Pies de
    foto» al final). Como en la revista:
    - Cabecera de cada noticia (líneas cortas sin punto seguidas de un párrafo largo): con dos,
      antetítulo y título, y el párrafo largo es la entradilla; con una, título y el texto empieza
      ya con capitular. Una línea «(Jueves, 24 de septiembre…)» bajo el título es entradilla; un
      nombre («Dr. …», «Carlos Lozano Trotonda. Carmen Manzanares López»), el autor.
    - Primer párrafo de cada noticia con capitular; línea corta suelta entre párrafos, ladillo.
    - «SUMARIO»: el párrafo siguiente es el sumario (destacado); el rótulo se quita.
    - «Pies de foto» / «Foto 3: …»: pies de foto, con su número para buscar la foto.
    - «PAG. 17» del principio se quita; notas para la maquetación (en mayúsculas o, al principio,
      «5 fotos con los pies debajo»), también, con aviso."""
    LINEA = ('texto', 'ladillo1', 'ladillo2', 'ladillo3', 'titulo', 'autores', 'capitulo')
    LISTA_PIES = ('vineta', 'lista_num', 'texto_vineta')     # pies como lista en el Word

    def txt(e):
        return e.texto.strip()

    def aviso(m):
        primero = next((e for e in elementos if txt(e)), None)
        if primero is not None:
            primero.datos.setdefault('avisos', []).append('Noticias: ' + m)

    def es_nota(e, al_principio):
        t = txt(e)
        if e.papel not in LINEA or not t or RE_SUMARIO.match(t) or RE_PIES_RO.match(t):
            return False
        if mayusculas(t) > 0.8 and len(re.findall(r'[^\W\d_]{2,}', t)) >= 2:
            return bool(RE_INDICACION.search(t))
        return al_principio and len(t) <= 150 and not re.search(r'[.;]$', t) and bool(RE_INDICACION.search(t)) \
            and bool(re.search(r'(?i)\b(fotos?|sumario|pi[eé]s?|cartel|logo)\b', t))

    # Ofertas de empleo (usuario 2026-12-19): desde «OFERTAS DE TRABAJO/EMPLEO …» (una nota para la
    # maquetación, que se quita) hasta el final: cada oferta va en su caja (como en la revista:
    # 2026 N.4 p.33, N.5 p.27), en la mesa, para colocar las que quepan. Línea corta sin punto, el
    # puesto («Oftalmólog@ para La Palma»); «Se ofrece:», «Se exige:», «Interesad@s:», rótulos;
    # las viñetas, condiciones con raya; lo demás, texto.
    k_of = next((k for k, e in enumerate(elementos) if e.papel in LINEA and RE_OFERTAS.match(txt(e))), None)
    avisos_of = []     # se dan al final: el primer párrafo («PAG. 24») aún se quita
    if k_of is not None:
        avisos_of.append('«%s»: las ofertas de empleo van cada una en su caja, en la mesa (coloca las que quepan)' % txt(elementos[k_of]))
        del elementos[k_of]
        n_of, previo = 0, None
        for e in elementos[k_of:]:
            t = txt(e)
            if not t or e.datos.get('nota_maqueta'):
                continue
            if RE_SUMARIO.match(t) or RE_PIES_RO.match(t):
                break
            if e.papel in LINEA and RE_OFERTA_ROT.match(t):
                e.papel = 'oferta_rotulo'
                if not t.endswith(':') and e.trozos:
                    ult = e.trozos[-1]
                    e.trozos = e.trozos[:-1] + [replace(ult, texto=ult.texto.rstrip() + ':')]
            elif e.papel in ('vineta', 'lista_num', 'texto_vineta') or (e.papel in LINEA and re.match(r'[-–—•·]\s', t)):
                if e.papel in LINEA:
                    e.trozos = _quitar_principio(e.trozos, len(e.texto) - len(e.texto.lstrip()) + 2)
                e.papel = 'oferta_guion'
                tt = txt(e)
                if RE_CORTADO.search(tt) or (len(tt.split()) == 1 and not tt.endswith('.')):
                    e.dudas.append('oferta: parece cortada en el Word («%s»): complétala' % tt[-40:])
            elif e.papel in LINEA and len(t) <= 100 and not re.search(r'[.:;,]$', t) and not t[:1].islower() \
                    and ':' not in t and not re.search(r'[\w.-]+@[\w-]+\.\w', t) \
                    and (previo is None or previo.papel != 'oferta_rotulo'):
                # el puesto; no el contacto de debajo de «Interesad@s:» («Contactar con: …», un correo)
                e.papel = 'oferta_titulo'
                n_of += 1
            else:
                e.papel = 'oferta_texto'
            e.datos['oferta'] = n_of
            previo = e
        avisos_of.append('ofertas de empleo: %d' % n_of)

    # Cuadros (usuario 2026-12-21, SOM de Información Oftalmológica): desde «CUADRO 1» hasta el
    # siguiente «CUADRO» (o el final, los pies de foto o el sumario), cada cuadro sale del texto a su
    # caja, en la mesa ([cuadros]). La línea «CUADRO n» se quita; detrás de ella puede venir el
    # título («CUADRO 1: PREMIOS SOM»). Las indicaciones entre paréntesis («(CON SUS FOTOS
    # RESPECTIVAS)», «(DE RELLENO, SOLO SI ES NECESARIO…)») y las notas en mayúsculas («PONER LOS
    # LOGOS DE LAS MISMAS») se quitan, con aviso. Dentro: la primera línea corta, el título; las
    # líneas cortas en mayúsculas («PREMIO ZEISS 2026», «PRESIDENTE»), rótulos; lo demás, texto.
    def sin_indicacion(e, donde):
        m = RE_PARENTESIS_FINAL.search(txt(e))
        if m and txt(e)[:m.start()].strip() and RE_INDICACION.search(m.group(1)):
            avisos_of.append('%s: quitada la indicación para la maquetación «(%s)»' % (donde, m.group(1).strip()))
            e.trozos = _quitar_final(e.trozos, len(e.texto) - len(e.texto.rstrip()) + len(m.group(0)))

    n_cu, k = 0, 0
    while k < len(elementos):
        e = elementos[k]
        m = RE_CUADRO.match(txt(e)) if e.papel in LINEA else None
        if not m:
            k += 1
            continue
        n_cu += 1
        donde = 'cuadro %d' % n_cu
        avisos_of.append('«%s»: el cuadro va en su caja, en la mesa (colócalo a mano)' % txt(e))
        if RE_PARENTESIS_FINAL.sub('', m.group(2)).strip():
            # «CUADRO 1: PREMIOS SOM»: el título, sin «CUADRO 1»
            e.trozos = _quitar_principio(e.trozos, len(e.texto) - len(e.texto.lstrip()) + m.start(2))
        else:
            del elementos[k]
        k_ini, hay_titulo, n_par = k, False, 0
        while k < len(elementos):
            e = elementos[k]
            t = txt(e)
            if (k > k_ini and e.papel in LINEA and RE_CUADRO.match(t)) or RE_SUMARIO.match(t) or RE_PIES_RO.match(t):
                break
            if e.papel not in LINEA + LISTA_PIES or e.datos.get('nota_maqueta'):
                k += 1
                continue
            if e.datos.get('trozos_word'):       # «Autores: Dres. …»: en el cuadro, como en el Word
                e.trozos = e.datos.pop('trozos_word')
                t = txt(e)
            if t:
                sin_indicacion(e, donde)
                t = txt(e)
                if mayusculas(t) > 0.8 and RE_INDICACION.search(t):
                    avisos_of.append('%s: quitada la indicación para la maquetación «%s»' % (donde, t))
                    del elementos[k]
                    continue
            corta_c = len(t) <= 160 and not re.search(r'[.:;,]$', t)
            if t and n_par == 0 and corta_c:
                e.papel = 'cuadro_titulo'
                e.datos['mantener_caja'] = True
                hay_titulo = True
            elif t and len(t) <= 100 and corta_c and mayusculas(t) > 0.8:
                e.papel = 'cuadro_rotulo'
                e.datos['mantener_caja'] = True
            else:
                e.papel = 'cuadro_texto'
            e.datos['cuadro'] = n_cu
            e.notas.append('Noticias: %s' % donde)
            n_par += 1 if t else 0
            k += 1
        if not hay_titulo:
            avisos_of.append('%s: sin título; si sale pegado a otro cuadro, sepáralos a mano' % donde)
    if n_cu:
        avisos_of.append('cuadros: %d, cada uno en su caja en la mesa' % n_cu)

    # «FONDO DE COLOR» (usuario 2026-12-19): indicación para la maquetación; la noticia va a 2
    # columnas sobre un fondo del color del artículo (como Topcon en 2022 N.2 p.40). Se quita; la
    # marca va en todos los elementos (el primero, «PAG. 24», aún se quita)
    k_fo = next((k for k, e in enumerate(elementos) if e.papel in LINEA and RE_FONDO.match(txt(e))), None)
    if k_fo is not None:
        t_fo = txt(elementos[k_fo])
        del elementos[k_fo]
        for e in elementos:
            e.datos['fondo'] = True
        avisos_of.insert(0, '«%s»: la noticia va sobre fondo de color' % t_fo)

    # «PAG. 17» al principio
    vistos = 0
    for k, e in enumerate(list(elementos)):
        if not txt(e):
            continue
        vistos += 1
        if vistos > 3:
            break
        if e.papel in LINEA and RE_PAG_WORD.match(txt(e)):
            aviso('quitado «%s» del principio del Word (la página va en el nombre del documento)' % txt(e))
            elementos.remove(e)
            break
    # Notas para la maquetación: al principio (hasta la primera línea que no lo es) y en mayúsculas.
    # Fuera del texto, con aviso (usuario 2026-12-19: «5 fotos con los pies debajo» no se publica)
    al_principio, notas = True, []
    for e in elementos:
        if not txt(e):
            continue
        if es_nota(e, al_principio):
            notas.append(e)
        else:
            al_principio = False
    for e in notas:
        aviso('quitada la indicación para la maquetación «%s»' % txt(e))
        elementos.remove(e)
    for m in avisos_of:
        aviso(m)
    # Huecos de foto sueltos («Foto 2», «Fig-1»): fuera
    for e in [e for e in elementos if e.papel in LINEA and RE_HUECO_FOTO.match(txt(e))]:
        aviso('quitado «%s» (hueco de la foto en el Word)' % txt(e))
        elementos.remove(e)

    def pie(e, rotulo, n, resto):
        e.papel = 'pie_figura'
        e.datos['sin_numero'] = True
        e.datos['numero_foto'] = int(n)
        e.datos['rotulo_foto'] = rotulo or ''
        quitar = len(e.texto) - len(e.texto.lstrip()) + (len(txt(e)) - len(resto))
        if quitar > 0:
            e.trozos = _quitar_principio(e.trozos, quitar)
        e.notas.append('Noticias: pie de la foto %s' % n)

    # Bloque «Pies de foto»: hasta el final (o el sumario)
    k_pies = next((k for k, e in enumerate(elementos) if e.papel in LINEA and RE_PIES_RO.match(txt(e))), None)
    if k_pies is not None:
        rotulo = txt(elementos[k_pies])
        del elementos[k_pies]
        n_pies = 0
        for e in elementos[k_pies:]:
            if e.papel not in LINEA + LISTA_PIES or e.datos.get('nota_maqueta') or not txt(e):
                continue
            if RE_SUMARIO.match(txt(e)):
                break
            m = RE_PIE_NUM.match(txt(e))
            if m:
                pie(e, m.group(1), m.group(2), m.group(3))
            else:
                n_pies += 1
                pie(e, '', n_pies, txt(e)) if not re.match(r'(?i)cr[eé]ditos?\b', txt(e)) else None
                continue
            n_pies = int(m.group(2))
        aviso('«%s»: los párrafos de detrás son pies de foto' % rotulo)
    # Pies sueltos en el texto («Foto 3: Carlos Bermúdez durante…»)
    for e in elementos:
        ya_pie = e.papel == 'pie_figura' and not e.datos.get('numero_foto')     # «Fig-9: …» ya visto como pie
        m = (e.papel in LINEA + LISTA_PIES or ya_pie) and RE_PIE_NUM.match(txt(e))
        if m and m.group(1) and not e.datos.get('nota_maqueta'):
            e.datos.pop('figuras', None)
            pie(e, m.group(1), m.group(2), m.group(3))
    # «Fig-10: Fig-9:» (rótulos repetidos del Word): fuera lo que queda del pie si es solo otro rótulo
    for e in elementos:
        if e.papel == 'pie_figura' and e.datos.get('numero_foto') and \
                re.fullmatch(r'(?i)\s*(foto(graf[ií]a)?|fig(ura)?)\.?\s*[-–]?\s*\d{1,2}\s*[:.]?\s*', e.texto):
            e.trozos = []
            e.notas.append('Noticias: rótulo repetido del Word quitado del pie')
    # «Foto de la izquierda: …», «Foto de la derecha: …» detrás de un pie: siguen ese pie
    previo = None
    for e in elementos:
        if e.papel in LINEA and previo is not None and \
                re.match(r'(?i)\s*fotos?\s+de\s+(la\s+|arriba|abajo)', txt(e)):
            e.papel = 'pie_figura'
            e.notas.append('Noticias: sigue el pie de la foto %s' % previo.datos.get('numero_foto'))
            continue
        if txt(e) or e.papel == 'pie_figura':
            previo = e if e.papel == 'pie_figura' and e.datos.get('numero_foto') else None
    # Sumario
    for k in range(len(elementos) - 1, -1, -1):
        e = elementos[k]
        if e.papel in LINEA and RE_SUMARIO.match(txt(e)):
            sig = next((x for x in elementos[k + 1:] if txt(x)), None)
            if sig is not None and sig.papel in LINEA:
                sig.papel = 'sumario'
                sig.notas.append('Noticias: sumario (destacado entre comillas en la maqueta)')
                del elementos[k]
                aviso('«%s»: el párrafo siguiente es el sumario' % txt(e))

    # Cabeceras, ladillos y primer párrafo
    cuerpo = [e for e in elementos if e.papel in LINEA and txt(e) and not e.datos.get('nota_maqueta')]

    def corta(e):
        t = txt(e)
        return len(t) <= 160 and not re.search(r'[.:;,]$', t) and not t[:1].islower()

    k, inicio = 0, True
    while k < len(cuerpo):
        if not corta(cuerpo[k]):
            k += 1
            inicio = False
            continue
        j = k
        while j < len(cuerpo) and corta(cuerpo[j]):
            j += 1
        grupo = cuerpo[k:j]
        sigue = cuerpo[j] if j < len(cuerpo) else None
        if len(grupo) == 1 and not inicio:
            grupo[0].papel = 'ladillo2'
            grupo[0].notas.append('Noticias: ladillo')
            k = j
            continue
        # Cabecera: título(s), entradilla entre paréntesis, autor(es)
        lineas, entradilla, autores = list(grupo), [], []
        while len(lineas) > 1 and (_es_persona(txt(lineas[-1])) or txt(lineas[-1]).startswith('(')):
            x = lineas.pop()
            if txt(x).startswith('(') and len(txt(x)) <= 10:
                lineas.append(x)         # «(y V)»: parte del título
                break
            (autores if _es_persona(txt(x)) else entradilla).insert(0, x)
        cortos = [x for x in lineas if txt(x).startswith('(') and len(txt(x)) <= 10]
        lineas = [x for x in lineas if x not in cortos]
        for x in cortos:                  # «(y V)» al final del título
            lineas[-1].trozos = lineas[-1].trozos + [replace(lineas[-1].trozos[-1], texto=' ' + txt(x))]
            elementos.remove(x)
        for x in lineas[:-1]:
            x.papel = 'antetitulo'
            x.notas.append('Noticias: antetítulo')
        lineas[-1].papel = 'titulo'
        lineas[-1].notas.append('Noticias: título')
        for x in lineas:                  # la caja, la del Word (la revista tiene títulos en mayúsculas)
            x.datos['mantener_caja'] = True
            if mayusculas(txt(x)) > 0.8 and x.papel == 'titulo':
                x.dudas.append('título en mayúsculas en el Word: ¿va así o en minúsculas?')
        for x in entradilla:
            x.papel = 'entradilla'
            x.notas.append('Noticias: entradilla')
        for x in autores:
            x.papel = 'autor_noticia'
            x.notas.append('Noticias: autor')
        k = j
        if sigue is not None and len(lineas) > 1 and not entradilla and not autores:
            sigue.papel = 'entradilla'
            sigue.notas.append('Noticias: entradilla (párrafo detrás de antetítulo y título)')
            k += 1
            if k < len(cuerpo) and corta(cuerpo[k]) and _es_persona(txt(cuerpo[k])):
                cuerpo[k].papel = 'autor_noticia'
                cuerpo[k].notas.append('Noticias: autor')
                k += 1
        if k < len(cuerpo) and not corta(cuerpo[k]) and cuerpo[k].papel == 'texto':
            cuerpo[k].papel = 'primer_texto'
            k += 1
        inicio = False


def _quitar_principio(trozos, n):
    """Quita los n primeros caracteres de los trozos."""
    nuevos = []
    for t in trozos:
        if n >= len(t.texto):
            n -= len(t.texto)
            continue
        nuevos.append(replace(t, texto=t.texto[n:]) if n else t)
        n = 0
    return nuevos


def _quitar_final(trozos, n):
    """Quita los n últimos caracteres de los trozos."""
    nuevos = list(trozos)
    while n > 0 and nuevos:
        t = nuevos.pop()
        if n < len(t.texto):
            nuevos.append(replace(t, texto=t.texto[:len(t.texto) - n]))
        n -= len(t.texto)
    return nuevos


def _firma_con_cargo(lineas):
    """Firma de una colaboración (In memoriam): el nombre y, debajo, el cargo en cursiva, como el
    elemento «autor y cargo» de la Biblioteca de Información Oftalmológica (con estilo de párrafo
    propio, [parrafo] cargo, va en redonda). Solo la última línea lleva el espacio de después."""
    for n, e in enumerate(lineas):
        e.papel = 'autores'
        if n < len(lineas) - 1:
            e.datos['sin_espacio_despues'] = True
        e.notas.append('In memoriam: firma (final de la colaboración)')
        if n:
            e.trozos = [replace(t, b=False, i=True) for t in e.trozos]
            e.datos['cargo'] = True
            e.notas.append('In memoriam: cargo de la firma, en cursiva')


FUERA_DEL_TEXTO_CLASIF = ('pie_figura', 'imagen', 'rotulo_material', 'etiqueta_imagen', 'titulo_tabla', 'tabla', 'pie_tabla')


def _capitulo_a_titulo(elementos):
    """«CAPÍTULO 3.- TÉCNICA GONIOSCÓPICA» → título «TÉCNICA GONIOSCÓPICA»; «CAPÍTULO 15» solo →
    el título es el párrafo siguiente. Detrás, un párrafo de nombres propios son los autores."""
    k = next((i for i, e in enumerate(elementos[:4]) if e.papel == 'capitulo'), None)
    if k is None:
        return
    cap = elementos[k]
    # «PARTE 2. PATOLOGÍA CLÍNICA» delante: la parte la ponen la sección y su variable del libro
    for i in range(k - 1, -1, -1):
        if RE_PARTE.match(elementos[i].texto):
            cap.notas.append('«%s» quitado: la parte la pone el libro' % elementos[i].texto.strip())
            del elementos[i]
            k -= 1
    resto = re.sub(r'^[\s.:\-–—]+', '', cap.datos.get('titulo', ''))
    if resto:
        m = re.search(re.escape(resto[:20]), cap.texto)
        cap.trozos = limpiar_bordes(quitar_inicio(cap.trozos, m.start() if m else len(cap.texto) - len(resto)))[0]
        numero = cap.datos.get('numero', '')
        cap.papel = 'titulo'
        cap.datos = {}
        cap.notas.append('«Capítulo %s» quitado: el número lo pone el libro' % numero)
        sig = k + 1
    else:
        del elementos[k]
        sig = next((i for i in range(k, min(k + 3, len(elementos))) if elementos[i].texto.strip()), None)
        if sig is None:
            return
        t = elementos[sig]
        t.papel = 'titulo'
        t.datos.pop('versales', None)
        t.notas.append('párrafo detrás de «CAPÍTULO N»: título del capítulo')
        if t.texto.rstrip().endswith('.'):
            t.trozos = _quitar_final(t.trozos, 1)
        sig += 1
    # En negrita solo si el título también lo va y son varios nombres («A B C, D E y F G»): así
    # vienen en el cap. 5 de SEG; una negrita suelta detrás del título suele ser un ladillo.
    t = elementos[sig - 1] if sig else None
    varios = t is not None and negrita(t.trozos) > 0.9 and len(elementos) > sig \
        and re.search(r'[^\W\d_]{2,} [^\W\d_]{2,}.*(?:,| y | e ).*[^\W\d_]{2,} [^\W\d_]{2,}', elementos[sig].texto)
    if sig < len(elementos) and elementos[sig].papel != 'autores' and parece_autores(elementos[sig].texto) \
            and not RE_LADILLO_NUM.match(elementos[sig].texto) \
            and ((not elementos[sig].papel.startswith('ladillo') and negrita(elementos[sig].trozos) < 0.9) or varios):
        elementos[sig].papel = 'autores'
        elementos[sig].notas.append('nombres detrás del título: autores')


RE_PARTE = re.compile(r'^\s*parte\s+(\d+|[IVXL]+)\b\s*[.:\-–—]?', re.I)
RE_LADILLO_NUM = re.compile(r'^\s*(\d+(?:\.\d+)*)\.?\s*(?:[-–—)]\s*)?(?=[^\W\d_])')


def _ladillos_sin_numero(elementos):
    """Ladillos con el número escrito a mano: fuera el número y nivel según el número. También
    las negritas cortas numeradas que se habían quedado como texto («3.3 … PASOS A SEGUIR:»)."""
    cands = []
    for e in elementos:
        m = RE_LADILLO_NUM.match(e.texto)
        if not m:
            continue
        lad = e.papel in ('ladillo1', 'ladillo2', 'ladillo3')
        entrada = e.papel == 'texto' and negrita(e.trozos) > 0.9 and len(e.texto) <= 160 \
            and not e.datos.get('nota_maqueta')
        if lad or entrada:
            cands.append((e, m))
    if not cands:
        return
    partes = [m.group(1).split('.') for _, m in cands]
    base = 1 if all(len(p) >= 2 for p in partes) and len({p[0] for p in partes}) == 1 else 0
    for e, m in cands:
        nivel = min(max(len(m.group(1).split('.')) - base, 1), 3)
        e.papel = 'ladillo%d' % nivel
        e.trozos = limpiar_bordes(quitar_inicio(e.trozos, m.end()))[0]
        e.notas = [n for n in e.notas if not n.startswith('frase de entrada')]
        e.notas.append('número «%s» quitado: ladillo %d' % (m.group(1), nivel))
        e.datos['numero_autor'] = m.group(1)
    _ladillos_por_estilo_word(elementos)


def _ladillos_por_estilo_word(elementos):
    """Ladillos marcados en el Word con «Título 2/3/4».
    - Si el autor numera a mano solo los de los niveles de abajo y los de arriba van sin número
      («Introducción», «Parte I. …» en Título 2; «1. Fundamento…», «3.1 …» en Título 3/4), los de
      arriba son ladillos sin numeración y los numerados siguen su número: así la numeración del
      libro (12.1 … 12.10) casa con la del autor y con sus citas («apartado 7.3»). (Usuario,
      cap. 12 de SEG, 2026-12-13.)
    - Si no, mandan los niveles del Word y no el número: Título 2 = ladillo 1, Título 3 = 2…"""
    lads = [e for e in elementos if e.papel in ('ladillo1', 'ladillo2', 'ladillo3')
            and _nivel_titulo(e.datos.get('estilo_word')) > 1]
    niveles = sorted({_nivel_titulo(e.datos.get('estilo_word')) for e in lads})
    if len(niveles) < 2:
        return
    numerados = [e for e in lads if e.datos.get('numero_autor')]
    sueltos = [e for e in lads if not e.datos.get('numero_autor')]
    if numerados and sueltos and max(_nivel_titulo(e.datos['estilo_word']) for e in sueltos) \
            < min(_nivel_titulo(e.datos['estilo_word']) for e in numerados):
        for e in sueltos:
            e.papel = 'ladillo1'
            e.datos['sin_numeracion'] = True
            e.notas.append('estilo de Word «%s», sin número (por encima de los apartados numerados): '
                           'ladillo 1 sin numeración' % e.datos['estilo_word'])
        # Los demás ladillos sin número del autor («Diferencias entre modelos», en negrita bajo el
        # 3.2): sin numeración, para no correr la del libro
        for e in elementos:
            if e.papel in ('ladillo1', 'ladillo2', 'ladillo3') and not e.datos.get('numero_autor') \
                    and not e.datos.get('sin_numeracion'):
                e.datos['sin_numeracion'] = True
                e.notas.append('sin número en el Word, entre apartados numerados: sin numeración')
        return
    rango = {n: min(k + 1, 3) for k, n in enumerate(niveles)}
    for e in lads:
        papel = 'ladillo%d' % rango[_nivel_titulo(e.datos['estilo_word'])]
        if papel != e.papel:
            e.notas.append('estilo de Word «%s»: %s (no %s)' % (e.datos['estilo_word'], papel, e.papel))
            e.papel = papel


RE_APARTADO = re.compile(r'\b(apartados?|secci[oó]n(?:es)?|ep[ií]grafes?)(\s+)(\d+(?:\.\d+)*)\b', re.I)


def apartados_con_capitulo(elementos, capitulo):
    """«(apartado 7.3)» → «(apartado 12.7.3)» si el 7.3 es un apartado numerado por el autor (el
    libro numera los ladillos con el capítulo delante). Devuelve los cambios hechos."""
    numeros = {e.datos['numero_autor'] for e in elementos if e.datos.get('numero_autor')}
    hechos = []
    if not numeros:
        return hechos
    for e in elementos:
        if e.papel.startswith('ladillo') or e.papel in ('titulo', 'autores'):
            continue
        cambios = []
        for m in RE_APARTADO.finditer(e.texto):
            if m.group(3) in numeros:
                cambios.append((m.start(3), m.end(3), '%s.%s' % (capitulo, m.group(3))))
                hechos.append('%s %s → %s.%s' % (m.group(1), m.group(3), capitulo, m.group(3)))
        if cambios:
            e.trozos = _sustituir(e.trozos, cambios)
    return hechos


def _partes_en_pagina(elementos):
    """Ladillos «Parte II. Gonioscopia quirúrgica» (el capítulo dividido en partes): desde la
    segunda, cada parte empieza en página nueva ([reglas] partes_en_pagina, SEG)."""
    partes = [e for e in elementos if e.papel.startswith('ladillo') and RE_PARTE.match(e.texto)]
    for e in partes[1:]:
        e.datos['pagina_nueva'] = True
        e.notas.append('parte del capítulo: empieza en página nueva')


def _casos_por_columnas(elementos):
    """Casos clínicos marcados por el autor con secciones de Word: el texto va a dos columnas y
    el caso, a una. Un título a una columna seguido de imagen, pie o texto a una columna es el
    título del caso; si detrás viene texto a dos columnas, es un ladillo. El texto a una columna
    (después del primer texto a dos) es texto del caso, y los pies de figura llevan su estilo."""
    if not any(e.datos.get('columnas') == 2 for e in elementos):
        return
    inicio = next(i for i, e in enumerate(elementos) if e.datos.get('columnas') == 2)
    titulos = ('ladillo1', 'ladillo2', 'ladillo3', 'texto')
    for k in range(inicio, len(elementos)):
        e = elementos[k]
        if e.datos.get('columnas') != 1:
            continue
        sig = next((x for x in elementos[k + 1:] if x.papel == 'imagen' or x.texto.strip()), None)
        if e.papel in titulos and (e.papel != 'texto' or negrita(e.trozos) > 0.9) and len(e.texto) <= 120 \
                and (e.papel != 'texto' or not e.texto.rstrip().endswith('.')):
            if sig is not None and sig.datos.get('columnas') == 1 and sig.papel in ('imagen', 'pie_figura', 'texto', 'etiqueta_imagen'):
                e.papel = 'titulo_caso'
                e.notas.append('a una columna en el Word, con imagen o texto detrás: título de caso clínico')
                continue
        if e.papel in ('texto', 'primer_texto', 'vineta', 'lista_num'):
            e.papel = 'texto_caso'
            e.nivel = 0
            e.notas.append('a una columna en el Word: texto de caso clínico')
        elif e.papel == 'pie_figura':
            e.datos['caso'] = True


def _ladillo1_si_falta(elementos):
    """Capítulo sin ningún ladillo 1 (apartados en negrita sin número ni mayúsculas, SEG cap. 5):
    los ladillos suben un nivel; los apartados principales del libro son ladillo 1."""
    if any(e.papel == 'ladillo1' for e in elementos) or not any(e.papel == 'ladillo2' for e in elementos):
        return
    for e in elementos:
        if e.papel in ('ladillo2', 'ladillo3'):
            e.papel = 'ladillo1' if e.papel == 'ladillo2' else 'ladillo2'
            e.notas.append('sin ningún ladillo 1 en el capítulo: sube un nivel')


def _casos_por_figuras(elementos):
    """Capítulo-atlas: cada figura numerada (imagen + «Figura 9.1. Título») lleva detrás un solo
    párrafo que la describe y luego viene otra imagen, un ladillo o el final. Si es así en TODAS
    (al menos tres), cada figura es un caso clínico: el pie con su estilo de caso, la descripción
    como texto del caso y un ladillo de nivel 2 o 3 justo encima de una imagen, título de caso."""
    if any(e.papel in ('titulo_caso', 'texto_caso') for e in elementos):
        return
    fin = ('imagen', 'ladillo1', 'ladillo2', 'ladillo3', 'titulo_bibliografia', 'rotulo_material')
    pies = [k for k, e in enumerate(elementos) if e.papel == 'pie_figura' and e.datos.get('figuras')]
    if len(pies) < 3:
        return
    for k in pies:
        if k + 1 >= len(elementos) or elementos[k + 1].papel != 'texto' or elementos[k - 1].papel != 'imagen':
            return
        if k + 2 < len(elementos) and elementos[k + 2].papel not in fin:
            return
    for k in pies:
        elementos[k].datos['caso'] = True
        d = elementos[k + 1]
        d.papel = 'texto_caso'
        d.notas.append('párrafo que describe la figura: texto de caso clínico')
    for k, e in enumerate(elementos[:-1]):
        if e.papel in ('ladillo2', 'ladillo3') and elementos[k + 1].papel == 'imagen':
            e.papel = 'titulo_caso'
            e.notas.append('ladillo encima de una figura-caso: título de caso clínico')


RE_NUM_TITULO = re.compile(r'^\s*\d+(?:\.\d+)*\.?\s+(?=\S)')


def _titulo_capitulo(elementos):
    """Título del capítulo. Si no se ha reconocido por su estilo y el primer párrafo va justo
    antes de los autores («5.1 Técnicas de…» en «Normal» + «Autores: …»), es el título. Y el
    título va sin la numeración del Word («4.1 Trabeculectomía…» → «Trabeculectomía…»): el
    número del capítulo no se pone en la portadilla (norma para todas las publicaciones)."""
    textos = [e for e in elementos if e.texto.strip()]
    if not any(e.papel in ('titulo', 'capitulo') for e in textos[:3]) and len(textos) > 1 \
            and textos[1].papel == 'autores' and textos[0].papel in ('texto', 'ladillo1', 'ladillo2', 'ladillo3') \
            and len(textos[0].texto) <= 400:
        t = textos[0]
        t.papel = 'titulo'
        t.notas.append('primer párrafo, justo antes de los autores: título del capítulo')
        if t.texto.rstrip().endswith('.'):
            t.trozos = _quitar_final(t.trozos, 1)
    for e in textos[:3]:
        if e.papel == 'titulo':
            m = RE_NUM_TITULO.match(e.texto)
            if m:
                e.trozos = limpiar_bordes(quitar_inicio(e.trozos, m.end()))[0]
                e.notas.append('quitado el número «%s» del título' % m.group(0).strip())
            break


RE_PIE_SERIE = re.compile(r'^\s*Fig(?:ura)?\.?\s*(\d+(?:\.\d+)*)\s*[A-Za-z]?\s*[.:\-–]\s*\S')


# Párrafo corto que sigue explicando la figura de antes: «Izquierda: …», «Derecha: …», «(A) …»
RE_CONTINUA_PIE = re.compile(r'^\s*(izquierda|derecha|arriba|abajo|superior|inferior|centro|\(?[A-H]\))\s*[:.)\-–]', re.I)
RE_VIDEO = re.compile(r'^\s*v[ií]deo\s+(\d+)\s*[.:\-–]?\s*', re.I)


def _pies_continuados(elementos):
    """«Figura 9. …» y debajo «Izquierda: …» y «Derecha: …» en párrafos aparte: son del pie."""
    for k in range(1, len(elementos)):
        e, a = elementos[k], elementos[k - 1]
        if e.papel == 'texto' and len(e.texto) < 300 and RE_CONTINUA_PIE.match(e.texto) and a.papel == 'pie_figura':
            e.papel = 'pie_figura'
            e.notas.append('sigue el pie de la figura de antes')
            # «…del oblicuo superior derecho» + «Izquierda: …» se juntan: falta el punto
            # (Acta, corrección del autor 2026-12-14)
            if a.texto.rstrip() and a.texto.rstrip()[-1] not in '.:;!?)':
                _poner_punto_final(a)


def _pies_video(elementos):
    """«Vídeo 1» (y el texto que lo describe en el párrafo siguiente) o «Vídeo 2. Motilidad…»:
    pie de un vídeo, en el texto con el estilo del pie de figura. El vídeo no se puede imprimir:
    va con un fotograma o un código QR, a decidir."""
    k = 0
    while k < len(elementos):
        e = elementos[k]
        m = RE_VIDEO.match(e.texto) if e.papel in ('texto', 'pie_figura') else None
        if not m or len(e.texto) > 600:
            k += 1
            continue
        if m.end() >= len(e.texto.rstrip()) and k + 1 < len(elementos) and elementos[k + 1].papel == 'texto':
            sig = elementos.pop(k + 1)
            base = e.trozos[-1]
            e.trozos = [replace(x, b=True) for x in limpiar_bordes(e.trozos)[0]]
            e.trozos += [replace(base, texto='. ', b=False, i=False, pos='')] + sig.trozos
            e.notas.append('juntado con su descripción, que venía en el párrafo siguiente')
        e.papel = 'pie_video'
        e.datos['video'] = m.group(1)
        e.dudas.append('vídeo %s: en papel va con un fotograma o un código QR (archivo «video %s.mp4» junto al Word)'
                       % (m.group(1), m.group(1)))
        k += 1


def _pies_sin_rotulo(elementos):
    """Pies de figura al final del texto sin rótulo («Figura 1. Blefarostato…», «Figura 2. …»):
    una serie de dos o más párrafos seguidos que empiezan por «Figura N.» con N creciente."""
    k = 0
    while k < len(elementos):
        serie, j, ultimo = [], k, ()
        while j < len(elementos) and elementos[j].papel == 'texto':
            m = RE_PIE_SERIE.match(elementos[j].texto)
            n = tuple(int(x) for x in m.group(1).split('.')) if m else None     # «16.10» → (16, 10)
            if not m or n < ultimo:
                break
            ultimo = n
            serie.append(elementos[j])
            j += 1
        if len(serie) >= 2:
            for e in serie:
                e.papel = 'pie_figura'
                e.datos['figuras'] = ids_figura(e.texto)
                e.notas.append('serie de pies «Figura N.» sin rótulo delante')
            k = j
        else:
            k += 1


def _nivel_titulo(estilo):
    """«heading 2» / «Título 2» de Word → 2; otro estilo → 0."""
    m = re.match(r'^\s*(heading|t[ií]tulo)\s*(\d)\s*$', estilo or '', re.I)
    return int(m.group(2)) if m else 0


def _titulos_word(bloques):
    """(párrafo del título del capítulo, {nivel de título de Word: nivel de ladillo}).
    El título es el primer «Título 1» si no hay texto antes. Cada autor usa los niveles a su
    manera (Título 2 para los ladillos, o Título 1 como el título): el nivel más alto que queda
    es el ladillo 1, el siguiente el 2 y el siguiente el 3."""
    parrafos = [b for b in bloques if isinstance(b, Parrafo) and b.texto.strip()]
    titulo = None
    if parrafos and _es_title(parrafos[0].estilo_word):
        return parrafos[0], _rango_titulos(parrafos, parrafos[0])     # «Title»: el título
    for b in parrafos:
        n = _nivel_titulo(b.estilo_word)
        if n == 1:
            titulo = b
        if n or titulo:
            break
    return titulo, _rango_titulos(parrafos, titulo)


def _rango_titulos(parrafos, titulo):
    niveles = sorted({_nivel_titulo(b.estilo_word) for b in parrafos if b is not titulo} - {0})
    return {n: min(k + 1, 3) for k, n in enumerate(niveles)}


def _etiqueta_word(lista, contadores):
    """El número que Word muestra delante del párrafo («1.», «2.3.»), o '' si no es numérica."""
    nid, nivel, formato, texto, inicio = (tuple(lista) + ('', '', 1))[:5]
    c = contadores.setdefault(nid, {})
    c[nivel] = c.get(nivel, (inicio or 1) - 1) + 1
    for n in [n for n in c if n > nivel]:
        del c[n]
    if formato != 'decimal':
        return ''
    return re.sub(r'%(\d)', lambda m: str(c.get(int(m.group(1)) - 1, 1)), texto or '%1.')


LADILLOS = ('ladillo1', 'ladillo2', 'ladillo3', 'titulo_bibliografia')
RE_NUM_LADILLO = re.compile(r'^\s*(\d{1,2})\s*[.:]\s+(?=\S)')


def _ladillos_de_su_lista(elementos):
    """Negrita corta en la misma lista numerada de Word que un ladillo de título («1.
    Indicación» con «Título 1» y «2. Material quirúrgico» con «Párrafo de lista»): otro ladillo
    de la serie, con su número."""
    listas = {e.datos['lista'][0] for e in elementos
              if e.datos.get('nivel_titulo') and e.papel in LADILLOS and e.datos.get('etiqueta_word')}
    for e in elementos:
        l = e.datos.get('lista')
        if l and l[0] in listas and e.datos.get('etiqueta_word') and e.papel in ('negrita_lista', 'vineta', 'lista_num') \
                and negrita(e.trozos) > 0.9 and len(e.texto) <= 120:
            e.papel = 'ladillo1'
            e.datos['de_lista'] = True
            e.notas.append('negrita en la lista numerada de los ladillos: ladillo')


def _numerar_ladillos(elementos):
    """Los ladillos que en el Word son «Título N» numerados llevan delante su número, y su
    nivel es el del número («3.» ladillo 1, «3.1.» ladillo 2) aunque el autor mezcle estilos.
    Una negrita con el número siguiente escrito a mano («4: Concepto clave:») también es
    ladillo de la serie."""
    ultimo = 0          # último número de primer nivel de la serie
    for e in elementos:
        etiqueta = e.datos.get('etiqueta_word')
        if (e.datos.get('nivel_titulo') or e.datos.get('de_lista')) and etiqueta and e.trozos and e.papel in LADILLOS:
            e.trozos = [replace(e.trozos[0], texto=etiqueta + ' ', nota=0, duda='')] + e.trozos
            e.notas.append('número del Word «%s» conservado' % etiqueta)
            partes = [x for x in etiqueta.split('.') if x.strip()]
            if e.papel != 'titulo_bibliografia' and all(x.strip().isdigit() for x in partes):
                nuevo = 'ladillo%d' % min(len(partes), 3)
                if nuevo != e.papel:
                    e.notas.append('%s por su número (el estilo de Word era de otro nivel)' % nuevo)
                    e.papel = nuevo
                if len(partes) == 1:
                    ultimo = int(partes[0])
            continue
        m = RE_NUM_LADILLO.match(e.texto)
        if ultimo and m and int(m.group(1)) == ultimo + 1 and e.papel in ('texto', 'ladillo2', 'ladillo3') \
                and negrita(e.trozos) > 0.9 and len(e.texto) <= 120:
            e.trozos = [replace(e.trozos[0], texto='%s. ' % m.group(1), nota=0, duda='')] + quitar_inicio(e.trozos, m.end())
            e.papel = 'ladillo1'
            e.notas = [n for n in e.notas if not n.startswith('frase de entrada')]
            e.notas.append('negrita con el número siguiente de los ladillos («%s»): ladillo 1' % m.group(0).strip())
            ultimo += 1


# Palabras que en un título «En Mayúscula Cada Palabra» español van en minúscula igualmente
VACIAS_ES = {'y', 'e', 'o', 'u', 'ni', 'de', 'del', 'la', 'las', 'el', 'los', 'lo', 'en', 'con', 'por', 'para',
             'a', 'al', 'sin', 'sobre', 'entre', 'tras', 'según', 'un', 'una', 'unos', 'unas', 'su', 'sus', 'que'}
VACIAS_EN = {'and', 'of', 'the', 'in', 'with', 'for', 'to', 'on', 'from', 'by', 'an'}


def _ladillos_sin_mayusculas_por_palabra(elementos):
    """Norma para todas las publicaciones (usuario, 2026-12-11): un ladillo en español con
    Mayúscula En Cada Palabra («Antecedentes Personales Generales y Genéticos») va en minúscula
    salvo la primera («Antecedentes personales generales y genéticos»). Las siglas (OCT) y las
    palabras con mayúsculas dentro (pH) se quedan; un nombre propio también bajaría: por eso, aviso.
    En inglés (and, of, the…) no se toca."""
    hechos, primero = [], None
    for e in elementos:
        if e.papel not in LADILLOS or e.datos.get('panelista'):      # un nombre: sus mayúsculas son suyas
            continue
        texto = e.texto
        palabras = [(m.start(), m.group()) for m in re.finditer(r'[^\W\d_][\w\'’-]*', texto)]
        if len(palabras) < 3 or any(w.lower() in VACIAS_EN for _, w in palabras):
            continue
        resto = [(i, w) for i, w in palabras[1:] if w.lower() not in VACIAS_ES]
        def capital(w):
            return w[0].isupper() and w[1:] == w[1:].lower() and len(w) > 1
        def sigla(w):
            return w.isupper() or (w[1:] != w[1:].lower())
        # «(Figura 4)», «Tabla 2»: la palabra delante de un número se queda como está
        normales = [(i, w) for i, w in resto if not sigla(w) and not re.match(r'\s*\d', texto[i + len(w):])]
        if len(normales) < 2 or not all(capital(w) for _, w in normales):
            continue
        # Las vacías que vengan con mayúscula («De», «Y») también bajan
        cambios = [(i, i + 1, w[0].lower()) for i, w in normales]
        cambios += [(i, i + 1, w[0].lower()) for i, w in palabras[1:] if w.lower() in VACIAS_ES and w[0].isupper()]
        e.trozos = _sustituir(e.trozos, cambios)
        e.notas.append('ladillo con Mayúscula En Cada Palabra pasado a minúscula')
        hechos.append(e.texto.strip())
        primero = primero or e
    if hechos:
        primero.datos.setdefault('avisos', []).append(
            'ladillos con Mayúscula En Cada Palabra en el Word, puestos en minúscula salvo la primera (%d): %s; '
            'si alguna era un nombre propio, vuelve a ponerle la mayúscula'
            % (len(hechos), '; '.join('«⟪%s⟫»' % t for t in hechos[:8]) + ('…' if len(hechos) > 8 else '')))


def _ladillos_sin_signo_final(elementos):
    """Norma para todas las publicaciones: un ladillo no termina en signo de puntuación
    («Indicación:» → «Indicación», «Material.» → «Material»). Se quedan «?», «!», «…» y los
    cierres de paréntesis o comillas, que son parte del texto."""
    for e in elementos:
        if e.papel not in LADILLOS:
            continue
        texto = e.texto.rstrip()
        fin = len(texto) - len(texto.rstrip('.:,;'))
        if fin and not texto.endswith('...') and texto[:-fin].strip() and not re.fullmatch(r'[\d.\s]*', texto[:-fin]):
            e.trozos = _quitar_final(e.trozos, fin)
            e.notas.append('quitado «%s» al final del ladillo' % texto[-fin:])


RE_PASO = re.compile(r'^\s*(\d{1,2})\s*[-.)]\s*(?=[^\W\d_])')


def _numeradas_a_mano(elementos):
    """Pasos numerados a mano («1-Vitrectomía…», «2- Elección…») en párrafos normales: lista
    numerada (sin el número escrito; lo pone InDesign). Solo si empiezan en 1 y hay al menos
    dos; si se salta un número, duda (InDesign numera seguido)."""
    k = 0
    while k < len(elementos):
        e = elementos[k]
        m = RE_PASO.match(e.texto)
        if e.papel != 'texto' or not m or m.group(1) != '1' or negrita(e.trozos) > 0.5:
            k += 1
            continue
        serie, j, n = [k], k + 1, 1
        while j < len(elementos):
            x = elementos[j]
            if x.papel in CORTAN_LISTA:
                break
            mx = RE_PASO.match(x.texto)
            if x.papel == 'texto' and mx and n < int(mx.group(1)) <= n + 2 and negrita(x.trozos) <= 0.5:
                serie.append(j)
                n = int(mx.group(1))
            j += 1
        if len(serie) < 2:
            k += 1
            continue
        esperado = 1
        for i in serie:
            x = elementos[i]
            mx = RE_PASO.match(x.texto)
            numero = int(mx.group(1))
            x.papel = 'lista_num'
            x.datos['falsa'] = 'num'
            x.trozos = quitar_inicio(x.trozos, mx.end())
            x.notas.append('número escrito a mano «%s» convertido en lista numerada' % mx.group(0).strip())
            if numero != esperado:
                x.dudas.append('en el Word es el %d: falta el %d (InDesign numera seguido)' % (numero, esperado))
            esperado = numero + 1
        k = serie[-1] + 1


def _papel(el, b, texto, zona, hubo_capitulo, antes_de_tabla, previos, ladillos_mayusculas=False,
           ladillos_mayusculas_negrita=False):
    t = el.trozos
    corto = len(texto) <= 120 and len(texto.split()) <= 16
    neg = negrita(t)
    ult = previos[-1] if previos else None

    if not hubo_capitulo and RE_CAPITULO.match(texto):
        m = RE_CAPITULO.match(texto)
        el.papel = 'capitulo'
        el.datos.update(numero=m.group(1), titulo=m.group(2).strip())
        return
    if RE_AUTORES.match(texto):
        el.papel = 'autores'
        el.datos['trozos_word'] = t          # para devolver «Autores:» dentro de un cuadro (noticias)
        el.trozos = quitar_inicio(t, RE_AUTORES.match(texto).end())
        el.notas.append('quitado «Autores:»')
        return
    if RE_MATERIAL.match(texto):
        el.papel = 'rotulo_material'
        return
    if RE_BIBLIO.match(texto):
        el.papel = 'titulo_bibliografia'
        m = RE_BIBLIO.match(texto)
        if not m.group(1).lower().startswith('bibliograf'):
            # «Referencia», «Referencias (bibliográficas)» → «Bibliografía» (norma para todas
            # las publicaciones); el número de delante, si lo hay, se queda
            antes = _quitar_final(t, len(texto) - m.start(1)) if m.start(1) else []
            el.trozos = antes + [replace(t[0], texto=(' ' if antes else '') + 'Bibliografía', nota=0, duda='')]
            el.notas.append('«%s» unificado a «Bibliografía»' % m.group(1))
        elif texto.rstrip().endswith(('.', ':')):
            el.trozos = _quitar_final(t, 1)
        return
    if RE_IDEAS.match(texto) and corto:
        el.papel = 'titulo_ideas'
        if b.origen == 'cuadro de texto':
            el.dudas.append('recuadro «%s» (cuadro de texto del Word): ¿dónde y cómo va?' % texto.strip())
        return
    if RE_TABLA.match(texto) and (antes_de_tabla or zona == 'material'):
        el.papel = 'titulo_tabla'
        el.datos['numero'] = RE_TABLA.match(texto).group(1)
        if not antes_de_tabla:
            el.dudas.append('título de tabla sin tabla detrás')
        return
    # Título debajo de la tabla («Tabla 1. …» justo detrás de una tabla que no lo lleva encima):
    # se toma como su título y luego se pasa delante (_titulos_bajo_tabla).
    if ult and ult.papel == 'tabla' and RE_TABLA_TITULO.match(texto) and \
            not (len(previos) > 1 and previos[-2].papel == 'titulo_tabla'):
        el.papel = 'titulo_tabla'
        el.datos['numero'] = RE_TABLA.match(texto).group(1)
        el.datos['bajo_tabla'] = True
        return
    if ult and ult.papel in ('tabla', 'pie_tabla') and (texto.lstrip().startswith('*') or cuerpo_max(t) and cuerpo_max(t) <= 10) \
            and zona == 'material':
        el.papel = 'pie_tabla'
        return
    if RE_ETIQUETAS.match(texto):
        el.papel = 'etiqueta_imagen'
        return
    if ult and ult.papel == 'imagen' and re.match(r'^\s*igura\s+\d', texto) and t:
        # «igura 3.» debajo de su imagen: errata del Word (se ha perdido la «F»)
        t = el.trozos = [replace(t[0], texto=t[0].texto.replace('igura', 'Figura', 1))] + t[1:]
        texto = ''.join(x.texto for x in t)
        n = re.match(r'\s*Figura\s+(\d+)', texto).group(1)
        el.datos.setdefault('avisos', []).append('pie de figura: en el Word «⟪igura⟫ %s», sin la «F»; puesto «Figura %s»' % (n, n))
    if RE_FIGURA.match(texto) and (zona == 'material' or (ult and ult.papel in ('imagen', 'pie_figura'))
                                   or b.imagenes or b.origen != 'cuerpo'):
        el.papel = 'pie_figura'
        el.datos['figuras'] = ids_figura(texto)
        return
    if zona == 'material' and re.match(r'^\s*Fig(?:ura)?\.?\s*[:.\-–]', texto, re.I):
        el.papel = 'pie_figura'
        el.datos['sin_numero'] = True
        el.dudas.append('pie de figura sin número en el Word')
        return
    if zona == 'material' and ult and ult.papel == 'pie_figura' and not RE_FIGURA.match(texto):
        el.papel = 'pie_figura'
        el.dudas.append('parece continuación del pie anterior')
        return
    # Pie sin «Figura N» (revistas): la línea corta justo debajo de una imagen y, si va pegada
    # y también es corta, la siguiente («Mario Esteban de Antonio» + «(Sevilla, 1928…)»).
    if zona == 'texto' and corto and not RE_FIGURA.match(texto) and not texto.isupper() and ult:
        if ult.papel == 'imagen' and 0 <= el.origen - ult.origen <= 3 and ult.procedencia == el.procedencia:
            el.papel = 'pie_figura'
            el.datos['sin_numero'] = True
            return
        if ult.papel == 'pie_figura' and ult.datos.get('sin_numero') and 0 <= el.origen - ult.origen <= 1 \
                and previos[-2].papel == 'imagen':
            el.papel = 'pie_figura'
            el.dudas.append('parece continuación del pie anterior')
            return
    if zona == 'bibliografia':
        if not (corto and neg > 0.9):
            el.papel = 'bibliografia'
            m = RE_NUM_MANUAL.match(texto)
            if m and not b.lista:
                el.trozos = quitar_inicio(t, m.end())
                el.notas.append('quitado el número «%s» escrito a mano' % m.group(1))
                n = re.match(r'\d+', m.group(1).strip())
                if n:
                    el.datos['num_manual'] = int(n.group())
            return
    if zona == 'ideas':
        el.papel = 'texto_ideas'
        return
    # Estilos de título de Word, si la publicación lo pide: el primer «Título 1» es el título del
    # capítulo (Portadilla/Titulo, sin el punto final) y «Título 2/3/4» son ladillos de su nivel,
    # aunque no vayan en negrita.
    if el.datos.get('titulo_word') and len(texto) <= 400:
        el.papel = 'titulo'
        el.notas.append('estilo de Word «%s»: título del capítulo' % b.estilo_word)
        # «TÍTULO. Autores: …» en el mismo párrafo: los autores, en su párrafo detrás
        m = re.search(r'\s*\bAutor(?:es|as|a)?\s*:\s*', texto, re.I)
        if m and m.start() > 0:
            autores = quitar_inicio(t, m.end())
            if ''.join(x.texto for x in autores).rstrip().endswith('.'):
                autores = _quitar_final(autores, 1)
            el.datos['detras'] = Elemento('autores', autores, origen=el.origen, procedencia=el.procedencia,
                                          notas=['venía en el párrafo del título, tras «Autores:»'])
            t = el.trozos = _quitar_final(t, len(texto) - m.start())
        if ''.join(x.texto for x in t).rstrip().endswith('.'):
            el.trozos = _quitar_final(t, 1)
        return
    if ult and ult.papel == 'titulo' and ult.datos.get('titulo_word') and not el.datos.get('nivel_titulo') \
            and parece_autores(texto):
        el.papel = 'autores'            # los nombres, en su párrafo justo debajo del título
        return
    if el.datos.get('nivel_titulo') and corto and RE_VINETA_FALSA.match(texto) and not b.lista:
        el.datos['nivel_titulo'] = 0    # «- Plataforma…» con estilo de título: es una viñeta más
        el.notas.append('estilo de Word «%s», pero empieza por «%s»: viñeta' % (b.estilo_word, texto.strip()[0]))
    if el.datos.get('nivel_titulo') and corto:
        el.papel = 'ladillo%d' % el.datos['nivel_titulo']
        el.notas.append('estilo de Word «%s»' % b.estilo_word)
        return

    subr = _letras(t, lambda x: x.u)
    cursiva = _letras(t, lambda x: x.i)
    if ladillos_mayusculas_negrita and neg > 0.9 and corto and zona == 'texto' and not b.lista \
            and mayusculas(texto) > 0.9 and len(texto.split()) <= 12 and not texto.rstrip().endswith('.') \
            and sum(c.isalpha() for c in texto) > 3:
        # «INTRODUCCIÓN», «RESULTADOS:»: apartado (ladillo 1, en versales en la revista), sin «:»
        el.papel = 'ladillo1'
        el.datos['versales'] = True
        if texto.rstrip().endswith(':'):
            el.trozos = _quitar_final(t, len(texto) - len(texto.rstrip().rstrip(':')))
            el.notas.append('quitados los dos puntos del final')
        return
    if neg > 0.9 and corto and (subr > 0.5 or cuerpo_max(t) >= 14):
        el.papel = 'ladillo1'
        if mayusculas(texto) > 0.8:
            el.datos['versales'] = True
        return
    if neg > 0.9 and corto and el.datos.get('lista'):
        el.papel = 'negrita_lista'      # ladillo o viñeta: se decide para todo el capítulo
        return
    if neg > 0.9 and corto and texto.rstrip().endswith(':'):
        el.notas.append('frase de entrada en negrita: se deja como texto')
        el.papel = 'texto'
        m = RE_VINETA_FALSA.match(texto)
        if m and m.group(1) in '•·▪':
            # «• Corrección Óptica Habitual:» (sus viñetas debajo): sin el «•» escrito a mano
            el.trozos = quitar_inicio(t, m.end())
            el.notas.append('quitado el «%s» escrito a mano delante' % m.group(1))
        return
    if neg > 0.9 and corto and not texto.rstrip().endswith('.'):
        el.papel = 'ladillo3' if cursiva > 0.9 else 'ladillo2'
        return
    if neg > 0.9 and corto:
        el.papel = 'ladillo2'
        el.dudas.append('negrita corta acabada en punto: ¿ladillo o texto?')
        return
    if b.lista and el.datos.get('lista'):
        el.papel = 'lista_num' if b.lista[2] not in ('bullet', 'none', '') else 'vineta'
        return
    if RE_VINETA_FALSA.match(texto):
        el.papel = 'vineta'
        el.datos['falsa'] = RE_VINETA_FALSA.match(texto).group(1)
        el.trozos = quitar_inicio(t, RE_VINETA_FALSA.match(texto).end())
        el.notas.append('viñeta escrita a mano «%s» convertida en viñeta' % el.datos['falsa'])
        if el.datos['falsa'] == '.':
            el.dudas.append('párrafo que empieza por punto: ¿viñeta?')
        return
    if ladillos_mayusculas and corto and zona == 'texto' and not b.lista and mayusculas(texto) > 0.9 \
            and len(texto.split()) <= 12 and not texto.rstrip().endswith('.') and sum(c.isalpha() for c in texto) > 3:
        el.papel = 'ladillo1'
        el.notas.append('línea corta en mayúsculas: ladillo')
        return
    if neg > 0.9 and len(texto) > 120:
        el.dudas.append('párrafo largo entero en negrita')
    el.papel = 'texto'


def ids_figura(texto):
    """'Figura 5A. ... 5B: ...' → ['5A', '5B']; 'Figura 4 Algoritmo' → ['4']"""
    m = RE_FIGURA.match(texto)
    num, letra = m.group(1), (m.group(2) or '').upper()
    if letra and not re.match(r'^\s*Fig(?:ura|s)?\.?\s*\d+(?:\.\d+)*\s*[A-Za-z]{2,}', texto, re.I):
        ids = [num + letra]
        ids += [num + l.upper() for l in re.findall(r'(?:\b%s|[.;]\s*)([A-Za-z])\s*[:.]' % re.escape(num), texto[m.end():])
                if num + l.upper() not in ids]
        return ids
    return [num]


# ---- renumerar figuras y tablas con el número del capítulo -----------------------
# Una referencia: «Figura 16.10A», «Figuras 16.10A y 16.10B», «Tabla 16.1», «(Fig. 16.2)».
RE_REFERENCIAS = re.compile(r'\b(Fig(?:ura)?s?\.?|Tablas?|V[ií]deos?|Algoritmos?)(\s*)'
                            r'((?:\d+\.\d{1,2}(?!\d)[A-Za-z]?(?:\s*(?:,|y|e|-|–|a|al)\s*(?=\d))?)+)', re.I)


def _sustituir(trozos, cambios):
    """Cambia los tramos [(inicio, fin, texto nuevo)] del texto de los trozos; el texto nuevo
    toma el formato del primer carácter del tramo."""
    letras = [(c, t) for t in trozos for c in t.texto]
    for ini, fin, nuevo in sorted(cambios, reverse=True):
        t = letras[ini][1] if ini < len(letras) else trozos[-1]
        letras[ini:fin] = [(c, t) for c in nuevo]
    res = []
    for c, t in letras:
        if res and res[-1][1] is t:
            res[-1][0].append(c)
        else:
            res.append(([c], t))
    return [replace(t, texto=''.join(cs)) for cs, t in res]


def renumerar_referencias(elementos, nuevo):
    """Figuras y tablas numeradas con el capítulo del Word («Figura 16.3», el capítulo era el 16)
    pasan al número del capítulo actual («Figura 15.3»). El capítulo antiguo es el que llevan los
    pies y títulos de tabla; solo se cambian los números con ese prefijo detrás de «Figura»,
    «Tabla», «Vídeo»… (no «16.000 pacientes»). Devuelve el número antiguo, o None."""
    prefijos = [f.split('.')[0] for e in elementos if e.papel == 'pie_figura' for f in e.datos.get('figuras', []) if '.' in f]
    prefijos += [e.datos['numero'].split('.')[0] for e in elementos
                 if e.papel == 'titulo_tabla' and '.' in e.datos.get('numero', '')]
    if not prefijos:
        return None
    viejo = max(set(prefijos), key=prefijos.count)
    if viejo == str(nuevo):
        return None
    patron = re.compile(r'(?<![\d.,])%s\.(?=\d)' % re.escape(viejo))
    for e in elementos:
        texto = e.texto
        cambios = []
        for m in RE_REFERENCIAS.finditer(texto):
            for n in patron.finditer(m.group(3)):
                ini = m.start(3) + n.start()
                cambios.append((ini, ini + len(viejo), str(nuevo)))
        if cambios:
            e.trozos = _sustituir(e.trozos, cambios)
            e.notas.append('figuras y tablas %s.x renumeradas como %s.x' % (viejo, nuevo))
        if e.papel == 'titulo_tabla' and e.datos.get('numero', '').startswith(viejo + '.'):
            e.datos['numero'] = str(nuevo) + e.datos['numero'][len(viejo):]
    return viejo


def _tabla_sin_numero_de_capitulo(elementos):
    """«Tabla 4. Clasificación de Spaeth» entre la 4.3 y la 4.5 (o la última detrás de la 4.3):
    al autor se le olvidó el número; pasa a 4.4, con duda. Solo si las demás tablas llevan todas
    «4.x» y el hueco es justo ese. Después, las citas sin el número del capítulo («(tabla 3)»,
    «figura 7») pasan a «tabla 4.3» si existe, con duda."""
    tablas = [e for e in elementos if e.papel == 'titulo_tabla' and e.datos.get('numero')]
    nums = [e.datos['numero'] for e in tablas]
    con_punto = [n for n in nums if '.' in n]
    caps = {n.split('.')[0] for n in con_punto}
    if len(caps) == 1 and len(con_punto) >= 2 and len(con_punto) == len(nums) - 1:
        cap = next(iter(caps))
        k = nums.index(cap) if cap in nums else None
        nuevo = '%s.%d' % (cap, k + 1) if k is not None else None
        if nuevo and nuevo not in nums and all(nums[i] == '%s.%d' % (cap, i + 1) for i in range(len(nums)) if i != k):
            e = tablas[k]
            m = RE_TABLA.match(e.texto)
            e.trozos = _sustituir(e.trozos, [(m.start(1), m.end(1), nuevo)])
            e.datos['numero'] = nuevo
            nums[k] = nuevo
            e.dudas.append('el Word dice «Tabla %s»: numerada como %s' % (cap, nuevo))
    figs = [f for e in elementos if e.papel == 'pie_figura' for f in e.datos.get('figuras', [])]
    for palabra, lista in (('tabla', nums), ('figura', figs)):
        if not lista or any('.' not in n for n in lista):
            continue
        caps = {n.split('.')[0] for n in lista}
        if len(caps) != 1:
            continue
        cap = caps.pop()
        existen = {n.split('.', 1)[1] for n in lista}
        cita = re.compile(r'\b(%s)(\s+)(\d{1,2})(?![\d.,]?\d|[.,]?\s*[A-Za-z]?\d)(?![A-Za-z])' % palabra, re.I)
        for x in elementos:
            if x.papel in ('titulo_tabla', 'pie_figura'):
                continue
            cambios = [(c.start(3), c.end(3), '%s.%s' % (cap, c.group(3))) for c in cita.finditer(x.texto)
                       if c.group(3) in existen]
            if cambios:
                x.trozos = _sustituir(x.trozos, cambios)
                x.dudas.append('el Word cita %s sin el número del capítulo: cambiada a %s' % (
                    palabra, ', '.join(c[2] for c in cambios)))


# ---- cabecera de un artículo de revista ---------------------------------------
RE_RESUMEN = re.compile(r'^\s*(resumen|abstract|summary)\s*(?:/\s*(abstract|resumen|summary))?\s*([:.])?\s*', re.I)
RE_CLAVE = re.compile(r'^\s*(palabras?[\s-]+claves?|key[\s-]*words?)\s*(?:/\s*(key[\s-]*words?|palabras?[\s-]+claves?))?\s*([:.])?\s*', re.I)
RE_IDIOMA = re.compile(r'^\s*(espa[nñ]ol|castellano|english|ingl[eé]s)\s*:?\s*$', re.I)
# Etiquetas de formulario en un párrafo propio delante de los autores o de su centro («Autores»)
RE_ETIQUETA_CABECERA = re.compile(r'^\s*(autor(?:es|as)?|filiaci[oó]n(?:es)?|afiliaci[oó]n(?:es)?|centros?(?: de trabajo)?)\s*:?\s*$', re.I)
# Subtítulo del artículo (estilo de Word «Subtítulo»)
RE_ESTILO_SUBTITULO = re.compile(r'^sub\s*t[ií]?t?ulo|^subtitle', re.I)
SUPERINDICES = str.maketrans('⁰¹²³⁴⁵⁶⁷⁸⁹˒⁺⁻', '0123456789,+-')
RE_SUPERINDICES = re.compile('[⁰¹²³⁴⁵⁶⁷⁸⁹˒]+')
RE_TEXTO_ARTICULO = re.compile(r'^\s*texto\s+del\s+art[ií]culo\s*:?\s*$', re.I)
RE_CENTRO = re.compile(r'hospital|universi|cl[ií]nica|instituto|servicio|departament|facultad|centro\b|fundaci[oó]n|'
                       r'especialista|jubilad|correspondencia|correo|e-?mail|@', re.I)
RE_COMUNICACION = re.compile(r'^\s*el presente trabajo|(comunicaci[oó]n|p[oó]ster|ponencia)\b.*\b(presentad|expuest)', re.I)
RE_CONFLICTO = re.compile(r'conflictos?\s+de\s+inter|certifican?\s+que\s+este\s+trabajo|cesi[oó]n\s+de\s+derechos', re.I)
# Datos del envío del formulario de la revista («Sección de la revista:», «Financiación:»,
# «Conflicto de intereses:»…), antes del resumen: en Acta van al pie de la portadilla (2025 N.2)
RE_DATOS_ENVIO = re.compile(r'^\s*(secci[oó]n\s+de\s+la\s+revista|(?:fuentes?\s+de\s+)?financiaci[oó]n|'
                            r'conflictos?\s+de\s+inter[eé]s(?:es)?|originalidad|cesi[oó]n\s+de\s+derechos|'
                            r'recuento\s+de\s+palabras|comit[eé]\s+de\s+[eé]tica|aprobaci[oó]n\s+[eé]tica|'
                            r'consentimiento(?:\s+informado)?|inter[eé]s\s+comercial|presentaci[oó]n\s+previa|'
                            r'secci[oó]n(?:\s+propuesta)?(?=\s*:))\b[^:.\n]{0,40}[:.]', re.I)
# Datos del formulario que no se publican (en ningún número de la revista salen): recuentos
# de palabras, de figuras o de citas, «Versión: Definitiva» («Presentación previa en congreso:
# no» sí va: al pie con los datos del envío, usuario 2026-12-11)
RE_DATOS_FORMULARIO = re.compile(r'^\s*((?:n\.?\s*[ºo°]\.?|n[uú]mero)\s+de\s+palabras|recuento\s+de\s+palabras|'
                                 r'unidades\s+de\s+reproducci[oó]n|citas\s+bibliogr[aá]ficas\s*:|'
                                 r'versi[oó]n\s*:)', re.I)
# Rótulos de la hoja del formulario que no van («ACTA ESTRABOLÓGICA - COMUNICACIÓN CORTA»,
# «HOJA DE IDENTIFICACIÓN», «RESUMEN Y PALABRAS CLAVE»)
RE_ROTULO_FORMULARIO = re.compile(r'^\s*(acta\s+estrabol[oó]gica\b.{0,40}|hoja\s+de\s+identificaci[oó]n|'
                                  r'(resumen|abstract)\s+y\s+(palabras\s+clave|abstract|resumen|keywords))\s*:?\s*$', re.I)
# Campos rotulados del formulario: «Título en español: …», «Título en inglés: …»
RE_TITULO_ROTULADO = re.compile(r'^\s*t[ií]tulo(?:\s+en)?\s+(espa[nñ]ol|castellano|ingl[eé]s)\s*:\s*', re.I)
# «Afiliación: Hospital…», «Institución: …»: el centro con su rótulo delante
RE_CENTRO_ROTULADO = re.compile(r'^\s*(?:afiliaci[oó]n(?:es)?|filiaci[oó]n(?:es)?|instituci[oó]n(?:es)?|'
                                r'centros?(?:\s+de\s+trabajo)?)\s*:\s*(?=\S)', re.I)
# «Correspondencia:» solo, con el nombre y el correo en los párrafos de debajo
RE_ROTULO_CORRESPONDENCIA = re.compile(r'^\s*(?:autor(?:a|es)?\s+(?:para|de)\s+(?:la\s+)?)?correspondencia\s*:?\s*$', re.I)
# Filiación numerada a mano: «1. Servicio de Oftalmología…»
RE_FILIACION_NUMERADA = re.compile(r'^\s*(\d{1,2})[.)]?\s+(?=\S)')
# Bloque de declaraciones del final del Word (financiación, conflictos…): al pie de la portadilla
RE_DECLARACIONES = re.compile(r'^\s*declaraci[oó]n(?:es)?(?:\s+de\s+los\s+autores)?\s*:?\s*$', re.I)
# Datos de las declaraciones que no dicen nada: no van («No aplicable», «Pendiente de completar»,
# «Agradecimientos: Ninguno»)
RE_DECLARACION_VACIA = re.compile(r'^[^:]{1,60}:\s*(no\s+aplica(?:ble)?|pendiente\b.*|n/a)\s*\.?\s*$|'
                                  r'^\s*agradecimientos\s*:\s*ningun[oa]s?\s*\.?\s*$', re.I)
RE_LEYENDA_VIDEO = re.compile(r'^\s*leyendas?\s+del?\s+(?:los\s+)?v[ií]deos?\s*:?\s*$', re.I)
# La carta al editor que algunos mandan al final del Word: no se publica
RE_CARTA_EDITOR = re.compile(r'^\s*carta\s+(al\s+editor|de\s+presentaci[oó]n)\s*:?\s*$', re.I)
PALABRAS_ES = set('el la de que y en los las del se por con una su para es al lo como más sus fue'.split())
PALABRAS_EN = set('the of and to in is was that with for as by on his this from are an which were its'.split())
MINUSCULAS_NOMBRE = set('y e de del la las los da das do dos van von der di le i'.split())


def sin_espanol(texto):
    """Ni tildes ni eñes ni palabras frecuentes del español («Optic transplantation after
    pediatric cataract surgery»): un título en inglés con palabras que no están en la lista."""
    pal = re.findall(r'[a-záéíóúüñ]+', texto.lower())
    return bool(pal) and not re.search(r'[áéíóúñ¿¡]', texto.lower()) and not any(p in PALABRAS_ES for p in pal)


def ingles(texto):
    pal = re.findall(r'[a-záéíóúüñ]+', texto.lower())
    return sum(p in PALABRAS_EN for p in pal) > sum(p in PALABRAS_ES for p in pal)


def parece_autores(texto):
    """«Pablo Tejada González, Francisco Javier Ascaso Puyuelo¹…»: nombres propios."""
    if RE_CENTRO.search(texto) or len(texto) > 400 or texto.rstrip().endswith('.'):
        return False
    pal = re.findall(r'[^\W\d_]+', texto)
    pal = [p for p in pal if p.lower() not in MINUSCULAS_NOMBRE]
    return bool(pal) and sum(p[0].isupper() for p in pal) / len(pal) > 0.8


# ---- filiaciones de los autores ---------------------------------------------------------
RE_MARCA_SUP = re.compile(r'^[\d\s,;*†‡§#a-z]+$')       # llamadas voladas: «1,2», «*», «a»
RE_CORRESPONDENCIA = re.compile(r'correspondencia|correo|e-?mail|@', re.I)
RE_EMAIL = re.compile(r'\S+@\S+')


def es_centro(texto):
    """Nombra un centro de trabajo: «Hospital…», «Clínica Baviera», «Servicio de…» (con
    inicial mayúscula: «relevancia clínica» o el ladillo «RELEVANCIA CLÍNICA» no lo son) o un
    correo electrónico."""
    if RE_EMAIL.search(texto):
        return True
    return any(m.group()[0].isupper() and not m.group().isupper() for m in RE_CENTRO.finditer(texto))


RE_SEPARADOR = re.compile(r'\s*(?:[,;]|\s[–—-]\s|\.\s)\s*')


def _filtrar(trozos, quitar):
    """Los trozos sin los caracteres de las posiciones de `quitar` (conservan su formato)."""
    res, pos = [], 0
    for t in trozos:
        txt = ''.join(c for k, c in enumerate(t.texto, pos) if k not in quitar)
        pos += len(t.texto)
        if txt:
            if res and replace(res[-1], texto='') == replace(t, texto=''):
                res[-1] = replace(res[-1], texto=res[-1].texto + txt)
            else:
                res.append(replace(t, texto=txt))
    return res


def _quitar_tramos(trozos, patron, cond=lambda m: True):
    texto = ''.join(t.texto for t in trozos)
    quitar = set()
    for m in re.finditer(patron, texto):
        if cond(m):
            quitar.update(range(m.start(), m.end()))
    return _filtrar(trozos, quitar) if quitar else trozos


def solo_nombres(trozos):
    """«Alex Fonollosa,¹˒² Roberto Rodríguez (Hospital Cruces), Ana Gil, Servicio de
    Oftalmología, Hospital X» → «Alex Fonollosa, Roberto Rodríguez, Ana Gil»: sin llamadas
    voladas, sin paréntesis con el centro (o con números) y, en cada grupo separado por «;»,
    sin lo que va desde el primer tramo que es un centro de trabajo."""
    pos, quitar = 0, set()
    for t in trozos:                                    # llamadas voladas
        if t.pos == 'sup' and RE_MARCA_SUP.match(t.texto):
            quitar.update(range(pos, pos + len(t.texto)))
        pos += len(t.texto)
    trozos = _filtrar(trozos, quitar)
    trozos = _quitar_tramos(trozos, r'\s*\(([^()]*)\)',
                            lambda m: es_centro(m.group(1)) or re.fullmatch(r'[\d\s,*]+', m.group(1)))
    texto = ''.join(t.texto for t in trozos)
    quitar = set()
    for grupo in re.finditer(r'[^;]+', texto):          # cada grupo de autores, hasta «;»
        a = grupo.start()
        for m in list(RE_SEPARADOR.finditer(texto, grupo.start(), grupo.end())) + [None]:
            fin = m.start() if m else grupo.end()
            if es_centro(texto[a:fin]):          # desde su separador hasta el «;»
                quitar.update(range(desde if a > grupo.start() else a, grupo.end()))
                break
            desde, a = fin, m.end() if m else fin
    if quitar:          # los grupos ya solo tienen nombres: «Juan Pérez; Ana Gil» → con coma
        trozos = [replace(t, texto=t.texto.replace(';', ',')) for t in _filtrar(trozos, quitar)]
    # Limpieza: sin espacios dobles ni antes de coma, ni separadores al principio o al final
    trozos = _quitar_tramos(trozos, r'\s+(?=[,;])|(?<=\s)\s+|^[\s,;.]+|[\s,;.:]+$')
    return trozos


def _es_filiacion(e):
    t = e.texto.strip()
    if not t or len(t) > 400 or e.papel in ('titulo', 'capitulo', 'tabla', 'imagen', 'titulo_bibliografia'):
        return False
    if e.trozos and e.trozos[0].pos == 'sup' and RE_MARCA_SUP.match(e.trozos[0].texto):
        return bool(RE_CENTRO.search(t))        # «¹HOSPITAL…», con su llamada delante
    return es_centro(t) and len(t) < 250


def _quitar_filiaciones(elementos):
    """Norma para todas las publicaciones: de los autores solo interesan nombre y apellidos,
    no dónde trabajan. Se limpian los párrafos de autores y se quitan los de filiación que
    van justo debajo (en las revistas, el «centro», salvo la dirección de correspondencia)."""
    k = 0
    while k < min(len(elementos), 12):
        e = elementos[k]
        if e.papel in ('centro', 'filiacion') and not RE_CORRESPONDENCIA.search(e.texto):
            del elementos[k]
            continue
        if e.papel != 'autores':
            k += 1
            continue
        antes = e.texto
        e.trozos = solo_nombres(e.trozos)
        if e.texto != antes.strip().rstrip('.,;:'):
            e.notas.append('quitadas las filiaciones (antes: «%s»)' % antes.strip())
        while k + 1 < len(elementos) and _es_filiacion(elementos[k + 1]) \
                and not RE_CORRESPONDENCIA.search(elementos[k + 1].texto):
            e.notas.append('quitada la filiación «%s»' % elementos[k + 1].texto.strip())
            del elementos[k + 1]
        k += 1


def _superindices(trozos):
    """«Reche Sainz¹, … Silvestre³˒⁴»: las llamadas en caracteres volados de Unicode pasan a
    cifras con formato de superíndice (en la revista, el estilo Super)."""
    res = []
    for tr in trozos:
        pos = 0
        for m in RE_SUPERINDICES.finditer(tr.texto):
            if m.start() > pos:
                res.append(replace(tr, texto=tr.texto[pos:m.start()]))
            res.append(replace(tr, texto=m.group(0).translate(SUPERINDICES), pos='sup'))
            pos = m.end()
        if pos < len(tr.texto):
            res.append(replace(tr, texto=tr.texto[pos:]))
    return res


def _con_texto(e, papel, texto):
    """Elemento nuevo de la cabecera con un texto fijo («Resumen») y el formato del primer trozo."""
    base = e.trozos[0] if e.trozos else Trozo('')
    return Elemento(papel, [replace(base, texto=texto, b=False, i=False, u=False, pos='', nota=0, duda='')],
                    origen=e.origen, procedencia=e.procedencia)


RE_TITULO_CORTO = re.compile(r'^\s*t[ií]tulo\s+(?:abreviado|corto|de\s+cabecera)\s*:\s*', re.I)


def _autores_con_coma(trozos):
    """«Barbosa¹; Matos¹; … Fernandes¹,²˒; Lino¹˒³» (ya con las llamadas en superíndice) → con
    coma entre autores y sin coma volada al final de cada llamada. Devuelve (trozos, cambiado)."""
    # una coma suelta entre dos llamadas voladas es de la llamada: «¹,²» → «1,2» volado
    tr = list(trozos)
    for k in range(1, len(tr) - 1):
        if tr[k].pos != 'sup' and tr[k].texto.strip() == ',' and tr[k - 1].pos == 'sup' and tr[k + 1].pos == 'sup':
            tr[k] = replace(tr[k], texto=',', pos='sup')
    junto = []
    for x in tr:
        if junto and x.pos == 'sup' and junto[-1].pos == 'sup':
            junto[-1] = replace(junto[-1], texto=junto[-1].texto + x.texto)
        else:
            junto.append(x)
    cambiado = False
    for k, x in enumerate(junto):
        if x.pos == 'sup':
            sig = junto[k + 1].texto if k + 1 < len(junto) else ''
            if x.texto.rstrip().endswith(',') and (not sig.strip() or re.match(r'\s*[;,]', sig)):
                junto[k] = replace(x, texto=x.texto.rstrip().rstrip(','))
                cambiado = True
        elif ';' in x.texto:
            junto[k] = replace(x, texto=re.sub(r'\s*;\s*', ', ', x.texto))
            cambiado = True
    return [x for x in junto if x.texto], cambiado


def _rotulo_dato(texto):
    """«Financiación: ninguna» → «Financiación»; sin rótulo corto, el principio de la frase."""
    m = re.match(r'\s*([^:.]{1,45})[:.]', texto)
    if m:
        return m.group(1).strip()
    t = texto.strip()
    return t if len(t) <= 50 else t[:47].rstrip() + '…'


def _cabecera_articulo(elementos, autores_con_coma=False, pie_filiaciones=False, claves_minusculas=False):
    """Título, título en inglés, autores, centro, resumen, abstract y palabras clave del
    principio del artículo, con el orden de la revista (resumen y sus palabras clave; abstract
    y sus keywords). Cada autor lo manda a su manera: «Resumen/abstract:» con los dos idiomas
    seguidos, «Palabras clave/keywords:» con «ESPAÑOL:» e «INGLÉS:»… Las etiquetas del
    formulario («Texto del artículo:») se quitan."""
    titulo, titulo_ing, autores, centro, comunic, otros = [], None, [], [], [], []
    resumen = {'es': [], 'en': []}
    claves = {'es': None, 'en': None}
    fase, modo, idioma_clave, fin = 'titulo', None, None, len(elementos)
    forzado, subtitulo, n_filiacion = None, [], 0
    titulo_corto = None
    envio = []          # datos del envío (pie_filiaciones): al pie de la portadilla
    formulario = []     # datos del formulario que no se publican (recuentos…): fuera, con aviso
    rotulos_quitados = []
    declaraciones_vacias, declaraciones = [], []

    if pie_filiaciones:
        # «Declaraciones» al final del Word (Financiación:, Conflictos de intereses:…): al pie
        # de la portadilla con los datos del envío; los que no dicen nada, fuera (con aviso)
        for i in range(len(elementos) - 1, -1, -1):
            if RE_DECLARACIONES.match(elementos[i].texto) and i > len(elementos) // 2:
                j = i + 1
                while j < len(elementos) and re.match(r'^\s*[^:\n]{2,60}:\s*\S', elementos[j].texto) \
                        and elementos[j].papel not in ('imagen', 'tabla', 'titulo_bibliografia'):
                    j += 1
                bloque = elementos[i + 1:j]
                del elementos[i:j]
                for e in bloque:
                    if RE_DECLARACION_VACIA.match(e.texto.strip()):
                        declaraciones_vacias.append(e.texto.strip())
                        continue
                    e.papel = 'texto'
                    e.trozos = [replace(x, b=False) for x in e.trozos]
                    e.notas.append('venía en las declaraciones del final del Word')
                    declaraciones.append(e)
                break

    def clave(e, idioma, inicio):
        etiqueta = 'Palabras clave: ' if idioma == 'es' else 'Keywords: '
        n = _con_texto(e, 'palabras_clave', etiqueta)
        n.trozos += limpiar_bordes(quitar_inicio(e.trozos, inicio))[0]
        n.notas = list(e.notas)
        claves[idioma] = n

    k = 0
    while k < len(elementos):
        e = elementos[k]
        t = e.texto.strip()
        if e.papel in ('imagen', 'tabla', 'etiqueta_imagen', 'pie_figura', 'titulo_tabla', 'pie_tabla'):
            otros.append(e)
            k += 1
            continue
        if RE_TEXTO_ARTICULO.match(t):
            fin = k + 1
            break
        if fase in ('titulo', 'datos') and RE_ROTULO_FORMULARIO.match(t) and len(t) < 80:
            # Rótulo de la hoja del formulario: no va
            rotulos_quitados.append(t)
            k += 1
            continue
        if pie_filiaciones and fase in ('titulo', 'datos') and RE_DATOS_FORMULARIO.match(t):
            formulario.append(t)
            k += 1
            continue
        m = RE_TITULO_ROTULADO.match(t) if fase in ('titulo', 'datos') else None
        if m:
            # «Título en español: …» / «Título en inglés: …»: sin el rótulo
            e = replace(e, trozos=limpiar_bordes(quitar_inicio(e.trozos, len(e.texto) - len(e.texto.lstrip()) + m.end()))[0])
            e.notas.append('quitado el rótulo «%s»' % t[:m.end()].strip())
            if m.group(1).lower().startswith('ingl'):
                titulo_ing = e
            else:
                titulo.append(e)
            k += 1
            continue
        if pie_filiaciones and fase in ('titulo', 'datos') and RE_TITULO_CORTO.match(t) and len(t) < 200:
            # «Título abreviado: …»: el de la cornisa
            titulo_corto = t[RE_TITULO_CORTO.match(t).end():].strip().rstrip('.')
            k += 1
            continue
        if fase in ('titulo', 'datos') and RE_ETIQUETA_CABECERA.match(t):
            # «Autores» del formulario: no va; el párrafo siguiente es lo que anuncia
            forzado = 'autores' if RE_ETIQUETA_CABECERA.match(t).group(1).lower().startswith('autor') else 'centro'
            k += 1
            continue
        if fase == 'titulo' and titulo and not autores and titulo_ing is None \
                and RE_ESTILO_SUBTITULO.match(e.datos.get('estilo_word', '')):
            subtitulo.append(e)
            k += 1
            continue
        if forzado == 'autores' and not autores:
            autores.append(e)
            fase, forzado = 'datos', None
            k += 1
            continue
        if fase == 'datos' and autores and (forzado == 'centro' or e.papel == 'lista_num') \
                and not RE_RESUMEN.match(t) and not RE_CLAVE.match(t) \
                and not (pie_filiaciones and RE_DATOS_ENVIO.match(t)):
            # Filiaciones numeradas con la lista de Word («1. Servicio de…»): el número, volado
            if e.papel == 'lista_num':
                n_filiacion += 1
                e = replace(e, trozos=[replace(e.trozos[0], texto=str(n_filiacion), pos='sup', b=False, i=False),
                                       replace(e.trozos[0], texto=' ', pos='', b=False, i=False)] + e.trozos)
                e.datos['filiacion'] = True
            centro.append(e)
            k += 1
            continue
        m = RE_RESUMEN.match(t)
        if m and (m.end() == len(t) or m.group(3)):
            dos = m.group(2)
            modo = 'mixto' if dos else ('es' if m.group(1).lower() == 'resumen' else 'en')
            fase = 'resumen'
            resto = t[m.end():].strip()
            if resto:
                e = replace(e, trozos=limpiar_bordes(quitar_inicio(e.trozos, len(e.texto) - len(e.texto.lstrip()) + m.end()))[0])
                resumen['en' if (modo == 'en' or (modo == 'mixto' and ingles(resto))) else 'es'].append(e)
            k += 1
            continue
        m = RE_CLAVE.match(t)
        if m and (m.end() == len(t) or m.group(3)):
            resto = t[m.end():].strip()
            fase = 'claves'
            if m.group(2) and not resto:
                idioma_clave = 'mixto'
            else:
                idioma = 'en' if m.group(1).lower().startswith('key') else 'es'
                if resto:
                    clave(e, idioma, len(e.texto) - len(e.texto.lstrip()) + m.end())
                idioma_clave = idioma
            k += 1
            continue
        if fase == 'claves' and RE_IDIOMA.match(t):
            idioma_clave = 'en' if RE_IDIOMA.match(t).group(1).lower().startswith(('en', 'ing')) else 'es'
            k += 1
            continue
        if fase == 'claves' and idioma_clave and e.papel == 'texto' and len(t) < 400 \
                and (idioma_clave != 'mixto' or None in claves.values()):
            idioma = idioma_clave if idioma_clave != 'mixto' else ('es' if claves['es'] is None else 'en')
            if claves[idioma] is None:
                clave(e, idioma, 0)
                k += 1
                continue
        if fase in ('resumen', 'claves') and e.papel == 'texto' and modo and fase == 'resumen':
            resumen['en' if (modo == 'en' or (modo == 'mixto' and ingles(t))) else 'es'].append(e)
            k += 1
            continue
        if fase in ('resumen', 'claves'):
            fin = k
            break
        # Antes del resumen: títulos y datos del artículo.
        m = RE_CENTRO_ROTULADO.match(t)
        if titulo and m:
            # «Afiliación: Hospital…»: el centro, sin el rótulo
            e = replace(e, trozos=limpiar_bordes(quitar_inicio(e.trozos, len(e.texto) - len(e.texto.lstrip()) + m.end()))[0])
            e.notas.append('quitado el rótulo «%s»' % t[:m.end()].strip())
            centro.append(e)
            fase = 'datos'
        elif pie_filiaciones and titulo and RE_DATOS_ENVIO.match(t):
            envio.append(e)
        elif pie_filiaciones and envio and k and elementos[k - 1] is envio[-1] and t[:1].islower() \
                and not re.search(r'[.!?]\s*$', envio[-1].texto):
            # El mismo dato partido en dos párrafos en el Word («…ni» / «personales relacionados…»)
            ant = envio[-1]
            if ant.trozos and not ant.trozos[-1].texto.endswith(' '):
                ant.trozos.append(replace(ant.trozos[-1], texto=' '))
            ant.trozos += e.trozos
            ant.notas.append('juntado con el párrafo siguiente del Word (estaba partido)')
        elif pie_filiaciones and titulo and RE_CONFLICTO.search(t) and len(t) < 600:
            envio.append(e)         # «Los autores certifican que este trabajo…»: con los del envío
        elif RE_CONFLICTO.search(t):
            e.dudas.append('conflicto de intereses / originalidad: ¿va en la revista?')
            otros.append(e)
        elif RE_COMUNICACION.search(t):
            comunic.append(e)
        elif fase == 'titulo' and titulo and titulo_ing is None and not autores \
                and (ingles(t) or (sin_espanol(t) and len(t.split()) >= 3)):
            titulo_ing = e
        elif e.papel == 'autores' or (fase != 'titulo' or titulo) and not autores and parece_autores(t):
            autores.append(e)
            fase = 'datos'
        elif titulo and (RE_CENTRO.search(t) or re.match(r'^\s*\d', t) or (e.trozos and e.trozos[0].pos == 'sup')):
            centro.append(e)
            fase = 'datos'
        elif fase == 'titulo' and not titulo:
            titulo.append(e)
        elif fase == 'titulo' and titulo_ing is None and e.papel.startswith('ladillo'):
            titulo.append(e)            # título partido en varias líneas
        elif len(t) > 300 or e.papel.startswith('ladillo') or fase == 'datos' and not autores:
            fin = k                     # sin resumen: ya es el texto
            break
        else:
            e.dudas.append('al principio del artículo, entre el título y el texto: ¿qué es?')
            otros.append(e)
        k += 1
    else:
        fin = len(elementos)

    if not titulo:
        return elementos
    res = []
    t0 = titulo[0]
    trozos = []
    for n, e in enumerate(titulo):
        if n:
            trozos.append(replace(e.trozos[0], texto=' '))
        trozos += e.trozos
    for e in subtitulo:
        # «Título. Subtítulo» (así van en la revista: «Síndrome de Brown… Características…»)
        if not re.search(r'[.:?!]\s*$', ''.join(x.texto for x in trozos)):
            trozos.append(replace(trozos[-1], texto='.', b=False, i=False, pos=''))
        trozos.append(replace(e.trozos[0], texto=' ', b=False, i=False, pos=''))
        trozos += [replace(x, b=False) for x in e.trozos]
    res.append(Elemento('titulo', trozos, origen=t0.origen, procedencia=t0.procedencia,
                        notas=['título del artículo'] + (['juntadas %d líneas' % len(titulo)] if len(titulo) > 1 else []),
                        dudas=['subtítulo juntado al título: «%s»' % ' '.join(e.texto.strip() for e in subtitulo)] if subtitulo else []))
    if titulo_corto:
        res[-1].datos['titulo_corto'] = titulo_corto
    if titulo_ing is not None:
        titulo_ing.papel = 'titulo_ing'
        res.append(titulo_ing)
    for e in autores:
        e.papel = 'autores'
        e.trozos = _superindices(e.trozos)
        # «…, Federico G. Velez⁵.»: sin el punto final; y no es un ladillo (venía en negrita)
        if e.trozos and e.trozos[-1].texto.rstrip().endswith('.') and not re.search(r'\b[A-Z]\.\s*$', e.trozos[-1].texto):
            e.trozos[-1] = replace(e.trozos[-1], texto=e.trozos[-1].texto.rstrip()[:-1])
            if not e.trozos[-1].texto:
                e.trozos.pop()
        e.dudas = [d for d in e.dudas if not d.startswith('negrita corta')]
        if autores_con_coma:
            e.trozos, cambiado = _autores_con_coma(e.trozos)
            if cambiado:
                e.datos.setdefault('avisos', []).append(
                    'autores: en el Word separados por «⟪;⟫» o con una coma volada de más; puestos con coma, como en la revista')
    for e in centro:
        # Filiaciones numeradas («¹ Servicio de…»): en Acta van al pie de la portadilla
        e.papel = 'filiacion' if e.datos.get('filiacion') else 'centro'
        if pie_filiaciones and e.papel == 'centro' and e.trozos and e.trozos[0].pos == 'sup' \
                and re.fullmatch(r'[\d\s,*]+', e.trozos[0].texto) and e.trozos[0].texto.strip():
            # «¹ Escola Superior…» con su llamada volada (sin lista de Word): también al pie
            llamada = e.trozos[0]
            e.trozos = [replace(llamada, texto=llamada.texto.strip())] + \
                       ([replace(llamada, texto=' ', pos='')] if llamada.texto != llamada.texto.rstrip() else []) + e.trozos[1:]
            e.papel = 'filiacion'
    if pie_filiaciones:
        # «Correspondencia:» solo, con el nombre debajo: «Correspondencia: Nombre» (el correo,
        # en el párrafo siguiente, como venía)
        for i, e in enumerate(centro):
            if RE_ROTULO_CORRESPONDENCIA.match(e.texto) and i + 1 < len(centro) \
                    and not RE_EMAIL.search(centro[i + 1].texto) and not RE_FILIACION_NUMERADA.match(centro[i + 1].texto):
                nom = centro.pop(i + 1)
                e.trozos = [replace(x, b=False) for x in limpiar_bordes(e.trozos)[0]]
                if not e.texto.rstrip().endswith(':'):
                    e.trozos.append(replace(e.trozos[-1], texto=':'))
                e.trozos.append(replace(e.trozos[-1], texto=' '))
                e.trozos += [replace(x, b=False) for x in nom.trozos]
                e.notas.append('juntado con el nombre del párrafo siguiente del Word')
                break
        # «1. Servicio de…» numerada a mano (sin la lista de Word): al pie, con el número volado
        for e in centro:
            m = RE_FILIACION_NUMERADA.match(e.texto)
            if e.papel == 'centro' and m and es_centro(e.texto[m.end():]):
                resto = limpiar_bordes(quitar_inicio(e.trozos, m.end()))[0]
                e.trozos = [replace(resto[0], texto=m.group(1), pos='sup', b=False, i=False),
                            replace(resto[0], texto=' ', pos='', b=False, i=False)] + resto
                e.papel = 'filiacion'
        # «Autor de correspondencia: …»: al pie, detrás de las filiaciones (como en la revista;
        # con un solo centro sin llamada, el centro va debajo de los autores y la correspondencia
        # al pie igualmente: 2025 N.2, comunicaciones cortas)
        corr = [e for e in centro if e.papel == 'centro' and RE_CORRESPONDENCIA.search(e.texto)]
        for e in corr:
            e.papel = 'filiacion'
            e.notas.append('correspondencia: al pie de la portadilla, detrás de las filiaciones')
        centro = [e for e in centro if e not in corr] + corr
    envio += declaraciones          # detrás de los de la cabecera
    seccion_envio = [e for e in envio if re.match(r'\s*secci[oó]n\b', e.texto, re.I)]
    if seccion_envio:
        # «Sección de la revista: …», «Sección: …»: no va (la sección ya está en la portadilla)
        envio = [e for e in envio if e not in seccion_envio]
        res[0].datos.setdefault('avisos', []).append(
            'quitado del pie el dato de la sección (ya va en la portadilla): %s'
            % '; '.join('«⟪%s⟫»' % e.texto.strip() for e in seccion_envio))
    for e in envio:
        # Al pie, encima de las filiaciones; con línea en blanco entre uno y otro (2025 N.2)
        e.papel = 'filiacion'
        e.datos['envio'] = True
        e.dudas = [d for d in e.dudas if not d.startswith('conflicto de intereses')]
        e.notas.append('dato del envío: al pie de la portadilla')
    if envio:
        envio[0].datos.setdefault('avisos', []).append(
            'datos del envío (%d) al pie de la portadilla, encima de las filiaciones, como en 2025 N.2: %s'
            % (len(envio), ', '.join('«' + _rotulo_dato(e.texto) + '»' for e in envio)))
    if declaraciones_vacias:
        res[0].datos.setdefault('avisos', []).append(
            'quitad%s de las declaraciones del final %d dato%s sin contenido: %s'
            % ('o' if len(declaraciones_vacias) == 1 else 'os', len(declaraciones_vacias),
               '' if len(declaraciones_vacias) == 1 else 's', '; '.join('«⟪%s⟫»' % x for x in declaraciones_vacias)))
    if formulario:
        res[0].datos.setdefault('avisos', []).append(
            ('quitado 1 dato del formulario que no se publica: %s' if len(formulario) == 1 else
             'quitados %d datos del formulario que no se publican: %%s' % len(formulario))
            % ('; '.join('«⟪%s⟫»' % (x if len(x) < 90 else x[:87] + '…') for x in formulario)))
    if rotulos_quitados:
        res[0].notas.append('quitados los rótulos del formulario: %s' % ', '.join('«%s»' % x for x in rotulos_quitados))
    if titulo_corto and ' / ' in titulo_corto and ingles(titulo_corto.split(' / ', 1)[1]):
        # «Apoplejía hipofisaria… / Pituitary apoplexy…»: la cornisa, solo en español
        resto = titulo_corto.split(' / ', 1)[1]
        res[0].datos['titulo_corto'] = titulo_corto = titulo_corto.split(' / ', 1)[0].strip()
        res[0].datos.setdefault('avisos', []).append('título abreviado de la cornisa sin la parte en inglés «⟪%s⟫»' % resto)
    for e in comunic:
        e.papel = 'comunicacion'
    res += autores + envio + centro + comunic
    for idioma, rotulo in (('es', 'Resumen'), ('en', 'Abstract')):
        if resumen[idioma]:
            ref = resumen[idioma][0]
            res.append(_con_texto(ref, 'titulo_resumen', rotulo))
            for e in resumen[idioma]:
                e.papel = 'resumen' if idioma == 'es' else 'abstract'
                e.dudas = [d for d in e.dudas if not d.startswith('parece continuación')]
            res += resumen[idioma]
        if claves[idioma] is not None:
            if idioma == 'en':
                claves[idioma].papel = 'palabras_clave_en'     # «Keywords:», con el estilo del abstract si lo hay
            res.append(claves[idioma])
    res += otros
    cuerpo = elementos[fin:]
    nombre_titulo = re.sub(r'\W+', ' ', res[0].texto).strip().lower()
    for e in cuerpo[:3]:
        if e.papel.startswith('ladillo') and re.sub(r'\W+', ' ', e.texto).strip().lower() == nombre_titulo:
            e.dudas.append('repite el título del artículo: ¿quitar?')
    if (resumen['es'] or resumen['en']) and cuerpo and cuerpo[0].papel == 'texto':
        cuerpo[0].papel = 'primer_texto'
    if claves_minusculas:
        propios = _nombres_propios(cuerpo)
        for c in claves.values():
            if c is not None:
                _claves_en_minuscula(c, propios)
    return res + cuerpo


RE_PALABRA = re.compile(r"[^\W\d_][^\W_]*(?:[-'’][^\W_]+)*")


# Coma decimal en inglés: «0,5», «−0,25», «12,75», «0,125»; no «1,250» (puede ser millar en
# inglés), ni detrás de una letra o cifra («studies1,2»: llamadas), ni «(1,2)» (citas)
RE_COMA_DECIMAL = re.compile(r'(?<![\w.,/])(\d+),(\d+)(?![\d,])')


def _decimal_ingles(elementos):
    """Abstract, título en inglés y keywords: punto decimal (Acta, usuario 2026-12-23), con aviso."""
    cambios = []
    for e in elementos:
        if e.papel not in ('abstract', 'titulo_ing', 'palabras_clave_en') or not e.trozos:
            continue
        nuevos, hubo = [], False
        for tr in e.trozos:
            if tr.pos or tr.nota:            # llamadas voladas: no son decimales
                nuevos.append(tr)
                continue

            def punto(m):
                ent, dec = m.group(1), m.group(2)
                if ent != '0' and len(dec) == 3:
                    return m.group(0)                   # ¿millar? se deja
                ini, fin = m.start(), m.end()
                if tr.texto[max(0, ini - 1):ini] == '(' and re.match(r'(?:[,–-]\d+)*\)', tr.texto[fin:]):
                    return m.group(0)                   # «(1,2)»: citas
                cambios.append(m.group(0) + ' → ' + ent + '.' + dec)
                return ent + '.' + dec
            t = RE_COMA_DECIMAL.sub(punto, tr.texto)
            hubo = hubo or t != tr.texto
            nuevos.append(replace(tr, texto=t))
        if hubo:
            e.trozos = nuevos
            e.notas.append('punto decimal en inglés')
    if cambios:
        primero = next(e for e in elementos if e.papel in ('abstract', 'titulo_ing', 'palabras_clave_en'))
        primero.datos.setdefault('avisos', []).append(
            'en inglés, punto decimal (en español sigue la coma): %s' % ', '.join('«%s»' % c for c in dict.fromkeys(cambios)))


def _claves_sueltas(elementos):
    """Palabras clave que la cabecera no ha reconocido (Word con otro orden: la introducción antes
    del resumen, el abstract primero…): «PALABRAS CLAVE: a, b» en un párrafo, o el rótulo solo y
    la lista en el siguiente. También separadas por coma y en minúscula salvo la primera (Acta,
    usuario 2026-12-23), con aviso."""
    # Los párrafos de las listas no cuentan para los nombres propios (tras «·» todo va con mayúscula)
    listas = set()
    for k, e in enumerate(elementos):
        m = RE_CLAVE.match(e.texto)
        if m and not e.papel.startswith('palabras_clave'):
            listas.add(k if e.texto[m.end():].strip() else k + 1)
    propios, hechas = None, []
    for k, e in enumerate(elementos):
        if e.papel.startswith('palabras_clave') or e.papel in ('bibliografia', 'titulo_bibliografia', 'tabla', 'imagen'):
            continue
        t = e.texto
        m = RE_CLAVE.match(t)
        if not m:
            continue
        if propios is None:
            propios = _nombres_propios([x for i, x in enumerate(elementos) if i not in listas])
        resto = t[m.end():].strip()
        if resto and m.group(3) and len(resto) < 400:
            n, pre = m.end(), []
            for tr in e.trozos:                 # el rótulo, en sus trozos, sin tocar
                if n <= 0:
                    break
                pre.append(replace(tr, texto=tr.texto[:n]))
                n -= len(tr.texto)
            e.trozos = pre + quitar_inicio(e.trozos, m.end())
            antes = e.texto
            _claves_en_minuscula(e, propios, len(pre))
        elif not resto and k + 1 < len(elementos) and elementos[k + 1].papel == 'texto' \
                and 0 < len(elementos[k + 1].texto.strip()) < 400:
            e = elementos[k + 1]
            antes = e.texto
            _claves_en_minuscula(e, propios, 0)
        else:
            continue
        if e.texto != antes:
            hechas.append(e)
    if hechas:
        hechas[0].datos.setdefault('avisos', []).append(
            'palabras clave fuera de la cabecera (el Word tiene otro orden): separadas por coma y en minúscula salvo la primera; revisa que estén en su sitio')


def _nombres_propios(cuerpo):
    """Palabras que en el texto van con mayúscula en mitad de frase («síndrome de Möbius»,
    «técnica de Hummelsheim»): nombres propios, que conservan la mayúscula."""
    propios, minusculas = set(), set()
    for e in cuerpo:
        if e.papel not in ('texto', 'primer_texto', 'vineta', 'texto_caso'):
            continue
        for m in RE_PALABRA.finditer(e.texto):
            w = m.group()
            antes = e.texto[:m.start()].rstrip()
            if w[0].isupper() and antes and antes[-1] not in '.!?:¿¡«"(':
                propios.add(w)
            elif w.islower():
                minusculas.add(w)
    return {w for w in propios if w.lower() not in minusculas}      # «Estrabismo» suelto no


def _claves_en_minuscula(e, propios, n_rotulo=1):
    """«Palabras clave: Catarata; Lentes intraoculares; Miopía» → «Catarata, lentes
    intraoculares, miopía» (Acta): todas separadas por coma («;», «·», «/») y en minúscula salvo la primera; las
    siglas (LIO, OCT) y los nombres propios del texto (Möbius) se quedan como están."""
    antes, primera, guardadas = e.texto, True, []
    nuevos = list(e.trozos[:n_rotulo])       # el rótulo «Palabras clave: »
    # Todas separadas por coma (usuario 2026-12-23): «;» (MeSH), «·» y «•» («Síndrome de Möbius ·
    # Estrabismo»), y «/» si la lista no lleva otra cosa («plegamiento ajustable/recto lateral
    # /sagging eye»; una sola barra puede ser parte de un término)
    lista = ''.join(tr.texto for tr in e.trozos[n_rotulo:])
    barra = ',' not in lista and ';' not in lista and lista.count('/') >= 2
    rx_sep = r'\s*[;·•]\s*' + (r'|\s*/\s*' if barra else '')
    for tr in e.trozos[n_rotulo:]:
        def cambiar(m):
            nonlocal primera
            w = m.group()
            if primera:
                primera = False
                return w[0].upper() + w[1:]
            if w[0].isupper() and w[1:] == w[1:].lower() and len(w) > 1:
                if w in propios:
                    guardadas.append(w)
                    return w
                return w.lower()
            return w
        txt = re.sub(rx_sep, ', ', tr.texto)
        txt = re.sub(r'\s*,(?:\s*,)*[ \t]*', ', ', txt)          # «a ,b», «a,, b» → «a, b»
        nuevos.append(replace(tr, texto=RE_PALABRA.sub(cambiar, txt)))
    # la coma al final de un trozo y el espacio al principio del siguiente (cursivas): uno solo
    for i in range(max(n_rotulo, 1), len(nuevos)):
        if nuevos[i - 1].texto.endswith(' ') and nuevos[i].texto.startswith((' ', ',')):
            nuevos[i] = replace(nuevos[i], texto=re.sub(r'^[ \t]+', '', nuevos[i].texto))
            if nuevos[i].texto.startswith(','):        # «a » + «, b»
                nuevos[i - 1] = replace(nuevos[i - 1], texto=nuevos[i - 1].texto.rstrip(' '))
    # sin coma suelta al final («…, monovisión, »)
    while len(nuevos) > n_rotulo and re.search(r',\s*$', nuevos[-1].texto):
        t = re.sub(r',\s*$', '', nuevos[-1].texto)
        if t:
            nuevos[-1] = replace(nuevos[-1], texto=t)
            break
        nuevos.pop()
    e.trozos = nuevos
    if e.texto != antes:
        e.notas.append('palabras clave en minúscula (salvo la primera) y separadas por coma (antes: «%s»)' % antes.strip())
    if guardadas:
        e.datos.setdefault('avisos', []).append(
            'palabras clave: con mayúscula por ser nombres propios en el texto: %s'
            % ', '.join('«⟪%s⟫»' % w for w in dict.fromkeys(guardadas)))


# «fig. 4», «Fig.4», «figs. 4 y 5» y también sin punto («fig 4», usuario 2026-12-15); igual «tab. 2»
# → «Tabla 2», «alg. 1» → «Algoritmo 1», «vid. 1» → «Vídeo 1» y «cap. 3» → «Capítulo 3» (usuario
# 2026-12-15). «vid» y «cap» solo con punto: sin él son palabras («la vid», «CAP 3» = centro de salud).
_ESP = r'[\s\u00a0\u2009\u202f]'
RE_FIG_ABREVIADA = re.compile(r'\b(?:([Ff][Ii][Gg]|[Tt][Aa][Bb]|[Aa][Ll][Gg])(s?)(?:\.%s*|%s+)|([Vv][Ii][Dd]|[Cc][Aa][Pp])(s?)\.%s*)(?=\d)'
                              % (_ESP, _ESP, _ESP))


def _fig_abreviada(elementos):
    """«Fig. 3» / «fig 3» / «figs. 4 y 5» → «Figura 3» / «Figuras 4 y 5» entre paréntesis, y
    «figura 3» / «figuras 4 y 5» en el texto (con mayúscula al empezar frase); igual «tab. 2» →
    «Tabla 2» / «tabla 2», «alg. 1» → «Algoritmo 1», «vid. 1» → «Vídeo 1» y «cap. 3» →
    «Capítulo 3». No en la bibliografía. Usuario, 2026-12-11 y 2026-12-15; con aviso."""
    cuenta, primero = {}, None
    for e in elementos:
        if e.papel in ('bibliografia', 'titulo_bibliografia', 'imagen', 'tabla') or not e.trozos:
            continue
        texto = e.texto
        cambios = []
        for m in RE_FIG_ABREVIADA.finditer(texto):
            antes = texto[:m.start()]
            entre_parentesis = antes.count('(') > antes.count(')')
            inicio_frase = not antes.strip() or re.search(r'[.!?:]\s*$', antes) is not None
            palabra = {'fig': 'figura', 'tab': 'tabla', 'alg': 'algoritmo', 'vid': 'vídeo', 'cap': 'capítulo'}[(m.group(1) or m.group(3)).lower()]
            if entre_parentesis or inicio_frase:
                palabra = palabra[0].upper() + palabra[1:]
            nuevo = palabra + ('s' if (m.group(2) or m.group(4)) else '') + ' '
            cambios.append((m.start(), m.end(), nuevo))
            clave = '«%s» → «%s»' % (m.group().strip(), nuevo.strip())
            cuenta[clave] = cuenta.get(clave, 0) + 1
        if cambios:
            e.trozos = _sustituir(e.trozos, cambios)
            e.notas.append('abreviatura de figura, tabla, algoritmo, vídeo o capítulo desarrollada')
            primero = primero or e
    if primero:
        primero.datos.setdefault('avisos', []).append(
            'abreviatura de figura, tabla, algoritmo, vídeo o capítulo desarrollada (entre paréntesis con mayúscula, «Figura», «Tabla», «Algoritmo», «Vídeo», «Capítulo»; en el texto, en minúscula): %s'
            % ', '.join('%s%s' % (k, ' (×%d)' % n if n > 1 else '') for k, n in cuenta.items()))


RE_CITA_MAYUSCULAS = re.compile(r'\b(FIGURA|TABLA|V[IÍ]DEO|ALGORITMO)(S?)(?=\s+\d)')
CITA_NORMAL = {'FIGURA': 'figura', 'TABLA': 'tabla', 'VIDEO': 'vídeo', 'VÍDEO': 'vídeo', 'ALGORITMO': 'algoritmo'}


def _citas_en_mayusculas(elementos):
    """«(FIGURA 8.3 y VIDEO 8.1)» → «(Figura 8.3 y Vídeo 8.1)»; en el texto, «figura 8.3». Solo en
    párrafos escritos en minúscula: las notas del autor en MAYÚSCULAS («ESPACIO PARA CÓDIGO QR
    VÍDEO 8.1») se quedan como están. No en la bibliografía. Monografías SEG cap. 8, 2026-12-14;
    para todas, con aviso."""
    cuenta, primero = {}, None
    for e in elementos:
        if e.papel in ('bibliografia', 'titulo_bibliografia', 'imagen', 'tabla') or not e.trozos:
            continue
        texto = e.texto
        # Nota del autor en MAYÚSCULAS: sin minúsculas («Traumatismos (FIGURA 8.9).» sí las tiene).
        # Con siglas puede haber más mayúsculas que minúsculas y no ser una nota («VIDEO 14.3:
        # Cirugía con ELIOS (ELT).», SEG cap. 13)
        if not re.search(r'[a-záéíóúüñ]{3}', texto):
            continue
        cambios = []
        for m in RE_CITA_MAYUSCULAS.finditer(texto):
            antes = texto[:m.start()]
            entre_parentesis = antes.count('(') > antes.count(')')
            inicio_frase = not antes.strip() or re.search(r'[.!?:]\s*$', antes) is not None
            palabra = CITA_NORMAL[m.group(1)] + ('s' if m.group(2) else '')
            if entre_parentesis or inicio_frase:
                palabra = palabra[0].upper() + palabra[1:]
            cambios.append((m.start(), m.end(), palabra))
            clave = '«%s» → «%s»' % (m.group(), palabra)
            cuenta[clave] = cuenta.get(clave, 0) + 1
        if cambios:
            e.trozos = _sustituir(e.trozos, cambios)
            e.notas.append('cita en mayúsculas pasada a minúscula')
            primero = primero or e
    if primero:
        primero.datos.setdefault('avisos', []).append(
            'citas en mayúsculas pasadas a minúscula (entre paréntesis «Figura», en el texto «figura»): %s'
            % ', '.join('%s%s' % (k, ' (×%d)' % n if n > 1 else '') for k, n in cuenta.items()))


def _poner_punto_final(e):
    """Punto al final del último trozo con texto (quitando los espacios del final)."""
    from dataclasses import replace as _rep
    for i in range(len(e.trozos) - 1, -1, -1):
        if e.trozos[i].texto.strip():
            e.trozos[i] = _rep(e.trozos[i], texto=e.trozos[i].texto.rstrip() + '.')
            e.trozos[i + 1:] = [t for t in e.trozos[i + 1:] if t.texto.strip()]
            e.notas.append('punto final añadido (seguía otro párrafo del pie)')
            return


# ---- Correcciones de los autores que no deben volver a salir (Acta, 2026-12-14) ----------
RE_COLS = re.compile(r'\bcols\b(?!\.)')
RE_GRADO_ORDINAL = re.compile(r'(?<=\d)º')
RE_COMPUESTO_MUSCULO = re.compile(r'\b([Mm])úsculo(?=[a-záéíóúñ]{3,})')
RE_EEUU = re.compile(r'\bEE\.?\s?UU\b\.?')
PAISES = ('España', 'Portugal', 'Francia', 'Italia', 'Alemania', 'Reino Unido', 'Irlanda', 'Suiza',
          'Bélgica', 'Países Bajos', 'EE. UU.', 'Estados Unidos', 'Canadá', 'México', 'Cuba',
          'Guatemala', 'Costa Rica', 'Panamá', 'Colombia', 'Venezuela', 'Ecuador', 'Perú', 'Bolivia',
          'Chile', 'Argentina', 'Uruguay', 'Paraguay', 'Brasil', 'República Dominicana', 'Puerto Rico')
RE_PAIS_TRAS_PUNTO = re.compile(r'(?<=[^\s.,])\.\s+(%s|EE\.?\s?UU)\.?\s*$' % '|'.join(re.escape(p) for p in PAISES))
PIES_PUNTO_Y_COMA = ('pie_figura', 'pie_tabla', 'titulo_tabla', 'pie_video')
SIN_ORTO_AUTOR = ('bibliografia', 'titulo_bibliografia', 'imagen', 'tabla', 'palabras_clave',
                  'palabras_clave_en')


def _grado(m, texto):
    """¿«º» tras la cifra es un grado («30º», «7,5º de», «45º)») y no un ordinal («2º paciente»)?"""
    ini = m.start()
    while ini > 0 and (texto[ini - 1].isdigit() or texto[ini - 1] in ',.'):
        ini -= 1
    cifra = texto[ini:m.start()].strip('.,')
    if len(cifra) >= 2 or not cifra.isdigit():
        return True                                     # «30º», «7,5º»: grados
    resto = texto[m.end():]
    if not resto or not resto[0].isspace():
        return True                                     # «5º.», «5ºC», «5º)»
    sig = re.match(r'\s+(\w+)', resto)
    return bool(sig and sig.group(1).lower() in ('de', 'a', 'y', 'o', 'e', 'en', 'hacia', 'con', 'sin'))


def _ortotipografia_autor(elementos, sustituciones):
    """Lo que los autores del Acta corrigieron en galeradas (2026-12-14), para todas:
    «cols» → «cols.»; «30º» (ordinal) → «30°» (grado); «músculotendinoso» → «musculotendinoso»
    (el primer elemento de un compuesto pierde la tilde); «EEUU»/«EE.UU.» → «EE. UU.»; en las
    filiaciones, «Palma de Mallorca. España.» → «Palma de Mallorca, España.»; «; Adaptado de…»
    (en los pies: punto y coma y luego mayúscula que no es nombre propio) → «. Adaptado de…». Y las
    sustituciones de la publicación ([reglas] sustituciones: Acta «recto medial» → «recto
    medio»). Con aviso."""
    cuenta, primero = {}, None
    # Nombres propios: palabras con mayúscula en mitad de frase en algún sitio del texto
    propios = set()
    for e in elementos:
        if e.papel in ('imagen', 'tabla'):
            continue
        for m in re.finditer(r'(?<=[a-záéíóúñ,] )([A-ZÁÉÍÓÚÑ][\w-]+)', e.texto):
            propios.add(m.group(1))
    reglas_sust = [(re.compile(r'\b%s\b' % re.escape(k), re.I), v) for k, v in sustituciones.items()]

    def contar(clave):
        cuenta[clave] = cuenta.get(clave, 0) + 1

    for e in elementos:
        if e.papel in SIN_ORTO_AUTOR or not e.trozos:
            continue
        texto = e.texto
        if re.match(r'\s*(palabras clave|keywords?|key words)\b', texto, re.I):
            continue
        cambios = []
        for m in RE_COLS.finditer(texto):
            cambios.append((m.start(), m.end(), 'cols.')); contar('«cols» → «cols.»')
        for m in RE_GRADO_ORDINAL.finditer(texto):
            if _grado(m, texto):
                cambios.append((m.start(), m.end(), '°')); contar('«º» tras cifra → «°»')
        for m in RE_COMPUESTO_MUSCULO.finditer(texto):
            nuevo = m.group(1) + 'usculo'
            cambios.append((m.start(), m.end(), nuevo)); contar('«músculo…» → «musculo…» (compuesto)')
        for m in RE_EEUU.finditer(texto):
            if m.group() != 'EE. UU.':
                cambios.append((m.start(), m.end(), 'EE. UU.')); contar('«%s» → «EE. UU.»' % m.group())
        # Solo en pies (en el texto, «…estéril; Corza no publica…» es un nombre propio)
        for m in re.finditer(r';\s+([A-ZÁÉÍÓÚÑ][a-záéíóúñ]+)\b', texto) if e.papel in PIES_PUNTO_Y_COMA else ():
            if m.group(1) not in propios:
                cambios.append((m.start(), m.start() + 1, '.')); contar('«; %s» → «. %s»' % (m.group(1), m.group(1)))
        for rx, nuevo in reglas_sust:
            for m in rx.finditer(texto):
                pon = nuevo[0].upper() + nuevo[1:] if m.group()[0].isupper() else nuevo
                if m.group() != pon:
                    cambios.append((m.start(), m.end(), pon)); contar('«%s» → «%s»' % (m.group(), pon))
        if e.papel in ('filiacion', 'centro'):
            m = RE_PAIS_TRAS_PUNTO.search(texto)
            if m:
                cambios.append((m.start(), m.start() + 1, ',')); contar('filiación «. %s» → «, %s»' % (m.group(1), m.group(1)))
        if cambios:
            # sin solapes: se queda el primero de cada tramo
            limpios, fin_ant = [], -1
            for c in sorted(cambios):
                if c[0] >= fin_ant:
                    limpios.append(c)
                    fin_ant = max(c[1], c[0] + 1)
            e.trozos = _sustituir(e.trozos, limpios)
            e.notas.append('correcciones ortotipográficas de los autores')
            primero = primero or e
    if primero:
        primero.datos.setdefault('avisos', []).append(
            'correcciones de estilo (pedidas por autores en galeradas): %s'
            % ', '.join('%s%s' % (k, ' (×%d)' % n if n > 1 else '') for k, n in cuenta.items()))


# Llamadas a figura, tabla, vídeo, algoritmo y capítulo en español, inglés, portugués, francés e italiano,
# en singular y plural, seguidas de su número («3», «12.1», «A1»).
RE_CITA_MINUSCULA = re.compile(
    r'(?<!\w)(figuras?|figures?|figur[ae]|tablas?|tables?|tabelas?|tableaux?|tabell[ae]'
    r'|v[ií]d[eé]os?|algoritmos?|algorithms?|algorithmes?|algoritm[oi]'
    r'|cap[ií]tulos?|chapters?|chapitres?|capitol[oi])'
    r'(?=[\s\u00a0\u2009\u202f]+[A-Z]?\d)')


def _citas_entre_parentesis(elementos):
    """Entre paréntesis, «figura», «tabla», «vídeo», «algoritmo» y «capítulo» (plurales, con tilde
    o sin ella, y en otros idiomas) van con mayúscula: «(ver figura 3)» → «(ver Figura 3)», «(video 1)» →
    «(Video 1)», «(tablas A1 y A2)» → «(Tablas A1 y A2)». Solo seguidas de su número (una
    llamada; «(algoritmo de tratamiento)» no). La tilde se deja como venga. Fuera de paréntesis
    no se tocan. No en la bibliografía. Usuario, 2026-12-15: para todas las publicaciones, con aviso."""
    cuenta, primero = {}, None
    for e in elementos:
        if e.papel in ('bibliografia', 'titulo_bibliografia', 'imagen', 'tabla') or not e.trozos:
            continue
        texto = e.texto
        cambios = []
        for m in RE_CITA_MINUSCULA.finditer(texto):
            antes = texto[:m.start()]
            if antes.count('(') <= antes.count(')'):
                continue
            palabra = m.group()[0].upper() + m.group()[1:]
            cambios.append((m.start(), m.start() + 1, palabra[0]))
            clave = '«%s» → «%s»' % (m.group(), palabra)
            cuenta[clave] = cuenta.get(clave, 0) + 1
        if cambios:
            e.trozos = _sustituir(e.trozos, cambios)
            e.notas.append('llamada entre paréntesis con mayúscula')
            primero = primero or e
    if primero:
        primero.datos.setdefault('avisos', []).append(
            'llamadas entre paréntesis con mayúscula: %s'
            % ', '.join('%s%s' % (k, ' (×%d)' % n if n > 1 else '') for k, n in cuenta.items()))


# Papeles que no van en español o no se tocan: bibliografía, resumen en inglés, imágenes, tablas
NO_ESPANOL = ('bibliografia', 'titulo_bibliografia', 'imagen', 'tabla', 'abstract', 'titulo_ing',
              'palabras_clave_en')


def _video_con_tilde(elementos):
    """«video» → «vídeo» en todas sus formas («Video», «VIDEO», «videos», «VIDEOS»): los textos son
    en español (usuario, 2026-12-16, SEG cap. 13), también en las celdas de las tablas. No
    «videoartículo» ni lo que va en inglés. Para todas las publicaciones, sin aviso (usuario)."""
    def con_tilde(m):
        v, ideo, s = m.group(1), m.group(2), m.group(3)
        return v + ('Í' if ideo[0] == 'I' else 'í') + ideo[1:] + s

    def cambiar(x):
        """x: un elemento o un párrafo de una celda (los dos tienen trozos y texto)."""
        cambios = [(m.start(), m.end(), con_tilde(m))
                   for m in re.finditer(r'\b([Vv])(ideo|IDEO)([sS]?)\b', x.texto)]
        if cambios:
            x.trozos = _sustituir(x.trozos, cambios)
        return bool(cambios)

    for e in elementos:
        if e.papel == 'tabla' and e.tabla:
            for fila in e.tabla.filas:
                for celda in fila:
                    for p in celda:
                        if p.trozos and cambiar(p):
                            e.notas.append('«video» → «vídeo» en una celda')
            continue
        if e.papel in NO_ESPANOL or not e.trozos:
            continue
        if cambiar(e):
            e.notas.append('«video» → «vídeo»')


RE_CITA_CAPITULO = re.compile(r'(?i)\bcap[íi]tulos?\s+(\d+)')
RE_CITA_VIDEO = re.compile(r'(?i)\bv[ií]deos?\s+(\d+(?:\.\d+)?)')
RE_PIE_VIDEO_TEXTO = re.compile(r'(?i)^\s*v[ií]deo\s+(\d+(?:\.\d+)?)\s*[:.]\s*(.*)')


def dudas_de_referencias(elementos, viejo=None, nuevo=None):
    """Dudas para quien maqueta (usuario, 2026-12-16, SEG caps. 10 y 13); devuelve los avisos.
    - Si el Word venía con la numeración antigua de capítulos (viejo ≠ nuevo), cada «capítulo N»
      del texto: puede remitir a la numeración antigua.
    - Una cita «vídeo N» en un apartado (entre ladillos) distinto del de su QR («Vídeo N: …», de una
      tabla «QR | …» del Word, que el autor pone en el apartado del vídeo): ha citado el vídeo
      equivocado. Los pies de vídeo no cuentan: pueden ir en otro sitio (Acta)."""
    avisos = []
    if viejo and nuevo and viejo != nuevo:
        n = 0
        for e in elementos:
            if e.papel in NO_ESPANOL or e.papel in ('capitulo', 'titulo'):
                continue
            citas = ['«%s»' % m.group(0) for m in RE_CITA_CAPITULO.finditer(e.texto)]
            if citas:
                e.dudas.append('%s: el Word estaba numerado como capítulo %s (ahora %s); comprueba que remite '
                               'al capítulo correcto del libro' % (', '.join(citas), viejo, nuevo))
                n += len(citas)
        if n:
            avisos.append('citas a otros capítulos marcadas como duda (el Word tenía la numeración antigua): %d' % n)
    # Apartado de cada párrafo y los vídeos que tienen su QR en cada uno
    apartado, titulos, pies = 0, {0: '(principio)'}, {}
    donde = []
    for e in elementos:
        if e.papel in ('ladillo1', 'ladillo2', 'ladillo3'):
            apartado += 1
            titulos[apartado] = e.texto.strip()
        donde.append(apartado)
        m = RE_PIE_VIDEO_TEXTO.match(e.texto) if e.datos.get('nota_maqueta') else None
        if m:
            t = m.group(2).strip()
            if len(t) > 60:
                t = t[:60].rsplit(' ', 1)[0].rstrip(' ,.;:') + '…'
            pies.setdefault(m.group(1), (apartado, t, e))
    malas = 0
    for e, ap in zip(elementos, donde):
        if e.papel in NO_ESPANOL:
            continue
        for m in RE_CITA_VIDEO.finditer(e.texto):
            num = m.group(1)
            if num not in pies or pies[num][2] is e or pies[num][0] == ap:
                continue
            aqui = ['%s («%s»)' % (k, t) for k, (a, t, _) in pies.items() if a == ap]
            e.dudas.append('cita el vídeo %s («%s»), que está en el apartado «%s»%s: ¿es el vídeo correcto?'
                           % (num, pies[num][1], titulos[pies[num][0]],
                              '; en este apartado está el vídeo ' + ', '.join(aqui) if aqui else ''))
            malas += 1
    if malas:
        avisos.append('citas a vídeos que están en otro apartado, marcadas como duda: %d' % malas)
    return avisos


def _huecos_bibliografia(elementos):
    """Bibliografía numerada a mano con saltos («1, 2, 4, 5»): en la maqueta la numeración es
    automática y a partir del hueco no cuadra con las citas del texto. Aviso y duda."""
    refs = [e for e in elementos if e.papel == 'bibliografia']
    nums = [e.datos.get('num_manual') for e in refs]
    if len(refs) < 2 or None in nums or nums == list(range(1, len(nums) + 1)):
        return
    # La que falta, pegada al final de la anterior sin salto de párrafo («…PMC5023806.3. Hayashi
    # K, …»): se separa
    for k in range(1, len(refs)):
        if nums[k] == nums[k - 1] + 2:
            falta = nums[k - 1] + 1
            texto = refs[k - 1].texto
            m = None
            for m in re.finditer(r'(?<=[.\s])\s*%d\s*\.\s+(?=[A-ZÁÉÍÓÚÑ][^\s,]+\s+[A-Z]{1,3}\b)' % falta, texto):
                pass
            if m and m.start() > 20:
                ant = refs[k - 1]
                nueva = Elemento('bibliografia', limpiar_bordes(quitar_inicio(ant.trozos, m.end()))[0],
                                 origen=ant.origen, procedencia=ant.procedencia, datos={'num_manual': falta})
                ant.trozos = _quitar_final(ant.trozos, len(texto.rstrip()) - m.start())
                nueva.notas.append('venía pegada al final de la %d, sin salto de párrafo' % nums[k - 1])
                ant.datos.setdefault('avisos', []).append(
                    'bibliografía: la %d venía pegada al final de la %d en el Word («⟪…%s⟫»); separadas'
                    % (falta, nums[k - 1], texto[max(0, m.start() - 15):m.end() + 12].strip()))
                elementos.insert(elementos.index(ant) + 1, nueva)
                return _huecos_bibliografia(elementos)
    for k, (e, n) in enumerate(zip(refs, nums)):
        if n != k + 1:
            faltan = [str(x) for x in range(k + 1, n)]
            que = ('falta%s la %s' % ('n' if len(faltan) > 1 else '', ', '.join(faltan)) if faltan
                   else 'la numeración no sigue')
            e.dudas.append('en el Word era la %d; aquí queda como %d: revisar las citas' % (n, k + 1))
            e.datos.setdefault('avisos', []).append(
                'bibliografía numerada a mano en el Word con saltos (%s: %s); con la numeración automática, '
                'desde la «%d» no cuadra con las citas del texto: revisar' % (que, ', '.join(map(str, nums)), n))
            return


def _leyenda_videoarticulo(elementos):
    """«Leyenda del vídeo» y su texto, al final del Word del videoartículo: no van (en la
    revista el vídeo va con su rótulo y el fotograma, sin leyenda). Se quitan con aviso."""
    for i, e in enumerate(elementos):
        if RE_LEYENDA_VIDEO.match(e.texto):
            j = i + 1
            while j < len(elementos) and elementos[j].papel in ('texto', 'primer_texto', 'pie_figura', 'pie_video') \
                    and not RE_DECLARACIONES.match(elementos[j].texto):
                j += 1
            quitado = [x.texto.strip() for x in elementos[i + 1:j]]
            del elementos[i:j]
            if elementos:
                elementos[0].datos.setdefault('avisos', []).append(
                    'quitada la leyenda del vídeo (en la revista el vídeo va sin leyenda): «⟪%s⟫»'
                    % (' '.join(quitado)[:160] + ('…' if len(' '.join(quitado)) > 160 else '')))
            return


# ---- Comentarios a la literatura (Acta Estrabológica) ------------------------
# La cita del artículo comentado: «… J AAPOS. 2026 Jun;30(3):104841.», «Am J Ophthalmol
# 2026;292: 297–306.», «Children (Basel). 2026 Jun 14;13(6):818.»: año y, cerca, volumen o páginas.


# ---- Foro de casos clínicos (Acta Estrabológica) ------------------------------
def _abrir_recuadros(bloques):
    """Las tablas de una sola celda (recuadros sombreados del Word con la discusión de los
    panelistas) se deshacen en sus párrafos, que se marcan con el número del recuadro."""
    res, n = [], 0
    for b in bloques:
        if isinstance(b, Tabla) and len(b.filas) == 1 and len(b.filas[0]) == 1:
            n += 1
            for p in b.filas[0][0]:
                p.indice = b.indice
                p.recuadro = n
                res.append(p)
        else:
            res.append(b)
    return res


def _url_de_enlaces(b, elementos):
    """Párrafo con hipervínculo («Enlace a vídeo cover test alterno»): en papel no se puede
    pinchar, así que detrás va la dirección en su párrafo (como en 2026 N.1). El párrafo es
    texto, no el pie de la imagen de encima."""
    e = elementos[-1] if elementos else None
    urls = [u for u in b.enlaces if u not in b.texto]
    if e is None or e.origen != b.indice or not urls or e.papel in ('imagen', 'tabla'):
        return
    if e.papel == 'pie_figura':
        e.papel = 'texto'
        e.datos.pop('sin_numero', None)
    if e.papel == 'texto' and e.texto.strip() and not re.search(r'[:.;,]\s*$', e.texto):
        e.trozos = limpiar_bordes(e.trozos)[0] + [replace(e.trozos[-1], texto=':', b=False, i=False, u=False, pos='')]
    for u in urls:
        elementos.append(Elemento('texto', [Trozo(u)], origen=e.origen, procedencia=e.procedencia,
                                  notas=['dirección del hipervínculo del párrafo de antes']))
    e.datos.setdefault('avisos', []).append('enlace del Word «%s»: puesta debajo su dirección (%s)'
                                            % (e.texto.strip().rstrip(':'), ', '.join(urls)))


RE_CASO_CLINICO = re.compile(r'^\s*caso\s+cl[ií]nico\s*:?\s*$', re.I)
RE_MODERADOR = re.compile(r'^\s*moderador(?:a|es|as)?\s*:\s*', re.I)
RE_PANELISTAS = re.compile(r'^\s*panelistas?\s*:\s*', re.I)
RE_TRATAMIENTO = re.compile(r'^\s*(?:dra?|prof(?:esora?)?)\.?\s+', re.I)
SANGRAR_AQUI_FORO = ''      # = icml.SANGRAR_AQUI: «Sangrar hasta aquí» de InDesign


def _cabecera_foro(elementos):
    """Foro de casos clínicos (Acta, como 2025 N.2 y 2026 N.1):
    - arriba, «CASO CLÍNICO» (no va: el rótulo de la sección lo pone la portadilla), el título,
      «Moderador: Dr. …» (autores) y «Panelistas:» con un nombre por línea (centro, en un
      párrafo: «Panelistas: ⇥Dra. …↵Dr. …», con «Sangrar hasta aquí»);
    - en cada recuadro, la pregunta del principio es ladillo 1 (sus líneas, con salto de línea
      forzado) y el nombre de cada panelista, ladillo 3; si a un panelista se le hacen varias
      preguntas, él va en ladillo 1 (negrita cursiva) y las preguntas en ladillo 2;
    - las referencias dentro de una respuesta («Referencias: 1. …») no van: la bibliografía es
      la del final, con el rótulo «Bibliografía»;
    - las imágenes se numeran por orden («Figura N.» + su pie del Word, o solo el número y una
      duda para escribirlo)."""
    avisos = []
    res, k = [], 0
    titulo = moderador = panel = None
    nombres = []
    while k < len(elementos):
        e, t = elementos[k], elementos[k].texto.strip()
        if e.datos.get('nivel_titulo') or e.papel in ('imagen', 'tabla') or e.datos.get('recuadro'):
            break
        m = RE_PANELISTAS.match(t)
        if RE_CASO_CLINICO.match(t) and titulo is None:
            avisos.append('quitado «%s» del principio: el rótulo de la sección lo pone la portadilla' % t)
        elif RE_MODERADOR.match(t):
            e.papel = 'autores'
            e.trozos = [replace(x, b=False) for x in limpiar_bordes(e.trozos)[0]]
            moderador = e
            res.append(e)
        elif m:
            panel = e
            if t[m.end():].strip():
                # «Panelistas: A, B y C» (foros de antes): uno por línea
                nombres += [x.strip() for x in re.split(r',\s*|\s+y\s+', t[m.end():].strip().rstrip('.')) if x.strip()]
        elif titulo is not None and moderador is None and panel is None and len(t) <= 60 \
                and re.fullmatch(r'(?:(?:Dra?|Prof)\.?\s+)?[A-ZÁÉÍÓÚÑ][\w\'’-]+(?:\s+(?:de\s+(?:la\s+|los\s+)?|del\s+)?[A-ZÁÉÍÓÚÑ][\w\'’-]+){1,4}', t):
            # Foros de antes: el moderador, solo el nombre debajo del título
            e.papel = 'autores'
            e.trozos = [replace(limpiar_bordes(e.trozos)[0][0], texto='Moderador: ' + t, b=False, i=False, u=False, pos='')]
            avisos.append('moderador sin «Moderador:» en el Word: puesto «⟪Moderador:⟫ %s»' % t)
            moderador = e
            res.append(e)
        elif panel is not None and len(t) <= 80 and RE_TRATAMIENTO.match(t):
            nombres.append(t)
        elif titulo is None and moderador is None and panel is None:
            e.papel = 'titulo'
            e.trozos = [replace(x, b=False, u=False) for x in limpiar_bordes(e.trozos)[0]]
            titulo = e
            res.append(e)
        else:
            break
        k += 1
    if panel is not None:
        base = panel.trozos[0] if panel.trozos else Trozo('')
        panel.papel = 'centro'
        panel.trozos = [replace(base, texto='Panelistas: ' + SANGRAR_AQUI_FORO + ' '.join(nombres),
                                b=False, i=False, u=False, pos='')]
        panel.notas.append('panelistas: uno por línea, con «Sangrar hasta aquí»')
        res.append(panel)
    cuerpo = elementos[k:]

    # Nombres de los panelistas («Pilar Merino» de «Dra. Pilar Merino Sanz»)
    def palabras(x):
        return [p for p in re.findall(r'[^\W\d_]+', RE_TRATAMIENTO.sub('', x).lower())]
    completos = [set(palabras(n)) for n in nombres]

    def es_panelista(e):
        t = e.texto.strip().rstrip(':.')
        pal = palabras(t)
        return 2 <= len(pal) <= 5 and len(t) <= 60 and any(set(pal) <= c for c in completos)

    for e in cuerpo:
        if es_panelista(e):
            # Ladillo 3 (usuario, 2026-12-11): sin formato propio, el del estilo; justo debajo de
            # la pregunta va sin espacio antes (norma de ladillos seguidos, icml.py)
            e.papel = 'ladillo3'
            t = e.texto.strip().rstrip(':.')
            e.trozos = [replace(limpiar_bordes(e.trozos)[0][0], texto=t, b=False, i=False, u=False, pos='')]
            e.datos['panelista'] = True
            e.notas.append('nombre del panelista: ladillo 3')

    # Pregunta de cada recuadro: lo de antes del primer panelista
    salida, k, vistos = [], 0, set()
    while k < len(cuerpo):
        e = cuerpo[k]
        r = e.datos.get('recuadro')
        if r and r not in vistos:
            vistos.add(r)
            pregunta = []
            while k < len(cuerpo) and cuerpo[k].datos.get('recuadro') == r and not cuerpo[k].datos.get('panelista') \
                    and cuerpo[k].papel not in ('imagen', 'tabla'):
                pregunta.append(cuerpo[k])
                k += 1
            if pregunta:
                trozos = []
                for p in pregunta:
                    if trozos:
                        trozos.append(replace(trozos[-1], texto=' ', b=False, i=False, u=False, pos=''))
                    trozos += [replace(x, b=False, u=False) for x in limpiar_bordes(p.trozos)[0]]
                q = pregunta[0]
                q.papel, q.trozos = 'ladillo1', trozos
                q.datos['pregunta'] = True
                q.notas.append('pregunta del recuadro: ladillo 1' + (' (sus %d líneas, con salto de línea forzado)'
                                                                     % len(pregunta) if len(pregunta) > 1 else ''))
                salida.append(q)
            continue
        salida.append(e)
        k += 1
    cuerpo = salida

    # «Pregunta 1: …» (foros de antes, sin recuadros): la pregunta, ladillo 1
    for e in cuerpo:
        if not e.datos.get('pregunta') and not e.datos.get('panelista') and len(e.texto) <= 400 \
                and re.match(r'(?i)^\s*pregunta\s+\d+\s*[:.]', e.texto) and e.papel not in ('imagen', 'tabla'):
            e.papel = 'ladillo1'
            e.trozos = [replace(x, b=False, i=False, u=False) for x in limpiar_bordes(e.trozos)[0]]
            e.datos['pregunta'] = True
            e.notas.append('pregunta: ladillo 1')

    # Un panelista al que se le hacen varias preguntas (usuario, 2026-12-11): el panelista va en
    # ladillo 1 y cada pregunta en ladillo 2. Pregunta = párrafo que empieza por «¿» y acaba en
    # «?»; varias en su respuesta, o una sin pregunta del recuadro delante del panelista.
    def es_pregunta(x):
        t = x.texto.strip().rstrip('…. ')
        return x.papel == 'texto' and t.startswith('¿') and t.endswith('?') and len(t) <= 300

    hay_pregunta, recuadro = False, None
    k = 0
    while k < len(cuerpo):
        e = cuerpo[k]
        if e.datos.get('recuadro') != recuadro:
            recuadro, hay_pregunta = e.datos.get('recuadro'), False
        if e.datos.get('pregunta'):
            hay_pregunta = True
        elif e.papel in ('ladillo1', 'ladillo2') and not e.datos.get('panelista'):
            hay_pregunta = False
        if e.datos.get('panelista'):
            j = k + 1
            while j < len(cuerpo) and not cuerpo[j].datos.get('panelista') and not cuerpo[j].datos.get('pregunta') \
                    and cuerpo[j].datos.get('recuadro') == recuadro and cuerpo[j].papel not in LADILLOS:
                j += 1
            preguntas = [x for x in cuerpo[k + 1:j] if es_pregunta(x)]
            if len(preguntas) >= 2 or (preguntas and not hay_pregunta):
                e.papel = 'ladillo1'
                e.trozos = [replace(x, b=True, i=True) for x in e.trozos]
                e.notas[-1] = 'nombre del panelista con varias preguntas: ladillo 1 en negrita cursiva'
                for x in preguntas:
                    x.papel = 'ladillo2'
                    x.trozos = [replace(y, b=False, i=False, u=False) for y in limpiar_bordes(x.trozos)[0]]
                    x.notas.append('pregunta a un solo panelista: ladillo 2')
                avisos.append('%s responde a %d pregunta%s: el nombre en ladillo 1 y las preguntas en ladillo 2'
                              % (e.texto.strip(), len(preguntas), '' if len(preguntas) == 1 else 's'))
            k = j
            continue
        k += 1

    # Referencias dentro de una respuesta: fuera (la bibliografía es la del final)
    salida, k, quien = [], 0, ''
    while k < len(cuerpo):
        e = cuerpo[k]
        if e.datos.get('panelista'):
            quien = e.texto.strip()
        if e.papel == 'titulo_bibliografia' and e.datos.get('recuadro'):
            j = k + 1
            while j < len(cuerpo) and cuerpo[j].papel == 'bibliografia':
                j += 1
            avisos.append('quitadas las referencias de la respuesta de %s («Referencias:» y %d más: «⟪%s⟫»): '
                          'la bibliografía es la del final' % (quien or 'un panelista', j - k - 1,
                                                                (cuerpo[k + 1].texto[:60] + '…') if j > k + 1 else ''))
            k = j
            continue
        salida.append(e)
        k += 1
    cuerpo = salida

    # Bibliografía final: «Bibliografía de Referencia (compartidas …)» → «Bibliografía»
    for k, e in enumerate(cuerpo):
        if e.papel in ('ladillo1', 'ladillo2', 'ladillo3', 'texto') and re.match(r'(?i)^\s*bibliograf[ií]a\b', e.texto) \
                and len(e.texto) <= 150 and not e.datos.get('recuadro'):
            if e.texto.strip().rstrip(':.') != 'Bibliografía':
                avisos.append('rótulo de la bibliografía «%s» → «Bibliografía»' % e.texto.strip())
            e.papel = 'titulo_bibliografia'
            e.trozos = [replace(e.trozos[0], texto='Bibliografía', b=False, i=False, u=False, pos='')]
            for x in cuerpo[k + 1:]:
                if x.papel in ('ladillo1', 'ladillo2', 'ladillo3', 'titulo_bibliografia', 'imagen', 'tabla'):
                    break
                if x.papel in ('texto', 'vineta', 'lista_num', 'negrita_lista'):
                    x.papel = 'bibliografia'
            break

    # Figuras numeradas por orden: «Figura N.» delante de su pie del Word, o solo y con duda
    salida, n, sin_pie = [], 0, []
    for k, e in enumerate(cuerpo):
        salida.append(e)
        if e.papel != 'imagen':
            continue
        n += 1
        sig = cuerpo[k + 1] if k + 1 < len(cuerpo) else None
        if sig is not None and sig.papel == 'pie_figura' and sig.datos.get('sin_numero'):
            pie = limpiar_bordes(sig.trozos)[0]
            texto = ''.join(x.texto for x in pie).rstrip()
            fin = [] if texto.endswith(('.', '?', '!', '…')) else [replace(pie[-1], texto='.', b=False, i=False, pos='')]
            sig.trozos = [replace(pie[0], texto='Figura %d. ' % n, b=False, i=False, u=False, pos='')] + pie + fin
            sig.datos.pop('sin_numero', None)
            sig.dudas = [d for d in sig.dudas if 'continuación' not in d]
        else:
            sig = Elemento('pie_figura', [Trozo('Figura %d.' % n)], origen=e.origen, procedencia=e.procedencia,
                           dudas=['figura sin pie en el Word: escribe el pie'])
            salida.append(sig)
            sin_pie.append(n)
        sig.datos['figuras'] = [str(n)]
        sig.notas.append('figura numerada por orden (el Word no las numera)')
    cuerpo = salida
    if n:
        avisos.append('figuras numeradas por orden, de la 1 a la %d (el Word no las numera)%s' % (
            n, '; sin pie en el Word: %s (escríbelo: duda)' % ', '.join(map(str, sin_pie)) if sin_pie else ''))

    res += cuerpo
    if avisos:
        destino = titulo or (res[0] if res else None)
        if destino is not None:
            destino.datos.setdefault('avisos', []).extend(avisos)
    return res


RE_CITA_ARTICULO = re.compile(r'\b(?:19|20)\d{2}\b[^.;:]{0,15}[;:,]\s*\d+')
# Rótulos del resumen o del comentario en un párrafo propio
RE_ROTULO_COMENTARIO = re.compile(r'^\s*(resumen|abstract|comentarios?|discusi[oó]n)\s*:?\s*$', re.I)
# Rótulos en mayúsculas al principio del párrafo («PROPOSITO: …»): en el número publicado van
# con inicial mayúscula y su tilde
ROTULOS_MAYUSCULAS = {'PROPOSITO': 'Propósito', 'PROPÓSITO': 'Propósito', 'METODOS': 'Métodos',
                      'MÉTODOS': 'Métodos', 'METODO': 'Método', 'MÉTODO': 'Método', 'RESULTADOS': 'Resultados',
                      'RESULTADO': 'Resultado', 'CONCLUSION': 'Conclusión', 'CONCLUSIÓN': 'Conclusión',
                      'CONCLUSIONES': 'Conclusiones', 'OBJETIVO': 'Objetivo', 'OBJETIVOS': 'Objetivos',
                      'DISCUSION': 'Discusión', 'DISCUSIÓN': 'Discusión', 'INTRODUCCION': 'Introducción',
                      'INTRODUCCIÓN': 'Introducción', 'DISEÑO': 'Diseño', 'LIMITACIONES': 'Limitaciones'}
RE_ROTULO_MAYUSCULAS = re.compile(r'^\s*([A-ZÁÉÍÓÚÑ]{4,})(?=\s*:|\s+[A-ZÁÉÍÓÚÑ][a-záéíóúñ])')


def es_cita_articulo(e):
    return e.papel not in ('imagen', 'tabla') and len(e.texto) <= 450 and bool(RE_CITA_ARTICULO.search(e.texto))


def _cabecera_comentarios(elementos, comentarista):
    """Word de un comentarista: cada artículo comentado empieza con su título (en inglés, en
    negrita) y la cita en el párrafo de debajo (autores, revista, año; también en negrita).
    Delante de todo, «Comentarios de la Dra. …» (o «Comentario», si solo comenta uno). Los
    rótulos sueltos («Resumen», «COMENTARIOS») van como texto en negrita, como en el número
    publicado; las referencias del final de un comentario, como bibliografía."""
    textos = [e for e in elementos if e.texto.strip()]
    inicios = [k for k in range(1, len(textos))
               if es_cita_articulo(textos[k]) and negrita(textos[k].trozos) >= 0.5
               and negrita(textos[k - 1].trozos) >= 0.5 and not es_cita_articulo(textos[k - 1])]
    if not inicios:
        for e in textos[:1]:
            e.dudas.append('no encuentro los artículos comentados (título en negrita y la cita debajo)')
        return elementos
    res = []
    if comentarista:
        base = textos[0]
        if comentarista.get('nombre'):
            # «Dra. …» → «de la Dra. …», «Dr. …» → «del Dr. …»
            n = comentarista['nombre']
            de = 'de la ' if re.match(r'(?i)dra\b', n) else 'del ' if re.match(r'(?i)dr\b', n) else 'de '
            rotulo = ('Comentarios ' if len(inicios) > 1 else 'Comentario ') + de + n.replace('-', '\u2011')
            res.append(_con_texto(base, 'comentarista', rotulo))
        else:
            c = _con_texto(base, 'comentarista', 'Comentarios de ' + comentarista.get('archivo', ''))
            c.dudas.append('comentarista sin nombre completo en la configuración ([comentaristas]): escríbelo')
            res.append(c)
    previos = textos[:inicios[0] - 1]
    for e in previos:
        e.dudas.append('va antes del primer artículo comentado: ¿dónde va?')
    res += previos
    for n_art, k in enumerate(inicios):
        titulo, cita = textos[k - 1], textos[k]
        for e in (titulo, cita):     # las dudas de «¿ladillo o texto?» ya no vienen a cuento
            e.dudas = [x for x in e.dudas if 'negrita' not in x]
        titulo.papel = 'titulo_comentario'
        titulo.trozos = limpiar_bordes(titulo.trozos)[0]
        if titulo.texto.rstrip().endswith('.'):
            titulo.trozos = _quitar_final(titulo.trozos, 1)
            titulo.notas.append('quitado el punto final del título')
        cita.papel = 'autor_comentario'
        res += [titulo, cita]
        fin = inicios[n_art + 1] - 1 if n_art + 1 < len(inicios) else len(textos)
        cuerpo = textos[k + 1:fin]
        # Referencias al final del comentario (sin negrita, con año y volumen)
        n_bib = 0
        while n_bib < len(cuerpo) and es_cita_articulo(cuerpo[-1 - n_bib]) \
                and negrita(cuerpo[-1 - n_bib].trozos) < 0.5 and cuerpo[-1 - n_bib].papel in ('lista_num', 'vineta', 'texto'):
            n_bib += 1
        for e in cuerpo[:len(cuerpo) - n_bib]:
            if e.papel in ('ladillo1', 'ladillo2', 'ladillo3', 'titulo_bibliografia') and RE_BIBLIO.match(e.texto) and n_bib:
                e.papel = 'titulo_bibliografia'
            elif e.papel in ('ladillo1', 'ladillo2', 'ladillo3') or RE_ROTULO_COMENTARIO.match(e.texto):
                # Rótulo suelto («Resumen», «Comentario»): en negrita, con inicial mayúscula y el
                # estilo ladillo_comentario (espacio antes como un ladillo, ninguno después; con el
                # estilo del texto, la opción «espacio entre párrafos del mismo estilo» lo anulaba)
                e.papel = 'ladillo_comentario'
                t = e.texto.strip()
                if mayusculas(t) > 0.8:
                    e.trozos = [replace(e.trozos[0], texto=t[0] + t[1:].lower(), b=True)]
                    e.notas.append('rótulo en mayúsculas pasado a minúsculas')
                else:
                    e.trozos = [replace(x, b=True) for x in e.trozos]
            m = RE_ROTULO_MAYUSCULAS.match(e.texto) if e.papel in ('texto', 'vineta', 'lista_num') else None
            if m and m.group(1) in ROTULOS_MAYUSCULAS:
                e.trozos = _sustituir(e.trozos, [(m.start(1), m.end(1), ROTULOS_MAYUSCULAS[m.group(1)])])
                e.notas.append('rótulo «%s» con inicial mayúscula' % m.group(1))
            res.append(e)
        if n_bib:
            refs = cuerpo[len(cuerpo) - n_bib:]
            if not (res and res[-1].papel == 'titulo_bibliografia'):
                rot = _con_texto(refs[0], 'titulo_bibliografia', 'Bibliografía')
                rot.dudas.append('rótulo «Bibliografía» añadido: en el Word las referencias iban sin él')
                res.append(rot)
            for e in refs:
                e.papel = 'bibliografia'
                e.nivel = 0
                e.datos['lista'] = None
                res.append(e)
            refs[-1].datos['fin_bibliografia'] = True     # su espacio después ([reglas] espacio_tras_bibliografia)
    # Separación entre artículos: espacio antes del título de cada artículo (salvo el primero del
    # comentarista) y del comentarista (icml no lo pone en el primero de la sección ni deja el
    # espacio después de una bibliografía que vaya justo delante: se sumarían).
    primero = True
    for e in res:
        if e.papel == 'comentarista' or (e.papel == 'titulo_comentario' and not primero):
            e.datos['espacio_antes'] = True
        if e.papel == 'titulo_comentario':
            primero = False
    # Lo que no lleva texto (imágenes, tablas) va detrás del párrafo que en el Word iba antes
    vistos = set(id(e) for e in res)
    orden = {id(e): k for k, e in enumerate(elementos)}
    for suelto in [e for e in elementos if id(e) not in vistos]:
        pos = 0
        for k, e in enumerate(res):
            if orden.get(id(e), -1) < orden[id(suelto)]:
                pos = k + 1
        res.insert(pos, suelto)
    return res


def _titulos_bajo_tabla(elementos):
    """El título que venía debajo de su tabla pasa delante, como los demás."""
    for k, e in enumerate(elementos):
        if e.datos.get('bajo_tabla') and k and elementos[k - 1].papel == 'tabla':
            elementos[k - 1], elementos[k] = e, elementos[k - 1]
            e.notas.append('el título venía debajo de la tabla')


def _saltos_sobrantes(elementos):
    """Párrafo que empieza en minúscula o con «)» tras otro que no acaba en punto:
    seguramente el autor metió un Intro de más."""
    for previo, e in zip(elementos, elementos[1:]):
        if e.papel != 'texto' or previo.papel not in ('texto', 'vineta', 'lista_num'):
            continue
        ini, fin = e.texto.lstrip()[:1], previo.texto.rstrip()[-1:]
        if (ini.islower() or ini in '),;') and fin not in '.:!?':
            e.dudas.append('parece continuación del párrafo anterior: ¿salto de párrafo sobrante?')


def _ladillos_en_listas(elementos):
    """Una negrita corta con viñeta seguida de un hermano de la misma lista (misma
    sangría) es un elemento más de la lista, no un encabezado."""
    def clave(e):
        l = e.datos.get('lista')
        return (l[0], e.datos.get('sangria')) if l else None

    hermanas = set()
    for k, e in enumerate(elementos):
        if e.papel != 'negrita_lista':
            continue
        vecinos = (elementos[k - 1] if k else None, elementos[k + 1] if k + 1 < len(elementos) else None)
        if any(x is not None and x.papel in ('negrita_lista', 'vineta', 'lista_num') and clave(x) == clave(e)
               for x in vecinos):
            hermanas.add(k)
    for k in hermanas:
        e = elementos[k]
        e.papel = 'lista_num' if e.datos['lista'][2] not in ('bullet', 'none', '') else 'vineta'


SIMBOLO_NIVEL = {'\uf0b7': 0, '•': 0, '·': 0, 'o': 1, '◦': 1, '\uf0a7': 2, '▪': 2, '§': 2}


def _negritas_con_vineta(elementos, modo):
    """Negritas cortas que en Word llevan viñeta: según el capítulo son ladillos (si
    detrás suele ir texto corrido) o viñetas en negrita (si detrás suelen ir viñetas).
    Con modo 'auto' se decide por mayoría; 'ladillo' o 'vineta' lo fuerzan."""
    candidatas = [k for k, e in enumerate(elementos) if e.papel == 'negrita_lista']
    if not candidatas:
        return None
    if modo == 'auto':
        texto = lista = 0
        for k in candidatas:
            sig = elementos[k + 1].papel if k + 1 < len(elementos) else ''
            texto += sig == 'texto'
            lista += sig in ('vineta', 'lista_num', 'negrita_lista')
        modo = 'ladillo' if texto > lista else 'vineta'

    if modo == 'ladillo':
        def rango(e):
            simbolo = e.datos['lista'][3] if len(e.datos['lista']) > 3 else ''
            return (SIMBOLO_NIVEL.get(simbolo, 0), e.datos.get('sangria') or 0)
        rangos = sorted({rango(elementos[k]) for k in candidatas})
        for k in candidatas:
            e = elementos[k]
            e.papel = 'ladillo2' if rango(e) == rangos[0] else 'ladillo3'
            e.notas.append('en Word llevaba viñeta')
            fin = e.texto.rstrip()
            if fin.endswith(':') or (fin.endswith('.') and not fin.endswith('..')):
                e.trozos = _quitar_final(e.trozos, 1)
                e.notas.append('quitado «%s» final' % fin[-1])
        # Sin ningún ladillo 1, las negritas cortas sin lista que van por encima de las de la
        # lista son los apartados principales: «TÉCNICAS DE USO FRECUENTE…» y, dentro, la lista
        # «1. BYPASS TRABECULAR…», «2. TRABECULOSTOMÍA…» (SEG cap. 13, 2026-12-16)
        if not any(e.papel == 'ladillo1' for e in elementos):
            primera = candidatas[0]
            sueltas = [k for k, e in enumerate(elementos) if e.papel == 'ladillo2' and k not in candidatas
                       and not e.datos.get('lista') and not e.datos.get('nivel_titulo')]
            if any(k < primera for k in sueltas):
                for k in sueltas:
                    elementos[k].papel = 'ladillo1'
                    elementos[k].notas.append('negrita sin lista por encima de los ladillos de la lista: ladillo 1')
        return modo

    seccion = None      # encabezado (viñeta en negrita) de la sección abierta
    for e in elementos:
        if e.papel == 'negrita_lista':
            e.papel = 'vineta'
            e.datos['encabezado'] = True
            seccion = e
        elif seccion is not None and e.papel == 'ladillo2' and not e.datos.get('lista') \
                and any(d.startswith('negrita corta acabada en punto') for d in e.dudas):
            # «Candida spp.» dentro de una sección de viñetas: subencabezado de la sección.
            e.papel = 'vineta'
            e.datos['encabezado'] = True
            e.datos['sangria'] = (seccion.datos.get('sangria') or 0) + 100
            e.datos['lista'] = ('sub%d' % id(seccion), 0)
            e.dudas = [d for d in e.dudas if not d.startswith('negrita corta acabada en punto')]
            e.notas.append('negrita corta dentro de una sección de viñetas: subencabezado')
        elif e.papel in ('ladillo1', 'ladillo2', 'ladillo3', 'titulo_bibliografia', 'titulo_ideas', 'rotulo_material'):
            seccion = None
        elif e.papel == 'texto' and seccion is not None and not any(n.startswith('frase de entrada') for n in e.notas):
            e.papel = 'texto_vineta'
    return modo


def _quitar_final(trozos, n):
    """Quita los n últimos caracteres visibles (sin contar espacios finales)."""
    trozos, _ = limpiar_bordes(trozos)
    while n and trozos:
        t = trozos[-1]
        corte = min(n, len(t.texto))
        trozos[-1] = replace(t, texto=t.texto[:-corte])
        n -= corte
        if not trozos[-1].texto:
            trozos.pop()
    return limpiar_bordes(trozos)[0]


def _caja_ladillos(elementos):
    """Ladillos y título escritos en mayúsculas → minúsculas con inicial mayúscula;
    la caja la pone el estilo. Se respetan las siglas que el texto usa en mayúsculas."""
    siglas, propios, minusculas, marcas = set(), {}, set(), {}
    for e in elementos:
        if e.papel in ('texto', 'vineta', 'lista_num', 'texto_vineta', 'texto_ideas', 'primer_texto', 'resumen') \
                and mayusculas(e.texto) < 0.5:      # en un párrafo todo en mayúsculas no son siglas
            siglas.update(re.findall(r'\b[A-ZÁÉÍÓÚÜÑ]{2,}\b', e.texto))
            # Nombres propios: con mayúscula inicial en mitad de una frase («de Córdoba»; también
            # una letra sola: «iStent inject W»).
            for m in re.finditer(r'(?<=[\w,;)»”] )([A-ZÁÉÍÓÚÜÑ][a-záéíóúüñ]*)\b|(?<=-)([A-ZÁÉÍÓÚÜÑ][a-záéíóúüñ]+)\b', e.texto):
                pal = m.group(1) or m.group(2)
                propios.setdefault(pal.lower(), pal)
            minusculas.update(re.findall(r'\b[a-záéíóúüñ]+\b', e.texto))
            # Marcas con caja mixta, como las escribe el texto («iStent», «iTrack», «MINIject»)
            for pal in re.findall(r'\b\w*[a-záéíóúüñ]\w*\b', e.texto):
                if any(c.isupper() for c in pal[1:]) and not pal.isupper():
                    marcas.setdefault(pal.lower(), pal)
    # Solo es nombre propio si el texto nunca la escribe en minúscula: «…(Figura 13.5). La…» o
    # «A: Con cada disparo» no hacen de «la» y «con» nombres propios (SEG cap. 13, 2026-12-16)
    propios = {k: v for k, v in propios.items() if k not in minusculas}

    def frase(texto, primero):
        res = []
        for m in re.finditer(r'\w+|\W+', texto):
            pal = m.group(0)
            if pal in siglas or pal in ('Figura', 'Figuras', 'Tabla', 'Tablas') or not pal[0].isalpha():
                res.append(pal)
            elif pal.lower() in marcas:
                res.append(marcas[pal.lower()])
            elif pal.lower() in propios:
                res.append(propios[pal.lower()])
            elif primero:
                res.append(pal[0].upper() + pal[1:].lower())
            else:
                res.append(pal.lower())
            if pal[0].isalpha():
                primero = False
        return ''.join(res)

    for e in elementos:
        if e.papel == 'capitulo' and mayusculas(e.datos['titulo']) > 0.8:
            e.datos['titulo'] = frase(e.datos['titulo'], True)
        if e.papel not in ('ladillo1', 'ladillo2', 'ladillo3', 'titulo_bibliografia', 'titulo', 'titulo_ing') \
                or mayusculas(e.texto) <= 0.6 or e.datos.get('mantener_caja'):
            continue
        nuevos, primero = [], True
        for t in e.trozos:
            nuevos.append(replace(t, texto=frase(t.texto, primero)))
            if any(c.isalpha() for c in t.texto):
                primero = False
        e.trozos = nuevos
        e.datos.pop('versales', None)
        if e.papel in ('titulo', 'titulo_ing'):
            e.dudas.append('título en mayúsculas pasado a minúsculas: revisa los nombres propios')
        else:
            e.notas.append('pasado a minúsculas: la caja la pone el estilo')


CORTAN_LISTA = ('ladillo1', 'ladillo2', 'ladillo3', 'titulo_bibliografia', 'bibliografia', 'titulo_ideas',
                'titulo_caso', 'texto_caso',
                'texto_ideas', 'titulo_tabla', 'tabla', 'pie_tabla', 'pie_figura', 'imagen', 'rotulo_material',
                'etiqueta_imagen', 'capitulo', 'autores', 'titulo', 'titulo_ing', 'centro', 'comunicacion',
                'titulo_resumen', 'resumen', 'abstract', 'palabras_clave', 'palabras_clave_en', 'filiacion', 'pie_video',
                'comentarista', 'titulo_comentario', 'autor_comentario', 'ladillo_comentario')


def _niveles_vinetas(elementos, modo):
    """Nivel 1..4 de cada viñeta, como en un esquema: baja un nivel si tiene más sangría
    que la anterior y sube hasta la que tenga su misma sangría. Un ladillo reinicia; el
    texto corrido entre viñetas no. Las viñetas escritas a mano cuelgan de la anterior."""
    pila, previo, sangria_encabezado = [], None, {}
    for e in elementos:
        if e.papel in CORTAN_LISTA:
            pila, previo, sangria_encabezado = [], None, {}
            continue
        if e.papel in ('texto', 'texto_vineta'):
            # En secciones de viñetas, un párrafo sin viñeta pero sangrado como ellas es
            # una viñeta a la que el autor no puso símbolo.
            sangria = e.datos.get('sangria') or 0
            if modo == 'vineta' and previo is not None and sangria > 0 and negrita(e.trozos) < 0.9 \
                    and sangria >= (previo.datos.get('sangria') or 0):
                e.papel = 'vineta'
                e.datos['falsa'] = 'sangrado'
                e.notas.append('párrafo sangrado sin viñeta: se trata como viñeta')
            else:
                continue
        if e.papel not in ('vineta', 'lista_num'):
            continue
        if e.datos.get('falsa') == 'num':
            e.nivel = 1             # paso numerado a mano: siempre el primer nivel
            previo = e
            continue
        if e.datos.get('falsa'):
            if previo is None:
                e.nivel = 1
            elif previo.datos.get('falsa') == 'num':
                e.nivel = previo.nivel + 1      # viñeta bajo un paso numerado
            else:
                e.nivel = previo.nivel + (0 if previo.datos.get('falsa') else 1)
            e.nivel = min(max(e.nivel, 1), 4)
            previo = e
            continue
        lista = e.datos.get('lista') or (None, 0)
        sangria = round((e.datos.get('sangria') or 0) / 45) * 45     # 1068 ≈ 1080
        if lista[0] in sangria_encabezado and not e.datos.get('encabezado'):
            sangria = sangria_encabezado[lista[0]]   # «Otros (…)»: hermano de los encabezados de su lista
        elif e.datos.get('encabezado'):
            # El encabezado queda justo por encima de sus hijas aunque tengan su misma sangría.
            sangria -= 1
            if lista[0]:
                sangria_encabezado[lista[0]] = sangria
            if previo is not None and not previo.datos.get('encabezado'):
                # Tras las viñetas de otra sección: se pone al nivel del encabezado anterior
                # de su misma lista; si no lo hay, solo se anida si está claramente más sangrado.
                while pila and not pila[-1][2]:
                    pila.pop()
                if any(x[3] == lista[0] for x in pila):
                    while pila[-1][3] != lista[0]:
                        pila.pop()
                    sangria = pila[-1][0]
                else:
                    while pila and pila[-1][0] + 360 > sangria:
                        pila.pop()
        clave = (sangria, lista[1], bool(e.datos.get('encabezado')), lista[0])
        while pila and pila[-1][:2] > clave[:2]:
            pila.pop()
        if not pila or pila[-1][:2] < clave[:2]:
            pila.append(clave)
        e.nivel = min(len(pila), 4)
        previo = e
