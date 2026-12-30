// Lectura de los .indd con InDesign 2027 (jsx/revisar_indd.jsx), solo a petición («Revisar en InDesign»).
// Lo leído se guarda en ~/Library/Application Support/Seguimiento de trabajos/indesign/<trabajo>.json
// y solo se vuelven a leer los .indd que han cambiado desde entonces o que están abiertos.
// También: los pasos de Crear Publicación de cada documento (sus preferencias, «recorrido»).
import Foundation
import AppKit

let rutaInDesign = "/Applications/Adobe InDesign 2027/Adobe InDesign 2027.app"

struct Desborde: Codable, Hashable {
    var pagina: String; var caracteres: Int; var texto: String
    var id: Int?   // id del último marco de la historia (para mostrarlo en InDesign)
    /// Fuera de los pliegos (zona gris de alrededor) o en una maestra: no se imprime tal cual
    var fueraDePagina: Bool { pagina == "mesa" || pagina.hasPrefix("maestra") }
}

/// Pie «Vídeo N.M» de las páginas y el enlace de su QR
struct VideoIndd: Codable, Hashable {
    var video: String
    var pagina: String
    var url: String
    /// ok, sin_enlace, pendiente (la URL dice «PENDIENTE») o repetido (el mismo enlace que un vídeo anterior)
    var estado: String
    var repite: String?
    var pendiente: Bool { estado != "ok" }
    var motivo: String {
        switch estado {
        case "sin_enlace": "sin hipervínculo"
        case "pendiente": "enlace marcado «PENDIENTE»"
        case "repetido": "repite el enlace del vídeo \(repite ?? "")"
        default: "enlazado"
        }
    }
}

/// Lo de una sección etiquetada del número de una revista («monografia», «comunicacion#2»…)
struct SeccionIndd: Codable, Hashable {
    var clave: String
    var paginas: Int?
    var primera: String?
    var ultima: String?
    var desbordes: [Desborde]?
    var perdidos: [String]?
    var modificados: [String]?
    var marcas: [String: Int]?
    var qr: [String]?
    var referencias: [ReferenciaCap]?
    var videos: [VideoIndd]?
}

struct EstadoIndd: Codable, Hashable {
    var ruta: String
    var error: String?
    var abierto: Bool?
    var sinGuardar: Bool?
    var paginas: Int?
    var primera: String?
    var ultima: String?
    var desbordes: [Desborde]?
    var perdidos: [String]?
    var modificados: [String]?
    var marcas: [String: Int]?
    var qr: [String]?
    var referencias: [ReferenciaCap]?
    var videos: [VideoIndd]?
    var secciones: [SeccionIndd]?
    /// Si es lo de una sección del número: su clave
    var seccion: String?
    // Lo pone la app
    var leido: Date?
    var fechaArchivo: Date?

    var videosPendientes: [VideoIndd] { (videos ?? []).filter(\.pendiente) }
    var totalMarcas: Int { (marcas ?? [:]).values.reduce(0, +) }
    var desbordesEnPagina: [Desborde] { (desbordes ?? []).filter { !$0.fueraDePagina } }
    var desbordesFuera: [Desborde] { (desbordes ?? []).filter(\.fueraDePagina) }
    var problemas: Int { (desbordes?.count ?? 0) + (perdidos?.count ?? 0) + (modificados?.count ?? 0) }

    /// Solo lo de una sección del número (o un error si el número no tiene esa sección)
    func deSeccion(_ clave: String) -> EstadoIndd {
        var e = self
        e.secciones = nil
        e.seccion = clave
        guard error == nil else { return e }
        guard let x = secciones?.first(where: { $0.clave == clave }) else {
            e.error = "El número no tiene la sección «\(clave)» (¿falta «Llevar al número»?)"
            e.paginas = nil; e.desbordes = nil; e.perdidos = nil; e.modificados = nil; e.marcas = nil; e.qr = nil; e.referencias = nil; e.videos = nil
            return e
        }
        e.paginas = x.paginas; e.primera = x.primera; e.ultima = x.ultima
        e.desbordes = x.desbordes; e.perdidos = x.perdidos; e.modificados = x.modificados; e.marcas = x.marcas; e.qr = x.qr
        e.referencias = x.referencias
        e.videos = x.videos
        return e
    }
}

