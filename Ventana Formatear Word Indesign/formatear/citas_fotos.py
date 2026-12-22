"""Dónde se cita cada foto en el texto, por lo que dice su pie (Información Oftalmológica,
usuario 2026-12-19). Las noticias no citan las fotos («Foto 2»): el pie nombra a personas
(«La Dra. Marta Cruzado Boix durante la sesión de retinoscopía») y el texto las menciona
(«La retinoscopía corrió a cargo de la Dra. Marta Cruzado Boix»). Esos trozos se marcan en
InDesign con la condición «Foto N» (la misma en el pie) para colocar cada foto junto a su cita;
al terminar de maquetar se quitan las condiciones (el texto se queda). Si el Word no trae pies, el
pie es el nombre del archivo de la foto («ponentes de la MR, de izq a dcha. Dres. Armadá, García
Feijoo… y Glez. del Valle.JPG», SOM 2026).

Todo en Python, al preparar: en ExtendScript estas búsquedas colgaban InDesign. Devuelve trozos
literales del texto y cuál de sus apariciones marcar; InDesign solo los busca tal cual."""
import re
import unicodedata

ESPACIOS = '\u00a0\u2009\u202f'
TRATAMIENTO = r'(?:Dr(?:es|as|a)?|Prof(?:es|as|a|s)?)\.?'
MAYUS = r"[A-ZÁÉÍÓÚÑ][\wáéíóúñü'’-]+"
# (un tratamiento no es un nombre: «Dr. Fernando Soler, Dr. José Belda» son dos personas)
PALABRA_NOMBRE = r"(?!(?:Dr|Dra|Dres|Dras|Prof|Profa|Profs|Profes|Profas)\.?(?![\wáéíóúñ]))(?:" + MAYUS + r"|[A-ZÁÉÍÓÚÑ]\.|del?|la)"
# Tratamiento y el nombre (o la lista de nombres, tras un plural) que lo sigue
RE_GRUPO = re.compile(r'(?<![\wáéíóúñ])' + TRATAMIENTO + r'(?:[ ,' + ESPACIOS + r']+' + TRATAMIENTO + r')*[ ,' + ESPACIOS + r']+('
                      + PALABRA_NOMBRE + r'(?:(?:[ ' + ESPACIOS + r']+|\s*,\s*|[ ' + ESPACIOS + r']+[ye][ ' + ESPACIOS + r']+)'
                      + PALABRA_NOMBRE + r')*)')
ABREVIATURAS = [(r'\bGlez\.', 'González'), (r'\bFdez\.', 'Fernández'), (r'\bHdez\.', 'Hernández'),
                (r'\bRguez\.', 'Rodríguez'), (r'\bMtnez\.', 'Martínez')]
VACIAS = set('''a al algo como con contra cual cuando de del desde donde durante el ella ellas ellos en entre era es
esta este esto fue han hasta la las le lo los mas muy no nos o otra otro para pero por que se sin sobre su sus
tambien tras un una uno unos unas y ya derecha izquierda dcha izda foto fotografia imagen momento momentos
diferentes asistentes curso nacional edicion jornada jornadas reunion congreso sesion sesiones participantes
seguida seguido modalidad mientras junto entrega acto nueva nuevo nuevas nuevos mejor mejores todos todas
primera primero segunda segundo gran grandes otros otras varios varias distintos algunos algunas'''.split())


def _plano(t):
    """minúsculas, sin tildes y con espacios normales (misma longitud que el original)"""
    t = ''.join(' ' if c in ESPACIOS else c for c in t.lower())
    return ''.join(unicodedata.normalize('NFD', c)[0] for c in t)


def _inicio_nombre(cuerpo, k):
    """Desde el apellido, hacia atrás: hasta tres nombres de pila o iniciales y el tratamiento
    («la Dra. Marta Cruzado Boix» → desde «Dra.»); se para en artículos y finales de frase."""
    ini, n = k, 0
    for m in reversed(list(re.finditer(r'[^ ' + ESPACIOS + r'\n]+[ ' + ESPACIOS + r']+', cuerpo[max(0, k - 60):k]))):
        w = m.group(0).strip(' ' + ESPACIOS)
        if m.end() != k - max(0, k - 60) - (k - ini):
            break
        if re.fullmatch(TRATAMIENTO + r'|Doctor(?:es|as|a)?|Profesor(?:es|as|a)?', w):
            ini -= len(m.group(0))
            break
        if n >= 3 or w in ('El', 'La', 'Los', 'Las', 'Un', 'Una', 'Y', 'E') \
                or not re.fullmatch(r"[A-ZÁÉÍÓÚÑ](?:[\wáéíóúñü'’-]+|\.|[A-Z]{1,2})", w):
            break
        ini -= len(m.group(0))
        n += 1
    return ini


