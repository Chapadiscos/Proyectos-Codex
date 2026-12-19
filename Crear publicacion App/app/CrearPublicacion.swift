// Crear Publicación: del Word a InDesign en tres pasos independientes (Galerada, Tipografía y
// Cierre), sobre el documento activo de InDesign, uno elegido a mano o todos los abiertos.
// Usa el motor de «Ventana Formatear Word Indesign» (sus .py y .jsx) sin modificarlo: lanza los
// .py en segundo plano y abre las ventanas de revisión dentro de InDesign.
// Compilar con app/compilar_app.sh.

import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Rutas

/// Carpeta del proyecto: la que contiene la .app o, si la app está en otro sitio
/// (p. ej. /Applications), la que compilar_app.sh apunta en el Info.plist («Proyecto»)
let proyecto: URL = {
    let junto = Bundle.main.bundleURL.deletingLastPathComponent()
    if FileManager.default.fileExists(atPath: junto.appendingPathComponent("jsx/abrir_en_indesign.jsx").path) { return junto }
    if let ruta = Bundle.main.object(forInfoDictionaryKey: "Proyecto") as? String { return URL(fileURLWithPath: ruta) }
    return junto
}()

/// Carpeta del motor; se cambia con
/// `defaults write es.estudioencuadre.crear-publicacion motor "<ruta>"`
let motor: URL = {
    if let ruta = UserDefaults.standard.string(forKey: "motor") { return URL(fileURLWithPath: ruta) }
    return proyecto.deletingLastPathComponent().appendingPathComponent("Ventana Formatear Word Indesign")
}()

/// Desde una app, el python3 del sistema es el 3.9 (sin tomllib): ruta completa del 3.14
let python = "/Library/Frameworks/Python.framework/Versions/3.14/bin/python3"
let lanzadorJSX = proyecto.appendingPathComponent("jsx/abrir_en_indesign.jsx")
let idInDesign = "com.adobe.InDesign"

// MARK: - Modelo

enum Seccion: String, CaseIterable, Codable, Identifiable {
    case galerada, tipografia, cierre

    var id: String { rawValue }
    var numero: Int { Seccion.allCases.firstIndex(of: self)! + 1 }

    var titulo: String {
        switch self {
        case .galerada: return "Galerada"
        case .tipografia: return "Tipografía"
        case .cierre: return "Cierre"
        }
    }

    var lema: String {
        switch self {
        case .galerada: return "Del Word a la maqueta, con sus estilos y las dudas marcadas"
        case .tipografia: return "Correcciones ortotipográficas y dudas con Claude"
        case .cierre: return "Remate del capítulo ya corregido"
        }
    }

    var icono: String {
        switch self {
        case .galerada: return "doc.richtext"
        case .tipografia: return "textformat"
        case .cierre: return "checkmark.seal"
        }
    }

    var color: Color {
        switch self {
        case .galerada: return Color(red: 0.16, green: 0.47, blue: 0.96)
        case .tipografia: return Color(red: 0.58, green: 0.33, blue: 0.93)
        case .cierre: return Color(red: 0.13, green: 0.66, blue: 0.42)
        }
    }
}

/// Dónde trabajan Tipografía y Cierre
enum Destino: Hashable {
    case activo
    case documento(String)
    case todos
}

struct DocInDesign: Identifiable, Hashable {
    let nombre: String
    let ruta: String
    var id: String { nombre }
}

struct Publicacion: Identifiable, Hashable {
    let nombre: String
    let ruta: String
    var id: String { ruta }
}

/// Lo último que se hizo de cada paso en cada documento
struct Hecho: Codable {
    let accion: String
    let fecha: Date
    let ok: Bool
}

struct Ejecucion: Identifiable {
    let id = UUID()
    let seccion: Seccion?
    let titulo: String
    let accion: String
    let documento: String?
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

/// Los pasos de un capítulo, en orden: la app lleva cuáles están hechos en cada documento para
/// que no se quede ninguno sin hacer (como los pasos de «Gráficos Excel BdE»)
enum PasoCapitulo: String, CaseIterable, Identifiable {
    case galerada, seccion, marcas, correcciones, dudas, revisarDudas, cierre

    /// Acciones (de la app) cuyos avisos son de este paso: el globo «⚠ N» enseña la última
    var accionesAvisos: [String] {
        switch self {
        case .galerada: return ["Galerada montada"]
        case .dudas: return ["Dudas marcadas"]
        case .cierre: return Taller.accionesCierre
        default: return []
        }
    }

    var id: String { rawValue }
    var orden: Int { PasoCapitulo.allCases.firstIndex(of: self)! }

    var titulo: String {
        switch self {
        case .galerada: return "Galerada"
        case .seccion: return "Sección"
        case .marcas: return "Recorrer marcas"
        case .correcciones: return "Correcciones"
        case .dudas: return "Buscar dudas"
        case .revisarDudas: return "Revisar dudas"
        case .cierre: return "Finalizar"
        }
    }

    var seccion: Seccion {
        switch self {
        case .galerada, .seccion, .marcas: return .galerada
        case .correcciones, .dudas, .revisarDudas: return .tipografia
        case .cierre: return .cierre
        }
    }

    /// Se hacen en una ventana de InDesign: la app no sabe cuándo terminan y hay que confirmarlo
    var seConfirma: Bool { self == .marcas || self == .revisarDudas || self == .cierre }
}

/// Marcador y prefijo de la primera sección de un documento (la cornisa suele tomarlos)
/// Partes del libro ([partes] del .toml de la publicación): el marcador de sección es el número
/// de la parte y la variable de texto lleva su título
struct Partes: Decodable {
    let variable: String
    let titulos: [String]
    let capitulos: [[Int]]?

    /// Lee [partes] del .toml (con el Python del motor, que trae tomllib); nil si no tiene
    static func leer(_ toml: String) -> Partes? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: python)
        p.arguments = ["-I", "-c", "import tomllib,json,sys; print(json.dumps(tomllib.load(open(sys.argv[1],'rb')).get('partes')))", toml]
        let salida = Pipe()
        p.standardOutput = salida
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let datos = salida.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0, let partes = try? JSONDecoder().decode(Partes.self, from: datos) else { return nil }
        return partes.titulos.isEmpty ? nil : partes
    }

    /// Índice de la parte del capítulo n según «capitulos»
    func parte(delCapitulo n: Int) -> Int? {
        capitulos?.firstIndex { $0.contains(n) }
    }
}

/// Sección de una publicación ([secciones.<clave>] del .toml: Acta Estrabológica)
struct SeccionPublicacion: Decodable, Hashable {
    let clave: String
    let nombre: String
    let maqueta: String?
    /// Otras palabras de las carpetas de sus Word («caso clínico»: Comunicaciones cortas)
    let carpetas: String?

    /// Las secciones del .toml (con el Python del motor, que trae tomllib); vacío si no tiene
    static func leer(_ toml: String) -> [SeccionPublicacion] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: python)
        p.arguments = ["-I", "-c", "import tomllib,json,sys; s=tomllib.load(open(sys.argv[1],'rb')).get('secciones',{}); print(json.dumps([{'clave':k,'nombre':v.get('nombre',k),'maqueta':v.get('maqueta'),'carpetas':' '.join(v.get('carpetas',[]))} for k,v in s.items()]))", toml]
        let salida = Pipe()
        p.standardOutput = salida
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let datos = salida.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (try? JSONDecoder().decode([SeccionPublicacion].self, from: datos)) ?? []
    }

    /// ¿Admite la publicación maquetar sobre fondo de color? ([fondo] en su .toml: Información Oftalmológica)
    static func tieneFondo(_ toml: String) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: python)
        p.arguments = ["-I", "-c", "import tomllib,sys; print('si' if tomllib.load(open(sys.argv[1],'rb')).get('fondo') else 'no')", toml]
        let salida = Pipe()
        p.standardOutput = salida
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        let datos = salida.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: datos, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "si"
    }

    /// La que encaja con el nombre de la carpeta de los Word («Comentarios Literatura» →
    /// comentarios): alguna palabra de su clave, su nombre o sus «carpetas», sin tildes ni
    /// mayúsculas
    static func propuesta(_ lista: [SeccionPublicacion], carpeta: String) -> SeccionPublicacion? {
        func palabras(_ x: String) -> Set<String> {
            Set(x.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 3 })
        }
        let c = palabras(carpeta)
        return lista.first { !palabras($0.clave + " " + $0.nombre + " " + ($0.carpetas ?? "")).isDisjoint(with: c) }
    }
}

struct SeccionDoc: Identifiable {
    let id = UUID()
    let documento: String
    let marcador: String
    let prefijo: String
    let incluyePrefijo: Bool
    let trasImportar: Bool
    var partes: Partes? = nil
    /// Texto actual de la variable de la parte y su estado («ok», «falta», «otra»)
    var tituloParte = ""
    var estadoVariable = ""

