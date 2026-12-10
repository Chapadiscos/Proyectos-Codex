// Cuadros Excel BdE: maqueta paso a paso el Excel del cuadro que entrega el autor (réplica de Gráficos Excel BdE).
// Ventana general (publicación, pasos, versiones y actividad) y Excel al lado con la versión elegida. El trabajo lo
// hace motor/maquetar_cuadros.py sobre una copia, con una versión por paso; la app lanza los pasos, va adelante y
// atrás y habla con Excel.
import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Carpeta del motor: junto a la app, o la que se diga con
/// `defaults write es.estudioencuadre.cuadros-excel motor "<ruta>"`.
let motor: URL = {
    if let ruta = UserDefaults.standard.string(forKey: "motor") { return URL(fileURLWithPath: ruta) }
    return Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("motor")
}()
let idExcel = "com.microsoft.Excel"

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
    /// Propuestas de avisos aplicadas en esta versión («n:k»: paso n, propuesta k)
    let aplica: [String]?
    var id: Int { n }
}

/// Un Excel abierto alguna vez (historial de «Abrir reciente», como en Gráficos Excel BdE): siempre el original del autor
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

struct Publicacion: Codable, Identifiable, Hashable {
    var id: String
    var nombre: String
    var color: String
    var tema: String?
    /// Color del fondo de la página de los recuadros (de los PDF publicados: IA y Memoria DCE9EF, LATAM F9F8F9)
    var fondo_recuadro: String? = nil
}

