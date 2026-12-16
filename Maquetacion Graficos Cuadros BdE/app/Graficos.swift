// Gráficos Excel BdE: maqueta paso a paso el Excel que entrega el autor.
// Ventana general (publicación, pasos, versiones y actividad) y una ventana flotante con el gráfico
// tal como lo dibuja Excel en la versión elegida. El trabajo lo hace motor/maquetar_excel.py sobre una
// copia, con una versión por paso; la app lanza los pasos, va adelante y atrás y habla con Excel.
import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Módulo «graficos» de Maquetacion Excels BdE (copia de la app «Graficos Excel BdE», 2026-12-16): el motor es el de esa
/// carpeta, junto a la de este proyecto («Proyectos Codex»), o la que se diga con «raiz» en los ajustes de la app.
let ajustes = UserDefaults(suiteName: "es.estudioencuadre.maquetacion-excels.graficos")!
let motor: URL = raizProyectos.appendingPathComponent("Graficos Excel BdE/motor")
let idExcel = "com.microsoft.Excel"
/// «Proyectos Codex»: encima de la carpeta de la app compilada («Maquetacion Graficos Cuadros BdE»), o la de
/// «defaults write es.estudioencuadre.maquetacion-excels raiz <ruta>» (instalada en Aplicaciones)
let raizProyectos: URL = {
    if let r = UserDefaults.standard.string(forKey: "raiz") { return URL(fileURLWithPath: r) }
    return Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
}()

/// ¿Está activado el Organizador visual (Stage Manager)? Entonces Excel y la app van en grupos distintos
/// y no se ven a la vez hasta que se juntan.
var organizadorVisual: Bool {
    (CFPreferencesCopyAppValue("GloballyEnabled" as CFString, "com.apple.WindowManager" as CFString) as? Bool) ?? false
}

// MARK: - Modelo

struct Paso: Decodable, Identifiable {
    let n: Int
    let titulo: String
    let archivo: String
    let detalle: [String]
    var id: Int { n }
}

/// Una serie de un panel, para el formulario de retoques (motor `series`)
struct SerieFicha: Decodable, Identifiable, Hashable {
    let k: Int
    let nombre: String
    let tipo: String
    let clase: String
    let oculta: Bool
    let color: String?
    let marcador: String?
    let tamano: Int?
    let ancho: Double?
    let trazo: String?
    let decimales: Int?
    var id: Int { k }
}

/// Un eje de valores de un panel, para el retoque de la escala (motor `series`): lo fijado por el autor (nil =
/// automático), la escala con que lo ve Excel y lo que van los datos
struct EjeFicha: Decodable, Identifiable, Hashable {
    let k: Int
    let pos: String
    let lado: String
    let visible: Bool
    let min: String?
    let max: String?
    let salto: String?
    let auto: [String]?
    let datos: [String]?
    var id: Int { k }
}

struct PanelSeries: Decodable, Identifiable {
    let n: Int
    let series: [SerieFicha]
    let ejes: [EjeFicha]?
    let leyenda: Bool?
    let tarta: Bool?
    let eje_categorias: String?
    let cuerpo: Int?
    let cuerpo_elegido: Int?
    let filas_extra: Int?
    let intervalo: String?
    let unidad_intervalo: String?
    let base_fechas: String?
    let en_derecho: [Int]?
    var id: Int { n }
}

/// Un estilo de la paleta de la publicación (número desde 0)
struct EstiloPaleta: Decodable, Identifiable, Hashable {
    let n: Int
    let nombre: String
    let color: String
    let relleno: String?
    var id: Int { n }
}

/// Un Excel abierto en la app (historial; petición del usuario, 2026-11-30)
struct Reciente: Codable, Identifiable, Hashable {
    var ruta: String
    var fecha: Date
    var id: String { ruta }
    var url: URL { URL(fileURLWithPath: ruta) }
    var nombre: String { url.deletingPathExtension().lastPathComponent }
    var carpeta: String { url.deletingLastPathComponent().lastPathComponent }
    var existe: Bool { FileManager.default.fileExists(atPath: ruta) }
    /// Con maquetación empezada (su carpeta «(pasos)» sigue ahí)
    var enCurso: Bool {
        var base = url.deletingPathExtension().path
        if !base.hasSuffix(" maquetado") { base += " maquetado" }
        return FileManager.default.fileExists(atPath: base + " (pasos)")
    }
}

/// De qué publicación de LATAM, país y grupo es el Excel del autor (el motor lo saca del nombre del archivo)
struct FichaLatam: Decodable {
    let publicacion: String
    let texto: String
    let aviso: String?
}

struct Publicacion: Codable, Identifiable, Hashable {
    var id: String
    var nombre: String
    var color: String
    var tema: String?
}

/// Una pastilla del muestrario del archivo de retículas (solo de consulta)
struct Muestra: Decodable, Hashable {
    let nombre: String
    let color: String
}

struct ColorPaleta: Decodable, Hashable {
    let clave: String
    let hex: String
}

/// Una paleta de colores (tema) de las que Excel tiene instaladas
/// Se identifica por el archivo (sin .xml); el nombre de dentro puede repetirse con otros colores.
struct Paleta: Decodable, Identifiable, Hashable {
    let id: String
    let nombre: String
    let archivo: String
    let colores: [ColorPaleta]
}

/// Nombre de cada color de la paleta, como en Excel
let nombresColorPaleta = ["dk1": "Texto oscuro 1", "lt1": "Fondo claro 1", "dk2": "Texto oscuro 2", "lt2": "Fondo claro 2",
                          "accent1": "Énfasis 1", "accent2": "Énfasis 2", "accent3": "Énfasis 3",
                          "accent4": "Énfasis 4", "accent5": "Énfasis 5", "accent6": "Énfasis 6"]

/// Una línea del detalle puede acabar en una marca «⟦forma:hoja|k|nombre⟧» con la forma (el gráfico de un panel,
/// FUENTES…) a la que se refiere, como en Cuadros Excel BdE: se quita para mostrarla y, al pulsar la línea, Excel
/// selecciona esa forma (petición del usuario, 2026-11-25).
func partirMarca(_ linea: String) -> (texto: String, marca: String?) {
    guard linea.hasSuffix("⟧"), let r = linea.range(of: " ⟦", options: .backwards) else { return (linea, nil) }
    return (String(linea[..<r.lowerBound]), String(linea[r.upperBound..<linea.index(before: linea.endIndex)]))
}

/// Lo que va entre ⟪ ⟫ en una línea del motor (lo que cambia en un «antes» → «después», o lo que señala un aviso),
/// en rojo y negrita sobre fondo rosado, como en Cuadros Excel BdE (petición del usuario, 2026-11-26).
func conResaltes(_ linea: String) -> AttributedString {
    var salida = AttributedString()
    var resto = Substring(linea)
    while let a = resto.range(of: "⟪"), let b = resto[a.upperBound...].range(of: "⟫") {
        salida += AttributedString(String(resto[..<a.lowerBound]))
        var rojo = AttributedString(String(resto[a.upperBound..<b.lowerBound]))
        rojo.foregroundColor = .red
        rojo.font = .system(size: 11.5, weight: .bold)
        rojo.backgroundColor = Color.red.opacity(0.12)
        salida += rojo
        resto = resto[b.upperBound...]
    }
    salida += AttributedString(String(resto))
    return salida
}

/// Una línea del detalle de un paso o de la comparación: viñeta (⚠ en los avisos), texto con resaltes en rojo y,
/// si tiene marca, diana: al pulsarla Excel selecciona lo que dice.
/// La marca de retoque de un aviso («⟦retoque:panel|serie|cambio|valor|botón⟧»: lo arregla el formulario) y la
/// línea sin ella
func partirRetoque(_ linea: String) -> (texto: String, retoque: [String]?) {
    guard let r = linea.range(of: " ⟦retoque:"), let fin = linea[r.upperBound...].range(of: "⟧") else { return (linea, nil) }
    let partes = linea[r.upperBound..<fin.lowerBound].split(separator: "|", omittingEmptySubsequences: false).map(String.init)
    let resto = String(linea[..<r.lowerBound]) + String(linea[fin.upperBound...])
    return (resto, partes.count == 5 ? partes : nil)
}

struct FilaDetalle: View {
    @ObservedObject var taller: Taller
    let entera: String
    var color: Color = .accentColor
    var body: some View {
        let (sinRetoque, retoque) = partirRetoque(entera)
        let esAviso = entera.hasPrefix("Aviso")
        let ok = esAviso && taller.avisosOK.contains(entera)
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if esAviso {
                    Button { taller.marcarAviso(entera, !ok) } label: {
                        Image(systemName: ok ? "checkmark.square.fill" : "square")
                            .font(.system(size: 13)).foregroundStyle(ok ? Color.green : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(ok ? "Volver a dejarlo pendiente" : "Revisado: OK, deja de contar")
                }
                filaConMarca(sinRetoque)
                    .opacity(ok ? 0.45 : 1)
                    .strikethrough(ok)
            }
            if let retoque, let panel = Int(retoque[0]) {
                // Aviso que se arregla con el formulario de retoques: el botón lo aplica (deja una versión nueva;
                // petición del usuario, 2026-12-04)
                Button {
                    let serie: Any = Int(retoque[1]) ?? retoque[1].replacingOccurrences(of: "¦", with: "|")
                    taller.retocar(panel: panel, serie: serie, cambio: retoque[2], valor: retoque[3])
                } label: {
                    Label(retoque[4].replacingOccurrences(of: "¦", with: "|"), systemImage: "wand.and.stars")
                        .font(.system(size: 11, weight: .medium))
                }
                .controlSize(.small)
                .disabled(taller.enCurso != nil)
                .padding(.leading, 16)
                .help("Lo arregla con «Retoques» (panel \(panel)) y deja una versión nueva")
            }
        }
    }

    @ViewBuilder func filaConMarca(_ entera: String) -> some View {
        let (linea, marca) = partirMarca(entera)
        let aviso = linea.hasPrefix("Aviso")
        let cambio = linea.hasPrefix("Cambio")
        let fila = HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: aviso ? "exclamationmark.triangle.fill" : cambio ? "arrow.left.arrow.right" : "circle.fill")
                .font(.system(size: aviso || cambio ? 10 : 4))
                .foregroundStyle(aviso ? Color.red : cambio ? Color.orange : color)
            Text(conResaltes(linea)).font(.system(size: 11.5, weight: aviso ? .bold : .regular))
                .foregroundStyle(aviso ? Color.red : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if marca != nil {
                Image(systemName: "scope").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(aviso ? Color.red : cambio ? Color.orange : color)
            }
        }
        if let marca {
            Button { taller.verEnExcel(marca) } label: { fila.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .help("Seleccionar en Excel \(descripcionMarca(marca))")
        } else {
            fila.textSelection(.enabled)
        }
    }
}

/// Lo que se ve de una marca en la ayuda: «Gráfico 6» (hoja «Gráfico») o las celdas B9, B10 (hoja «Datos»)
func descripcionMarca(_ marca: String) -> String {
    if marca.hasPrefix("celdas:") {
        let partes = marca.dropFirst("celdas:".count).split(separator: "|", maxSplits: 1).map(String.init)
        return partes.count == 2 ? "\(partes[1].replacingOccurrences(of: " ", with: ", ")) (hoja «\(partes[0])»)" : marca
    }
    let partes = marca.dropFirst("forma:".count).split(separator: "|", maxSplits: 2).map(String.init)
    return partes.count == 3 ? "«\(partes[2])» (hoja «\(partes[0])»)" : marca
}

struct Respuesta: Decodable {
    let ok: Bool
    let error: String?
    let trabajo: String?
    let idioma: String?
    let motivo_idioma: String?
    let actual: Int?
    let pasos: [Paso]?
    let publicaciones: [Publicacion]?
    let muestrario: [Muestra]?
    let publicacion: String?
    let reticula_pt: [Double]?
    let paletas: [Paleta]?
    let carpeta: String?
    let comparacion: [String]?
    let comparado: String?
    let original: String?
    let terminado: String?
    let borrados: [String]?
    let a_mano: Bool?
    let paneles: String?
    let recuadro: String?
    let recuadro_auto: Bool?
    let motivo_recuadro: String?
    let comprobacion: [String]?
    let latam: FichaLatam?
    let modelo: String?
    let traduccion: String?
    let traduccion_ruta: String?
    let modelo_usado: String?
    let hoja_grafico: String?
    let paneles_series: [PanelSeries]?
    let estilos: [EstiloPaleta]?
    let version_series: Int?
}

/// Los pasos de maquetación que la app sabe hacer, en orden
struct PasoMaquetacion: Identifiable {
    let id: Int
    let titulo: String
    let detalle: String
    let icono: String
    let orden: String
}

/// («Sin eje vertical, valor sobre cada barra» ya no es una herramienta: son dos retoques independientes,
/// «Eje vertical» y «Valor sobre cada barra», en «Cambios en el gráfico»; usuario, 2026-12-09)

/// Herramienta: el panel sin leyenda, que el paso 2 extiende a las dos columnas, solo en la columna 1 (petición del
/// usuario, 2026-11-26, G_IA2025_1.11)
let herramientaColumna1 = PasoMaquetacion(id: 0, titulo: "Sin leyenda: gráfico solo en la columna 1",
    detalle: "Cuando la app avisa de que un panel va sin leyenda (o la tiene oculta) y su gráfico ocupa las dos columnas: el trazado vuelve a acabar al final de la columna 1, los textos sueltos del gráfico se mueven con él y las etiquetas del eje horizontal se recalculan para el ancho nuevo (cuerpo y dirección, guía pág. 11). Después de «Tamaño y colocación».",
    icono: "rectangle.lefthalf.inset.filled", orden: "solo_columna_1")

/// Retoque a mano desde el formulario «Retoques» (petición del usuario, 2026-12-04): un cambio concreto en una serie
/// (o en todas las de un panel); cada uno deja una versión nueva
let herramientaRetoque = PasoMaquetacion(id: 0, titulo: "Retoque", detalle: "", icono: "slider.horizontal.3", orden: "retocar")

/// Correcciones del autor después de maquetar (petición del usuario, 2026-12-10): los datos de su Excel corregido,
/// en la versión actual, con los formatos y retoques
let herramientaActualizar = PasoMaquetacion(id: 0, titulo: "Actualizar datos", detalle: "", icono: "arrow.triangle.2.circlepath", orden: "actualizar_datos")

/// Herramienta: el mismo gráfico de otro país ya terminado (LATAM Indicadores Macrofinancieros; el modelo, Argentina),
/// copiado en este (petición del usuario, 2026-12-02, como en Cuadros Excel BdE)
let herramientaModelo = PasoMaquetacion(id: 0, titulo: "Igual que el modelo",
    detalle: "El mismo gráfico de otro país ya guardado como EXCEL (en la carpeta del original o en «Modelos»; primero Argentina): copia el sitio y el tamaño de cada panel, el área de trazado, la leyenda, los colores y líneas de las series y el sitio de títulos de panel, unidades, notas y FUENTES, con los retoques a mano del modelo. Datos, textos y escalas, los de este gráfico; lo que no se puede igualar sale como aviso. Después de «Tramas, colores y líneas».",
    icono: "square.on.square", orden: "igualar_modelo")

/// Herramienta: el mismo gráfico en el otro idioma ya terminado (petición del usuario, 2026-12-02, como en Cuadros
/// Excel BdE): «Igualar al modelo» con el EXCEL del otro idioma y los textos emparejados por su sitio
let herramientaTraduccion = PasoMaquetacion(id: 0, titulo: "Igualar traducción",
    detalle: "Para el gráfico en el otro idioma: busca el EXCEL terminado del mismo gráfico en el otro idioma (en la carpeta equivalente, «Español» ↔ «Ingles», en la del original o en «Modelos») y lo iguala a él, con sus retoques a mano: paneles, trazado, leyenda (también su cuerpo de letra), colores y líneas de las series y el sitio de cada texto, emparejados por su sitio. Los textos, los del autor con las reglas de su idioma. Avisa de lo que no casa (números de panel distintos, textos de más o de menos). Después de «Tramas, colores y líneas».",
    icono: "character.bubble", orden: "igualar_traduccion")

let pasosMaquetacion = [
    PasoMaquetacion(id: 1, titulo: "Retícula, pastilla y textos",
                    detalle: "Retícula y pastilla del archivo de retículas, en A1 y al fondo, con el color de la publicación; todo en Roboto: Gráfico NN y título con el marco de la plantilla; paneles, ejes, leyendas (en minúscula salvo siglas), unidades, interior y fuentes con su cuerpo; fechas, números de los ejes, (Escala dcha.), trimestres y dirección del eje horizontal (guía, págs. 10 y 11)",
                    icono: "square.grid.3x3.topleft.filled", orden: "paso1"),
    PasoMaquetacion(id: 2, titulo: "Tamaño y colocación",
                    detalle: "Paneles uno debajo de otro como en Illus: trazado en la columna 1 y leyenda en la 2; 9 filas hasta las categorías (trazado, mínimo 7); títulos de panel y FUENTES con las separaciones de Illus",
                    icono: "rectangle.split.1x2", orden: "paso2"),
    PasoMaquetacion(id: 3, titulo: "Ejes",
                    detalle: "Ejes 0,5 pt matiz 5 y divisiones 0,3 pt matiz 4, sin relieve y unión angular; eje en cero, marcas de graduación, etiquetas en Bajo a distancia 100 y límites fijos en un tramo (guía, pág. 15)",
                    icono: "chart.xyaxis.line", orden: "paso3"),
    PasoMaquetacion(id: 4, titulo: "Líneas interiores",
                    detalle: "Línea base si las unidades indican un dato de referencia (Base 100 = …; 100 o 50), gris como los ejes y oculta en la leyenda (guía, pág. 13); líneas divisorias negras de 1 pt (pág. 14); flechas como en el TERMINADO: negras de 0,5 pt con punta abierta; líneas guía de las etiquetas, si las hay: blanco matiz 5, 0,5 pt (pág. 16)",
                    icono: "chart.line.flattrend.xyaxis", orden: "paso4"),
    PasoMaquetacion(id: 5, titulo: "Tramas, colores y líneas",
                    detalle: "Tramas y estilos de línea de la paleta de la publicación (Excel. Guía líneas y tramas colores 2026), en el orden de la guía (pág. 7): primero las líneas, luego barras y áreas desde el eje y al final los marcadores; líneas de 2,25 pt, tramas sin borde; aviso a partir de la 8.ª serie",
                    icono: "paintpalette", orden: "paso5"),
]

struct Ejecucion: Identifiable {
    let id = UUID()
    let titulo: String
    let inicio = Date()
    var fin: Date?
    var ok: Bool?
    var texto = ""
}

struct Aviso: Identifiable {
    let id = UUID()
    let titulo: String
    let texto: String
}

struct Pregunta: Identifiable {
    let id = UUID()
    let titulo: String
    let texto: String
    let boton: String
    let hacer: () -> Void
}

// MARK: - Utilidades

