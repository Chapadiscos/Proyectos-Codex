"""Generación de ICML (formato de InCopy) con los estilos de la maqueta.

InDesign coloca el ICML aplicando los estilos del documento que tengan el mismo nombre
(los de grupo se escriben «Grupo:Estilo»). Las dudas van con la condición «Dudas»
(resaltado que no se imprime) y una nota de InDesign con el motivo.
"""
import re
import unicodedata
from dataclasses import replace
from xml.sax.saxutils import escape, quoteattr

from . import citas as mod_citas

SIN_ESTILO = 'CharacterStyle/$ID/[No character style]'
# Una condición (texto condicional) por tipo de duda: el color dice qué revisar. El motivo
# concreto de cada una está en el informe HTML (y en una nota, si [dudas] notas = true).
# En el ICML, AppliedConditions es una lista separada por espacios: un nombre con espacios
# se lee como varias referencias (con «Duda: carácter» InDesign se cerraba al colocar el
# archivo). Por eso aquí van con guion; importar.jsx las renombra al final («Duda estilo»).
CONDICIONES = [            # (nombre, color de InDesign, palabras del motivo)
    ('Duda-caracter', 'Red', ('carácter extraño',)),
    ('Duda-cita', 'LightBlue', ('cita',)),
    ('Duda-salto', 'Orange', ('salto',)),
    ('Duda-figura', 'Cyan', ('figura', 'imagen', 'tabla', 'archivo')),
    ('Duda-estilo', 'Yellow', ()),        # el resto: ¿ladillo, viñeta o texto?
]


def condicion(motivo):
    m = motivo.lower()
    return next(n for n, _, palabras in CONDICIONES if not palabras or any(p in m for p in palabras))


# Lo que no va en el texto corrido: se coloca en la mesa de trabajo o se omite.
FUERA_DEL_TEXTO = ('pie_figura', 'imagen', 'rotulo_material', 'etiqueta_imagen', 'titulo_tabla', 'tabla', 'pie_tabla')
SIN_CITAS = ('bibliografia', 'titulo_tabla', 'pie_figura', 'pie_video', 'capitulo', 'autores', 'filiacion', 'palabras_clave_en',
             'titulo', 'titulo_ing', 'centro', 'comunicacion', 'titulo_resumen', 'palabras_clave',
             'comentarista', 'titulo_comentario', 'autor_comentario')
# Papel → clave de [parrafo] cuando no se llaman igual.
ESTILO_DE = {'titulo': 'capitulo_titulo'}
# En ladillos y títulos la negrita la pone el estilo.
SIN_NEGRITA = ('ladillo1', 'ladillo2', 'ladillo3', 'titulo_bibliografia', 'titulo_ideas', 'titulo_caso', 'autores',
               'titulo', 'titulo_ing', 'titulo_resumen', 'centro', 'comunicacion',
               'comentarista', 'titulo_comentario', 'autor_comentario', 'antetitulo', 'entradilla', 'autor_noticia',
               'sumario', 'oferta_titulo', 'oferta_rotulo', 'cuadro_titulo', 'cuadro_rotulo')


def partes_estilo(nombre):
    """'Grupo/Subgrupo/Estilo' → ['Grupo', 'Subgrupo', 'Estilo']. Una barra del propio nombre
    va escrita «\\/» («Portadilla/Resumen/Ladillo Resumen\\/Abstract»)."""
    return [p.replace('\0', '/') for p in nombre.replace('\\/', '\0').split('/')]


def ref_estilo(tipo, nombre):
    """'Ladillos/Ladillo 1' → 'ParagraphStyle/Ladillos%3aLadillo 1'"""
    return '%s/%s' % (tipo, '%3a'.join(partes_estilo(nombre)))


def ref_condicion(nombre):
    """'Duda-cita' → 'Condition/Duda-cita'. Sin espacios ni «:» (ver CONDICIONES)."""
    assert ' ' not in nombre and ':' not in nombre, nombre
    return 'Condition/' + nombre


LISTA = ('lista_num', 'vineta', 'texto_vineta')
# Espacio después «el del interlineado» (última viñeta): marca en puntos que jsx/importar.jsx
# cambia por el interlineado del párrafo
ESPACIO_INTERLINEADO = 0.0123
NIVEL_LADILLO = {'ladillo1': 1, 'titulo_bibliografia': 1, 'ladillo2': 2, 'ladillo3': 3}


SANGRAR_AQUI = '\ue007'     # marca interna: en el ICML, el carácter «Sangrar aquí» (<?ACE 7?>)
RE_NUMERO_LADILLO = re.compile(r'^\s*\d+(?:\.\d+)*\.?\s+(?=\S)')


def sangrar_tras_numero(trozos):
    """«3. Pasos» → «3. ⟨Sangrar aquí⟩Pasos»: si el ladillo pasa a otra línea, se alinea con el
    texto y no con el número (norma para todas las publicaciones)."""
    m = RE_NUMERO_LADILLO.match(''.join(t.texto for t in trozos))
    if not m:
        return trozos
    res, n = [], m.end()
    for t in trozos:
        if n is not None and n <= len(t.texto):
            res.append(replace(t, texto=t.texto[:n] + SANGRAR_AQUI + t.texto[n:]))
            n = None
            continue
        res.append(t)
        if n is not None:
            n -= len(t.texto)
    return res


LISTA_PROPIA = 'NumberingList/Listas numeradas'


def continua_numeracion(visibles, k):
    """¿El elemento numerado k sigue la cuenta de uno anterior? Solo si, dentro de la misma
    lista, el anterior de su nivel o superior es numerado y de su mismo nivel; los de niveles
    más profundos (sublistas) y el texto dentro de la lista no la cortan."""
    n = max(visibles[k].nivel, 1)
    for a in reversed(visibles[:k]):
        if a.papel not in LISTA:
            return False
        if a.papel == 'texto_vineta' or max(a.nivel, 1) > n:
            continue
        return a.papel == 'lista_num' and max(a.nivel, 1) == n
    return False