/// Una pastilla del muestrario del archivo de retículas (solo de consulta)
struct Muestra: Decodable, Hashable {
    let nombre: String
    /// La pastilla (matiz 1)
    let color: String
    /// El color sólido de la publicación, si se conoce (la pastilla es su matiz 1)
    let solido: String?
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

struct Respuesta: Decodable {
    let ok: Bool
    let error: String?
    let trabajo: String?
    let origen: String?
    let idioma: String?
    let motivo_idioma: String?
    let hoja: String?
    let motivo_hoja: String?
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
    let vista: [String]?
    let ancla_original: [Int]?
    let original_autor: Bool?
    let encuadre_pt: [Double]?
    let borrados: [String]?
    let modelo: String?
    let modelo_usado: String?
    let traduccion: String?
    let traduccion_ruta: String?
    let modelo_otro_idioma: String?
    let recuadro: String?
    let recuadro_auto: Bool?
    let motivo_recuadro: String?
    let a_mano: Bool?
    let comprobacion: [String]?
}

/// Los pasos de maquetación que la app sabe hacer, en orden
struct PasoMaquetacion: Identifiable {
    let id: Int
    let titulo: String
    let detalle: String
    let icono: String
    let orden: String
}

/// Herramienta (no es un paso de todos los cuadros): rehace los pasos 2-4 con la letra a 7 pt en una versión nueva
let herramientaLetra7 = PasoMaquetacion(id: 0, titulo: "Probar letra a 7 pt",
    detalle: "Para cuadros con muchas columnas: rehace «Celdas», «Cabeceras» y «Líneas y fondos» con la letra a 7 pt (anchos, altos y cabecera recalculados) en una versión nueva. Si no te convence, vuelve a la anterior con ⌘← y sigue con 7,5 pt",
    icono: "textformat.size.smaller", orden: "letra7")

/// Lo mismo a 6,5 pt (petición del usuario, 2026-11-18: el publicado del Memoria 4.2 va a 6,5 pt)
let herramientaLetra65 = PasoMaquetacion(id: 0, titulo: "Probar letra a 6,5 pt",
    detalle: "Para cuadros con muchísimas columnas (Memoria 4.2): lo mismo a 6,5 pt, en otra versión nueva. Si no te convence, vuelve atrás con ⌘←",
    icono: "textformat.size.smaller", orden: "letra65")

/// Lo mismo a 6 pt, el mínimo de la guía (petición del usuario, 2026-11-21: el publicado de Economía Latinoamericana 05
/// va a 6 pt)
let herramientaLetra6 = PasoMaquetacion(id: 0, titulo: "Probar letra a 6 pt",
    detalle: "El mínimo de la guía, para cuadros que no caben ni a 6,5 pt (Economía Latinoamericana 05): lo mismo a 6 pt, en otra versión nueva. Si no te convence, vuelve atrás con ⌘←",
    icono: "textformat.size.smaller", orden: "letra6")

/// Herramienta: copia del EXCEL terminado del mismo cuadro (otro país u otro semestre, con sus retoques a mano) los
/// anchos, los altos y el formato de cada celda (petición del usuario, 2026-11-21)
let herramientaModelo = PasoMaquetacion(id: 0, titulo: "Igualar al modelo",
    detalle: "Busca en la carpeta del original (y en «Modelos») el EXCEL terminado del mismo cuadro —de otro país o del semestre anterior, con tus retoques a mano— y copia sus anchos, altos y el formato de cada celda (letra, alineación, fondos y líneas). Los textos y las cifras son los de este cuadro; avisa de lo que no casa. Deja una versión nueva (⌘← para quitarla)",
    icono: "square.on.square", orden: "modelo")

/// Herramienta: la traducción que devuelve el autor (copia de nuestro EXCEL con los textos en el otro idioma), sin
/// rehacer los pasos: reglas de texto de su idioma y, celda a celda, el aspecto del mismo cuadro en el otro idioma
/// (petición del usuario, 2026-11-25)
let herramientaTraduccion = PasoMaquetacion(id: 0, titulo: "Igualar traducción",
    detalle: "Para la traducción que devuelve el autor (copia de nuestro EXCEL con los textos en el otro idioma), sin hacer los pasos: aplica las reglas de texto de su idioma y le copia celda a celda el aspecto del mismo cuadro en el otro idioma (la versión más reciente, que será la retocada a mano). Avisa de cifras distintas, textos sin traducir y filas con más o menos líneas",
    icono: "character.bubble", orden: "traduccion")

/// Herramientas: alto de las filas o ancho de las columnas seleccionadas en Excel, a su contenido (petición del usuario,
/// 2026-12-09: fila 16 del IA 1.7_C2 con 28 pt y una línea)
let herramientaAjustarAlto = PasoMaquetacion(id: 0, titulo: "Ajustar alto",
    detalle: "Selecciona en Excel celdas de las filas (varias con ⌘ o arrastrando) y pulsa: cada fila toma el alto de la guía para las líneas que de verdad ocupan sus textos con los anchos de ahora (14, 28, 40 pt…). Deja una versión nueva (⌘← para quitarla)",
    icono: "arrow.up.and.down.text.horizontal", orden: "ajustar_alto")
let herramientaAjustarAncho = PasoMaquetacion(id: 0, titulo: "Ajustar ancho",
    detalle: "Selecciona en Excel celdas de las columnas y pulsa: cada columna toma lo justo para su texto más largo en una línea, en múltiplos de 3 pt (las celdas combinadas con otras columnas no cuentan); avisa si el cuadro se sale de la retícula. Deja una versión nueva (⌘← para quitarla)",
    icono: "arrow.left.and.right.text.vertical", orden: "ajustar_ancho")

/// Herramienta: línea oscura encima de las filas seleccionadas en Excel, para separar conceptos
let herramientaLineaOscura = PasoMaquetacion(id: 0, titulo: "Línea oscura sobre la selección",
    detalle: "Para separar conceptos: selecciona en Excel una celda de cada fila que empieza un concepto nuevo (varias con ⌘) y pulsa aquí; la línea oscura (blanco matiz 5) va encima de esas filas, en todo el ancho del cuadro. Deja una versión nueva (⌘← para quitarla)",
    icono: "line.3.horizontal.decrease", orden: "linea_oscura")

/// Herramienta: color de las líneas de lo seleccionado en Excel, o de sus filas o columnas enteras (petición del
/// usuario, 2026-12-10: muchas líneas que cambiar a mano)
let herramientaColorLineas = PasoMaquetacion(id: 0, titulo: "Color de las líneas",
    detalle: "Selecciona en Excel celdas del cuadro (varias con ⌘), elige dónde y qué líneas (todas, horizontales, verticales o solo la de arriba, abajo, izquierda o derecha), y pulsa un color: cambia el color de sus líneas (también el lado de la celda vecina, que es la misma línea). Deja una versión nueva (⌘← para quitarla)",
    icono: "square.dashed", orden: "color_lineas")

let pasosMaquetacion = [
    PasoMaquetacion(id: 1, titulo: "Retícula, pastilla y textos",
                    detalle: "Retícula y pastilla de la hoja «Cuadro» del archivo de retículas, en A1 y al fondo, con la pastilla en el matiz 1 de la publicación; Cuadro N (Roboto Regular 7 pt) y título (Roboto Medium 8,5 pt) con el marco de la plantilla: letras entre paréntesis, «(cont.)» o «(cont'd)» al final de párrafo en Regular y, si el título ocupa más líneas, la pastilla crece; unidades en Roboto Light 6 pt; FUENTES en Roboto Light 7 pt con las reglas de Gráficos (rótulo, notas con letra, punto final) en el ancho de la plantilla",
                    icono: "square.grid.3x3.topleft.filled", orden: "paso1"),
    PasoMaquetacion(id: 2, titulo: "Celdas",
                    detalle: "Anchos de columna hasta el borde derecho de la retícula: manda la primera columna (su texto más largo en una línea) y las demás, iguales si se puede (las de textos largos ganan ancho si no, las separaciones estrechas no se tocan); celdas en Roboto Light 7,5 pt (lo que iba en negrita, como los TOTAL, en Roboto Medium); alto de fila por líneas: 14 (1), 28 (2), 40 (3), 50 (4); cabecera: la primera a la izquierda y las demás al centro; primera columna a la izquierda con sangrías de 4, 8 o 12 espacios (sin viñetas; «Total» → «TOTAL», también en la cabecera); cifras al centro; textos cortos al centro y largos a la izquierda; centrado en altura, o arriba si la fila lleva textos de 2 o más líneas en los datos; «<34» → «< 34»; el cuadro empieza 4 mm bajo las unidades (o 5 mm bajo la pastilla) y FUENTES va 5 mm bajo el cuadro",
                    icono: "tablecells", orden: "paso2"),
    PasoMaquetacion(id: 3, titulo: "Cabeceras",
                    detalle: "Fondo con el color de la publicación por nivel, desde la fila de abajo: cabecera 1 matiz 1, 2 matiz 2, 3 matiz 3 y 4 sólido (estas dos con el texto en blanco); líneas blancas finas entre celdas y entre niveles; la esquina de la primera columna solo si lleva texto; las columnas estrechas de separación, sin relleno",
                    icono: "rectangle.split.3x1", orden: "paso3"),
    PasoMaquetacion(id: 4, titulo: "Líneas y fondos",
                    detalle: "Líneas horizontales finas en blanco matiz 2 entre filas y oscura (matiz 5) encima de la fila TOTAL; primera columna en blanco matiz 1 con líneas blancas entre todas las filas; títulos de bloque y subtotales en blanco matiz 2; fila TOTAL en matiz 2, o en matiz 5 con el texto en blanco si el matiz 2 ya está usado; columna TOTAL en matiz 2 con línea blanca a la izquierda; columnas de separación sin líneas (salvo en la fila TOTAL). Recuerda: otras líneas oscuras, a mano",
                    icono: "line.3.horizontal", orden: "paso4"),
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
let colaAppleScript = DispatchQueue(label: "es.estudioencuadre.cuadros-excel.applescript")

/// Ejecuta un AppleScript dentro de la app (NSAppleScript), no con `osascript` aparte: lanzar un programa en
/// cada orden a Excel costaba segundos. Los argumentos llegan como `argv`, igual que con `osascript`.
func osascript(_ guion: String, _ argumentos: [String] = [], espera: TimeInterval) async -> (ok: Bool, texto: String) {
    let lista = "{" + argumentos.map(cadenaAS).joined(separator: ", ") + "}"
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

/// Color con el tinte de Excel (luminosidad HLS: + aclara hacia el blanco, − oscurece), como el motor
func matiz(_ hex: String, _ tinte: Double) -> String {
    let v = Int(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
    let r = Double((v >> 16) & 255) / 255, g = Double((v >> 8) & 255) / 255, b = Double(v & 255) / 255
    let mx = max(r, g, b), mn = min(r, g, b)
    var l = (mx + mn) / 2
    var h = 0.0, s = 0.0
    if mx != mn {
        let d = mx - mn
        s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
        if mx == r { h = (g - b) / d + (g < b ? 6 : 0) } else if mx == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
        h /= 6
    }
    l = tinte < 0 ? l * (1 + tinte) : l * (1 - tinte) + tinte
    func canal(_ p: Double, _ q: Double, _ t0: Double) -> Double {
        var t = t0
        if t < 0 { t += 1 }
        if t > 1 { t -= 1 }
        if t < 1 / 6 { return p + (q - p) * 6 * t }
        if t < 1 / 2 { return q }
        if t < 2 / 3 { return p + (q - p) * (2 / 3 - t) * 6 }
        return p
    }
    var rgb = (l, l, l)
    if s > 0 {
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q
        rgb = (canal(p, q, h + 1 / 3), canal(p, q, h), canal(p, q, h - 1 / 3))
    }
    return String(format: "%02X%02X%02X", Int((rgb.0 * 255).rounded()), Int((rgb.1 * 255).rounded()), Int((rgb.2 * 255).rounded()))
}

/// Los matices de la publicación (Resumen cuadros, pág. 22): 1-3 más claros, 4-5 más oscuros. La pastilla es el matiz 1.
let tintesPublicacion: [(nombre: String, tinte: Double)] = [("Sólido", 0), ("Matiz 1", 0.8), ("Matiz 2", 0.6),
                                                             ("Matiz 3", 0.4), ("Matiz 4", -0.25), ("Matiz 5", -0.5)]
func pastillaDe(_ solido: String) -> String { matiz(solido, 0.8) }

let formatoHora: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss"
    return f
}()

/// Un aviso del motor puede acabar en una marca «⟦A5 A6⟧» o «⟦forma:FUENTES⟧» con lo que hay que enseñar en Excel:
/// se quita para mostrarlo y, al pulsar el aviso, Excel selecciona esas celdas o esa forma.
func partirMarca(_ entera: String) -> (texto: String, marca: String?) {
    let linea = sinPropuesta(entera).texto
    guard linea.hasSuffix("⟧"), let r = linea.range(of: " ⟦", options: .backwards) else { return (linea, nil) }
    return (String(linea[..<r.lowerBound]), String(linea[r.upperBound..<linea.index(before: linea.endIndex)]))
}

/// Un aviso con una propuesta sin aplicar (título en mayúsculas…) lleva «⟦aplicar:k⟧»: se quita para mostrarlo y la
/// app pone al lado el botón «Aplicar» (propuesta k del paso del aviso).
func sinPropuesta(_ linea: String) -> (texto: String, propuesta: Int?) {
    guard let r = linea.range(of: #" ⟦aplicar:(\d+)⟧"#, options: .regularExpression) else { return (linea, nil) }
    let k = Int(linea[r].filter(\.isNumber))
    var texto = linea
    texto.removeSubrange(r)
    return (texto, k)
}

/// El texto con lo que cambia entre ⟪ ⟫ (lo marca el motor en la comparación) en rojo y seminegrita, sin los ⟪ ⟫.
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

/// Un aviso con varias entradas («Aviso (corrección…), revísalas: B7 «…» → «…»; A5 «…» → «…»») se parte en su
/// encabezado y la lista de entradas, para enseñarlas una debajo de otra (petición del usuario, 2026-11-18).
/// Las entradas van separadas por «; » o, en las de celdas («B9 «96» → «84», B10 …»), por «, » antes de una
/// celda; nunca dentro de «…», ⟪…⟫ ni paréntesis. Sin encabezado claro o con una sola entrada, no se parte.
func partirLista(_ linea: String) -> (cabecera: String, entradas: [String]) {
    let t = Array(linea)
    // Qué posiciones están fuera de «…», ⟪…⟫ y (…); dentro de «…» y ⟪…⟫ los paréntesis no cuentan
    let cierre: [Character: Character] = ["«": "»", "⟪": "⟫", "(": ")", "⟦": "⟧"]
    var pila: [Character] = [], fuera: [Bool] = []
    for ch in t {
        fuera.append(pila.isEmpty)
        if let ultimo = pila.last, ch == ultimo { pila.removeLast() }
        else if let c = cierre[ch], !(pila.last == "»" || pila.last == "⟫") { pila.append(c) }
    }
    func trozos(_ desde: Int, _ hasta: Int, _ sep: String) -> [(Int, Int)] {
        let s = Array(sep)
        var salida: [(Int, Int)] = [], a = desde, i = desde
        while i < hasta {
            if fuera[i], i + s.count <= hasta, Array(t[i..<i + s.count]) == s {
                salida.append((a, i)); i += s.count; a = i
            } else { i += 1 }
        }
        salida.append((a, hasta))
        return salida
    }
    // ¿Empieza aquí una entrada de celda («B9 «» o «A4 («»)?
    func celdaEn(_ i: Int) -> Bool {
        var j = i
        while j < t.count, t[j].isASCII, t[j].isUppercase { j += 1 }
        guard j > i, j - i <= 3 else { return false }
        let k = j
        while j < t.count, t[j].isASCII, t[j].isNumber { j += 1 }
        guard j > k, j + 1 < t.count, t[j] == " " else { return false }
        return t[j + 1] == "«" || (t[j + 1] == "(" && j + 2 < t.count && t[j + 2] == "«")
    }
    var partes = trozos(0, t.count, "; ")
    if partes.count < 2 {
        var juntas: [(Int, Int)] = []
        for p in trozos(0, t.count, ", ") {
            if juntas.isEmpty || celdaEn(p.0) { juntas.append(p) } else { juntas[juntas.count - 1].1 = p.1 }
        }
        partes = juntas
    }
    let texto = { (a: Int, b: Int) in String(t[a..<b]) }
    guard partes.count >= 2, !texto(partes.last!.0, partes.last!.1).trimmingCharacters(in: .whitespaces).hasSuffix(":")
    else { return (linea, []) }
    // El encabezado acaba donde empieza la primera entrada de celda o, si no hay, tras el último «: »
    let (a0, b0) = partes[0]
    var corte: Int? = (a0..<b0).first { fuera[$0] && ($0 == a0 || t[$0 - 1] == " ") && celdaEn($0) }
    if corte == nil, let dos = (a0..<max(a0, b0 - 1)).last(where: { fuera[$0] && t[$0] == ":" && t[$0 + 1] == " " }) {
        corte = dos + 2
    }
    guard let c = corte, c > a0 else { return (linea, []) }
    let cabecera = texto(a0, c).trimmingCharacters(in: .whitespaces)
    return (cabecera, [texto(c, b0)] + partes.dropFirst().map { texto($0.0, $0.1) })
}

/// Una línea del detalle de una versión, de la comparación o de la lista de avisos (como en Gráficos Excel BdE):
/// ⚠ en rojo los avisos, ⇄ en naranja los cambios de la comparación, diana si lleva marca (al pulsar, Excel
/// selecciona sus celdas o su forma) y, con `version`, el botón «Aplicar» de la propuesta del aviso.
struct FilaDetalle: View {
    @ObservedObject var taller: Taller
    let entera: String
    var color: Color = .accentColor
    var version: Int? = nil

    var body: some View {
        let (linea, marca) = partirMarca(entera)
        let propuesta = sinPropuesta(entera).propuesta
        let aviso = linea.hasPrefix("Aviso")
        let cambio = linea.hasPrefix("Cambio")
        let fila = HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: aviso ? "exclamationmark.triangle.fill" : cambio ? "arrow.left.arrow.right" : "circle.fill")
                .font(.system(size: aviso || cambio ? 10 : 4))
                .foregroundStyle(aviso ? Color.red : cambio ? Color.orange : color)
            TextoAviso(linea: linea, aviso: aviso)
            if marca != nil {
                Image(systemName: "scope").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(aviso ? Color.red : cambio ? Color.orange : color)
            }
        }
        VStack(alignment: .leading, spacing: 4) {
            if let marca {
                Button { taller.verEnExcel(marca) } label: { fila.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .help(marca.hasPrefix("forma:") ? "Seleccionar en Excel la forma «\(marca.dropFirst(6))»"
                          : "Seleccionar en Excel: \(marca.replacingOccurrences(of: " ", with: ", "))")
            } else {
                fila.textSelection(.enabled)
            }
            if let propuesta, let n = version {
                if taller.propuestaAplicada(n, propuesta) {
                    Label("Aplicada", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.green)
                        .padding(.leading, 16)
                } else {
                    Button { taller.aplicarPropuesta(n, propuesta) } label: {
                        Label("Aplicar", systemImage: "checkmark.circle")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.small)
                    .padding(.leading, 16)
                    .disabled(taller.enCurso != nil)
                    .help("Hace el cambio propuesto en una versión nueva (⌘← para quitarlo)")
                }
            }
        }
    }
}

/// El texto de un aviso: de corrido o, si tiene varias entradas, el encabezado y debajo la lista
struct TextoAviso: View {
    let linea: String
    let aviso: Bool

    var body: some View {
        let (cabecera, entradas) = partirLista(linea)
        VStack(alignment: .leading, spacing: 2) {
            Text(conResaltes(entradas.isEmpty ? linea : cabecera))
                .font(.system(size: 11.5, weight: aviso ? .bold : .regular))
                .foregroundStyle(aviso ? Color.red : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
            ForEach(Array(entradas.enumerated()), id: \.offset) { _, entrada in
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("–").font(.system(size: 11.5, weight: aviso ? .bold : .regular))
                        .foregroundStyle(aviso ? Color.red.opacity(0.7) : Color.secondary)
                    Text(conResaltes(entrada))
                        .font(.system(size: 11.5, weight: aviso ? .semibold : .regular))
                        .foregroundStyle(aviso ? Color.red : Color.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                .padding(.leading, 8)
            }
        }
    }
}

func sinResaltes(_ linea: String) -> String {
    linea.replacingOccurrences(of: "⟪", with: "").replacingOccurrences(of: "⟫", with: "")
}

func duracion(_ s: Int) -> String { s < 60 ? "\(s) s" : "\(s / 60) min \(s % 60) s" }

let colorApp = Color(red: 0.13, green: 0.55, blue: 0.36)
/// Color de las marcas de «Recuadro» (gris azulado oscuro de la escala de las cabeceras de los recuadros, #4A6B94)
let colorRecuadro = Color(red: 0.29, green: 0.42, blue: 0.58)
let colorVersiones = Color(red: 0.16, green: 0.47, blue: 0.96)

// MARK: - Taller

@MainActor
final class Taller: ObservableObject {
    @Published var trabajo: URL?
    @Published var idioma = "es"
    /// Hoja del cuadro (la elige el motor al empezar)
    @Published var hoja = ""
    /// El Excel del autor del trabajo abierto: al terminar se abre debajo del EXCEL, para compararlos
    var origenTrabajo: URL?
    @Published var actual = 0
    /// Control «Recuadro» (como en Gráficos Excel BdE): «auto» (lo que detecte el motor: nombre del archivo o de su
    /// carpeta, o la cabecera «Recuadro N» del Excel), «si» o «no»
    @Published var recuadro = "auto"
    @Published var recuadroAuto = false
    @Published var motivoRecuadro = ""
    @Published var pasos: [Paso] = []
    /// El EXCEL terminado que sirve de modelo a este cuadro, para avisar de que hay que igualarlo (petición del
    /// usuario, 2026-11-24: «para que no se nos pase ese punto»)
    @Published var modelo: String?
    /// El mismo cuadro en el otro idioma, si el motor lo encuentra (para «Igualar traducción con otro EXCEL…»)
    @Published var traduccion: String?
    var traduccionRuta: String?
    /// El modelo es el mismo cuadro en el otro idioma, hecho aparte por el autor (otra rejilla): no es una traducción
    /// de nuestro EXCEL; se maqueta con los pasos e «Igualar al modelo» (RecIng LATAM 1_C3, 2026-12-10)
    @Published var modeloOtroIdioma: String?
    /// Libros que la app abrió en Excel solo para comparar (el cuadro del otro idioma): se cierran al cerrar el
    /// trabajo (petición del usuario, 2026-12-02). Al guardar como EXCEL se quedan detrás a propósito (2026-11-25)
    var abiertosParaComparar: [URL] = []
    var igualado: Bool { pasos.contains { $0.titulo == "Igual que el modelo" && $0.n <= actual } }
    /// ¿Igualada ya la traducción (con la encontrada o con otro EXCEL) en la versión elegida?
    var traducida: Bool { pasos.contains { ($0.titulo == "Traducción igualada" || $0.titulo == "Traducción igualada a otro EXCEL") && $0.n <= actual } }
    /// Hay el mismo cuadro en el otro idioma: la traducción prevalece sobre el modelo de la misma serie (la mayoría de
    /// las veces es una traducción; petición del usuario, 2026-12-10)
    var hayTraduccion: Bool { traduccion != nil }

    /// Avisos del paso con ese título en las versiones hasta la elegida (la última vez que se hizo)
    func avisos(de titulo: String) -> [String] {
        (pasos.last { $0.titulo == titulo && $0.n <= actual }?.detalle ?? []).filter { $0.hasPrefix("Aviso") }
    }

    /// La versión del paso con ese título (la última vez que se hizo, hasta la elegida), para ir a ver sus avisos
    func version(de titulo: String) -> Int? {
        pasos.last { $0.titulo == titulo && $0.n <= actual }?.n
    }

    /// Todos los avisos de las versiones hasta la elegida, con su paso: lo que queda por revisar (como en Gráficos
    /// Excel BdE, petición del usuario, 2026-12-02)
    var avisosPendientes: [(paso: String, version: Int, linea: String)] {
        pasos.filter { $0.n >= 1 && $0.n <= actual }.flatMap { p in
            p.detalle.filter { $0.hasPrefix("Aviso") }.map { (paso: "\(p.n). \(p.titulo)", version: p.n, linea: $0) }
        }
    }

    /// Una línea de resumen para la actividad (el detalle está en «Cambios de la versión»: verlo dos veces despista),
    /// con marca para saltar a esa versión
    func resumen(_ detalle: [String], version n: Int) -> String {
        let avisos = detalle.filter { $0.hasPrefix("Aviso") }.count
        let cambios = detalle.count - avisos
        return (avisos > 0 ? "⚠ " : "✓ ") + "\(cambios) cambio\(cambios == 1 ? "" : "s")"
            + (avisos > 0 ? " · \(avisos) aviso\(avisos == 1 ? "" : "s")" : " · sin avisos")
            + " → ver «Cambios de la versión \(n)» ⟦version:\(n)⟧"
    }
    @Published var publicaciones: [Publicacion] = []
    @Published var muestrario: [Muestra] = []
    @Published var publicacion = UserDefaults.standard.string(forKey: "publicacion") ?? "documentos" {
        didSet { UserDefaults.standard.set(publicacion, forKey: "publicacion") }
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
    /// Comparación con el original, hecha sola al terminar el paso 4 (se borra al cambiar de versión: ya no vale)
    @Published var comparacion: [String] = []
    /// Historial de los Excel abiertos, el último primero (como mucho `maximoRecientes`), como en Gráficos Excel BdE
    @Published var recientes: [Reciente] = Taller.leerRecientes()
    /// El original del autor del Excel abierto ahora (para marcarlo en la lista)
    var recienteAbierto: String? {
        guard let t = trabajo else { return nil }
        var base = t.deletingPathExtension().lastPathComponent
        if base.hasSuffix(" maquetado") { base = String(base.dropLast(" maquetado".count)) }
        return t.deletingLastPathComponent().appendingPathComponent(base + ".xlsx").path
    }
    static let maximoRecientes = 30
    /// Clave propia del historial (la de Gráficos Excel BdE es «recientes», en su propia app)
    static let claveRecientes = "recientes_cuadros"

    static func leerRecientes() -> [Reciente] {
        guard let d = UserDefaults.standard.data(forKey: claveRecientes),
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
        if let d = try? JSONEncoder().encode(recientes) { UserDefaults.standard.set(d, forKey: Taller.claveRecientes) }
    }
    /// Hay una versión de la app más nueva que la que está abierta (se ha compilado después de arrancar)
    @Published var appNueva = false
    private let arranque = Date()
    private var ultimaRevision = Date.distantPast

    var motorEncontrado: Bool { FileManager.default.fileExists(atPath: motor.appendingPathComponent("maquetar_cuadros.py").path) }
    var publicacionActual: Publicacion? { publicaciones.first { $0.id == publicacion } }
    var carpetaPasos: URL? { trabajo.map { URL(fileURLWithPath: $0.deletingPathExtension().path + " (pasos)") } }
    var ejecucionVista: Ejecucion? { ejecuciones.first { $0.id == vista } ?? ejecuciones.last }
    var ejecucionEnCurso: Ejecucion? { ejecuciones.first { $0.id == enCurso } }
    var pasoActual: Paso? { pasos.indices.contains(actual) ? pasos[actual] : nil }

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
        case "no": return "Cuadro normal, marcado a mano"
        default: return recuadroAuto ? "Es un recuadro (\(motivoRecuadro))" : "Cuadro normal: no veo «Rec» en el nombre ni la cabecera «Recuadro N»"
        }
    }

    init() {
        // «--abrir <xlsx>»: abre ese trabajo al arrancar (para probar la app sin el diálogo)
        if let i = CommandLine.arguments.firstIndex(of: "--abrir"), i + 1 < CommandLine.arguments.count {
            let url = URL(fileURLWithPath: CommandLine.arguments[i + 1])
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.abrir(url) }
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
        let script = motor.appendingPathComponent("maquetar_cuadros.py").path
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
        let script = motor.appendingPathComponent("maquetar_cuadros.py").path
        let r = await ejecutar("/usr/bin/python3", ["-I", script] + argumentos, espera: 120)
        guard let datos = r.texto.data(using: .utf8),
              let respuesta = try? JSONDecoder().decode(Respuesta.self, from: datos) else {
            anotar(registro, "Error del motor: \(r.texto)")
            return nil
        }
        if !respuesta.ok {
            anotar(registro, "Error: \(respuesta.error ?? "sin detalle")")
            // También a la vista: solo en la actividad parecía que el botón no hacía nada (usuario, 2026-12-10)
            if aviso == nil { aviso = Aviso(titulo: "No se ha podido hacer", texto: respuesta.error ?? "El motor no ha dado detalle.") }
        }
        if let p = respuesta.publicaciones { publicaciones = p }
        if let m = respuesta.muestrario { muestrario = m }
        if publicacionActual == nil, let primera = publicaciones.first { publicacion = primera.id }
        return respuesta.ok ? respuesta : nil
    }

    private func aplicar(_ r: Respuesta) {
        if let t = r.trabajo { trabajo = URL(fileURLWithPath: t) }
        if let o = r.origen { origenTrabajo = URL(fileURLWithPath: o) }
        idioma = r.idioma ?? idioma
        hoja = r.hoja ?? hoja
        actual = r.actual ?? actual
        if r.pasos != nil {
            modelo = r.modelo; traduccion = r.traduccion; traduccionRuta = r.traduccion_ruta; modeloOtroIdioma = r.modelo_otro_idioma
            recuadro = r.recuadro ?? "auto"; recuadroAuto = r.recuadro_auto ?? false; motivoRecuadro = r.motivo_recuadro ?? ""
        }
        pasos = r.pasos ?? pasos
        comparacion = []
        if let m = r.reticula_pt, m.count == 2 { reticula = (m[0], m[1]) }
    }

    // MARK: Archivo

    func elegir() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "xlsx")!]
        panel.message = "El Excel del autor, o su copia «… maquetado.xlsx» para seguir"
        if let ultima = UserDefaults.standard.string(forKey: "carpeta") { panel.directoryURL = URL(fileURLWithPath: ultima) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        abrir(url)
    }

    /// Con el original empieza una maquetación nueva; con la copia «… maquetado.xlsx», o con un original
    /// que ya tiene copia, sigue donde se quedó.
    func abrir(_ url: URL) {
        UserDefaults.standard.set(url.deletingLastPathComponent().path, forKey: "carpeta")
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
            self.anotar(id, "Hoja del cuadro: «\(self.hoja)» (\(r.motivo_hoja ?? "elegida por el motor"))")
            self.anotar(id, "Idioma: \(self.idioma == "en" ? "inglés" : "castellano") (\(r.motivo_idioma ?? "por el nombre del archivo"))")
            return await self.mostrar(id)
        }
    }

    // MARK: Pasos y versiones

    /// Abre `modelo` en Excel con el mismo sitio, zoom y desplazamiento que la ventana de la copia de trabajo y deja
    /// la copia de trabajo delante: uno encima de otro, para pasar de uno a otro y compararlos
    /// Cierra en Excel los libros abiertos solo para comparar, si no tienen cambios sin guardar (si los tienen, se
    /// quedan abiertos y se avisa: pueden ser retoques tuyos)
    private func cerrarAbiertosParaComparar(_ id: UUID) async {
        // «forzar»: el original del autor se cierra siempre sin guardar (la app nunca lo toca; Excel lo da por cambiado
        // solo por recalcular las fórmulas al abrirlo, LATAM con vínculos, y se quedaba abierto: usuario, 2026-12-10)
        let guion = """
        on run argv
            if application "Microsoft Excel" is not running then return "no"
            tell application "Microsoft Excel"
                repeat with i from (count workbooks) to 1 by -1
                    if full name of workbook i is item 1 of argv then
                        if saved of workbook i is false and item 2 of argv is not "forzar" then return "cambios"
                        close workbook i saving no
                        return "si"
                    end if
                end repeat
            end tell
            return "no"
        end run
        """
        var libros = abiertosParaComparar
        if let o = origenTrabajo, !libros.contains(o) { libros.append(o) }
        var conCambios: [URL] = []
        for libro in libros {
            let forzar = libro == origenTrabajo
            let r = await osascript(guion, [libro.path, forzar ? "forzar" : ""], espera: 20).texto
            if r == "si" { anotar(id, "Cerrado en Excel: \(libro.lastPathComponent)") }
            if r == "cambios" { conCambios.append(libro) }
        }
        abiertosParaComparar = []
        // Los demás (el EXCEL del otro idioma…), con cambios sin guardar: pueden ser retoques tuyos o solo el recálculo
        // de Excel; se pregunta en vez de dejarlos abiertos sin más
        if !conCambios.isEmpty {
            let nombres = conCambios.map { "«\($0.lastPathComponent)»" }.joined(separator: ", ")
            anotar(id, "⚠ Siguen abiertos en Excel con cambios sin guardar: \(nombres)")
            pregunta = Pregunta(titulo: "¿Cerrar sin guardar?",
                                texto: "Siguen abiertos en Excel, con cambios sin guardar: \(nombres). Pueden ser retoques tuyos o solo el recálculo de las fórmulas que hace Excel al abrir el libro (los de LATAM, con vínculos a otros libros, quedan siempre así). Si los cierras, se pierden esos cambios.",
                                boton: "Cerrar sin guardar") {
                Task {
                    for libro in conCambios {
                        _ = await osascript(guion, [libro.path, "forzar"], espera: 20)
                    }
                }
            }
        }
    }

    func compararEnExcel(_ trabajo: URL, _ modelo: URL, _ id: UUID, fila: Int? = nil, columna: Int? = nil,
                         que: String = "la traducción") async {
        let guion = """
        on run argv
            set rutaT to item 1 of argv
            set rutaT2 to item 2 of argv
            set rutaM to item 3 of argv
            set nombreM to do shell script "basename " & quoted form of rutaM
            set nombreT to do shell script "basename " & quoted form of rutaT
            set nombreT2 to do shell script "basename " & quoted form of rutaT2
            tell application "Microsoft Excel"
                set wbT to missing value
                repeat with i from 1 to (count workbooks)
                    set f to full name of workbook i
                    set n to name of workbook i
                    if f is rutaT or f is rutaT2 or n is nombreT or n is nombreT2 then set wbT to workbook i
                end repeat
                if wbT is missing value then return "sin trabajo"
                activate object wbT
                set w to active window
                -- Siempre en vista «Normal» (petición del usuario, 2026-12-02)
                try
                    set view of w to normal view
                end try
                set b to bounds of w
                set z to zoom of w
                set fr to scroll row of w
                set fc to scroll column of w
            end tell
            do shell script "open -a 'Microsoft Excel' " & quoted form of rutaM
            tell application "Microsoft Excel"
                set wbM to missing value
                repeat 300 times
                    try
                        repeat with i from 1 to (count workbooks)
                            if name of workbook i is nombreM then set wbM to workbook i
                        end repeat
                    end try
                    if wbM is not missing value then exit repeat
                    delay 0.1
                end repeat
                if wbM is missing value then return "sin modelo"
                activate object wbM
                set w2 to active window
                -- Siempre en vista «Normal» (petición del usuario, 2026-12-02)
                try
                    set view of w2 to normal view
                end try
                try
                    set bounds of w2 to b
                end try
                set zoom of w2 to z
                -- Desplazado a donde empieza el cuadro del autor, si se sabe; si no, como la copia de trabajo
                if (item 4 of argv) is not "" then
                    set fr to (item 4 of argv) as integer
                    set fc to (item 5 of argv) as integer
                end if
                try
                    set scroll row of w2 to fr
                    set scroll column of w2 to fc
                end try
                activate object wbT
            end tell
            return "ok"
        end run
        """
        let r = await osascript(guion, [trabajo.path, Taller.copiaB(trabajo).path, modelo.path,
                                        fila.map(String.init) ?? "", columna.map(String.init) ?? ""], espera: 40)
        anotar(id, r.texto.contains("ok") ? "Abierto en Excel para comparar, detrás de \(que) y con el mismo zoom: \(modelo.lastPathComponent)"
                                          : "No he podido abrir en Excel \(modelo.lastPathComponent) (\(r.texto))")
    }

    /// «Igualar al modelo» con «Elegir otro…» o sin modelo encontrado: el modelo, elegido a mano (la versión retocada fuera de la app, esté donde esté;
    /// petición del usuario, 2026-11-25)
    func igualarAOtro(_ paso: PasoMaquetacion = herramientaModelo) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "xlsx")!]
        panel.message = "El EXCEL al que igualar este cuadro (por ejemplo, el mismo cuadro en el otro idioma, retocado a mano)"
        if let origen = origenTrabajo { panel.directoryURL = origen.deletingLastPathComponent() }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        hacer(paso, extra: [url.path])
    }

    /// «Igualar traducción con otro EXCEL…» (único botón de traducción desde 2026-12-02, petición del usuario): si el
    /// motor ha encontrado el mismo cuadro en el otro idioma, pregunta si igualar con él o elegir otro; si no, abre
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
        alerta.informativeText = "He encontrado el mismo cuadro ya terminado:\n«\(encontrado)»"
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
        guard let encontrada = traduccion else {
            igualarAOtro(herramientaTraduccion)
            return
        }
        let alerta = NSAlert()
        alerta.messageText = "Igualar traducción"
        let carpeta = traduccionRuta.map { URL(fileURLWithPath: $0).deletingLastPathComponent().path } ?? ""
        alerta.informativeText = "He encontrado el mismo cuadro en el otro idioma:\n«\(encontrada)»\n\nEn la carpeta:\n\(carpeta)"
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
        let lanzar = {
            self.tarea(paso.id > 0 ? "\(paso.id). \(paso.titulo)" : paso.titulo) { id in
                // Lo retocado a mano en Excel no se pierde: se guarda y pasa a ser la versión de la que parte el paso
                guard await self.recogerAMano(id, trabajo) else { return false }
                guard let r = await self.llamarMotor([paso.orden, trabajo.path, self.publicacion] + extra, registro: id) else { return false }
                self.aplicar(r)
                // En la actividad, solo el resumen: el detalle está en «Cambios de la versión»
                if let p = self.pasoActual { self.anotar(id, self.resumen(p.detalle, version: p.n)) }
                let hecho = await self.mostrar(id)
                // Al terminar el último paso (o igualar, o probar otra letra), lo que dibuja Excel de verdad: textos y
                // cifras enteros, sin «###»
                if hecho, Taller.ordenesConComprobacion.contains(paso.orden) {
                    await self.comprobarEnExcel(id, trabajo)
                    // Y la comparación con el original; en Excel, el original debajo (en las traducciones va debajo el
                    // EXCEL del otro idioma, como hasta ahora)
                    await self.compararConOriginal(id, trabajo, superponer: paso.orden != "traduccion")
                }
                // Traducción igualada: el modelo usado (el EXCEL o el retocado elegido), en Excel encima de la traducción
                // con el mismo sitio y zoom, para compararlos (petición del usuario, 2026-11-25)
                if hecho, paso.orden == "traduccion", let m = r.modelo_usado {
                    await self.compararEnExcel(trabajo, URL(fileURLWithPath: m), id)
                    if !self.abiertosParaComparar.contains(URL(fileURLWithPath: m)) {
                        self.abiertosParaComparar.append(URL(fileURLWithPath: m))
                    }
                }
                // Hecho «Líneas y fondos» de un cuadro con modelo: que no se pase igualarlo
                if hecho, paso.orden == "paso4", let t = self.traduccion, !self.traducida, !self.igualado {
                    // (la traducción prevalece sobre el modelo, 2026-12-10)
                    self.anotar(id, "Este cuadro está en el otro idioma: «\(t)». Falta «Igualar traducción»")
                } else if hecho, paso.orden == "paso4", let m = self.modelo, !self.igualado {
                    let otroIdioma = self.modeloOtroIdioma != nil
                    self.anotar(id, "Este cuadro tiene modelo: «\(m)»\(otroIdioma ? " (el mismo cuadro en el otro idioma)" : ""). Falta «Igualar al modelo»")
                    self.aviso = Aviso(titulo: otroIdioma ? "Es el mismo cuadro en el otro idioma" : "Este cuadro tiene un modelo",
                                       texto: otroIdioma
                                       ? "«\(m)» es este cuadro en el otro idioma, pero el autor lo ha hecho aparte, con otra rejilla (filas o columnas en otro sitio): no es una traducción de ese EXCEL. Pulsa «Igualar al modelo», que casa las filas por sus textos y copia sus anchos, altos y formatos (con tus retoques a mano). Lo que no haya en el modelo (filas de separación, filas de más) revísalo a mano."
                                       : "«\(m)» es el mismo cuadro ya terminado. Pulsa «Igualar al modelo» para copiar sus anchos, altos y formatos (con tus retoques a mano) antes de guardar.")
                }
                return hecho
            }
        }
        if actual + 1 < pasos.count {
            pregunta = Pregunta(titulo: "Hay versiones por delante",
                                texto: "Si haces «\(paso.titulo)» desde la versión \(actual), se descartan las posteriores.",
                                boton: "Hacerlo", hacer: lanzar)
        } else {
            lanzar()
        }
    }

    /// Los pasos y herramientas tras los que se comprueba en Excel lo que dibuja: el último paso y los que rehacen o
    /// cambian el cuadro terminado (anchos, letra, formatos)
    static let ordenesConComprobacion: Set<String> = ["paso4", "modelo", "traduccion", "letra7", "letra65", "letra6"]

    /// Comprobación final (como en Gráficos Excel BdE, petición del usuario, 2026-12-02): Excel exporta a PDF la hoja
    /// del cuadro del libro abierto y el motor mira que se vean enteros los textos y las cifras de sus celdas (Excel
    /// corta sin avisar el texto que no cabe en la celda y pone «###» en la cifra que no cabe en la columna). El PDF va
    /// a la carpeta de Office, donde Excel escribe sin pedir permiso; si macOS pregunta si la app puede leer datos de
    /// otras apps, hay que permitirlo.
    func comprobarEnExcel(_ id: UUID, _ trabajo: URL) async {
        let carpetaOffice = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/UBF8T346G9.Office")
        let pdf = carpetaOffice.appendingPathComponent("Cuadros Excel BdE comprobacion.pdf")
        try? FileManager.default.removeItem(at: pdf)
        let guion = """
        on run argv
            tell application "Microsoft Excel"
                repeat with i from 1 to (count workbooks)
                    set n to full name of workbook i
                    if n is item 1 of argv or n is item 2 of argv then
                        -- La hoja del cuadro (la elige el motor); si no está, la primera
                        set hoja to missing value
                        try
                            set hoja to worksheet (item 4 of argv) of workbook i
                            get name of hoja
                        on error
                            set hoja to worksheet 1 of workbook i
                        end try
                        save as hoja filename (item 3 of argv) file format PDF file format
                        return "ok"
                    end if
                end repeat
            end tell
            return "sin libro"
        end run
        """
        let r = await osascript(guion, [trabajo.path, Taller.copiaB(trabajo).path, pdf.path, hoja], espera: 60)
        guard r.texto == "ok", let documento = PDFDocument(url: pdf) else {
            anotar(id, "Aviso: comprobación en Excel: no he podido exportar el cuadro a PDF para comprobarlo (\(r.texto.isEmpty ? "sin PDF" : r.texto))")
            aviso = Aviso(titulo: "No se ha podido comprobar en Excel",
                          texto: "Excel no ha exportado el cuadro a PDF (\(r.texto.isEmpty ? "sin PDF" : r.texto)): no sé si se ven enteros los textos y las cifras de las celdas. Míralo en Excel.")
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
        for linea in c.comprobacion ?? [] { anotar(id, limpiarMarcas(linea)) }
        // Lo que Excel no dibuja, en una ventana de aviso (como en Gráficos Excel BdE)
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
    /// no es la versión de la que partía (retoques a mano de anchos, altos, formatos, textos…), el motor la guarda como
    /// versión «Cambios a mano en Excel» y el paso parte de ella (como en Gráficos Excel BdE, petición del usuario,
    /// 2026-12-02). Falso si no se pudo.
    func recogerAMano(_ id: UUID, _ trabajo: URL) async -> Bool {
        await reponerVista(trabajo)
        if excel {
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

    /// Si se ha abierto el Excel que no era: se cierra el trabajo sin salir de la app (como en Gráficos Excel BdE,
    /// petición del usuario, 2026-12-02). Se cierra en Excel sin guardar y se borra lo que ha generado la app para él
    /// (las dos copias de trabajo y la carpeta «(pasos)»); el Excel del autor no se toca. La app vuelve a «Elegir Excel…».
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
                self.origenTrabajo = nil
                self.modelo = nil
                self.modeloOtroIdioma = nil
                self.traduccion = nil
                self.pasos = []
                self.actual = 0
                self.comparacion = []
                self.anotar(id, "Listo: elige otro Excel")
                return true
            }
        }
    }

    /// Volver a empezar desde el original del autor: se borran todas las versiones (se pregunta antes) y la
    /// copia de trabajo vuelve a ser la copia exacta.
    func reiniciar() {
        guard let trabajo, !pasos.isEmpty else { return }
        pregunta = Pregunta(titulo: "¿Reiniciar desde el original?",
                            texto: "Se cierra la copia en Excel sin guardar y se borra todo lo generado: las copias de trabajo («maquetado» y «maquetado (2)») y la carpeta «(pasos)» con todas las versiones. Después se empieza de nuevo desde el Excel del autor, como la primera vez. El original no se toca. No se puede deshacer.",
                            boton: "Reiniciar") {
            self.tarea("Reiniciar desde el original") { id in
                await self.cerrarEnExcel(trabajo)
                guard let r = await self.llamarMotor(["reiniciar", trabajo.path], registro: id) else { return false }
                self.aplicar(r)
                if let b = r.borrados, !b.isEmpty { self.anotar(id, "Borrado: " + b.joined(separator: ", ")) }
                self.anotar(id, "Empezado de nuevo: copia exacta del original (versión 00)")
                return await self.mostrar(id)
            }
        }
    }

    // MARK: Terminar

    /// Compara la copia de trabajo (lo guardado: la más reciente de las dos) con el Excel del autor: textos y
    /// cifras, no la colocación. Avisa de lo que falta y de lo que ha cambiado. No crea versión. La hace sola la app al
    /// terminar el paso 4 (y al igualar o probar otra letra), como Gráficos al terminar el paso 5; antes era el botón
    /// «Comparar con el original» (petición del usuario, 2026-12-09). Con `superponer`, en Excel el original del autor
    /// debajo de la copia de trabajo, en el mismo sitio y con el mismo zoom, desplazado a donde empieza su cuadro
    func compararConOriginal(_ id: UUID, _ trabajo: URL, superponer: Bool) async {
        guard let r = await llamarMotor(["comparar", trabajo.path], registro: id) else { return }
        comparacion = r.comparacion ?? []
        if let c = r.comparado, let o = r.original {
            anotar(id, "Comparación: «\(URL(fileURLWithPath: c).lastPathComponent)» (lo guardado) frente a «\(URL(fileURLWithPath: o).lastPathComponent)»")
        }
        let avisos = comparacion.filter { $0.hasPrefix("Aviso") }.count
        anotar(id, (avisos > 0 ? "⚠ \(avisos) aviso\(avisos == 1 ? "" : "s") de la comparación" : "✓ Comparación sin avisos")
                   + " → ver «Comparación con el original», en la tarjeta «Terminar»")
        if superponer, excel, r.original_autor == true, let o = r.original {
            let original = URL(fileURLWithPath: o)
            let ancla = r.ancla_original?.count == 2 ? r.ancla_original! : [1, 1]
            await compararEnExcel(trabajo, original, id, fila: ancla[0], columna: ancla[1], que: "el original del autor")
            if !abiertosParaComparar.contains(original) { abiertosParaComparar.append(original) }
        }
    }

    /// Nombre que tendrá el resultado: el del original con «ORIGINALES»/«ORIGINAL» cambiado por «EXCEL», o con
    /// « EXCEL» al final (si ya existe, el motor le pone « (2)»…) (petición del usuario, 2026-11-18; antes «TERMINADO»)
    var nombreTerminado: String {
        guard let trabajo else { return "" }
        var base = trabajo.deletingPathExtension().lastPathComponent
        if base.hasSuffix(" maquetado") { base = String(base.dropLast(" maquetado".count)) }
        if base.range(of: #"\bORIGINALES\b"#, options: .regularExpression) != nil {
            base = base.replacingOccurrences(of: #"\bORIGINALES\b"#, with: "EXCEL", options: .regularExpression)
        } else if base.range(of: #"\bORIGINAL\b"#, options: .regularExpression) != nil {
            base = base.replacingOccurrences(of: #"\bORIGINAL\b"#, with: "EXCEL", options: .regularExpression)
        } else if base.range(of: #"\bEXCEL$"#, options: .regularExpression) == nil {
            base += " EXCEL"
        }
        // Traducción igualada (en la versión elegida): «… EXCEL TRADUCIDO» (petición del usuario, 2026-11-25)
        if pasos.contains(where: { $0.titulo.hasPrefix("Traducción igualada") && $0.n <= actual }) { base += " TRADUCIDO" }
        return base + ".xlsx"
    }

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
        guard let trabajo, enCurso == nil else { return }
        // Retícula oculta o fondo de vista puestos: se avisa antes de guardar; los EXCEL se guardan siempre con la
        // retícula a la vista y sin color de fondo (petición del usuario, 2026-12-10)
        if reticulaOculta || fondoPuesto {
            let que = [reticulaOculta ? "la retícula está oculta" : nil, fondoPuesto ? "está puesto el color de fondo (#\(colorFondoVista))" : nil]
                .compactMap { $0 }.joined(separator: " y ")
            pregunta = Pregunta(titulo: "Antes de guardar: \(que)",
                                texto: "Los EXCEL se guardan siempre con la retícula a la vista y sin ningún color de fondo. Se vuelve a poner la retícula y se quita el fondo en Excel, y se sigue con «Guardar como EXCEL».",
                                boton: "Reponer y seguir") {
                Task {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    await self.reponerVista(trabajo)
                    self.terminar()
                }
            }
            return
        }
        Task {
            await self.reponerVista(trabajo)
            let estado = await osascript(Taller.guionGuardado, [trabajo.path, Taller.copiaB(trabajo).path], espera: 10)
            if estado.texto.contains("sin guardar") {
                // Excel marca el libro como cambiado también al recalcular las fórmulas al abrirlo (LATAM: cientos de
                // vínculos a otros libros), sin que el usuario toque nada: se ofrece guardarlo desde aquí y seguir
                // (petición del usuario, 2026-11-20; antes había que ir a Excel y pulsar ⌘S)
                self.pregunta = Pregunta(titulo: "El libro tiene cambios sin guardar en Excel",
                                         texto: "Pueden ser tuyos o solo el recálculo de las fórmulas que Excel hace al abrir el libro (los cuadros con vínculos a otros libros quedan siempre así). Se guarda el libro en Excel tal como está y se sigue con «Guardar como EXCEL».",
                                         boton: "Guardar en Excel y seguir") {
                    Task {
                        let guardado = await osascript(Taller.guionGuardar, [trabajo.path, Taller.copiaB(trabajo).path], espera: 30)
                        guard guardado.texto.contains("ok") else {
                            self.aviso = Aviso(titulo: "No he podido guardar el libro en Excel",
                                               texto: "Guárdalo en Excel (⌘S) y vuelve a pulsar «Guardar como EXCEL». (\(guardado.texto))")
                            return
                        }
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        self.confirmarTerminar(trabajo)
                    }
                }
                return
            }
            self.confirmarTerminar(trabajo)
        }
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

    private func confirmarTerminar(_ trabajo: URL) {
        // Con traducción y sin igualar: se pregunta antes; prevalece sobre el modelo (petición del usuario, 2026-12-10)
        if let t = traduccion, !traducida, !igualado {
            pregunta = Pregunta(titulo: "Falta «Igualar traducción»",
                                texto: "Este cuadro está en el otro idioma («\(t)») y no se ha igualado la traducción. Si guardas así, puede no quedar igual que el cuadro del otro idioma.",
                                boton: "Guardar sin igualar") {
                Task {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    self.confirmarSinModelo(trabajo)
                }
            }
            return
        }
        // Con modelo y sin igualar: se pregunta antes (petición del usuario, 2026-11-24)
        if let m = modelo, !igualado, !traducida {
            pregunta = Pregunta(titulo: "Falta «Igualar al modelo»",
                                texto: "Este cuadro tiene modelo («\(m)») y no se ha igualado. Si guardas así, puede no quedar igual que el mismo cuadro de los otros países.",
                                boton: "Guardar sin igualar") {
                Task {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    self.confirmarSinModelo(trabajo)
                }
            }
            return
        }
        confirmarSinModelo(trabajo)
    }

    private func confirmarSinModelo(_ trabajo: URL) {
        do {
            self.pregunta = Pregunta(titulo: "¿Guardar como EXCEL?",
                                     texto: "Se guarda «\(self.nombreTerminado)» junto al original (si ya existe, no se pisa: se añade « (2)») y se cierran en Excel la copia de trabajo y el original del autor. Se borran la copia de trabajo, su copia « (2)» y la carpeta «(pasos)» con todas las versiones. El original del autor no se toca. No se puede deshacer.",
                                     boton: "Guardar y borrar") {
                self.tarea("Guardar como EXCEL") { id in
                    await self.cerrarEnExcel(trabajo)
                    guard let r = await self.llamarMotor(["terminar", trabajo.path], registro: id),
                          let hecho = r.terminado else { return false }
                    let url = URL(fileURLWithPath: hecho)
                    self.anotar(id, "Guardado: \(url.lastPathComponent)")
                    if let v = r.vista, !v.isEmpty {
                        self.anotar(id, "⚠ El libro estaba guardado con la vista de la app: " + v.joined(separator: " y ") + " en el EXCEL (siempre con la retícula a la vista y sin color de fondo)")
                    }
                    // Fuera de Excel también lo abierto para comparar: el original del autor y, en las traducciones,
                    // el EXCEL del otro idioma (sin guardar: no se tocan). Ya no se abre el resultado: los libros se
                    // superponen al comparar, al terminar el paso 4, como en Gráficos (petición del usuario, 2026-12-09)
                    await self.cerrarAbiertosParaComparar(id)
                    (r.borrados ?? []).forEach { self.anotar(id, "Borrado: \($0)") }
                    self.trabajo = nil
                    self.modelo = nil
                    self.modeloOtroIdioma = nil
                    self.traduccion = nil
                    self.pasos = []
                    self.actual = 0
                    self.comparacion = []
                    if !self.excel { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    return true
                }
            }
        }
    }

    /// Tras cada cambio, la copia de trabajo recargada en Excel, a la derecha de la app y encuadrada en el cuadro.
    /// Las copias de trabajo son dos, «X maquetado.xlsx» y «X maquetado (2).xlsx», con la misma versión: al
    /// cambiar de versión, Excel abre la que no está abierta antes de cerrar la otra, y su ventana no desaparece
    /// (Excel no puede abrir dos veces el mismo archivo ni dos libros que se llamen igual).
    /// La posición y el tamaño de la ventana guardados en el libro (workbookView de xl/workbook.xml, en
    /// veinteavos de punto) pasan a ser `sitio` = {izquierda, arriba, derecha, abajo}.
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
        let anchoApp = min(max(980, zona.width * 0.42), zona.width - 640)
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
    /// hoja del cuadro, a la derecha de la app y con el zoom justo para ver la retícula entera desde A1. Siempre el
    /// mismo archivo: Excel (aislado) pide permiso por archivo, y con archivos nuevos en cada paso lo pedía cada vez
    /// con una ventana «Abrir» que el Organizador visual escondía. Sin `recargar` solo coloca y encuadra.
    private func mostrarEnExcel(_ id: UUID, recargar: Bool) async -> Bool {
        guard let paso = pasoActual, let ruta = trabajo else { return false }
        // La segunda copia, con la misma versión: es la que se abre si la primera está abierta
        if recargar { try? Data(contentsOf: ruta).write(to: Taller.copiaB(ruta)); reticulaOculta = false; fondoPuesto = false }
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
        let guion = """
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
                -- La hoja del cuadro (la elige el motor); si no está, la primera
                try
                    activate object worksheet (item 14 of argv) of wb
                on error
                    activate object worksheet 1 of wb
                end try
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
                   : "Excel tarda: si muestra una ventana «Abrir», pide permiso para «\(ruta.lastPathComponent)». Pulsa «Conceder acceso». Para que no lo pida más, da permiso a «Cuadros Excel BdE» en Ajustes del Sistema → Privacidad y seguridad → Accesibilidad.")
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
                                   comoFinder ? "si" : "no", self.hoja],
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
            anotar(id, "Organizador visual activado: para ver Excel junto a la app, da permiso a «Cuadros Excel BdE» en Ajustes del Sistema → Privacidad y seguridad → Accesibilidad. Mientras tanto, arrastra la ventana de Excel desde la tira de la izquierda hasta la app.")
        }
        guard r.ok else {
            anotar(id, "⚠ Excel no abrió la copia (\(r.texto)).")
            return false
        }
        if let z = Int(r.texto) {
            zoomExcel = (sitio, z)
            anotar(id, "En Excel: versión \(paso.n) · hoja «\(self.hoja)» al \(z) %")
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

    func verEnExcel() {
        tarea("Ver en Excel") { id in await self.mostrarEnExcel(id, recargar: false) }
    }

    /// Línea oscura encima de las filas que estén seleccionadas en Excel (en la copia de trabajo abierta)
    func lineaOscura() { conSeleccion(herramientaLineaOscura) }

    /// Una herramienta del motor sobre lo seleccionado en Excel (en la copia de trabajo abierta): línea oscura, ajustar
    /// alto o ancho (petición del usuario, 2026-12-09)
    func conSeleccion(_ herramienta: PasoMaquetacion, extra: [String] = []) {
        guard let trabajo else { return }
        let guion = """
        on run argv
            tell application "Microsoft Excel"
                set wb to missing value
                repeat with i from 1 to (count workbooks)
                    if full name of workbook i is item 1 of argv or full name of workbook i is item 2 of argv then set wb to workbook i
                end repeat
                if wb is missing value then return "sin libro"
                activate object wb
                return get address of selection
            end tell
        end run
        """
        tarea(herramienta.titulo) { id in
            let r = await osascript(guion, [trabajo.path, Taller.copiaB(trabajo).path], espera: 15)
            guard r.ok, r.texto != "sin libro", !r.texto.isEmpty else {
                self.anotar(id, r.texto == "sin libro" ? "⚠ La copia de trabajo no está abierta en Excel: pulsa «Colocar Excel»."
                                                     : "⚠ No he podido leer la selección de Excel (\(r.texto)).")
                return false
            }
            self.anotar(id, "Selección en Excel: \(r.texto.replacingOccurrences(of: "$", with: ""))")
            guard await self.recogerAMano(id, trabajo) else { return false }
            guard let resp = await self.llamarMotor([herramienta.orden, trabajo.path, self.publicacion, r.texto] + extra, registro: id) else { return false }
            self.aplicar(resp)
            if let p = self.pasoActual { self.anotar(id, self.resumen(p.detalle, version: p.n)) }
            return await self.mostrar(id)
        }
    }

    /// ¿Está ya aplicada la propuesta k del paso n en la versión actual?
    func propuestaAplicada(_ n: Int, _ k: Int) -> Bool {
        pasos.prefix(actual + 1).contains { $0.aplica?.contains("\(n):\(k)") ?? false }
    }

    /// Aplica la propuesta de un aviso (título en minúsculas…) como una versión nueva y la enseña en Excel
    func aplicarPropuesta(_ n: Int, _ k: Int) {
        guard let trabajo else { return }
        tarea("Aplicar la propuesta") { id in
            guard await self.recogerAMano(id, trabajo) else { return false }
            guard let resp = await self.llamarMotor(["aplicar", trabajo.path, self.publicacion, "\(n):\(k)"], registro: id) else { return false }
            self.aplicar(resp)
            if let p = self.pasoActual { self.anotar(id, self.resumen(p.detalle, version: p.n)) }
            return await self.mostrar(id)
        }
    }

    /// Selecciona en Excel (en el libro abierto, hoja del cuadro) las celdas o la forma de un aviso, sin tocar el archivo
    func verEnExcel(_ marca: String) {
        // Desde la actividad: ir a esa versión, que enseña sus cambios y avisos
        if marca.hasPrefix("version:"), let n = Int(marca.dropFirst("version:".count)) {
            if n != actual { ir(n) }
            return
        }
        guard let ruta = trabajo else { return }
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
                if que starts with "forma:" then
                    select (shape (text 7 thru -1 of que) of h)
                else
                    -- Varias celdas: el Excel en castellano las separa con «;»; en otros idiomas, con «,»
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
                end if
                -- Delante: con Excel detrás, la selección se dibuja en gris muy suave y no se ve
                activate
                return "ok"
            end tell
        end run
        """
        let celdas = marca.hasPrefix("forma:") ? marca : marca.replacingOccurrences(of: " ", with: ";")
        Task {
            let r = await osascript(guion, [ruta.path, Taller.copiaB(ruta).path, hoja, celdas], espera: 15)
            if !r.ok || r.texto == "sin libro" {
                aviso = Aviso(titulo: "No se puede enseñar en Excel",
                              texto: r.texto == "sin libro" ? "La copia de trabajo no está abierta en Excel: pulsa «Colocar Excel»."
                                                           : "Excel no ha podido seleccionarlo (\(r.texto)).")
            }
        }
    }

    func colocarExcel() {
        tarea("Colocar Excel") { id in await self.mostrarEnExcel(id, recargar: false) }
    }

    // MARK: Vista en Excel: retícula y fondo (como en Gráficos Excel BdE; petición del usuario, 2026-12-09)

    /// Solo para verlo en el Excel abierto: no deja versión; al cambiar de versión Excel recarga y vuelve a como estaba
    @Published var reticulaOculta = false
    @Published var fondoPuesto = false

    /// El color del fondo: el de la página de los recuadros de la publicación o, si no lo tiene, su pastilla
    var colorFondo: String {
        guard let p = publicacionActual else { return "F2F2F2" }
        return (p.fondo_recuadro ?? pastillaDe(p.color)).uppercased()
    }

    /// El color con el que se ve el fondo en Excel: el de la página, salvo si es casi blanco (LATAM, #F9F8F9), que no
    /// deja distinguir las celdas transparentes de las blancas: entonces un amarillo claro, que contrasta con las líneas grises y la cabecera (petición del usuario, 2026-12-10)
    var colorFondoVista: String {
        let hex = colorFondo
        guard let v = UInt32(hex, radix: 16) else { return hex }
        let canales = [(v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF]
        return canales.allSatisfy { $0 >= 0xF0 } ? "FFE999" : hex
    }

    private static let guionVista = """
    on run argv
        tell application "Microsoft Excel"
            set wb to missing value
            repeat with i from 1 to (count workbooks)
                if full name of workbook i is item 1 of argv or full name of workbook i is item 2 of argv then set wb to workbook i
            end repeat
            if wb is missing value then return "sin libro"
            try
                set ws to worksheet (item 3 of argv) of wb
            on error
                set ws to active sheet of wb
            end try
            set accion to item 4 of argv
            -- Solo para verlo: el libro no queda «sin guardar» por esto (si no, la app lo tomaría por un cambio a mano)
            set g to saved of wb
            if accion starts with "reticula" then
                try
                    set r to shape "Retícula" of ws
                on error
                    return "sin retícula"
                end try
                set visible of r to (accion is "reticula_mostrar")
            else if accion is "fondo_poner" then
                -- Imagen de fondo de la hoja: va por detrás de las celdas; las que tienen relleno la tapan
                try
                    set background picture ws picture file name (item 5 of argv)
                on error
                    set background picture ws picture file name ((POSIX file (item 5 of argv)) as text)
                end try
            else
                try
                    set background picture ws picture file name ""
                end try
            end if
            set saved of wb to g
            return "ok"
        end tell
    end run
    """

    /// Un PNG del color, en la carpeta de Office (Excel la lee sin pedir permiso)
    private func pngFondo(_ hex: String) -> URL? {
        let carpeta = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Group Containers/UBF8T346G9.Office")
        let url = carpeta.appendingPathComponent("Cuadros Excel BdE fondo \(hex).png")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        guard let v = UInt32(hex, radix: 16),
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        let c = NSColor(deviceRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        for x in 0..<16 { for y in 0..<16 { rep.setColor(c, atX: x, y: y) } }
        guard let datos = rep.representation(using: .png, properties: [:]), (try? datos.write(to: url)) != nil else { return nil }
        return url
    }

    private func vistaExcel(_ id: UUID, _ accion: String, _ png: String = "") async -> String {
        guard let ruta = trabajo else { return "sin libro" }
        let r = await osascript(Taller.guionVista, [ruta.path, Taller.copiaB(ruta).path, hoja, accion, png], espera: 20)
        guard r.ok else {
            anotar(id, "⚠ Excel no respondió (\(r.texto)).")
            return "error"
        }
        if r.texto == "sin libro" { anotar(id, "⚠ La copia de trabajo no está abierta en Excel: pulsa «Colocar Excel».") }
        return r.texto
    }

    func alternarReticula() {
        let ocultar = !reticulaOculta
        tarea(ocultar ? "Ocultar retícula" : "Mostrar retícula") { id in
            let r = await self.vistaExcel(id, ocultar ? "reticula_ocultar" : "reticula_mostrar")
            if r == "sin retícula" { self.anotar(id, "⚠ No encuentro la retícula en la hoja (se pone en el paso 1).") }
            guard r == "ok" else { return false }
            self.reticulaOculta = ocultar
            self.anotar(id, ocultar ? "Retícula oculta en Excel, solo para verlo: no guardes el libro (⌘S) así; «Mostrar retícula» o cambiar de versión la vuelve a poner."
                                    : "Retícula otra vez a la vista.")
            return true
        }
    }

    func alternarFondo() {
        let poner = !fondoPuesto
        let hex = colorFondoVista
        let casiBlanco = hex != colorFondo
        tarea(poner ? "Fondo de la publicación" : "Quitar el fondo") { id in
            var png = ""
            if poner {
                guard let u = self.pngFondo(hex) else {
                    self.anotar(id, "⚠ No he podido crear la imagen del fondo en la carpeta de Office.")
                    return false
                }
                png = u.path
            }
            let r = await self.vistaExcel(id, poner ? "fondo_poner" : "fondo_quitar", png)
            guard r == "ok" else { return false }
            self.fondoPuesto = poner
            self.anotar(id, poner ? "Fondo #\(hex) detrás de las celdas, solo para verlo: las celdas transparentes lo dejan ver, como el fondo del recuadro en la página; las que tienen relleno lo tapan."
                                  + (casiBlanco ? " (El de la página, #\(self.colorFondo), es casi blanco: se enseña en amarillo claro para distinguir las celdas transparentes de las blancas y de las líneas grises.)" : "")
                                  + " No guardes el libro (⌘S) así; «Quitar fondo» o cambiar de versión lo quita."
                                  : "Fondo quitado.")
            return true
        }
    }

    /// Antes de guardar lo hecho a mano en Excel (un paso, una herramienta, Terminar): retícula a la vista y sin fondo,
    /// para que no se guarden así
    func reponerVista(_ ruta: URL) async {
        if reticulaOculta {
            _ = await osascript(Taller.guionVista, [ruta.path, Taller.copiaB(ruta).path, hoja, "reticula_mostrar", ""], espera: 20)
            reticulaOculta = false
        }
        if fondoPuesto {
            _ = await osascript(Taller.guionVista, [ruta.path, Taller.copiaB(ruta).path, hoja, "fondo_quitar", ""], espera: 20)
            fondoPuesto = false
        }
    }

    // MARK: Publicaciones

    func nuevaPublicacion() {
        editando = Publicacion(id: "", nombre: "", color: "808080", tema: nil)
    }

    func guardar(_ p: Publicacion) {
        tarea(p.id.isEmpty ? "Nueva publicación: \(p.nombre)" : "Publicación: \(p.nombre)") { id in
            guard let datos = try? JSONEncoder().encode(p), let json = String(data: datos, encoding: .utf8),
                  let r = await self.llamarMotor(["guardar_publicacion", json], registro: id) else { return false }
            if let nueva = r.publicacion { self.publicacion = nueva }
            self.anotar(id, "Guardada: \(p.nombre) · color #\(p.color) · pastilla #\(pastillaDe(p.color)) · paleta \(p.tema ?? "ninguna")")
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
                        // Retoques y, a su lado, Terminar (como en Gráficos Excel BdE; petición del usuario, 2026-12-09)
                        HStack(alignment: .top, spacing: 14) {
                            TarjetaRetoques(taller: taller)
                            TarjetaTerminar(taller: taller)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 18)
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
                    Image(systemName: "tablecells").foregroundStyle(.white).font(.system(size: 17, weight: .semibold))
                }
                .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Cuadros Excel BdE").font(.system(size: 15, weight: .bold))
                    Text("Del Excel del autor al cuadro").font(.system(size: 11)).foregroundStyle(.secondary)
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
                        HStack(spacing: 0) {
                            ForEach(tintesPublicacion, id: \.nombre) { t in
                                Rectangle().fill(colorHex(matiz(p.color, t.tinte))).frame(width: 9, height: 18)
                            }
                        }
                        .overlay(Rectangle().strokeBorder(Color.primary.opacity(0.15)))
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Color #\(p.color) · pastilla #\(pastillaDe(p.color))").font(.system(size: 11, weight: .medium))
                            Text("Paleta: \(p.tema ?? "ninguna")").font(.system(size: 10.5)).foregroundStyle(.secondary)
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
                        if let t = taller.trabajo {
                            Text(t.lastPathComponent).font(.system(size: 12, weight: .semibold)).multilineTextAlignment(.center)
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
                    // Historial a la vista (como en Gráficos Excel BdE): un clic abre el archivo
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
                    Text(taller.trabajo?.lastPathComponent ?? "Ningún Excel").font(.system(size: 20, weight: .bold))
                        .lineLimit(1).truncationMode(.middle)
                    // Que se vea que es un recuadro también en Automático (pasaba desapercibido; usuario, 2026-12-09)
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
            }
            Spacer()
            let pendientes = taller.avisosPendientes
            if !pendientes.isEmpty {
                // Total de avisos de esta maquetación (versiones hasta la elegida); al pulsar, la lista con sus dianas
                // (como en Gráficos Excel BdE)
                Button { verAvisos.toggle() } label: {
                    Label("\(pendientes.count) aviso\(pendientes.count == 1 ? "" : "s") en esta maquetación", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(Color.red))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $verAvisos, arrowEdge: .bottom) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Avisos de esta maquetación").font(.system(size: 13, weight: .bold))
                            ForEach(Array(pendientes.enumerated()), id: \.offset) { _, a in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(a.paso).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
                                    FilaDetalle(taller: taller, entera: a.linea, color: .red, version: a.version)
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
            // Recuadro (como en Gráficos): sin pastilla, título en Regular y la cabecera «Recuadro N» del autor sin tocar
            Rotulo("Recuadro (antes del paso 1)")
            Picker("Recuadro", selection: Binding(get: { taller.recuadro }, set: { taller.cambiarRecuadro($0) })) {
                Text("Automático").tag("auto")
                Text("Sí").tag("si")
                Text("No").tag("no")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(taller.trabajo == nil || taller.publicacionActual == nil || taller.enCurso != nil)
            .help("Automático: es recuadro si el nombre del archivo o de su carpeta lo dice («Rec_…», «Recuadro1_…») o si el Excel trae la cabecera «Recuadro N» / «Box N». Sí o No: a mano, para los que no lo dicen por ningún lado. Recuadro: sin pastilla y título en Regular, como en el .ai; la cabecera del autor se deja y el cuadro va debajo.")
            if taller.esRecuadro {
                // Destacado: en Automático pasaba desapercibido (usuario, 2026-12-09)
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
                    Accion(icono: p.icono, titulo: "\(p.id). \(p.titulo)", detalle: p.detalle, color: colorApp,
                           principal: !hecho, marca: hecho ? "checkmark.circle.fill" : nil,
                           avisos: taller.avisos(de: p.titulo).count,
                           verAvisos: { if let v = taller.version(de: p.titulo) { taller.ir(v) } }) { taller.hacer(p) }
                }
            }
            .disabled(taller.trabajo == nil || taller.publicacionActual == nil || taller.enCurso != nil)
            Rotulo("Herramientas")
            // («Probar letra más pequeña», en la tarjeta «Retoques»: petición del usuario, 2026-12-09)
            let fondosListos = taller.pasos.contains { $0.titulo == "Líneas y fondos" && $0.n <= taller.actual }
            let igualado = taller.igualado
            // Con modelo y sin igualar: resaltada, con el nombre del modelo y una marca de aviso
            // (con traducción, la que queda pendiente es la traducción: prevalece sobre el modelo, 2026-12-10)
            let pendiente = taller.modelo != nil && !igualado && !taller.hayTraduccion
            let otroIdioma = taller.modeloOtroIdioma != nil
            Accion(icono: herramientaModelo.icono, titulo: herramientaModelo.titulo + (pendiente ? (otroIdioma ? " · el mismo cuadro en el otro idioma" : " · hay modelo") : ""),
                   detalle: pendiente ? (otroIdioma
                                         ? "«\(taller.modelo ?? "")» es este cuadro en el otro idioma, hecho aparte por el autor con otra rejilla (no es una traducción de ese EXCEL: «Igualar traducción» no vale). Iguálalo después de «Líneas y fondos»: casa las filas por sus textos y copia anchos, altos y formatos"
                                         : "Este cuadro tiene modelo: «\(taller.modelo ?? "")». Iguálalo después de «Líneas y fondos» y antes de guardar: copia sus anchos, altos y formatos, con tus retoques a mano")
                                      : (taller.modelo == nil ? "Sin modelo encontrado para este cuadro: al pulsar, lo eliges tú (por ejemplo, uno retocado fuera de la app o guardado con otro nombre). " : "") + herramientaModelo.detalle,
                   color: pendiente ? .orange : colorApp, principal: pendiente,
                   marca: igualado ? "checkmark.circle.fill" : pendiente ? "exclamationmark.circle.fill" : nil,
                   avisos: taller.avisos(de: "Igual que el modelo").count,
                   verAvisos: { if let v = taller.version(de: "Igual que el modelo") { taller.ir(v) } }) { taller.igualarModelo() }
                .disabled(taller.trabajo == nil || taller.publicacionActual == nil || taller.enCurso != nil || !fondosListos)
            // Traducción del autor: sin pasos (petición del usuario, 2026-11-25; sustituye a «Actualizar desde el otro idioma»)
            let traducida = taller.pasos.contains { $0.titulo == "Traducción igualada" && $0.n <= taller.actual }
            let traducidaOtro = taller.pasos.contains { $0.titulo == "Traducción igualada a otro EXCEL" && $0.n <= taller.actual }
            let traduccionPendiente = taller.hayTraduccion && !traducida && !traducidaOtro && !igualado
            Accion(icono: herramientaTraduccion.icono, titulo: "Igualar traducción con otro EXCEL…" + (traduccionPendiente ? " · hay traducción" : ""),
                   detalle: (taller.traduccion.map { "En el otro idioma: «\($0)» (te pregunta si igualar con él o elegir otro). " } ?? "No encuentro el mismo cuadro en el otro idioma: al pulsar, lo eliges tú. ") + herramientaTraduccion.detalle,
                   color: traduccionPendiente ? .orange : colorApp, principal: traduccionPendiente,
                   marca: traducida || traducidaOtro ? "checkmark.circle.fill" : traduccionPendiente ? "exclamationmark.circle.fill" : nil,
                   avisos: taller.avisos(de: traducidaOtro ? "Traducción igualada a otro EXCEL" : "Traducción igualada").count,
                   verAvisos: { if let v = taller.version(de: traducidaOtro ? "Traducción igualada a otro EXCEL" : "Traducción igualada") { taller.ir(v) } }) { taller.igualarTraduccion() }
                .disabled(taller.trabajo == nil || taller.publicacionActual == nil || taller.enCurso != nil)
            // (sin «Línea oscura sobre la selección»: retirada a petición del usuario, 2026-11-25)
        }
    }
}

/// Retoques del cuadro (como la tarjeta «Retoques» de Gráficos Excel BdE; petición del usuario, 2026-12-09): cambios
/// sobre la versión elegida, cada uno en una versión nueva. Empieza con «Probar letra más pequeña».
struct TarjetaRetoques: View {
    @ObservedObject var taller: Taller

    var body: some View {
        Tarjeta(numero: "RETOQUES", titulo: "Cambios en el cuadro",
                lema: "Cambios sobre la versión elegida, sin ir a Excel; cada uno deja una versión nueva",
                icono: "slider.horizontal.3", color: .purple, trabajando: taller.enCurso != nil) {
            let celdasHechas = taller.pasos.contains { $0.titulo == "Celdas" && $0.n <= taller.actual }
            // (ajustar y color de las líneas, también sobre una traducción igualada, que no pasa por los pasos)
            let retocable = celdasHechas || taller.traducida
            // Las tres pruebas de letra en un solo recuadro (petición del usuario, 2026-11-21)
            let probadas: [String: Bool] = Dictionary(uniqueKeysWithValues: ["Letra 7 pt", "Letra 6,5 pt", "Letra 6 pt"].map { t in
                (t, taller.pasos.contains { $0.titulo == t && $0.n <= taller.actual }) })
            AccionLetra(color: .purple,
                        opciones: [("7 pt", herramientaLetra7, probadas["Letra 7 pt"] ?? false),
                                   ("6,5 pt", herramientaLetra65, probadas["Letra 6,5 pt"] ?? false),
                                   ("6 pt", herramientaLetra6, probadas["Letra 6 pt"] ?? false)]) { taller.hacer($0) }
                .disabled(taller.trabajo == nil || taller.publicacionActual == nil || taller.enCurso != nil || !celdasHechas)
            // Alto o ancho de lo seleccionado en Excel, a su contenido (petición del usuario, 2026-12-09)
            HStack(alignment: .top, spacing: 10) {
                ForEach([herramientaAjustarAlto, herramientaAjustarAncho], id: \.orden) { h in
                    Accion(icono: h.icono, titulo: h.titulo + " a la selección", detalle: h.detalle, color: .purple) { taller.conSeleccion(h) }
                }
            }
            .disabled(taller.trabajo == nil || taller.publicacionActual == nil || taller.enCurso != nil || !retocable)
            // Color de las líneas de la selección, o de sus filas o columnas enteras (petición del usuario, 2026-12-10)
            AccionLineas(color: .purple) { taller.conSeleccion(herramientaColorLineas, extra: $0) }
                .disabled(taller.trabajo == nil || taller.publicacionActual == nil || taller.enCurso != nil || !retocable)
            if taller.trabajo != nil && !retocable {
                Text("Se activa después del paso 2 «Celdas».").font(.caption).foregroundStyle(.secondary)
            }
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
                    .help("Borra las copias de trabajo y todas las versiones y empieza de nuevo desde el Excel del autor")
                Button { taller.colocarExcel() } label: { Label("Colocar Excel", systemImage: "rectangle.split.2x1") }
                    .controlSize(.small)
                    .help("Pone Excel a la derecha de la app, en la hoja del cuadro y con el cuadro entero a la vista")
                Button { taller.alternarReticula() } label: {
                    Label(taller.reticulaOculta ? "Mostrar retícula" : "Ocultar retícula",
                          systemImage: taller.reticulaOculta ? "grid" : "eye.slash")
                }
                    .controlSize(.small)
                    .help("Oculta (o vuelve a mostrar) la retícula en el Excel abierto, para ver el cuadro limpio. Solo en la vista: no deja versión; al cambiar de versión vuelve a verse")
                Button { taller.alternarFondo() } label: {
                    Label(taller.fondoPuesto ? "Quitar fondo" : "Fondo", systemImage: taller.fondoPuesto ? "square.slash" : "square.fill")
                }
                    .controlSize(.small)
                    .help("Pone detrás de las celdas el color del fondo de la página de los recuadros de la publicación (#\(taller.colorFondo)): las celdas sin relleno lo dejan ver y las coloreadas lo tapan. Solo en la vista: no deja versión; al cambiar de versión se quita")
            }
            .disabled(taller.enCurso != nil || taller.pasos.isEmpty)
            if let p = taller.pasoActual, !p.detalle.isEmpty {
                // Los avisos, siempre a la vista; los cambios, plegados (como en Gráficos Excel BdE)
                let avisos = p.detalle.filter { $0.hasPrefix("Aviso") }
                let cambios = p.detalle.filter { !$0.hasPrefix("Aviso") }
                VStack(alignment: .leading, spacing: 5) {
                    Rotulo("Cambios de la versión \(p.n)")
                    if avisos.isEmpty {
                        Label("Sin avisos", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.green)
                    } else {
                        ForEach(avisos, id: \.self) { FilaDetalle(taller: taller, entera: $0, color: colorVersiones, version: p.n) }
                    }
                    if !cambios.isEmpty {
                        DisclosureGroup(isExpanded: $verCambios) {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(cambios, id: \.self) { FilaDetalle(taller: taller, entera: $0, color: colorVersiones, version: p.n) }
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
                // (sin «Comparar con el original»: lo hace sola la app al terminar el paso 4, como Gráficos; usuario,
                // 2026-12-09)
                Accion(icono: "checkmark.circle", titulo: "Guardar como EXCEL",
                       detalle: taller.trabajo == nil ? "Guarda el resultado junto al original y borra las copias y las versiones"
                           : "Guarda «\(taller.nombreTerminado)» junto al original y borra las copias de trabajo y la carpeta de versiones",
                       color: color, principal: true) { taller.terminar() }
            }
            .disabled(taller.trabajo == nil || taller.pasos.isEmpty || taller.enCurso != nil)
            if !taller.comparacion.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Rotulo("Comparación con el original (versión \(taller.actual), lo guardado)")
                    ForEach(taller.comparacion, id: \.self) { FilaDetalle(taller: taller, entera: $0, color: color) }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.06)))
            }
        }
    }
}

/// Un Excel del historial: un clic lo abre; con el botón derecho, en el Finder o fuera del historial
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

/// Recuadro de «Probar letra más pequeña» con un botón por tamaño (7, 6,5 y 6 pt), cada uno con su marca si ya se probó
struct AccionLetra: View {
    let color: Color
    let opciones: [(String, PasoMaquetacion, Bool)]
    let hacer: (PasoMaquetacion) -> Void
    @Environment(\.isEnabled) private var activa

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "textformat.size.smaller")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.13)))
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 4) {
                Text("Probar letra más pequeña").font(.system(size: 13, weight: .semibold))
                Text("Rehace «Celdas», «Cabeceras» y «Líneas y fondos» con la letra elegida en una versión nueva (la guía permite de 6 a 7,5 pt). Si no te convence, vuelve atrás con ⌘←")
                    .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    ForEach(opciones, id: \.0) { opcion in
                        Button { hacer(opcion.1) } label: {
                            HStack(spacing: 3) {
                                if opcion.2 { Image(systemName: "checkmark.circle.fill").font(.system(size: 10)) }
                                Text(opcion.0).font(.system(size: 11.5, weight: .semibold))
                            }
                            .padding(.horizontal, 9).padding(.vertical, 3)
                            .background(Capsule().fill(opcion.2 ? AnyShapeStyle(color.gradient) : AnyShapeStyle(color.opacity(0.13))))
                            .foregroundStyle(opcion.2 ? Color.white : color)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Spacer(minLength: 2)
        }
        .padding(6)
        .opacity(activa ? 1 : 0.45)
    }
}