func cadenaAS(_ s: String) -> String {
    "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}

/// Ejecuta un programa y lo corta si pasa del tiempo (Excel con un diálogo abierto).
func ejecutar(_ programa: String, _ argumentos: [String], espera: TimeInterval, carpeta: URL? = nil) async -> (ok: Bool, texto: String) {
    await withCheckedContinuation { continuacion in
        DispatchQueue.global().async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: programa)
            p.arguments = argumentos
            if let carpeta { p.currentDirectoryURL = carpeta }
            // El terminado se llama «…_EXCEL.xlsx» (decisión del usuario, 2026-12-16; las apps viejas, «… EXCEL»)
            var entorno = ProcessInfo.processInfo.environment
            entorno["BDE_SUFIJO_EXCEL"] = "_EXCEL"
            p.environment = entorno
            let salida = Pipe(), errores = Pipe()
            p.standardOutput = salida
            p.standardError = errores
            do { try p.run() } catch {
                continuacion.resume(returning: (false, error.localizedDescription))
                return
            }
            var cortado = false
            let limite = DispatchWorkItem { if p.isRunning { cortado = true; p.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + espera, execute: limite)
            let datos = salida.fileHandleForReading.readDataToEndOfFile()
            let error = errores.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            limite.cancel()
            if cortado { continuacion.resume(returning: (false, "no responde en \(Int(espera)) s")); return }
            let ok = p.terminationStatus == 0
            let texto = String(decoding: ok ? datos : (error.isEmpty ? datos : error), as: UTF8.self)
            continuacion.resume(returning: (ok, texto.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
    }
}

/// Mientras se abre un libro como desde el Finder: si Excel pregunta por los vínculos externos, se pulsa «No
/// actualizar» (regla: los vínculos externos no se actualizan nunca). Con Accesibilidad; hasta que se cancela.
func noActualizarVinculos() async {
    let titulos: Set<String> = ["No actualizar", "Don't Update", "Don’t Update"]
    while !Task.isCancelled {
        if let excel = NSRunningApplication.runningApplications(withBundleIdentifier: idExcel).first {
            let app = AXUIElementCreateApplication(excel.processIdentifier)
            var valor: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &valor) == .success,
               let ventanas = valor as? [AXUIElement] {
                for ventana in ventanas {
                    if let boton = buscarBoton(en: ventana, titulos: titulos, nivel: 0) {
                        AXUIElementPerformAction(boton, kAXPressAction as CFString)
                    }
                }
            }
        }
        try? await Task.sleep(nanoseconds: 150_000_000)
    }
}

func buscarBoton(en elemento: AXUIElement, titulos: Set<String>, nivel: Int) -> AXUIElement? {
    if nivel > 4 { return nil }
    var rol: CFTypeRef?, titulo: CFTypeRef?, hijos: CFTypeRef?
    AXUIElementCopyAttributeValue(elemento, kAXRoleAttribute as CFString, &rol)
    if (rol as? String) == kAXButtonRole as String {
        AXUIElementCopyAttributeValue(elemento, kAXTitleAttribute as CFString, &titulo)
        if let t = titulo as? String, titulos.contains(t) { return elemento }
        return nil
    }
    guard AXUIElementCopyAttributeValue(elemento, kAXChildrenAttribute as CFString, &hijos) == .success,
          let lista = hijos as? [AXUIElement] else { return nil }
    for hijo in lista {
        if let b = buscarBoton(en: hijo, titulos: titulos, nivel: nivel + 1) { return b }
    }
    return nil
}

/// Cola propia para los AppleScript: NSAppleScript no admite dos a la vez.
let colaAppleScript = DispatchQueue(label: "es.estudioencuadre.graficos-excel.applescript")

/// Ejecuta un AppleScript dentro de la app (NSAppleScript), no con `osascript` aparte: lanzar un programa en
/// cada orden a Excel costaba segundos. Los argumentos llegan como `argv`, igual que con `osascript`.
/// La ruta escrita exactamente como está en el disco: los acentos pueden ir en una letra («ñ») o descompuestos
/// («n» + tilde), y Excel da el «full name» de un libro como lo tiene el disco (en DATOS, descompuesto). Si la app
/// le pasa la otra forma, las comparaciones no casan y no encuentra el libro (el botón ⓧ no cerraba la copia del
/// G_IA2025_1.9 de «Español», 2026-11-26). Lo que no existe se escribe en la forma del resto de la ruta.
func rutaComoEnDisco(_ ruta: String) -> String {
    guard ruta.hasPrefix("/") else { return ruta }
    var actual = "", descompuesta = false
    let partes = ruta.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    for (k, parte) in partes.enumerated() {
        if k == 0 { continue }
        if parte.isEmpty { actual += "/"; continue }
        let padre = actual.isEmpty ? "/" : actual
        let nombres = (try? FileManager.default.contentsOfDirectory(atPath: padre)) ?? []
        let buscada = parte.precomposedStringWithCanonicalMapping
        if let enDisco = nombres.first(where: { $0.precomposedStringWithCanonicalMapping == buscada }) {
            if enDisco != buscada { descompuesta = true }
            actual += "/" + enDisco
        } else {
            actual += "/" + (descompuesta ? parte.decomposedStringWithCanonicalMapping : parte)
        }
    }
    return actual
}

func osascript(_ guion: String, _ argumentos: [String] = [], espera: TimeInterval) async -> (ok: Bool, texto: String) {
    let lista = "{" + argumentos.map { cadenaAS(rutaComoEnDisco($0)) }.joined(separator: ", ") + "}"
    let fuente = guion
        .replacingOccurrences(of: "on run argv", with: "on run\nset argv to \(lista)\nwith timeout of \(Int(espera)) seconds")
        .replacingOccurrences(of: "end run", with: "end timeout\nend run")
    return await withCheckedContinuation { continuacion in
        colaAppleScript.async {
            var error: NSDictionary?
            guard let script = NSAppleScript(source: fuente) else {
                continuacion.resume(returning: (false, "AppleScript no válido"))
                return
            }
            let r = script.executeAndReturnError(&error)
            if let error {
                let mensaje = error[NSAppleScript.errorMessage] as? String ?? "\(error)"
                continuacion.resume(returning: (false, mensaje))
                return
            }
            let texto = r.stringValue ?? (r.descriptorType == typeSInt32 ? String(r.int32Value) : "")
            continuacion.resume(returning: (true, texto))
        }
    }
}

func colorHex(_ hex: String) -> Color {
    let v = Int(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
    return Color(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
}

func hexDe(_ color: Color) -> String {
    let c = NSColor(color).usingColorSpace(.sRGB) ?? .white
    return String(format: "%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
}

let formatoHora: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss"
    return f
}()

func duracion(_ s: Int) -> String { s < 60 ? "\(s) s" : "\(s / 60) min \(s % 60) s" }

let colorApp = Color(red: 0.13, green: 0.55, blue: 0.36)
/// Color de las marcas de «Recuadro» (gris azulado oscuro de la escala de las cabeceras de los recuadros, #4A6B94;
/// como en Cuadros Excel BdE)
let colorRecuadro = Color(red: 0.29, green: 0.42, blue: 0.58)
let colorVersiones = Color(red: 0.16, green: 0.47, blue: 0.96)

// MARK: - Taller

@MainActor
final class Taller: ObservableObject {
    /// Maquetacion Excels BdE: si el archivo es del otro módulo (G_ ↔ C_), lo abre allí y devuelve true
    static var desviar: ((URL) -> Bool)?
    /// Maquetacion Excels BdE: el último «…_EXCEL.xlsx» guardado o elegido, del que se saca el .ai
    @Published var terminado: URL? {
        didSet {
            if terminado != oldValue { comparacionAI = [] }
            if trabajo == nil, terminado != oldValue { avisosOK = Set(ajustes.stringArray(forKey: claveAvisosOK) ?? []) }
        }
    }
    /// Su .ai, si ya se ha generado
    @Published var aiGenerado: URL?
    /// Comparación de los textos del .ai con el Excel del autor (comparar_ai.py; petición del usuario, 2026-12-16)
    @Published var comparacionAI: [String] = []
    /// Avisos de esa comparación sin marcar como revisados: mientras haya, no se sube a Google Drive
    var avisosAISinRevisar: Int { comparacionAI.filter { $0.hasPrefix("Aviso") && !avisosOK.contains($0) }.count }
    /// Carpeta de Google Drive (para escritorio) a la que se suben el «_EXCEL» y el .ai
    @Published var carpetaDrive: String? = ajustes.string(forKey: "drive") {
        didSet { ajustes.set(carpetaDrive, forKey: "drive") }
    }
    @Published var trabajo: URL? {
        didSet { if trabajo != oldValue { avisosOK = Set(ajustes.stringArray(forKey: claveAvisosOK) ?? []) } }
    }
    /// Avisos dados por revisados (OK) en esta maquetación: dejan de contar (petición del usuario, 2026-12-16,
    /// como en «Crear publicacion App»). Por su texto, así siguen marcados aunque el paso se repita.
    @Published var avisosOK: Set<String> = []
    var claveAvisosOK: String {
        // (sin copia de trabajo, ya guardado el EXCEL: los del .ai, por el EXCEL terminado)
        guard let trabajo else { return "avisosOK.ai|" + (terminado?.path ?? "") }
        return "avisosOK." + trabajo.deletingPathExtension().lastPathComponent + "|" + trabajo.deletingLastPathComponent().path
    }
    func marcarAviso(_ linea: String, _ ok: Bool) {
        if ok { avisosOK.insert(linea) } else { avisosOK.remove(linea) }
        ajustes.set(Array(avisosOK), forKey: claveAvisosOK)
    }
    /// La hoja del gráfico que usa el motor (no siempre la primera con gráficos: en un libro con «GRÁFICO 1»,
    /// «GRÁFICO 2»… la del número del archivo; RecIng_IA2025_3.6_G1 empieza por «GRÁFICO 2»)
    var hojaGrafico = ""
    /// Su número («CHART 2» → "2"): en el libro del otro idioma la hoja se llama distinto («GRÁFICO 2»)
    var numeroHoja: String {
        guard let r = hojaGrafico.range(of: #"\d+\s*$"#, options: .regularExpression) else { return "" }
        return hojaGrafico[r].trimmingCharacters(in: .whitespaces)
    }

    /// AppleScript: la hoja del gráfico de un libro: la que dice el motor; si no la hay (el libro del otro idioma), la
    /// hoja con gráficos que acaba en el mismo número; si no, «Gráfico»; y si no, la primera con gráficos
    static let guionHojaGrafico = """
    on hojaDelGrafico(wb, nombre, numero)
        tell application "Microsoft Excel"
            if nombre is not "" then
                try
                    set h to worksheet nombre of wb
                    get name of h
                    return h
                end try
            end if
            if numero is not "" then
                repeat with i from 1 to (count worksheets of wb)
                    set n to name of worksheet i of wb
                    if n ends with numero and (count chart objects of worksheet i of wb) > 0 then
                        set antes to ""
                        if (length of n) > (length of numero) then set antes to character ((length of n) - (length of numero)) of n
                        if antes is not in {"0", "1", "2", "3", "4", "5", "6", "7", "8", "9"} then return worksheet i of wb
                    end if
                end repeat
            end if
            try
                set h to worksheet "Gráfico" of wb
                get name of h
                return h
            end try
            repeat with i from 1 to (count worksheets of wb)
                if (count chart objects of worksheet i of wb) > 0 then return worksheet i of wb
            end repeat
        end tell
        return missing value
    end hojaDelGrafico
    """
    @Published var idioma = "es"
    @Published var actual = 0 {
        didSet { if actual != oldValue { recargarSeries() } }
    }
    @Published var pasos: [Paso] = []
    /// Series de cada panel y estilos de la paleta de la versión elegida (para «Retoques»)
    @Published var seriesPaneles: [PanelSeries] = []
    @Published var estilosPaleta: [EstiloPaleta] = []
    private var pedidoSeries = 0
    @Published var publicaciones: [Publicacion] = []
    @Published var muestrario: [Muestra] = []
    @Published var publicacion = ajustes.string(forKey: "publicacion") ?? "documentos" {
        didSet { ajustes.set(publicacion, forKey: "publicacion") }
    }
    /// Ancho y alto de la retícula (pt): Excel se encuadra para que quepa entera
    var reticula = (ancho: 471.4, alto: 702.3)
    /// Zoom de Excel ya calculado para el sitio que ocupa (se calcula una vez, no en cada versión)
    private var zoomExcel: (sitio: [Int], zoom: Int)?
    @Published var ejecuciones: [Ejecucion] = []
    @Published var vista: UUID?
    @Published var enCurso: UUID?
    @Published var excel = false
    @Published var aviso: Aviso?
    @Published var pregunta: Pregunta?
    @Published var editando: Publicacion?
    @Published var paletas: [Paleta] = []
    @Published var carpetaPaletas: String?
    @Published var errorPaletas: String?
    @Published var ahora = Date()
    /// Resultado de «Comparar con el original» (se borra al cambiar de versión: ya no vale)
    @Published var comparacion: [String] = []
    /// Publicación, país y grupo del Excel de LATAM abierto (en la cabecera)
    @Published var latam: String?
    /// El EXCEL terminado del mismo gráfico de otro país, para avisar de que hay que igualarlo
    @Published var modelo: String?
    /// El EXCEL del mismo gráfico en el otro idioma, si lo hay (para «Igualar traducción»)
    @Published var traduccion: String?
    var traduccionRuta: String?
    /// Libros que la app abrió en Excel solo para comparar (el gráfico del otro idioma al igualar la traducción): se
    /// cierran al guardar como EXCEL o al cerrar el trabajo (petición del usuario, 2026-12-02)
    var abiertosParaComparar: [URL] = []
    var igualado: Bool { pasos.contains { $0.titulo == herramientaModelo.titulo && $0.n <= actual } }
    /// Historial de los Excel abiertos, el último primero (como mucho `maximoRecientes`)
    @Published var recientes: [Reciente] = Taller.leerRecientes()
    /// El original del autor del Excel abierto ahora (para marcarlo en la lista)
    var recienteAbierto: String? {
        guard let t = trabajo else { return nil }
        var base = t.deletingPathExtension().lastPathComponent
        if base.hasSuffix(" maquetado") { base = String(base.dropLast(" maquetado".count)) }
        return t.deletingLastPathComponent().appendingPathComponent(base + ".xlsx").path
    }
    static let maximoRecientes = 30

    static func leerRecientes() -> [Reciente] {
        guard let d = ajustes.data(forKey: "recientes"),
              let l = try? JSONDecoder().decode([Reciente].self, from: d) else { return [] }
        return l
    }

    func apuntarReciente(_ url: URL) {
        // Siempre el original del autor, no la copia «… maquetado»
        var base = url.deletingPathExtension().lastPathComponent
        if base.hasSuffix(" maquetado (2)") { base = String(base.dropLast(4)) }
        if base.hasSuffix(" maquetado") {
            let original = url.deletingLastPathComponent().appendingPathComponent(String(base.dropLast(" maquetado".count)) + ".xlsx")
            if FileManager.default.fileExists(atPath: original.path) { return apuntarReciente(original) }
        }
        recientes.removeAll { $0.ruta == url.path }
        recientes.insert(Reciente(ruta: url.path, fecha: Date()), at: 0)
        if recientes.count > Taller.maximoRecientes { recientes = Array(recientes.prefix(Taller.maximoRecientes)) }
        guardarRecientes()
    }

    func quitarReciente(_ r: Reciente) {
        recientes.removeAll { $0.ruta == r.ruta }
        guardarRecientes()
    }

    func borrarRecientes() {
        recientes = []
        guardarRecientes()
    }

    private func guardarRecientes() {
        if let d = try? JSONEncoder().encode(recientes) { ajustes.set(d, forKey: "recientes") }
    }
    /// Hay una versión de la app más nueva que la que está abierta (se ha compilado después de arrancar), como en
    /// Cuadros Excel BdE (petición del usuario, 2026-11-25)
    @Published var appNueva = false
    /// Control «Paneles»: «auto» (lo que detecte la app), «lado» (lado a lado) o «apilados» (petición del usuario,
    /// 2026-11-27: otras publicaciones tendrán paneles lado a lado y habrá apilados que pasar a lado a lado por espacio)
    @Published var paneles = "auto"
    /// Control «Recuadro»: «auto» (lo que detecte el motor: nombre del archivo o de su carpeta, o la cabecera
    /// «Recuadro N» del Excel), «si» o «no» (petición del usuario, 2026-12-03: el nombre no siempre lleva «Rec»)
    @Published var recuadro = "auto"
    @Published var recuadroAuto = false
    @Published var motivoRecuadro = ""
    private let arranque = Date()
    private var ultimaRevision = Date.distantPast

    var motorEncontrado: Bool { FileManager.default.fileExists(atPath: motor.appendingPathComponent("maquetar_excel.py").path) }
    var publicacionActual: Publicacion? { publicaciones.first { $0.id == publicacion } }
    var carpetaPasos: URL? { trabajo.map { URL(fileURLWithPath: $0.deletingPathExtension().path + " (pasos)") } }
    /// El nombre del Excel que se ha abierto (el del autor), no el de la copia de trabajo «… maquetado.xlsx» que
    /// procesa la app (petición del usuario, 2026-11-26)
    var nombreAbierto: String? {
        guard let trabajo else { return nil }
        var base = trabajo.deletingPathExtension().lastPathComponent
        if base.hasSuffix(" maquetado") { base = String(base.dropLast(" maquetado".count)) }
        return base + ".xlsx"
    }
    var ejecucionVista: Ejecucion? { ejecuciones.first { $0.id == vista } ?? ejecuciones.last }
    var ejecucionEnCurso: Ejecucion? { ejecuciones.first { $0.id == enCurso } }
    var pasoActual: Paso? { pasos.indices.contains(actual) ? pasos[actual] : nil }

    init() {
        // «--abrir <xlsx>»: abre ese trabajo al arrancar (para probar la app sin el diálogo)
        if let i = CommandLine.arguments.firstIndex(of: "--abrir"), i + 1 < CommandLine.arguments.count {
            let url = URL(fileURLWithPath: CommandLine.arguments[i + 1])
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.abrir(url) }
        }
        // Al volver de Excel a la app, las líneas guía activadas a mano se ponen con el formato de la guía
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor [weak self] in self?.revisarLineasGuia() }
        }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.excel = !NSRunningApplication.runningApplications(withBundleIdentifier: idExcel).isEmpty
                // Cada 10 s: ¿se ha compilado la app después de abrirla? (si no se reabre, se sigue usando la vieja)
                if !self.appNueva, Date().timeIntervalSince(self.ultimaRevision) > 10 {
                    self.ultimaRevision = Date()
                    if let ejecutable = Bundle.main.executableURL,
                       let fecha = (try? FileManager.default.attributesOfItem(atPath: ejecutable.path))?[.modificationDate] as? Date,
                       fecha > self.arranque {
                        self.appNueva = true
                    }
                }
                // El contador solo corre con la ventana a la vista: cada redibujo con la ventana escondida (el
                // Organizador visual) dejaba la app esperando a que macOS lo mostrara, y parada mientras tanto
                if self.enCurso != nil, NSApp.windows.contains(where: { $0.isVisible && $0.occlusionState.contains(.visible) }) {
                    self.ahora = Date()
                }
            }
        }
        Task {
            _ = await llamarMotor(["publicaciones"], registro: nil)
            await cargarPaletas()
        }
    }

    /// Las paletas, de la copia que guarda el motor; con `actualizar`, leídas otra vez de Excel (por si se ha
    /// instalado alguna). Esa carpeta es de Excel: macOS puede pedir permiso a la app para entrar.
    func cargarPaletas(actualizar: Bool = false) async {
        let script = motor.appendingPathComponent("maquetar_excel.py").path
        let r = await ejecutar("/usr/bin/python3", ["-I", script, "paletas"] + (actualizar ? ["actualizar"] : []), espera: 60)
        guard let datos = r.texto.data(using: .utf8), let respuesta = try? JSONDecoder().decode(Respuesta.self, from: datos),
              respuesta.ok else {
            errorPaletas = r.texto.isEmpty ? "El motor no ha respondido" : r.texto
            return
        }
        paletas = respuesta.paletas ?? []
        carpetaPaletas = respuesta.carpeta
        errorPaletas = paletas.isEmpty ? "No hay paletas en la carpeta de Excel" : nil
    }

    func segundos(_ e: Ejecucion) -> Int { Int((e.fin ?? ahora).timeIntervalSince(e.inicio)) }

    // MARK: Actividad

    private func empezarEjecucion(_ titulo: String) -> UUID {
        let e = Ejecucion(titulo: titulo)
        ejecuciones.append(e)
        if ejecuciones.count > 40 { ejecuciones.removeFirst() }
        vista = e.id
        enCurso = e.id
        return e.id
    }

    func anotar(_ id: UUID?, _ linea: String) {
        guard let id, let i = ejecuciones.firstIndex(where: { $0.id == id }) else { return }
        ejecuciones[i].texto += (ejecuciones[i].texto.isEmpty ? "" : "\n") + linea
    }

    private func terminarEjecucion(_ id: UUID, ok: Bool) {
        if let i = ejecuciones.firstIndex(where: { $0.id == id }) {
            ejecuciones[i].fin = Date()
            ejecuciones[i].ok = ok
        }
        if enCurso == id { enCurso = nil }
    }

    /// Lanza una tarea con su entrada en la actividad; no deja empezar otra mientras dure.
    private func tarea(_ titulo: String, _ trabajo: @escaping (UUID) async -> Bool) {
        guard enCurso == nil else { return }
        let id = empezarEjecucion(titulo)
        // Sin siesta (App Nap) mientras dure: con el Organizador visual la app queda fuera de la vista mientras
        // Excel está delante, y macOS la frenaba (cada cambio esperaba a que se volviera a activar algo)
        let actividad = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: titulo)
        Task {
            let ok = await trabajo(id)
            terminarEjecucion(id, ok: ok)
            ProcessInfo.processInfo.endActivity(actividad)
        }
    }

    // MARK: Motor

    private func llamarMotor(_ argumentos: [String], registro: UUID?) async -> Respuesta? {
        let script = motor.appendingPathComponent("maquetar_excel.py").path
        let r = await ejecutar("/usr/bin/python3", ["-I", script] + argumentos, espera: 120)
        guard let datos = r.texto.data(using: .utf8),
              let respuesta = try? JSONDecoder().decode(Respuesta.self, from: datos) else {
            anotar(registro, "Error del motor: \(r.texto)")
            return nil
        }
        if !respuesta.ok { anotar(registro, "Error: \(respuesta.error ?? "sin detalle")") }
        if let p = respuesta.publicaciones { publicaciones = p }
        if let m = respuesta.muestrario { muestrario = m }
        if publicacionActual == nil, let primera = publicaciones.first { publicacion = primera.id }
        return respuesta.ok ? respuesta : nil
    }

    private func aplicar(_ r: Respuesta) {
        if let t = r.trabajo { trabajo = URL(fileURLWithPath: t) }
        if let h = r.hoja_grafico { hojaGrafico = h }
        if r.pasos != nil { paneles = r.paneles ?? "auto"; recuadro = r.recuadro ?? "auto"; recuadroAuto = r.recuadro_auto ?? false; motivoRecuadro = r.motivo_recuadro ?? ""; modelo = r.modelo; traduccion = r.traduccion; traduccionRuta = r.traduccion_ruta }
        idioma = r.idioma ?? idioma
        actual = r.actual ?? actual
        pasos = r.pasos ?? pasos
        comparacion = []
        if let m = r.reticula_pt, m.count == 2 { reticula = (m[0], m[1]) }
        if r.pasos != nil { recargarSeries() }
    }

    /// Las series de la versión elegida, para el formulario de retoques (sin anotar nada en la actividad)
    func recargarSeries() {
        pedidoSeries += 1
        let pedido = pedidoSeries
        guard let trabajo, !pasos.isEmpty else { seriesPaneles = []; return }
        let script = motor.appendingPathComponent("maquetar_excel.py").path
        let n = actual
        let pub = publicacion
        Task { @MainActor in
            let r = await ejecutar("/usr/bin/python3", ["-I", script, "series", trabajo.path, pub, String(n)], espera: 60)
            guard pedido == self.pedidoSeries else { return }   // ya hay otro pedido más nuevo
            if let d = r.texto.data(using: .utf8), let resp = try? JSONDecoder().decode(Respuesta.self, from: d), resp.ok {
                self.seriesPaneles = resp.paneles_series ?? []
                self.estilosPaleta = resp.estilos ?? []
            } else {
                self.seriesPaneles = []
            }
        }
    }

    /// Un retoque del formulario: `serie` −1 = todas las del panel
    /// `serie`: su número en el panel, -1 (todas) o su nombre (los botones de los avisos)
    func retocar(panel: Int, serie: Any, cambio: String, valor: String?) {
        var datos: [String: Any] = ["panel": panel, "serie": serie, "cambio": cambio]
        if let valor {
            datos["valor"] = Double(valor.replacingOccurrences(of: ",", with: ".")).map { $0 as Any } ?? valor
            if ["estilo", "forma_marcador", "trazo", "color", "decimales", "eje_vertical", "valor_barras", "etiquetas_eje", "escala", "etiqueta_punto", "leyenda", "cuerpo_categorias", "alto_panel", "intervalo", "eje_serie"].contains(cambio) { datos["valor"] = valor }
        }
        guard let json = try? JSONSerialization.data(withJSONObject: datos), let texto = String(data: json, encoding: .utf8) else { return }
        hacer(herramientaRetoque, extra: [texto])
    }

    /// Elige el Excel corregido del autor y pasa sus datos nuevos a la versión actual
    func actualizarDatos() {
        guard let trabajo else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "xlsx")!]
        panel.message = "El Excel corregido del autor: sus datos nuevos pasan a esta maquetación"
        panel.directoryURL = trabajo.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        hacer(herramientaActualizar, extra: [url.path])
    }

    // MARK: Archivo

    func elegir() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "xlsx")!]
        panel.message = "El Excel del autor, o su copia «… maquetado.xlsx» para seguir"
        if let ultima = ajustes.string(forKey: "carpeta") { panel.directoryURL = URL(fileURLWithPath: ultima) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        abrir(url)
    }

    /// Con el original empieza una maquetación nueva; con la copia «… maquetado.xlsx», o con un original
    /// que ya tiene copia, sigue donde se quedó.
    func abrir(_ url: URL) {
        // Maquetacion Excels BdE: un cuadro abierto desde gráficos (o al revés) pasa a su módulo
        if let desviar = Taller.desviar, desviar(url) { return }
        ajustes.set(url.deletingLastPathComponent().path, forKey: "carpeta")
        apuntarReciente(url)
        var base = url.deletingPathExtension().lastPathComponent
        if base.hasSuffix(" maquetado (2)") { base = String(base.dropLast(4)) }   // la segunda copia: la primera
        let copia = base.hasSuffix(" maquetado") ? url.deletingLastPathComponent().appendingPathComponent(base + ".xlsx")
            : url.deletingLastPathComponent().appendingPathComponent(base + " maquetado.xlsx")
        let seguir = FileManager.default.fileExists(atPath: copia.deletingPathExtension().path + " (pasos)")
        let anterior = trabajo
        tarea(seguir ? "Seguir con \(copia.lastPathComponent)" : "Empezar \(url.lastPathComponent)") { id in
            // La ventana de Excel del trabajo anterior (o de este, si ya estaba abierto) se cierra: se abre de nuevo
            for t in Set([anterior, copia].compactMap { $0 }) { await self.cerrarEnExcel(t) }
            guard let r = await self.llamarMotor(seguir ? ["estado", copia.path] : ["empezar", url.path], registro: id) else { return false }
            self.aplicar(r)
            self.anotar(id, seguir ? "Sigue la maquetación en el paso \(self.actual)." : "Copia exacta creada: \(copia.lastPathComponent)")
            // LATAM: publicación, país y grupo por el nombre del archivo; la publicación se elige sola (petición del
            // usuario, 2026-11-30: Economía Latinoamericana o Indicadores Macrofinancieros, y en estos el país)
            self.latam = r.latam?.texto
            if let f = r.latam {
                self.anotar(id, f.texto)
                if let aviso = f.aviso { self.anotar(id, "Aviso: " + aviso) }
                if f.publicacion != self.publicacion, let p = self.publicaciones.first(where: { $0.id == f.publicacion }) {
                    self.publicacion = p.id
                    self.anotar(id, "Publicación: «\(p.nombre)» (por el nombre del archivo)")
                }
            }
            self.anotar(id, "Idioma: \(self.idioma == "en" ? "inglés" : "castellano") (\(r.motivo_idioma ?? "por el nombre del archivo"))")
            return await self.mostrar(id)
        }
    }

    // MARK: Pasos y versiones

    func cambiarPaneles(_ modo: String) {
        guard let trabajo, modo != paneles else { return }
        let nombres = ["auto": "automático", "lado": "lado a lado", "apilados": "apilados"]
        let hechos = pasos.filter { $0.n > 0 && $0.n <= actual }.count
        let lanzar = {
            self.tarea("Paneles: \(nombres[modo] ?? modo)") { id in
                guard let r = await self.llamarMotor(["paneles", trabajo.path, modo, self.publicacion], registro: id) else { return false }
                self.aplicar(r)
                self.anotar(id, "Paneles \(nombres[modo] ?? modo): de vuelta a la copia exacta y rehechos los pasos de maquetación (\(self.actual))")
                if let p = self.pasoActual, self.actual > 0 { self.anotar(id, self.resumen(p.detalle, version: p.n)) }
                return await self.mostrar(id)
            }
        }
        if hechos > 0 {
            pregunta = Pregunta(titulo: "¿Rehacer con los paneles \(nombres[modo] ?? modo)?",
                                texto: "La retícula se pone en el paso 1: la app vuelve a la copia exacta del original y rehace los pasos de maquetación que ya estaban hechos. Se pierden las versiones de las herramientas («Sin eje vertical», «Solo columna 1») y los cambios a mano en Excel.",
                                boton: "Rehacer", hacer: lanzar)
        } else {
            lanzar()
        }
    }

    func cambiarRecuadro(_ modo: String) {
        guard let trabajo, modo != recuadro else { return }
        let nombres = ["auto": "automático", "si": "sí", "no": "no"]
        let hechos = pasos.filter { $0.n > 0 && $0.n <= actual }.count
        let lanzar = {
            self.tarea("Recuadro: \(nombres[modo] ?? modo)") { id in
                guard let r = await self.llamarMotor(["recuadro", trabajo.path, modo, self.publicacion], registro: id) else { return false }
                self.aplicar(r)
                self.anotar(id, "Recuadro \(nombres[modo] ?? modo): de vuelta a la copia exacta y rehechos los pasos de maquetación (\(self.actual))")
                if let p = self.pasoActual, self.actual > 0 { self.anotar(id, self.resumen(p.detalle, version: p.n)) }
                return await self.mostrar(id)
            }
        }
        if hechos > 0 {
            pregunta = Pregunta(titulo: "¿Rehacer con recuadro: \(nombres[modo] ?? modo)?",
                                texto: "La maqueta de recuadro se pone desde el paso 1: la app vuelve a la copia exacta del original y rehace los pasos de maquetación que ya estaban hechos. Se pierden las versiones de las herramientas y los cambios a mano en Excel.",
                                boton: "Rehacer", hacer: lanzar)
        } else {
            lanzar()
        }
    }

    /// ¿Se maqueta como recuadro? (a mano o detectado en Automático)
    var esRecuadro: Bool { trabajo != nil && (recuadro == "si" || (recuadro == "auto" && recuadroAuto)) }

    /// Lo que se ve bajo el control «Recuadro»: qué maqueta se aplica y por qué
    var textoRecuadro: String {
        switch recuadro {
        case "si": return "Recuadro, marcado a mano"
        case "no": return "Gráfico normal, marcado a mano"
        default: return recuadroAuto ? "Es un recuadro (\(motivoRecuadro))" : "Gráfico normal: no veo «Rec» en el nombre ni la cabecera «Recuadro N»"
        }
    }

    /// «Igualar al modelo» e «Igualar traducción con otro EXCEL…», con «Elegir otro…» o sin pareja: el EXCEL elegido a mano (retocado fuera de la
    /// app o guardado con otro nombre o en otro sitio; como en Cuadros Excel BdE, petición del usuario, 2026-12-02)
    func igualarAOtro(_ paso: PasoMaquetacion) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "xlsx")!]
        panel.message = paso.orden == "igualar_traduccion"
            ? "El EXCEL del mismo gráfico en el otro idioma al que igualar este"
            : "El EXCEL al que igualar este gráfico (el mismo gráfico de otro país, retocado a mano)"
        if let t = trabajo { panel.directoryURL = t.deletingLastPathComponent() }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        hacer(paso, extra: [url.path])
    }

    /// «Igualar traducción con otro EXCEL…» (único botón de traducción desde 2026-12-02, petición del usuario): si el
    /// motor ha encontrado el mismo gráfico en el otro idioma, pregunta si igualar con él o elegir otro; si no, abre
    /// directamente la ventana para buscarlo
    /// «Igualar al modelo» (un solo botón desde 2026-12-02, petición del usuario: antes también «Igualar con otro
    /// EXCEL…»): si el motor ha encontrado modelo, pregunta si igualar con él o elegir otro; si no, abre la ventana
    func igualarModelo() {
        guard let encontrado = modelo else {
            igualarAOtro(herramientaModelo)
            return
        }
        let alerta = NSAlert()
        alerta.messageText = "Igualar al modelo"
        alerta.informativeText = "He encontrado el mismo gráfico de otro país ya terminado:\n«\(encontrado)»"
        alerta.addButton(withTitle: "Igualar con este")
        alerta.addButton(withTitle: "Elegir otro…")
        alerta.addButton(withTitle: "Cancelar")
        switch alerta.runModal() {
        case .alertFirstButtonReturn: hacer(herramientaModelo)
        case .alertSecondButtonReturn: igualarAOtro(herramientaModelo)
        default: break
        }
    }

    func igualarTraduccion() {
        guard let encontrada = traduccion, traduccionRuta != nil else {
            igualarAOtro(herramientaTraduccion)
            return
        }
        let alerta = NSAlert()
        alerta.messageText = "Igualar traducción"
        let carpeta = traduccionRuta.map { URL(fileURLWithPath: $0).deletingLastPathComponent().path } ?? ""
        alerta.informativeText = "He encontrado el mismo gráfico en el otro idioma:\n«\(encontrada)»\n\nEn la carpeta:\n\(carpeta)"
        alerta.addButton(withTitle: "Igualar con este")
        alerta.addButton(withTitle: "Elegir otro…")
        alerta.addButton(withTitle: "Cancelar")
        switch alerta.runModal() {
        case .alertFirstButtonReturn: hacer(herramientaTraduccion)
        case .alertSecondButtonReturn: igualarAOtro(herramientaTraduccion)
        default: break
        }
    }

    func hacer(_ paso: PasoMaquetacion, extra: [String] = []) {
        guard let trabajo else { return }
        // Repetir uno de los 5 pasos ya hecho: se parte de la versión de antes de ese paso y se descartan las
        // posteriores, para que los pasos siguientes queden sin hacer y el gráfico sea el de verdad (antes se aplicaba
        // encima de la versión actual y los siguientes seguían marcados; petición del usuario, 2026-12-04)
        let repetido = paso.id > 0 ? pasos.last(where: { $0.titulo == paso.titulo && $0.n <= actual })?.n : nil
        let desde = repetido.map { max(0, $0 - 1) }
        let lanzar = {
            self.tarea(paso.id > 0 ? "\(paso.id). \(paso.titulo)" : paso.titulo) { id in
                // Lo retocado a mano en Excel no se pierde: se guarda y pasa a ser la versión de la que parte el paso
                guard await self.recogerAMano(id, trabajo) else { return false }
                if let desde {
                    guard let r0 = await self.llamarMotor(["ir", trabajo.path, String(desde)], registro: id) else { return false }
                    self.aplicar(r0)
                    self.anotar(id, "Desde la versión \(desde) (\(self.pasos[desde].titulo)): se descartan las posteriores")
                }
                guard let r = await self.llamarMotor([paso.orden, trabajo.path, self.publicacion] + extra, registro: id) else { return false }
                self.aplicar(r)
                if let p = self.pasoActual { self.anotar(id, self.resumen(p.detalle, version: p.n)) }
                guard await self.mostrar(id) else { return false }
                // Al terminar el último paso, lo que dibuja Excel de verdad: leyendas y categorías enteras
                if paso.orden == "paso5" || paso.orden == "igualar_modelo" || paso.orden == "igualar_traduccion" {
                    await self.comprobarEnExcel(id, trabajo)
                    // Y la comparación con el original, con los dos libros superpuestos en Excel
                    _ = await self.compararConOriginal(id, trabajo)
                }
                // Traducción igualada: el EXCEL del otro idioma en Excel, debajo de la copia, en el mismo sitio y con el
                // mismo zoom, para compararlos (como en Cuadros Excel BdE)
                if paso.orden == "igualar_traduccion", self.excel, let m = r.modelo_usado {
                    // (la copia que está abierta en Excel: la normal o la « (2)»; si no, se abría otra ventana)
                    let abierta = await osascript(Taller.guionCualAbierta, [trabajo.path, Taller.copiaB(trabajo).path], espera: 10)
                    let copia = abierta.texto == "2" ? Taller.copiaB(trabajo) : trabajo
                    let hecho = await self.abrirParaComparar(copia, URL(fileURLWithPath: m))
                    if hecho, !self.abiertosParaComparar.contains(URL(fileURLWithPath: m)) {
                        self.abiertosParaComparar.append(URL(fileURLWithPath: m))
                    }
                    self.anotar(id, hecho ? "En Excel: la copia encima del gráfico en el otro idioma (\(URL(fileURLWithPath: m).lastPathComponent)), en el mismo sitio y con el mismo zoom"
                                          : "⚠ No he podido abrir en Excel \(URL(fileURLWithPath: m).lastPathComponent)")
                }
                // Gráfico con modelo: que no se pase igualarlo
                if paso.orden == "paso5", let m = self.modelo, !self.igualado {
                    self.anotar(id, "Aviso: este gráfico tiene modelo: «\(m)». Falta «Igualar al modelo»")
                    self.aviso = Aviso(titulo: "Este gráfico tiene un modelo",
                                       texto: "«\(m)» es el mismo gráfico de otro país ya terminado. Pulsa «Igualar al modelo» para que quede igual (paneles, trazado, leyenda, colores y textos, con sus retoques a mano) antes de guardar.")
                }
                return true
            }
        }
        if let desde {
            let perdidas = pasos.filter { $0.n > desde }.map { "«\($0.titulo)»" }
            pregunta = Pregunta(titulo: "¿Repetir «\(paso.titulo)»?",
                                texto: "Se vuelve a la versión \(desde) y se descartan las posteriores (\(perdidas.joined(separator: ", "))): los pasos siguientes quedarán sin hacer.",
                                boton: "Repetir", hacer: lanzar)
        } else if actual + 1 < pasos.count {
            pregunta = Pregunta(titulo: "Hay versiones por delante",
                                texto: "Si haces «\(paso.titulo)» desde la versión \(actual), se descartan las posteriores.",
                                boton: "Hacerlo", hacer: lanzar)
        } else {
            lanzar()
        }
    }

    /// Comprobación final (petición del usuario, 2026-11-27): Excel exporta a PDF el libro abierto y el motor mira en
    /// la página del gráfico que se vean enteras las entradas de las leyendas y las categorías (Excel esconde sin
    /// avisar lo que no le cabe: 8.2, «Compras en TPV»). El PDF va a la carpeta de Office, donde Excel escribe sin
    /// pedir permiso; si macOS pregunta si la app puede leer datos de otras apps, hay que permitirlo.
    func comprobarEnExcel(_ id: UUID, _ trabajo: URL) async {
        let carpetaOffice = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/UBF8T346G9.Office")
        let pdf = carpetaOffice.appendingPathComponent("Graficos Excel BdE comprobacion.pdf")
        try? FileManager.default.removeItem(at: pdf)
        let guion = Taller.guionHojaGrafico + """

        on run argv
            tell application "Microsoft Excel"
                repeat with i from 1 to (count workbooks)
                    set n to full name of workbook i
                    if n is item 1 of argv or n is item 2 of argv then
                        -- La hoja «Gráfico» o, si el autor la llamó de otra forma («G1_Argentina»), la primera con
                        -- gráficos (antes daba error y no se comprobaba nada: G1_Argentina, 2026-12-02)
                        -- (y en un libro con varias hojas de gráficos, la del motor: RecIng_IA2025_3.6_G1)
                        set hoja to my hojaDelGrafico(workbook i, item 4 of argv, item 5 of argv)
                        if hoja is missing value then return "sin hoja con gráficos"
                        save as hoja filename (item 3 of argv) file format PDF file format
                        return "ok"
                    end if
                end repeat
            end tell
            return "sin libro"
        end run
        """
        let r = await osascript(guion, [trabajo.path, Taller.copiaB(trabajo).path, pdf.path, hojaGrafico, numeroHoja], espera: 60)
        guard r.texto == "ok", let documento = PDFDocument(url: pdf) else {
            anotar(id, "Aviso: comprobación en Excel: no he podido exportar el gráfico a PDF para comprobarlo (\(r.texto.isEmpty ? "sin PDF" : r.texto))")
            // A la vista, no solo en la actividad (petición del usuario, 2026-12-02: no vio el aviso)
            aviso = Aviso(titulo: "No se ha podido comprobar en Excel",
                          texto: "Excel no ha exportado el gráfico a PDF (\(r.texto.isEmpty ? "sin PDF" : r.texto)): no sé si se ven enteras las leyendas y las categorías. Míralo en Excel.")
            return
        }
        let texto = (0..<documento.pageCount).map { documento.page(at: $0)?.string ?? "" }.joined(separator: "\u{0C}")
        try? FileManager.default.removeItem(at: pdf)
        let archivoTexto = URL(fileURLWithPath: trabajo.deletingPathExtension().path + " (pasos)")
            .appendingPathComponent("comprobacion.txt")
        do { try texto.write(to: archivoTexto, atomically: true, encoding: .utf8) } catch {
            anotar(id, "Aviso: comprobación en Excel: no he podido guardar el texto del PDF (\(error.localizedDescription))")
            return
        }
        guard let c = await llamarMotor(["comprobar", trabajo.path, archivoTexto.path], registro: id) else { return }
        aplicar(c)
        for linea in c.comprobacion ?? [] { anotar(id, linea) }
        // Lo que Excel no dibuja, en una ventana de aviso (petición del usuario, 2026-12-02: no vio que faltaban
        // entradas de la leyenda del 1.c)
        let problemas = (c.comprobacion ?? []).filter { $0.hasPrefix("Aviso") }
        if !problemas.isEmpty {
            let lista = problemas.prefix(8).map { "• " + limpiarMarcas($0.replacingOccurrences(of: "Aviso: ", with: "")) }
            aviso = Aviso(titulo: "Excel no dibuja todo: \(problemas.count) problema\(problemas.count == 1 ? "" : "s")",
                          texto: lista.joined(separator: "\n") + (problemas.count > 8 ? "\n… y \(problemas.count - 8) más (en «Cambios de la versión»)" : ""))
        }
    }

    /// El texto de una línea del detalle sin las marcas de la app (⟪ ⟫ y ⟦…⟧)
    func limpiarMarcas(_ t: String) -> String {
        t.replacingOccurrences(of: #"\s*⟦[^⟧]*⟧"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "⟪", with: "").replacingOccurrences(of: "⟫", with: "")
    }

    /// Antes de un paso o una herramienta: si hay cambios sin guardar en Excel, se guardan; si la copia de trabajo ya
    /// no es la versión de la que partía (retoques a mano de posición, tamaño…), el motor la guarda como versión
    /// «Cambios a mano en Excel» y el paso parte de ella (petición del usuario, 2026-11-26). Falso si no se pudo.
    func recogerAMano(_ id: UUID, _ trabajo: URL) async -> Bool {
        if excel {
            await reponerReticula(trabajo)
            let estado = await osascript(Taller.guionGuardado, [trabajo.path, Taller.copiaB(trabajo).path], espera: 10)
            if estado.texto.contains("sin guardar") {
                let guardado = await osascript(Taller.guionGuardar, [trabajo.path, Taller.copiaB(trabajo).path], espera: 30)
                guard guardado.texto.contains("ok") else {
                    anotar(id, "⚠ No he podido guardar en Excel tus cambios a mano: guárdalos (⌘S) y vuelve a pulsar el paso (\(guardado.texto))")
                    return false
                }
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
        guard let r = await llamarMotor(["a_mano", trabajo.path], registro: id) else { return false }
        if r.a_mano == true {
            aplicar(r)
            anotar(id, "Tus cambios a mano en Excel, guardados como versión \(actual) «Cambios a mano en Excel»: el paso parte de ella ⟦version:\(actual)⟧")
        }
        return true
    }

    /// Ir a otra versión, como un deshacer: la copia de trabajo pasa a ser esa versión y Excel la recarga en la
    /// misma ventana. Lo hace la app sin el motor (lanzar Python a veces costaba segundos).
    func ir(_ n: Int) {
        guard let trabajo, let carpeta = carpetaPasos, pasos.indices.contains(n), n != actual else { return }
        tarea("Ir a la versión \(n)") { id in
            self.actual = n
            self.comparacion = []
            self.anotar(id, "Versión \(n): \(self.pasos[n].titulo)")
            do {
                let estadoURL = carpeta.appendingPathComponent("estado.json")
                guard var estado = try JSONSerialization.jsonObject(with: Data(contentsOf: estadoURL)) as? [String: Any] else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                estado["actual"] = n
                try JSONSerialization.data(withJSONObject: estado, options: [.prettyPrinted]).write(to: estadoURL)
                // Se escriben los datos (no se copia el archivo): las versiones están en solo lectura y la copia no
                try Data(contentsOf: carpeta.appendingPathComponent(self.pasos[n].archivo)).write(to: trabajo)
            } catch {
                self.anotar(id, "Error al guardar la versión elegida: \(error.localizedDescription)")
                return false
            }
            return await self.mostrar(id)
        }
    }

    /// Volver a empezar desde el original del autor: se borran todas las versiones (se pregunta antes) y la
    /// copia de trabajo vuelve a ser la copia exacta.
    /// Si se ha abierto el Excel que no era: se cierra el trabajo sin salir de la app (petición del usuario, 2026-11-26).
    /// Se cierra en Excel sin guardar y se borra lo que ha generado la app para él (las dos copias de trabajo y la
    /// carpeta «(pasos)»); el Excel del autor no se toca. La app vuelve a «Elegir Excel…».
    func descartar() {
        guard let trabajo, enCurso == nil else { return }
        let base = trabajo.deletingPathExtension().lastPathComponent
        guard base.hasSuffix(" maquetado") else { return }
        let generados = [trabajo, Taller.copiaB(trabajo), URL(fileURLWithPath: trabajo.deletingPathExtension().path + " (pasos)")]
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        pregunta = Pregunta(titulo: "¿Cerrar este Excel y empezar de nuevo?",
                            texto: "Se cierra en Excel sin guardar y se borra lo que ha hecho la app con él: " + generados.map { "«\($0.lastPathComponent)»" }.joined(separator: ", ") + ". El Excel del autor no se toca. Después puedes elegir otro Excel.",
                            boton: "Cerrar y borrar") {
            self.tarea("Cerrar el trabajo") { id in
                await self.cerrarEnExcel(trabajo)
                await self.cerrarAbiertosParaComparar(id)
                for g in generados {
                    do {
                        try FileManager.default.removeItem(at: g)
                        self.anotar(id, "Borrado: \(g.lastPathComponent)")
                    } catch {
                        self.anotar(id, "⚠ No he podido borrar \(g.lastPathComponent): \(error.localizedDescription)")
                    }
                }
                self.trabajo = nil
                self.latam = nil
                self.modelo = nil
                self.traduccion = nil
                self.pasos = []
                self.actual = 0
                self.comparacion = []
                self.anotar(id, "Listo: elige otro Excel")
                return true
            }
        }
    }

    func reiniciar() {
        guard let trabajo, pasos.count > 1 else { return }
        pregunta = Pregunta(titulo: "¿Reiniciar desde el original?",
                            texto: "Se borran las versiones 1 a \(pasos.count - 1) y se vuelve a la copia exacta del Excel del autor. No se puede deshacer.",
                            boton: "Reiniciar") {
            self.tarea("Reiniciar desde el original") { id in
                guard let r = await self.llamarMotor(["reiniciar", trabajo.path], registro: id) else { return false }
                self.aplicar(r)
                self.anotar(id, "Versiones borradas; de nuevo la copia exacta del original")
                // El original del autor (y lo demás) que abrió la comparación, fuera de Excel
                await self.cerrarAbiertosParaComparar(id)
                return await self.mostrar(id)
            }
        }
    }

    /// Selecciona en Excel (en el libro abierto, sin tocar el archivo) la forma de una línea del detalle: el gráfico
    /// del panel o FUENTES. Va por su número en la hoja (los autores repiten nombres) y, si no casa, por su nombre.
    func verEnExcel(_ marca: String) {
        // Desde la actividad: ir a esa versión, que enseña sus cambios y avisos
        if marca.hasPrefix("version:"), let n = Int(marca.dropFirst("version:".count)) {
            if n != actual { ir(n) }
            return
        }
        guard let ruta = trabajo else { return }
        if marca.hasPrefix("celdas:") { verCeldasEnExcel(marca, ruta); return }
        let partes = marca.dropFirst("forma:".count).split(separator: "|", maxSplits: 2).map(String.init)
        guard marca.hasPrefix("forma:"), partes.count == 3 else { return }
        let guion = """
        on run argv
            set ruta to item 1 of argv
            set rutaB to item 2 of argv
            set hoja to item 3 of argv
            set k to (item 4 of argv) as integer
            set nombre to item 5 of argv
            tell application "Microsoft Excel"
                set wb to missing value
                repeat with i from 1 to (count workbooks)
                    if full name of workbook i is ruta or full name of workbook i is rutaB then set wb to workbook i
                end repeat
                if wb is missing value then return "sin libro"
                activate object wb
                set h to worksheet hoja of wb
                activate object h
                set hecho to false
                try
                    set s to shape k of h
                    if name of s is nombre then
                        select s
                        set hecho to true
                    end if
                end try
                if not hecho then select (shape nombre of h)
                -- Delante: con Excel detrás, la selección casi no se ve
                activate
                return "ok"
            end tell
        end run
        """
        Task {
            let r = await osascript(guion, [ruta.path, Taller.copiaB(ruta).path] + partes, espera: 15)
            if !r.ok || r.texto == "sin libro" {
                aviso = Aviso(titulo: "No se puede enseñar en Excel",
                              texto: r.texto == "sin libro" ? "La copia de trabajo no está abierta en Excel: pulsa «Colocar Excel»."
                                                           : "Excel no ha podido seleccionarlo (\(r.texto)).")
            }
        }
    }

    /// Selecciona en Excel unas celdas de una hoja (las de un dato que falta o cambia en la comparación con el
    /// original), sin tocar el archivo. Varias celdas: el Excel en castellano las separa con «;»; si falla, «,».
    private func verCeldasEnExcel(_ marca: String, _ ruta: URL) {
        let partes = marca.dropFirst("celdas:".count).split(separator: "|", maxSplits: 1).map(String.init)
        guard partes.count == 2 else { return }
        let guion = """
        on run argv
            set ruta to item 1 of argv
            set rutaB to item 2 of argv
            set hoja to item 3 of argv
            set que to item 4 of argv
            tell application "Microsoft Excel"
                set wb to missing value
                repeat with i from 1 to (count workbooks)
                    if full name of workbook i is ruta or full name of workbook i is rutaB then set wb to workbook i
                end repeat
                if wb is missing value then return "sin libro"
                activate object wb
                set h to worksheet hoja of wb
                activate object h
                try
                    select (range que of h)
                on error
                    set AppleScript's text item delimiters to ";"
                    set trozos to text items of que
                    set AppleScript's text item delimiters to ","
                    set otra to trozos as text
                    set AppleScript's text item delimiters to ""
                    select (range otra of h)
                end try
                activate
                return "ok"
            end tell
        end run
        """
        Task {
            let r = await osascript(guion, [ruta.path, Taller.copiaB(ruta).path, partes[0],
                                            partes[1].replacingOccurrences(of: " ", with: ";")], espera: 15)
            if !r.ok || r.texto == "sin libro" {
                aviso = Aviso(titulo: "No se puede enseñar en Excel",
                              texto: r.texto == "sin libro" ? "La copia de trabajo no está abierta en Excel: pulsa «Colocar Excel»."
                                                           : "Excel no ha podido seleccionarlo (\(r.texto)).")
            }
        }
    }

    // MARK: Terminar

    /// Compara la copia de trabajo (lo guardado: la más reciente de las dos) con el Excel del autor: textos y
    /// cifras, no la colocación. Avisa de lo que falta y de lo que ha cambiado. No crea versión.
    /// Comparación con el original del autor: en la tarjeta «Terminar» solo lo que sale de comparar (los avisos de
    /// los pasos ya están en su versión). Después, en Excel, la copia de trabajo encima del original, en el mismo
    /// sitio y con el mismo zoom, para pasar de uno a otro (petición del usuario, 2026-11-27: antes lo hacía «Guardar
    /// como EXCEL»). La hace sola la app al terminar el paso 5.
    func compararConOriginal(_ id: UUID, _ trabajo: URL) async -> Bool {
        guard let r = await llamarMotor(["comparar", trabajo.path], registro: id) else { return false }
        comparacion = r.comparacion ?? []
        if let c = r.comparado, let o = r.original {
            anotar(id, "Comparación: «\(URL(fileURLWithPath: c).lastPathComponent)» frente a «\(URL(fileURLWithPath: o).lastPathComponent)»")
        }
        let avisos = comparacion.filter { $0.hasPrefix("Aviso") }.count
        anotar(id, (avisos > 0 ? "⚠ \(avisos) aviso\(avisos == 1 ? "" : "s") de la comparación" : "✓ Comparación sin avisos")
                   + " → ver «Comparación con el original», en la tarjeta «Terminar»")
        if excel, let o = r.original {
            let original = URL(fileURLWithPath: o)
            // La copia de trabajo que está abierta en Excel (son dos con la misma versión: la normal y la « (2)»)
            let abierta = await osascript(Taller.guionCualAbierta, [trabajo.path, Taller.copiaB(trabajo).path], espera: 10)
            let copia = abierta.texto == "2" ? Taller.copiaB(trabajo) : trabajo
            let hecho = await abrirParaComparar(copia, original)
            // Apuntado para cerrarlo al reiniciar o al cerrar el trabajo (se quedaba abierto; usuario, 2026-12-03)
            if hecho, !abiertosParaComparar.contains(original) { abiertosParaComparar.append(original) }
            anotar(id, hecho ? "En Excel: la copia de trabajo encima del original del autor (\(original.lastPathComponent)), en el mismo sitio y con el mismo zoom"
                             : "⚠ No he podido poner en Excel la copia de trabajo encima del original")
        }
        return true
    }

    private static let guionCualAbierta = """
    on run argv
        if application "Microsoft Excel" is not running then return "0"
        tell application "Microsoft Excel"
            repeat with i from 1 to (count workbooks)
                set n to full name of workbook i
                if n is item 1 of argv then return "1"
                if n is item 2 of argv then return "2"
            end repeat
        end tell
        return "0"
    end run
    """

    /// Nombre que tendrá el resultado: el del original con «ORIGINALES»/«ORIGINAL» cambiado por «EXCEL», o con
    /// « EXCEL» al final (si ya existe, el motor le pone « (2)»…). Como en Cuadros Excel BdE (petición del usuario,
    /// 2026-11-25; antes «TERMINADO»)
    var nombreTerminado: String {
        guard let trabajo else { return "" }
        var base = trabajo.deletingPathExtension().lastPathComponent
        if base.hasSuffix(" maquetado") { base = String(base.dropLast(" maquetado".count)) }
        if base.range(of: #"\bORIGINALES\b"#, options: .regularExpression) != nil {
            base = base.replacingOccurrences(of: #"\bORIGINALES\b"#, with: "EXCEL", options: .regularExpression)
        } else if base.range(of: #"\bORIGINAL\b"#, options: .regularExpression) != nil {
            base = base.replacingOccurrences(of: #"\bORIGINAL\b"#, with: "EXCEL", options: .regularExpression)
        } else if base.range(of: #"(\b|_)EXCEL$"#, options: .regularExpression) == nil {
            base += "_EXCEL"
        }
        return base + ".xlsx"
    }

    private static let guionGuardar = """
    on run argv
        tell application "Microsoft Excel"
            repeat with i from 1 to (count workbooks)
                set n to full name of workbook i
                if n is item 1 of argv or n is item 2 of argv then
                    save workbook i
                    return "ok"
                end if
            end repeat
        end tell
        return "sin libro"
    end run
    """

    private static let guionGuardado = """
    on run argv
        if application "Microsoft Excel" is not running then return "sin libro"
        tell application "Microsoft Excel"
            repeat with i from 1 to (count workbooks)
                set n to full name of workbook i
                if n is item 1 of argv or n is item 2 of argv then
                    if saved of workbook i then return "guardado"
                    return "sin guardar"
                end if
            end repeat
        end tell
        return "sin libro"
    end run
    """

    /// Guarda el resultado como «… EXCEL.xlsx» junto al original y borra lo generado (las dos copias de
    /// trabajo y la carpeta de pasos con todas las versiones). Antes: que no haya cambios sin guardar en Excel
    /// y confirmación.
    func terminar() {
        guard let trabajo, enCurso == nil, avisosSinRevisar == 0 else { return }
        Task {
            await self.reponerReticula(trabajo)
            let estado = await osascript(Taller.guionGuardado, [trabajo.path, Taller.copiaB(trabajo).path], espera: 10)
            self.guardadoAntes = false
            if estado.texto.contains("sin guardar") {
                // Los cambios hechos a mano en Excel se guardan solos, sin pasar por ⌘S (petición del usuario,
                // 2026-11-26; en Cuadros Excel BdE se ofrece con un botón)
                let guardado = await osascript(Taller.guionGuardar, [trabajo.path, Taller.copiaB(trabajo).path], espera: 30)
                guard guardado.texto.contains("ok") else {
                    self.aviso = Aviso(titulo: "No he podido guardar el libro en Excel",
                                       texto: "Guárdalo en Excel (⌘S) y vuelve a pulsar «Guardar como EXCEL». (\(guardado.texto))")
                    return
                }
                self.guardadoAntes = true
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
            // Aviso si no se han dado todos los pasos (petición del usuario, 2026-11-26: el 1.4 se guardó en la versión
            // de «Ejes» y las series quedaron sin su formato)
            let faltan = self.pasosQueFaltan
            if !faltan.isEmpty {
                self.pregunta = Pregunta(titulo: "No se han dado todos los pasos",
                                         texto: "Falta" + (faltan.count > 1 ? "n" : "") + ": " + faltan.map { "«\($0)»" }.joined(separator: ", ") + ". Se guardaría la versión \(self.actual) tal como está.",
                                         boton: "Guardar igualmente") {
                    Task {
                        try? await Task.sleep(nanoseconds: 300_000_000)
                        self.confirmarGuardar(trabajo)
                    }
                }
                return
            }
            if let m = self.modelo, !self.igualado {
                self.pregunta = Pregunta(titulo: "Falta «Igualar al modelo»",
                                         texto: "Este gráfico tiene modelo («\(m)») y no se ha igualado. Si guardas así, puede no quedar igual que el mismo gráfico de los otros países.",
                                         boton: "Guardar igualmente") {
                    Task {
                        try? await Task.sleep(nanoseconds: 300_000_000)
                        self.confirmarGuardar(trabajo)
                    }
                }
                return
            }
            self.confirmarGuardar(trabajo)
        }
    }

    /// Se han guardado solos, antes de «Guardar como EXCEL», cambios hechos a mano en Excel (para anotarlo)
    private var guardadoAntes = false

    /// Avisos del paso con ese título en las versiones hasta la elegida (la última vez que se hizo)
    func avisos(de titulo: String) -> [String] {
        (pasos.last { $0.titulo == titulo && $0.n <= actual }?.detalle ?? []).filter { $0.hasPrefix("Aviso") && !avisosOK.contains($0) }
    }

    /// Todos los avisos de las versiones hasta la elegida, con su paso: lo que queda por revisar
    var avisosPendientes: [(paso: String, linea: String)] {
        todosLosAvisos.filter { !avisosOK.contains($0.linea) }
    }
    var avisosRevisados: [(paso: String, linea: String)] {
        todosLosAvisos.filter { avisosOK.contains($0.linea) }
    }
    /// Avisos en rojo sin marcar como revisados (versiones y comparación): mientras haya, no se guarda el EXCEL
    /// (petición del usuario, 2026-12-16)
    var avisosSinRevisar: Int {
        avisosPendientes.count + comparacion.filter { $0.hasPrefix("Aviso") && !avisosOK.contains($0) }.count
    }
    var todosLosAvisos: [(paso: String, linea: String)] {
        pasos.filter { $0.n >= 1 && $0.n <= actual }.flatMap { p in
            p.detalle.filter { $0.hasPrefix("Aviso") }.map { (paso: "\(p.n). \(p.titulo)", linea: $0) }
        }
    }

    /// Una línea de resumen para la actividad (el detalle está en «Cambios de la versión»; petición del usuario,
    /// 2026-11-26: verlo dos veces despistaba). Con marca para saltar a esa versión.
    func resumen(_ detalle: [String], version n: Int) -> String {
        let avisos = detalle.filter { $0.hasPrefix("Aviso") }.count
        let cambios = detalle.count - avisos
        return (avisos > 0 ? "⚠ " : "✓ ") + "\(cambios) cambio\(cambios == 1 ? "" : "s")"
            + (avisos > 0 ? " · \(avisos) aviso\(avisos == 1 ? "" : "s")" : " · sin avisos")
            + " → ver «Cambios de la versión \(n)» ⟦version:\(n)⟧"
    }

    /// Los pasos de maquetación que no están en las versiones hasta la elegida (la que se guardaría)
    var pasosQueFaltan: [String] {
        let hechos = Set(pasos.filter { $0.n <= actual }.map(\.titulo))
        return pasosMaquetacion.filter { p in
            // El paso 1 de antes eran dos: «Retícula y pastilla» y «Textos»
            !(hechos.contains(p.titulo) || (p.id == 1 && hechos.contains("Textos")))
        }.map(\.titulo)
    }

    private func confirmarGuardar(_ trabajo: URL) {
        self.pregunta = Pregunta(titulo: "¿Guardar como EXCEL?",
                                 texto: "Se guarda «\(self.nombreTerminado)» junto al original (si ya existe, no se pisa: se añade « (2)»). Se borran la copia de trabajo, su copia « (2)» y la carpeta «(pasos)» con todas las versiones. El original del autor no se toca. No se puede deshacer.",
                                 boton: "Guardar y borrar") {
            self.tarea("Guardar como EXCEL") { id in
                if self.guardadoAntes { self.anotar(id, "Cambios hechos a mano en Excel: guardados antes de seguir") }
                await self.cerrarEnExcel(trabajo)
                guard let r = await self.llamarMotor(["terminar", trabajo.path], registro: id),
                      let hecho = r.terminado else { return false }
                let url = URL(fileURLWithPath: hecho)
                self.anotar(id, "Guardado: \(url.lastPathComponent)")
                self.terminado = url
                self.aiGenerado = nil
                // El original del autor que abrió la comparación, también fuera de Excel (sin guardar: no se toca)
                if let o = r.original, await self.cerrarOriginal(URL(fileURLWithPath: o)) {
                    self.anotar(id, "Cerrado en Excel el original del autor: \(URL(fileURLWithPath: o).lastPathComponent)")
                }
                await self.cerrarAbiertosParaComparar(id)
                (r.borrados ?? []).forEach { self.anotar(id, "Borrado: \($0)") }
                self.trabajo = nil
                self.latam = nil
                self.modelo = nil
                self.traduccion = nil
                self.pasos = []
                self.actual = 0
                self.comparacion = []
                // Ya no se abre en Excel: los dos libros se superponen al comparar, al terminar el paso 5
                // (petición del usuario, 2026-11-27)
                return true
            }
        }
    }

    /// Tras cada cambio, la copia de trabajo recargada en Excel, a la derecha de la app y encuadrada en el gráfico.
    /// Las copias de trabajo son dos, «X maquetado.xlsx» y «X maquetado (2).xlsx», con la misma versión: al
    /// cambiar de versión, Excel abre la que no está abierta antes de cerrar la otra, y su ventana no desaparece
    /// (Excel no puede abrir dos veces el mismo archivo ni dos libros que se llamen igual).
    /// La posición y el tamaño de la ventana guardados en el libro (workbookView de xl/workbook.xml, en
    /// veinteavos de punto) pasan a ser `sitio` = {izquierda, arriba, derecha, abajo}.
    /// Abre (como desde el Finder) el EXCEL y, si hay, el original del autor, los dos en el sitio de la copia de
    /// trabajo, en la hoja del gráfico desde A1: el EXCEL fija el zoom que encuadra la retícula, el original toma
    /// ese mismo zoom y el EXCEL vuelve delante. El original no se toca: se coloca ya abierto.
    private func abrirParaComparar(_ resultado: URL, _ original: URL?) async -> Bool {
        let sitio = await colocarVentanas()
        let medidas = [Int(reticula.ancho * 1.04), Int(reticula.alto * 1.04)]
        let guion = Taller.guionHojaGrafico + """

        on colocar(rutaLibro, sitio, anchoRet, altoRet, zFijo, nombreHoja, numeroHoja)
            do shell script "open -a 'Microsoft Excel' " & quoted form of rutaLibro
            set nombreLibro to do shell script "basename " & quoted form of rutaLibro
            tell application "Microsoft Excel"
                activate
                set wb to missing value
                repeat 300 times
                    try
                        repeat with i from 1 to (count workbooks)
                            if full name of workbook i is rutaLibro or name of workbook i is nombreLibro then set wb to workbook i
                        end repeat
                    end try
                    if wb is not missing value then exit repeat
                    delay 0.1
                end repeat
                if wb is missing value then return 0
                activate object wb
                -- La hoja del gráfico (la del motor; «Gráfico» o, si el autor la llamó de otra forma, «G1», la primera
                -- con gráficos)
                set hojaG to my hojaDelGrafico(wb, nombreHoja, numeroHoja)
                if hojaG is not missing value then activate object hojaG
                set w to active window
                -- Siempre en vista «Normal» (petición del usuario, 2026-12-02)
                try
                    set view of w to normal view
                end try
                set z to zFijo
                if sitio is not {} then
                    try
                        set bounds of w to sitio
                    end try
                    if z is 0 then
                        set zoom of w to 100
                        set f to (width of visible range of w) / anchoRet
                        if (height of visible range of w) / altoRet < f then set f to (height of visible range of w) / altoRet
                        set z to round (100 * f) rounding down
                        if z > 400 then set z to 400
                        if z < 10 then set z to 10
                    end if
                    set zoom of w to z
                end if
                try
                    set scroll row of w to 1
                    set scroll column of w to 1
                    select range "A1" of active sheet
                end try
                return z
            end tell
        end colocar

        on run argv
            set sitio to {}
            set anchoRet to 0
            set altoRet to 0
            if (item 3 of argv) is not "" then
                set sitio to {(item 3 of argv) as integer, (item 4 of argv) as integer, (item 5 of argv) as integer, (item 6 of argv) as integer}
                set anchoRet to (item 7 of argv) as integer
                set altoRet to (item 8 of argv) as integer
            end if
            set z to my colocar(item 1 of argv, sitio, anchoRet, altoRet, 0, item 9 of argv, item 10 of argv)
            if (item 2 of argv) is not "" then
                my colocar(item 2 of argv, sitio, anchoRet, altoRet, z, item 9 of argv, item 10 of argv)
                my colocar(item 1 of argv, sitio, anchoRet, altoRet, z, item 9 of argv, item 10 of argv)
            end if
            return z
        end run
        """
        if sitio.count == 4 { await Taller.fijarVentana(resultado, sitio) }
        let vinculos = AXIsProcessTrusted() ? Task.detached { await noActualizarVinculos() } : nil
        let argumentos = [resultado.path, original?.path ?? ""]
            + (sitio.count == 4 ? (sitio + medidas).map(String.init) : ["", "", "", "", "", ""]) + [hojaGrafico, numeroHoja]
        let r = await osascript(guion, argumentos, espera: 120)
        try? await Task.sleep(nanoseconds: 500_000_000)
        vinculos?.cancel()
        if organizadorVisual && sitio.count == 4 { _ = await juntarConExcel(sitio) }
        return r.ok
    }

    static func fijarVentana(_ archivo: URL, _ sitio: [Int]) async {
        guard sitio.count == 4 else { return }
        let lectura = await ejecutar("/usr/bin/unzip", ["-p", archivo.path, "xl/workbook.xml"], espera: 10)
        guard lectura.texto.contains("<workbookView") else { return }
        let valores = ["xWindow": sitio[0] * 20, "yWindow": sitio[1] * 20,
                       "windowWidth": (sitio[2] - sitio[0]) * 20, "windowHeight": (sitio[3] - sitio[1]) * 20]
        var xml = lectura.texto
        guard let vista = xml.range(of: #"<workbookView\b[^>]*>"#, options: .regularExpression) else { return }
        var etiqueta = String(xml[vista])
        for (nombre, valor) in valores {
            if let r = etiqueta.range(of: #"\b\#(nombre)="[^"]*""#, options: .regularExpression) {
                etiqueta.replaceSubrange(r, with: "\(nombre)=\"\(valor)\"")
            } else {
                etiqueta = etiqueta.replacingOccurrences(of: "<workbookView", with: "<workbookView \(nombre)=\"\(valor)\"")
            }
        }
        xml.replaceSubrange(vista, with: etiqueta)
        let carpeta = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: carpeta.appendingPathComponent("xl"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: carpeta) }
        guard (try? xml.write(to: carpeta.appendingPathComponent("xl/workbook.xml"), atomically: true, encoding: .utf8)) != nil else { return }
        _ = await ejecutar("/usr/bin/zip", ["-q", archivo.path, "xl/workbook.xml"], espera: 10, carpeta: carpeta)
    }

    static func copiaB(_ ruta: URL) -> URL {
        ruta.deletingLastPathComponent().appendingPathComponent(ruta.deletingPathExtension().lastPathComponent + " (2).xlsx")
    }

    private func mostrar(_ id: UUID) async -> Bool {
        await mostrarEnExcel(id, recargar: true)
    }

    /// Pone la app a la izquierda de la pantalla y devuelve el sitio de Excel, a la derecha, como
    /// {izquierda, arriba, derecha, abajo} en coordenadas de AppleScript (origen arriba a la izquierda).
    /// Excel empieza donde acaba de verdad la ventana de la app: con el Organizador visual, macOS la aparta a la
    /// derecha para dejar sitio a la tira, y con el sitio pedido Excel la tapaba.
    private func colocarVentanas() async -> [Int] {
        let ventana = NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) }
        guard let pantalla = ventana?.screen ?? NSScreen.main, let principal = NSScreen.screens.first else { return [] }
        let zona = pantalla.visibleFrame
        // Más ancha que en «Gráficos Excel BdE» (Excel, lo mismo más estrecho): con la barra lateral de Illustrator
        // y Drive (petición del usuario, 2026-12-16)
        let anchoApp = min(max(1100, zona.width * 0.48), zona.width - 600)
        let marco = NSRect(x: zona.minX, y: zona.minY, width: anchoApp, height: zona.height)
        // Solo si cambia el tamaño: el desplazamiento del Organizador visual se respeta (si no, se recolocaría siempre)
        if let ventana, abs(ventana.frame.width - marco.width) > 1 || abs(ventana.frame.height - marco.height) > 1 {
            ventana.setFrame(marco, display: true)
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        let izquierda = max(ventana?.frame.maxX ?? zona.minX + anchoApp, zona.minX + anchoApp)
        let alto = principal.frame.maxY
        return [Int(izquierda.rounded(.up)), Int(alto - zona.maxY), Int(zona.maxX), Int(alto - zona.minY)]
    }

    /// Excel enseña siempre la copia de trabajo, en una sola ventana: tras cada cambio (`recargar`) se cierra sin
    /// guardar y se vuelve a abrir en el mismo sitio, como un deshacer o rehacer. Sin actualizar vínculos, en la
    /// hoja «Gráfico», a la derecha de la app y con el zoom justo para ver la retícula entera desde A1. Siempre el
    /// mismo archivo: Excel (aislado) pide permiso por archivo, y con archivos nuevos en cada paso lo pedía cada vez
    /// con una ventana «Abrir» que el Organizador visual escondía. Sin `recargar` solo coloca y encuadra.
    private func mostrarEnExcel(_ id: UUID, recargar: Bool) async -> Bool {
        guard let paso = pasoActual, let ruta = trabajo else { return false }
        // La segunda copia, con la misma versión: es la que se abre si la primera está abierta
        if recargar { try? Data(contentsOf: ruta).write(to: Taller.copiaB(ruta)); reticulaOculta = false }
        let sitio = await colocarVentanas()
        guard sitio.count == 4 else { return false }
        if !recargar { zoomExcel = nil }
        let zoom = zoomExcel.flatMap { $0.sitio == sitio ? $0.zoom : nil } ?? 0
        // Un 4 % de margen alrededor de la retícula
        let medidas = [Int(reticula.ancho * 1.04), Int(reticula.alto * 1.04)]
        // Excel abre cada libro donde dice el propio archivo: se escribe ahí el sitio, y la ventana nace colocada
        // (si no, asomaba un momento encima de la app antes de ir a su sitio)
        if recargar {
            for archivo in [ruta, Taller.copiaB(ruta)] { await Taller.fijarVentana(archivo, sitio) }
        }
        let guion = Taller.guionHojaGrafico + """

        -- Se abre como desde el Finder («open»): así macOS da a Excel permiso para ese archivo y no pregunta.
        -- Con «open workbook» Excel solo recibe la ruta y pide «Conceder acceso» por cada archivo nuevo.
        on abrirLibro(rutaLibro, comoFinder)
            if not comoFinder then
                tell application "Microsoft Excel" to return open workbook workbook file name rutaLibro update links do not update links
            end if
            do shell script "open -g -a 'Microsoft Excel' " & quoted form of rutaLibro
            set nombreLibro to do shell script "basename " & quoted form of rutaLibro
            tell application "Microsoft Excel"
                repeat 600 times
                    try
                        repeat with i from 1 to (count workbooks)
                            if full name of workbook i is rutaLibro or name of workbook i is nombreLibro then return workbook i
                        end repeat
                    end try
                    delay 0.1
                end repeat
                -- Si no llega (otro nombre de la ruta), como antes
                return open workbook workbook file name rutaLibro update links do not update links
            end tell
        end abrirLibro

        on run argv
            set ruta to item 1 of argv
            set sitio to {(item 2 of argv) as integer, (item 3 of argv) as integer, (item 4 of argv) as integer, (item 5 of argv) as integer}
            set anchoRet to (item 6 of argv) as integer
            set altoRet to (item 7 of argv) as integer
            set z to (item 8 of argv) as integer
            set recargar to (item 9 of argv) is "si"
            set arrancar to (item 10 of argv) is "si"
            set rutaB to item 11 of argv
            set organizador to (item 12 of argv) is "si"
            set comoFinder to (item 13 of argv) is "si"
            set nombreHoja to item 14 of argv
            set numeroHoja to item 15 of argv
            tell application "Microsoft Excel"
                -- Recién arrancado en segundo plano, Excel no enseña sus ventanas hasta que se le activa
                if arrancar then activate
                -- La copia que está abierta (una de las dos que se alternan)
                set viejo to missing value
                -- Por número: «repeat with … in every workbook» da error de parámetros
                repeat with i from 1 to (count workbooks)
                    set nombre to full name of workbook i
                    if nombre is ruta or nombre is rutaB then set viejo to workbook i
                end repeat
                if recargar then
                    -- Se abre la otra copia (ya con la versión elegida) y, colocada, se cierra la vieja: así siempre
                    -- hay una ventana de Excel a la vista. Con el Organizador visual, Excel delante: la ventana nueva
                    -- nace en el grupo de la app y no en uno aparte
                    set nueva to ruta
                    if viejo is not missing value then
                        if full name of viejo is ruta then set nueva to rutaB
                        if organizador then activate
                    end if
                    set wb to my abrirLibro(nueva, comoFinder)
                else if viejo is missing value then
                    set wb to my abrirLibro(ruta, comoFinder)
                else
                    set wb to viejo
                    activate object wb
                end if
                -- La hoja del gráfico (la del motor; «Gráfico» o, si el autor la llamó de otra forma, «G1», la primera
                -- con gráficos)
                set hojaG to my hojaDelGrafico(wb, nombreHoja, numeroHoja)
                if hojaG is not missing value then activate object hojaG
                set w to active window
                -- Siempre en vista «Normal» (petición del usuario, 2026-12-02)
                try
                    set view of w to normal view
                end try
                try
                    set bounds of w to sitio
                end try
                if z is 0 then
                    set zoom of w to 100
                    set f to (width of visible range of w) / anchoRet
                    if (height of visible range of w) / altoRet < f then set f to (height of visible range of w) / altoRet
                    set z to round (100 * f) rounding down
                    if z > 400 then set z to 400
                    if z < 10 then set z to 10
                end if
                set zoom of w to z
                set scroll row of w to 1
                set scroll column of w to 1
                select range "A1" of active sheet
                if recargar and viejo is not missing value then close viejo saving no
                return z
            end tell
        end run
        """
        // Si Excel tarda, casi seguro que pide permiso para la carpeta con su ventana «Abrir» (que el Organizador
        // visual esconde): se trae Excel delante para verla.
        let vigilante = Task { @MainActor in
            do { try await Task.sleep(nanoseconds: 2_500_000_000) } catch { return }
            NSRunningApplication.runningApplications(withBundleIdentifier: idExcel).first?.activate()
            anotar(id, AXIsProcessTrusted()
                   ? "Excel tarda: si muestra alguna ventana, mírala en Excel."
                   : "Excel tarda: si muestra una ventana «Abrir», pide permiso para «\(ruta.lastPathComponent)». Pulsa «Conceder acceso». Para que no lo pida más, da permiso a «Gráficos Excel BdE» en Ajustes del Sistema → Privacidad y seguridad → Accesibilidad.")
        }
        let arrancar = NSRunningApplication.runningApplications(withBundleIdentifier: idExcel).isEmpty
        // Excel delante antes de abrir la otra copia solo si su ventana ya está con la app (en su grupo): así la
        // nueva nace ahí. Si está en otro grupo, se abre sin más y luego se junta
        let excelConLaApp = organizadorVisual && excelSeVe()
        // Con Accesibilidad, el libro se abre como desde el Finder (sin «Conceder acceso») y la app pulsa sola
        // «No actualizar» en el aviso de vínculos externos que Excel saca entonces (nunca se actualizan)
        let comoFinder = AXIsProcessTrusted()
        let vinculos = comoFinder ? Task.detached { await noActualizarVinculos() } : nil
        let r = await osascript(guion, [ruta.path] + (sitio + medidas + [zoom]).map(String.init)
                                + [recargar ? "si" : "no", arrancar ? "si" : "no", Taller.copiaB(ruta).path, excelConLaApp ? "si" : "no",
                                   comoFinder ? "si" : "no", hojaGrafico, numeroHoja],
                                espera: 120)
        vinculos?.cancel()
        vigilante.cancel()
        // La app vuelve delante para seguir con ⌘← y ⌘→, y con el Organizador visual se trae a su grupo la ventana
        // de Excel (que Excel crea en un grupo aparte, escondida en la tira de la izquierda)
        NSApp.activate(ignoringOtherApps: true)
        // Si se acaba de arrancar Excel, se deja terminar el cambio de grupo (mientras dura se ven las dos ventanas)
        if arrancar && organizadorVisual { try? await Task.sleep(nanoseconds: 1_000_000_000) }
        let juntas = organizadorVisual ? await juntarConExcel(sitio) : true
        if !juntas && !avisadoOrganizador {
            avisadoOrganizador = true
            anotar(id, "Organizador visual activado: para ver Excel junto a la app, da permiso a «Gráficos Excel BdE» en Ajustes del Sistema → Privacidad y seguridad → Accesibilidad. Mientras tanto, arrastra la ventana de Excel desde la tira de la izquierda hasta la app.")
        }
        guard r.ok else {
            anotar(id, "⚠ Excel no abrió la copia (\(r.texto)).")
            return false
        }
        if let z = Int(r.texto) {
            zoomExcel = (sitio, z)
            anotar(id, "En Excel: versión \(paso.n) · hoja del gráfico al \(z) %")
        } else {
            anotar(id, "En Excel: versión \(paso.n)")
        }
        return true
    }
    private var avisadoOrganizador = false

    /// Con el Organizador visual, mete en el grupo de la app la última ventana de Excel (la copia recién abierta),
    /// como si se arrastrara desde la tira de la izquierda: la acción «AXAddToStage» de su miniatura. Necesita el
    /// permiso de Accesibilidad (se pide la primera vez). Si la ventana ya está en el grupo, no hay miniatura.
    private func juntarConExcel(_ sitio: [Int]) async -> Bool {
        let opciones = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(opciones),
              let excel = NSRunningApplication.runningApplications(withBundleIdentifier: idExcel).first,
              let organizador = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first
        else { return false }
        // De las ventanas de Excel, la más nueva que esté en la tira (miniatura) o a la vista: Excel tiene además
        // ventanas internas (al arrancar, una de 500 × 500 más nueva que la del libro) que no están en ninguna.
        // Con Excel recién arrancado, su miniatura tarda en aparecer: se espera hasta 3 s.
        let tira = AXUIElementCreateApplication(organizador.processIdentifier)
        for _ in 0..<30 {
            let ventanas = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? [])
                .filter { ($0[kCGWindowOwnerPID as String] as? pid_t) == excel.processIdentifier && ($0[kCGWindowLayer as String] as? Int) == 0 }
                .compactMap { $0[kCGWindowNumber as String] as? Int }.sorted(by: >)
            let propia = NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) }?.windowNumber ?? 0
            for ventana in ventanas {
                if let miniatura = buscarMiniatura(de: ventana, en: tira) {
                    let ok = AXUIElementPerformAction(miniatura, "AXAddToStage" as CFString) == .success
                    // Al meterla en el grupo, el Organizador visual la coloca a su manera: se vuelve a poner en su sitio
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    await recolocarExcel(sitio)
                    NSApp.activate(ignoringOtherApps: true)
                    return ok
                }
                // Ya están juntas si se ven a la vez y siguen viéndose al acabar la animación (durante el cambio de
                // grupo se ven un momento las dos aunque estén en grupos distintos)
                if seVe(ventana) && seVe(propia) {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    if seVe(ventana) && seVe(propia) { return true }
                }
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return true
    }

    /// La ventana de Excel otra vez en su sitio, a la derecha de la app.
    private func recolocarExcel(_ sitio: [Int]) async {
        let guion = """
        on run argv
            tell application "Microsoft Excel"
                try
                    set bounds of active window to {(item 1 of argv) as integer, (item 2 of argv) as integer, (item 3 of argv) as integer, (item 4 of argv) as integer}
                end try
            end tell
        end run
        """
        _ = await osascript(guion, sitio.map(String.init), espera: 10)
    }

    /// ¿Hay alguna ventana de Excel en pantalla a su tamaño?
    private func excelSeVe() -> Bool {
        guard let excel = NSRunningApplication.runningApplications(withBundleIdentifier: idExcel).first else { return false }
        return (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).contains {
            ($0[kCGWindowOwnerPID as String] as? pid_t) == excel.processIdentifier && ($0[kCGWindowLayer as String] as? Int) == 0
                && ((($0[kCGWindowBounds as String] as? [String: Any])?["Width"] as? Double) ?? 0) > 300
        }
    }

    /// ¿La ventana `numero` está en pantalla a su tamaño (no como miniatura de la tira)?
    private func seVe(_ numero: Int) -> Bool {
        let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(numero)) as? [[String: Any]] ?? []
        guard let v = info.first, (v[kCGWindowIsOnscreen as String] as? Bool) == true,
              let caja = v[kCGWindowBounds as String] as? [String: Any], let ancho = caja["Width"] as? Double else { return false }
        return ancho > 300
    }

    /// La miniatura de la tira del Organizador visual que contiene la ventana `numero` (atributo «AXWindowsIDs»).
    private func buscarMiniatura(de numero: Int, en elemento: AXUIElement, nivel: Int = 0) -> AXUIElement? {
        var valor: CFTypeRef?
        if AXUIElementCopyAttributeValue(elemento, "AXWindowsIDs" as CFString, &valor) == .success,
           let ids = valor as? [NSNumber], ids.contains(where: { $0.intValue == numero }) {
            return elemento
        }
        guard nivel < 4, AXUIElementCopyAttributeValue(elemento, kAXChildrenAttribute as CFString, &valor) == .success,
              let hijos = valor as? [AXUIElement] else { return nil }
        for hijo in hijos {
            if let encontrado = buscarMiniatura(de: numero, en: hijo, nivel: nivel + 1) { return encontrado }
        }
        return nil
    }

    /// Cierra en Excel (sin guardar) la copia de trabajo y lo que tenga abierto de su carpeta de pasos.
    private func cerrarEnExcel(_ trabajo: URL) async {
        guard excel else { return }
        let carpeta = trabajo.deletingPathExtension().path + " (pasos)/"
        let guion = """
        on run argv
            tell application "Microsoft Excel"
                repeat with i from (count workbooks) to 1 by -1
                    set ruta to full name of workbook i
                    if ruta is item 1 of argv or ruta is item 3 of argv or ruta starts with item 2 of argv then close workbook i saving no
                end repeat
            end tell
        end run
        """
        _ = await osascript(guion, [trabajo.path, carpeta, Taller.copiaB(trabajo).path], espera: 20)
    }

    /// Cierra en Excel el original del autor (lo abre la comparación para superponerlo), sin guardar. Cierto si estaba.
    /// Cierra en Excel los libros abiertos solo para comparar, si no tienen cambios sin guardar (si los tienen, se
    /// quedan abiertos y se avisa: pueden ser retoques tuyos)
    private func cerrarAbiertosParaComparar(_ id: UUID) async {
        let guion = """
        on run argv
            if application "Microsoft Excel" is not running then return "no"
            tell application "Microsoft Excel"
                repeat with i from (count workbooks) to 1 by -1
                    if full name of workbook i is item 1 of argv then
                        if saved of workbook i is false then return "cambios"
                        close workbook i saving no
                        return "si"
                    end if
                end repeat
            end tell
            return "no"
        end run
        """
        for libro in abiertosParaComparar {
            let r = await osascript(guion, [libro.path], espera: 20).texto
            if r == "si" { anotar(id, "Cerrado en Excel: \(libro.lastPathComponent)") }
            if r == "cambios" { anotar(id, "⚠ No cierro \(libro.lastPathComponent): tiene cambios sin guardar en Excel") }
        }
        abiertosParaComparar = []
    }

    private func cerrarOriginal(_ original: URL) async -> Bool {
        guard excel else { return false }
        let guion = """
        on run argv
            if application "Microsoft Excel" is not running then return "no"
            tell application "Microsoft Excel"
                repeat with i from (count workbooks) to 1 by -1
                    if full name of workbook i is item 1 of argv then
                        close workbook i saving no
                        return "si"
                    end if
                end repeat
            end tell
            return "no"
        end run
        """
        return await osascript(guion, [original.path], espera: 20).texto == "si"
    }

    func verEnExcel() {
        tarea("Ver en Excel") { id in await self.mostrarEnExcel(id, recargar: false) }
    }

    func colocarExcel() {
        tarea("Colocar Excel") { id in await self.mostrarEnExcel(id, recargar: false) }
    }

    /// Líneas guía activadas a mano en Excel: Excel les pone su formato (negro, 0,75 pt) y no guarda otro para
    /// las desactivadas (los gráficos de los autores no tienen hoja de estilo), así que se les da el de la guía
    /// (pág. 16: blanco matiz 5, 0,5 pt) en el libro abierto. Solo a las que no lo tienen ya. Devuelve
    /// «corregidas/activadas», o «sin libro».
    private static let guionLineasGuia = """
    on run argv
        set ruta to item 1 of argv
        tell application "Microsoft Excel"
            set wb to missing value
            repeat with i from 1 to (count workbooks)
                if full name of workbook i is ruta or full name of workbook i is item 2 of argv then set wb to workbook i
            end repeat
            if wb is missing value then return "sin libro"
            set hechas to 0
            set activas to 0
            repeat with h from 1 to (count worksheets of wb)
                set hoja to worksheet h of wb
                repeat with k from 1 to (count chart objects of hoja)
                    set c to chart of chart object k of hoja
                    repeat with n from 1 to (count series of c)
                        set s to series n of c
                        try
                            if has leader lines of s then
                                set activas to activas + 1
                                set lf to line format of chart format of leader lines of s
                                set w to weight of lf
                                if (w > 0.51 or w < 0.49) or (fore color of lf) is not {128, 128, 128} then
                                    set weight of lf to 0.5
                                    set fore color of lf to {128, 128, 128}
                                    set hechas to hechas + 1
                                end if
                            end if
                        end try
                    end repeat
                end repeat
            end repeat
            return (hechas as text) & "/" & (activas as text)
        end tell
    end run
    """

    /// Ocultar o mostrar la retícula (la forma «Retícula» de la hoja «Gráfico») en el libro abierto en Excel, solo para
    /// verlo (petición del usuario, 2026-12-09). No deja versión: al cambiar de versión Excel recarga y vuelve a verse
    @Published var reticulaOculta = false

    private static let guionReticula = Taller.guionHojaGrafico + """

    on run argv
        tell application "Microsoft Excel"
            set wb to missing value
            repeat with i from 1 to (count workbooks)
                if full name of workbook i is item 1 of argv or full name of workbook i is item 2 of argv then set wb to workbook i
            end repeat
            if wb is missing value then return "sin libro"
            -- (la hoja del gráfico no siempre se llama «Gráfico»: «Gráfico1» en el Rec_IA2025_3.3_G1)
            set r to missing value
            -- Primero en la hoja del gráfico (en un libro con varias, otra puede tener la suya)
            set hojaG to my hojaDelGrafico(wb, item 4 of argv, item 5 of argv)
            if hojaG is not missing value then
                try
                    set r to shape "Retícula" of hojaG
                end try
            end if
            if r is missing value then
                repeat with h from 1 to (count worksheets of wb)
                    try
                        set r to shape "Retícula" of worksheet h of wb
                        exit repeat
                    end try
                end repeat
            end if
            if r is missing value then return "sin retícula"
            -- Solo para verlo: el libro no queda «sin guardar» por esto (si no, la app lo tomaría por un cambio a mano)
            set g to saved of wb
            set visible of r to (item 3 of argv is "mostrar")
            set saved of wb to g
            return "ok"
        end tell
    end run
    """

    /// Antes de guardar lo hecho a mano en Excel (un paso, un retoque, Terminar): la retícula oculta vuelve a verse,
    /// para que no se guarde oculta
    func reponerReticula(_ ruta: URL) async {
        guard reticulaOculta else { return }
        _ = await osascript(Taller.guionReticula, [ruta.path, Taller.copiaB(ruta).path, "mostrar", hojaGrafico, numeroHoja], espera: 20)
        reticulaOculta = false
    }

    func alternarReticula() {
        guard let ruta = trabajo else { return }
        let ocultar = !reticulaOculta
        tarea(ocultar ? "Ocultar retícula" : "Mostrar retícula") { id in
            let r = await osascript(Taller.guionReticula, [ruta.path, Taller.copiaB(ruta).path, ocultar ? "ocultar" : "mostrar", self.hojaGrafico, self.numeroHoja], espera: 20)
            guard r.ok else {
                self.anotar(id, "⚠ Excel no respondió (\(r.texto)).")
                return false
            }
            switch r.texto {
            case "sin libro":
                self.anotar(id, "⚠ La copia de trabajo no está abierta en Excel: pulsa «Colocar Excel».")
                return false
            case "sin retícula":
                self.anotar(id, "⚠ No encuentro la retícula en el libro (se pone en el paso 1).")
                return false
            default:
                self.reticulaOculta = ocultar
                self.anotar(id, ocultar ? "Retícula oculta en Excel, solo para verlo: no guardes el libro (⌘S) así; «Mostrar retícula» o cambiar de versión la vuelve a poner."
                                        : "Retícula otra vez a la vista.")
                return true
            }
        }
    }

    func lineasGuia() {
        guard let ruta = trabajo else { return }
        tarea("Líneas guía") { id in
            let r = await osascript(Taller.guionLineasGuia, [ruta.path, Taller.copiaB(ruta).path], espera: 60)
            guard r.ok else {
                self.anotar(id, "⚠ Excel no respondió (\(r.texto)).")
                return false
            }
            if r.texto == "sin libro" {
                self.anotar(id, "⚠ La copia de trabajo no está abierta en Excel: pulsa «Colocar Excel».")
                return false
            }
            let partes = r.texto.split(separator: "/").map { Int($0) ?? 0 }
            let (hechas, activas) = (partes.first ?? 0, partes.count > 1 ? partes[1] : 0)
            if activas == 0 {
                self.anotar(id, "No hay líneas guía activadas en ningún gráfico.")
            } else {
                self.anotar(id, hechas == 0 ? "Las líneas guía ya tenían el formato de la guía."
                            : "Líneas guía de \(hechas) serie\(hechas == 1 ? "" : "s") en blanco matiz 5 y 0,5 pt (guía, pág. 16). "
                              + "Están en el Excel abierto: guarda el libro (⌘S) para conservarlas; cambiar de versión las descarta.")
            }
            return true
        }
    }

    /// Al volver a la app (desde Excel), se revisan solas las líneas guía del libro abierto: si alguna activada
    /// no tiene el formato de la guía, se corrige y se anota. Sin tareas en marcha y con espera corta.
    func revisarLineasGuia() {
        guard let ruta = trabajo, enCurso == nil, excel else { return }
        Task {
            let r = await osascript(Taller.guionLineasGuia, [ruta.path, Taller.copiaB(ruta).path], espera: 8)
            let hechas = r.ok ? Int(r.texto.split(separator: "/").first ?? "") ?? 0 : 0
            guard hechas > 0 else { return }
            self.tarea("Líneas guía (al volver a la app)") { id in
                self.anotar(id, "Líneas guía activadas en Excel corregidas solas: \(hechas) serie\(hechas == 1 ? "" : "s") "
                            + "en blanco matiz 5 y 0,5 pt (guía, pág. 16). Guarda el libro (⌘S) para conservarlas.")
                return true
            }
        }
    }

    // MARK: Publicaciones

    func nuevaPublicacion() {
        editando = Publicacion(id: "", nombre: "", color: "FFFFFF", tema: publicacionActual?.tema)
    }

    func guardar(_ p: Publicacion) {
        tarea(p.id.isEmpty ? "Nueva publicación: \(p.nombre)" : "Publicación: \(p.nombre)") { id in
            guard let datos = try? JSONEncoder().encode(p), let json = String(data: datos, encoding: .utf8),
                  let r = await self.llamarMotor(["guardar_publicacion", json], registro: id) else { return false }
            if let nueva = r.publicacion { self.publicacion = nueva }
            self.anotar(id, "Guardada: \(p.nombre) · color \(p.color) · tema \(p.tema ?? "sin tema")")
            return true
        }
    }

    func borrarPublicacion() {
        guard let p = publicacionActual else { return }
        pregunta = Pregunta(titulo: "Borrar «\(p.nombre)»", texto: "Se quita de la lista de publicaciones.", boton: "Borrar") {
            self.tarea("Borrar publicación: \(p.nombre)") { id in
                guard await self.llamarMotor(["borrar_publicacion", p.id], registro: id) != nil else { return false }
                self.publicacion = self.publicaciones.first?.id ?? ""
                return true
            }
        }
    }
}

// MARK: - Ventana general

struct Ventana: View {
    @ObservedObject var taller: Taller

    var body: some View {
        NavigationSplitView {
            BarraLateral(taller: taller)
                .navigationSplitViewColumnWidth(min: 250, ideal: 280, max: 340)
        } detail: {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        Cabecera(taller: taller)
                        HStack(alignment: .top, spacing: 14) {
                            TarjetaMaquetar(taller: taller)
                            TarjetaVersiones(taller: taller)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 14)
                        // Terminar a la derecha de Retoques (petición del usuario, 2026-12-04)
                        HStack(alignment: .top, spacing: 14) {
                            TarjetaRetoques(taller: taller)
                            TarjetaTerminar(taller: taller)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 14)
                    }
                }
                Divider()
                Consola(taller: taller)
                    .frame(height: 190)
            }
            .navigationTitle("")
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .alert(taller.aviso?.titulo ?? "", isPresented: Binding(get: { taller.aviso != nil }, set: { if !$0 { taller.aviso = nil } }),
               presenting: taller.aviso) { _ in
            Button("Aceptar") {}
        } message: { a in Text(a.texto) }
        .alert(taller.pregunta?.titulo ?? "", isPresented: Binding(get: { taller.pregunta != nil }, set: { if !$0 { taller.pregunta = nil } }),
               presenting: taller.pregunta) { p in
            Button(p.boton) { p.hacer() }
            Button("Cancelar", role: .cancel) {}
        } message: { p in Text(p.texto) }
        .sheet(item: $taller.editando) { p in
            HojaPublicacion(taller: taller, publicacion: p)
        }
        .onAppear {
            // Un .xlsx pasado al arrancar (open -a … --args <ruta>) se abre directamente
            if let ruta = CommandLine.arguments.dropFirst().first(where: { $0.lowercased().hasSuffix(".xlsx") }) {
                taller.abrir(URL(fileURLWithPath: ruta))
            }
        }
    }
}