class Generador:
    def __init__(self, conf):
        self.conf = conf
        # Papeles que una publicación puede no tener: usan el estilo de otro (como propone
        # nueva_publicacion.py al darla de alta)
        self.parrafo = dict(conf['parrafo'])
        for papel, otro in (('texto_vineta', 'texto'), ('texto_ideas', 'texto'), ('titulo_ideas', 'ladillo2'),
                            ('titulo_caso', 'ladillo2'), ('texto_caso', 'texto'), ('pie_figura_caso', 'pie_figura'),
                            ('ladillo_comentario', 'texto'), ('pie_video', 'pie_figura'),
                            ('palabras_clave_en', 'palabras_clave'), ('filiacion', 'centro'),
                            ('antetitulo', 'texto'), ('entradilla', 'texto'), ('sumario', 'texto'),
                            ('autor_noticia', 'autores')):
            if not self.parrafo.get(papel) and otro in self.parrafo:
                self.parrafo[papel] = self.parrafo[otro]
        self.caracter = conf['caracter']
        self.usados_p, self.usados_c = set(), set()
        self.estilo_actual = ''
        self.n_dudas = 0
        self.registro = []      # cada duda con su texto y su motivo (informes/<capítulo>-marcas.json)
        self.con_notas = conf.get('dudas', {}).get('notas', False)
        self.enlaces = []       # hipervínculos del Word: (Self de su HyperlinkTextSource, dirección)

    # ---- piezas -------------------------------------------------------------
    def estilo_caracter(self, t):
        # Los estilos de párrafo con otra fuente (Avenir, BC Civitas) tienen sus propios
        # estilos de negrita y cursiva; un valor vacío deja ese formato sin aplicar.
        car = dict(self.caracter)
        grupo = partes_estilo(self.estilo_actual)[0]
        car.update(self.conf.get('caracter_por_grupo', {}).get(grupo, {}))
        if t.b and t.i:
            return car.get('negrita_cursiva') or car.get('negrita') or None
        if t.b:
            return car.get('negrita') or None
        if t.i:
            return car.get('cursiva') or None
        if t.pos == 'sup':
            return self.caracter['superindice']
        return None

    def rango(self, t, quitar_negrita=False, duda_extra=''):
        from dataclasses import replace
        raro = next((c for c in t.texto if _caracter_raro(c)), None)
        if raro and not t.duda:
            t = replace(t, duda='Carácter extraño %s (U+%04X): ¿qué debería ser?' % (
                unicodedata.name(raro, 'sin nombre'), ord(raro)))
        if quitar_negrita:
            # Ladillos, títulos y cabeceras: el formato lo pone el estilo de párrafo.
            t = replace(t, b=False, i=False)
        simbolos = self.caracter.get('simbolos', '')
        volados = self.caracter.get('simbolos_superindice', '')
        aparte = simbolos + volados
        if aparte and any(c in aparte for c in t.texto) and len(t.texto) > 1:
            # Los símbolos van en su propio rango: con el estilo que tiene el glifo (→) o en
            # superíndice (™ ®).
            trozos = re.split('([%s])' % re.escape(aparte), t.texto)
            return ''.join(self.rango(replace(t, texto=x, duda=t.duda if k == 0 else ''), False, duda_extra)
                           for k, x in enumerate(trozos) if x)
        if volados and t.texto and all(c in volados for c in t.texto):
            t = replace(t, pos='sup', b=False, i=False)    # → estilo de superíndice (Super)
        if simbolos and t.texto and all(c in simbolos for c in t.texto):
            estilo = self.caracter['estilo_simbolos']
            self.usados_c.add(estilo)
            duda = t.duda or duda_extra
            if t.duda:
                self.anotar(t.duda, t.texto)
            return '<CharacterStyleRange AppliedCharacterStyle=%s%s>%s</CharacterStyleRange>' % (
                quoteattr(ref_estilo('CharacterStyle', estilo)),
                (' AppliedConditions=%s' % quoteattr(ref_condicion(condicion(duda)))) if duda else '',
                self.enlace('<Content>%s</Content>' % escape(t.texto), t))
        estilo = self.estilo_caracter(t)
        if t.url and not estilo and self.caracter.get('hipervinculo'):
            estilo = self.caracter['hipervinculo']     # [caracter] hipervinculo: el del libro
        attrs = ' AppliedCharacterStyle=%s' % quoteattr(ref_estilo('CharacterStyle', estilo) if estilo else SIN_ESTILO)
        if estilo:
            self.usados_c.add(estilo)
        if t.pos == 'sub' or (t.pos == 'sup' and estilo != self.caracter['superindice']):
            attrs += ' Position="%s"' % ('Subscript' if t.pos == 'sub' else 'Superscript')
        duda = t.duda or duda_extra
        if duda:
            attrs += ' AppliedConditions=%s' % quoteattr(ref_condicion(condicion(duda)))
        nota = self.nota(t.duda) if t.duda else ''
        texto = t.texto.replace('\n', ' ')
        if t.duda:
            self.anotar(t.duda, texto)
        contenido = '<Content>%s</Content>' % escape(texto)
        contenido = contenido.replace(SANGRAR_AQUI, '<?ACE 7?>')     # dentro de <Content>, como InDesign
        contenido = self.enlace(contenido, t)
        return '<CharacterStyleRange%s>%s%s</CharacterStyleRange>' % (attrs, nota, contenido)

    def enlace(self, contenido, t):
        """El texto de un hipervínculo del Word, dentro de su HyperlinkTextSource: al colocar el
        ICML, InDesign crea el hipervínculo (y reutiliza el destino si la dirección se repite)."""
        if not t.url:
            return contenido
        src = 'hts_word_%d' % (len(self.enlaces) + 1)
        self.enlaces.append((src, t.url))
        return '<HyperlinkTextSource Self="%s" Name="Hipervínculo del Word %d" Hidden="false">%s</HyperlinkTextSource>' % (
            src, len(self.enlaces), contenido)

    def defs_enlaces(self, cuerpo):
        """Destinos e hipervínculos de los HyperlinkTextSource que lleva este ICML."""
        # InDesign junta los destinos de distintos ICML por DestinationUniqueKey: la clave sale de
        # la dirección (misma dirección → mismo destino; con 1, 2, 3… en cada ICML se mezclaban).
        import zlib
        usados = [(src, url) for src, url in self.enlaces if '"%s"' % src in cuerpo]
        destinos, antes, despues = {}, [], []
        for src, url in usados:
            if url not in destinos:
                destinos[url] = 'HyperlinkURLDestination/url_word_%d' % (len(destinos) + 1)
                antes.append('<HyperlinkURLDestination Self=%s Name=%s DestinationURL=%s Hidden="false" '
                             'DestinationUniqueKey="%d"/>' % (quoteattr(destinos[url]), quoteattr(url[:250]),
                                                              quoteattr(url), 100000000 + zlib.crc32(url.encode()) % 900000000))
            n = src.rsplit('_', 1)[1]
            despues.append('<Hyperlink Self="hl_word_%s" Name="Hipervínculo del Word %s" Source="%s" Visible="false" '
                           'Highlight="None" Width="Thin" BorderStyle="Solid" Hidden="false" DestinationUniqueKey="%d">'
                           '<Properties><BorderColor type="enumeration">Black</BorderColor>'
                           '<Destination type="object">%s</Destination></Properties></Hyperlink>' % (
                               n, n, src, 100000000 + zlib.crc32(('%s|%s' % (n, url)).encode()) % 900000000, destinos[url]))
        return ''.join(antes), ''.join(despues)

    def anotar(self, motivo, texto):
        """Apunta una duda para la ventana «Recorrer marcas» (el nombre de la condición, ya con
        espacio, como queda en InDesign)."""
        self.registro.append({'condicion': condicion(motivo).replace('-', ' '), 'texto': texto, 'motivo': motivo})

    def nota(self, texto):
        self.n_dudas += 1
        if not self.con_notas:
            return ''
        return ('<Note><ParagraphStyleRange><CharacterStyleRange><Content>%s</Content>'
                '</CharacterStyleRange></ParagraphStyleRange></Note>') % escape(texto)

    def estilo_primera_palabra(self, trozos):
        """Estilo de carácter de la primera palabra si la lleva entera («Anestesia» en negrita
        al empezar un paso numerado), o None."""
        for k, t in enumerate(trozos):
            if not re.search(r'\w', t.texto):
                if t.texto.strip():
                    return None         # empieza por puntuación
                continue
            m = re.match(r'\s*\w+', t.texto)
            if not m:
                return None
            entera = m.end() < len(t.texto) or k + 1 == len(trozos) or not re.match(r'\w', trozos[k + 1].texto)
            return self.estilo_caracter(t) if entera else None
        return None

    def parrafo_xml(self, estilo, trozos, dudas=(), attrs='', ultimo=False, quitar_negrita=False, numerada=False):
        trozos = espacios(trozos)
        self.usados_p.add(estilo)
        self.estilo_actual = estilo
        cuerpo = []
        # Lista numerada: el número lleva el estilo de carácter de la primera palabra (norma para
        # todas las publicaciones: «1. Anestesia…» con «1.» también en negrita)
        # La lista va en Properties (como atributo InDesign la ignora).
        props = []
        if numerada:
            props.append('<AppliedNumberingList type="object">%s</AppliedNumberingList>' % escape(LISTA_PROPIA))
        if numerada and not quitar_negrita:
            car = self.estilo_primera_palabra(trozos)
            if car:
                props.append('<NumberingCharacterStyle type="object">%s</NumberingCharacterStyle>'
                             % escape(ref_estilo('CharacterStyle', car)))
        if props:
            cuerpo.append('<Properties>%s</Properties>' % ''.join(props))
        duda_parrafo = ' · '.join(dudas)
        if duda_parrafo:
            self.anotar(duda_parrafo, ''.join(t.texto for t in trozos).replace('\n', ' '))
            nota = self.nota(duda_parrafo)
            if nota:
                cuerpo.append('<CharacterStyleRange AppliedCharacterStyle="%s" AppliedConditions=%s>%s'
                              '<Content></Content></CharacterStyleRange>' % (
                                  SIN_ESTILO, quoteattr(ref_condicion(condicion(duda_parrafo))), nota))
        cuerpo += [self.rango(t, quitar_negrita, duda_parrafo) for t in trozos if t.texto]
        fin = '' if ultimo else '<CharacterStyleRange AppliedCharacterStyle="%s"><Br/></CharacterStyleRange>' % SIN_ESTILO
        return '<ParagraphStyleRange AppliedParagraphStyle=%s%s>%s%s</ParagraphStyleRange>' % (
            quoteattr(ref_estilo('ParagraphStyle', estilo)), attrs, ''.join(cuerpo), fin)

    # ---- historia principal -------------------------------------------------
    def historia(self, elementos):
        n_bib = sum(1 for e in elementos if e.papel == 'bibliografia')
        cc = self.conf.get('citas', {})
        partes, anterior = [], None
        visibles = [e for e in elementos if e.papel not in FUERA_DEL_TEXTO]
        # Un párrafo con espacio antes (Comentarios de Acta): el de delante no suma su espacio después
        for k in range(1, len(visibles)):
            if visibles[k].datos.get('espacio_antes'):
                visibles[k - 1].datos.pop('fin_bibliografia', None)
        # [reglas] pegar_a_vinetas: el párrafo que presenta una lista va pegado a la primera
        # viñeta (sin espacio después)
        if self.conf.get('reglas', {}).get('pegar_a_vinetas'):
            for k in range(len(visibles) - 1):
                if visibles[k + 1].papel in ('vineta', 'lista_num') and visibles[k].papel not in ('vineta', 'lista_num'):
                    visibles[k].datos['sin_espacio_despues'] = True
        # [reglas] espacio_tras_vinetas (en puntos): la última viñeta de una lista se separa del
        # texto que sigue; no si lo que sigue es un ladillo o un párrafo con su propio espacio antes
        # Sin número (norma para todas las publicaciones, usuario 2026-12-11): el interlineado del
        # párrafo; como aquí no se sabe, va la marca ESPACIO_INTERLINEADO y la importación
        # (jsx/importar.jsx) le pone su interlineado. Entre viñetas, aunque sean de distinto
        # nivel, nada. espacio_tras_vinetas = false lo quita.
        tras_vin = self.conf.get('reglas', {}).get('espacio_tras_vinetas', 'interlineado')
        if tras_vin == 'interlineado':
            tras_vin = ESPACIO_INTERLINEADO
        if tras_vin is not False:
            # Entre viñetas (aunque sean de distinto nivel), sin espacio: el estilo de un nivel
            # puede traer espacio después y solo lo anula «entre párrafos del mismo estilo»
            for k in range(len(visibles) - 1):
                if visibles[k].papel in ('vineta', 'lista_num') and visibles[k + 1].papel in ('vineta', 'lista_num') \
                        and visibles[k].nivel != visibles[k + 1].nivel:
                    visibles[k].datos['sin_espacio_despues'] = True
        if tras_vin is not None and tras_vin is not False:
            separa_solo = set(NIVEL_LADILLO) | {'ladillo_comentario', 'comentarista', 'titulo_comentario'}
            for k in range(len(visibles) - 1):
                a, b = visibles[k], visibles[k + 1]
                if (a.papel in ('vineta', 'lista_num') and b.papel not in LISTA
                        and b.papel not in separa_solo and not b.datos.get('espacio_antes')):
                    a.datos['espacio_tras_lista'] = tras_vin
        for k, e in enumerate(visibles):
            trozos = e.trozos
            if e.papel not in SIN_CITAS:
                trozos, _ = mod_citas.normalizar(trozos, n_bib, cc.get('rango_minimo', 3), cc.get('guion', '–'),
                                                 cc.get('corchetes', False))
            trozos = referencias_sin_formato(puntuacion_tras_referencias(trozos))
            attrs = ''
            if e.papel == 'vineta':
                estilo = self.parrafo['vineta%d' % max(e.nivel, 1)]
                # Viñeta escrita en el texto (publicaciones sin estilo de viñeta: Información
                # Oftalmológica): el carácter del autor («-», «–», «•»…) o el de la regla si en Word
                # es una lista, espacio de cuadratín y «Sangrar aquí» (usuario 2026-12-18)
                marca = self.conf.get('reglas', {}).get('vineta_escrita')
                if marca and trozos:
                    from dataclasses import replace
                    c = e.datos.get('falsa')
                    c = c if c and c in '-–—•·▪' else (marca if isinstance(marca, str) else '•')
                    # en un trozo propio, en redonda aunque el texto empiece en negrita
                    trozos = [replace(trozos[0], texto=c + '\u2002' + SANGRAR_AQUI, b=False, i=False, u=False,
                                      pos='', nota=0, duda=''),
                              replace(trozos[0], texto=trozos[0].texto.lstrip())] + trozos[1:]
            elif e.papel == 'oferta_guion':
                # Condición de una oferta de empleo (Información Oftalmológica): raya, espacio y
                # «Sangrar aquí», escritos, como en la revista (2026 N.4 p.33)
                estilo = self.parrafo['oferta_guion']
                if trozos:
                    from dataclasses import replace
                    trozos = [replace(trozos[0], texto='\u2013 ' + SANGRAR_AQUI, b=False, i=False, u=False,
                                      pos='', nota=0, duda=''),
                              replace(trozos[0], texto=trozos[0].texto.lstrip())] + trozos[1:]
            elif e.papel == 'lista_num':
                # Estilo propio de lista numerada si la publicación lo tiene (más sitio para «10.»)
                n = max(e.nivel, 1)
                estilo = self.parrafo.get('vineta_num%d' % n) or self.parrafo['vineta%d' % n]
                # Cada elemento con su nivel: un subnivel vuelve a empezar en 1 tras cada elemento
                # numerado de nivel superior, y el superior sigue su cuenta tras la sublista.
                attrs = ' BulletsAndNumberingListType="NumberedList" NumberingLevel="%d"' % n
                # Lista propia: en algunas maquetas (Monografías SEG) el estilo de viñeta numerada
                # comparte la lista [Por defecto] con los ladillos y su cuenta los descuadraba
                # (tras «1…4», el ladillo siguiente salía 9.5 en vez de 9.4).
                self.usa_lista_propia = True
                if not continua_numeracion(visibles, k):
                    attrs += ' NumberingContinue="false"'
            elif e.papel == 'capitulo':
                # Galerada: título y autores al principio del texto, con sus estilos, para
                # copiarlos en la portadilla de la Biblioteca de la publicación.
                from dataclasses import replace
                estilo = self.parrafo['capitulo_titulo']
                trozos = [replace(e.trozos[0], texto='%s. %s' % (e.datos['numero'], e.datos['titulo']), b=False, i=False)]
            elif e.datos.get('cargo') and self.parrafo.get('cargo'):
                # Cargo de una firma (In memoriam) con su estilo propio, en redonda
                from dataclasses import replace
                estilo = self.parrafo['cargo']
                trozos = [replace(t, i=False) for t in trozos]
            elif e.papel.startswith('cuadro_'):
                # Cuadros de una noticia (Información Oftalmológica): sus estilos, o ladillo y texto
                estilo = self.parrafo.get(e.papel) or self.parrafo['texto' if e.papel == 'cuadro_texto' else 'ladillo2']
            else:
                estilo = self.parrafo[ESTILO_DE.get(e.papel, e.papel)]
                # [reglas] titulo_bibliografia = "Referencias": el título que lleva la bibliografía
                # en la publicación, en vez de «Bibliografía» (Información Oftalmológica: notas de
                # prensa con «Referencias», usuario 2026-12-19)
                tb = self.conf.get('reglas', {}).get('titulo_bibliografia')
                if e.papel == 'titulo_bibliografia' and isinstance(tb, str) and tb and trozos:
                    from dataclasses import replace
                    trozos = [replace(trozos[0], texto=tb, b=False, i=False, u=False, pos='', nota=0, duda='')]
            # Ladillos seguidos: el de nivel inferior, justo debajo de otro, sin espacio antes
            # (norma para todas las publicaciones, salvo las que piden el espacio de cada estilo:
            # [reglas] espacio_entre_ladillos = true, Información Oftalmológica)
            if anterior is not None and not self.conf.get('reglas', {}).get('espacio_entre_ladillos') \
                    and NIVEL_LADILLO.get(e.papel, 0) > NIVEL_LADILLO.get(anterior.papel, 9):
                attrs += ' SpaceBefore="0"'
            # Cada bibliografía empieza en 1 (varias en un documento: los comentarios de Acta)
            if e.papel == 'bibliografia' and (k == 0 or visibles[k - 1].papel != 'bibliografia'):
                attrs += ' NumberingContinue="false"'
            if e.datos.get('sin_numeracion'):
                attrs += ' BulletsAndNumberingListType="NoList"'      # ladillo sin número («Parte I. …»)
            if e.datos.get('pagina_nueva'):
                attrs += ' StartParagraph="NextPage"'
            if e.datos.get('sin_espacio_despues'):
                attrs += ' SpaceAfter="0"'
            elif e.datos.get('espacio_tras_lista') is not None:
                attrs += ' SpaceAfter="%s"' % e.datos['espacio_tras_lista']     # en puntos
            entre = self.conf.get('reglas', {}).get('espacio_entre_articulos')
            if e.datos.get('espacio_antes') and entre is not None and k > 0:
                attrs += ' SpaceBefore="%s"' % entre        # en puntos; no en el primero de la sección
            tras_bib = self.conf.get('reglas', {}).get('espacio_tras_bibliografia')
            if e.datos.get('fin_bibliografia') and tras_bib is not None:
                attrs += ' SpaceAfter="%s"' % tras_bib       # en puntos
            if e.papel in NIVEL_LADILLO:
                trozos = sangrar_tras_numero(trozos)
            quitar = e.papel in SIN_NEGRITA and not e.datos.get('cargo')   # el cargo de una firma, en cursiva
            partes.append(self.parrafo_xml(estilo, trozos, e.dudas, attrs, ultimo=k == len(visibles) - 1,
                                           quitar_negrita=quitar, numerada=e.papel == 'lista_num'))
            anterior = e
        return self.documento(''.join(partes))

    # ---- piezas sueltas -----------------------------------------------------
    def pie_figura(self, e):
        """Pie con «Figura N.» en el estilo de carácter de la etiqueta."""
        trozos = espacios(list(e.trozos))       # antes de separar la etiqueta («Figura 1B .»)
        m = re.match(r'^\s*(Fig(?:ura|s)?\.?\s*\d+(?:\.\d+)*\s*[A-Za-z]?\s*[.:]?)', ''.join(t.texto for t in trozos))
        etiqueta = self.caracter.get('etiqueta_figura')
        if m and etiqueta:
            from dataclasses import replace
            n, resto = len(m.group(1)), []
            primero = []
            for t in trozos:
                if n <= 0:
                    resto.append(t)
                elif len(t.texto) <= n:
                    primero.append(t)
                    n -= len(t.texto)
                else:
                    primero.append(replace(t, texto=t.texto[:n]))
                    resto.append(replace(t, texto=t.texto[n:]))
                    n = 0
            texto_etq = ''.join(t.texto for t in primero)
            signo = self.caracter.get('signo_figura')
            if signo:
                # «Figura 4.1.» → «Figura 4.1:» (o el signo que pida la publicación)
                texto_etq = re.sub(r'\s*[.:]?\s*$', '', texto_etq) + signo
                if resto and not resto[0].texto[:1].isspace():
                    resto[0] = replace(resto[0], texto=' ' + resto[0].texto)
            self.usados_c.add(etiqueta)
            etq = '<CharacterStyleRange AppliedCharacterStyle=%s><Content>%s</Content></CharacterStyleRange>' % (
                quoteattr(ref_estilo('CharacterStyle', etiqueta)), escape(texto_etq))
            estilo = self.parrafo['pie_figura_caso' if e.datos.get('caso') else 'pie_figura']
            self.usados_p.add(estilo)
            self.estilo_actual = estilo
            cuerpo = etq + ''.join(self.rango(replace(t, b=False)) for t in resto if t.texto)
            xml = '<ParagraphStyleRange AppliedParagraphStyle=%s>%s</ParagraphStyleRange>' % (
                quoteattr(ref_estilo('ParagraphStyle', estilo)), cuerpo)
        else:
            xml = self.parrafo_xml(self.parrafo['pie_figura_caso' if e.datos.get('caso') else 'pie_figura'], trozos, ultimo=True)
        return self.documento(xml)

    def tabla(self, titulo, tabla, pies, ancho_mm):
        """Tabla con su título y sus notas al pie. Celdas combinadas de Word respetadas."""
        t = self.conf.get('tabla', {})
        if titulo is not None and not t.get('celda_titulo'):
            # Sin estilo de celda para el título: va encima de la tabla, como párrafo.
            return self.documento(self.parrafo_xml(self.parrafo['titulo_tabla'], titulo.trozos, titulo.dudas,
                                                   quitar_negrita=True) + self.tabla_xml(tabla, ancho_mm, t, pies))
        return self.documento(self.tabla_xml(tabla, ancho_mm, t, pies, titulo))

    def tabla_xml(self, tabla, ancho_mm, t, pies=(), titulo=None):
        """La tabla; el título, en una primera fila de una sola celda (estilo «celda_titulo»), y
        las notas que van debajo en el Word, en una fila de pie dentro de ella."""
        ident = 'tb%d' % tabla.indice
        ncol = len(tabla.anchos) or max(sum(c[0] for c in fila) for fila in tabla.combinadas)
        total = sum(tabla.anchos) or ncol
        anchos_pt = [(a or total / ncol) / total * ancho_mm * 72 / 25.4 for a in (tabla.anchos or [1] * ncol)]
        # Rejilla: para cada celda real, su columna, filas que ocupa (vMerge) y columnas.
        celdas = []
        for r, (fila, comb) in enumerate(zip(tabla.filas, tabla.combinadas)):
            col = 0
            for parrafos, (span, vm) in zip(fila, comb):
                if vm == 'continue':
                    col += span
                    continue
                rowspan = 1
                if vm == 'restart':
                    for r2 in range(r + 1, len(tabla.filas)):
                        c2, hecho = 0, False
                        for (sp2, vm2) in tabla.combinadas[r2]:
                            if c2 == col:
                                hecho = vm2 == 'continue'
                                break
                            c2 += sp2
                        if not hecho:
                            break
                        rowspan += 1
                celdas.append((r, col, rowspan, span, parrafos))
                col += span
        nfilas = len(tabla.filas)
        npie = 1 if pies else 0
        ntit = 1 if titulo is not None else 0     # el título, fila 0; la tabla de Word, debajo
        # La primera fila del Word es cabecera si hay más; una tabla de una sola fila («Tabla 9.1»,
        # una celda con la lista) va de cuerpo: InDesign no monta tablas sin filas de cuerpo.
        ncab = 1 if nfilas > 1 else 0
        est_tabla = t.get('estilo', '')
        xml = ['<CharacterStyleRange AppliedCharacterStyle="%s"><Table Self="%s" HeaderRowCount="%d" FooterRowCount="%d" '
               'BodyRowCount="%d" ColumnCount="%d"%s TableDirection="LeftToRightDirection">' % (
                   SIN_ESTILO, ident, ncab + ntit, npie, nfilas - ncab, ncol,
                   (' AppliedTableStyle=%s' % quoteattr(ref_estilo('TableStyle', est_tabla))) if est_tabla else '')]
        for r in range(nfilas + npie + ntit):
            xml.append('<Row Self="%sRow%d" Name="%d" AutoGrow="true"/>' % (ident, r, r))
        for c in range(ncol):
            xml.append('<Column Self="%sColumn%d" Name="%d" SingleColumnWidth="%.3f"/>' % (ident, c, c, anchos_pt[c]))
        if ntit:
            est_celda = t['celda_titulo']
            contenido = self.parrafo_xml(self.parrafo['titulo_tabla'], titulo.trozos, titulo.dudas, ultimo=True,
                                         quitar_negrita=True)
            xml.append('<Cell Self="%si0i0" Name="0:0" RowSpan="1" ColumnSpan="%d" AppliedCellStyle=%s>%s</Cell>' % (
                ident, ncol, quoteattr(ref_estilo('CellStyle', est_celda)), contenido))
        for r, col, rowspan, span, parrafos in celdas:
            cab = r == 0 and ncab
            est_celda = t.get('celda_cabecera' if cab else 'celda', '')
            est_par = self.parrafo['celda_cabecera' if cab else 'celda']
            ps = [p for p in parrafos] or []
            while len(ps) > 1 and not ps[-1].texto.strip():
                ps.pop()
            contenido = ''.join(
                self.parrafo_xml(est_par, _limpios(p.trozos), ultimo=k == len(ps) - 1, quitar_negrita=cab)
                for k, p in enumerate(ps))
            xml.append('<Cell Self="%si%di%d" Name="%d:%d" RowSpan="%d" ColumnSpan="%d"%s>%s</Cell>' % (
                ident, col, r + ntit, col, r + ntit, rowspan, span,
                (' AppliedCellStyle=%s' % quoteattr(ref_estilo('CellStyle', est_celda))) if est_celda else '',
                contenido))
        if pies:
            est_celda = t.get('celda_pie', '')
            contenido = ''.join(self.parrafo_xml(self.parrafo['pie_tabla'], _limpios(p.trozos), p.dudas,
                                                 ultimo=k == len(pies) - 1) for k, p in enumerate(pies))
            xml.append('<Cell Self="%si0i%d" Name="0:%d" RowSpan="1" ColumnSpan="%d"%s>%s</Cell>' % (
                ident, nfilas + ntit, nfilas + ntit, ncol,
                (' AppliedCellStyle=%s' % quoteattr(ref_estilo('CellStyle', est_celda))) if est_celda else '',
                contenido))
        xml.append('</Table></CharacterStyleRange>')
        estilo = self.parrafo['texto']
        self.usados_p.add(estilo)
        return '<ParagraphStyleRange AppliedParagraphStyle=%s>%s</ParagraphStyleRange>' % (
            quoteattr(ref_estilo('ParagraphStyle', estilo)), ''.join(xml))

    def texto_simple(self, estilo, texto, estilo_caracter=None):
        self.usados_p.add(estilo)
        if estilo_caracter:
            self.usados_c.add(estilo_caracter)
        return self.documento('<ParagraphStyleRange AppliedParagraphStyle=%s><CharacterStyleRange '
                              'AppliedCharacterStyle=%s><Content>%s</Content></CharacterStyleRange>'
                              '</ParagraphStyleRange>' % (
                                  quoteattr(ref_estilo('ParagraphStyle', estilo)),
                                  quoteattr(ref_estilo('CharacterStyle', estilo_caracter) if estilo_caracter else SIN_ESTILO),
                                  escape(texto)))

    # ---- envoltorio ---------------------------------------------------------
    def documento(self, cuerpo):
        # Árbol de grupos (pueden ir unos dentro de otros) con los estilos usados.
        arbol = {}
        for nombre in sorted(self.usados_p):
            nodo, ps = arbol, partes_estilo(nombre)
            for g in ps[:-1]:
                nodo = nodo.setdefault(g, {})
            nodo[(ps[-1],)] = nombre

        def defs(nodo, camino):
            res = []
            for clave, v in nodo.items():
                if isinstance(clave, tuple):
                    res.append('<ParagraphStyle Self=%s Name=%s/>' % (
                        quoteattr(ref_estilo('ParagraphStyle', v)), quoteattr(':'.join(partes_estilo(v)))))
                else:
                    res.append('<ParagraphStyleGroup Self=%s Name=%s>%s</ParagraphStyleGroup>' % (
                        quoteattr('ParagraphStyleGroup/' + '%3a'.join(camino + [clave])), quoteattr(clave),
                        ''.join(defs(v, camino + [clave]))))
            return res
        defs_p = defs(arbol, [])
        # Solo las condiciones que lleva algún texto: las demás saldrían vacías en el panel.
        defs_cond = ''.join(
            '<Condition Self=%s Name=%s IndicatorColor="%s" IndicatorMethod="UseHighlight" '
            'UnderlineIndicatorAppearance="Wavy" Visible="true"/>' % (
                quoteattr(ref_condicion(n)), quoteattr(n), color) for n, color, _ in CONDICIONES
            if quoteattr(ref_condicion(n)) in cuerpo)
        defs_lista = ('<NumberingList Self="%s" Name="Listas numeradas" ContinueNumbersAcrossStories="false" '
                      'ContinueNumbersAcrossDocuments="false"/>' % LISTA_PROPIA
                      if getattr(self, 'usa_lista_propia', False) else '')
        defs_c = ''.join('<CharacterStyle Self=%s Name=%s/>' % (
            quoteattr(ref_estilo('CharacterStyle', n)), quoteattr(n)) for n in sorted(self.usados_c))
        destinos, hipervinculos = self.defs_enlaces(cuerpo)
        return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
                '<?aid style="50" type="snippet" readerVersion="6.0" featureSet="513" product="8.0(370)" ?>\n'
                '<?aid SnippetType="InCopyInterchange"?>\n'
                '<Document DOMVersion="8.0" Self="d">\n'
                '%s%s\n'
                '<RootCharacterStyleGroup Self="rcs"><CharacterStyle Self="%s" Name="$ID/[No character style]"/>'
                '%s</RootCharacterStyleGroup>\n'
                '<RootParagraphStyleGroup Self="rps">%s</RootParagraphStyleGroup>\n%s'
                '<Story Self="historia" AppliedTOCStyle="n" TrackChanges="false" StoryTitle="$ID/" AppliedNamedGrid="n">\n'
                '%s\n</Story>\n%s</Document>\n') % (defs_cond, defs_lista, SIN_ESTILO, defs_c, ''.join(defs_p),
                                                   destinos + '\n' if destinos else '', cuerpo,
                                                   hipervinculos + '\n' if hipervinculos else '')


