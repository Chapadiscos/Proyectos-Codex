"""Configuración de una publicación (publicaciones/<nombre>.toml).

Una revista con secciones que se montan de forma distinta (Acta Estrabológica: Comentarios a la
literatura, Artículo original…) tiene una sola configuración: lo común arriba y lo de cada
sección en [secciones.<clave>] (su nombre, su maqueta y lo que cambia: [secciones.<clave>.parrafo],
[secciones.<clave>.reglas]…). Al importar se elige la sección y lo suyo se suma a lo común.
"""
import tomllib


def secciones(conf):
    """{clave: nombre} de las secciones de la publicación (vacío si no tiene)."""
    return {k: s.get('nombre', k) for k, s in conf.get('secciones', {}).items()}


def con_seccion(conf, seccion):
    """La configuración de la sección: lo común con lo de la sección encima (las tablas, clave
    a clave: [secciones.x.parrafo] solo cambia los papeles que nombra)."""
    if not seccion:
        return conf
    todas = conf.get('secciones', {})
    if seccion not in todas:
        raise SystemExit('La publicación no tiene la sección «%s» (tiene: %s)' % (seccion, ', '.join(todas) or 'ninguna'))
    res = {k: (dict(v) if isinstance(v, dict) else v) for k, v in conf.items() if k != 'secciones'}
    for k, v in todas[seccion].items():
        if isinstance(v, dict) and isinstance(res.get(k), dict):
            res[k].update(v)
        else:
            res[k] = v
    res['seccion'] = seccion
    return res


def cargar(ruta, seccion=None):
    with open(ruta, 'rb') as f:
        conf = tomllib.load(f)
    if not seccion and conf.get('secciones'):
        raise SystemExit('Esta publicación tiene secciones: elige una con --seccion (%s)'
                         % ', '.join('%s = %s' % kv for kv in secciones(conf).items()))
    return con_seccion(conf, seccion)