// MARK: - Barra lateral

struct BarraLateral: View {
    @ObservedObject var taller: Taller
    @State private var soltando = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(LinearGradient(colors: [colorApp, colorVersiones], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "chart.bar.xaxis").foregroundStyle(.white).font(.system(size: 17, weight: .semibold))
                }
                .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Gráficos Excel BdE").font(.system(size: 15, weight: .bold))
                    Text("Del Excel del autor al gráfico").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 6)

            VStack(alignment: .leading, spacing: 8) {
                Rotulo("Publicación")
                HStack(spacing: 6) {
                    Picker("", selection: $taller.publicacion) {
                        ForEach(taller.publicaciones) { p in
                            Text(p.nombre).tag(p.id)
                        }
                    }
                    .labelsHidden()
                    .disabled(taller.publicaciones.isEmpty)
                    Menu {
                        Button("Nueva publicación…") { taller.nuevaPublicacion() }
                        Button("Editar publicación…") { taller.editando = taller.publicacionActual }
                            .disabled(taller.publicacionActual == nil)
                        Divider()
                        Button("Mostrar la lista en el Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([motor.appendingPathComponent("publicaciones.json")])
                        }
                        Divider()
                        Button("Borrar publicación…", role: .destructive) { taller.borrarPublicacion() }
                            .disabled(taller.publicacionActual == nil)
                    } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(taller.enCurso != nil)
                }
                if taller.publicaciones.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Aún no hay publicaciones").font(.system(size: 11, weight: .medium)).foregroundStyle(.orange)
                        Button { taller.nuevaPublicacion() } label: { Label("Nueva publicación…", systemImage: "plus") }
                            .controlSize(.small)
                            .disabled(taller.enCurso != nil)
                    }
                }
                if let p = taller.publicacionActual {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 4).fill(colorHex(p.color))
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.primary.opacity(0.15)))
                            .frame(width: 34, height: 18)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Pastilla #\(p.color)").font(.system(size: 11, weight: .medium))
                            Text("Tema: \(p.tema ?? "sin definir")").font(.system(size: 10.5))
                                .foregroundStyle(p.tema == nil ? Color.orange : Color.secondary)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Rotulo("Excel del autor")
                    Spacer()
                    HStack(spacing: 4) {
                        Circle().fill(taller.excel ? Color.green : Color.secondary.opacity(0.5)).frame(width: 7, height: 7)
                        Text(taller.excel ? "Excel abierto" : "Excel cerrado").font(.system(size: 10.5)).foregroundStyle(.secondary)
                    }
                }
                Button { taller.elegir() } label: {
                    VStack(spacing: 6) {
                        Image(systemName: soltando ? "arrow.down.doc.fill" : (taller.trabajo == nil ? "doc.badge.plus" : "tablecells"))
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(colorApp)
                        if taller.trabajo != nil, let t = taller.nombreAbierto {
                            Text(t).font(.system(size: 12, weight: .semibold)).multilineTextAlignment(.center)
                                .lineLimit(2).truncationMode(.middle)
                            Text("Clic o arrastra otro para cambiar").font(.system(size: 10.5)).foregroundStyle(.secondary)
                        } else {
                            Text("Elegir Excel…").font(.system(size: 12.5, weight: .semibold))
                            Text("Clic o arrastra aquí el Excel del autor").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 12).fill(colorApp.opacity(soltando ? 0.16 : 0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(colorApp.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(taller.enCurso != nil)
                .onDrop(of: [.fileURL], isTargeted: $soltando) { proveedores in
                    _ = proveedores.first?.loadObject(ofClass: URL.self) { url, _ in
                        if let url, url.pathExtension.lowercased() == "xlsx" { Task { @MainActor in taller.abrir(url) } }
                    }
                    return true
                }
                if !taller.recientes.isEmpty {
                    // Historial a la vista (petición del usuario, 2026-11-30): un clic abre el archivo
                    HStack {
                        Rotulo("Recientes")
                        Spacer()
                        Menu {
                            Button("Mostrar el último en el Finder") {
                                if let r = taller.recientes.first(where: { $0.existe }) {
                                    NSWorkspace.shared.activateFileViewerSelecting([r.url])
                                }
                            }
                            Button("Quitar los que ya no están") {
                                for r in taller.recientes where !r.existe { taller.quitarReciente(r) }
                            }
                            Button("Borrar el historial", role: .destructive) { taller.borrarRecientes() }
                        } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(taller.recientes) { r in
                                FilaReciente(reciente: r, abierto: taller.recienteAbierto == r.ruta,
                                             abrir: { taller.abrir(r.url) }, quitar: { taller.quitarReciente(r) })
                            }
                        }
                    }
                    .frame(maxHeight: 260)
                    .disabled(taller.enCurso != nil)
                    Text("● maquetación empezada").font(.system(size: 9.5)).foregroundStyle(.tertiary)
                }
                if let t = taller.trabajo {
                    HStack(spacing: 6) {
                        Button { taller.verEnExcel() } label: { Label("Abrir en Excel", systemImage: "arrow.up.forward.app") }
                            .disabled(taller.enCurso != nil)
                        Button { taller.descartar() } label: { Image(systemName: "xmark.circle") }
                            .help("Cerrar este Excel y empezar de nuevo (si no era el que querías): se borran la copia de trabajo y sus versiones; el original no se toca")
                            .disabled(taller.enCurso != nil)
                        Button { NSWorkspace.shared.activateFileViewerSelecting([t]) } label: { Image(systemName: "folder") }
                            .help("Mostrar en el Finder")
                    }
                    .controlSize(.small)
                }
            }

            // Maquetacion Excels BdE: del «_EXCEL» al .ai y a Google Drive, siempre a la vista (abajo del todo
            // quedaba escondido; petición del usuario, 2026-12-16)
            BloqueIllustrator(taller: taller)

            Spacer(minLength: 0)

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([motor])
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: taller.motorEncontrado ? "gearshape.2" : "exclamationmark.triangle.fill")
                        .foregroundStyle(taller.motorEncontrado ? Color.secondary : Color.orange)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Motor").font(.system(size: 10.5, weight: .semibold))
                        Text(motor.path).font(.system(size: 10.5)).lineLimit(1).truncationMode(.middle)
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .help(motor.path)
        }
        .padding(14)
    }
}