ALFABETOS_RAROS = ('HEBREW', 'ARABIC', 'CYRILLIC', 'CJK', 'HANGUL', 'THAI', 'DEVANAGARI')


def _caracter_raro(c):
    """Caracteres que en un texto en español suelen ser un error del autor o de Word."""
    if c in '\t\n\u2028' + SANGRAR_AQUI:     # la marca de «Sangrar aquí» es nuestra
        return False
    cat = unicodedata.category(c)
    if cat in ('Co', 'Cn', 'Cc', 'Cs'):
        return True
    nombre = unicodedata.name(c, '')
    return any(nombre.startswith(a) for a in ALFABETOS_RAROS)


# Llamadas a tabla o figura entre paréntesis: «(Tabla 4)», «(ver Figuras 5A y 5B)», «(Fig. 2)».
RE_REFERENCIA = re.compile(r'\((?:[^()]*?\s)?(?:Tablas?|Figuras?|Figs?\.)\s*\d[^()]*\)')


# Limpiezas de espacios que se hacen siempre al importar (antes eran reglas de
# ortotipografia.toml; allí siguen para las galeradas anteriores y por si algo se escapa).
UNIDADES = r'%|mm|cm|µm|μm|nm|km|m|mg|µg|μg|ng|kg|g|ml|mL|dl|dL|l|L|h|min|s|mmHg|UI|°C|ºC|Hz'
RE_CIFRA_UNIDAD = re.compile(r'(?<=\d)([  ]?)(?:%s)(?![^\W_])' % UNIDADES)
# «Figura 3», «tabla 2», «Figs. 4 y 5», «Table 1», «Vídeo 2», «Algoritmo 1», «Cuadro 3»,
# «Gráfico 4»: espacio de no separación entre la palabra y
# su número (usuario, 2026-12-11: así no hay que corregirlo después)
RE_LLAMADA_NUMERO = re.compile(r'(?i)\b(?:fig(?:ura)?s?\.?|tablas?|figures?|tables?|v[íi]deos?|algoritmos?|cuadros?|gr[áa]ficos?)( )(?=\d)')


