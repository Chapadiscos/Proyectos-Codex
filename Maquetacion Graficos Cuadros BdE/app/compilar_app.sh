#!/bin/zsh
# Compila «Maquetacion Excels BdE» (SwiftUI) y la deja en la carpeta del proyecto. Lleva dos módulos, copias de las
# apps «Gráficos Excel BdE» (Graficos.swift) y «Cuadros Excel BdE» (Cuadros.swift), y la ventana común
# (MaquetacionExcels.swift). Cada módulo se compila aparte (sus nombres repetidos no chocan) con -enable-testing
# para que la ventana común vea lo suyo (@testable import).
dir="${0:A:h}"
app="${dir:h}/Maquetacion Excels BdE.app"
obra=$(mktemp -d)
for m in Graficos Cuadros; do
    swiftc -swift-version 5 -O -parse-as-library -enable-testing -module-name $m -emit-module \
        -emit-module-path "$obra/$m.swiftmodule" -emit-library -static -o "$obra/lib$m.a" "$dir/$m.swift" || exit 1
done
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -swift-version 5 -O -parse-as-library -I "$obra" -L "$obra" -lGraficos -lCuadros \
    "$dir/MaquetacionExcels.swift" -o "$app/Contents/MacOS/MaquetacionExcels" || exit 1
rm -rf "$obra"
cp "$dir/Info.plist" "$app/Contents/"
if [[ ! -f "$dir/icono.icns" ]]; then
    tmp=$(mktemp -d)/icono.iconset
    mkdir -p "$tmp"
    swift "$dir/crear_icono.swift" "$tmp" && iconutil -c icns "$tmp" -o "$dir/icono.icns"
fi
cp "$dir/icono.icns" "$app/Contents/Resources/"
# Firma local con requisito fijo: el permiso de Automatización (Excel, Illustrator) vale entre compilaciones
codesign --force --deep -s - -r='designated => identifier "es.estudioencuadre.maquetacion-excels"' "$app" 2>/dev/null
touch "$app"
echo "Creada: $app"
instalada="/Applications/${app:t}"
if [[ -d "$instalada" ]]; then
    rm -rf "$instalada" && ditto "$app" "$instalada" && touch "$instalada" && echo "Actualizada: $instalada"
fi
