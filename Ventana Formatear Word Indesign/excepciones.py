"""Comprueba las excepciones de las reglas ortotipográficas (excluir_texto, excluir_antes,
excluir_antes_nombre de publicaciones/ortotipografia.toml) para jsx/reglas_comun.jsx.

En ExtendScript esas expresiones regulares eran muy lentas (unos 90 ms cada una) y alguna se
quedaba horas con ciertos textos: «Coma decimal» con «(tabla 12.2 y figura 12.3)» dejaba
InDesign colgado. Aquí se comprueban todas las de una regla de una vez.

    python3 -I excepciones.py entrada.json salida.json

entrada: {"excluir_texto": [...], "excluir_antes": "...", "excluir_antes_nombre": "...",
          "casos": [{"t": texto del párrafo, "a": lo que va justo delante del hallazgo}, ...]}
salida:  [true si el caso queda fuera, ...] en el mismo orden.
"""
import json
import re
import sys


# «\b» como en JavaScript: solo cuentan como letras las de la A a la Z, las cifras y «_» («ón.»
# tiene un límite de palabra delante de la «n»). Así las reglas dan lo mismo que antes.
LIMITE_JS = r'(?:(?<![A-Za-z0-9_])(?=[A-Za-z0-9_])|(?<=[A-Za-z0-9_])(?![A-Za-z0-9_]))'


def compilar(patron, flags=0):
    return re.compile(re.sub(r'(?<!\\)((?:\\\\)*)\\b', lambda m: m.group(1) + LIMITE_JS, patron), flags)


def main():
    with open(sys.argv[1], encoding='utf-8') as f:
        e = json.load(f)
    et = e.get('excluir_texto') or []
    if isinstance(et, str):
        et = [et]
    texto = [compilar(p) for p in et]
    # Como en JavaScript: «$» es el final del texto (\Z), sin el salto de línea de Python
    antes = compilar('(?:' + e['excluir_antes'] + r')\Z', re.I) if e.get('excluir_antes') else None
    nombre = compilar('(?:' + e['excluir_antes_nombre'] + r')\Z') if e.get('excluir_antes_nombre') else None
    res = []
    for c in e.get('casos', []):
        t, a = c.get('t', ''), c.get('a', '')
        fuera = 't' in c and any(p.search(t) for p in texto)
        if not fuera and 'a' in c:
            fuera = bool((antes and antes.search(a)) or (nombre and nombre.search(a)))
        res.append(fuera)
    with open(sys.argv[2], 'w', encoding='utf-8') as f:
        json.dump(res, f)


if __name__ == '__main__':
    main()