    /// Número del capítulo según el nombre del documento: «2.9 Lipofilling.indd» → «2.9»
    var numeroCapitulo: String? {
        documento.range(of: #"^\d+(\.\d+)*"#, options: .regularExpression).map { String(documento[$0]) }
    }

    /// Número entero del capítulo: «04 SEG 2027.indd» → 4, «Capitulo 4.indd» → 4
    var capituloEntero: Int? {
        if let n = numeroCapitulo, let i = Int(n) { return i }
        guard let r = documento.range(of: #"(?i)cap[ií]tulo\s*\d+"#, options: .regularExpression),
              let d = documento[r].range(of: #"\d+"#, options: .regularExpression) else { return nil }
        return Int(documento[d])
    }
}

/// Word elegidos o arrastrados, a la espera de confirmar la publicación
struct Importacion: Identifiable {
    let id = UUID()
    let nombre: String
    let words: [URL]
}

/// Con qué se importó un documento (para «Reiniciar»): sus Word, la publicación y la sección
struct ImportacionHecha: Codable {
    let words: [String]
    let publicacion: String
    let seccion: String?
    /// Maquetado sobre fondo de color (casilla de la hoja de importar)
    var fondo: Bool? = nil
}

struct NuevaPublicacion: Identifiable {
    let id = UUID()
    let maquetado: URL
    var nombre: String
}

struct DatosPublicacion {
    let maqueta: URL?
    let maquetado: String
    var nueva: URL? { maqueta.map { URL(fileURLWithPath: $0.path.replacingOccurrences(of: ".indd", with: "") + " (nueva).indd") } }
    var pendiente: URL? { maqueta.map { URL(fileURLWithPath: $0.path.replacingOccurrences(of: ".indd", with: "") + " (nueva).json") } }
}

struct InformeActualizacion: Identifiable {
    let id = UUID()
    let publicacion: Publicacion
    let informe: String
    let avisos: Int
}

// MARK: - Utilidades

/// Cadena de AppleScript entre comillas
func cadenaAS(_ s: String) -> String {
    "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}

/// Ejecuta un AppleScript con osascript y lo corta si pasa del tiempo (InDesign ocupado o con un
/// diálogo abierto). Devuelve si fue bien y la salida.
func osascript(_ guion: String, espera: TimeInterval) async -> (ok: Bool, texto: String) {
    await withCheckedContinuation { continuacion in
        DispatchQueue.global().async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", guion]
            let salida = Pipe(), errores = Pipe()
            p.standardOutput = salida
            p.standardError = errores
            do { try p.run() } catch {
                continuacion.resume(returning: (false, error.localizedDescription))
                return
            }
            let limite = DispatchWorkItem { if p.isRunning { p.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + espera, execute: limite)
            let datos = salida.fileHandleForReading.readDataToEndOfFile()
            let error = errores.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            limite.cancel()
            let ok = p.terminationStatus == 0
            let texto = String(decoding: ok ? datos : error, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            continuacion.resume(returning: (ok, texto))
        }
    }
}

func leer(_ url: URL) -> String {
    (try? String(contentsOf: url, encoding: .utf8)) ?? ""
}

func primerGrupo(_ patron: String, _ texto: String) -> String? {
    guard let re = try? NSRegularExpression(pattern: patron, options: [.anchorsMatchLines]),
          let m = re.firstMatch(in: texto, range: NSRange(texto.startIndex..., in: texto)),
          let r = Range(m.range(at: 1), in: texto) else { return nil }
    return String(texto[r])
}

/// Como el slug de nueva_publicacion.py: «Revista GHHO» → «revista-ghho»
func slug(_ nombre: String) -> String {
    let s = nombre.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es"))
        .lowercased()
        .replacingOccurrences(of: "[^0-9a-z]+", with: "-", options: .regularExpression)
    return s.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
}

let formatoHora: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "es_ES")
    f.dateFormat = "HH:mm"
    return f
}()

func cuando(_ fecha: Date) -> String {
    let cal = Calendar.current
    if cal.isDateInToday(fecha) { return "hoy, " + formatoHora.string(from: fecha) }
    if cal.isDateInYesterday(fecha) { return "ayer, " + formatoHora.string(from: fecha) }
    let f = DateFormatter()
    f.locale = Locale(identifier: "es_ES")
    f.dateFormat = "d MMM, HH:mm"
    return f.string(from: fecha)
}

func duracion(_ segundos: Int) -> String {
    segundos < 60 ? "\(segundos) s" : "\(segundos / 60) min \(segundos % 60) s"
}

// MARK: - Taller

@MainActor
final class Taller: ObservableObject {
    @Published var indesign = false
    @Published var documentos: [DocInDesign] = []
    @Published var activo: String?
    @Published var problema: String?
    @Published var destino: Destino = .activo
    @Published var publicaciones: [Publicacion] = []
    @Published var publicacion = "" {
        didSet { UserDefaults.standard.set(publicacion, forKey: "publicacion") }
    }
    @Published var conClaude = true
    @Published var ejecuciones: [Ejecucion] = []
    @Published var vista: UUID?
    @Published var enCurso: UUID?
    @Published var ahora = Date()
    @Published var estados: [String: [String: Hecho]] = [:]
    @Published var aviso: Aviso?
    @Published var pregunta: Pregunta?
    @Published var nuevaPublicacion: NuevaPublicacion?
    @Published var actualizando: Publicacion?
    @Published var informe: InformeActualizacion?
    @Published var importacion: Importacion?
    @Published var seccion: SeccionDoc?
    /// Pasos hechos de cada documento (nombre → paso → fecha) y el que espera confirmación
    @Published var recorrido: [String: [String: Date]] = [:]
    @Published var porConfirmar: [String: PasoCapitulo] = [:]
    /// Avisos de la última vez que se hizo cada acción en cada documento (documento → acción → avisos)
    @Published var avisosGuardados: [String: [String: RegistroAvisos]] = [:]
    @Published var hojaAvisos: VistaAvisos?
    /// Documento → con qué se importó la última vez (UserDefaults «importaciones»)
    var importaciones: [String: ImportacionHecha] = [:]
    nonisolated static let accionesCierre = ["Capítulo finalizado", "Cierre simulado"]
    nonisolated static let accionesLlevar = ["Revisado para llevar al número", "Llevado al número"]
    nonisolated static let accionesPortada = ["Portada e índice revisados", "Portada e índice hechos"]

    private var proceso: Process?
    private var detenido = false
    private var leyendo = false
    private var pendiente = Data()
    private var tictac = 0

    init() {
        if let datos = UserDefaults.standard.data(forKey: "estados"),
           let e = try? JSONDecoder().decode([String: [String: Hecho]].self, from: datos) { estados = e }
        if let datos = UserDefaults.standard.data(forKey: "recorrido"),
           let r = try? JSONDecoder().decode([String: [String: Date]].self, from: datos) { recorrido = r }
        if let datos = UserDefaults.standard.data(forKey: "avisos"),
           let a = try? JSONDecoder().decode([String: [String: RegistroAvisos]].self, from: datos) { avisosGuardados = a }
        if let datos = UserDefaults.standard.data(forKey: "importaciones"),
           let i = try? JSONDecoder().decode([String: ImportacionHecha].self, from: datos) { importaciones = i }
        cargarPublicaciones()
        actualizarDocumentos()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.latido() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.actualizarDocumentos() }
        }
    }

    private func latido() {
        if enCurso != nil { ahora = Date() }
        tictac += 1
        if tictac % 4 == 0 && NSApp.isActive { actualizarDocumentos() }
        if tictac % 2 == 0 { leerPasosTerminados() }
    }

    /// Pasos que las ventanas del motor dan por hechos con su botón «Terminar» (Recorrer marcas,
    /// Revisar dudas, Revisar cierre): una línea «documento<TAB>paso» en informes/pasos-terminados.txt
    private func leerPasosTerminados() {
        let ruta = motor.appendingPathComponent("informes/pasos-terminados.txt")
        guard let texto = try? String(contentsOf: ruta, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: ruta)
        for linea in texto.split(separator: "\n") {
            let partes = linea.split(separator: "\t", maxSplits: 1).map(String.init)
            guard partes.count == 2, let paso = PasoCapitulo(rawValue: partes[1]) else { continue }
            marcar(paso, [partes[0]])
        }
    }

    // MARK: Documentos de InDesign

    var motorEncontrado: Bool { FileManager.default.fileExists(atPath: motor.appendingPathComponent("importar.py").path) }

    /// Nombre del documento con el que se trabaja (nil = todos)
    var nombreDestino: String? {
        switch destino {
        case .activo: return activo
        case .documento(let n): return n
        case .todos: return nil
        }
    }

    var rutaDestino: String? {
        guard let n = nombreDestino else { return nil }
        return documentos.first { $0.nombre == n }?.ruta
    }

    func actualizarDocumentos() {
        indesign = !NSRunningApplication.runningApplications(withBundleIdentifier: idInDesign).isEmpty
        guard indesign else {
            documentos = []
            activo = nil
            return
        }
        // Mientras trabaja el motor, InDesign está ocupado: no se le pregunta
        guard enCurso == nil, !leyendo else { return }
        leyendo = true
        let guion = """
        tell application id "com.adobe.InDesign"
        set r to ""
        if (count documents) > 0 then
        set r to name of active document
        repeat with d in documents
        set r to r & linefeed & (name of d) & tab
        try
        set r to r & (POSIX path of (full name of d as alias))
        end try
        end repeat
        end if
        return r
        end tell
        """
        Task {
            let r = await osascript(guion, espera: 6)
            leyendo = false
            guard r.ok else {
                // Lo normal la primera vez: macOS aún no ha dado permiso para controlar InDesign
                problema = r.texto.contains("-1743") || r.texto.contains("Not authorized")
                    ? "macOS no deja a la app controlar InDesign: actívalo en Ajustes › Privacidad › Automatización."
                    : "InDesign no responde (¿hay un diálogo abierto?)."
                return
            }
            problema = nil
            let l = r.texto.components(separatedBy: "\n")
            let docs = l.dropFirst().map { fila -> DocInDesign in
                let partes = fila.components(separatedBy: "\t")
                return DocInDesign(nombre: partes[0], ruta: partes.count > 1 ? partes[1] : "")
            }
            if docs != documentos { documentos = docs }
            let nuevo = r.texto.isEmpty ? nil : l[0]
            if nuevo != activo { activo = nuevo }
            // El documento elegido se ha cerrado: vuelve al activo
            if case .documento(let n) = destino, !docs.contains(where: { $0.nombre == n }) { destino = .activo }
        }
    }

    func abrirDocumento() {
        let panel = NSOpenPanel()
        panel.title = "Elige el documento de InDesign"
        panel.allowedContentTypes = [UTType(filenameExtension: "indd") ?? .data]
        if let ultima = UserDefaults.standard.string(forKey: "carpetaIndd") { panel.directoryURL = URL(fileURLWithPath: ultima) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        UserDefaults.standard.set(url.deletingLastPathComponent().path, forKey: "carpetaIndd")
        let guion = """
        with timeout of 600 seconds
        tell application id "com.adobe.InDesign"
        activate
        set d to open (POSIX file \(cadenaAS(url.path)))
        return name of d
        end tell
        end timeout
        """
        Task {
            let r = await osascript(guion, espera: 600)
            guard r.ok else {
                aviso = Aviso(titulo: "No se ha podido abrir", texto: r.texto)
                return
            }
            destino = .documento(r.texto)
            leyendo = false
            actualizarDocumentos()
        }
    }

    /// Argumentos --documento de los .py; nil (con aviso) si no se puede trabajar
    func argsDocumento(admiteTodos: Bool) -> [String]? {
        guard indesign, !documentos.isEmpty else {
            aviso = Aviso(titulo: "No hay documentos", texto: "Abre en InDesign el documento con el que quieres trabajar, o elígelo con «Abrir documento…».")
            return nil
        }
        if destino == .todos {
            if admiteTodos { return [] }
            aviso = Aviso(titulo: "Elige un documento", texto: "Esta acción trabaja con un solo documento: elige uno a la izquierda.")
            return nil
        }
        guard let n = nombreDestino, documentos.contains(where: { $0.nombre == n }) else {
            aviso = Aviso(titulo: "Documento cerrado", texto: "El documento elegido ya no está abierto en InDesign.")
            return nil
        }
        return ["--documento", n]
    }

    var textoDestino: String {
        nombreDestino.map { "«\($0)»" } ?? "todos los documentos abiertos"
    }

    // MARK: Publicaciones

    func cargarPublicaciones(elegir: String? = nil) {
        let carpeta = motor.appendingPathComponent("publicaciones")
        let tomls = (try? FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil)) ?? []
        publicaciones = tomls
            .filter { $0.pathExtension == "toml" && $0.lastPathComponent != "ortotipografia.toml" }
            .map { url in
                let cabecera = String(leer(url).prefix(300))
                let nombre = primerGrupo("Configuración de «([^»]+)»", cabecera)
                    ?? (url.lastPathComponent.hasPrefix("maqueta-base") ? "Ponencias (maqueta base)" : url.lastPathComponent)
                return Publicacion(nombre: nombre, ruta: url.path)
            }
            .sorted { $0.nombre < $1.nombre }
        // La de la ventana de InDesign, si aún no se ha elegido ninguna aquí
        let deLaVentana = leer(FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/formatear_word_publicacion.txt"))
        let candidatas = [elegir, UserDefaults.standard.string(forKey: "publicacion"), deLaVentana]
        publicacion = candidatas.compactMap { $0 }.first { c in publicaciones.contains { $0.ruta == c } }
            ?? publicaciones.first { $0.ruta.hasSuffix("maqueta-base.toml") }?.ruta
            ?? publicaciones.first?.ruta ?? ""
    }

    var publicacionActual: Publicacion? { publicaciones.first { $0.ruta == publicacion } }

    func datos(_ p: Publicacion) -> DatosPublicacion {
        let t = leer(URL(fileURLWithPath: p.ruta))
        let quitarEscapes = { (s: String) in s.replacingOccurrences(of: "\\\\(.)", with: "$1", options: .regularExpression) }
        let maqueta = primerGrupo("^maqueta\\s*=\\s*\"([^\"]*)\"", t).map { motor.appendingPathComponent(quitarEscapes($0)) }
        return DatosPublicacion(maqueta: maqueta, maquetado: primerGrupo("^maquetado\\s*=\\s*\"([^\"]*)\"", t).map(quitarEscapes) ?? "")
    }

    /// Revista con un .indd por página ([paginas] por_paginas = true: Información Oftalmológica):
    /// «Guardar en el libro…» la guarda como «PAGINA NN[-MM] Tema.indd» en la carpeta del número
    var porPaginas: Bool {
        !publicacion.isEmpty && leer(URL(fileURLWithPath: publicacion)).range(of: "(?m)^por_paginas\\s*=\\s*true", options: .regularExpression) != nil
    }

    /// Revista con foliación por números ([numero] en su .toml: Acta Estrabológica)
    var tieneNumero: Bool {
        !publicacion.isEmpty && leer(URL(fileURLWithPath: publicacion)).range(of: "(?m)^\\[numero\\]", options: .regularExpression) != nil
    }

    /// Foliación y variables del .indd de un número (preparar_numero.py): primero enseña lo que
    /// cambiaría y, si se confirma, lo aplica (un paso de deshacer, sin guardar)
    func prepararNumero() {
        let panel = NSOpenPanel()
        panel.title = "Elige el InDesign del número (en la carpeta «ACTA ESTRABOLOGICA AAAA N.N»)"
        panel.allowedContentTypes = [UTType(filenameExtension: "indd") ?? .data]
        if let c = primerGrupo("(?m)^carpeta\\s*=\\s*\"([^\"]*)\"", leer(URL(fileURLWithPath: publicacion))) {
            panel.directoryURL = URL(fileURLWithPath: UserDefaults.standard.string(forKey: "carpetaNumero") ?? c)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        UserDefaults.standard.set(url.deletingLastPathComponent().deletingLastPathComponent().path, forKey: "carpetaNumero")
        let args = [url.path, "--publicacion", publicacion]
        ejecutar(.galerada, "Foliación de «\(url.lastPathComponent)»", accion: "Número revisado", documento: nil,
                 programa: "preparar_numero.py", args: args) { [weak self] ok in
            guard ok, let self, let texto = self.ejecuciones.last?.texto,
                  texto.contains("Cambiaría:") else { return }
            self.pregunta = Pregunta(titulo: "¿Preparar «\(url.lastPathComponent)»?",
                                     texto: texto + "\n\nSe hace en el documento abierto (o se abre) y no se guarda: un Cmd+Z lo deshace.",
                                     boton: "Preparar") { [weak self] in
                self?.ejecutar(.galerada, "Preparando «\(url.lastPathComponent)»", accion: "Número preparado", documento: nil,
                               programa: "preparar_numero.py", args: args + ["--aplicar"])
            }
        }
    }

    /// Las páginas del documento elegido (una sección de la revista) al .indd del número de su
    /// carpeta (llevar_al_numero.py): primero el resumen, que incluye la foliación del número, y
    /// si se confirma, se aplica (un Cmd+Z en el número, sin guardar)
    func llevarAlNumero() {
        guard let ruta = rutaDestino, let nombre = nombreDestino else {
            aviso = Aviso(titulo: "Elige el documento", texto: "Elige en «Documento» la sección maquetada (guardada en la carpeta del número).")
            return
        }
        let args = [ruta, "--publicacion", publicacion]
        ejecutar(.cierre, "Llevar «\(nombre)» al número", accion: "Revisado para llevar al número", documento: nombre,
                 programa: "llevar_al_numero.py", args: args) { [weak self] ok in
            guard ok, let self, let texto = self.ejecuciones.last?.texto else { return }
            self.pregunta = Pregunta(titulo: "¿Llevar «\(nombre)» al número?",
                                     texto: texto + "\n\nSe hace en el .indd del número (abierto o se abre) y no se guarda: un Cmd+Z lo deshace todo.",
                                     boton: "Llevar al número") { [weak self] in
                self?.ejecutar(.cierre, "Llevando «\(nombre)» al número", accion: "Llevado al número", documento: nombre,
                               programa: "llevar_al_numero.py", args: args + ["--aplicar"])
            }
        }
    }

    /// Portada (sumario) e índice del .indd del número a partir de sus portadillas
    /// (portada_indice.py): vale el documento elegido si es el número o una galerada de su carpeta;
    /// si no hay ninguno, se pide el número. Primero enseña lo que pondría y, si se confirma, lo
    /// aplica (un Cmd+Z en el número, sin guardar)
    func portadaIndice() {
        var ruta = rutaDestino
        if ruta == nil {
            let panel = NSOpenPanel()
            panel.title = "Elige el InDesign del número (en la carpeta «ACTA ESTRABOLOGICA AAAA N.N»)"
            panel.allowedContentTypes = [UTType(filenameExtension: "indd") ?? .data]
            if let c = primerGrupo("(?m)^carpeta\\s*=\\s*\"([^\"]*)\"", leer(URL(fileURLWithPath: publicacion))) {
                panel.directoryURL = URL(fileURLWithPath: UserDefaults.standard.string(forKey: "carpetaNumero") ?? c)
            }
            guard panel.runModal() == .OK, let url = panel.url else { return }
            ruta = url.path
        }
        guard let ruta else { return }
        let nombre = nombreDestino ?? URL(fileURLWithPath: ruta).lastPathComponent
        let args = [ruta, "--publicacion", publicacion]
        ejecutar(.cierre, "Portada e índice", accion: "Portada e índice revisados", documento: nombre,
                 programa: "portada_indice.py", args: args) { [weak self] ok in
            guard ok, let self, let texto = self.ejecuciones.last?.texto, texto.contains("Cambiaría:") else { return }
            self.pregunta = Pregunta(titulo: "¿Rehacer la portada y el índice?",
                                     texto: texto + "\n\nSe hace en el .indd del número (abierto o se abre) y no se guarda: un Cmd+Z lo deshace todo.",
                                     boton: "Rehacer") { [weak self] in
                self?.ejecutar(.cierre, "Rehaciendo la portada y el índice", accion: "Portada e índice hechos", documento: nombre,
                               programa: "portada_indice.py", args: args + ["--aplicar"])
            }
        }
    }

    /// Carpeta y documento base del número siguiente (crear_numero.py): copia del último número
    /// con solo las páginas comunes y las variables nuevas. Primero dice qué haría y pregunta.
    func crearNumero() {
        let args = ["--publicacion", publicacion]
        ejecutar(.galerada, "Número nuevo", accion: "Número nuevo revisado", documento: nil,
                 programa: "crear_numero.py", args: args) { [weak self] ok in
            guard ok, let self, let texto = self.ejecuciones.last?.texto, texto.contains("Cambiaría:") else { return }
            let numero = texto.components(separatedBy: "\n").first ?? "el número nuevo"
            self.pregunta = Pregunta(titulo: "¿Crear el número?",
                                     texto: texto.replacingOccurrences(of: "\nCambiaría: se crea la carpeta y el documento base (el número anterior no se toca).", with: "") +
                                         "\n\nSe crean la carpeta y el documento base en el servidor; el número anterior no se toca.",
                                     boton: "Crear") { [weak self] in
                self?.ejecutar(.galerada, numero, accion: "Número creado", documento: nil,
                               programa: "crear_numero.py", args: args + ["--aplicar"])
            }
        }
    }

    func elegirMaquetado() {
        let panel = NSOpenPanel()
        panel.title = "Elige el último InDesign maquetado de la publicación (no se modifica: se trabaja con una copia)"
        panel.allowedContentTypes = [UTType(filenameExtension: "indd") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let propuesto = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "\\s*N\\.?\\s*\\d+$", with: "", options: [.regularExpression, .caseInsensitive])
        nuevaPublicacion = NuevaPublicacion(maquetado: url, nombre: propuesto)
    }

    func crearPublicacion(_ n: NuevaPublicacion) {
        let nombre = n.nombre.trimmingCharacters(in: .whitespaces)
        guard !nombre.isEmpty else { return }
        ejecutar(nil, "Creando la publicación «\(nombre)»", accion: "Publicación creada", documento: nil,
                 programa: "nueva_publicacion.py", args: [n.maquetado.path, "--nombre", nombre]) { [weak self] _ in
            self?.cargarPublicaciones(elegir: motor.appendingPathComponent("publicaciones/\(slug(nombre)).toml").path)
        }
    }

    func prepararActualizacion(_ pub: Publicacion) {
        let d = datos(pub)
        guard let maqueta = d.maqueta else { return }
        if let abierto = documentos.first(where: { $0.ruta == maqueta.path || $0.ruta == d.nueva?.path }) {
            aviso = Aviso(titulo: "Documento abierto", texto: "«\(abierto.nombre)» está abierto: ciérralo antes de actualizar la maqueta.")
            return
        }
        let panel = NSOpenPanel()
        panel.title = "Elige el InDesign maquetado más reciente de «\(pub.nombre)» (no se modifica: se trabaja con una copia)"
        panel.allowedContentTypes = [UTType(filenameExtension: "indd") ?? .data]
        if !d.maquetado.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: d.maquetado).deletingLastPathComponent().deletingLastPathComponent()
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        ejecutar(nil, "Preparando la maqueta nueva de «\(pub.nombre)»", accion: "Maqueta preparada", documento: nil,
                 programa: "nueva_publicacion.py", args: [url.path, "--actualizar", pub.ruta]) { [weak self] _ in
            guard let self, let json = d.pendiente, let datos = try? Data(contentsOf: json),
                  let o = try? JSONSerialization.jsonObject(with: datos) as? [String: Any] else { return }
            self.informe = InformeActualizacion(publicacion: pub, informe: o["informe"] as? String ?? "",
                                                avisos: o["avisos"] as? Int ?? 0)
        }
    }

    /// La de por defecto del motor: su maqueta («Maqueta base.indd») es la del proyecto y no se borra
    func esBase(_ p: Publicacion) -> Bool { p.ruta.hasSuffix("/maqueta-base.toml") }

    /// Todo lo que deja una publicación: su .toml, su maqueta, las anteriores guardadas al
    /// actualizarla («<maqueta> 2026-10-27.indd») y una actualización a medias («(nueva)»)
    func archivos(_ p: Publicacion) -> [URL] {
        let fm = FileManager.default
        var r = [URL(fileURLWithPath: p.ruta)]
        let d = datos(p)
        let maquetas = motor.appendingPathComponent("publicaciones/maquetas")
        guard let maqueta = d.maqueta, maqueta.path.hasPrefix(maquetas.path + "/") else { return r }
        r += [maqueta, d.nueva, d.pendiente].compactMap { $0 }.filter { fm.fileExists(atPath: $0.path) }
        let base = NSRegularExpression.escapedPattern(for: maqueta.deletingPathExtension().lastPathComponent)
        let anteriores = maquetas.appendingPathComponent("anteriores")
        let nombres = (try? fm.contentsOfDirectory(atPath: anteriores.path)) ?? []
        r += nombres.filter { $0.range(of: "^\(base) \\d{4}-\\d{2}-\\d{2}(-\\d+)?\\.indd$", options: .regularExpression) != nil }
            .sorted().map { anteriores.appendingPathComponent($0) }
        return r
    }

    func borrarPublicacion() {
        guard let p = publicacionActual else { return }
        guard !esBase(p) else {
            aviso = Aviso(titulo: "No se puede borrar", texto: "«\(p.nombre)» es la publicación por defecto del motor.")
            return
        }
        let lista = archivos(p)
        if let abierto = documentos.first(where: { d in lista.contains { $0.path == d.ruta } }) {
            aviso = Aviso(titulo: "Documento abierto", texto: "«\(abierto.nombre)» está abierto: ciérralo antes de borrar la publicación.")
            return
        }
        let relativos = lista.map { $0.path.replacingOccurrences(of: motor.path + "/", with: "") }
        pregunta = Pregunta(titulo: "¿Borrar la publicación «\(p.nombre)»?",
                            texto: "Van a la Papelera (se pueden recuperar desde allí):\n\n" + relativos.map { "• " + $0 }.joined(separator: "\n") +
                                "\n\nLos capítulos ya montados con ella no se tocan.",
                            boton: "Borrar") { [weak self] in
            guard let self else { return }
            var e = Ejecucion(seccion: nil, titulo: "Publicación «\(p.nombre)» borrada", accion: "Publicación borrada", documento: nil)
            var ok = true
            for (url, rel) in zip(lista, relativos) {
                do {
                    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                    e.texto += "A la Papelera: \(rel)\n"
                } catch {
                    ok = false
                    e.texto += "Error con \(rel): \(error.localizedDescription)\n"
                }
            }
            e.fin = Date()
            e.ok = ok
            self.ejecuciones.append(e)
            self.vista = e.id
            self.cargarPublicaciones()
        }
    }

    func cerrarActualizacion(_ i: InformeActualizacion, guardar: Bool) {
        ejecutar(nil, (guardar ? "Guardando" : "Descartando") + " la maqueta nueva de «\(i.publicacion.nombre)»",
                 accion: guardar ? "Maqueta guardada" : "Maqueta descartada", documento: nil,
                 programa: "nueva_publicacion.py", args: [guardar ? "--confirmar" : "--descartar", i.publicacion.ruta])
    }

    // MARK: Procesos

    var ejecucionEnCurso: Ejecucion? { ejecuciones.first { $0.id == enCurso } }
    var ejecucionVista: Ejecucion? { ejecuciones.first { $0.id == vista } ?? ejecuciones.last }

    func segundos(_ e: Ejecucion) -> Int { Int((e.fin ?? ahora).timeIntervalSince(e.inicio)) }

    /// Lanza «python3 -I programa args» en la carpeta del motor y va recogiendo su salida
    func ejecutar(_ seccion: Seccion?, _ titulo: String, accion: String, documento: String?,
                  programa: String, args: [String], alTerminar: ((Bool) -> Void)? = nil) {
        guard enCurso == nil else {
            aviso = Aviso(titulo: "Hay un paso en marcha", texto: "Espera a que termine «\(ejecucionEnCurso?.titulo ?? "")» o detenlo.")
            return
        }
        guard motorEncontrado else {
            aviso = Aviso(titulo: "No encuentro el motor", texto: "Falta la carpeta «\(motor.path)».")
            return
        }
        let e = Ejecucion(seccion: seccion, titulo: titulo, accion: accion, documento: documento)
        ejecuciones.append(e)
        enCurso = e.id
        vista = e.id
        ahora = Date()
        detenido = false
        pendiente = Data()

        let p = Process()
        p.executableURL = URL(fileURLWithPath: python)
        p.arguments = ["-I", programa] + args
        p.currentDirectoryURL = motor
        var entorno = ProcessInfo.processInfo.environment
        entorno["LANG"] = "es_ES.UTF-8"
        entorno["LC_ALL"] = "es_ES.UTF-8"
        entorno["PYTHONUNBUFFERED"] = "1"
        p.environment = entorno
        let tubo = Pipe()
        p.standardOutput = tubo
        p.standardError = tubo
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch {
            anadir(e.id, Data("No se ha podido lanzar \(programa): \(error.localizedDescription)\n".utf8))
            terminar(e.id, estado: 1, alTerminar: alTerminar)
            return
        }
        proceso = p
        // Leer y terminar desde el mismo hilo: la salida llega entera y en orden antes del final
        DispatchQueue.global().async {
            let lector = tubo.fileHandleForReading
            while true {
                let datos = lector.availableData
                if datos.isEmpty { break }
                DispatchQueue.main.async { MainActor.assumeIsolated { self.anadir(e.id, datos) } }
            }
            p.waitUntilExit()
            let estado = p.terminationStatus
            DispatchQueue.main.async { MainActor.assumeIsolated { self.terminar(e.id, estado: estado, alTerminar: alTerminar) } }
        }
    }

    private func anadir(_ id: UUID, _ datos: Data, final: Bool = false) {
        pendiente.append(datos)
        // Solo hasta el último salto de línea: un carácter de varios bytes puede venir partido
        let corte = final ? pendiente.endIndex : (pendiente.lastIndex(of: 0x0A).map { pendiente.index(after: $0) } ?? pendiente.startIndex)
        guard corte > pendiente.startIndex, let i = ejecuciones.firstIndex(where: { $0.id == id }) else { return }
        ejecuciones[i].texto += String(decoding: pendiente[..<corte], as: UTF8.self)
        pendiente = Data(pendiente[corte...])
    }

    private func terminar(_ id: UUID, estado: Int32, alTerminar: ((Bool) -> Void)?) {
        anadir(id, Data(), final: true)
        proceso = nil
        enCurso = nil
        guard let i = ejecuciones.firstIndex(where: { $0.id == id }) else { return }
        let texto = ejecuciones[i].texto
        let ok = estado == 0 && !detenido && !texto.contains("Traceback (most recent call last)")
        ejecuciones[i].fin = Date()
        ejecuciones[i].ok = ok
        if detenido { ejecuciones[i].texto += "\n— Detenido —" }
        let e = ejecuciones[i]
        if let s = e.seccion, let doc = e.documento { anotar(doc, s, e.accion, ok) }
        if let doc = e.documento, !detenido { guardarAvisos(doc, e) }
        // Si no ha podido terminar, además de en la consola, en una ventana (como en Gráficos y Cuadros)
        if !ok && !detenido {
            let lineas = texto.components(separatedBy: "\n")
            let errores = lineas.filter { $0.hasPrefix("ERROR") || $0.hasPrefix("Error") }
            let cola = lineas.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.suffix(6)
            aviso = Aviso(titulo: "«\(e.titulo)» no ha terminado",
                          texto: (errores.isEmpty ? Array(cola) : errores).joined(separator: "\n"))
        }
        // Si se estaba en InDesign, el icono del Dock avisa de que ha terminado
        if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
        alTerminar?(ok)
        actualizarDocumentos()
    }

    func detener() {
        guard let p = proceso, p.isRunning else { return }
        detenido = true
        // También los hijos (el osascript que habla con InDesign)
        let pkill = Process()
        pkill.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        pkill.arguments = ["-TERM", "-P", String(p.processIdentifier)]
        try? pkill.run()
        pkill.waitUntilExit()
        p.terminate()
    }

    func anotar(_ documento: String, _ s: Seccion, _ accion: String, _ ok: Bool) {
        estados[documento, default: [:]][s.rawValue] = Hecho(accion: accion, fecha: Date(), ok: ok)
        if let datos = try? JSONEncoder().encode(estados) { UserDefaults.standard.set(datos, forKey: "estados") }
    }

    // MARK: Avisos

    /// Guarda los avisos de una ejecución (una galerada nueva empieza de cero)
    func guardarAvisos(_ doc: String, _ e: Ejecucion) {
        if e.accion == "Galerada montada" { avisosGuardados[doc] = [:] }
        avisosGuardados[doc, default: [:]][e.accion] = RegistroAvisos(titulo: e.titulo, fecha: e.fin ?? Date(),
                                                                      lineas: lineasAviso(e.texto))
        if let datos = try? JSONEncoder().encode(avisosGuardados) { UserDefaults.standard.set(datos, forKey: "avisos") }
    }

    /// Los avisos de la última de estas acciones hecha en el documento
    func avisos(_ doc: String?, _ acciones: [String]) -> RegistroAvisos? {
        guard let doc, let delDoc = avisosGuardados[doc] else { return nil }
        return acciones.compactMap { delDoc[$0] }.max { $0.fecha < $1.fecha }
    }

    /// Los que quedan por resolver
    func numeroAvisos(_ doc: String?, _ acciones: [String]) -> Int { avisos(doc, acciones)?.pendientes.count ?? 0 }

    func verAvisos(_ doc: String?, _ acciones: [String], _ titulo: String) {
        guard let doc, let delDoc = avisosGuardados[doc],
              let ultima = acciones.filter({ delDoc[$0] != nil }).max(by: { delDoc[$0]!.fecha < delDoc[$1]!.fecha }) else { return }
        hojaAvisos = VistaAvisos(titulo: titulo, documento: doc, acciones: [ultima])
    }

    /// Todos los avisos del documento (la última vez de cada acción), del más antiguo al último
    func avisosDelDocumento(_ doc: String?) -> [RegistroAvisos] {
        guard let doc, let delDoc = avisosGuardados[doc] else { return [] }
        return delDoc.values.filter { !$0.lineas.isEmpty }.sorted { $0.fecha < $1.fecha }
    }

    /// Los registros de unas acciones del documento, del más antiguo al último (para la hoja)
    func registros(_ doc: String, _ acciones: [String]) -> [(accion: String, registro: RegistroAvisos)] {
        guard let delDoc = avisosGuardados[doc] else { return [] }
        return acciones.compactMap { a in delDoc[a].map { (a, $0) } }
            .filter { !$0.registro.lineas.isEmpty }.sorted { $0.registro.fecha < $1.registro.fecha }
    }

    /// Marca (o desmarca) avisos como resueltos; se guarda con los avisos
    func resolver(_ doc: String, _ accion: String, _ cuales: [Int], _ resuelto: Bool) {
        guard var r = avisosGuardados[doc]?[accion] else { return }
        var s = Set(r.resueltos ?? [])
        if resuelto { s.formUnion(cuales) } else { s.subtract(cuales) }
        r.resueltos = s.sorted()
        avisosGuardados[doc]?[accion] = r
        if let datos = try? JSONEncoder().encode(avisosGuardados) { UserDefaults.standard.set(datos, forKey: "avisos") }
    }

    /// La diana de un aviso: InDesign va a lo que dice su marca (jsx/ver_marca.jsx del motor)
    func verEnInDesign(_ marca: String) {
        let jsx = motor.appendingPathComponent("jsx/ver_marca.jsx").path
        let guion = """
        tell application id "com.adobe.InDesign"
        do script (POSIX file \(cadenaAS(jsx))) language javascript with arguments {\(cadenaAS(marca))}
        end tell
        """
        Task {
            let r = await osascript(guion, espera: 30)
            if !r.ok || r.texto.hasPrefix("ERROR") {
                aviso = Aviso(titulo: "No puedo ir allí en InDesign",
                              texto: r.texto.replacingOccurrences(of: "ERROR: ", with: "").isEmpty ? "InDesign no responde." :
                                     r.texto.replacingOccurrences(of: "ERROR: ", with: ""))
            }
        }
    }

    // MARK: Recorrido del capítulo

    func hecho(_ p: PasoCapitulo, _ doc: String?) -> Bool {
        guard let doc else { return false }
        return recorrido[doc]?[p.rawValue] != nil
    }

    func marcar(_ p: PasoCapitulo, _ docs: [String], hecho: Bool = true) {
        for doc in docs {
            recorrido[doc, default: [:]][p.rawValue] = hecho ? Date() : nil
            if porConfirmar[doc] == p { porConfirmar[doc] = nil }
        }
        if let datos = try? JSONEncoder().encode(recorrido) { UserDefaults.standard.set(datos, forKey: "recorrido") }
        // Cierre terminado («Terminar» de Revisar cierre o «Finalizar capítulo»): a su sitio del libro
        if p == .cierre && hecho && docs.count == 1 { proponerGuardar(docs[0], automatico: true) }
    }

    /// Documentos a los que afecta una acción: el elegido o todos los abiertos
    var docsDestino: [String] { nombreDestino.map { [$0] } ?? documentos.map(\.nombre) }

    func siguiente(_ doc: String?) -> PasoCapitulo? {
        PasoCapitulo.allCases.first { !hecho($0, doc) }
    }

    /// «Ojo, faltan…» para los documentos con pasos anteriores sin hacer (solo los que lleva la app)
    func pendientesAntes(_ p: PasoCapitulo) -> String {
        let lineas = docsDestino.compactMap { doc -> String? in
            guard recorrido[doc] != nil else { return nil }
            let faltan = PasoCapitulo.allCases.filter { $0.orden < p.orden && !hecho($0, doc) }
            return faltan.isEmpty ? nil : "«\(doc)»: " + faltan.map(\.titulo).joined(separator: ", ")
        }
        return lineas.isEmpty ? "" : "\n\nOjo, pasos anteriores sin hacer:\n" + lineas.joined(separator: "\n")
    }

    /// Lanza el paso (el botón «Siguiente» y los del recorrido)
    func lanzar(_ p: PasoCapitulo) {
        switch p {
        case .galerada: elegirWord()
        case .seccion: seccionDelDestino()
        case .marcas: abrirEnInDesign("recorrer_marcas.jsx", "Recorrer marcas", .galerada, paso: .marcas)
        case .correcciones: abrirEnInDesign("revisar_correcciones.jsx", "Revisar correcciones", .tipografia, paso: .correcciones)
        case .dudas: buscarDudas()
        case .revisarDudas: abrirEnInDesign("revisar_dudas.jsx", "Revisar dudas", .tipografia, paso: .revisarDudas)
        case .cierre: abrirEnInDesign("revisar_cierre.jsx", "Revisar cierre", .cierre, paso: .cierre)
        }
    }

    /// Abre una ventana del motor dentro de InDesign con el documento elegido delante; si es un
    /// paso del recorrido, queda esperando a que el usuario confirme que lo ha terminado
    func abrirEnInDesign(_ jsx: String, _ titulo: String, _ seccion: Seccion, paso: PasoCapitulo? = nil) {
        guard enCurso == nil else {
            aviso = Aviso(titulo: "Hay un paso en marcha", texto: "Espera a que termine «\(ejecucionEnCurso?.titulo ?? "")».")
            return
        }
        guard let a = argsDocumento(admiteTodos: false) else { return }
        let documento = a[1]
        let guion = """
        with timeout of 300 seconds
        tell application id "com.adobe.InDesign"
        activate
        do script (POSIX file \(cadenaAS(lanzadorJSX.path))) language javascript with arguments {\(cadenaAS(motor.appendingPathComponent("jsx/" + jsx).path)), \(cadenaAS(documento)), \(cadenaAS(publicacion))}
        end tell
        end timeout
        """
        var e = Ejecucion(seccion: seccion, titulo: titulo, accion: titulo, documento: documento)
        e.texto = "Abriendo «\(titulo)» en InDesign con «\(documento)» delante…\n"
        ejecuciones.append(e)
        vista = e.id
        Task {
            let r = await osascript(guion, espera: 300)
            guard let i = ejecuciones.firstIndex(where: { $0.id == e.id }) else { return }
            let ok = r.ok && (r.texto == "ok" || r.texto.hasPrefix("ok "))
            let cuenta = ok && r.texto.hasPrefix("ok ") ? Int(r.texto.dropFirst(3)) : nil
            if cuenta == 0 {
                // Nada que recorrer (Recorrer marcas sin marcas): el paso queda hecho sin preguntar
                ejecuciones[i].texto += "No hay ninguna marca en «\(documento)»: no hay nada que recorrer, el paso queda hecho."
                if let paso { marcar(paso, [documento]) }
            } else {
                ejecuciones[i].texto += ok ? "La ventana está abierta en InDesign: sigue allí." + (cuenta.map { " (\($0) marcas)" } ?? "")
                                           : (r.texto.isEmpty ? "InDesign no ha respondido." : r.texto)
                if ok, let paso, !hecho(paso, documento) { porConfirmar[documento] = paso }
            }
            ejecuciones[i].fin = Date()
            ejecuciones[i].ok = ok
        }
    }

    // MARK: Galerada

    func elegirWord() {
        let panel = NSOpenPanel()
        panel.title = "Elige el Word del capítulo (varios con Cmd si las tablas o figuras vienen aparte)"
        panel.message = "Las imágenes no hace falta elegirlas: se cogen de la misma carpeta, que da nombre al capítulo."
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = ["docx", "doc"].compactMap { UTType(filenameExtension: $0) }
        let ultima = UserDefaults.standard.string(forKey: "carpetaWord").map { URL(fileURLWithPath: $0) }
        panel.directoryURL = ultima ?? motor.appendingPathComponent("Documentos Word")
        guard panel.runModal() == .OK else { return }
        importar(panel.urls)
    }

    func importar(_ urls: [URL]) {
        let words = urls.filter { ["docx", "doc"].contains($0.pathExtension.lowercased()) && !$0.lastPathComponent.hasPrefix("~$") }
        guard let primero = words.first else {
            aviso = Aviso(titulo: "No es un Word", texto: "Arrastra uno o varios .docx (o .doc) del capítulo.")
            return
        }
        let carpeta = primero.deletingLastPathComponent()
        guard words.allSatisfy({ $0.deletingLastPathComponent().path == carpeta.path }) else {
            aviso = Aviso(titulo: "Carpetas distintas", texto: "Los Word de un capítulo tienen que estar en la misma carpeta.")
            return
        }
        let nombre = carpeta.lastPathComponent
        if documentos.contains(where: { $0.nombre == nombre + ".indd" }) {
            aviso = Aviso(titulo: "Documento abierto", texto: "«\(nombre).indd» está abierto: ciérralo antes de volver a importarlo.")
            return
        }
        UserDefaults.standard.set(carpeta.deletingLastPathComponent().path, forKey: "carpetaWord")
        // Antes de importar, confirmar con qué publicación (se puede cambiar en la hoja)
        importacion = Importacion(nombre: nombre, words: words)
    }

    func confirmarImportacion(_ i: Importacion, seccion: SeccionPublicacion? = nil, fondo: Bool = false) {
        if let seccion { UserDefaults.standard.set(seccion.clave, forKey: "seccion:" + publicacion) }
        let titulo = "Importando «\(i.nombre)»" + (i.words.count > 1 ? " (\(i.words.count) Word)" : "") +
            " con «\(publicacionActual?.nombre ?? "")»" + (seccion.map { " · \($0.nombre)" } ?? "") + (fondo ? " · sobre fondo de color" : "")
        ejecutar(.galerada, titulo, accion: "Galerada montada", documento: i.nombre + ".indd",
                 programa: "importar.py",
                 args: i.words.map(\.path) + ["--publicacion", publicacion] + (seccion.map { ["--seccion", $0.clave] } ?? [])
                    + (fondo ? ["--fondo"] : [])) { [weak self] ok in
            guard ok, let self else { return }
            self.importaciones[i.nombre + ".indd"] = ImportacionHecha(words: i.words.map(\.path), publicacion: self.publicacion,
                                                                     seccion: seccion?.clave, fondo: fondo ? true : nil)
            if let datos = try? JSONEncoder().encode(self.importaciones) { UserDefaults.standard.set(datos, forKey: "importaciones") }
            self.destino = .documento(i.nombre + ".indd")
            // Galerada nueva: el recorrido del capítulo empieza de cero
            self.recorrido[i.nombre + ".indd"] = nil
            self.porConfirmar[i.nombre + ".indd"] = nil
            self.marcar(.galerada, [i.nombre + ".indd"])
            // La cornisa suele tomar el marcador y el prefijo de sección: preguntar si se cambian
            self.pedirSeccion(i.nombre + ".indd", trasImportar: true)
        }
    }

    // MARK: Reiniciar

    /// Volver a importar el documento elegido desde cero: se cierra en InDesign sin guardar (el
    /// importador manda el anterior a la Papelera), se olvidan sus pasos y avisos y se importa
    /// otra vez el mismo Word con la misma publicación y sección. Si no se importó con la app
    /// (o antes de existir este botón), se elige el Word.
    func reiniciar() {
        guard enCurso == nil else {
            aviso = Aviso(titulo: "Hay un paso en marcha", texto: "Espera a que termine «\(ejecucionEnCurso?.titulo ?? "")».")
            return
        }
        guard let doc = nombreDestino else {
            aviso = Aviso(titulo: "Elige un documento", texto: "Elige arriba el documento que quieres volver a importar.")
            return
        }
        let previa = importaciones[doc].flatMap { h -> ImportacionHecha? in
            h.words.allSatisfy { FileManager.default.fileExists(atPath: $0) } ? h : nil
        }
        let ruta = documentos.first { $0.nombre == doc }?.ruta
        var texto = ""
        if ruta != nil { texto += "Se cierra «\(doc)» en InDesign SIN GUARDAR: lo que hayas cambiado a mano se pierde (el documento anterior va a la Papelera al importar).\n\n" }
        texto += "Se borran los pasos hechos y los avisos de este documento"
        if let previa {
            let pub = publicaciones.first { $0.ruta == previa.publicacion }?.nombre ?? URL(fileURLWithPath: previa.publicacion).lastPathComponent
            let sec = previa.seccion.flatMap { c in SeccionPublicacion.leer(previa.publicacion).first { $0.clave == c }?.nombre }
            texto += " y se vuelve a importar:\n\n" + previa.words.map { "• " + URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: "\n") +
                "\n\nPublicación: \(pub)" + (sec.map { " · \($0)" } ?? "") + (previa.fondo == true ? " · sobre fondo de color" : "")
        } else {
            texto += ". No sé con qué Word se importó (o ya no está): luego lo eliges."
        }
        pregunta = Pregunta(titulo: "¿Reiniciar «\(doc)»?", texto: texto, boton: "Reiniciar") { [weak self] in
            self?.hacerReinicio(doc, ruta: ruta, previa: previa)
        }
    }

    private func hacerReinicio(_ doc: String, ruta: String?, previa: ImportacionHecha?) {
        Task {
            if let ruta {
                // Solo ese documento (por su ruta), sin guardar
                let js = "var r='no estaba abierto'; for(var i=app.documents.length-1;i>=0;i--){var d=app.documents[i]; try{ if(d.fullName.fsName==File(arguments[0]).fsName){ d.close(SaveOptions.NO); r='ok'; } }catch(e){}} r;"
                let guion = """
                tell application id "com.adobe.InDesign"
                do script \(cadenaAS(js)) language javascript with arguments {\(cadenaAS(ruta))}
                end tell
                """
                let r = await osascript(guion, espera: 60)
                if !r.ok {
                    aviso = Aviso(titulo: "No he podido cerrar «\(doc)»", texto: r.texto.isEmpty ? "InDesign no responde." : r.texto)
                    return
                }
            }
            recorrido[doc] = nil
            porConfirmar[doc] = nil
            estados[doc] = nil
            avisosGuardados[doc] = nil
            if let datos = try? JSONEncoder().encode(recorrido) { UserDefaults.standard.set(datos, forKey: "recorrido") }
            if let datos = try? JSONEncoder().encode(estados) { UserDefaults.standard.set(datos, forKey: "estados") }
            if let datos = try? JSONEncoder().encode(avisosGuardados) { UserDefaults.standard.set(datos, forKey: "avisos") }
            actualizarDocumentos()
            guard let previa else { elegirWord(); return }
            if publicaciones.contains(where: { $0.ruta == previa.publicacion }) { publicacion = previa.publicacion }
            let sec = previa.seccion.flatMap { c in SeccionPublicacion.leer(previa.publicacion).first { $0.clave == c } }
            let nombre = String(doc.dropLast(5))
            confirmarImportacion(Importacion(nombre: nombre, words: previa.words.map { URL(fileURLWithPath: $0) }), seccion: sec,
                                 fondo: previa.fondo ?? false)
        }
    }

    // MARK: Sección

    private func guionSeccion(_ documento: String, _ extra: [String]) -> String {
        let jsx = proyecto.appendingPathComponent("jsx/seccion.jsx").path
        return """
        with timeout of 60 seconds
        tell application id "com.adobe.InDesign" to do script (POSIX file \(cadenaAS(jsx))) language javascript with arguments {\(([documento] + extra).map(cadenaAS).joined(separator: ", "))}
        end timeout
        """
    }

    /// Lee el marcador y el prefijo de sección del documento (y, si la publicación tiene partes,
    /// el título de la parte) y abre la hoja para cambiarlos
    func pedirSeccion(_ documento: String, trasImportar: Bool) {
        let toml = publicacion
        Task {
            let partes = await Task.detached { Partes.leer(toml) }.value
            let r = await osascript(guionSeccion(documento, ["leer"] + (partes.map { [$0.variable] } ?? [])), espera: 60)
            guard r.ok, r.texto.components(separatedBy: "\t").count >= 2, !r.texto.hasPrefix("ERROR") else {
                if !trasImportar { aviso = Aviso(titulo: "No se puede leer la sección", texto: r.texto.isEmpty ? "InDesign no responde." : r.texto) }
                return
            }
            let campos = r.texto.trimmingCharacters(in: CharacterSet(charactersIn: "|")).components(separatedBy: "\t")
            seccion = SeccionDoc(documento: documento, marcador: campos[0], prefijo: campos[1],
                                 incluyePrefijo: campos.count > 2 && campos[2] == "true", trasImportar: trasImportar,
                                 partes: partes, tituloParte: campos.count > 3 ? campos[3] : "",
                                 estadoVariable: campos.count > 4 ? campos[4] : "")
        }
    }

    func seccionDelDestino() {
        guard let a = argsDocumento(admiteTodos: false) else { return }
        pedirSeccion(a[1], trasImportar: false)
    }

    func ponerSeccion(_ s: SeccionDoc, marcador: String, prefijo: String, tituloParte: String? = nil) {
        let variable = tituloParte != nil ? s.partes?.variable : nil
        Task {
            let r = await osascript(guionSeccion(s.documento, ["poner", marcador, prefijo] + (variable.map { [$0, tituloParte!] } ?? [])), espera: 60)
            var e = Ejecucion(seccion: .galerada, titulo: "Sección de «\(s.documento)»", accion: "Sección cambiada", documento: s.documento)
            e.ok = r.ok && !r.texto.hasPrefix("ERROR")
            e.texto = e.ok == true ? "Marcador de sección: «\(marcador)»\nPrefijo de sección: «\(prefijo)»" +
                                     (variable.map { "\nVariable «\($0)»: «\(tituloParte!)»" } ?? "") + "\nLa numeración de páginas no cambia."
                                   : (r.texto.isEmpty ? "InDesign no responde." : r.texto)
            e.fin = Date()
            ejecuciones.append(e)
            vista = e.id
            if e.ok == true { marcar(.seccion, [s.documento]) }
        }
    }

    /// «Dejar como está» tras importar también cuenta como sección revisada
    func dejarSeccion(_ s: SeccionDoc) {
        if s.trasImportar { marcar(.seccion, [s.documento]) }
    }

    // MARK: Tipografía

    func buscarDudas() {
        guard let a = argsDocumento(admiteTodos: true) else { return }
        let docs = docsDestino, faltan = pendientesAntes(.dudas)
        pregunta = Pregunta(titulo: "¿Buscar dudas?",
                            texto: "En \(textoDestino). Se vuelven a marcar todas: lo que no hayas revisado de una pasada anterior vuelve a aparecer." + faltan,
                            boton: faltan.isEmpty ? "Buscar" : "Buscar igualmente") { [weak self] in
            guard let self else { return }
            var args = a + ["--marcar", "--maqueta", self.publicacion]
            if self.conClaude { args.append("--claude") }
            self.ejecutar(.tipografia, "Buscando dudas en \(self.textoDestino)" + (self.conClaude ? " (con Claude)" : ""),
                          accion: "Dudas marcadas", documento: self.nombreDestino, programa: "dudas.py", args: args) { [weak self] ok in
                if ok { self?.marcar(.dudas, docs) }
            }
        }
    }

    // MARK: Cierre

    func cierre(aplicar: Bool) {
        guard let a = argsDocumento(admiteTodos: true) else { return }
        let docs = docsDestino
        let hacer = { [weak self] in
            guard let self else { return }
            self.ejecutar(.cierre, (aplicar ? "Finalizando " : "Simulando el cierre de ") + self.textoDestino,
                          accion: aplicar ? "Capítulo finalizado" : "Cierre simulado", documento: self.nombreDestino,
                          programa: "finalizar.py", args: a + (aplicar ? ["--aplicar"] : []) + ["--publicacion", self.publicacion]) { [weak self] ok in
                if ok && aplicar { self?.marcar(.cierre, docs) }
            }
        }
        // Finalizar sin confirmación (norma del usuario), salvo si quedan pasos sin hacer
        let faltan = aplicar ? pendientesAntes(.cierre) : ""
        if faltan.isEmpty { hacer() }
        else { pregunta = Pregunta(titulo: "¿Finalizar con pasos sin hacer?", texto: "En \(textoDestino)." + faltan,
                                   boton: "Finalizar igualmente", hacer: hacer) }
    }

    // MARK: Guardar en el libro

    /// Sitio definitivo de un documento maquetado: el capítulo con su número en el libro (.indb)
    /// que hay en la carpeta del Word o por encima de ella
    struct SitioEnLibro: Sendable {
        var libro: URL?              // el .indb
        var numero: Int?             // número del capítulo
        var capitulos: [String] = [] // entradas del libro con ese número
        var carpetaWord: URL?
    }

    /// Las rutas de los capítulos de un .indb (las guarda como «file:/Volumes/…%20….indd»)
    nonisolated static func capitulosDelLibro(_ indb: URL) -> [String] {
        guard let datos = try? Data(contentsOf: indb) else { return [] }
        let texto = String(decoding: datos.map { $0 < 0x20 || $0 > 0x7E ? 0x0A : $0 }, as: UTF8.self)
        guard let re = try? NSRegularExpression(pattern: "file:(/[!-~]+?\\.indd)") else { return [] }
        var vistos: [String] = []
        for m in re.matches(in: texto, range: NSRange(texto.startIndex..., in: texto)) {
            guard let r = Range(m.range(at: 1), in: texto), let ruta = String(texto[r]).removingPercentEncoding,
                  !vistos.contains(ruta) else { continue }
            vistos.append(ruta)
        }
        return vistos
    }

    /// Número inicial de un nombre de archivo («10 SEG 2027.indd» → 10) o el primero que lleve
    /// («Capitulo 10.indd» → 10)
    nonisolated static func numeroEn(_ nombre: String, alPrincipio: Bool) -> Int? {
        primerGrupo(alPrincipio ? "^\\s*(\\d+)" : "(\\d+)", nombre).flatMap { Int($0) }
    }

    nonisolated static func buscarSitio(ruta: String, nombre: String, words: [String]) -> SitioEnLibro {
        var s = SitioEnLibro()
        let fm = FileManager.default
        // El número: el que el motor puso al capítulo (renumerado) o el del nombre de la galerada
        let manifiesto = URL(fileURLWithPath: ruta).deletingLastPathComponent().appendingPathComponent("manifiesto.json")
        var words = words
        if let datos = try? Data(contentsOf: manifiesto),
           let m = try? JSONSerialization.jsonObject(with: datos) as? [String: Any] {
            if let c = m["capitulo"] as? [String: Any], let n = c["numero_documento"] as? String { s.numero = Int(n) }
            if words.isEmpty, let w = m["words"] as? [String] { words = w }
        }
        if s.numero == nil { s.numero = numeroEn(nombre, alPrincipio: false) }
        guard let word = words.first else { return s }
        var carpeta = URL(fileURLWithPath: word).deletingLastPathComponent()
        s.carpetaWord = carpeta
        for _ in 0..<5 {
            let indb = ((try? fm.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
                .filter { $0.pathExtension.lowercased() == "indb" }
                .max { (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast) ?? .distantPast <
                       (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast) ?? .distantPast }
            if let indb {
                s.libro = indb
                if let n = s.numero {
                    s.capitulos = capitulosDelLibro(indb).filter { numeroEn(URL(fileURLWithPath: $0).lastPathComponent, alPrincipio: true) == n }
                }
                break
            }
            let arriba = carpeta.deletingLastPathComponent()
            if arriba.path == carpeta.path || arriba.path == "/Volumes" { break }
            carpeta = arriba
        }
        return s
    }

    /// Botón «Guardar en el libro…» de Cierre
    func guardarEnLibro() {
        guard let a = argsDocumento(admiteTodos: false) else { return }
        proponerGuardar(a[1], automatico: false)
    }

    /// Propone guardar el documento en su sitio del libro. Automático = tras terminar el cierre:
    /// entonces calla si no hay libro o si ya está en su sitio.
    func proponerGuardar(_ doc: String, automatico: Bool) {
        if porPaginas { proponerPagina(doc, automatico: automatico); return }
        if tieneNumero {
            if !automatico { aviso = Aviso(titulo: "Esta publicación va por números", texto: "Sus secciones se llevan al número con «Llevar al número…».") }
            return
        }
        guard let ruta = documentos.first(where: { $0.nombre == doc })?.ruta, !ruta.isEmpty else {
            if !automatico { aviso = Aviso(titulo: "Documento sin guardar", texto: "«\(doc)» no está guardado en ningún sitio todavía.") }
            return
        }
        let words = importaciones[doc]?.words ?? []
        Task {
            let s = await Task.detached { Taller.buscarSitio(ruta: ruta, nombre: doc, words: words) }.value
            if s.capitulos.contains(ruta) {
                if !automatico { aviso = Aviso(titulo: "Ya está en su sitio", texto: "«\(doc)» ya es el capítulo \(s.numero.map(String.init) ?? "") del libro «\(s.libro?.lastPathComponent ?? "")».") }
                return
            }
            if automatico && s.libro == nil { return }
            if s.capitulos.count == 1 {
                let destino = s.capitulos[0]
                let url = URL(fileURLWithPath: destino)
                var texto = "Se guarda como «\(url.lastPathComponent)» en\n\(url.deletingLastPathComponent().path)\n"
                if let atr = try? FileManager.default.attributesOfItem(atPath: destino) {
                    let fecha = (atr[.modificationDate] as? Date).map { DateFormatter.localizedString(from: $0, dateStyle: .medium, timeStyle: .short) } ?? "?"
                    let tam = ByteCountFormatter.string(fromByteCount: (atr[.size] as? Int64) ?? 0, countStyle: .file)
                    texto += "\nSustituye al que hay ahora (guardado el \(fecha), \(tam)): antes se deja una copia en la Papelera."
                } else {
                    texto += "\nEl libro lo tiene, pero el archivo no existe todavía."
                }
                texto += "\n\nEl libro «\(s.libro!.lastPathComponent)» lo reconoce sin añadir nada. El documento sigue abierto, ya con su nombre nuevo; lo que hay en «\(URL(fileURLWithPath: ruta).deletingLastPathComponent().lastPathComponent)» no se toca."
                pregunta = Pregunta(titulo: "¿Guardar «\(doc)» en el libro?", texto: texto, boton: "Guardar en el libro") { [weak self] in
                    self?.guardar(doc, en: destino)
                }
            } else {
                let motivo = s.libro == nil ? "No encuentro un libro de InDesign (.indb) en la carpeta del Word ni por encima."
                    : s.capitulos.isEmpty ? "El libro «\(s.libro!.lastPathComponent)» no tiene ningún capítulo \(s.numero.map(String.init) ?? "con número")."
                    : "El libro «\(s.libro!.lastPathComponent)» tiene \(s.capitulos.count) capítulos con el número \(s.numero!)."
                let elegir = { [weak self] in
                    let panel = NSSavePanel()
                    panel.title = "¿Dónde se guarda «\(doc)»?"
                    panel.allowedContentTypes = [UTType(filenameExtension: "indd") ?? .data]
                    panel.directoryURL = s.capitulos.first.map { URL(fileURLWithPath: $0).deletingLastPathComponent() } ?? s.libro?.deletingLastPathComponent() ?? s.carpetaWord
                    panel.nameFieldStringValue = s.capitulos.first.map { URL(fileURLWithPath: $0).lastPathComponent } ?? doc
                    guard panel.runModal() == .OK, let url = panel.url else { return }
                    self?.guardar(doc, en: url.path)
                }
                if automatico { pregunta = Pregunta(titulo: "¿Guardar «\(doc)» en su sitio?", texto: motivo, boton: "Elegir dónde…", hacer: elegir) }
                else { elegir() }
            }
        }
    }

    // MARK: Revista por páginas

    /// Carpeta del número («06-NOVIEMBRE-DICIEMBRE 2026»): la primera, de la del Word hacia arriba,
    /// con nombre «NN-… AAAA»; con su número y año
    nonisolated static func carpetaDelNumero(_ carpetaWord: URL) -> (url: URL, numero: Int, año: String)? {
        var c = carpetaWord
        for _ in 0..<5 {
            let n = c.lastPathComponent
            if let num = primerGrupo("^(\\d+)\\s*-", n).flatMap({ Int($0) }), let año = primerGrupo("(\\d{4})\\s*$", n) {
                return (c, num, año)
            }
            let arriba = c.deletingLastPathComponent()
            if arriba.path == c.path || arriba.path == "/Volumes" { break }
            c = arriba
        }
        return nil
    }

    /// Folios de un nombre «PAGINA 14-16 …» → (14, 16)
    nonisolated static func foliosDe(_ nombre: String) -> (Int, Int)? {
        guard let a = primerGrupo("(?i)^PAGINA\\s+(\\d+)", nombre).flatMap({ Int($0) }) else { return nil }
        return (a, primerGrupo("(?i)^PAGINA\\s+\\d+\\s*-\\s*(\\d+)", nombre).flatMap { Int($0) } ?? a)
    }

    nonisolated static func nombrePagina(_ primera: Int, _ paginas: Int, _ tema: String) -> String {
        let a = String(format: "%02d", primera)
        let rango = paginas > 1 ? "\(a)-\(String(format: "%02d", primera + paginas - 1))" : a
        return "PAGINA \(rango)\(tema.isEmpty ? "" : " " + tema).indd"
    }

    /// Propone guardar la galerada como «PAGINA NN[-MM] Tema.indd» en la carpeta del número y
    /// añadirla a su libro. La primera página y el tema salen de la carpeta del Word
    /// («16 In memoriam Emilio Vila»); se pueden corregir antes de guardar (el planillo manda).
    func proponerPagina(_ doc: String, automatico: Bool) {
        guard let ruta = documentos.first(where: { $0.nombre == doc })?.ruta, !ruta.isEmpty else {
            if !automatico { aviso = Aviso(titulo: "Documento sin guardar", texto: "«\(doc)» no está guardado en ningún sitio todavía.") }
            return
        }
        var words = importaciones[doc]?.words ?? []
        if words.isEmpty,
           let datos = try? Data(contentsOf: URL(fileURLWithPath: ruta).deletingLastPathComponent().appendingPathComponent("manifiesto.json")),
           let m = try? JSONSerialization.jsonObject(with: datos) as? [String: Any], let w = m["words"] as? [String] { words = w }
        guard let word = words.first, let num = Taller.carpetaDelNumero(URL(fileURLWithPath: word).deletingLastPathComponent()) else {
            if !automatico { aviso = Aviso(titulo: "No sé de qué número es", texto: "El Word de «\(doc)» no está dentro de la carpeta de un número («06-NOVIEMBRE-DICIEMBRE 2026»).") }
            return
        }
        if URL(fileURLWithPath: ruta).deletingLastPathComponent().path == num.url.path && Taller.foliosDe(doc) != nil {
            if !automatico { aviso = Aviso(titulo: "Ya está en su sitio", texto: "«\(doc)» ya está en la carpeta del número.") }
            return
        }
        let carpetaWord = URL(fileURLWithPath: word).deletingLastPathComponent().lastPathComponent
        let primera = Taller.numeroEn(carpetaWord, alPrincipio: true) ?? 1
        let tema = carpetaWord.replacingOccurrences(of: "^\\s*\\d+(\\s*-\\s*\\d+)?\\s*", with: "", options: .regularExpression)
        let plantilla = primerGrupo("(?m)^libro\\s*=\\s*\"([^\"]*)\"", leer(URL(fileURLWithPath: publicacion))) ?? "Revista n.{numero} {año}.indb"
        let existente = ((try? FileManager.default.contentsOfDirectory(atPath: num.url.path)) ?? []).first { $0.lowercased().hasSuffix(".indb") }
        let libro = num.url.appendingPathComponent(existente ?? plantilla
            .replacingOccurrences(of: "{numero}", with: String(num.numero)).replacingOccurrences(of: "{año}", with: num.año))
        let jsx = proyecto.appendingPathComponent("jsx/guardar_en_revista.jsx").path
        Task {
            let r = await osascript("""
            with timeout of 60 seconds
            tell application id "com.adobe.InDesign" to do script (POSIX file \(cadenaAS(jsx))) language javascript with arguments {"paginas", \(cadenaAS(doc))}
            end timeout
            """, espera: 60)
            let campos = r.texto.trimmingCharacters(in: CharacterSet(charactersIn: "|")).components(separatedBy: "\t")
            guard r.ok, campos.count >= 2, campos[0] == "ok", let paginas = Int(campos[1]) else {
                aviso = Aviso(titulo: "InDesign no responde", texto: r.texto)
                return
            }
            // Ventana para confirmar (o corregir) la primera página y el tema
            let alerta = NSAlert()
            alerta.messageText = "¿Guardar «\(doc)» en el número \(num.numero) (\(num.año))?"
            let campoPagina = NSTextField(string: String(primera)), campoTema = NSTextField(string: tema)
            let resultado = NSTextField(labelWithString: "")
            resultado.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
            let enCarpeta = (try? FileManager.default.contentsOfDirectory(atPath: num.url.path)) ?? []
            func actualizar() {
                let p = Int(campoPagina.stringValue.trimmingCharacters(in: .whitespaces)) ?? primera
                let nombre = Taller.nombrePagina(p, paginas, campoTema.stringValue.trimmingCharacters(in: .whitespaces))
                let ocupan = enCarpeta.filter { n in
                    guard n != nombre, n.lowercased().hasSuffix(".indd"), let f = Taller.foliosDe(n) else { return false }
                    return f.0 <= p + paginas - 1 && f.1 >= p
                }
                resultado.stringValue = "→ \(nombre)" + (enCarpeta.contains(nombre) ? "  (sustituye al que hay: copia en la Papelera)" : "")
                    + (ocupan.isEmpty ? "" : "\nOcupan esos folios: \(ocupan.joined(separator: ", ")) (se quitan del libro; los archivos no se tocan)")
            }
            actualizar()
            let rejilla = NSGridView(views: [
                [NSTextField(labelWithString: "Primera página:"), campoPagina],
                [NSTextField(labelWithString: "Tema:"), campoTema],
            ])
            campoPagina.widthAnchor.constraint(equalToConstant: 60).isActive = true
            campoTema.widthAnchor.constraint(equalToConstant: 300).isActive = true
            let pila = NSStackView(views: [rejilla, resultado])
            pila.orientation = .vertical
            pila.alignment = .leading
            pila.frame = NSRect(x: 0, y: 0, width: 420, height: 110)
            alerta.accessoryView = pila
            alerta.informativeText = "\(paginas) página\(paginas == 1 ? "" : "s"). Se guarda en «\(num.url.lastPathComponent)» y se añade, en orden de página, al libro «\(libro.lastPathComponent)»"
                + (FileManager.default.fileExists(atPath: libro.path) ? "." : " (no existe: se crea con las páginas que ya hay en la carpeta).")
                + "\nLa numeración es automática (la del libro); la primera página es la del planillo y da el nombre: al guardar se avisa de los folios del libro que no coinciden con su nombre."
            alerta.addButton(withTitle: "Guardar en el libro")
            alerta.addButton(withTitle: "Cancelar")
            let observador = NotificationCenter.default.addObserver(forName: NSControl.textDidChangeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { actualizar() }
            }
            let respuesta = alerta.runModal()
            NotificationCenter.default.removeObserver(observador)
            guard respuesta == .alertFirstButtonReturn,
                  let p = Int(campoPagina.stringValue.trimmingCharacters(in: .whitespaces)), p > 0 else { return }
            let nombre = Taller.nombrePagina(p, paginas, campoTema.stringValue.trimmingCharacters(in: .whitespaces))
            guardar(doc, en: num.url.appendingPathComponent(nombre).path, libro: libro.path, primera: p)
        }
    }

    /// Guarda (Guardar como) el documento en `destino`; si allí había otro, antes deja una copia en
    /// la Papelera. Los pasos, avisos e informes del documento pasan a su nombre nuevo. Con `libro`
    /// (revista por páginas), además lo añade a ese libro con numeración automática.
    func guardar(_ doc: String, en destino: String, libro: String? = nil, primera: Int = 1) {
        guard enCurso == nil else {
            aviso = Aviso(titulo: "Hay un paso en marcha", texto: "Espera a que termine «\(ejecucionEnCurso?.titulo ?? "")».")
            return
        }
        let fm = FileManager.default
        let url = URL(fileURLWithPath: destino)
        let base = url.deletingPathExtension().lastPathComponent
        // Abierto en otro Mac: InDesign deja «~nombre~xxxx.idlk» al lado
        let bloqueo = ((try? fm.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)) ?? [])
            .first { $0.hasSuffix(".idlk") && $0.hasPrefix("~") && base.lowercased().hasPrefix(String($0.dropFirst().prefix { $0 != "~" }).lowercased()) }
        if documentos.contains(where: { $0.ruta == destino && $0.nombre != doc }) {
            aviso = Aviso(titulo: "Está abierto", texto: "«\(url.lastPathComponent)» está abierto en InDesign: ciérralo antes de sustituirlo.")
            return
        }
        if let bloqueo {
            aviso = Aviso(titulo: "Está abierto en otro sitio", texto: "«\(url.lastPathComponent)» tiene un bloqueo («\(bloqueo)»): parece abierto en otro ordenador. Ciérralo allí antes de sustituirlo.")
            return
        }
        var e = Ejecucion(seccion: .cierre, titulo: "Guardar «\(doc)» en el libro", accion: "Guardado en el libro", documento: doc)
        e.texto = "Destino: \(destino)\n"
        ejecuciones.append(e)
        vista = e.id
        let id = e.id
        func escribir(_ t: String) {
            if let i = ejecuciones.firstIndex(where: { $0.id == id }) { ejecuciones[i].texto += t }
        }
        func fin(_ ok: Bool, _ t: String) {
            escribir(t)
            guard let i = ejecuciones.firstIndex(where: { $0.id == id }) else { return }
            ejecuciones[i].fin = Date()
            ejecuciones[i].ok = ok
        }
        if fm.fileExists(atPath: destino) {
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd HH.mm"
            let copia = fm.temporaryDirectory.appendingPathComponent("\(base) (sustituido \(f.string(from: Date()))).indd")
            do {
                try? fm.removeItem(at: copia)
                try fm.copyItem(at: url, to: copia)
                try fm.trashItem(at: copia, resultingItemURL: nil)
                escribir("Copia del anterior en la Papelera: «\(copia.lastPathComponent)»\n")
            } catch {
                fin(false, "No he podido dejar la copia del anterior en la Papelera, así que no lo sustituyo: \(error.localizedDescription)")
                return
            }
        }
        let jsx = proyecto.appendingPathComponent(libro == nil ? "jsx/guardar_en_libro.jsx" : "jsx/guardar_en_revista.jsx").path
        let argumentos = libro.map { "\"guardar\", \(cadenaAS(doc)), \(cadenaAS(destino)), \(cadenaAS($0)), \"\(primera)\"" }
            ?? "\(cadenaAS(doc)), \(cadenaAS(destino))"
        let guion = """
        with timeout of 600 seconds
        tell application id "com.adobe.InDesign" to do script (POSIX file \(cadenaAS(jsx))) language javascript with arguments {\(argumentos)}
        end timeout
        """
        Task {
            let r = await osascript(guion, espera: 600)
            let campos = r.texto.trimmingCharacters(in: CharacterSet(charactersIn: "|")).components(separatedBy: "\t")
            guard r.ok, campos.count >= 3, campos[0] == "ok" else {
                fin(false, r.texto.replacingOccurrences(of: "ERROR: ", with: "").isEmpty ? "InDesign no responde." : r.texto.replacingOccurrences(of: "ERROR: ", with: ""))
                return
            }
            let nuevo = campos[1]
            renombrarRegistros(doc, a: nuevo)
            anotar(nuevo, .cierre, "Guardado en el libro", true)
            if libro != nil {
                fin(true, "Guardado como «\(nuevo)»; sigue abierto en InDesign con ese nombre.\n" +
                    "Añadido al libro «\(campos[2])»." +
                    (campos.count > 3 && !campos[3].isEmpty ? "\nAviso: quitados del libro (ocupaban los mismos folios; los archivos siguen en la carpeta): \(campos[3])" : "") +
                    (campos.count > 4 && !campos[4].isEmpty ? "\nAviso: folios del libro distintos de su nombre (el planillo; normal mientras falten páginas): \(campos[4])"
                                                            : "\nFolios del libro = planillo en todas las páginas.") +
                    (doc == nuevo ? "" : "\nLos pasos y avisos de «\(doc)» pasan a «\(nuevo)»."))
            } else {
            fin(true, "Guardado como «\(nuevo)»; sigue abierto en InDesign con ese nombre.\n" +
                (campos[2].isEmpty ? "Aviso: ningún libro abierto en InDesign lo tiene: si va en un libro, añádelo allí."
                                   : "Está en el libro «\(campos[2])».") +
                (doc == nuevo ? "" : "\nLos pasos y avisos de «\(doc)» pasan a «\(nuevo)»."))
            }
            if case .documento(let n) = self.destino, n == doc { self.destino = .documento(nuevo) }
            leyendo = false
            actualizarDocumentos()
        }
    }

    /// Lo que la app y el motor llevan por nombre de documento pasa al nombre nuevo
    func renombrarRegistros(_ viejo: String, a nuevo: String) {
        guard viejo != nuevo else { return }
        if let r = recorrido.removeValue(forKey: viejo) { recorrido[nuevo] = r }
        if let p = porConfirmar.removeValue(forKey: viejo) { porConfirmar[nuevo] = p }
        if let e = estados.removeValue(forKey: viejo) { estados[nuevo] = e }
        if let a = avisosGuardados.removeValue(forKey: viejo) { avisosGuardados[nuevo] = a }
        if let i = importaciones.removeValue(forKey: viejo) { importaciones[nuevo] = i }
        let d = UserDefaults.standard
        if let x = try? JSONEncoder().encode(recorrido) { d.set(x, forKey: "recorrido") }
        if let x = try? JSONEncoder().encode(estados) { d.set(x, forKey: "estados") }
        if let x = try? JSONEncoder().encode(avisosGuardados) { d.set(x, forKey: "avisos") }
        if let x = try? JSONEncoder().encode(importaciones) { d.set(x, forKey: "importaciones") }
        // Motivos de las marcas y dudas (Recorrer marcas, Revisar dudas): informes/<documento>-….json
        let informes = motor.appendingPathComponent("informes")
        let sin = { (n: String) in n.hasSuffix(".indd") ? String(n.dropLast(5)) : n }
        for sufijo in ["-marcas.json", "-dudas.json"] {
            let de = informes.appendingPathComponent(sin(viejo) + sufijo), a = informes.appendingPathComponent(sin(nuevo) + sufijo)
            guard FileManager.default.fileExists(atPath: de.path) else { continue }
            try? FileManager.default.removeItem(at: a)
            try? FileManager.default.copyItem(at: de, to: a)
        }
    }
}

// MARK: - Ventana

struct Ventana: View {
    @ObservedObject var taller: Taller
    @AppStorage("alturaConsola") private var alturaConsola = 200.0
    @State private var alturaInicial: Double?

    var body: some View {
        NavigationSplitView {
            BarraLateral(taller: taller)
                .navigationSplitViewColumnWidth(min: 250, ideal: 280, max: 340)
        } detail: {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        Cabecera(taller: taller)
                        RecorridoCapitulo(taller: taller)
                        // Las tres tarjetas, a la altura de la más alta
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(Seccion.allCases) { s in
                                TarjetaSeccion(taller: taller, seccion: s)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 18)
                    }
                }
                // Separador que se arrastra para dar más o menos sitio a la consola
                Rectangle()
                    .fill(Color.primary.opacity(0.12))
                    .frame(height: 1)
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                    .onHover { dentro in if dentro { NSCursor.resizeUpDown.push() } else { NSCursor.pop() } }
                    .gesture(DragGesture()
                        .onChanged { g in
                            let inicio = alturaInicial ?? alturaConsola
                            alturaInicial = inicio
                            alturaConsola = min(max(inicio - g.translation.height, 90), 600)
                        }
                        .onEnded { _ in alturaInicial = nil })
                Consola(taller: taller)
                    .frame(height: alturaConsola)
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
        .sheet(item: $taller.nuevaPublicacion) { n in
            HojaNuevaPublicacion(taller: taller, nueva: n)
        }
        .sheet(item: $taller.actualizando) { p in
            HojaActualizar(taller: taller, elegida: p)
        }
        .sheet(item: $taller.informe) { i in
            HojaInforme(taller: taller, informe: i)
        }
        .sheet(item: $taller.importacion) { i in
            HojaImportar(taller: taller, importacion: i)
        }
        .sheet(item: $taller.seccion) { s in
            HojaSeccion(taller: taller, seccion: s)
        }
        .sheet(item: $taller.hojaAvisos) { v in
            HojaAvisos(taller: taller, vista: v)
        }
    }
}

// MARK: - Barra lateral

struct BarraLateral: View {
    @ObservedObject var taller: Taller
    @Environment(\.openWindow) private var abrirVentana

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(LinearGradient(colors: Seccion.allCases.map(\.color), startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "text.book.closed.fill").foregroundStyle(.white).font(.system(size: 17, weight: .semibold))
                }
                .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Crear Publicación").font(.system(size: 15, weight: .bold))
                    Text("Del Word a InDesign").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 6)

            VStack(alignment: .leading, spacing: 8) {
                Rotulo("Publicación")
                HStack(spacing: 6) {
                    Picker("", selection: $taller.publicacion) {
                        ForEach(taller.publicaciones) { p in Text(p.nombre).tag(p.ruta) }
                    }
                    .labelsHidden()
                    Menu {
                        Button("Nueva publicación…") { taller.elegirMaquetado() }
                        Button("Actualizar publicación…") { taller.actualizando = taller.publicacionActual }
                            .disabled(taller.publicacionActual == nil)
                        if taller.tieneNumero {
                            Divider()
                            Button("Crear número…") { taller.crearNumero() }
                            Button("Preparar número…") { taller.prepararNumero() }
                        }
                        Divider()
                        Button("Mostrar su configuración en el Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: taller.publicacion)])
                        }
                        Divider()
                        Button("Borrar publicación…", role: .destructive) { taller.borrarPublicacion() }
                            .disabled(taller.publicacionActual.map(taller.esBase) ?? true)
                    } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(taller.enCurso != nil)
                }
                Text("Estilos y maqueta con los que se importa y se corrige").font(.system(size: 10.5)).foregroundStyle(.tertiary)
                Button { abrirVentana(id: "claude") } label: {
                    Label("Afinar con Claude…", systemImage: "sparkles").frame(maxWidth: .infinity)
                }
                .disabled(taller.publicacionActual == nil)
                .help("Conversa con Claude para dejar mejor definida esta publicación: su configuración y los estilos de su maqueta")
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Rotulo("Trabajar en")
                    Spacer()
                    HStack(spacing: 4) {
                        Circle().fill(taller.indesign ? Color.green : Color.secondary.opacity(0.5)).frame(width: 7, height: 7)
                        Text(taller.indesign ? "InDesign abierto" : "InDesign cerrado").font(.system(size: 10.5)).foregroundStyle(.secondary)
                    }
                }
                if let problema = taller.problema, taller.indesign {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(problema, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                        Button("Abrir Automatización") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                        }
                        .controlSize(.small)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.1)))
                }
                ScrollView {
                    VStack(spacing: 3) {
                        FilaDestino(icono: "scope", titulo: "Documento activo",
                                    detalle: taller.activo ?? "Ninguno", elegida: taller.destino == .activo) { taller.destino = .activo }
                        if !taller.documentos.isEmpty {
                            Divider().padding(.vertical, 4)
                            ForEach(taller.documentos) { d in
                                FilaDestino(icono: d.nombre == taller.activo ? "doc.fill" : "doc", titulo: d.nombre,
                                            detalle: d.ruta.isEmpty ? "Sin guardar" : URL(fileURLWithPath: d.ruta).deletingLastPathComponent().lastPathComponent,
                                            elegida: taller.destino == .documento(d.nombre)) { taller.destino = .documento(d.nombre) }
                            }
                            Divider().padding(.vertical, 4)
                            FilaDestino(icono: "square.stack.3d.up", titulo: "Todos los abiertos",
                                        detalle: "Solo Tipografía y Cierre", elegida: taller.destino == .todos) { taller.destino = .todos }
                        }
                    }
                }
                Button { taller.abrirDocumento() } label: {
                    Label("Abrir documento…", systemImage: "folder").frame(maxWidth: .infinity)
                }
                .controlSize(.large)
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
                        Text(motor.lastPathComponent).font(.system(size: 10.5)).lineLimit(1).truncationMode(.middle)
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

