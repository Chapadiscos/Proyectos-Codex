#!/usr/bin/env python3
"""Foliación y variables de un número de revista (Acta Estrabológica).

    python3 preparar_numero.py "…/ACTA ESTRABOLOGICA 2026 N.2/Acta Estrabologica VLVN2.indd" \
        --publicacion publicaciones/acta-estrabologica.toml [--aplicar]

La foliación de la revista sigue de un número al siguiente y vuelve a empezar cada año: en el
N.1 el contenido empieza en [numero] inicio_primero (la 6: portada, junta, staff y sumario son
la 1–5); en los demás, en la página siguiente a la última del número anterior del mismo año
(su .indd en la carpeta «… AAAA N.(n-1)» del servidor). Las variables (número, meses, año,
volumen) salen del nombre de la carpeta del número. Sin --aplicar solo enseña lo que cambiaría.
"""
import argparse
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import tomllib

AQUI = os.path.dirname(os.path.abspath(__file__))


def romano(n):
    res = ''
    for v, s in ((1000, 'M'), (900, 'CM'), (500, 'D'), (400, 'CD'), (100, 'C'), (90, 'XC'), (50, 'L'), (40, 'XL'),
                 (10, 'X'), (9, 'IX'), (5, 'V'), (4, 'IV'), (1, 'I')):
        while n >= v:
            res += s
            n -= v
    return res


def cadena(x):
    return '"' + x.replace('\\', '\\\\').replace('"', '\\"') + '"'


def indesign(args):
    jsx = os.path.join(AQUI, 'jsx', 'preparar_numero.jsx')
    script = ('with timeout of 600 seconds\n'
              'tell application id "com.adobe.InDesign" to do script (POSIX file %s) '
              'language javascript with arguments {%s}\nend timeout') % (cadena(jsx), ', '.join(cadena(a) for a in args))
    r = subprocess.run(['osascript', '-e', script], capture_output=True, text=True)
    return (r.stdout + r.stderr).replace('\r', '\n').strip()


def ultima_pagina(indd):
    """Número de la última página de un .indd, leído en una copia (el original no se abre)."""
    with tempfile.TemporaryDirectory(dir=tempfile.gettempdir()) as tmp:
        copia = os.path.join(tmp, 'anterior.indd')
        shutil.copy2(indd, copia)
        r = indesign(['ultima', copia])
    m = re.search(r'ULTIMA\t(\d+)', r)
    if not m:
        sys.exit('No he podido leer la última página de %s: %s' % (indd, r))
    return int(m.group(1))


def calcular(doc, conf, inicio=None):
    """Lo que necesita el número: (avisos, datos) con datos = {inicio, seccion, variables} para
    jsx/preparar_numero.jsx (o llevar_al_numero.jsx)."""
    num = conf.get('numero')
    if not num:
        sys.exit('Esta publicación no tiene [numero] en su configuración')
    doc = os.path.abspath(doc)
    carpeta = os.path.basename(os.path.dirname(doc))
    m = re.fullmatch(num['patron'], carpeta, re.I)
    if not m:
        sys.exit('El documento no está en la carpeta de un número («%s»): %s' % (num['patron'], carpeta))
    anio, n = int(m.group('anio')), int(m.group('numero'))
    avisos = ['Número: %d del %d (carpeta «%s»)' % (n, anio, carpeta)]
    if inicio:
        avisos.append('Primera página del contenido: %d (indicada a mano)' % inicio)
    elif n == 1:
        inicio = num.get('inicio_primero', 1)
        avisos.append('Primer número del año: el contenido empieza en la %d' % inicio)
    else:
        nombre_ant = num['anterior'].format(anio=anio, numero=n - 1)
        carpeta_ant = os.path.join(os.path.dirname(os.path.dirname(doc)), nombre_ant)
        candidatos = sorted(glob.glob(os.path.join(carpeta_ant, num.get('documento', '*.indd'))))
        if len(candidatos) != 1:
            sys.exit('No encuentro el .indd del número anterior en %s (%s): indica la primera página con --inicio'
                     % (carpeta_ant, ', '.join(os.path.basename(c) for c in candidatos) or 'ninguno'))
        ultima = ultima_pagina(candidatos[0])
        inicio = ultima + 1
        avisos.append('El número anterior (%s) acaba en la %d: el contenido empieza en la %d'
                      % (os.path.basename(candidatos[0]), ultima, inicio))
    nombres = num.get('variables', {})
    valores = {'numero': str(n), 'anio': str(anio),
               'meses': num['meses'][n - 1] if n - 1 < len(num.get('meses', [])) else '',
               'volumen': romano(num['volumen'] + anio - num['volumen_anio']) if num.get('volumen') else ''}
    variables = {nombres[k]: v for k, v in valores.items() if nombres.get(k) and v}
    return avisos, {'inicio': inicio, 'seccion': num.get('seccion_contenido', 2), 'variables': variables}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('documento', help='el .indd del número')
    ap.add_argument('--publicacion', required=True)
    ap.add_argument('--aplicar', action='store_true', help='hace los cambios (sin esto solo los enseña)')
    ap.add_argument('--inicio', type=int, help='primera página del contenido (si no, se calcula)')
    args = ap.parse_args()

    with open(args.publicacion, 'rb') as f:
        conf = tomllib.load(f)
    avisos, datos = calcular(args.documento, conf, args.inicio)
    print('\n'.join(avisos))
    with tempfile.NamedTemporaryFile('w', suffix='.json', delete=False, encoding='utf-8') as f:
        json.dump(datos, f, ensure_ascii=False)
        ruta = f.name
    try:
        print(indesign(['aplicar' if args.aplicar else 'ver', os.path.abspath(args.documento), ruta]))
    finally:
        os.unlink(ruta)


if __name__ == '__main__':
    main()