def citas(pie, cuerpo, cabecera=''):
    """pie: texto del pie; cuerpo: texto del artículo (párrafos separados por «\\n»);
    cabecera: antetítulo, título y entradilla (sus palabras no sitúan ninguna foto).
    → [{'texto': trozo literal del cuerpo, 'vez': cuál de sus apariciones (0 = la primera)}]"""
    base, res, parrafos = _plano(cuerpo), [], []

    def apunta(ini, fin):
        t = cuerpo[ini:fin]
        res.append({'texto': t, 'vez': cuerpo[:ini].count(t)})
        parrafos.append((cuerpo.rfind('\n', 0, ini) + 1, (cuerpo.find('\n', fin) + 1 or len(cuerpo) + 1) - 1))

    # Abreviaturas de los nombres de archivo usados como pie («Glez. del Valle», SOM 2026)
    for a, b in ABREVIATURAS:
        pie = re.sub(a, b, pie)
    # 1. Personas: por sus dos últimos apellidos (o el último, si es largo; o el único, si el pie
    #    solo da uno: «Dra. Muriel»); en el texto, con el nombre de pila y el tratamiento de delante
    #    («la Dra. Marta Cruzado Boix»). Tras un plural, la lista entera («Dres. Armadá, García
    #    Feijoo y Muñoz Negrete»). Si un apellido sale varias veces, el del párrafo donde salen más
    #    personas del pie (las fotos de grupo: los ponentes de una mesa)
    nombres, tramos = [], []
    for m in RE_GRUPO.finditer(pie):
        tramos.append((m.start(), m.end()))
        for trozo in re.split(r'\s*,\s*|[ ' + ESPACIOS + r']+[ye][ ' + ESPACIOS + r']+', m.group(1)):
            pal = [w for w in re.split('[ ' + ESPACIOS + ']+', trozo.strip(' ,' + ESPACIOS))
                   if w and not re.fullmatch(TRATAMIENTO, w)]
            while pal and pal[-1] in ('de', 'del', 'la'):
                pal.pop()
            apellidos = [w for w in pal if not re.fullmatch(r'[A-ZÁÉÍÓÚÑ]\.', w)]
            if not apellidos:
                continue
            claves = ([' '.join(pal[-2:])] if len(apellidos) >= 2 else []) + \
                     ([apellidos[-1]] if len(apellidos[-1]) >= (5 if len(apellidos) >= 2 else 4) else [])
            for ap in (_plano(c) for c in claves):
                pos = [x.start() for x in re.finditer(r'(?<![a-zñ])' + re.escape(ap) + r'(?![a-zñ])', base)]
                if pos:
                    if (ap, tuple(pos)) not in [(n[0], tuple(n[1])) for n in nombres]:
                        nombres.append((ap, pos))
                    break

    def n_parrafo(k):
        return cuerpo.count('\n', 0, k)
    cuenta = {}
    for ap, pos in nombres:
        for q in {n_parrafo(k) for k in pos}:
            cuenta[q] = cuenta.get(q, 0) + 1
    mejor = min(cuenta, key=lambda q: (-cuenta[q], q)) if cuenta else None
    for ap, pos in nombres:
        k = next((x for x in pos if n_parrafo(x) == mejor), pos[0])
        apunta(_inicio_nombre(cuerpo, k), k + len(ap))
    sin_personas = pie
    for a, b in reversed(tramos):
        sin_personas = sin_personas[:a] + ' | ' + sin_personas[b:]
    cab, vistas, hay_personas = ' ' + _plano(cabecera) + ' ', set(), bool(parrafos)
    # 2. Frases del pie que están tal cual en el texto («VENTANA DEL RESIDENTE», «UP to Date»):
    #    las más largas primero, de dos palabras o más, sin palabras vacías en los extremos; que
    #    salgan una o dos veces y no estén en la cabecera
    pl = _plano(sin_personas)
    toks = [(x.start(), x.end(), x.group(0)) for x in re.finditer(r'[a-zñ0-9]+', pl)]
    usados = set()
    for largo in range(len(toks), 1, -1):
        for i in range(len(toks) - largo + 1):
            tr = toks[i:i + largo]
            if any(j in usados for j in range(i, i + largo)) or tr[0][2] in VACIAS or tr[-1][2] in VACIAS \
                    or len(tr[0][2]) < 2 or len(tr[-1][2]) < 2 \
                    or any(pl[tr[j][1]:tr[j + 1][0]].strip() for j in range(largo - 1)):
                continue
            if not any(len(t[2]) >= 4 and t[2] not in VACIAS and not t[2].isdigit() for t in tr):
                continue        # «año 2026»: nada que sitúe la foto
            rx = r'(?<![a-zñ0-9])' + r'\s+'.join(re.escape(t[2]) for t in tr) + r'(?![a-zñ0-9])'
            if re.search(rx, cab):
                continue
            pos = [(x.start(), x.end()) for x in re.finditer(rx, base)]
            if not pos or len(pos) > 2:
                continue
            ini, fin = next((p for p in pos if any(a <= p[0] < b for a, b in parrafos)), pos[0]) if hay_personas else pos[0]
            apunta(ini, fin)
            usados.update(range(i, i + largo))
            vistas.update(t[2] for t in tr)
    hay_personas = bool(parrafos)
    # 3. Palabras características (5 letras o más, que salgan una o dos veces en el texto): en el
    #    párrafo de una persona ya marcada; si el pie no nombra a nadie, donde salgan por primera vez
    for w in re.findall(r'[a-zñ]{5,}', pl):
        if w in vistas or w in VACIAS or re.search(r'(?<![a-zñ])' + w + r'(?![a-zñ])', cab):
            continue
        vistas.add(w)
        pos = [x.start() for x in re.finditer(r'(?<![a-zñ])' + w + r'(?![a-zñ])', base)]
        if not pos or len(pos) > 2:
            continue
        elegido = next((p for p in pos if any(a <= p < b for a, b in parrafos)), None) if hay_personas else pos[0]
        if elegido is not None:
            apunta(elegido, elegido + len(w))
    return res