/// Recuadro de «Color de las líneas»: dónde (lo seleccionado, sus filas o sus columnas enteras), qué líneas (todas,
/// horizontales o verticales) y un botón por color (los de las guías, otro a elegir o quitarlas)
struct AccionLineas: View {
    let color: Color
    let hacer: ([String]) -> Void
    @AppStorage("lineasAmbito") private var ambito = "seleccion"
    @AppStorage("lineasLados") private var lados = "todas"
    @AppStorage("lineasAnadir") private var anadir = false
    @State private var otro = Color(red: 0.75, green: 0.75, blue: 0.75)
    @Environment(\.isEnabled) private var activa

    static let colores: [(String, String)] = [("Blanca", "FFFFFF"), ("Gris", "D9D9D9"), ("Gris bloques", "A6A6A6"), ("Oscura", "808080")]

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: herramientaColorLineas.icono)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.13)))
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 5) {
                Text(herramientaColorLineas.titulo).font(.system(size: 13, weight: .semibold))
                Text(herramientaColorLineas.detalle)
                    .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                Picker("", selection: $ambito) {
                    Text("Selección").tag("seleccion")
                    Text("Filas enteras").tag("filas")
                    Text("Columnas enteras").tag("columnas")
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small)
                .help("Lo seleccionado en Excel, o las filas o columnas enteras del cuadro en las que hay algo seleccionado")
                Picker("", selection: $lados) {
                    Text("Todas").tag("todas")
                    Text("Horizontales").tag("horizontales")
                    Text("Verticales").tag("verticales")
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small)
                // O solo un borde de cada zona (de la selección, o de sus filas o columnas enteras), sin las líneas de
                // dentro (petición del usuario, 2026-12-10)
                Picker("", selection: $lados) {
                    Text("Arriba").tag("arriba")
                    Text("Abajo").tag("abajo")
                    Text("Izquierda").tag("izquierda")
                    Text("Derecha").tag("derecha")
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small)
                .help("Solo la línea de ese lado de lo elegido (la selección, o sus filas o columnas enteras): en un bloque de celdas, su borde, sin las líneas de dentro")
                Toggle("También donde no hay línea", isOn: $anadir)
                    .toggleStyle(.checkbox).font(.system(size: 11))
                    .help("Sin marcar, solo cambia el color de las líneas que ya hay; marcado, pone también una línea fina donde no la hay")
                // (en rejilla: con la ventana estrecha pasan a la línea siguiente en vez de partir los nombres letra a
                // letra; petición del usuario, 2026-12-10)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
                    ForEach(Self.colores, id: \.1) { c in
                        boton(c.0, muestra: colorHex(c.1)) { pedir(c.1) }
                    }
                    HStack(spacing: 4) {
                        ColorPicker("", selection: $otro, supportsOpacity: false).labelsHidden().frame(width: 26)
                            .help("Otro color: elígelo aquí y pulsa «Otro»")
                        boton("Otro", muestra: otro) { pedir(hexDe(otro)) }
                    }
                    boton("Quitar", muestra: nil) { pedir("quitar") }
                }
            }
            Spacer(minLength: 2)
        }
        .padding(6)
        .opacity(activa ? 1 : 0.45)
    }

    private func pedir(_ c: String) { hacer([ambito, c, lados, anadir ? "1" : "0"]) }

    private func boton(_ titulo: String, muestra: Color?, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            HStack(spacing: 4) {
                if let muestra {
                    RoundedRectangle(cornerRadius: 2).fill(muestra).frame(width: 11, height: 11)
                        .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.secondary.opacity(0.6), lineWidth: 0.5))
                } else {
                    Image(systemName: "slash.circle").font(.system(size: 10))
                }
                Text(titulo).font(.system(size: 11.5, weight: .semibold)).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.13)))
            .foregroundStyle(color)
        }
        .buttonStyle(.plain)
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
                        NSPasteboard.general.setString(e.texto.components(separatedBy: "\n").map { sinResaltes(partirMarca($0).texto) }
                            .joined(separator: "\n"), forType: .string)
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
                                // Los avisos con marca se pulsan: Excel selecciona sus celdas o su forma
                                let (linea, marca) = partirMarca(entera)
                                let texto = Text(linea.isEmpty ? AttributedString(" ") : conResaltes(linea))
                                    .font(.system(size: 11.5, weight: linea.hasPrefix("• Aviso") || linea.hasPrefix("⚠") ? .bold : .regular, design: .monospaced))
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
                                    .help(marca.hasPrefix("version:") ? "Pulsa para ir a esa versión y ver sus cambios y avisos" : "Pulsa para verlo seleccionado en Excel")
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
        if linea.hasPrefix("Error") || linea.hasPrefix("• Aviso") || linea.hasPrefix("⚠") { return .red }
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
            Text("Haz clic en una pastilla para usar el color de su publicación (la pastilla es su matiz 1).")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    FilaMuestrario(nombre: publicacion.nombre, solido: hexValido ? hex : nil, pastilla: hexValido ? pastillaDe(hex) : "FFFFFF",
                                   tema: publicacion.tema, editada: true, nueva: esNueva, elegida: false)
                    if !otras.isEmpty {
                        apartado("Publicaciones creadas")
                        ForEach(otras) { p in
                            muestra(p.nombre, p.color, tema: p.tema) { publicacion.color = p.color }
                                .contextMenu {
                                    if let t = p.tema { Button("Usar también su paleta (\(t))") { publicacion.color = p.color; publicacion.tema = t } }
                                }
                        }
                    }
                    apartado("Archivo de retículas, hoja «Cuadro»")
                    ForEach(taller.muestrario, id: \.self) { m in
                        Button {
                            if let s = m.solido { publicacion.color = s }
                            if publicacion.nombre.trimmingCharacters(in: .whitespaces).isEmpty { publicacion.nombre = m.nombre }
                        } label: {
                            FilaMuestrario(nombre: m.nombre, solido: m.solido, pastilla: m.color, tema: nil, editada: false,
                                           nueva: false, elegida: hexValido && m.solido?.uppercased() == hex)
                        }
                        .buttonStyle(.plain)
                        .help(m.solido.map { "Usar el color #\($0) de «\(m.nombre)»" }
                              ?? "No se conoce el color sólido de «\(m.nombre)»: escríbelo a mano (su pastilla #\(m.color) es el matiz 1)")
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
            FilaMuestrario(nombre: nombre, solido: color, pastilla: pastillaDe(color), tema: tema, editada: false, nueva: false,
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
                Rotulo("Color de la publicación (sólido)")
                HStack(spacing: 10) {
                    ColorPicker("", selection: Binding(get: { colorHex(hex) }, set: { publicacion.color = hexDe($0) }),
                                supportsOpacity: false)
                        .labelsHidden()
                    TextField("004081", text: $publicacion.color).textFieldStyle(.roundedBorder).frame(width: 90)
                        .font(.system(.body, design: .monospaced))
                    if !hexValido {
                        Label("Hacen falta 6 cifras hexadecimales", systemImage: "xmark.octagon.fill")
                            .font(.system(size: 11)).foregroundStyle(.red)
                    } else if let r = repetida {
                        Label("Ya lo usa «\(r.nombre)»", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11)).foregroundStyle(.orange).lineLimit(2)
                    }
                }
                Text("De él salen todos los colores del cuadro: la pastilla es el matiz 1 y las cabeceras van por matices.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if hexValido {
                    HStack(spacing: 6) {
                        ForEach(tintesPublicacion, id: \.nombre) { t in
                            let c = matiz(hex, t.tinte)
                            VStack(spacing: 3) {
                                RoundedRectangle(cornerRadius: 5).fill(colorHex(c))
                                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.15)))
                                    .frame(height: 30)
                                Text(t.nombre + (t.tinte == 0.8 ? " · pastilla" : "")).font(.system(size: 10)).lineLimit(1)
                                Text("#\(c)").font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                // La pastilla (matiz 1) como queda en la hoja «Cuadro»
                ZStack(alignment: .leading) {
                    Rectangle().fill(hexValido ? colorHex(pastillaDe(hex)) : Color.clear)
                        .overlay(Rectangle().strokeBorder(hexValido ? Color.primary.opacity(0.12) : Color.red))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Cuadro X").font(.system(size: 11, weight: .bold))
                        Text("Título del cuadro").font(.system(size: 11))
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
                Rotulo("Paleta de Excel (opcional)")
                Spacer()
                Button { Task { await taller.cargarPaletas(actualizar: true) } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help("Volver a leer las paletas de Excel")
            }
            Text("En segundo plano: los colores del cuadro salen del color de la publicación, no de la paleta. Se puede dejar sin paleta.")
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
                TarjetaPaleta(nombre: "Sin paleta", detalle: "No hace falta", colores: [],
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
    let nombre: String
    /// El color sólido de la publicación (nil si no se conoce)
    let solido: String?
    /// La pastilla (su matiz 1)
    let pastilla: String
    let tema: String?
    let editada: Bool
    let nueva: Bool
    let elegida: Bool
    @State private var encima = false

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                Rectangle().fill(solido.map { colorHex($0) } ?? Color.clear)
                    .overlay(solido == nil ? Image(systemName: "questionmark").font(.system(size: 9)).foregroundStyle(.secondary) : nil)
                    .frame(width: 20, height: 26)
                Rectangle().fill(colorHex(pastilla)).frame(width: 72, height: 26)
            }
            .overlay(Rectangle().strokeBorder(Color.primary.opacity(0.15)))
            VStack(alignment: .leading, spacing: 1) {
                Text(nombre.isEmpty ? "Publicación nueva" : nombre)
                    .font(.system(size: 11.5, weight: editada ? .semibold : .regular))
                    .foregroundStyle(nombre.isEmpty ? Color.secondary : Color.primary)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text((solido.map { "#\($0.uppercased()) → " } ?? "sólido ? → ") + "#\(pastilla.uppercased())" + (tema.map { " · \($0)" } ?? ""))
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

final class Delegado: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.activate(ignoringOtherApps: true) }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct CuadrosExcelApp: App {
    @NSApplicationDelegateAdaptor(Delegado.self) private var delegado
    @StateObject private var taller = Taller()

    var body: some Scene {
        Window("Cuadros Excel BdE", id: "principal") {
            Ventana(taller: taller)
                .frame(minWidth: 960, minHeight: 640)
        }
        .defaultSize(width: 1080, height: 760)
        // Siempre se abre al arrancar (sin restaurar cómo estaba al salir: a veces volvía cerrada)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Elegir Excel…") { taller.elegir() }.keyboardShortcut("o")
                Menu("Abrir reciente") {
                    ForEach(taller.recientes) { r in
                        Button((r.enCurso ? "● " : "") + r.nombre) { taller.abrir(r.url) }.disabled(!r.existe)
                    }
                    if !taller.recientes.isEmpty {
                        Divider()
                        Button("Quitar los que ya no están") {
                            for r in taller.recientes where !r.existe { taller.quitarReciente(r) }
                        }
                        Button("Borrar el historial") { taller.borrarRecientes() }
                    }
                }
                Button("Nueva publicación…") { taller.nuevaPublicacion() }.keyboardShortcut("n")
            }
        }
    }
}