def espacios(trozos):
    """Dos o más espacios → uno; sin espacio antes de . , ; : ) ] ni después de ( [; y espacio
    de no separación entre la cifra y su unidad («10%», «4 mm» → «10 %», «4 mm») y entre
    «Figura», «Tabla» (y sus variantes) y su número («Figura 3», «tabla 2», «Figs. 4»)."""
    from dataclasses import replace
    texto = ''.join(t.texto for t in trozos)
    if not re.search(r' {2}| [.,;:)\]]|[(\[] |\d[  ]?(?:%s)' % UNIDADES, texto) and not RE_LLAMADA_NUMERO.search(texto):
        return trozos
    # Carácter a carácter, cada uno con su trozo; luego se vuelven a juntar.
    chars = [(c, t) for t in trozos for c in t.texto]

    def cambiar(patron, nuevo):
        """nuevo(m, chars) → [(inicio, fin, [(carácter, trozo)…])], de atrás adelante."""
        txt = ''.join(c for c, _ in chars)
        for m in reversed(list(patron.finditer(txt))):
            for ini, fin, pon in nuevo(m):
                chars[ini:fin] = pon

    cambiar(re.compile(r' {2,}'), lambda m: [(m.start() + 1, m.end(), [])])
    cambiar(re.compile(r' +(?=[.,;:)\]])'), lambda m: [(m.start(), m.end(), [])])
    cambiar(re.compile(r'(?<=[(\[]) +'), lambda m: [(m.start(), m.end(), [])])

    def cifra(m):
        cifra_t, unidad_t = chars[m.start() - 1][1], chars[m.end(1)][1]
        # No en una llamada volada («visión² m…») ni con la unidad en superíndice.
        if cifra_t.pos or unidad_t.pos or cifra_t.nota:
            return []
        if m.group(1) == ' ':
            return []
        return [(m.start(1), m.end(1), [(' ', chars[m.start(1)][1] if m.group(1) else unidad_t)])]
    cambiar(RE_CIFRA_UNIDAD, cifra)
    cambiar(RE_LLAMADA_NUMERO, lambda m: [(m.start(1), m.end(1), [('\u00a0', chars[m.start(1)][1])])])

    res = []
    for c, t in chars:
        if res and res[-1][1] is t:
            res[-1][0].append(c)
        else:
            res.append(([c], t))
    return [replace(t, texto=''.join(cs)) for cs, t in res]