func inDesignAbierto() -> Bool {
    NSWorkspace.shared.runningApplications.contains { $0.bundleURL?.path == rutaInDesign && $0.isFinishedLaunching }
}

/// Abre InDesign 2027 y espera a que termine de arrancar (con un margen para que cargue sus módulos).
func abrirInDesign() async -> Bool {
    let conf = NSWorkspace.OpenConfiguration()
    conf.activates = false
    guard let app = try? await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: rutaInDesign), configuration: conf)
    else { return false }
    var espera = 0
    while !app.isFinishedLaunching && espera < 180 { try? await Task.sleep(for: .seconds(1)); espera += 1 }
    try? await Task.sleep(for: .seconds(8))
    return app.isFinishedLaunching
}

/// Abre un .indd con InDesign 2027 (aunque haya otras versiones instaladas).
func abrirDocumentoEnInDesign(_ ruta: String) {
    NSWorkspace.shared.open([URL(fileURLWithPath: ruta)], withApplicationAt: URL(fileURLWithPath: rutaInDesign),
                            configuration: NSWorkspace.OpenConfiguration())
}

private func archivoCache(_ docID: String) -> URL {
    carpetaLocal.appendingPathComponent("indesign").appendingPathComponent(docID + ".json")
}

func leerCacheInDesign(_ docID: String) -> [String: EstadoIndd] {
    guard let d = try? Data(contentsOf: archivoCache(docID)) else { return [:] }
    let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
    return (try? dec.decode([String: EstadoIndd].self, from: d)) ?? [:]
}

func guardarCacheInDesign(_ docID: String, _ c: [String: EstadoIndd]) {
    let u = archivoCache(docID)
    try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
    let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    if let d = try? enc.encode(c) { try? d.write(to: u, options: .atomic) }
}

enum ErrorInDesign: LocalizedError {
    case cerrado, fallo(String)
    var errorDescription: String? {
        switch self {
        case .cerrado: "InDesign 2027 no está abierto. Ábrelo y vuelve a pulsar «Revisar en InDesign»."
        case .fallo(let s): s
        }
    }
}

