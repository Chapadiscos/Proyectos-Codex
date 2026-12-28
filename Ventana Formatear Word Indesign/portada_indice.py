#!/usr/bin/env python3
"""Portada e índice del .indd del número (Acta Estrabológica), a partir de sus portadillas.

    python3 portada_indice.py "…/ACTA ESTRABOLOGICA 2026 N.2/Acta Estrabologica VLVN2.indd" \
        --publicacion publicaciones/acta-estrabologica.toml [--aplicar]

Vale también una galerada de la carpeta del número: entonces se usa el número de esa carpeta
([numero] documento). Lee de cada portadilla del número la sección, el título y los autores (o
moderador, coordinador y panelistas) y rehace con ellos el sumario de la portada y el índice de
contenidos, y enlaza cada párrafo con la portadilla de su sección (hipervínculos invisibles). Sin
--aplicar solo enseña lo que pondría; con --aplicar, en un paso de deshacer sobre el número, sin
guardarlo. Con --solo-vinculos no se toca el texto (portada e índice ya corregidos a mano). Ver jsx/portada_indice.jsx y [numero.sumario] en el .toml.
"""
import argparse
import fnmatch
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

ESTILOS = {
    'portadilla': {'seccion': 'Seccion', 'titulo': 'Titulo español', 'autores': 'Autores',
                   'centro': 'Centro', 'panelistas': 'Panelistas Comentario'},
    'portada': {'seccion': 'Seccion Portada', 'titulo': 'Titulo Portada', 'autor': 'Autor/es Portada'},
    'indice': {'seccion': 'Seccion Indice', 'titulo': 'Titulo Indice', 'autor': 'Autor Indice'},
}


def numero_de(ruta, conf):
    patron = conf.get('numero', {}).get('documento', '*.indd')
    if fnmatch.fnmatch(os.path.basename(ruta), patron):
        return ruta
    carpeta = os.path.dirname(ruta)
    candidatos = sorted(glob.glob(os.path.join(carpeta, patron)))
    if len(candidatos) != 1:
        sys.exit('ERROR: no encuentro el .indd del número en %s (%s)' % (
            carpeta, ', '.join(os.path.basename(c) for c in candidatos) or 'ninguno'))
    return candidatos[0]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('documento', help='el .indd del número (o una galerada de su carpeta)')
    ap.add_argument('--publicacion', required=True)
    ap.add_argument('--aplicar', action='store_true')
    ap.add_argument('--solo-vinculos', action='store_true',
                    help='solo los hipervínculos a las secciones; el texto de la portada y el índice no se toca')
    args = ap.parse_args()

    with open(args.publicacion, 'rb') as f:
        conf = tomllib.load(f)
    numero = numero_de(os.path.abspath(args.documento), conf)
    sumario = conf.get('numero', {}).get('sumario', {})
    estilos = {k: dict(v, **sumario.get('estilos', {}).get(k, {})) for k, v in ESTILOS.items()}
    datos = {'numero': numero, 'estilos': estilos,
             'maestra': sumario.get('maestra_portadilla', 'Portadilla'),
             'plurales': sumario.get('plurales', {}), 'solo_vinculos': args.solo_vinculos}
    print('Número: %s' % os.path.basename(numero))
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
    jsx = os.path.join(AQUI, 'jsx', 'portada_indice.jsx')
    script = ('with timeout of 1800 seconds\n'
              'tell application id "com.adobe.InDesign" to do script (POSIX file %s) '
              'language javascript with arguments {%s}\nend timeout') % (
                  preparar_numero.cadena(jsx), ', '.join(preparar_numero.cadena(a) for a in args))
    r = subprocess.run(['osascript', '-e', script], capture_output=True, text=True)
    return (r.stdout + r.stderr).replace('\r', '\n').strip()


if __name__ == '__main__':
    main()