struct FilaDestino: View {
    let icono: String
    let titulo: String
    let detalle: String
    let elegida: Bool
    let hacer: () -> Void
    @State private var encima = false

    var body: some View {
        Button(action: hacer) {
            HStack(spacing: 9) {
                Image(systemName: icono)
                    .font(.system(size: 13))
                    .frame(width: 18)
                    .foregroundStyle(elegida ? Color.white : Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(titulo).font(.system(size: 12.5, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    Text(detalle).font(.system(size: 10.5)).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(elegida ? Color.white.opacity(0.8) : Color.secondary)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(elegida ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7)
                .fill(elegida ? Color.accentColor : (encima ? Color.primary.opacity(0.06) : Color.clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { encima = $0 }
        .animation(.easeOut(duration: 0.15), value: elegida)
    }
}

// MARK: - Cabecera

struct Cabecera: View {
    @ObservedObject var taller: Taller

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: taller.destino == .todos ? "square.stack.3d.up.fill" : "doc.text.fill")
                .font(.system(size: 26))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(titulo).font(.system(size: 20, weight: .bold)).lineLimit(1).truncationMode(.middle)
                Text(detalle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if let e = taller.ejecucionEnCurso {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("\(e.seccion?.titulo ?? "Publicación") · \(duracion(taller.segundos(e)))")
                        .font(.system(size: 12, weight: .medium)).monospacedDigit()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill((e.seccion?.color ?? .accentColor).opacity(0.14)))
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: taller.enCurso)
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    var titulo: String {
        switch taller.destino {
        case .todos: return "Todos los documentos abiertos"
        default: return taller.nombreDestino ?? "Ningún documento"
        }
    }

    var detalle: String {
        let pub = "Publicación: " + (taller.publicacionActual?.nombre ?? "—")
        switch taller.destino {
        case .activo: return (taller.activo == nil ? "Abre un documento en InDesign o elige uno" : "Documento activo de InDesign") + " · " + pub
        case .documento: return (taller.rutaDestino.map { URL(fileURLWithPath: $0).deletingLastPathComponent().path } ?? "Elegido a mano") + " · " + pub
        case .todos: return "\(taller.documentos.count) abiertos en InDesign · " + pub
        }
    }
}

// MARK: - Recorrido del capítulo

/// Los siete pasos del capítulo elegido: hechos (✓), el siguiente resaltado y un botón para
/// lanzarlo. Con clic derecho se marca o desmarca un paso a mano.
struct RecorridoCapitulo: View {
    @ObservedObject var taller: Taller

    var body: some View {
        if let doc = taller.nombreDestino {
            let sig = taller.siguiente(doc)
            let conocido = taller.recorrido[doc] != nil
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 0) {
                    ForEach(PasoCapitulo.allCases) { p in
                        PasoRecorrido(paso: p, hecho: taller.hecho(p, doc), siguiente: p == sig,
                                      esperando: taller.porConfirmar[doc] == p,
                                      avisos: taller.numeroAvisos(doc, p.accionesAvisos),
                                      verAvisos: { taller.verAvisos(doc, p.accionesAvisos, "Avisos de «\(p.titulo)» · \(doc)") }) { taller.lanzar(p) }
                            .contextMenu {
                                if taller.hecho(p, doc) {
                                    Button("Marcar como pendiente") { taller.marcar(p, [doc], hecho: false) }
                                } else {
                                    Button("Marcar como hecho") { taller.marcar(p, [doc]) }
                                }
                            }
                        if p != PasoCapitulo.allCases.last {
                            Rectangle()
                                .fill(taller.hecho(p, doc) ? p.seccion.color.opacity(0.6) : Color.primary.opacity(0.12))
                                .frame(height: 2)
                                .frame(maxWidth: .infinity)
                                .padding(.bottom, 18)
                        }
                    }
                }
                HStack(spacing: 10) {
                    if let p = taller.porConfirmar[doc] {
                        Label("¿Has terminado «\(p.titulo)» en InDesign?", systemImage: "hourglass")
                            .font(.system(size: 12, weight: .medium))
                        Button("Marcar como hecho") { taller.marcar(p, [doc]) }
                            .controlSize(.small)
                    } else if let s = sig {
                        Text(conocido ? "Siguiente paso:" : "Este documento no se importó con la app: marca con clic derecho lo que ya esté hecho, o sigue por:")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button { taller.lanzar(s) } label: {
                            Label(s.titulo, systemImage: "arrow.right.circle.fill")
                        }
                        .controlSize(.small)
                        .tint(s.seccion.color)
                        .buttonStyle(.borderedProminent)
                        .disabled(taller.enCurso != nil)
                    } else {
                        Label("Capítulo terminado: todos los pasos hechos", systemImage: "checkmark.seal.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Seccion.cierre.color)
                    }
                    Spacer()
                    // Todos los avisos de esta maquetación (la última vez de cada paso), como en Gráficos y Cuadros
                    let todos = taller.avisosDelDocumento(doc)
                    let n = todos.reduce(0) { $0 + $1.pendientes.count }
                    let total = todos.reduce(0) { $0 + $1.lineas.count }
                    if total > 0 {
                        Button {
                            taller.hojaAvisos = VistaAvisos(titulo: "Avisos en esta maquetación · \(doc)", documento: doc,
                                                            acciones: Array((taller.avisosGuardados[doc] ?? [:]).keys))
                        } label: {
                            Label(n > 0 ? "\(n) aviso\(n == 1 ? "" : "s") en esta maquetación" : "Avisos resueltos",
                                  systemImage: n > 0 ? "exclamationmark.triangle.fill" : "checkmark.circle")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .controlSize(.small)
                        .tint(n > 0 ? .red : .green)
                        .buttonStyle(.bordered)
                        .help("Los avisos de la última vez que se hizo cada paso en este documento")
                    }
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.07)))
            .padding(.horizontal, 20)
            .padding(.bottom, 14)
        }
    }
}

struct PasoRecorrido: View {
    let paso: PasoCapitulo
    let hecho: Bool
    let siguiente: Bool
    let esperando: Bool
    var avisos = 0
    var verAvisos: (() -> Void)? = nil
    let hacer: () -> Void

    var body: some View {
        let color = paso.seccion.color
        Button(action: hacer) {
            VStack(spacing: 5) {
                ZStack {
                    Circle()
                        .fill(hecho ? AnyShapeStyle(color.gradient) : AnyShapeStyle(Color.clear))
                        .overlay(Circle().strokeBorder(hecho ? Color.clear : (siguiente || esperando ? color : Color.primary.opacity(0.2)),
                                                       lineWidth: siguiente || esperando ? 2.5 : 1.5))
                    if hecho {
                        Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                    } else if esperando {
                        Image(systemName: "hourglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
                    } else {
                        Text("\(paso.orden + 1)").font(.system(size: 11, weight: .bold))
                            .foregroundStyle(siguiente ? color : Color.secondary)
                    }
                }
                .frame(width: 26, height: 26)
                .overlay(alignment: .topTrailing) {
                    if avisos > 0 {
                        GloboAvisos(avisos: avisos) { verAvisos?() }
                            .offset(x: 18, y: -6)
                    }
                }
                Text(paso.titulo)
                    .font(.system(size: 10.5, weight: siguiente ? .semibold : .regular))
                    .foregroundStyle(hecho || siguiente ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(hecho ? "Hecho · clic para repetirlo, clic derecho para desmarcarlo" : "Clic para hacerlo · clic derecho para marcarlo como hecho")
    }
}

// MARK: - Tarjetas

struct TarjetaSeccion: View {
    @ObservedObject var taller: Taller
    let seccion: Seccion
    @State private var soltando = false

    var trabajando: Bool { taller.ejecucionEnCurso?.seccion == seccion }
    var color: Color { seccion.color }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11).fill(color.gradient)
                    Image(systemName: seccion.icono).font(.system(size: 19, weight: .semibold)).foregroundStyle(.white)
                        .symbolEffect(.pulse, isActive: trabajando)
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text("PASO \(seccion.numero)").font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(color)
                    Text(seccion.titulo).font(.system(size: 17, weight: .bold))
                }
                Spacer(minLength: 0)
            }
            Text(seccion.lema).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            acciones
                .disabled(taller.enCurso != nil)

            Spacer(minLength: 0)
            estado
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
                .strokeBorder(trabajando || soltando ? color : Color.primary.opacity(0.07), lineWidth: trabajando || soltando ? 2 : 1)
        )
        .animation(.easeInOut(duration: 0.25), value: trabajando)
    }

    @ViewBuilder var acciones: some View {
        switch seccion {
        case .galerada:
            VStack(alignment: .leading, spacing: 8) {
                Button { taller.elegirWord() } label: {
                    VStack(spacing: 8) {
                        Image(systemName: soltando ? "arrow.down.doc.fill" : "doc.badge.plus")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(color)
                            .symbolEffect(.bounce, value: soltando)
                        Text("Importar Word…").font(.system(size: 13, weight: .semibold))
                        Text("Haz clic o arrastra aquí el Word del capítulo (varios si las tablas o figuras vienen aparte)")
                            .font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Label("Publicación: \(taller.publicacionActual?.nombre ?? "ninguna")", systemImage: "books.vertical")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(color)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(color.opacity(0.12)))
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 12).fill(color.opacity(soltando ? 0.16 : 0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(color.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Monta la galerada en un documento nuevo con la maqueta de la publicación y resalta Tabla, Figura, Algoritmo… («Risk word»). Las figuras se buscan en la carpeta del Word, que da nombre al capítulo")
                .onDrop(of: [.fileURL], isTargeted: $soltando) { proveedores in
                    recoger(proveedores)
                    return true
                }
                Accion(icono: "arrow.counterclockwise", titulo: "Reiniciar…", detalle: "Volver a importar el mismo Word desde cero (cierra el documento sin guardar, tras preguntar)",
                       color: color) { taller.reiniciar() }
                    .disabled(taller.nombreDestino == nil)
                Accion(icono: "number.square", titulo: "Sección…", detalle: "Marcador y prefijo de sección, los que suele tomar la cornisa",
                       color: color, hecho: taller.hecho(.seccion, taller.nombreDestino)) { taller.seccionDelDestino() }
                Accion(icono: "flag.2.crossed", titulo: "Recorrer marcas…", detalle: "Las dudas de la importación en orden de página, con su motivo",
                       color: color, enInDesign: true, hecho: taller.hecho(.marcas, taller.nombreDestino)) { taller.lanzar(.marcas) }
            }
        case .tipografia:
            VStack(alignment: .leading, spacing: 4) {
                Rotulo("Correcciones seguras")
                Accion(icono: "eye", titulo: "Revisar una a una…", detalle: "Antes y después de cada corrección, para aceptarla u omitirla",
                       color: color, principal: true, enInDesign: true, hecho: taller.hecho(.correcciones, taller.nombreDestino)) { taller.lanzar(.correcciones) }
                Rotulo("Dudas").padding(.top, 8)
                Accion(icono: "questionmark.bubble", titulo: "Buscar dudas", detalle: "Tildes, palabras desconocidas, extranjerismos, cursivas…",
                       color: color, hecho: taller.hecho(.dudas, taller.nombreDestino),
                       avisos: taller.numeroAvisos(taller.nombreDestino, ["Dudas marcadas"]),
                       verAvisos: { taller.verAvisos(taller.nombreDestino, ["Dudas marcadas"], "Avisos de «Buscar dudas»") }) { taller.buscarDudas() }
                Toggle(isOn: $taller.conClaude) {
                    Label("Con propuestas de Claude", systemImage: "sparkles").font(.system(size: 11.5))
                }
                .toggleStyle(.switch).controlSize(.mini).padding(.leading, 48)
                // Solo tras «Buscar dudas»: antes no hay ninguna que revisar (las de la importación
                // se recorren con «Recorrer marcas…», en Galerada)
                let buscadas = taller.hecho(.dudas, taller.nombreDestino)
                Accion(icono: "list.bullet.rectangle", titulo: "Revisar dudas…",
                       detalle: buscadas ? "Recorrerlas y cambiar u omitir cada una" : "Primero «Buscar dudas»",
                       color: color, enInDesign: true, hecho: taller.hecho(.revisarDudas, taller.nombreDestino)) { taller.lanzar(.revisarDudas) }
                    .disabled(!buscadas)
            }
        case .cierre:
            VStack(alignment: .leading, spacing: 4) {
                // Lo que hace jsx/finalizar.jsx del motor (desplegable: ahorra sitio abajo)
                ExplicacionCierre(color: color)
                    .padding(.bottom, 8)
                Accion(icono: "eye", titulo: "Revisar una a una…", detalle: "Cada cambio con su antes y después, para aplicarlo u omitirlo",
                       color: color, enInDesign: true) { taller.abrirEnInDesign("revisar_cierre.jsx", "Revisar cierre", .cierre, paso: .cierre) }
                Accion(icono: "number", titulo: "Simular cierre", detalle: "Cuenta lo que cambiaría, sin tocar nada",
                       color: color) { taller.cierre(aplicar: false) }
                Accion(icono: "checkmark.seal.fill", titulo: "Finalizar capítulo", detalle: "Aplica el cierre (Cmd+Z lo deshace)",
                       color: color, principal: true, hecho: taller.hecho(.cierre, taller.nombreDestino),
                       avisos: taller.numeroAvisos(taller.nombreDestino, Taller.accionesCierre),
                       verAvisos: { taller.verAvisos(taller.nombreDestino, Taller.accionesCierre, "Avisos del cierre") }) { taller.cierre(aplicar: true) }
                if !taller.tieneNumero {
                    Accion(icono: "books.vertical", titulo: "Guardar en el libro…",
                           detalle: "Lo guarda con su nombre en la carpeta del libro, en lugar del capítulo con su número (el anterior, a la Papelera)",
                           color: color, enInDesign: true,
                           hecho: taller.nombreDestino.map { taller.estados[$0]?[Seccion.cierre.rawValue]?.accion == "Guardado en el libro" } ?? false) { taller.guardarEnLibro() }
                }
                if taller.tieneNumero {
                    Accion(icono: "arrow.right.doc.on.clipboard", titulo: "Llevar al número…",
                           detalle: "Cambia las páginas de esta sección en el .indd del número por las de este documento (y prepara su foliación)",
                           color: color, enInDesign: true,
                           avisos: taller.numeroAvisos(taller.nombreDestino, Taller.accionesLlevar),
                           verAvisos: { taller.verAvisos(taller.nombreDestino, Taller.accionesLlevar, "Avisos de «Llevar al número»") }) { taller.llevarAlNumero() }
                    Accion(icono: "list.bullet.rectangle.portrait", titulo: "Portada e índice…",
                           detalle: "Rehace el sumario de la portada y el índice con las portadillas del número (títulos sin cortes feos, nombres sin partir)",
                           color: color, enInDesign: true,
                           avisos: taller.numeroAvisos(taller.nombreDestino, Taller.accionesPortada),
                           verAvisos: { taller.verAvisos(taller.nombreDestino, Taller.accionesPortada, "Avisos de «Portada e índice»") }) { taller.portadaIndice() }
                }
            }
        }
    }

    @ViewBuilder var estado: some View {
        let doc = taller.nombreDestino
        let hecho = doc.flatMap { taller.estados[$0]?[seccion.rawValue] }
        HStack(spacing: 6) {
            if trabajando {
                ProgressView().controlSize(.mini)
                Text("Trabajando… \(duracion(taller.ejecucionEnCurso.map { taller.segundos($0) } ?? 0))").monospacedDigit()
            } else if let hecho {
                Image(systemName: hecho.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(hecho.ok ? color : Color.orange)
                Text("\(hecho.accion) · \(cuando(hecho.fecha))")
            } else {
                Image(systemName: "circle.dashed").foregroundStyle(.tertiary)
                Text(taller.destino == .todos ? "Varios documentos" : doc == nil ? "Sin documento" : "Aún sin hacer en este documento")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Divider() }
    }

    private func recoger(_ proveedores: [NSItemProvider]) {
        var urls: [URL] = []
        let grupo = DispatchGroup()
        for p in proveedores {
            grupo.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                if let url { DispatchQueue.main.async { urls.append(url) } }
                grupo.leave()
            }
        }
        grupo.notify(queue: .main) { taller.importar(urls) }
    }
}

struct ExplicacionCierre: View {
    let color: Color
    @State private var abierta = false
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { abierta.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary).rotationEffect(.degrees(abierta ? 90 : 0))
                    Rotulo("Qué hace «Finalizar capítulo»")
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if abierta {
                Text("Puntuación").font(.system(size: 11, weight: .semibold)).foregroundStyle(color).padding(.top, 2)
                PasoCierre(numero: 1, color: color, texto: "La puntuación pegada detrás de una palabra toma su formato",
                           ejemplo: ". , ; : ) ] } » ” ’ ! ? … /   →   «Epiescleritis.»")
                PasoCierre(numero: 2, color: color, texto: "La de apertura pegada delante, también",
                           ejemplo: "( [ { « “ ‘ ¿ ¡   →   «(Fusarium)»")
                PasoCierre(numero: 3, color: color, texto: "Guiones y rayas entre palabras con el mismo formato",
                           ejemplo: "- – —   →   «Fusarium–Aspergillus»")
                PasoCierre(numero: 4, color: color, texto: "No pasan a la puntuación el superíndice ni el estilo de los símbolos",
                           ejemplo: "«10⁶.» no lleva el punto volado")
                Text("Enlaces").font(.system(size: 11, weight: .semibold)).foregroundStyle(color).padding(.top, 4)
                PasoCierre(numero: 5, color: color, texto: "Las URLs pasan a hipervínculos sin cambiar su formato ni su estilo, y sin borde visible",
                           ejemplo: "http://…   https://…   www.…")
                PasoCierre(numero: 6, color: color, texto: "Los DOI se enlazan a doi.org, solo el identificador",
                           ejemplo: "doi: 10.1016/…   →   https://doi.org/10.1016/…")
                PasoCierre(numero: 7, color: color, texto: "La puntuación final queda fuera del enlace, y lo que ya era hipervínculo no se toca",
                           ejemplo: "«…/index.html).»")
                Label("Un Cmd+Z por documento lo deshace todo", systemImage: "arrow.uturn.backward")
                    .font(.system(size: 10.5)).foregroundStyle(.secondary).padding(.top, 2)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.06)))
    }
}

struct PasoCierre: View {
    let numero: Int
    let color: Color
    let texto: String
    let ejemplo: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text("\(numero)")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 16, height: 16)
                .background(Circle().fill(color.opacity(0.85)))
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            VStack(alignment: .leading, spacing: 2) {
                Text(texto).font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
                Text(ejemplo).font(.system(size: 10.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct Accion: View {
    let icono: String
    let titulo: String
    let detalle: String
    let color: Color
    var principal = false
    var enInDesign = false
    var hecho = false               // paso del recorrido ya hecho en este documento
    /// Avisos de la última vez (globo rojo «⚠ N»); al pulsarlo, `verAvisos`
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
                if avisos > 0 { GloboAvisos(avisos: avisos) { verAvisos?() } }
                if hecho {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(color)
                        .help("Hecho en este documento")
                }
                if enInDesign {
                    Image(systemName: "arrow.up.forward.app").font(.system(size: 11)).foregroundStyle(.tertiary)
                        .help("Se abre en una ventana de InDesign")
                }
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
                    Text(e.fin == nil ? duracion(taller.segundos(e)) : cuando(e.inicio) + " · " + duracion(taller.segundos(e)))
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
                if taller.enCurso != nil {
                    Button(role: .destructive) { taller.detener() } label: { Label("Detener", systemImage: "stop.fill") }
                        .controlSize(.small)
                        .tint(.red)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            Divider()
            if let e = taller.ejecucionVista {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 1) {
                            SalidaPaso(taller: taller, ejecucion: e, color: color)
                            Color.clear.frame(height: 1).id("fin")
                        }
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
            ProgressView().controlSize(.small)
        } else {
            Image(systemName: e.ok == true ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(e.ok == true ? (e.seccion?.color ?? .green) : .red)
        }
    }

    func color(_ linea: String) -> Color {
        if linea.contains("Traceback") || linea.hasPrefix("Error") || linea.contains("ERROR") || linea.hasPrefix("— Detenido") { return .red }
        if linea.contains("⚠") || esAviso(linea) { return .red }
        if esCambio(linea) { return .orange }
        return .primary
    }
}

// MARK: - Hojas de publicación

struct HojaNuevaPublicacion: View {
    @ObservedObject var taller: Taller
    @State var nueva: NuevaPublicacion
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Nueva publicación").font(.title3.bold())
            Text("Se saca la maqueta y la configuración de estilos de:").font(.callout).foregroundStyle(.secondary)
            Label(nueva.maquetado.lastPathComponent, systemImage: "doc").font(.callout)
            TextField("Nombre de la publicación", text: $nueva.nombre).textFieldStyle(.roundedBorder)
            Text("Después revisa las líneas con ⚠ de su .toml.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { cerrar() }.keyboardShortcut(.cancelAction)
                Button("Crear") { taller.crearPublicacion(nueva); cerrar() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(nueva.nombre.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 440)
    }
}

struct HojaActualizar: View {
    @ObservedObject var taller: Taller
    @State var elegida: Publicacion
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        let d = taller.datos(elegida)
        VStack(alignment: .leading, spacing: 14) {
            Text("Actualizar publicación").font(.title3.bold())
            Text("Rehace la maqueta desde un número más reciente. Antes de guardar verás qué cambia; la configuración no cambia.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker("Publicación:", selection: $elegida) {
                ForEach(taller.publicaciones) { p in Text(p.nombre).tag(p) }
            }
            Grid(alignment: .leading, verticalSpacing: 6) {
                GridRow {
                    Text("Maqueta actual").foregroundStyle(.secondary)
                    Text(d.maqueta?.path ?? "(no tiene)").lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                }
                GridRow {
                    Text("Último maquetado").foregroundStyle(.secondary)
                    Text(d.maquetado.isEmpty ? "(no consta)" : d.maquetado).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                }
            }
            .font(.system(size: 11.5))
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { cerrar() }.keyboardShortcut(.cancelAction)
                Button("Elegir el InDesign nuevo…") {
                    cerrar()
                    let p = elegida
                    DispatchQueue.main.async { taller.prepararActualizacion(p) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(d.maqueta == nil)
            }
        }
        .padding(22)
        .frame(width: 560)
    }
}

struct HojaSeccion: View {
    @ObservedObject var taller: Taller
    let seccion: SeccionDoc
    @State private var marcador = ""
    @State private var prefijo = ""
    @State private var tituloParte = ""
    @Environment(\.dismiss) private var cerrar

    /// La parte elegida (índice en «titulos»): pone el marcador con su número y el título
    private var parte: Binding<Int> {
        Binding(get: { seccion.partes?.titulos.firstIndex(of: tituloParte) ?? -1 },
                set: { i in
                    guard let p = seccion.partes, p.titulos.indices.contains(i) else { return }
                    marcador = String(i + 1)
                    tituloParte = p.titulos[i]
                })
    }
    private var cambiaTitulo: Bool { seccion.partes != nil && seccion.estadoVariable == "ok" && tituloParte != seccion.tituloParte }

    var body: some View {
        let color = Seccion.galerada.color
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(color.gradient)
                    Image(systemName: "number.square").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                }
                .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(seccion.trasImportar ? "¿Cambiar la sección del documento nuevo?" : "Sección del documento").font(.title3.bold())
                    Text("«\(seccion.documento)» · la cornisa suele tomar estos valores").font(.callout).foregroundStyle(.secondary)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                if let p = seccion.partes {
                    GridRow {
                        Text("Parte").foregroundStyle(.secondary)
                        Picker("", selection: parte) {
                            if parte.wrappedValue < 0 { Text("—").tag(-1) }
                            ForEach(p.titulos.indices, id: \.self) { i in Text("\(i + 1) · \(p.titulos[i])").tag(i) }
                        }
                        .labelsHidden().frame(width: 320)
                    }
                    GridRow {
                        Text(p.variable).foregroundStyle(.secondary)
                        switch seccion.estadoVariable {
                        case "ok": Text(tituloParte.isEmpty ? "(vacía)" : "«\(tituloParte)»")
                        case "otra": Text("No es de texto personalizado: no se cambia").foregroundStyle(.orange)
                        default: Text("El documento no tiene esta variable de texto").foregroundStyle(.orange)
                        }
                    }
                }
                GridRow {
                    Text("Marcador de sección").foregroundStyle(.secondary)
                    TextField("", text: $marcador).textFieldStyle(.roundedBorder).frame(width: 240)
                }
                GridRow {
                    Text("Prefijo de sección").foregroundStyle(.secondary)
                    TextField("", text: $prefijo).textFieldStyle(.roundedBorder).frame(width: 240)
                }
            }
            if seccion.partes == nil, let n = seccion.numeroCapitulo, n != marcador {
                Button {
                    // El número de la maqueta («1», «Capítulo 1», «1-») cambia por el del capítulo
                    func cambiar(_ s: String) -> String {
                        guard let r = s.range(of: #"\d+(\.\d+)*"#, options: .regularExpression) else { return s }
                        return s.replacingCharacters(in: r, with: n)
                    }
                    marcador = seccion.marcador.isEmpty ? n : cambiar(seccion.marcador)
                    prefijo = cambiar(seccion.prefijo)
                } label: { Label("Usar el número del capítulo: \(n)", systemImage: "wand.and.stars") }
                .controlSize(.small)
            }
            Text("Antes: marcador «\(seccion.marcador)», prefijo «\(seccion.prefijo)»\(seccion.incluyePrefijo ? " (se incluye en el número de página)" : "")\(seccion.estadoVariable == "ok" ? ", parte «\(seccion.tituloParte)»" : ""). La numeración de páginas no cambia.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(seccion.trasImportar ? "Dejar como está" : "Cancelar", role: .cancel) {
                    taller.dejarSeccion(seccion)
                    cerrar()
                }.keyboardShortcut(.cancelAction)
                Button("Aplicar") {
                    taller.ponerSeccion(seccion, marcador: marcador, prefijo: prefijo,
                                        tituloParte: seccion.partes != nil && seccion.estadoVariable == "ok" ? tituloParte : nil)
                    cerrar()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(marcador == seccion.marcador && prefijo == seccion.prefijo && !cambiaTitulo)
            }
        }
        .padding(22)
        .frame(width: 500)
        .onAppear {
            marcador = seccion.marcador
            prefijo = seccion.prefijo
            tituloParte = seccion.tituloParte
            // Con partes: la del capítulo (por su número) o, si no se sabe, la del marcador actual
            if let p = seccion.partes {
                let i = seccion.capituloEntero.flatMap { p.parte(delCapitulo: $0) }
                    ?? Int(seccion.marcador).map { $0 - 1 }
                if let i { parte.wrappedValue = i }
            }
        }
    }
}

struct HojaImportar: View {
    @ObservedObject var taller: Taller
    let importacion: Importacion
    @State private var secciones: [SeccionPublicacion] = []
    @State private var seccion: SeccionPublicacion?
    /// La publicación admite maquetar sobre fondo de color ([fondo]) y si se pide
    @State private var conFondo = false
    @State private var fondo = false
    @Environment(\.dismiss) private var cerrar

    /// Las secciones de la publicación elegida y la propuesta: la que encaja con la carpeta de
    /// los Word o, si no, la última usada con esta publicación
    private func cargarSecciones() {
        let toml = taller.publicacion, carpeta = importacion.nombre
        Task {
            let lista = await Task.detached { SeccionPublicacion.leer(toml) }.value
            let admite = await Task.detached { SeccionPublicacion.tieneFondo(toml) }.value
            guard toml == taller.publicacion else { return }
            conFondo = admite
            if !admite { fondo = false }
            let ultima = UserDefaults.standard.string(forKey: "seccion:" + toml)
            secciones = lista
            seccion = SeccionPublicacion.propuesta(lista, carpeta: carpeta)
                ?? lista.first { $0.clave == ultima } ?? lista.first
        }
    }

    var body: some View {
        let color = Seccion.galerada.color
        let maqueta = seccion?.maqueta.map { motor.appendingPathComponent($0) }
            ?? taller.publicacionActual.flatMap { taller.datos($0).maqueta }
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(color.gradient)
                    Image(systemName: "doc.richtext").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                }
                .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Importar «\(importacion.nombre)»").font(.title3.bold())
                    Text("Se crea «\(importacion.nombre).indd» con la maqueta de la publicación")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Rotulo(importacion.words.count > 1 ? "Word (\(importacion.words.count))" : "Word")
                ForEach(importacion.words, id: \.self) { w in
                    Label(w.lastPathComponent, systemImage: "doc.text").font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Rotulo("Publicación")
                Picker("", selection: $taller.publicacion) {
                    ForEach(taller.publicaciones) { p in Text(p.nombre).tag(p.ruta) }
                }
                .labelsHidden()
                .frame(maxWidth: 320)
                if !secciones.isEmpty {
                    Rotulo("Sección")
                    Picker("", selection: $seccion) {
                        ForEach(secciones, id: \.self) { s in Text(s.nombre).tag(Optional(s)) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 320)
                }
                if conFondo {
                    Rotulo("Maquetación")
                    Toggle(isOn: $fondo) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sobre fondo de color")
                            Text("La noticia a 2 columnas dentro de un fondo del color del artículo, con filete (como el elemento «2 columnas» de la Biblioteca). También con la línea «FONDO DE COLOR» en el Word.")
                                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
                Label(maqueta.map { "Maqueta: " + $0.lastPathComponent } ?? "Esta publicación no tiene maqueta",
                      systemImage: maqueta == nil ? "exclamationmark.triangle.fill" : "rectangle.split.2x1")
                    .font(.system(size: 11.5))
                    .foregroundStyle(maqueta == nil ? Color.orange : Color.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(color.opacity(0.35)))

            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { cerrar() }.keyboardShortcut(.cancelAction)
                Button("Importar con «\(taller.publicacionActual?.nombre ?? "")»") {
                    taller.confirmarImportacion(importacion, seccion: secciones.isEmpty ? nil : seccion, fondo: conFondo && fondo)
                    cerrar()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(taller.publicacionActual == nil || !secciones.isEmpty && seccion == nil)
            }
        }
        .padding(22)
        .frame(width: 520)
        .onAppear { cargarSecciones() }
        .onChange(of: taller.publicacion) { _ in
            secciones = []
            seccion = nil
            conFondo = false
            cargarSecciones()
        }
    }
}

struct HojaInforme: View {
    @ObservedObject var taller: Taller
    let informe: InformeActualizacion
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Actualizar «\(informe.publicacion.nombre)»: ¿guardar la maqueta nueva?").font(.title3.bold())
            Text(informe.avisos > 0 ? "Revisa los avisos antes de guardar:" : "Esto es lo que cambia:")
                .foregroundStyle(informe.avisos > 0 ? Color.red : Color.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    // Los avisos, como en los pasos (rojo y triángulo); lo demás, como estaba
                    ForEach(Array(informe.informe.components(separatedBy: "\n").enumerated()), id: \.offset) { _, l in
                        if esAviso(l) { FilaDetalle(taller: taller, entera: l, color: .red) }
                        else { Text(l.isEmpty ? " " : l).font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
            HStack {
                Spacer()
                Button("Descartar", role: .destructive) { taller.cerrarActualizacion(informe, guardar: false); cerrar() }
                Button("Guardar") { taller.cerrarActualizacion(informe, guardar: true); cerrar() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 760, height: 520)
        .interactiveDismissDisabled()
    }
}

// MARK: - App

final class Delegado: NSObject, NSApplicationDelegate {
    // Si arranca en segundo plano, SwiftUI no crea la ventana hasta que la app se activa
    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.activate(ignoringOtherApps: true) }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct CrearPublicacionApp: App {
    @NSApplicationDelegateAdaptor(Delegado.self) private var delegado
    @StateObject private var taller = Taller()
    @StateObject private var asistente = Asistente()

    var body: some Scene {
        Window("Crear Publicación", id: "principal") {
            Ventana(taller: taller)
                .frame(minWidth: 1100, minHeight: 700)
        }
        .defaultSize(width: 1240, height: 880)
        Window("Afinar con Claude", id: "claude") {
            VentanaClaude(taller: taller, asistente: asistente)
                .frame(minWidth: 520, minHeight: 480)
        }
        .defaultSize(width: 680, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Importar Word…") { taller.elegirWord() }.keyboardShortcut("i")
                Button("Abrir documento…") { taller.abrirDocumento() }.keyboardShortcut("o")
            }
        }
    }
}
