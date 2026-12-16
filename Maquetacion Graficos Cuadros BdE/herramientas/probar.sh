#!/bin/zsh
# Prueba de toda la cadena con un gráfico del AUTOR:
#   motor (empezar + pasos 1-5 + terminar) → «N EXCEL.xlsx» → ficha.py → dibujar_ficha.jsx (plantilla) → «N.ai»
#   → PNG del dibujado y, si existe, del .ai publicado (carpeta «Graficos ILUSTRATOR» hermana de la de AUTOR).
#
# Uso: herramientas/probar.sh <…/Graficos AUTOR/N.xlsx> [id_publicacion] [dibujar]
#   id_publicacion: por defecto documentos-ocasionales-y-de-trabajo («maquetar_excel.py publicaciones»)
#   dibujar: sin el motor; parte del «N EXCEL.xlsx» que ya haya.
# Todo lo que genera va a la carpeta «Graficos APP» hermana de la de AUTOR; el original del autor no se toca.
set -e
autor=${1:A}
pub=${2:-documentos-ocasionales-y-de-trabajo}
modo=${3:-}
[[ -f $autor ]] || { echo "No existe: $autor"; exit 1; }

aqui=${0:A:h:h}                                   # carpeta del proyecto
motor="$aqui/../Graficos Excel BdE/motor/maquetar_excel.py"
plantilla="$aqui/plantillas/Plantilla Graficos.ait"
n=${autor:t:r}
idioma_dir=${autor:h:h}
salida="$idioma_dir/Graficos APP"
publicado="$idioma_dir/Graficos ILUSTRATOR/$n.ai"
mkdir -p "$salida/png"
excel="$salida/$n EXCEL.xlsx"

json() { python3 -c "import sys,json; d=json.load(sys.stdin); print(d$1)"; }

if [[ $modo != dibujar ]]; then
  rm -rf "$salida/$n.xlsx" "$salida/$n maquetado.xlsx" "$salida/$n maquetado (2).xlsx" "$salida/$n maquetado (pasos)" "$excel"
  cp -p "$autor" "$salida/$n.xlsx"
  trabajo=$(python3 "$motor" empezar "$salida/$n.xlsx" | json "['trabajo']")
  for p in 1 2 3 4 5; do
    python3 "$motor" paso$p "$trabajo" "$pub" > "$salida/$n paso$p.json"
    python3 - "$salida/$n paso$p.json" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1]))
if not d.get("ok", True):
    print("ERROR", d); sys.exit(1)
paso = next((p for p in d.get("pasos", []) if p.get("n") == d.get("actual")), {})
print(f"Paso {d.get('actual')}: {paso.get('titulo', '')}")
for t in paso.get("detalle", []):
    print("   ", t)
EOF
  done
  python3 "$motor" terminar "$trabajo" > /dev/null
  rm -f "$salida/$n.xlsx"                       # la copia del original que usó el motor
  rm -f "$salida/$n paso"*.json
fi

rm -f "$salida/$n.ai"
python3 "$aqui/ficha.py" "$excel" "$salida/$n ficha.json" | tail -3

# El Excel maquetado en PDF (Mac, solo para comparar: decisión del usuario, 2026-12-11) → «N-EXCEL.png».
# Excel solo escribe sin preguntar en su carpeta de Office: allí la copia y el PDF; el libro se cierra por su nombre.
office=~/Library/Group\ Containers/UBF8T346G9.Office/Maquetacion\ probar
mkdir -p "$office"
copia="$office/probar $n.xlsx"; pdf="$office/probar $n.pdf"
cp "$excel" "$copia"; rm -f "$pdf"
r=$(osascript - "$copia" "$pdf" "probar $n.xlsx" <<'EOF' 2>&1
on run argv
  with timeout of 120 seconds
    tell application "Microsoft Excel"
      open (item 1 of argv)
      set wb to workbook (item 3 of argv)
      try
        set h to worksheet "Gráfico" of wb
      on error
        set h to worksheet 1 of wb
      end try
      save as h filename (item 2 of argv) file format PDF file format
      close wb saving no
    end tell
  end timeout
  return "ok"
end run
EOF
)
if [[ -f $pdf ]]; then
  swift "$aqui/herramientas/pagina_png.swift" "$pdf" "$salida/png/${n// /-}-EXCEL.png" 2>/dev/null
else
  echo "Aviso: Excel no ha sacado el PDF ($r)"
fi
rm -rf "$office"

jsx="$salida/.dibujar.jsx"
cat > "$jsx" <<EOF
#target illustrator
app.userInteractionLevel = UserInteractionLevel.DONTDISPLAYALERTS;
\$.global.BDE_FICHA = "$salida/$n ficha.json";
\$.global.BDE_PLANTILLA = "$plantilla";
\$.global.BDE_SALIDA = "$salida/$n.ai";
\$.global.BDE_PRUEBA = true;
var r = \$.evalFile(new File("$aqui/dibujar_ficha.jsx"));
function png(ruta, nombre) {
  var d = app.open(new File(ruta));
  var o = new ExportOptionsPNG24(); o.horizontalScale = o.verticalScale = 300; o.artBoardClipping = true; o.antiAliasing = true;
  d.exportFile(new File("$salida/png/" + nombre + ".png"), ExportType.PNG24, o);
  d.close(SaveOptions.DONOTSAVECHANGES);
}
for (var i = app.documents.length - 1; i >= 0; i--) { if (app.documents[i].name == "$n.ai") app.documents[i].close(SaveOptions.DONOTSAVECHANGES); }
if (new File("$salida/$n.ai").exists) {
  png("$salida/$n.ai", "$n-APP");
  if (new File("$publicado").exists) png("$publicado", "$n-PUBLICADO");
}
r;
EOF
osascript -e 'with timeout of 600 seconds' -e "tell application \"Adobe Illustrator\" to do javascript file (POSIX file \"$jsx\")" -e 'end timeout'
rm -f "$jsx"
# Illustrator cambia los espacios del nombre por guiones al exportar
ls "$salida/png" | grep -F -- "${n// /-}" || true
