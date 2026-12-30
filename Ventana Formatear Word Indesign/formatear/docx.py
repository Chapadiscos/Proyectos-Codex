"""Lectura de un .docx a una lista de bloques (párrafos, tablas) sin dependencias externas.

Cada párrafo conserva sus trozos de texto con el formato efectivo (negrita, cursiva,
subrayado, posición, cuerpo), la numeración de lista de Word y las imágenes que contiene.
Se leen también los controles de contenido (w:sdt) y las notas finales: hay autores que
meten ahí la bibliografía, las leyendas y hasta las imágenes.
"""
import posixpath
import re
import zipfile
import xml.etree.ElementTree as ET
from dataclasses import dataclass, field

MC = '{http://schemas.openxmlformats.org/markup-compatibility/2006}'
W = '{http://schemas.openxmlformats.org/wordprocessingml/2006/main}'
MM = '{http://schemas.openxmlformats.org/officeDocument/2006/math}'    # fórmulas de Word (OMML)
R = '{http://schemas.openxmlformats.org/officeDocument/2006/relationships}'
A = '{http://schemas.openxmlformats.org/drawingml/2006/main}'
V = '{urn:schemas-microsoft-com:vml}'
REL = '{http://schemas.openxmlformats.org/package/2006/relationships}'


@dataclass
class Trozo:
    texto: str
    b: bool = False
    i: bool = False
    u: bool = False
    pos: str = ''          # 'sup' | 'sub' | ''
    pt: float = 0.0
    nota: int = 0          # número de nota final si el trozo es su llamada
    duda: str = ''         # motivo, si este trozo concreto hay que revisarlo en InDesign
    url: str = ''          # dirección de su hipervínculo en el Word (se crea también en InDesign)


@dataclass
class Parrafo:
    trozos: list
    estilo_word: str = ''
    lista: tuple = None    # (numId, nivel, formato, símbolo, empieza en) si tiene numeración de Word
    sangria: int = 0       # sangría izquierda efectiva en twips (1 cm = 567)
    imagenes: list = field(default_factory=list)   # rutas dentro del .docx
    origen: str = 'cuerpo'  # 'cuerpo' | 'nota final N'
    indice: int = 0
    columnas: int = 0       # columnas de su sección de Word (0 = no se sabe)
    enlaces: list = field(default_factory=list)    # direcciones de sus hipervínculos externos
    recuadro: int = 0       # n.º de la tabla de una celda de la que sale (abrir_recuadros), o 0

    @property
    def texto(self):
        return ''.join(t.texto for t in self.trozos)


@dataclass
class Tabla:
    filas: list            # filas → celdas → lista de Parrafo
    origen: str = 'cuerpo'
    indice: int = 0
    combinadas: list = field(default_factory=list)  # filas → celdas → (columnas que ocupa, 'restart'|'continue'|'')
    anchos: list = field(default_factory=list)      # ancho de cada columna de la rejilla, en twips


def _url_de_campo(instr):
    """Dirección de un campo de Word «HYPERLINK "https://…" \\o "…"», o '' si no es un enlace
    externo (los «HYPERLINK \\l marcador» son vínculos dentro del propio Word)."""
    m = re.match(r'\s*HYPERLINK\s+"([^"]+)"', instr)
    if not m:
        return ''
    url = m.group(1)
    return url if url.startswith(('http://', 'https://', 'mailto:')) else ''


def _val(el, tag, defecto=None):
    e = el.find(W + tag) if el is not None else None
    return e.get(W + 'val') if e is not None else defecto


def _sangria(ppr):
    """Sangría izquierda en twips, o None si el párrafo no la define."""
    ind = ppr.find(W + 'ind') if ppr is not None else None
    if ind is None:
        return None
    v = ind.get(W + 'left') or ind.get(W + 'start')
    return int(v) if v and v.lstrip('-').isdigit() else None


def _activo(el, tag):
    """Propiedad conmutable (w:b, w:i...): None si no está, True/False si está."""
    e = el.find(W + tag) if el is not None else None
    if e is None:
        return None
    return e.get(W + 'val') not in ('0', 'false', 'none')


