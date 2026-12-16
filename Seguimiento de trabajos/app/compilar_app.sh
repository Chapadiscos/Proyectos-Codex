#!/bin/zsh
# Compila la app «Seguimiento de trabajos» (SwiftUI) y la instala en /Applications.
# La app encuentra la carpeta trabajos/ por la clave «Proyecto» del Info.plist.
dir="${0:A:h}"
app="/Applications/Seguimiento de trabajos.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -swift-version 5 -O -parse-as-library "$dir/SeguimientoTrabajos.swift" "$dir/Correo.swift" "$dir/Disco.swift" "$dir/Visor.swift" "$dir/Indesign.swift" "$dir/Alta.swift" "$dir/Periodico.swift" "$dir/Referencias.swift" -o "$app/Contents/MacOS/SeguimientoTrabajos" || exit 1
cp "$dir/Info.plist" "$app/Contents/"
plutil -insert Proyecto -string "${dir:h}" "$app/Contents/Info.plist"
if [[ ! -f "$dir/icono.icns" ]]; then
    tmp=$(mktemp -d)/icono.iconset
    mkdir -p "$tmp"
    swift "$dir/crear_icono.swift" "$tmp" && iconutil -c icns "$tmp" -o "$dir/icono.icns"
fi
cp "$dir/icono.icns" "$app/Contents/Resources/"
# Firma con el certificado propio «Firma local apps» (llavero de inicio de sesión) para que macOS
# reconozca la app entre compilaciones y conserve el permiso de Acceso total al disco.
# Sin el certificado, firma ad hoc (habría que volver a dar el permiso tras cada compilación).
if security find-identity -p codesigning 2>/dev/null | grep -q '"Firma local apps"'; then
    codesign --force --deep -s "Firma local apps" "$app" || exit 1
else
    echo "Aviso: no está el certificado «Firma local apps»; firmo ad hoc"
    codesign --force --deep -s - "$app" 2>/dev/null
fi
touch "$app"                                       # para que el Finder refresque el icono
echo "Creada: $app"
