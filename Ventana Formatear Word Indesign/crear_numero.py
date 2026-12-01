#!/usr/bin/env python3
"""Crea el documento base de un número nuevo de la revista (Acta Estrabológica).

    python3 crear_numero.py --publicacion publicaciones/acta-estrabologica.toml [--aplicar]
                            [--anio 2027 --numero 1]

Sin año ni número, el siguiente al último que hay en el servidor ([salida] carpeta): tras el
N.1, el N.2 del mismo año; tras el N.2, el N.1 del año siguiente. Crea la carpeta del número
(«ACTA ESTRABOLOGICA 2027 N.1») y dentro el documento base: una copia del .indd del último
número reducida a las páginas comunes ([numero] paginas_comunes), con las variables del número
nuevo. El original no se abre. Si la carpeta ya tiene un .indd del número, no hace nada. Sin
--aplicar solo dice lo que haría. Después, cada sección se lleva con «Llevar al número».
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
sys.path.insert(0, AQUI)

import preparar_numero    # noqa: E402


def numeros(conf):
    """[(año, número, carpeta, .indd)] de los números del servidor que tienen su documento."""
    num, base = conf['numero'], conf.get('salida', {}).get('carpeta', '')
    res = []
    for c in sorted(os.listdir(base)) if os.path.isdir(base) else []:
        m = re.fullmatch(num['patron'], c, re.I)
        if not m:
            continue
        docs = sorted(glob.glob(os.path.join(base, c, num.get('documento', '*.indd'))))
        res.append((int(m.group('anio')), int(m.group('numero')), os.path.join(base, c), docs[0] if len(docs) == 1 else None))
    return sorted(res)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--publicacion', required=True)
    ap.add_argument('--aplicar', action='store_true')
    ap.add_argument('--anio', type=int)
    ap.add_argument('--numero', type=int)
    args = ap.parse_args()

    with open(args.publicacion, 'rb') as f:
        conf = tomllib.load(f)
    num = conf.get('numero')
    if not num or not conf.get('salida', {}).get('carpeta'):
        sys.exit('Esta publicación no tiene [numero] y [salida] en su configuración')
    todos = numeros(conf)
    con_doc = [x for x in todos if x[3]]
    if not con_doc:
        sys.exit('No encuentro ningún número con su documento en %s' % conf['salida']['carpeta'])
    ultimo = con_doc[-1]
    if args.anio and args.numero:
        anio, n = args.anio, args.numero
    else:
        anio, n = (ultimo[0], 2) if ultimo[1] == 1 else (ultimo[0] + 1, 1)
    # El modelo: el último número anterior al nuevo
    previos = [x for x in con_doc if (x[0], x[1]) < (anio, n)]
    if not previos:
        sys.exit('No hay ningún número anterior al %d N.%d del que partir' % (anio, n))
    modelo = previos[-1]

    nombre_carpeta = num['anterior'].format(anio=anio, numero=n)
    carpeta = os.path.join(conf['salida']['carpeta'], nombre_carpeta)
    volumen = preparar_numero.romano(num['volumen'] + anio - num['volumen_anio'])
    nombre_doc = num.get('documento_nuevo', 'Numero {anio} N{numero}.indd').format(anio=anio, numero=n, volumen=volumen)
    destino = os.path.join(carpeta, nombre_doc)
    print('Número nuevo: %d del %d → carpeta «%s»' % (n, anio, nombre_carpeta))
    print('A partir de: %s (%d N.%d)' % (os.path.relpath(modelo[3], conf['salida']['carpeta']), modelo[0], modelo[1]))
    print('Documento base: «%s», con las %d páginas comunes' % (nombre_doc, num.get('paginas_comunes', 5)))
    existentes = glob.glob(os.path.join(carpeta, num.get('documento', '*.indd')))
    if existentes:
        sys.exit('ERROR: la carpeta ya tiene el documento del número (%s): no se toca'
                 % ', '.join(os.path.basename(e) for e in existentes))

    nombres = num.get('variables', {})
    valores = {'numero': str(n), 'anio': str(anio), 'volumen': volumen,
               'meses': num['meses'][n - 1] if n - 1 < len(num.get('meses', [])) else ''}
    variables = {nombres[k]: v for k, v in valores.items() if nombres.get(k) and v}
    print('Variables: ' + ', '.join('%s = %s' % kv for kv in variables.items()))
    if not args.aplicar:
        print('Cambiaría: se crea la carpeta y el documento base (el número anterior no se toca).')
        return

    os.makedirs(carpeta, exist_ok=True)
    shutil.copy2(modelo[3], destino)
    riesgo = os.path.join(modelo[2], 'risk-words.txt')
    if os.path.exists(riesgo) and not os.path.exists(os.path.join(carpeta, 'risk-words.txt')):
        shutil.copy2(riesgo, carpeta)
    with tempfile.NamedTemporaryFile('w', suffix='.json', delete=False, encoding='utf-8') as f:
        json.dump({'paginas_comunes': num.get('paginas_comunes', 5), 'variables': variables}, f, ensure_ascii=False)
        ruta = f.name
    try:
        jsx = os.path.join(AQUI, 'jsx', 'crear_numero.jsx')
        script = ('with timeout of 600 seconds\n'
                  'tell application id "com.adobe.InDesign" to do script (POSIX file %s) '
                  'language javascript with arguments {%s, %s}\nend timeout') % (
                      preparar_numero.cadena(jsx), preparar_numero.cadena(destino), preparar_numero.cadena(ruta))
        r = subprocess.run(['osascript', '-e', script], capture_output=True, text=True)
        salida = (r.stdout + r.stderr).replace('\r', '\n').strip()
    finally:
        os.unlink(ruta)
    print(salida)
    if 'ERROR' in salida:
        sys.exit(1)
    print('Creado: %s' % destino)
    print('Revisa sus páginas comunes (portada, sumario…); las secciones se añaden con «Llevar al número».')


if __name__ == '__main__':
    main()