class Documento:
    def __init__(self, ruta):
        self.ruta = ruta
        self.z = zipfile.ZipFile(ruta)
        self.nombres = self.z.namelist()
        self._leer_estilos()
        self._leer_numeracion()
        self.bloques = []
        self.notas_finales = {}   # id → número ordinal de la nota
        self._url = ''            # hipervínculo del Word en el que se está leyendo
        self._campo = None        # instrucción del campo de Word que se está leyendo (HYPERLINK …)
        self._url_campo = ''      # dirección del campo HYPERLINK cuyo resultado se está leyendo
        self._leer_cuerpo()

    # ---- estilos --------------------------------------------------------
    def _xml(self, nombre):
        return ET.fromstring(self.z.read(nombre)) if nombre in self.nombres else None

    def _leer_estilos(self):
        self.estilos = {}
        self.rpr_defecto = None
        raiz = self._xml('word/styles.xml')
        if raiz is None:
            return
        dd = raiz.find(W + 'docDefaults')
        if dd is not None:
            self.rpr_defecto = dd.find(W + 'rPrDefault/' + W + 'rPr')
        for s in raiz.iter(W + 'style'):
            self.estilos[s.get(W + 'styleId')] = {
                'nombre': _val(s, 'name', s.get(W + 'styleId')),
                'base': _val(s, 'basedOn'),
                'rpr': s.find(W + 'rPr'),
                'numpr': s.find(W + 'pPr/' + W + 'numPr'),
                'sangria': _sangria(s.find(W + 'pPr')),
            }

    def _cadena(self, sid):
        """Estilo y sus padres, del más concreto al más general."""
        vistos = []
        while sid and sid in self.estilos and sid not in vistos:
            vistos.append(sid)
            sid = self.estilos[sid]['base']
        return [self.estilos[s] for s in vistos]

    def _leer_numeracion(self):
        self.listas = {}
        raiz = self._xml('word/numbering.xml')
        if raiz is None:
            return
        abstractos, enlaces = {}, {}
        for a in raiz.iter(W + 'abstractNum'):
            niveles = {}
            for lvl in a.findall(W + 'lvl'):
                niveles[int(lvl.get(W + 'ilvl'))] = (_val(lvl, 'numFmt', ''), _val(lvl, 'lvlText', ''),
                                                     _sangria(lvl.find(W + 'pPr')), int(_val(lvl, 'start', '1') or 1))
            abstractos[a.get(W + 'abstractNumId')] = niveles
            if _val(a, 'numStyleLink'):
                enlaces[a.get(W + 'abstractNumId')] = _val(a, 'numStyleLink')
        num_abs = {n.get(W + 'numId'): _val(n, 'abstractNumId') for n in raiz.iter(W + 'num')}
        # «Empieza en»: el del nivel (w:start) o el que lo cambia para este num (w:startOverride)
        inicio = {}
        for n in raiz.iter(W + 'num'):
            for o in n.findall(W + 'lvlOverride'):
                if _val(o, 'startOverride'):
                    inicio[(n.get(W + 'numId'), int(o.get(W + 'ilvl')))] = int(_val(o, 'startOverride'))
        for nid, aid in num_abs.items():
            # Una lista que enlaza a un estilo de numeración toma los niveles del
            # num que ese estilo tiene asignado.
            if aid in enlaces and enlaces[aid] in self.estilos:
                numpr = self.estilos[enlaces[aid]]['numpr']
                aid = num_abs.get(_val(numpr, 'numId'), aid)
            self.listas[nid] = {k: v[:3] + (inicio.get((nid, k), v[3]),)
                                for k, v in abstractos.get(aid, {}).items()}

    # ---- cuerpo ---------------------------------------------------------
    def _leer_cuerpo(self):
        raiz = self._xml('word/document.xml')
        rels = self._rels('word/_rels/document.xml.rels')
        self._recorrer(raiz.find(W + 'body'), rels, 'cuerpo')
        # Notas finales: su llamada en el texto se convierte en cita numerada y su
        # contenido se añade al final, en orden de aparición.
        notas = self._xml('word/endnotes.xml')
        if notas is not None and self.notas_finales:
            rels_n = self._rels('word/_rels/endnotes.xml.rels')
            por_id = {n.get(W + 'id'): n for n in notas.findall(W + 'endnote')}
            for nid, num in sorted(self.notas_finales.items(), key=lambda x: x[1]):
                if nid in por_id:
                    self._recorrer(por_id[nid], rels_n, 'nota final %d' % num)
        for k, b in enumerate(self.bloques):
            b.indice = k + 1

    def _rels(self, nombre):
        raiz = self._xml(nombre)
        if raiz is None:
            return {}
        # Los externos (hipervínculos: «https://…») tal cual; los internos, con su ruta en el .docx
        return {r.get('Id'): r.get('Target') if r.get('TargetMode') == 'External'
                else posixpath.normpath(posixpath.join('word', r.get('Target')))
                for r in raiz.iter(REL + 'Relationship')}

    def _cerrar_seccion(self, sectpr):
        """Fin de una sección de Word (su w:sectPr va en el último párrafo, o al final del cuerpo):
        sus párrafos y tablas apuntan cuántas columnas tiene."""
        cols = sectpr.find(W + 'cols') if sectpr is not None else None
        n = int(cols.get(W + 'num') or 1) if cols is not None else 1
        for b in getattr(self, '_sin_seccion', []):
            b.columnas = n
        self._sin_seccion = []

    def _recorrer(self, contenedor, rels, origen):
        if not hasattr(self, '_sin_seccion'):
            self._sin_seccion = []
        unir_con = None     # párrafo cuya marca de fin se borró con control de cambios
        for el in contenedor:
            if el.tag == W + 'sectPr' and origen == 'cuerpo':
                self._cerrar_seccion(el)
            elif el.tag == W + 'p':
                par = self._parrafo(el, rels, origen)
                ppr = el.find(W + 'pPr')
                # Control de cambios (usuario 2026-12-21, Información Oftalmológica p.11): un salto
                # de párrafo borrado (w:pPr/w:rPr/w:del) une el párrafo con el siguiente, como se ve
                # en Word; si no, «La jornada del» / «viernes 12 de marzo…» salían como títulos.
                rpr_p = ppr.find(W + 'rPr') if ppr is not None else None
                borrada = rpr_p is not None and rpr_p.find(W + 'del') is not None
                if unir_con is not None:
                    unir_con.trozos += par.trozos
                    unir_con.imagenes += par.imagenes
                    unir_con.enlaces += [e for e in par.enlaces if e not in unir_con.enlaces]
                    unir_con = unir_con if borrada else None
                else:
                    self.bloques.append(par)
                    if borrada:
                        unir_con = par
                    if origen == 'cuerpo':
                        self._sin_seccion.append(par)
                if origen == 'cuerpo' and ppr is not None and ppr.find(W + 'sectPr') is not None:
                    self._cerrar_seccion(ppr.find(W + 'sectPr'))
                # Cuadros de texto anclados en el párrafo («Puntos clave»): su texto va detrás.
                # Word guarda cada uno dos veces (la versión VML de reserva, en mc:Fallback).
                reserva = {id(x) for fb in el.iter(MC + 'Fallback') for x in fb.iter(W + 'txbxContent')}
                for caja in el.iter(W + 'txbxContent'):
                    if id(caja) not in reserva:
                        self._recorrer(caja, rels, 'cuadro de texto')
            elif el.tag == W + 'tbl':
                filas, combinadas = [], []
                for tr in el.findall(W + 'tr'):
                    celdas, comb = [], []
                    for tc in tr.findall(W + 'tc'):
                        celdas.append([self._parrafo(p, rels, origen) for p in tc.iter(W + 'p')])
                        tcpr = tc.find(W + 'tcPr')
                        vm = tcpr.find(W + 'vMerge') if tcpr is not None else None
                        comb.append((int(_val(tcpr, 'gridSpan', '1')),
                                     '' if vm is None else (vm.get(W + 'val') or 'continue')))
                    filas.append(celdas)
                    combinadas.append(comb)
                anchos = [int(g.get(W + 'w') or 0) for g in el.iter(W + 'gridCol')]
                self.bloques.append(Tabla(filas, origen, combinadas=combinadas, anchos=anchos))
                if origen == 'cuerpo':
                    self._sin_seccion.append(self.bloques[-1])
            elif el.tag == W + 'sdt':
                c = el.find(W + 'sdtContent')
                if c is not None:
                    self._recorrer(c, rels, origen)

    def _parrafo(self, p, rels, origen):
        ppr = p.find(W + 'pPr')
        sid = _val(ppr, 'pStyle', '')
        cadena_p = self._cadena(sid) if sid else self._cadena(self._estilo_normal())
        par = Parrafo([], estilo_word=cadena_p[0]['nombre'] if cadena_p else '', origen=origen)
        numpr = ppr.find(W + 'numPr') if ppr is not None else None
        if numpr is None:
            numpr = next((e['numpr'] for e in cadena_p if e['numpr'] is not None), None)
        if numpr is not None:
            nid = _val(numpr, 'numId')
            nivel = int(_val(numpr, 'ilvl', '0'))
            if nid and nid != '0':
                fmt = self.listas.get(nid, {}).get(nivel, ('', '', None, 1))
                par.lista = (nid, nivel, fmt[0], fmt[1], fmt[3])     # …, empieza en
                if fmt[2] is not None:
                    par.sangria = fmt[2]
        directa = _sangria(ppr)
        if directa is None:
            directa = next((e['sangria'] for e in cadena_p if e['sangria'] is not None), None)
        if directa is not None and not (par.lista and _sangria(ppr) is None):
            par.sangria = directa
        self._runs(p, par, cadena_p, rels)
        # Word parte el texto en trozos con el mismo formato (revisiones, ortografía):
        # se unen para que «(3,4)» o una palabra no queden cortados.
        unidos = []
        for t in par.trozos:
            if unidos and not t.nota and not unidos[-1].nota and \
                    (t.b, t.i, t.u, t.pos, t.pt, t.url) == (unidos[-1].b, unidos[-1].i, unidos[-1].u, unidos[-1].pos, unidos[-1].pt, unidos[-1].url):
                unidos[-1].texto += t.texto
            else:
                unidos.append(t)
        par.trozos = unidos
        return par

    def _estilo_normal(self):
        for sid, e in self.estilos.items():
            if e['nombre'] == 'Normal':
                return sid
        return None

    def _runs(self, nodo, par, cadena_p, rels):
        for el in nodo:
            if el.tag == W + 'r':
                self._run(el, par, cadena_p, rels)
            elif el.tag in (W + 'hyperlink', W + 'smartTag', W + 'ins', W + 'fldSimple', W + 'customXml'):
                destino = rels.get(el.get(R + 'id') or '', '') if el.tag == W + 'hyperlink' else ''
                if destino.startswith(('http://', 'https://')) and destino not in par.enlaces:
                    par.enlaces.append(destino)
                # El texto del hipervínculo lleva su dirección (mailto: también) para crearlo en
                # InDesign; los vínculos a marcadores del propio Word (w:anchor) no.
                antes = self._url
                if el.tag == W + 'fldSimple':
                    destino = _url_de_campo(el.get(W + 'instr') or '')
                if destino.startswith(('http://', 'https://', 'mailto:')):
                    self._url = destino
                self._runs(el, par, cadena_p, rels)
                self._url = antes
            elif el.tag == W + 'sdt':
                c = el.find(W + 'sdtContent')
                if c is not None:
                    self._runs(c, par, cadena_p, rels)
            elif el.tag in (MM + 'oMathPara', MM + 'oMath'):
                self._formula(el, par, cadena_p)

    def _formula(self, nodo, par, cadena_p):
        """Fórmula de Word (OMML) como texto en una línea, con sus subíndices y superíndices
        («θc = arcsen (naire/ncórnea) ≈ 46,6°»), y una duda: hay que componerla a mano."""
        f = self._formato(None, cadena_p)
        trozos = []

        def poner(texto, pos):
            if texto:
                trozos.append(Trozo(texto, **dict(f, pos=pos or f.get('pos', ''))))

        def hijo(el, nombre):
            return el.find(MM + nombre)

        def rec(el, pos='', entre_parentesis=False):
            t = el.tag[len(MM):] if el.tag.startswith(MM) else ''
            hijos = [x for x in el if not x.tag.endswith('Pr')]
            if t == 'r':
                txt = ''.join(x.text or '' for x in el.iter(MM + 't'))
                txt = re.sub(r'\s*([=≈<>≤≥±×·])\s*', r' \1 ', txt)
                poner(txt, pos)
            elif t in ('sSub', 'sSup', 'sSubSup'):
                rec(hijo(el, 'e'), pos)
                if hijo(el, 'sub') is not None:
                    rec(hijo(el, 'sub'), 'sub')
                if hijo(el, 'sup') is not None:
                    rec(hijo(el, 'sup'), 'sup')
            elif t == 'f':
                # Entre paréntesis si no los lleva ya: «arcsen (naire/ncórnea)»
                if not entre_parentesis:
                    poner('(', pos)
                rec(hijo(el, 'num'), pos); poner('/', pos); rec(hijo(el, 'den'), pos)
                if not entre_parentesis:
                    poner(')', pos)
            elif t == 'func':
                rec(hijo(el, 'fName'), pos); poner(' ', pos); rec(hijo(el, 'e'), pos)
            elif t == 'd':
                poner('(', pos)
                for k, e in enumerate(el.findall(MM + 'e')):
                    if k:
                        poner(', ', pos)
                    rec(e, pos, True)
                poner(')', pos)
            elif t == 'rad':
                poner('√(', pos); rec(hijo(el, 'e'), pos, True); poner(')', pos)
            elif t.endswith('Pr'):
                return
            else:
                for x in hijos:
                    rec(x, pos, entre_parentesis and len(hijos) == 1)
        rec(nodo)
        if trozos:
            trozos[0].duda = 'fórmula de Word pasada a texto: compónla a mano'
            par.trozos.extend(trozos)

    def _formato(self, rpr, cadena_p):
        cadena_r = []
        rs = _val(rpr, 'rStyle')
        if rs:
            cadena_r = self._cadena(rs)
        fuentes = [rpr] + [e['rpr'] for e in cadena_r] + [e['rpr'] for e in cadena_p] + [self.rpr_defecto]

        def primero(fn):
            for f in fuentes:
                if f is None:
                    continue
                v = fn(f)
                if v is not None:
                    return v
            return None

        u = primero(lambda f: _val(f, 'u'))
        va = primero(lambda f: _val(f, 'vertAlign'))
        sz = primero(lambda f: _val(f, 'sz'))
        return dict(
            b=bool(primero(lambda f: _activo(f, 'b'))),
            i=bool(primero(lambda f: _activo(f, 'i'))),
            u=bool(u and u != 'none'),
            pos={'superscript': 'sup', 'subscript': 'sub'}.get(va, ''),
            pt=int(sz) / 2 if sz else 0.0,
        )

    def _run(self, r, par, cadena_p, rels):
        f = self._formato(r.find(W + 'rPr'), cadena_p)
        texto = []
        for x in r:
            if x.tag == W + 'fldChar':
                # Campo HYPERLINK de Word: begin, instrucción, separate, texto visible, end.
                tipo = x.get(W + 'fldCharType')
                if tipo == 'begin':
                    self._campo = ''
                elif tipo == 'separate':
                    self._url_campo = _url_de_campo(self._campo or '')
                    self._campo = None
                elif tipo == 'end':
                    self._url_campo, self._campo = '', None
            elif x.tag == W + 'instrText':
                if self._campo is not None:
                    self._campo += x.text or ''
            elif x.tag == W + 't':
                texto.append(x.text or '')
            elif x.tag == W + 'tab':
                texto.append('\t')
            elif x.tag in (W + 'br', W + 'cr'):
                if x.get(W + 'type') in (None, 'textWrapping'):
                    texto.append('\n')
            elif x.tag == W + 'noBreakHyphen':
                texto.append('‑')
            elif x.tag == W + 'sym':
                texto.append(chr(int(x.get(W + 'char'), 16)) if x.get(W + 'char') else '')
            elif x.tag == W + 'endnoteReference':
                nid = x.get(W + 'id')
                num = self.notas_finales.setdefault(nid, len(self.notas_finales) + 1)
                par.trozos.append(Trozo(str(num), nota=num, **f))
            elif x.tag in (W + 'drawing', W + 'pict', '{http://schemas.openxmlformats.org/markup-compatibility/2006}AlternateContent'):
                blips = list(x.iter(A + 'blip'))
                for blip in blips:
                    destino = rels.get(blip.get(R + 'embed'))
                    if destino:
                        par.imagenes.append(destino)
                # Imágenes VML (Word guardado desde un .doc; en AlternateContent, solo si no
                # hay la otra). Sin r:id la imagen se perdió al convertir: queda su sitio («»),
                # para buscarle un archivo suelto.
                for img in ([] if blips else x.iter(V + 'imagedata')):
                    par.imagenes.append(rels.get(img.get(R + 'id')) or '')
        if texto:
            par.trozos.append(Trozo(''.join(texto), url=self._url or self._url_campo, **f))

    def imagen(self, ruta):
        return self.z.read(ruta)