struct Rotulo: View {
    let texto: String
    init(_ texto: String) { self.texto = texto }
    var body: some View {
        Text(texto.uppercased()).font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundStyle(.secondary)
    }
}

// MARK: - Cabecera

struct Cabecera: View {
    @ObservedObject var taller: Taller
    @State private var verAvisos = false

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "tablecells.fill")
                .font(.system(size: 26))
                .foregroundStyle(colorApp)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 10) {
                    Text(taller.nombreAbierto ?? "Ningún Excel").font(.system(size: 20, weight: .bold))
                        .lineLimit(1).truncationMode(.middle)
                    // Que se vea que es un recuadro también en Automático (pasaba desapercibido; usuario, 2026-12-09,
                    // como en Cuadros Excel BdE)
                    if taller.esRecuadro {
                        Label("RECUADRO", systemImage: "rectangle.inset.filled")
                            .font(.system(size: 12, weight: .heavy)).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Capsule().fill(colorRecuadro))
                            .fixedSize()
                            .help(taller.textoRecuadro)
                    }
                }
                Text(detalle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                if let latam = taller.latam {
                    Text(latam.replacingOccurrences(of: "LATAM · ", with: ""))
                        .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(colorApp)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            Spacer()
            let pendientes = taller.avisosPendientes
            let revisados = taller.avisosRevisados
            if !pendientes.isEmpty || !revisados.isEmpty {
                // Total de avisos que quedan por revisar en esta maquetación; al pulsar, la lista con sus dianas y
                // casillas para darlos por revisados (OK)
                Button { verAvisos.toggle() } label: {
                    Label(pendientes.isEmpty ? "Avisos revisados (\(revisados.count))"
                          : "\(pendientes.count) aviso\(pendientes.count == 1 ? "" : "s") en esta maquetación",
                          systemImage: pendientes.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(pendientes.isEmpty ? Color.green : Color.red))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $verAvisos, arrowEdge: .bottom) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Avisos de esta maquetación").font(.system(size: 13, weight: .bold))
                            Text("Marca la casilla de los que ya has revisado: dejan de contar.")
                                .font(.system(size: 10.5)).foregroundStyle(.secondary)
                            ForEach(Array(pendientes.enumerated()), id: \.offset) { _, a in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(a.paso).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
                                    FilaDetalle(taller: taller, entera: a.linea, color: .red)
                                }
                            }
                            if !revisados.isEmpty {
                                Divider()
                                Text("Revisados (\(revisados.count))").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.green)
                                ForEach(Array(revisados.enumerated()), id: \.offset) { _, a in
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(a.paso).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
                                        FilaDetalle(taller: taller, entera: a.linea, color: .red)
                                    }
                                }
                            }
                        }
                        .padding(14)
                    }
                    .frame(width: 520)
                    .frame(maxHeight: 460)
                }
            }
            if taller.appNueva {
                Label("Hay una versión nueva de la app: ciérrala (⌘Q) y vuelve a abrirla", systemImage: "arrow.triangle.2.circlepath")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.orange))
            }
            if let e = taller.ejecucionEnCurso {
                HStack(spacing: 8) {
                    // Fijo, sin ruedecita: una animación continua bloqueaba la app con el Organizador visual
                    Image(systemName: "hourglass").foregroundStyle(colorApp)
                    Text("\(e.titulo) · \(duracion(taller.segundos(e)))").font(.system(size: 12, weight: .medium)).monospacedDigit()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(colorApp.opacity(0.14)))
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: taller.enCurso)
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    var detalle: String {
        guard taller.trabajo != nil else { return "Elige el Excel del autor para empezar · Publicación: " + (taller.publicacionActual?.nombre ?? "—") }
        return [taller.idioma == "en" ? "Inglés" : "Castellano",
                "Publicación: " + (taller.publicacionActual?.nombre ?? "—"),
                "Versión \(taller.actual) de \(max(taller.pasos.count - 1, 0))"].joined(separator: " · ")
    }
}

