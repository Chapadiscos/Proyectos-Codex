"""Dónde se cita cada foto en el texto, por lo que dice su pie (Información Oftalmológica,
usuario 2026-12-19). Las noticias no citan las fotos («Foto 2»): el pie nombra a personas
(«La Dra. Marta Cruzado Boix durante la sesión de retinoscopía») y el texto las menciona
(«La retinoscopía corrió a cargo de la Dra. Marta Cruzado Boix»). Esos trozos se marcan en
InDesign con la condición «Foto N» (la misma en el pie) para colocar cada foto junto a su cita;
al terminar de maquetar se quitan las condiciones (el texto se queda).

Todo en Python, al preparar: en ExtendScript estas búsquedas colgaban InDesign. Devuelve trozos
literales del texto y cuál de sus apariciones marcar; InDesign solo los busca tal cual."""
import re
import unicodedata

ESPACIOS = '\u00a0\u2009\u202f'
TRATAMIENTO = r'(?:Dr(?:es|as|a)?|Prof(?:es|as|a|s)?)\.?'
MAYUS = r"[A-ZÁÉÍÓÚÑ][\wáéíóúñü'’-]+"
RE_PERSONA = re.compile(TRATAMIENTO + r'[ ' + ESPACIOS + r']+((?:' + MAYUS + r'|del?|la)(?:[ ' + ESPACIOS + r']+(?:'
                        + MAYUS + r'|del?|la))*)')
VACIAS = set('''a al algo como con contra cual cuando de del desde donde durante el ella ellas ellos en entre era es
esta este esto fue han hasta la las le lo los mas muy no nos o otra otro para pero por que se sin sobre su sus
tambien tras un una uno unos unas y ya derecha izquierda dcha izda foto fotografia imagen momento momentos
diferentes asistentes curso nacional edicion jornada jornadas reunion congreso sesion sesiones participantes
seguida seguido modalidad mientras junto entrega acto nueva nuevo nuevas nuevos mejor mejores todos todas
primera primero segunda segundo gran grandes otros otras varios varias distintos'''.split())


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

    # 1. Personas: por sus dos últimos apellidos (o el último, si es largo); en el texto, con el
    #    nombre de pila y el tratamiento de delante («la Dra. Marta Cruzado Boix»)
    for m in RE_PERSONA.finditer(pie):
        pal = re.split('[ ' + ESPACIOS + ']+', m.group(1))
        while pal and pal[-1] in ('de', 'del', 'la'):
            pal.pop()
        if len(pal) < 2:
            continue
        for ap in (_plano(' '.join(pal[-2:])), _plano(pal[-1]) if len(pal[-1]) >= 5 else None):
            if not ap:
                continue
            k = next((x.start() for x in re.finditer(r'(?<![a-zñ])' + re.escape(ap) + r'(?![a-zñ])', base)), -1)
            if k < 0:
                continue
            apunta(_inicio_nombre(cuerpo, k), k + len(ap))
            break
    # 2. Palabras características (5 letras o más, que salgan una o dos veces en el texto): en el
    #    párrafo de una persona ya marcada; si el pie no nombra a nadie, donde salgan por primera vez
    sin_personas = RE_PERSONA.sub(' ', pie)
    cab, vistas, hay_personas = ' ' + _plano(cabecera) + ' ', set(), bool(parrafos)
    for w in re.findall(r'[a-zñ]{5,}', _plano(sin_personas)):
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