/// Lee con InDesign los .indd indicados ([pieza: ruta completa]). Devuelve [pieza: estado].
/// Las piezas que son una sección del número de una revista ([pieza: clave]) se quedan con lo de su sección;
/// el número se lee una sola vez aunque lo compartan varias piezas.
func leerConInDesign(_ rutas: [String: String], secciones: [String: String] = [:]) throws -> [String: EstadoIndd] {
    guard !rutas.isEmpty else { return [:] }
    guard inDesignAbierto() else { throw ErrorInDesign.cerrado }
    let jsx = proyecto.appendingPathComponent("jsx/revisar_indd.jsx")
    guard FileManager.default.fileExists(atPath: jsx.path) else { throw ErrorInDesign.fallo("Falta \(jsx.path)") }
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("Seguimiento-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let orden = rutas.sorted { $0.key < $1.key }
    let lista = tmp.appendingPathComponent("lista.txt"), salida = tmp.appendingPathComponent("salida.json")
    var unicas: [String] = []
    for (_, r) in orden where !unicas.contains(r) { unicas.append(r) }
    try unicas.joined(separator: "\n").write(to: lista, atomically: true, encoding: .utf8)
    func js(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
    // Envoltorio: con la ruta de la app, «with arguments» no funciona en AppleScript
    let envoltorio = tmp.appendingPathComponent("envoltorio.jsx")
    try """
        app.doScript(File("\(js(jsx.path))"), ScriptLanguage.JAVASCRIPT, ["\(js(lista.path))", "\(js(salida.path))"]);
        """.write(to: envoltorio, atomically: true, encoding: .utf8)
    let script = """
        with timeout of 1800 seconds
            tell application "\(rutaInDesign)" to do script (POSIX file "\(envoltorio.path)") language javascript
        end timeout
        """
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-e", script]
    let err = Pipe(); p.standardError = err; p.standardOutput = Pipe()
    try p.run()
    p.waitUntilExit()
    if p.terminationStatus != 0 {
        let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        if msg.contains("-1712") {
            throw ErrorInDesign.fallo("InDesign ha tardado demasiado. No mandes más órdenes a InDesign hasta que termine: espera a que deje de estar ocupado.")
        }
        throw ErrorInDesign.fallo("InDesign no ha podido revisar los documentos: \(msg.trimmingCharacters(in: .whitespacesAndNewlines))")
    }
    guard let datos = try? Data(contentsOf: salida),
          let leidos = try? JSONDecoder().decode([EstadoIndd].self, from: datos) else {
        throw ErrorInDesign.fallo("InDesign no ha devuelto resultados")
    }
    var r: [String: EstadoIndd] = [:]
    let ahora = Date()
    for (pieza, ruta) in orden {
        guard var e = leidos.first(where: { $0.ruta == ruta }) else { continue }
        e.leido = ahora
        e.fechaArchivo = (try? FileManager.default.attributesOfItem(atPath: ruta))?[.modificationDate] as? Date
        r[pieza] = secciones[pieza].map { e.deSeccion($0) } ?? e
    }
    return r
}

/// Selecciona un objeto de un .indd en InDesign 2027 y lo encaja en la ventana (abre InDesign y el
/// documento si hace falta). Devuelve un texto de error o nil.
func mostrarEnInDesign(ruta: String, id: Int) async -> String? {
    await ejecutarParaMostrar("mostrar_en_indesign.jsx", [ruta, "\(id)"])
}

/// Selecciona en InDesign un trozo de texto (una referencia por enlazar) y lo encaja en la ventana.
/// Se busca por el texto y su contexto, porque el documento puede haber cambiado desde la revisión.
func mostrarTextoEnInDesign(ruta: String, texto: String, contexto: String, pagina: String?) async -> String? {
    await ejecutarParaMostrar("mostrar_texto_en_indesign.jsx", [ruta, texto, contexto, pagina ?? ""])
}

/// Ejecuta un .jsx en InDesign 2027 (texto del script); devuelve lo que devuelve el script o el error.
private func doScriptInDesign(_ codigo: String, timeout: Int = 300) -> (ok: Bool, salida: String) {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("Seguimiento-\(UUID().uuidString).jsx")
    do { try codigo.write(to: tmp, atomically: true, encoding: .utf8) } catch { return (false, error.localizedDescription) }
    defer { try? FileManager.default.removeItem(at: tmp) }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-e", "with timeout of \(timeout) seconds", "-e",
                   "tell application \"\(rutaInDesign)\" to do script (POSIX file \"\(tmp.path)\") language javascript",
                   "-e", "end timeout"]
    let out = Pipe(), err = Pipe(); p.standardOutput = out; p.standardError = err
    do { try p.run() } catch { return (false, error.localizedDescription) }
    p.waitUntilExit()
    let r = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if p.terminationStatus != 0 {
        return (false, String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "Error de InDesign")
    }
    return (true, r)
}

private func ejecutarParaMostrar(_ script: String, _ args: [String]) async -> String? {
    var recienAbierto = false
    if !inDesignAbierto() {
        guard await abrirInDesign() else { return "No he podido abrir InDesign 2027." }
        recienAbierto = true
    }
    // InDesign delante ANTES del script: recién arrancado y en segundo plano, abría el documento y llegaba a la
    // página, pero la selección se perdía (se veía la página entera sin nada seleccionado; usuario, 2026-12-30)
    await MainActor.run {
        NSWorkspace.shared.runningApplications.first { $0.bundleURL?.path == rutaInDesign }?.activate()
    }
    try? await Task.sleep(for: .milliseconds(recienAbierto ? 2000 : 300))
    let jsx = proyecto.appendingPathComponent("jsx/\(script)")
    func js(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\r", with: "\\r")
            // Lo que no es ASCII, como \uXXXX: el .jsx temporal no lleva BOM y ExtendScript podría leerlo en otra codificación
            .utf16.map { $0 < 128 ? String(UnicodeScalar(UInt8($0))) : String(format: "\\u%04X", $0) }.joined()
    }
    let llamada = "app.doScript(File(\"\(js(jsx.path))\"), ScriptLanguage.JAVASCRIPT, [\(args.map { "\"\(js($0))\"" }.joined(separator: ", "))]);"
    // Hasta 2 intentos: si el script dice «ok» pero no ha quedado nada seleccionado, se repite una vez
    for intento in 1...2 {
        let (ok, r) = doScriptInDesign(llamada)
        if !ok { return r }
        if r != "ok" { return r }
        let (ok2, sel) = doScriptInDesign("app.selection.length > 0 ? 'si' : 'no';", timeout: 30)
        if !ok2 || sel == "si" { return nil }
        if intento == 1 { try? await Task.sleep(for: .seconds(2)) }
    }
    return "InDesign ha ido a la página pero no ha dejado el texto seleccionado; vuelve a pulsar «Mostrar en InDesign»."
}