// MARK: - Tarjetas

struct Tarjeta<Contenido: View>: View {
    let numero: String
    let titulo: String
    let lema: String
    let icono: String
    let color: Color
    var trabajando = false
    @ViewBuilder let contenido: Contenido

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11).fill(color.gradient)
                    Image(systemName: icono).font(.system(size: 19, weight: .semibold)).foregroundStyle(.white)
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(numero).font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(color)
                    Text(titulo).font(.system(size: 17, weight: .bold))
                }
                Spacer(minLength: 0)
            }
            Text(lema).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            contenido
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(nsColor: .controlBackgroundColor))
                .shadow(color: .black.opacity(0.07), radius: 6, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(trabajando ? color : Color.primary.opacity(0.07), lineWidth: trabajando ? 2 : 1)
        )
        .animation(.easeInOut(duration: 0.25), value: trabajando)
    }
}

struct TarjetaMaquetar: View {
    @ObservedObject var taller: Taller

    var body: some View {
        Tarjeta(numero: "PASOS", titulo: "Maquetar", lema: "Cada paso trabaja sobre la versión elegida y deja una versión nueva",
                icono: "wand.and.stars", color: colorApp, trabajando: taller.enCurso != nil) {
            // Antes del paso 1: al abrir el Excel ya se ve si los paneles van apilados o lado a lado (petición del
            // usuario, 2026-11-27: así no hay que volver atrás ni se pierden los cambios a mano)
            Rotulo("Paneles (antes del paso 1)")
            Picker("Paneles", selection: Binding(get: { taller.paneles }, set: { taller.cambiarPaneles($0) })) {
                Text("Automático").tag("auto")
                Text("Apilados").tag("apilados")
                Text("Lado a lado").tag("lado")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(taller.trabajo == nil || taller.publicacionActual == nil || taller.enCurso != nil)
            .help("Automático: la app ve si los paneles van lado a lado (dos gráficos a la misma altura, en mitades distintas). Apilados: uno debajo de otro, como siempre. Lado a lado: también los que el autor apiló, en filas de dos (para los que no caben al publicar).")
            // Recuadro (petición del usuario, 2026-12-03): el nombre del archivo no siempre lleva «Rec»
            Rotulo("Recuadro (antes del paso 1)")
            Picker("Recuadro", selection: Binding(get: { taller.recuadro }, set: { taller.cambiarRecuadro($0) })) {
                Text("Automático").tag("auto")
                Text("Sí").tag("si")
                Text("No").tag("no")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(taller.trabajo == nil || taller.publicacionActual == nil || taller.enCurso != nil)
            .help("Automático: es recuadro si el nombre del archivo o de su carpeta lo dice («Rec_…», «…_rec2.4_1», «Recuadro1_…») o si el Excel trae la cabecera «Recuadro N» / «Box N». Sí o No: a mano, para los que no lo dicen por ningún lado. Recuadro de LATAM: cada gráfico donde lo puso el autor, con su leyenda; de las demás publicaciones: de dos en dos.")
            if taller.esRecuadro {
                // Destacado: en Automático pasaba desapercibido (usuario, 2026-12-09, como en Cuadros Excel BdE)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "rectangle.inset.filled").foregroundStyle(colorRecuadro)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Se maqueta como RECUADRO").font(.system(size: 13, weight: .bold)).foregroundStyle(colorRecuadro)
                        Text(taller.textoRecuadro).font(.system(size: 11)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(colorRecuadro.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(colorRecuadro.opacity(0.6), lineWidth: 1.5))
            } else if taller.trabajo != nil {
                Text(taller.textoRecuadro)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(pasosMaquetacion) { p in
                    let hecho = taller.pasos.contains { $0.titulo == p.titulo && $0.n <= taller.actual }
                    let version = taller.pasos.last { $0.titulo == p.titulo && $0.n <= taller.actual }?.n
                    Accion(icono: p.icono, titulo: "\(p.id). \(p.titulo)", detalle: p.detalle, color: colorApp,
                           principal: !hecho, marca: hecho ? "checkmark.circle.fill" : nil,
                           avisos: taller.avisos(de: p.titulo).count,
                           verAvisos: { if let version { taller.ir(version) } }) { taller.hacer(p) }
                }
            }
            .disabled(taller.trabajo == nil || taller.publicacionActual == nil || taller.enCurso != nil)
            // Igualar al modelo (LATAM Indicadores): resaltada si hay modelo y falta igualar
            let tramasM = taller.pasos.contains { $0.titulo == "Tramas, colores y líneas" && $0.n <= taller.actual }
            let pendienteM = taller.modelo != nil && !taller.igualado
            Accion(icono: herramientaModelo.icono, titulo: "Igualar al modelo" + (pendienteM ? " · hay modelo" : ""),
                   detalle: (taller.modelo.map { "Modelo: «\($0)» (te pregunta si igualar con él o elegir otro). " } ?? "Sin modelo encontrado para este gráfico: al pulsar, lo eliges tú (por ejemplo, uno retocado fuera de la app o guardado con otro nombre). ") + herramientaModelo.detalle,
                   color: pendienteM ? .orange : colorApp, principal: pendienteM && tramasM,
                   marca: taller.igualado ? "checkmark.circle.fill" : nil, avisos: taller.avisos(de: herramientaModelo.titulo).count,
                   verAvisos: { if let v = taller.pasos.last(where: { $0.titulo == herramientaModelo.titulo && $0.n <= taller.actual })?.n { taller.ir(v) } }) { taller.igualarModelo() }
                .disabled(taller.trabajo == nil || taller.publicacionActual == nil || taller.enCurso != nil || !tramasM)
            // Traducción: el mismo gráfico en el otro idioma (petición del usuario, 2026-12-02, como en Cuadros)
            let traducida = taller.pasos.contains { $0.titulo == "Traducción igualada" && $0.n <= taller.actual }
            let traducidaOtro = taller.pasos.contains { $0.titulo == "Traducción igualada a otro EXCEL" && $0.n <= taller.actual }
            Accion(icono: herramientaTraduccion.icono, titulo: "Igualar traducción con otro EXCEL…" + (taller.traduccion != nil && !traducida && !traducidaOtro ? " · hay traducción" : ""),
                   detalle: (taller.traduccion.map { "En el otro idioma: «\($0)» (te pregunta si igualar con él o elegir otro). " } ?? "No encuentro el mismo gráfico en el otro idioma: al pulsar, lo eliges tú. ") + herramientaTraduccion.detalle,
                   color: colorApp, principal: false, marca: traducida || traducidaOtro ? "checkmark.circle.fill" : nil,
                   avisos: taller.avisos(de: traducidaOtro ? "Traducción igualada a otro EXCEL" : "Traducción igualada").count,
                   verAvisos: { if let v = taller.pasos.last(where: { ($0.titulo == "Traducción igualada" || $0.titulo == "Traducción igualada a otro EXCEL") && $0.n <= taller.actual })?.n { taller.ir(v) } }) { taller.igualarTraduccion() }
                .disabled(taller.trabajo == nil || taller.publicacionActual == nil || taller.enCurso != nil || !tramasM)
            // (Sin «Excepciones a los gráficos»: «Sin eje vertical» y «Sin leyenda: solo en la columna 1» son opciones de
            // «Cambios en el gráfico», por panel, y «Líneas de 1 pt» se hace allí con el grosor; usuario, 2026-12-09)
        }
    }
}

/// Retoques a mano (petición del usuario, 2026-12-04): cambios concretos en las series sin ir a Excel, con un
/// formulario guiado (panel, serie, qué cambiar y el valor). Cada retoque deja una versión nueva.
struct TarjetaRetoques: View {
    @ObservedObject var taller: Taller
    @State private var panel = 1
    @State private var serie = -1
    @State private var cambio = "estilo"
    @State private var estilo = 0
    @State private var color = ""
    @State private var forma = "circle"
    @State private var tamano = "7"
    @State private var grosor = "1"
    @State private var trazo = "solid"
    @State private var lineaBase = "100"
    @State private var decimales = "0"
    @State private var accionEje = "quitar"
    @State private var accionValores = "poner"
    @State private var direccionEtiquetas = "horizontal"
    @State private var ejeEscala = 0
    @State private var escalaMin = ""
    @State private var escalaMax = ""
    @State private var escalaSalto = ""
    @State private var puntoEtiqueta = "último"
    @State private var accionPunto = "poner"
    @State private var sitioPunto = "arriba"
    @State private var accionLeyenda = "quitar"
    @State private var cuerpoCat = "6"
    @State private var filasAlto = "1"
    @State private var intervaloN = "2"
    @State private var intervaloUnidad = "months"
    @State private var ladoEje = "derecho"

    // (por orden alfabético, agrupadas por lo que cambian: «Línea …», «Marcador …», «Orden …»; petición del usuario,
    // 2026-12-09)
    static let cambios: [(String, String)] = [
        ("alto_panel", "Alto del panel"), ("eje_vertical", "Añadir/quitar eje vertical"), ("color", "Color"),
        ("linea_base", "Crear la línea base"), ("cuerpo_categorias", "Cuerpo de las etiquetas del eje horizontal"),
        ("decimales", "Decimales de las etiquetas"), ("eje_serie", "Eje de la serie: izquierdo o derecho"),
        ("escala", "Escala del eje de valores"), ("estilo", "Estilo de la paleta"),
        ("etiqueta_punto", "Etiqueta de un punto"),
        ("etiquetas_eje", "Girar etiquetas del eje horizontal"),
        ("intervalo", "Intervalo de las etiquetas del eje horizontal"), ("leyenda", "Leyenda: quitar o poner la serie"),
        ("ancho_linea", "Línea grosor"), ("trazo", "Línea trazo"),
        ("forma_marcador", "Marcador forma"), ("tamano_marcador", "Marcador tamaño"),
        ("bajar", "Orden bajar"), ("subir", "Orden subir"),
        ("columna_1", "Sin leyenda: gráfico solo en la columna 1"), ("valor_barras", "Valor sobre cada barra")]
    static let formas: [(String, String)] = [
        ("circle", "Círculo"), ("square", "Cuadrado"), ("diamond", "Rombo"), ("triangle", "Triángulo"), ("dash", "Raya"),
        ("x", "Aspa"), ("plus", "Cruz"), ("star", "Asterisco"), ("dot", "Punto"), ("none", "Sin marcador")]
    static let trazos: [(String, String)] = [
        ("solid", "Sólida"), ("sysDash", "Discontinua"), ("dash", "Guiones"), ("lgDash", "Guiones largos"),
        ("sysDot", "Punto redondo"), ("dot", "Punto cuadrado")]

    var seriesDelPanel: [SerieFicha] { taller.seriesPaneles.first { $0.n == panel }?.series ?? [] }
    var elegida: SerieFicha? { seriesDelPanel.first { $0.k == serie } }
    var ejesDelPanel: [EjeFicha] { taller.seriesPaneles.first { $0.n == panel }?.ejes ?? [] }
    var fichaPanel: PanelSeries? { taller.seriesPaneles.first { $0.n == panel } }
    static let unidadesFecha: [(String, String)] = [("days", "días"), ("months", "meses"), ("years", "años")]

    /// Lo que tiene ahora el panel para el cambio elegido (la fila «Ahora» de los cambios de panel)
    var ahoraPanel: String? {
        guard let f = fichaPanel else { return nil }
        let pt: (Int) -> String = { String(format: "%g pt", Double($0) / 100).replacingOccurrences(of: ".", with: ",") }
        switch cambio {
        case "cuerpo_categorias":
            guard f.eje_categorias != nil else { return "Sin eje de categorías a la vista" }
            return (f.cuerpo.map(pt) ?? "?") + (f.cuerpo_elegido != nil ? " (elegido a mano)" : " (regla de la guía)")
        case "alto_panel":
            if f.tarta == true { return "Tarta: el alto lo da el anillo" }
            return f.filas_extra.map { "\($0 > 0 ? "+" : "")\($0) filas (elegido a mano)" } ?? "El de la regla de la guía"
        case "intervalo":
            guard let e = f.eje_categorias else { return "Sin eje de categorías a la vista" }
            guard let n = f.intervalo else { return "Automático" }
            if e == "dateAx" {
                let u = Self.unidadesFecha.first { $0.0 == f.unidad_intervalo }?.1 ?? (f.unidad_intervalo ?? "")
                return "Una fecha de cada \(n) \(u)"
            }
            return "Una etiqueta de cada \(n) categorías"
        case "leyenda":
            if f.leyenda != true { return "El panel no tiene leyenda propia" }
            if let s = elegida { return s.oculta ? "«\(s.nombre)» no está en la leyenda" : "«\(s.nombre)» está en la leyenda" }
            return nil
        case "eje_serie":
            if let s = elegida { return "«\(s.nombre)» va en el eje " + ((f.en_derecho ?? []).contains(s.k) ? "derecho" : "izquierdo") }
            return nil
        default: return nil
        }
    }

    var pasoUnoHecho: Bool {
        taller.publicacionActual != nil && taller.pasos.contains { $0.titulo == "Retícula, pastilla y textos" && $0.n <= taller.actual }
    }
    var ejeElegido: EjeFicha? { ejesDelPanel.first { $0.k == ejeEscala } ?? ejesDelPanel.first }

    /// Las cifras como en español (coma decimal, signo menos)
    func cifraES(_ t: String) -> String {
        guard let x = Double(t) else { return t }
        return String(format: "%g", (x * 100).rounded() / 100).replacingOccurrences(of: ".", with: ",").replacingOccurrences(of: "-", with: "−")
    }

    /// Los campos de la escala con lo fijado ahora en el eje (vacío = automático)
    func rellenarEscala() {
        guard let e = ejeElegido else { escalaMin = ""; escalaMax = ""; escalaSalto = ""; return }
        let campo: (String?) -> String = { $0.map { $0.replacingOccurrences(of: ".", with: ",") } ?? "" }
        escalaMin = campo(e.min); escalaMax = campo(e.max); escalaSalto = campo(e.salto)
    }

    func textoEscala(_ e: EjeFicha) -> String {
        var t = "Ahora: "
        if let a = e.auto, a.count == 3 { t += "de \(cifraES(a[0])) a \(cifraES(a[1])), de \(cifraES(a[2])) en \(cifraES(a[2]))" } else { t += "sin datos" }
        let autos = [e.min == nil ? "mínimo" : nil, e.max == nil ? "máximo" : nil, e.salto == nil ? "salto" : nil].compactMap { $0 }
        t += autos.isEmpty ? " (todo fijado)" : autos.count == 3 ? " (automática)" : " (automático: " + autos.joined(separator: ", ") + ")"
        if let d = e.datos, d.count == 2 { t += "; los datos van de \(cifraES(d[0])) a \(cifraES(d[1]))" }
        return t
    }

    func esCifraOVacio(_ t: String) -> Bool {
        let x = t.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "−", with: "-")
        return x.isEmpty || Double(x.replacingOccurrences(of: ",", with: ".")) != nil
    }

    func describir(_ s: SerieFicha) -> String {
        var partes: [String] = [s.clase == "linea" ? "línea" : s.clase == "trama" ? "trama" : s.clase == "marcador" ? "marcadores" : s.clase]
        if let c = s.color { partes.append(c) }
        if s.clase == "linea", let a = s.ancho {
            partes.append(String(format: "%g pt", a).replacingOccurrences(of: ".", with: ","))
            partes.append(Self.trazos.first { $0.0 == s.trazo }?.1.lowercased() ?? (s.trazo ?? ""))
        }
        if let m = s.marcador, m != "none" {
            partes.append("marcador " + (Self.formas.first { $0.0 == m }?.1.lowercased() ?? m) + (s.tamano.map { " de \($0) pt" } ?? ""))
        } else if s.clase != "trama" {
            partes.append("sin marcador")
        }
        if let d = s.decimales { partes.append(d == 0 ? "etiquetas sin decimales" : "etiquetas con \(d) decimal\(d == 1 ? "" : "es")") }
        return partes.joined(separator: " · ")
    }

    var valor: String? {
        switch cambio {
        case "estilo": return String(estilo)
        case "color": return color
        case "forma_marcador": return forma
        case "tamano_marcador": return tamano
        case "ancho_linea": return grosor
        case "trazo": return trazo
        case "linea_base": return lineaBase
        case "decimales": return decimales
        case "eje_vertical": return accionEje
        case "valor_barras": return accionValores
        case "etiquetas_eje": return direccionEtiquetas
        case "etiqueta_punto": return "\(puntoEtiqueta.trimmingCharacters(in: .whitespaces));\(accionPunto);\(sitioPunto)"
        case "leyenda": return accionLeyenda
        case "cuerpo_categorias": return cuerpoCat
        case "alto_panel": return filasAlto.replacingOccurrences(of: "−", with: "-").trimmingCharacters(in: .whitespaces)
        case "intervalo": return intervaloN == "auto" ? "auto" : "\(intervaloN.trimmingCharacters(in: .whitespaces));\(intervaloUnidad)"
        case "eje_serie": return ladoEje
        case "escala":
            let limpio: (String) -> String = { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "−", with: "-") }
            return "\(ejeElegido?.k ?? 0);\(limpio(escalaMin));\(limpio(escalaMax));\(limpio(escalaSalto))"
        default: return nil
        }
    }

    var puedeAplicar: Bool {
        guard taller.trabajo != nil, taller.enCurso == nil, !seriesDelPanel.isEmpty else { return false }
        if (cambio == "subir" || cambio == "bajar") && serie < 0 { return false }
        if cambio == "etiquetas_eje" {
            return taller.publicacionActual != nil
                && taller.pasos.contains { $0.titulo == "Retícula, pastilla y textos" && $0.n <= taller.actual }
        }
        if cambio == "eje_vertical" || cambio == "columna_1" {
            return taller.publicacionActual != nil
                && taller.pasos.contains { $0.titulo == "Tamaño y colocación" && $0.n <= taller.actual }
        }
        if ["etiqueta_punto", "leyenda", "eje_serie"].contains(cambio) && serie < 0 { return false }
        if cambio == "leyenda" && fichaPanel?.leyenda != true { return false }
        if cambio == "intervalo" {
            return fichaPanel?.eje_categorias != nil && (intervaloN == "auto" || (Int(intervaloN.trimmingCharacters(in: .whitespaces)) ?? 0) >= 1)
        }
        if cambio == "cuerpo_categorias" { return pasoUnoHecho && fichaPanel?.eje_categorias != nil }
        if cambio == "alto_panel" {
            return pasoUnoHecho && fichaPanel?.tarta != true
                && Int(filasAlto.replacingOccurrences(of: "−", with: "-").trimmingCharacters(in: .whitespaces)) != nil
        }
        if cambio == "escala" {
            return ejeElegido != nil && esCifraOVacio(escalaMin) && esCifraOVacio(escalaMax) && esCifraOVacio(escalaSalto)
        }
        if cambio == "linea_base" { return Double(lineaBase.replacingOccurrences(of: ",", with: ".")) != nil }
        if cambio == "color" { return color.range(of: "^#?[0-9A-Fa-f]{6}$", options: .regularExpression) != nil }
        return true
    }

    var body: some View {
        Tarjeta(numero: "RETOQUES", titulo: "Cambios en el gráfico",
                lema: "Cambios concretos en las series de la versión elegida, sin ir a Excel; cada uno deja una versión nueva",
                icono: "slider.horizontal.3", color: .purple) {
            if taller.seriesPaneles.isEmpty {
                Text(taller.trabajo == nil ? "Abre un Excel para retocarlo" : "Leyendo las series…")
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                    GridRow {
                        Text("Panel").font(.system(size: 11.5)).foregroundStyle(.secondary)
                        Picker("Panel", selection: $panel) {
                            ForEach(taller.seriesPaneles) { p in Text("Panel \(p.n)").tag(p.n) }
                        }
                        .labelsHidden().frame(maxWidth: 200)
                    }
                    GridRow {
                        Text("Serie").font(.system(size: 11.5)).foregroundStyle(.secondary)
                        Picker("Serie", selection: $serie) {
                            Text("Todas las del panel").tag(-1)
                            ForEach(seriesDelPanel) { s in
                                Text("\(s.k + 1). \(s.nombre)" + (s.oculta ? " (oculta en la leyenda)" : "")).tag(s.k)
                            }
                        }
                        .labelsHidden().frame(maxWidth: 420)
                    }
                    if let s = elegida {
                        GridRow {
                            Text("Ahora").font(.system(size: 11.5)).foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                if let c = s.color { RoundedRectangle(cornerRadius: 3).fill(colorHex(c)).frame(width: 14, height: 14) }
                                Text(describir(s)).font(.system(size: 11.5)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if let a = ahoraPanel, ["cuerpo_categorias", "alto_panel", "intervalo", "leyenda", "eje_serie"].contains(cambio) {
                        GridRow {
                            Text("Panel").font(.system(size: 11.5)).foregroundStyle(.secondary)
                            Text(a).font(.system(size: 11.5)).foregroundStyle(.secondary)
                        }
                    }
                    GridRow {
                        Text("Cambiar").font(.system(size: 11.5)).foregroundStyle(.secondary)
                        Picker("Cambiar", selection: $cambio) {
                            ForEach(Self.cambios, id: \.0) { c in Text(c.1).tag(c.0) }
                        }
                        .labelsHidden().frame(maxWidth: 260)
                    }
                    GridRow {
                        Text("Valor").font(.system(size: 11.5)).foregroundStyle(.secondary)
                        valorVista
                    }
                }
                HStack {
                    Button { taller.actualizarDatos() } label: { Label("Actualizar datos…", systemImage: "arrow.triangle.2.circlepath") }
                        .disabled(taller.trabajo == nil || taller.enCurso != nil)
                        .help("Elige el Excel corregido del autor: los datos que ha cambiado respecto a su original pasan a esta versión, con los formatos y los retoques; los rangos de las series se alargan o acortan si ha añadido o quitado filas al final. Los textos del gráfico y las series cambiadas salen como avisos.")
                    Spacer()
                    Button {
                        // «Sin eje vertical» es la herramienta de antes (de Excepciones): todo el gráfico, su versión
                        if cambio == "columna_1" { taller.hacer(herramientaColumna1, extra: [String(panel)]) }
                        else { taller.retocar(panel: panel, serie: serie, cambio: cambio, valor: valor) }
                    } label: { Label("Aplicar", systemImage: "checkmark") }
                    .buttonStyle(.borderedProminent).tint(.purple)
                    .disabled(!puedeAplicar)
                }
            }
        }
        .onChange(of: taller.seriesPaneles.map(\.n)) { _, ns in
            if !ns.contains(panel), let primero = ns.first { panel = primero }
        }
        .onChange(of: panel) { _, _ in serie = -1; ejeEscala = 0; rellenarEscala() }
        .onChange(of: cambio) { _, c in if c == "escala" { rellenarEscala() } }
        .onChange(of: ejeEscala) { _, _ in rellenarEscala() }
        .onChange(of: serie) { _, k in
            // Lo contrario de lo que tiene ahora la serie
            if let s = elegida {
                accionLeyenda = s.oculta ? "poner" : "quitar"
                ladoEje = (fichaPanel?.en_derecho ?? []).contains(k) ? "izquierdo" : "derecho"
            }
        }
        .onChange(of: ejesDelPanel) { _, _ in if cambio == "escala" { rellenarEscala() } }
    }

    @ViewBuilder var valorVista: some View {
        switch cambio {
        case "estilo":
            Picker("Estilo", selection: $estilo) {
                ForEach(taller.estilosPaleta) { e in Text("\(e.n + 1). \(e.nombre)").tag(e.n) }
            }
            .labelsHidden().frame(maxWidth: 420)
        case "color":
            HStack(spacing: 6) {
                ForEach(Array(Set(taller.estilosPaleta.map(\.color))).sorted(), id: \.self) { c in
                    Button { color = c } label: {
                        RoundedRectangle(cornerRadius: 4).fill(colorHex(c)).frame(width: 20, height: 20)
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(color.uppercased() == c ? Color.primary : Color.primary.opacity(0.2),
                                                                                lineWidth: color.uppercased() == c ? 2 : 1))
                    }
                    .buttonStyle(.plain).help(c)
                }
                TextField("RRGGBB", text: $color).frame(width: 80)
            }
        case "forma_marcador":
            Picker("Forma", selection: $forma) {
                ForEach(Self.formas, id: \.0) { f in Text(f.1).tag(f.0) }
            }
            .labelsHidden().frame(maxWidth: 200)
        case "tamano_marcador":
            HStack { TextField("pt", text: $tamano).frame(width: 60); Text("pt").foregroundStyle(.secondary) }
        case "ancho_linea":
            HStack {
                TextField("pt", text: $grosor).frame(width: 60); Text("pt").foregroundStyle(.secondary)
                ForEach(["0,5", "1", "1,5", "2,25"], id: \.self) { g in Button(g) { grosor = g }.controlSize(.small) }
            }
        case "trazo":
            Picker("Trazo", selection: $trazo) {
                ForEach(Self.trazos, id: \.0) { t in Text(t.1).tag(t.0) }
            }
            .labelsHidden().frame(maxWidth: 200)
        case "decimales":
            Picker("Decimales", selection: $decimales) {
                Text("Quitar decimales").tag("0")
                Text("1 decimal").tag("1")
                Text("2 decimales").tag("2")
                Text("3 decimales").tag("3")
                Text("Uno más").tag("+1")
                Text("Uno menos").tag("-1")
            }
            .labelsHidden().frame(maxWidth: 200)
        case "linea_base":
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    TextField("100", text: $lineaBase).frame(width: 60)
                    ForEach(["100", "50"], id: \.self) { b in Button(b) { lineaBase = b }.controlSize(.small) }
                }
                Text("Para el panel entero (la serie no importa): columna con el valor en la hoja de datos y línea gris como los ejes, fuera de la leyenda")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        case "columna_1":
            Text("Solo en el panel elegido (la serie no importa). " + herramientaColumna1.detalle)
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        case "eje_vertical":
            VStack(alignment: .leading, spacing: 4) {
                Picker("Eje", selection: $accionEje) {
                    Text("Quitar").tag("quitar")
                    Text("Poner").tag("poner")
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 200)
                Text(accionEje == "quitar"
                     ? "El eje de valores vertical del panel, borrado, sin líneas de división ni marcas; el trazado empieza al principio de la columna y las unidades van a su borde izquierdo. En cualquier gráfico (la serie no importa). Después de «Tamaño y colocación»."
                     : "El eje de valores de la izquierda, a la vista con el formato de la guía, marcas Interior y líneas de división; el trazado deja sitio a sus números y las unidades van a su borde izquierdo. Después de «Tamaño y colocación».")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        case "etiquetas_eje":
            VStack(alignment: .leading, spacing: 4) {
                Picker("Etiquetas", selection: $direccionEtiquetas) {
                    Text("Horizontal").tag("horizontal")
                    Text("Vertical").tag("vertical")
                    Text("Automático").tag("auto")
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 280)
                Text((direccionEtiquetas == "auto"
                      ? "Vuelve a la regla de la guía (en horizontal si caben; si no, en vertical de abajo arriba). "
                      : "Las etiquetas del eje horizontal del panel, " + (direccionEtiquetas == "horizontal" ? "en horizontal" : "en vertical, de abajo arriba") + ", sin medir. ")
                     + "Para recalcular el alto del gráfico y colocar lo de debajo, la maquetación se rehace desde la copia exacta con los pasos ya hechos: las herramientas y los cambios a mano de después se pierden.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        case "etiqueta_punto":
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    TextField("último", text: $puntoEtiqueta).frame(width: 140)
                    ForEach(["último", "primero"], id: \.self) { p in Button(p.capitalized) { puntoEtiqueta = p }.controlSize(.small) }
                    Picker("Acción", selection: $accionPunto) {
                        Text("Poner").tag("poner")
                        Text("Quitar").tag("quitar")
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 140)
                }
                if accionPunto == "poner" {
                    Picker("Sitio", selection: $sitioPunto) {
                        ForEach(["arriba", "abajo", "izquierda", "derecha", "centro"], id: \.self) { p in Text(p.capitalized).tag(p) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 360)
                }
                Text(serie < 0 ? "Elige una serie" :
                     "El punto: «último» (el último con dato que se ve), «primero», su número (desde 1) o el texto de su categoría. La etiqueta lleva el valor (Roboto 6 pt, con los decimales de los datos). En barras, arriba es fuera, al final.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        case "leyenda":
            VStack(alignment: .leading, spacing: 4) {
                Picker("Leyenda", selection: $accionLeyenda) {
                    Text("Quitar").tag("quitar")
                    Text("Poner").tag("poner")
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 200)
                Text(serie < 0 ? "Elige una serie" : "La entrada de la serie elegida fuera de la leyenda (la serie se sigue viendo) o de vuelta. Para cambiar su sitio en la leyenda, «Orden subir/bajar».")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        case "cuerpo_categorias":
            VStack(alignment: .leading, spacing: 4) {
                Picker("Cuerpo", selection: $cuerpoCat) {
                    ForEach(["7", "6,5", "6", "5,5"], id: \.self) { c in Text("\(c) pt").tag(c) }
                    Text("Automático").tag("auto")
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 380)
                Text("Las etiquetas del eje horizontal del panel a ese cuerpo (automático: la regla de la guía, 7 pt y menos si no caben). Para recalcular el alto del gráfico y colocar lo de debajo, la maquetación se rehace desde la copia exacta con los pasos ya hechos: los cambios a mano de después se pierden, así que hazlo antes que los demás.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        case "alto_panel":
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    TextField("filas", text: $filasAlto).frame(width: 50)
                    Text("filas de la retícula").foregroundStyle(.secondary)
                    ForEach(["-2", "-1", "+1", "+2"], id: \.self) { f in Button(f.replacingOccurrences(of: "-", with: "−")) { filasAlto = f }.controlSize(.small) }
                    Button("Como la guía") { filasAlto = "0" }.controlSize(.small)
                }
                .font(.system(size: 11.5))
                Text("Filas de más (o de menos, en negativo) sobre el alto de la guía; el trazado se queda con 3 filas como mínimo. Lo de debajo se recoloca: la maquetación se rehace desde la copia exacta con los pasos ya hechos, y los cambios a mano de después se pierden, así que hazlo antes que los demás.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        case "intervalo":
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("Una de cada").foregroundStyle(.secondary)
                    TextField("N", text: $intervaloN).frame(width: 50)
                    if fichaPanel?.eje_categorias == "dateAx" {
                        Picker("Unidad", selection: $intervaloUnidad) {
                            ForEach(Self.unidadesFecha, id: \.0) { u in Text(u.1).tag(u.0) }
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 180)
                    } else {
                        Text("categorías").foregroundStyle(.secondary)
                    }
                    Button("Automático") { intervaloN = "auto" }.controlSize(.small)
                }
                .font(.system(size: 11.5))
                Text("Cada cuántas categorías (o fechas) sale una etiqueta en el eje horizontal, para cuando hay más datos y se montan. Automático: lo decide Excel.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        case "eje_serie":
            VStack(alignment: .leading, spacing: 4) {
                Picker("Eje", selection: $ladoEje) {
                    Text("Al eje derecho").tag("derecho")
                    Text("Al eje izquierdo").tag("izquierdo")
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260)
                Text(serie < 0 ? "Elige una serie" : "La serie elegida pasa al eje de valores de la derecha (se crea con el formato de la guía si no lo hay; el trazado se estrecha para sus números) o vuelve al de la izquierda (el derecho se quita si se queda sin series). Las unidades del eje derecho, a mano.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        case "escala":
            VStack(alignment: .leading, spacing: 6) {
                if ejesDelPanel.count > 1 {
                    Picker("Eje", selection: $ejeEscala) {
                        ForEach(ejesDelPanel) { e in Text(e.lado.capitalized + (e.visible ? "" : " (oculto)")).tag(e.k) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 280)
                }
                HStack(spacing: 6) {
                    Text("Mínimo").foregroundStyle(.secondary); TextField("auto", text: $escalaMin).frame(width: 60)
                    Text("Máximo").foregroundStyle(.secondary); TextField("auto", text: $escalaMax).frame(width: 60)
                    Text("Salto").foregroundStyle(.secondary); TextField("auto", text: $escalaSalto).frame(width: 60)
                    Button("Automática") { escalaMin = ""; escalaMax = ""; escalaSalto = "" }.controlSize(.small)
                    Button("La de ahora") { rellenarEscala() }.controlSize(.small)
                }
                .font(.system(size: 11.5))
                if let e = ejeElegido {
                    Text(textoEscala(e))
                        .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Text("El eje de valores del panel (la serie no importa). Un campo vacío es automático, como en Excel. Avisa si quedan datos fuera.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        case "valor_barras":
            VStack(alignment: .leading, spacing: 4) {
                Picker("Valores", selection: $accionValores) {
                    Text("Poner").tag("poner")
                    Text("Quitar").tag("quitar")
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 200)
                Text(accionValores == "poner"
                     ? "El valor de cada barra (Roboto 6 pt, con los decimales de los datos o del eje): encima de la barra o, si van apiladas, en el centro de cada tramo (en blanco sobre los colores oscuros). En la serie elegida o en todas las de barras del panel."
                     : "Quita el valor de las barras de la serie elegida o de todas las del panel.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        default:
            Text(serie < 0 ? "Elige una serie" : "Cambia el sitio con la vecina (la leyenda la sigue)")
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
    }
}

struct TarjetaVersiones: View {
    @ObservedObject var taller: Taller
    @State private var verCambios = false

    var body: some View {
        Tarjeta(numero: "VERSIONES", titulo: "Adelante y atrás", lema: "Elige una versión para verla en Excel",
                icono: "clock.arrow.circlepath", color: colorVersiones) {
            VStack(alignment: .leading, spacing: 3) {
                if taller.pasos.isEmpty {
                    Text("Aún no hay versiones").font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                ForEach(taller.pasos) { p in
                    FilaVersion(paso: p, actual: p.n == taller.actual, futura: p.n > taller.actual) { taller.ir(p.n) }
                }
            }
            .disabled(taller.enCurso != nil)
            HStack(spacing: 6) {
                Button { taller.ir(taller.actual - 1) } label: { Image(systemName: "chevron.left") }
                    .disabled(taller.actual == 0)
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                Button { taller.ir(taller.actual + 1) } label: { Image(systemName: "chevron.right") }
                    .disabled(taller.actual + 1 >= taller.pasos.count)
                    .keyboardShortcut(.rightArrow, modifiers: .command)
                Spacer()
                Button { taller.reiniciar() } label: { Label("Reiniciar", systemImage: "arrow.counterclockwise") }
                    .controlSize(.small)
                    .disabled(taller.pasos.count <= 1)
                    .help("Vuelve a empezar desde el Excel del autor: borra todas las versiones")
                Button { taller.colocarExcel() } label: { Label("Colocar Excel", systemImage: "rectangle.split.2x1") }
                    .controlSize(.small)
                    .help("Pone Excel a la derecha de la app, en la hoja «Gráfico» y con el gráfico entero a la vista")
                Button { taller.lineasGuia() } label: { Label("Líneas guía", systemImage: "line.diagonal") }
                    .controlSize(.small)
                    .help("Da el formato de la guía (blanco matiz 5, 0,5 pt) a las líneas guía que hayas activado a mano en Excel")
                Button { taller.alternarReticula() } label: {
                    Label(taller.reticulaOculta ? "Mostrar retícula" : "Ocultar retícula",
                          systemImage: taller.reticulaOculta ? "grid" : "eye.slash")
                }
                    .controlSize(.small)
                    .help("Oculta (o vuelve a mostrar) la retícula en el Excel abierto, para ver el gráfico limpio. Solo en la vista: no deja versión; al cambiar de versión vuelve a verse")
            }
            .disabled(taller.enCurso != nil || taller.pasos.isEmpty)
            Label("Si activas líneas guía en Excel, vuelve a la app (se corrigen solas) o pulsa «Líneas guía», y guarda el libro (⌘S).",
                  systemImage: "info.circle")
                .font(.system(size: 10.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let p = taller.pasoActual, !p.detalle.isEmpty {
                // Los avisos, siempre a la vista; los cambios, plegados (petición del usuario, 2026-11-26)
                let avisos = p.detalle.filter { $0.hasPrefix("Aviso") }
                let cambios = p.detalle.filter { !$0.hasPrefix("Aviso") }
                VStack(alignment: .leading, spacing: 5) {
                    Rotulo("Cambios de la versión \(p.n)")
                    if avisos.isEmpty {
                        Label("Sin avisos", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.green)
                    } else {
                        ForEach(avisos, id: \.self) { FilaDetalle(taller: taller, entera: $0, color: colorVersiones) }
                    }
                    if !cambios.isEmpty {
                        DisclosureGroup(isExpanded: $verCambios) {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(cambios, id: \.self) { FilaDetalle(taller: taller, entera: $0, color: colorVersiones) }
                            }
                            .padding(.top, 4)
                        } label: {
                            Text(verCambios ? "Ocultar los \(cambios.count) cambios" : "Ver los \(cambios.count) cambios")
                                .font(.system(size: 11.5, weight: .medium)).foregroundStyle(colorVersiones)
                                .onTapGesture { verCambios.toggle() }
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(colorVersiones.opacity(0.06)))
            }
        }
    }
}

struct TarjetaTerminar: View {
    @ObservedObject var taller: Taller
    let color = Color(red: 0.55, green: 0.33, blue: 0.85)

    var body: some View {
        Tarjeta(numero: "FINAL", titulo: "Terminar", lema: "Comprueba que no falte nada del original y guarda el resultado",
                icono: "checkmark.seal", color: color, trabajando: taller.enCurso != nil) {
            HStack(alignment: .top, spacing: 14) {
                // (sin «Comparar con el original»: lo hace sola la app al terminar el paso 5; usuario, 2026-12-04)
                Accion(icono: "checkmark.circle", titulo: "Guardar como EXCEL",
                       detalle: taller.trabajo == nil ? "Guarda el resultado junto al original y borra las copias y las versiones"
                           : "Guarda «\(taller.nombreTerminado)» junto al original y borra las copias de trabajo y la carpeta de versiones",
                       color: color, principal: true) { taller.terminar() }
            }
            .disabled(taller.trabajo == nil || taller.pasos.isEmpty || taller.enCurso != nil || taller.avisosSinRevisar > 0)
            if taller.trabajo != nil, taller.avisosSinRevisar > 0 {
                Label("Quedan \(taller.avisosSinRevisar) aviso\(taller.avisosSinRevisar == 1 ? "" : "s") sin revisar: márcalos (casilla) para poder guardar",
                      systemImage: "lock.fill")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !taller.comparacion.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Rotulo("Comparación con el original (versión \(taller.actual), lo guardado)")
                    // Con marca (diana), al pulsar la línea Excel selecciona las celdas, el gráfico o el texto del que
                    // habla (petición del usuario, 2026-11-25); los avisos, con su casilla de revisado
                    ForEach(taller.comparacion, id: \.self) { FilaDetalle(taller: taller, entera: $0, color: color) }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.06)))
            }
        }
    }
}

struct FilaReciente: View {
    let reciente: Reciente
    let abierto: Bool
    let abrir: () -> Void
    let quitar: () -> Void
    @State private var encima = false

    var body: some View {
        Button(action: abrir) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(reciente.enCurso ? "●" : " ").font(.system(size: 9)).foregroundStyle(colorApp)
                    .frame(width: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(reciente.nombre).font(.system(size: 11.5, weight: abierto ? .bold : .regular))
                        .lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(reciente.existe ? Color.primary : Color.secondary)
                    Text(reciente.carpeta + " · " + reciente.fecha.formatted(date: .abbreviated, time: .shortened)
                         + (reciente.existe ? "" : " · ya no está"))
                        .font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 3).padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 6).fill(abierto ? colorApp.opacity(0.14)
                                                               : (encima ? colorApp.opacity(0.07) : Color.clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!reciente.existe)
        .onHover { encima = $0 }
        .help(reciente.ruta)
        .contextMenu {
            Button("Mostrar en el Finder") { NSWorkspace.shared.activateFileViewerSelecting([reciente.url]) }
            Button("Quitar del historial") { quitar() }
        }
    }
}

struct FilaVersion: View {
    let paso: Paso
    let actual: Bool
    let futura: Bool
    let hacer: () -> Void
    @State private var encima = false

    var body: some View {
        Button(action: hacer) {
            HStack(spacing: 9) {
                Text(String(format: "%02d", paso.n)).font(.system(size: 11, weight: .bold).monospacedDigit())
                    .foregroundStyle(actual ? Color.white : colorVersiones)
                    .frame(width: 26, height: 20)
                    .background(RoundedRectangle(cornerRadius: 5).fill(actual ? colorVersiones : colorVersiones.opacity(0.12)))
                Text(paso.titulo).font(.system(size: 12.5, weight: actual ? .semibold : .regular))
                    .foregroundStyle(futura ? Color.secondary : Color.primary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 7).fill(encima ? Color.primary.opacity(0.06) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { encima = $0 }
    }
}

struct Accion: View {
    let icono: String
    let titulo: String
    let detalle: String
    let color: Color
    var principal = false
    var marca: String?
    /// Avisos del paso (globo rojo «⚠ N»); al pulsar el globo, `verAvisos` (ir a la versión de ese paso)
    var avisos = 0
    var verAvisos: (() -> Void)? = nil
    let hacer: () -> Void
    @State private var encima = false
    @Environment(\.isEnabled) private var activa

    var body: some View {
        Button(action: hacer) {
            HStack(spacing: 10) {
                Image(systemName: icono)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(principal ? AnyShapeStyle(color.gradient) : AnyShapeStyle(color.opacity(0.13))))
                    .foregroundStyle(principal ? Color.white : color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(titulo).font(.system(size: 13, weight: .semibold))
                    Text(detalle).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 2)
                if avisos > 0 {
                    Button { verAvisos?() } label: {
                        Text("⚠ \(avisos)").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Color.red))
                    }
                    .buttonStyle(.plain)
                    .help("\(avisos) aviso\(avisos == 1 ? "" : "s") en este paso: pulsa para ir a su versión y verlos en «Cambios de la versión»")
                }
                if let marca { Image(systemName: marca).foregroundStyle(color) }
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 10).fill(encima && activa ? color.opacity(0.09) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(activa ? 1 : 0.45)
        .onHover { encima = $0 }
        .animation(.easeOut(duration: 0.12), value: encima)
    }
}

// MARK: - Consola

struct Consola: View {
    @ObservedObject var taller: Taller

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if let e = taller.ejecucionVista {
                    icono(e)
                    Text(e.titulo).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text(formatoHora.string(from: e.inicio) + " · " + duracion(taller.segundos(e)))
                        .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                } else {
                    Image(systemName: "terminal").foregroundStyle(.secondary)
                    Text("Actividad").font(.system(size: 12, weight: .semibold))
                }
                Spacer()
                if taller.ejecuciones.count > 1 {
                    Menu {
                        ForEach(taller.ejecuciones.reversed()) { e in
                            Button("\(formatoHora.string(from: e.inicio))  \(e.titulo)") { taller.vista = e.id }
                        }
                    } label: { Label("Historial", systemImage: "clock.arrow.circlepath") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                if let e = taller.ejecucionVista, !e.texto.isEmpty {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(e.texto, forType: .string)
                    } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(.borderless)
                    .help("Copiar la salida")
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            Divider()
            if let e = taller.ejecucionVista {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(Array(e.texto.components(separatedBy: "\n").enumerated()), id: \.offset) { _, entera in
                                // Las líneas con marca se pulsan: Excel selecciona la forma a la que se refieren
                                let (linea, marca) = partirMarca(partirRetoque(entera).texto)
                                let texto = Text(linea.isEmpty ? AttributedString(" ") : conResaltes(linea))
                                    .font(.system(size: 11.5, weight: linea.hasPrefix("• Aviso") ? .bold : .regular, design: .monospaced))
                                    .foregroundStyle(color(linea))
                                if let marca {
                                    Button { taller.verEnExcel(marca) } label: {
                                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                                            texto.multilineTextAlignment(.leading)
                                            Image(systemName: "scope").font(.system(size: 10, weight: .semibold)).foregroundStyle(color(linea))
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .help(marca.hasPrefix("version:") ? "Pulsa para ir a esa versión y ver sus cambios y avisos"
                                                                      : "Pulsa para verlo seleccionado en Excel")
                                } else {
                                    texto.frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            Color.clear.frame(height: 1).id("fin")
                        }
                        .textSelection(.enabled)
                        .padding(12)
                    }
                    .onChange(of: e.texto.count) { proxy.scrollTo("fin", anchor: .bottom) }
                    .onChange(of: e.id) { proxy.scrollTo("fin", anchor: .bottom) }
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "text.alignleft").font(.system(size: 22)).foregroundStyle(.tertiary)
                    Text("Aquí verás lo que va haciendo cada paso").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    @ViewBuilder func icono(_ e: Ejecucion) -> some View {
        if e.fin == nil {
            Image(systemName: "hourglass").foregroundStyle(colorApp)
        } else {
            Image(systemName: e.ok == true ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(e.ok == true ? colorApp : .red)
        }
    }

    func color(_ linea: String) -> Color {
        if linea.hasPrefix("Error") || linea.hasPrefix("• Aviso") { return .red }
        if linea.contains("⚠") { return .orange }
        return .primary
    }
}

// MARK: - Hoja de publicación

struct HojaPublicacion: View {
    @ObservedObject var taller: Taller
    @State var publicacion: Publicacion
    @Environment(\.dismiss) private var cerrar

    var esNueva: Bool { publicacion.id.isEmpty }
    var hex: String { publicacion.color.replacingOccurrences(of: "#", with: "").uppercased() }
    var hexValido: Bool { hex.range(of: "^[0-9A-F]{6}$", options: .regularExpression) != nil }
    var otras: [Publicacion] { taller.publicaciones.filter { esNueva || $0.id != publicacion.id } }
    var repetida: Publicacion? { otras.first { $0.color.uppercased() == hex } }
    var paletaElegida: Paleta? { taller.paletas.first { $0.id == publicacion.tema } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(esNueva ? "Nueva publicación" : "Editar publicación").font(.title3.bold())
                Spacer()
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            Divider()
            HStack(alignment: .top, spacing: 0) {
                muestrarioPastillas.frame(width: 320)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        datos
                        panelPaletas
                    }
                    .padding(20)
                }
            }
            Divider()
            HStack {
                if let carpeta = taller.carpetaPaletas {
                    Button { NSWorkspace.shared.open(URL(fileURLWithPath: carpeta)) } label: {
                        Label("Paletas de Excel en el Finder", systemImage: "folder")
                    }
                    .controlSize(.small)
                }
                Spacer()
                Button("Cancelar") { cerrar() }.keyboardShortcut(.cancelAction)
                Button(esNueva ? "Crear" : "Guardar") {
                    publicacion.color = hex
                    taller.guardar(publicacion)
                    cerrar()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(publicacion.nombre.trimmingCharacters(in: .whitespaces).isEmpty || !hexValido)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(width: 940, height: 660)
        .task { await taller.cargarPaletas() }
    }

    // MARK: Muestrario

    var muestrarioPastillas: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rotulo("Muestrario de pastillas")
            Text("Haz clic en una pastilla para usar su color.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    FilaMuestrario(publicacion: publicacion, editada: true, nueva: esNueva, elegida: false)
                    if !otras.isEmpty {
                        apartado("Publicaciones creadas")
                        ForEach(otras) { p in
                            muestra(p.nombre, p.color, tema: p.tema) { publicacion.color = p.color }
                                .contextMenu {
                                    if let t = p.tema { Button("Usar también su paleta (\(t))") { publicacion.color = p.color; publicacion.tema = t } }
                                }
                        }
                    }
                    apartado("Archivo de retículas, hoja «Gráfico»")
                    ForEach(taller.muestrario, id: \.self) { m in
                        muestra(m.nombre, m.color, tema: nil) {
                            publicacion.color = m.color
                            if publicacion.nombre.trimmingCharacters(in: .whitespaces).isEmpty { publicacion.nombre = m.nombre }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.primary.opacity(0.03))
    }

    func apartado(_ texto: String) -> some View {
        Text(texto).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 10).padding(.leading, 6)
    }

    func muestra(_ nombre: String, _ color: String, tema: String?, usar: @escaping () -> Void) -> some View {
        Button(action: usar) {
            FilaMuestrario(publicacion: Publicacion(id: "", nombre: nombre, color: color, tema: tema), editada: false, nueva: false,
                           elegida: hexValido && color.uppercased() == hex)
        }
        .buttonStyle(.plain)
        .help("Usar el color #\(color) de «\(nombre)»")
    }

    // MARK: Nombre y color

    var datos: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Rotulo("Nombre")
                TextField("Nombre de la publicación", text: $publicacion.nombre).textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 6) {
                Rotulo("Color de la pastilla")
                HStack(spacing: 10) {
                    ColorPicker("", selection: Binding(get: { colorHex(hex) }, set: { publicacion.color = hexDe($0) }),
                                supportsOpacity: false)
                        .labelsHidden()
                    TextField("FFE0C9", text: $publicacion.color).textFieldStyle(.roundedBorder).frame(width: 90)
                        .font(.system(.body, design: .monospaced))
                    if !hexValido {
                        Label("Hacen falta 6 cifras hexadecimales", systemImage: "xmark.octagon.fill")
                            .font(.system(size: 11)).foregroundStyle(.red)
                    } else if let r = repetida {
                        Label("Ya lo usa «\(r.nombre)»", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11)).foregroundStyle(.orange).lineLimit(2)
                    }
                }
                // La pastilla como queda en la hoja «Gráfico»
                ZStack(alignment: .leading) {
                    Rectangle().fill(hexValido ? colorHex(hex) : Color.clear)
                        .overlay(Rectangle().strokeBorder(hexValido ? Color.primary.opacity(0.12) : Color.red))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Gráfico X").font(.system(size: 11, weight: .bold))
                        Text("Título del gráfico").font(.system(size: 11))
                    }
                    .foregroundStyle(.black)
                    .padding(.leading, 8)
                }
                .frame(height: 40)
            }
        }
    }

    // MARK: Panel de paletas

    var panelPaletas: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Rotulo("Paleta de colores")
                Spacer()
                Button { Task { await taller.cargarPaletas(actualizar: true) } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help("Volver a leer las paletas de Excel")
            }
            Text("Las paletas (temas de color) que tiene instaladas Excel. La publicación usará la elegida en sus gráficos.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            if let e = taller.errorPaletas {
                Label("No se pueden leer las paletas de Excel: \(e)", systemImage: "xmark.octagon.fill")
                    .font(.system(size: 11)).foregroundStyle(.red).textSelection(.enabled)
            }
            if let t = publicacion.tema, paletaElegida == nil, taller.errorPaletas == nil {
                Label("La paleta «\(t)» no está instalada en Excel", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11)).foregroundStyle(.orange)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                TarjetaPaleta(nombre: "Sin paleta", detalle: "Se decide más adelante", colores: [],
                              usadaEn: [], elegida: publicacion.tema == nil) { publicacion.tema = nil }
                ForEach(taller.paletas) { p in
                    TarjetaPaleta(nombre: p.id, detalle: p.nombre == p.id ? "" : "dentro: «\(p.nombre)»",
                                  colores: p.colores.map(\.hex), usadaEn: otras.filter { $0.tema == p.id }.map(\.nombre),
                                  elegida: publicacion.tema == p.id) { publicacion.tema = p.id }
                }
            }
            if let p = paletaElegida {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Colores de «\(p.id)»").font(.system(size: 12, weight: .semibold))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 10) {
                        ForEach(p.colores, id: \.clave) { c in
                            VStack(spacing: 3) {
                                RoundedRectangle(cornerRadius: 5).fill(colorHex(c.hex))
                                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.15)))
                                    .frame(height: 30)
                                Text(nombresColorPaleta[c.clave] ?? c.clave).font(.system(size: 10)).lineLimit(1)
                                Text("#\(c.hex)").font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
            }
        }
    }
}

struct FilaMuestrario: View {
    let publicacion: Publicacion
    let editada: Bool
    let nueva: Bool
    let elegida: Bool
    @State private var encima = false

    var body: some View {
        HStack(spacing: 10) {
            Rectangle().fill(colorHex(publicacion.color))
                .overlay(Rectangle().strokeBorder(Color.primary.opacity(0.15)))
                .frame(width: 92, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(publicacion.nombre.isEmpty ? "Publicación nueva" : publicacion.nombre)
                    .font(.system(size: 11.5, weight: editada ? .semibold : .regular))
                    .foregroundStyle(publicacion.nombre.isEmpty ? Color.secondary : Color.primary)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text("#\(publicacion.color.uppercased())" + (publicacion.tema.map { " · \($0)" } ?? ""))
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if editada {
                Text(nueva ? "NUEVA" : "EDITANDO").font(.system(size: 9, weight: .bold)).foregroundStyle(colorApp)
            } else if elegida {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(colorApp)
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 8).fill(editada ? colorApp.opacity(0.12)
                                                           : Color.primary.opacity(encima ? 0.07 : 0)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(editada ? colorApp.opacity(0.5)
                                                                : elegida ? colorApp.opacity(0.35) : Color.clear))
        .contentShape(Rectangle())
        .onHover { encima = $0 }
    }
}

struct TarjetaPaleta: View {
    let nombre: String
    let detalle: String
    let colores: [String]
    let usadaEn: [String]
    let elegida: Bool
    let elegir: () -> Void

    var body: some View {
        Button(action: elegir) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: elegida ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(elegida ? colorApp : Color.secondary)
                    Text(nombre).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(detalle).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: 2) {
                    if colores.isEmpty {
                        RoundedRectangle(cornerRadius: 3).strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    } else {
                        ForEach(Array(colores.enumerated()), id: \.offset) { _, c in
                            Rectangle().fill(colorHex(c))
                        }
                    }
                }
                .frame(height: 18)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.primary.opacity(colores.isEmpty ? 0 : 0.15)))
                Text(usadaEn.isEmpty ? " " : "Usada en: " + usadaEn.joined(separator: ", "))
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                    .help(usadaEn.joined(separator: "\n"))
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(elegida ? colorApp.opacity(0.10) : Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(elegida ? colorApp : Color.primary.opacity(0.08), lineWidth: elegida ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - App


// MARK: - Maquetacion Excels BdE: .ai y Google Drive

/// Carpeta de este proyecto (ficha.py, dibujar_ficha.jsx y las plantillas de Illustrator)
let proyectoMaquetacion = raizProyectos.appendingPathComponent("Maquetacion Graficos Cuadros BdE")

/// El nombre del original del autor a partir del terminado: «G_DO2624_01_EXCEL» → «G_DO2624_01»
func baseDelOriginal(_ excel: URL) -> String {
    excel.deletingPathExtension().lastPathComponent
        .replacingOccurrences(of: #"(_| )EXCEL( \(\d+\))?$"#, with: "", options: .regularExpression)
}

extension Taller {
    /// El .ai que toca a un «_EXCEL»: junto al original, con su mismo nombre (decisión del usuario, 2026-12-16)
    func rutaAI(_ excel: URL) -> URL {
        excel.deletingLastPathComponent().appendingPathComponent(baseDelOriginal(excel) + ".ai")
    }

    /// El Excel del autor de un «_EXCEL»: en su misma carpeta, con el nombre sin el sufijo
    func originalDe(_ excel: URL) -> URL {
        excel.deletingLastPathComponent().appendingPathComponent(baseDelOriginal(excel) + ".xlsx")
    }

    /// «Comparar con el autor»: los textos del .ai (abierto o guardado) contra los del Excel del autor
    func compararAI() {
        guard let excel = terminado else { return }
        tarea("Comparar el .ai con el autor") { id in await self.compararAIConAutor(id, excel: excel) }
    }

    func compararAIConAutor(_ id: UUID, excel: URL) async -> Bool {
        let fm = FileManager.default
        let ai = rutaAI(excel), original = originalDe(excel)
        guard fm.fileExists(atPath: ai.path) else { anotar(id, "Aún no hay .ai: «\(ai.lastPathComponent)»"); return false }
        guard fm.fileExists(atPath: original.path) else {
            anotar(id, "No encuentro el Excel del autor «\(original.lastPathComponent)» junto al EXCEL: no se puede comparar")
            return false
        }
        let carpeta = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Maquetacion Excels BdE/fichas")
        try? fm.createDirectory(at: carpeta, withIntermediateDirectories: true)
        let textos = carpeta.appendingPathComponent(baseDelOriginal(excel) + " textos ai.json")
        let jsx = carpeta.appendingPathComponent("textos_ai.jsx")
        try? fm.removeItem(at: textos)
        let esc = { (t: String) in t.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
        let guion = """
        #target illustrator
        $.global.BDE_AI = "\(esc(ai.path))";
        $.global.BDE_TEXTOS = "\(esc(textos.path))";
        $.evalFile(new File("\(esc(proyectoMaquetacion.appendingPathComponent("textos_ai.jsx").path))"));
        """
        guard (try? guion.write(to: jsx, atomically: true, encoding: .utf8)) != nil else { return false }
        anotar(id, "Comparando los textos del .ai con «\(original.lastPathComponent)»…")
        let d = await osascript("""
        on run argv
            set guion to POSIX file (item 1 of argv)
            with timeout of 300 seconds
                tell application "Adobe Illustrator" to return do javascript file guion
            end timeout
        end run
        """, [jsx.path], espera: 320)
        guard fm.fileExists(atPath: textos.path) else {
            anotar(id, "No he podido leer los textos del .ai: \(d.texto)")
            return false
        }
        let r = await ejecutar("/usr/bin/python3", ["-I", proyectoMaquetacion.appendingPathComponent("comparar_ai.py").path,
                                                    original.path, textos.path], espera: 120)
        struct Resultado: Decodable { let ok: Bool; let error: String?; let comparacion: [String]? }
        guard let datos = r.texto.split(separator: "\n").last.flatMap({ String($0).data(using: .utf8) }),
              let res = try? JSONDecoder().decode(Resultado.self, from: datos), res.ok else {
            anotar(id, "Error al comparar: \(r.texto)")
            return false
        }
        comparacionAI = res.comparacion ?? []
        let avisos = comparacionAI.filter { $0.hasPrefix("Aviso") }.count
        anotar(id, avisos > 0 ? "⚠ \(avisos) aviso\(avisos == 1 ? "" : "s") al comparar el .ai con el autor (en «Illustrator y Google Drive»)"
                              : "✓ El .ai tiene todos los textos del autor, sin cambios")
        return true
    }

    func elegirTerminado() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "xlsx")!]
        panel.message = "El Excel terminado («…_EXCEL.xlsx») del que sacar el .ai"
        if let t = terminado { panel.directoryURL = t.deletingLastPathComponent() }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        terminado = url
        aiGenerado = FileManager.default.fileExists(atPath: rutaAI(url).path) ? rutaAI(url) : nil
    }

    /// Ficha (JSON) del «_EXCEL» con ficha.py y el .ai dibujado entero desde ella en Illustrator, con la plantilla de
    /// gráficos; el .ai se queda abierto en Illustrator para revisarlo
    func generarAI() {
        guard let excel = terminado else { return }
        let ai = rutaAI(excel)
        let hacer = {
            self.tarea("Generar Illustrator") { id in
                let fm = FileManager.default
                let fichas = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("Maquetacion Excels BdE/fichas")
                try? fm.createDirectory(at: fichas, withIntermediateDirectories: true)
                let ficha = fichas.appendingPathComponent(baseDelOriginal(excel) + ".json")
                try? fm.removeItem(at: ficha)
                self.anotar(id, "Ficha de «\(excel.lastPathComponent)»")
                let r = await ejecutar("/usr/bin/python3", ["-I", proyectoMaquetacion.appendingPathComponent("ficha.py").path,
                                                            excel.path, ficha.path], espera: 300)
                guard fm.fileExists(atPath: ficha.path) else {
                    self.anotar(id, "Error al sacar la ficha: \(r.texto)")
                    return false
                }
                r.texto.split(separator: "\n").suffix(4).forEach { self.anotar(id, String($0)) }
                let plantilla = proyectoMaquetacion.appendingPathComponent("plantillas/Plantilla Graficos.ait")
                let jsx = fichas.appendingPathComponent("dibujar.jsx")
                let esc = { (t: String) in t.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
                let guion = """
                #target illustrator
                app.userInteractionLevel = UserInteractionLevel.DONTDISPLAYALERTS;
                for (var i = app.documents.length - 1; i >= 0; i--) { if (app.documents[i].name == "\(esc(ai.lastPathComponent))") app.documents[i].close(SaveOptions.DONOTSAVECHANGES); }
                $.global.BDE_FICHA = "\(esc(ficha.path))";
                $.global.BDE_PLANTILLA = "\(esc(plantilla.path))";
                $.global.BDE_SALIDA = "\(esc(ai.path))";
                $.global.BDE_PRUEBA = true;
                var r = $.evalFile(new File("\(esc(proyectoMaquetacion.appendingPathComponent("dibujar_ficha.jsx").path))"));
                app.userInteractionLevel = UserInteractionLevel.DISPLAYALERTS;
                r;
                """
                do { try guion.write(to: jsx, atomically: true, encoding: .utf8) } catch {
                    self.anotar(id, "No he podido escribir el guion de Illustrator: \(error.localizedDescription)")
                    return false
                }
                self.anotar(id, "Dibujando en Illustrator con «\(plantilla.lastPathComponent)»…")
                let d = await osascript("""
                on run argv
                    set guion to POSIX file (item 1 of argv)
                    with timeout of 900 seconds
                        tell application "Adobe Illustrator"
                            activate
                            return do javascript file guion
                        end tell
                    end timeout
                end run
                """, [jsx.path], espera: 960)
                d.texto.split(separator: "\n").forEach { self.anotar(id, String($0)) }
                guard fm.fileExists(atPath: ai.path), d.texto.contains("Guardado:") else {
                    self.anotar(id, "No se ha generado el .ai")
                    return false
                }
                self.aiGenerado = ai
                // Y sus textos, comparados con los del Excel del autor
                return await self.compararAIConAutor(id, excel: excel)
            }
        }
        if FileManager.default.fileExists(atPath: ai.path) {
            pregunta = Pregunta(titulo: "¿Sustituir «\(ai.lastPathComponent)»?",
                                texto: "Ya hay un .ai con ese nombre junto al original. Si tiene correcciones hechas a mano en Illustrator, se pierden.",
                                boton: "Sustituir") { hacer() }
        } else {
            hacer()
        }
    }

    func avisar(_ texto: String) {
        let alerta = NSAlert()
        alerta.messageText = "Google Drive"
        alerta.informativeText = texto
        alerta.runModal()
    }

    /// La carpeta «BdE» de Google Drive: siempre la misma, con una subcarpeta por publicación
    func elegirCarpetaDrive() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.message = "La carpeta «BdE» de Google Drive (dentro van las subcarpetas de cada publicación)"
        if let c = carpetaDrive { panel.directoryURL = URL(fileURLWithPath: c) }
        else if let drive = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: NSHomeDirectory() + "/Library/CloudStorage"), includingPropertiesForKeys: nil))?.first(where: { $0.lastPathComponent.hasPrefix("GoogleDrive") }) {
            panel.directoryURL = drive
        }
        if panel.runModal() == .OK, let url = panel.url { carpetaDrive = url.path }
    }

    /// Subcarpeta de la publicación dentro de «BdE»: la recordada, o la que se llama como la publicación,
    /// o la que se elija (una vez) dentro de «BdE»
    func subcarpetaDrive(_ bde: URL) -> URL? {
        guard let pub = publicacionActual else { return nil }
        let fm = FileManager.default
        let clave = "drive.\(pub.id)"
        if let r = ajustes.string(forKey: clave) {
            let u = bde.appendingPathComponent(r)
            if fm.fileExists(atPath: u.path) { return u }
        }
        let porNombre = bde.appendingPathComponent(pub.nombre)
        if fm.fileExists(atPath: porNombre.path) { ajustes.set(pub.nombre, forKey: clave); return porNombre }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = bde
        panel.message = "Elige (o crea) dentro de «\(bde.lastPathComponent)» la subcarpeta de «\(pub.nombre)»"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let base = bde.standardizedFileURL.path + "/"
        guard url.standardizedFileURL.path.hasPrefix(base) else {
            avisar("La subcarpeta tiene que estar dentro de «\(bde.lastPathComponent)»")
            return nil
        }
        ajustes.set(String(url.standardizedFileURL.path.dropFirst(base.count)), forKey: clave)
        return url
    }

    /// Copia el «_EXCEL» y su .ai a BdE/‹publicación› en Google Drive (se suben solos con Google Drive para escritorio)
    func subirADrive() {
        guard let excel = terminado, avisosAISinRevisar == 0 else { return }
        if carpetaDrive == nil { elegirCarpetaDrive() }
        guard let c = carpetaDrive else { return }
        let bde = URL(fileURLWithPath: c)
        guard FileManager.default.fileExists(atPath: bde.path) else {
            avisar("No encuentro la carpeta «\(bde.lastPathComponent)» de Google Drive; ¿está abierto Google Drive para escritorio?")
            return
        }
        guard let destino = subcarpetaDrive(bde) else { return }
        tarea("Subir a Google Drive") { id in
            let fm = FileManager.default
            var ok = true
            for f in [excel, self.rutaAI(excel)] where fm.fileExists(atPath: f.path) {
                let d = destino.appendingPathComponent(f.lastPathComponent)
                do {
                    if fm.fileExists(atPath: d.path) { try fm.removeItem(at: d) }
                    try fm.copyItem(at: f, to: d)
                    self.anotar(id, "Copiado a \(bde.lastPathComponent)/\(destino.lastPathComponent): \(f.lastPathComponent)")
                } catch {
                    self.anotar(id, "No he podido copiar «\(f.lastPathComponent)»: \(error.localizedDescription)")
                    ok = false
                }
            }
            if !fm.fileExists(atPath: self.rutaAI(excel).path) { self.anotar(id, "Aviso: aún no hay .ai; solo se ha subido el Excel") }
            return ok
        }
    }
}

struct BloqueIllustrator: View {
    @ObservedObject var taller: Taller
    @State private var verComparacion = false
    let color = Color(red: 0.95, green: 0.45, blue: 0.10)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Rotulo("Illustrator y Google Drive")
                Spacer()
                Menu {
                    Button("Elegir EXCEL terminado…") { taller.elegirTerminado() }
                    Button("Cambiar la carpeta «BdE» de Google Drive…") { taller.elegirCarpetaDrive() }
                    if let ai = taller.terminado.map({ taller.rutaAI($0) }), FileManager.default.fileExists(atPath: ai.path) {
                        Divider()
                        Button("Mostrar el .ai en el Finder") { NSWorkspace.shared.activateFileViewerSelecting([ai]) }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            HStack(spacing: 6) {
                Image(systemName: "doc.richtext").foregroundStyle(color)
                Text(taller.terminado?.lastPathComponent ?? "Guarda como EXCEL o elige uno terminado")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(taller.terminado == nil ? .secondary : .primary)
                    .lineLimit(2).truncationMode(.middle)
            }
            Button { taller.generarAI() } label: {
                Label("Generar Illustrator", systemImage: "wand.and.stars").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(color)
            .disabled(taller.terminado == nil || taller.enCurso != nil)
            .help(taller.terminado.map { "«\(taller.rutaAI($0).lastPathComponent)» junto al original, dibujado desde la ficha sobre la plantilla; se queda abierto en Illustrator" } ?? "")
            Button { taller.compararAI() } label: {
                Label("Comparar con el autor", systemImage: "text.magnifyingglass").frame(maxWidth: .infinity)
            }
            .disabled(taller.terminado == nil || taller.enCurso != nil)
            .help("Los textos del .ai (abierto en Illustrator o guardado) contra los del Excel del autor: lo que falta, lo que cambia y lo nuevo")
            if !taller.comparacionAI.isEmpty {
                let pendientes = taller.avisosAISinRevisar
                Button { verComparacion.toggle() } label: {
                    Label(pendientes > 0 ? "\(pendientes) aviso\(pendientes == 1 ? "" : "s") del .ai" : "Textos del .ai revisados",
                          systemImage: pendientes > 0 ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .frame(maxWidth: .infinity)
                        .background(Capsule().fill(pendientes > 0 ? Color.red : Color.green))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $verComparacion, arrowEdge: .trailing) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("El .ai comparado con el Excel del autor").font(.system(size: 13, weight: .bold))
                            Text("Marca la casilla de los avisos que ya has revisado: mientras quede alguno, no se sube a Google Drive.")
                                .font(.system(size: 10.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            ForEach(taller.comparacionAI, id: \.self) { FilaDetalle(taller: taller, entera: $0, color: color) }
                        }
                        .padding(14)
                    }
                    .frame(width: 520)
                    .frame(maxHeight: 460)
                }
            }
            Button { taller.subirADrive() } label: {
                Label("Subir a Google Drive", systemImage: "icloud.and.arrow.up").frame(maxWidth: .infinity)
            }
            .disabled(taller.terminado == nil || taller.enCurso != nil || taller.avisosAISinRevisar > 0)
            .help(taller.carpetaDrive.map { "A «\(URL(fileURLWithPath: $0).lastPathComponent)/\(taller.publicacionActual?.nombre ?? "…")»: el EXCEL y el .ai" } ?? "Elige antes la carpeta «BdE» de Google Drive")
            Text(taller.carpetaDrive.map { "Drive: " + URL(fileURLWithPath: $0).lastPathComponent + "/" + (taller.publicacionActual?.nombre ?? "") } ?? "Sin carpeta «BdE» de Google Drive")
                .font(.system(size: 9.5)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
        }
        .controlSize(.regular)
    }
}

struct TarjetaIllustrator: View {
    @ObservedObject var taller: Taller
    let color = Color(red: 0.95, green: 0.45, blue: 0.10)

    var body: some View {
        Tarjeta(numero: "DESPUÉS", titulo: "Illustrator y Google Drive",
                lema: "Del Excel terminado al .ai, dibujado desde la ficha sobre la plantilla, y los dos a Google Drive",
                icono: "paintbrush.pointed", color: color, trabajando: taller.enCurso != nil) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "doc.richtext").foregroundStyle(color)
                    Text(taller.terminado?.lastPathComponent ?? "Guarda como EXCEL o elige uno ya terminado")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(taller.terminado == nil ? .secondary : .primary)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Elegir EXCEL terminado…") { taller.elegirTerminado() }.controlSize(.small)
                }
                HStack(alignment: .top, spacing: 14) {
                    Accion(icono: "wand.and.stars", titulo: "Generar Illustrator",
                           detalle: taller.terminado.map { "«\(taller.rutaAI($0).lastPathComponent)» junto al original; se queda abierto en Illustrator" }
                               ?? "El .ai con el nombre del original, junto a él",
                           color: color, principal: true) { taller.generarAI() }
                        .disabled(taller.terminado == nil)
                    Accion(icono: "icloud.and.arrow.up", titulo: "Subir a Google Drive",
                           detalle: taller.carpetaDrive.map { "A «\(URL(fileURLWithPath: $0).lastPathComponent)/\(taller.publicacionActual?.nombre ?? "…")»: el EXCEL y el .ai" }
                               ?? "Elige antes la carpeta «BdE» de Google Drive",
                           color: color) { taller.subirADrive() }
                        .disabled(taller.terminado == nil)
                }
                .disabled(taller.enCurso != nil)
                HStack {
                    Text(taller.carpetaDrive.map { "Google Drive: " + $0 } ?? "Sin carpeta «BdE» de Google Drive")
                        .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Cambiar carpeta…") { taller.elegirCarpetaDrive() }.controlSize(.small)
                }
            }
        }
    }
}
