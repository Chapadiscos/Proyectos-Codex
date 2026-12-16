#!/usr/bin/env python3
"""Lleva una sección maquetada con la app al .indd del número (Acta Estrabológica).

    python3 llevar_al_numero.py "…/ACTA ESTRABOLOGICA 2026 N.2/Comentarios Literatura.indd" \
        --publicacion publicaciones/acta-estrabologica.toml [--aplicar]

La galerada está en la carpeta del número (allí la crea la importación); el número es el .indd
de esa carpeta que dice [numero] documento («Acta Estrabologica*.indd»): empieza con las páginas
comunes y cada sección se coloca en su sitio según [numero] orden (o sustituye a la que ya esté).
También la foliación y las variables del número (como preparar_numero.py) y los estilos de la
galerada. Sin --aplicar solo enseña lo que haría; con --aplicar, en un paso de deshacer sobre el
número, sin guardarlo. Ver jsx/llevar_al_numero.jsx.
"""
import argparse
import glob
import json
import os
import subprocess
import sys
import tempfile
import tomllib

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)

import preparar_numero    # noqa: E402


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('galerada', help='el .indd de la sección, en la carpeta del número')
    ap.add_argument('--publicacion', required=True)
    ap.add_argument('--aplicar', action='store_true')
    ap.add_argument('--inicio', type=int, help='primera página del contenido del número (si no, se calcula)')
    args = ap.parse_args()

    with open(args.publicacion, 'rb') as f:
        conf = tomllib.load(f)
    galerada = os.path.abspath(args.galerada)
    carpeta = os.path.dirname(galerada)
    patron = conf.get('numero', {}).get('documento', '*.indd')
    candidatos = [c for c in sorted(glob.glob(os.path.join(carpeta, patron))) if os.path.abspath(c) != galerada]
    if len(candidatos) != 1:
        sys.exit('No encuentro el .indd del número en %s (%s)' % (carpeta, ', '.join(os.path.basename(c) for c in candidatos) or 'ninguno'))
    numero = candidatos[0]
    avisos, preparar = preparar_numero.calcular(numero, conf, args.inicio)
    print('\n'.join(avisos))

    # Las secciones en el orden de la revista ([numero] orden); el nombre, el de [secciones]
    secs = conf.get('secciones', {})
    orden = conf.get('numero', {}).get('orden') or list(secs)
    secciones = [{'clave': k, 'nombre': secs.get(k, {}).get('nombre', k)} for k in orden]
    datos = {'galerada': galerada, 'numero': numero, 'secciones': secciones, 'preparar': preparar,
             'paginas_comunes': conf.get('numero', {}).get('paginas_comunes', 0)}
    with tempfile.NamedTemporaryFile('w', suffix='.json', delete=False, encoding='utf-8') as f:
        json.dump(datos, f, ensure_ascii=False)
        ruta = f.name
    try:
        salida = indesign(['aplicar' if args.aplicar else 'ver', ruta])
    finally:
        os.unlink(ruta)
    print(salida)
    if salida.startswith('ERROR') or '\nERROR' in salida:
        sys.exit(1)


def indesign(args):
    jsx = os.path.join(AQUI, 'jsx', 'llevar_al_numero.jsx')
    script = ('with timeout of 1800 seconds\n'
              'tell application id "com.adobe.InDesign" to do script (POSIX file %s) '
              'language javascript with arguments {%s}\nend timeout') % (
                  preparar_numero.cadena(jsx), ', '.join(preparar_numero.cadena(a) for a in args))
    r = subprocess.run(['osascript', '-e', script], capture_output=True, text=True)
    return (r.stdout + r.stderr).replace('\r', '\n').strip()


if __name__ == '__main__':
    main()