// MARK: - Pasos de Crear Publicación

let pasosCrearPublicacion: [(clave: String, nombre: String)] = [
    ("galerada", "Galerada"), ("seccion", "Sección"), ("marcas", "Recorrer marcas"), ("correcciones", "Correcciones"),
    ("dudas", "Buscar dudas"), ("revisarDudas", "Revisar dudas"), ("cierre", "Finalizar"),
]

/// [nombre del documento: [paso: fecha]] de las preferencias de Crear Publicación
func leerRecorrido() -> [String: [String: Date]] {
    guard let d = UserDefaults(suiteName: "es.estudioencuadre.crear-publicacion")?.data(forKey: "recorrido"),
          let j = try? JSONSerialization.jsonObject(with: d) as? [String: [String: Double]] else { return [:] }
    return j.mapValues { $0.mapValues { Date(timeIntervalSinceReferenceDate: $0) } }
}

/// Pasos de una pieza: los de su .indd y los de su galerada «Capitulo N.indd» (la fecha más reciente de cada paso).
/// En una sección del número de una revista, carpetas.indd es su galerada: los pasos se dan sobre ella.
/// En el periódico solo su .indd, cuyo nombre lleva comodín en la página («PAGINA * In memoriam Emilio Vila.indd»).
func pasosDe(_ p: Pieza, _ recorrido: [String: [String: Date]], periodico: Bool = false) -> [String: Date] {
    var r: [String: Date] = [:]
    if periodico {
        guard let i = p.carpetas.indd else { return [:] }
        let pat = (i as NSString).lastPathComponent.precomposedStringWithCanonicalMapping
        for (n, pasos) in recorrido where fnmatch(pat, n.precomposedStringWithCanonicalMapping, 0) == 0 {
            for (k, f) in pasos { r[k] = max(r[k] ?? .distantPast, f) }
        }
        return r
    }
    var nombres: [String] = ["Capitulo \(p.numero).indd"]
    if let i = p.carpetas.indd { nombres.insert((i as NSString).lastPathComponent, at: 0) }
    for n in nombres { for (k, f) in recorrido[n] ?? [:] { r[k] = max(r[k] ?? .distantPast, f) } }
    return r
}