def puntuacion_tras_referencias(trozos):
    """«inflamatorias. (Figura 10)» → «inflamatorias (Figura 10).», como con las citas. Si detrás
    sigue minúscula no se mueve y queda como duda."""
    from dataclasses import replace
    texto = ''.join(t.texto for t in trozos)
    casos = [m for m in re.finditer(r'([.,;:])(\s+)(' + RE_REFERENCIA.pattern + ')', texto)]
    if not casos:
        return trozos
    # Carácter a carácter, cada uno con su trozo; luego se vuelven a juntar.
    chars = [(c, t) for t in trozos for c in t.texto]
    for m in reversed(casos):
        p, ref = m.start(1), m.start(3)
        signo = chars[p]
        if texto[m.end():].lstrip()[:1].islower():
            con_duda = {}
            for k in range(ref, m.end()):
                t = chars[k][1]
                if id(t) not in con_duda:
                    con_duda[id(t)] = replace(t, duda=t.duda or
                                              'Llamada a figura o tabla con «%s» delante: ¿pasa detrás?' % signo[0])
                chars[k] = (chars[k][0], con_duda[id(t)])
            continue
        # El espacio nuevo toma el formato del signo, que venía del texto de delante.
        chars[p:m.end()] = [(' ', signo[1])] + chars[ref:m.end()] + [signo]
    res = []
    for c, t in chars:
        if res and res[-1][1] is t:
            res[-1][0].append(c)
        else:
            res.append(([c], t))
    return [replace(t, texto=''.join(cs)) for cs, t in res]


def referencias_sin_formato(trozos):
    """Las llamadas a tabla o figura entre paréntesis van en redonda, sin estilo de carácter:
    se les quita negrita, cursiva, subrayado y superíndice aunque los traigan del Word."""
    from dataclasses import replace
    texto = ''.join(t.texto for t in trozos)
    zonas = [m.span() for m in RE_REFERENCIA.finditer(texto)]
    if not zonas:
        return trozos
    res, ini = [], 0
    for t in trozos:
        fin = ini + len(t.texto)
        cortes = sorted({ini, fin} | {x for z in zonas for x in z if ini < x < fin})
        for a, b in zip(cortes, cortes[1:]):
            dentro = any(z0 <= a and b <= z1 for z0, z1 in zonas)
            res.append(replace(t, texto=t.texto[a - ini:b - ini], b=False, i=False, u=False, pos='')
                       if dentro else replace(t, texto=t.texto[a - ini:b - ini]))
        ini = fin
    return res


def _limpios(trozos):
    from .clasificar import limpiar_bordes
    return limpiar_bordes(list(trozos))[0]
