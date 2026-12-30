// «Seguimiento de trabajos»: un archivo JSON por trabajo (en trabajos/, en git) con la fase,
// los avisos y las notas de cada capítulo o pieza. Fase 1: tabla y edición manual.
// Las direcciones de correo van aparte, en un archivo local fuera de git:
// ~/Library/Application Support/Seguimiento de trabajos/contactos.json
import SwiftUI
import AppKit

// MARK: - Rutas

let proyecto: URL = {
    if let p = Bundle.main.object(forInfoDictionaryKey: "Proyecto") as? String { return URL(fileURLWithPath: p) }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
}()
let carpetaTrabajos = proyecto.appendingPathComponent("trabajos")
let carpetaLocal = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Seguimiento de trabajos")
let archivoContactos = carpetaLocal.appendingPathComponent("contactos.json")

func hoy() -> String {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "es_ES")
    return f.string(from: Date())
}

/// «2026-12-14» → «14-12-2026»
func fechaLegible(_ iso: String) -> String {
    let p = iso.split(separator: "-")
    return p.count == 3 ? "\(p[2])-\(p[1])-\(p[0])" : iso
}

// MARK: - Fases y avisos (la lista se irá puliendo)

enum Fase: String, CaseIterable, Identifiable {
    case sinOriginal = "sin_original"
    case wordRecibido = "word_recibido"
    case galerada
    /// Maquetado, pero esperando respuesta de periodistas o correctores a una duda de la maquetación (usuario, 2026-12-18)
    case maquetadoEsperando = "maquetado_esperando"
    case enMaquetacion = "en_maquetacion"
    case enviado
    case correccionesRecibidas = "correcciones_recibidas"
    case correccionesAplicadas = "correcciones_aplicadas"
    /// Correcciones aplicadas y enviadas al autor (V2, V3…): esperando su respuesta, como «Enviado al autor»
    case correccionesEnviadas = "correcciones_enviadas"
    case okAutor = "ok_autores"
    case terminado
    // Publicidad (periódico): Sin original → Recibido → Colocado → Terminado
    case publiRecibida = "publi_recibida"
    case publiColocada = "publi_colocada"

    /// Fases que se pueden elegir: las mismas para todas las piezas, también la publicidad (usuario, 2026-12-17).
    /// «Recibido» y «Colocado» quedan solo para leer JSON antiguos (= Word recibido y Maquetado).
    static func para(_ p: Pieza) -> [Fase] {
        allCases.filter { $0 != .publiRecibida && $0 != .publiColocada }
    }

    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .sinOriginal: "Sin original"
        case .wordRecibido: "Word recibido"
        case .galerada: "Galerada"
        case .maquetadoEsperando: "Maquetado - Esperando instrucciones"
        case .enMaquetacion: "Maquetado"
        case .enviado: "Enviado al autor"
        case .correccionesRecibidas: "Correcciones recibidas"
        case .correccionesAplicadas: "Correcciones aplicadas"
        case .correccionesEnviadas: "Correcciones enviadas"
        case .okAutor: "OK Autores"
        case .terminado: "Terminado"
        case .publiRecibida: "Recibido"
        case .publiColocada: "Colocado"
        }
    }
    var icono: String {
        switch self {
        case .sinOriginal: "tray"
        case .wordRecibido: "doc.text"
        case .galerada: "doc.richtext"
        case .maquetadoEsperando: "questionmark.bubble"
        case .enMaquetacion: "rectangle.3.group"
        case .enviado: "paperplane"
        case .correccionesRecibidas: "envelope.badge"
        case .correccionesAplicadas: "pencil.and.list.clipboard"
        case .correccionesEnviadas: "paperplane.circle"
        case .okAutor: "hand.thumbsup"
        case .terminado: "checkmark.seal.fill"
        case .publiRecibida: "tray.and.arrow.down"
        case .publiColocada: "square.on.square"
        }
    }
    var color: Color {
        switch self {
        case .sinOriginal: .gray
        case .wordRecibido, .galerada, .enMaquetacion: .blue
        case .maquetadoEsperando: .pink
        case .enviado: .purple
        case .correccionesRecibidas: .orange
        case .correccionesAplicadas: .teal
        case .correccionesEnviadas: .indigo
        case .okAutor, .terminado: .green
        case .publiRecibida: .blue
        case .publiColocada: .teal
        }
    }
}

enum TipoAviso: String, CaseIterable, Identifiable {
    case esperandoAutor = "esperando_autor"
    case pendienteMio = "pendiente_mio"
    var id: String { rawValue }
    var nombre: String { self == .esperandoAutor ? "Esperando respuesta del autor" : "Pendiente mío" }
    var icono: String { self == .esperandoAutor ? "hourglass" : "hammer.fill" }
    var color: Color { self == .esperandoAutor ? .orange : .blue }
}

// MARK: - Modelo (JSON con claves snake_case)

struct Parte: Codable, Hashable { var numero: Int; var titulo: String }

struct Carpetas: Codable, Hashable {
    var originales: [String] = []
    var correcciones: [String] = []
    var indd: String?
    var pdfs: [String] = []
    var excluirPdfs: [String]?
}

struct Correo: Codable, Hashable {
    var asuntos: [String] = []
    var hilos: [Int] = []
    var atendidoHasta: String?   // «2026-11-24 20:04:29»: sus correos hasta ahí no piden respuesta
}

struct Aviso: Codable, Hashable { var tipo: String; var fecha: String; var texto: String
    var detalle: String? = nil   // nota del aviso: detalles que no caben en el texto
    var mio: Bool? = nil         // escrito a mano por el usuario (no por la app ni al revisar el correo)
    var esMio: Bool { mio == true }
    var tipoAviso: TipoAviso { TipoAviso(rawValue: tipo) ?? .pendienteMio }
}

struct Nota: Codable, Hashable {
    var fecha: String
    var texto: String
    /// «info» o «historial» si se pasó a mano de un sitio a otro; sin él, se clasifica por cómo empieza
    var tipo: String? = nil
    /// Fijada con la chincheta: sale arriba, en «Situación»
    var fija: Bool? = nil
    /// Escrita a mano por el usuario; las «Usuario: …» recogen lo que dijo y cuentan también como suyas
    var mia: Bool? = nil
    var esMia: Bool { mia == true || texto.hasPrefix("Usuario:") }

    var esHistorial: Bool { tipo.map { $0 == "historial" } ?? Nota.pareceHistorial(texto) }

    /// Notas que cuentan lo que pasó (cambios de fase, altas, vínculos, envíos, resueltos), no lo que hay que tener presente.
    static let prefijosHistorial = [
        "Fase:", "Fase confirmada", "Fase propuesta", "Añadida al índice", "Añadida desde la app", "Alta del trabajo",
        "Resuelto", "Enviado V", "Vinculada a", "Vídeos dados por", "Vídeos recibidos por correo dados", "Páginas:",
        "Capítulo dado por finalizado", "Carpeta de textos renombrada", "Originales en «", "Original corregido",
        "Word recibido el", "Recibido el", "Hilo «", "PDF «",
    ]
    static func pareceHistorial(_ t: String) -> Bool {
        prefijosHistorial.contains { t.hasPrefix($0) } || (t.hasPrefix("Página ") && t.contains("según el planillo"))
    }
}

struct Pieza: Codable, Hashable, Identifiable {
    var id: String
    var numero: Int
    var titulo: String
    /// Apartado sin número («Bibliografía recomendada»): se muestra por su título; numero solo ordena
    var sinNumero: Bool?
    /// Periódico: páginas que ocupa («3-4», «31»); nil hasta paginar
    var paginas: String?
    /// Periódico: anuncio (fases abreviadas)
    var publicidad: Bool?
    var parte: Int?
    var autores: String?
    /// Revista: clave de su sección en el número («monografia», «comunicacion#2»…, la de «Llevar al número»).
    /// Con ella, el estado del disco y de InDesign sale del documento del número y carpetas.indd es su galerada.
    var seccion: String?
    var fase: String
    var faseConfirmada: Bool?
    /// Último cambio de fase a mano («2026-12-17 10:05:00»): lo automático (Crear publicación, correo)
    /// ya no la mueve salvo por algo posterior a esa hora.
    var faseAMano: String?
    var versionEnviada: String?
    /// Vídeos dados por subidos a mano («2026-12-15 13:43:32»): los de la carpeta «para subir» hasta esa fecha ya no cuentan
    var videosEnviados: String?
    /// Fecha hasta la que los vídeos recibidos por correo se dan por guardados en el disco
    var videosGuardados: String?
    var carpetas: Carpetas
    var correo: Correo?
    var avisos: [Aviso] = []
    var notas: [Nota] = []

    var faseEnum: Fase { Fase(rawValue: fase) ?? .sinOriginal }
    var confirmada: Bool { faseConfirmada ?? false }
}

struct Trabajo: Codable, Hashable {
    var nombre: String
    var tipo: String
    var carpeta: String
    var plantilla: String?   // .indd vacío de referencia: un capítulo de ese tamaño aún no está maquetado
    var documento: String?   // revista: .indd del número completo («Acta Estrabologica VLVN2.indd»)
    var paginas: Int?        // periódico: páginas del número (para el planillo; 32 si no se dice)
    var videos: String?      // carpeta de vídeos pendientes de subir
    var partes: [Parte]?
    var hilosIgnorados: [Int]?
    var piezas: [Pieza]

    /// .indd que se sigue para una pieza: el del número si es una sección suya; si no, el suyo.
    func inddDe(_ p: Pieza) -> String? { p.seccion != nil ? (documento ?? p.carpetas.indd) : p.carpetas.indd }
}

struct Contacto: Codable, Hashable { var nombre: String; var correo: String; var papel: String? }
struct Contactos: Codable {
    var misCorreos: [String] = []
    /// Mi coordinador (Macline): vale para todos los trabajos salvo los del BdE (tipo «bde…»)
    var miCoordinador: [String]?
    var trabajos: [String: [Contacto]] = [:]

    func coordinador(para tipo: String) -> [String] { tipo.hasPrefix("bde") ? [] : (miCoordinador ?? []) }
}

// Escritura propia: claves siempre en el mismo orden (git), objetos sencillos en una línea.
indirect enum JV {
    case obj([(String, JV)]), arr([JV]), str(String), num(Int), bool(Bool)

    var simple: Bool {
        switch self {
        case .obj(let c): return c.allSatisfy { if case .obj = $0.1 { return false }; if case .arr = $0.1 { return false }; return true }
        case .arr(let a): return a.allSatisfy { if case .obj = $0 { return false }; if case .arr = $0 { return false }; return true }
        default: return true
        }
    }
    func texto(_ n: Int = 0) -> String {
        let s = String(repeating: "  ", count: n), s1 = String(repeating: "  ", count: n + 1)
        switch self {
        case .str(let t): return JV.cadena(t)
        case .num(let i): return String(i)
        case .bool(let b): return b ? "true" : "false"
        case .arr(let a):
            if a.isEmpty { return "[]" }
            let una = "[" + a.map { $0.texto() }.joined(separator: ", ") + "]"
            if simple && una.count < 100 { return una }
            return "[\n" + a.map { s1 + $0.texto(n + 1) }.joined(separator: ",\n") + "\n" + s + "]"
        case .obj(let c):
            if simple && c.count <= 4 {
                return "{ " + c.map { "\(JV.cadena($0.0)): \($0.1.texto())" }.joined(separator: ", ") + " }"
            }
            return "{\n" + c.map { s1 + JV.cadena($0.0) + ": " + $0.1.texto(n + 1) }.joined(separator: ",\n") + "\n" + s + "}"
        }
    }
    static func cadena(_ t: String) -> String {
        var r = "\""
        for u in t.unicodeScalars {
            switch u {
            case "\"": r += "\\\""
            case "\\": r += "\\\\"
            case "\n": r += "\\n"
            case "\t": r += "\\t"
            case "\r": r += "\\r"
            default: r += u.value < 0x20 ? String(format: "\\u%04x", u.value) : String(u)
            }
        }
        return r + "\""
    }
}

func jsonDe(_ t: Trabajo) -> JV {
    func ss(_ a: [String]) -> JV { .arr(a.map { .str($0) }) }
    func pieza(_ p: Pieza) -> JV {
        var c: [(String, JV)] = [("id", .str(p.id)), ("numero", .num(p.numero)), ("titulo", .str(p.titulo))]
        if let x = p.sinNumero { c.append(("sin_numero", .bool(x))) }
        if let x = p.paginas { c.append(("paginas", .str(x))) }
        if let x = p.publicidad { c.append(("publicidad", .bool(x))) }
        if let x = p.parte { c.append(("parte", .num(x))) }
        if let x = p.autores { c.append(("autores", .str(x))) }
        if let x = p.seccion { c.append(("seccion", .str(x))) }
        c.append(("fase", .str(p.fase)))
        c.append(("fase_confirmada", .bool(p.confirmada)))
        if let x = p.faseAMano { c.append(("fase_a_mano", .str(x))) }
        if let x = p.versionEnviada { c.append(("version_enviada", .str(x))) }
        if let x = p.videosEnviados { c.append(("videos_enviados", .str(x))) }
        if let x = p.videosGuardados { c.append(("videos_guardados", .str(x))) }
        var k: [(String, JV)] = [("originales", ss(p.carpetas.originales)), ("correcciones", ss(p.carpetas.correcciones))]
        if let x = p.carpetas.indd { k.append(("indd", .str(x))) }
        k.append(("pdfs", ss(p.carpetas.pdfs)))
        if let x = p.carpetas.excluirPdfs { k.append(("excluir_pdfs", ss(x))) }
        c.append(("carpetas", .obj(k)))
        if let x = p.correo {
            var k: [(String, JV)] = [("asuntos", ss(x.asuntos)), ("hilos", .arr(x.hilos.map { .num($0) }))]
            if let a = x.atendidoHasta { k.append(("atendido_hasta", .str(a))) }
            c.append(("correo", .obj(k)))
        }
        c.append(("avisos", .arr(p.avisos.map { a in
            var o: [(String, JV)] = [("tipo", .str(a.tipo)), ("fecha", .str(a.fecha)), ("texto", .str(a.texto))]
            if let d = a.detalle?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty { o.append(("detalle", .str(d))) }
            if a.mio == true { o.append(("mio", .bool(true))) }
            return .obj(o)
        })))
        c.append(("notas", .arr(p.notas.map { n in
            var k: [(String, JV)] = [("fecha", .str(n.fecha)), ("texto", .str(n.texto))]
            if let x = n.tipo { k.append(("tipo", .str(x))) }
            if n.fija == true { k.append(("fija", .bool(true))) }
            if n.mia == true { k.append(("mia", .bool(true))) }
            return .obj(k)
        })))
        return .obj(c)
    }
    var c: [(String, JV)] = [("nombre", .str(t.nombre)), ("tipo", .str(t.tipo)), ("carpeta", .str(t.carpeta))]
    if let x = t.plantilla { c.append(("plantilla", .str(x))) }
    if let x = t.documento { c.append(("documento", .str(x))) }
    if let x = t.paginas { c.append(("paginas", .num(x))) }
    if let x = t.videos { c.append(("videos", .str(x))) }
    if let x = t.partes { c.append(("partes", .arr(x.map { .obj([("numero", .num($0.numero)), ("titulo", .str($0.titulo))]) }))) }
    if let x = t.hilosIgnorados { c.append(("hilos_ignorados", .arr(x.map { .num($0) }))) }
    c.append(("piezas", .arr(t.piezas.map(pieza))))
    return .obj(c)
}

func datosJSON(_ t: Trabajo) -> Data { Data((jsonDe(t).texto() + "\n").utf8) }
func decodificador() -> JSONDecoder {
    let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase; return d
}

// MARK: - Almacén

struct Documento: Identifiable {
    let url: URL
    var trabajo: Trabajo
    var fecha: Date?
    var id: String { url.deletingPathExtension().lastPathComponent }   // «monografia-seg-2027»
}

@Observable final class Almacen {
    var documentos: [Documento] = []
    var contactos = Contactos()
    var aviso: String?
    /// Estado automático del disco: [trabajo: [pieza: estado]]
    var discos: [String: [String: EstadoDisco]] = [:]
    /// Periódico: .indd de la carpeta que aún no están en el índice
    var sinIndice: [String: [String]] = [:]
    var revisando: Set<String> = []
    /// Lo leído con InDesign: [trabajo: [pieza: estado]] (persistente) y trabajos que se están leyendo
    var indesign: [String: [String: EstadoIndd]] = [:]
    var leyendoInDesign: Set<String> = []
    /// Si una relectura automática falla (InDesign ocupado o colgado), no se vuelve a intentar sola
    var releerParado = false
    /// Trabajo que se quería revisar con InDesign cerrado (la vista pregunta si abrirlo)
    var pedirAbrirInDesign: String?
    var pedirTodos = false
    var abriendoInDesign = false
    /// Correo que se ve en la ventana «Correo»
    var correoAbierto: MensajeCorreo?
    /// Estado del correo: [trabajo: [pieza: estado]], hilos sin asignar y error (p. ej. sin permiso)
    var correos: [String: [String: EstadoCorreo]] = [:]
    var sinAsignar: [String: [HiloSuelto]] = [:]
    var errorCorreo: String?
    var ultimaRevision: [String: Date] = [:]

    init() {
        cargar()
        for d in documentos { indesign[d.id] = leerCacheInDesign(d.id) }
        revisarTodos()
    }

    func indd(_ doc: String, _ pieza: String) -> EstadoIndd? { indesign[doc]?[pieza] }

    /// Abre InDesign 2027 y, cuando ha arrancado, hace la revisión que estaba pendiente.
    func abrirInDesignYRevisar() {
        guard let doc = pedirAbrirInDesign else { return }
        let todos = pedirTodos
        pedirAbrirInDesign = nil
        abriendoInDesign = true
        leyendoInDesign.insert(doc)
        Task {
            let ok = await abrirInDesign()
            abriendoInDesign = false
            leyendoInDesign.remove(doc)
            if ok { revisarEnInDesign(doc, todos: todos) } else { aviso = "No he podido abrir InDesign 2027." }
        }
    }

    /// Añade contactos de un trabajo al archivo local (fuera de git).
    func guardarContactos(_ doc: String, _ correos: [String]) {
        var c = contactos
        var lista = c.trabajos[doc] ?? []
        for x in correos where !lista.contains(where: { $0.correo.caseInsensitiveCompare(x) == .orderedSame }) {
            lista.append(Contacto(nombre: "", correo: x, papel: nil))
        }
        c.trabajos[doc] = lista
        let e = JSONEncoder(); e.keyEncodingStrategy = .convertToSnakeCase
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            try FileManager.default.createDirectory(at: carpetaLocal, withIntermediateDirectories: true)
            try e.encode(c).write(to: archivoContactos, options: .atomic)
            contactos = c
        } catch { aviso = "No he podido guardar los contactos: \(error.localizedDescription)" }
    }

    /// Lee con InDesign 2027 los .indd que han cambiado desde la última vez (o están abiertos).
    func revisarEnInDesign(_ docID: String, todos: Bool = false) {
        guard let i = indice(docID), !leyendoInDesign.contains(docID) else { return }
        let t = documentos[i].trabajo
        let cache = indesign[docID] ?? [:]
        var rutas: [String: String] = [:], secciones: [String: String] = [:]
        for p in t.piezas {
            guard let d = discos[docID]?[p.id], let f = d.indd, !d.inddPlantilla else { continue }
            let c = cache[p.id]
            let cambiado = c == nil || c?.fechaArchivo != f.fecha || c?.abierto == true || d.inddAbierto || c?.error != nil
                || c?.error == nil && c?.videos == nil
            if todos || cambiado {
                rutas[p.id] = (t.carpeta as NSString).appendingPathComponent(f.ruta)
                if t.documento != nil, let k = p.seccion { secciones[p.id] = k }
            }
        }
        // Un número compartido por varias secciones: si hay que leerlo para una, se leen todas
        if let doc = t.documento, case let ruta = (t.carpeta as NSString).appendingPathComponent(doc), rutas.values.contains(ruta) {
            for p in t.piezas where t.inddDe(p) == doc && rutas[p.id] == nil {
                rutas[p.id] = ruta
                if let k = p.seccion { secciones[p.id] = k }
            }
        }
        if rutas.isEmpty { aviso = "InDesign: ningún .indd ha cambiado desde la última revisión."; return }
        if !inDesignAbierto() { pedirAbrirInDesign = docID; pedirTodos = todos; return }
        leyendoInDesign.insert(docID)
        Task.detached {
            let r = Result { try leerConInDesign(rutas, secciones: secciones) }
            await MainActor.run {
                self.leyendoInDesign.remove(docID)
                switch r {
                case .success(let nuevos):
                    var c = self.indesign[docID] ?? [:]
                    for (k, v) in nuevos { c[k] = v }
                    self.indesign[docID] = c
                    guardarCacheInDesign(docID, c)
                    let errores = nuevos.values.compactMap(\.error).count
                    self.aviso = "InDesign: \(nuevos.count) documento\(nuevos.count == 1 ? "" : "s") revisado\(nuevos.count == 1 ? "" : "s")"
                        + (errores > 0 ? ", \(errores) con error (míralos en su panel)." : ".")
                case .failure(let e):
                    self.aviso = e.localizedDescription
                }
            }
        }
    }

    func revisarTodos() { for d in documentos { revisar(d.id) } }

    /// Lee del disco el estado de todas las piezas de un trabajo (en segundo plano).
    func revisar(_ docID: String) {
        guard let i = indice(docID), !revisando.contains(docID) else { return }
        let t = documentos[i].trabajo
        revisando.insert(docID)
        let mios = contactos.misCorreos
        // Hilos ya asignados en otros trabajos (un correo de otra publicación no es «sin asignar» aquí)
        let deOtros = Set(documentos.filter { $0.id != docID }.flatMap { $0.trabajo.piezas.flatMap { $0.correo?.hilos ?? [] } })
        let suyos = (contactos.trabajos[docID] ?? []).map(\.correo)
        Task.detached {
            var r: [String: EstadoDisco] = [:]
            let recorrido = leerRecorrido()
            if carpetaMontada(t) { for p in t.piezas { r[p.id] = leerDisco(trabajo: t, pieza: p, recorrido: recorrido) } }
            let nuevos = t.tipo == "periodico" && carpetaMontada(t) ? inddSinIndice(t) : []
            var rc: [String: EstadoCorreo] = [:]
            var sueltos: [HiloSuelto] = []
            var errorC: String?
            do {
                // Avisos míos de vídeos listos para subir (a Macline, en su propio hilo)
                var avisosVideos: [(aviso: MensajeCorreo, respuesta: MensajeCorreo?)] = []
                if let cv = carpetaVideos(t) {
                    avisosVideos = try avisosSubidaVideos(misCorreos: mios, nombres: [(cv as NSString).lastPathComponent, (t.carpeta as NSString).lastPathComponent])
                }
                for p in t.piezas {
                    let at = p.correo?.atendidoHasta.flatMap { formatoAtendido.date(from: $0) }
                    var ec = try estadoCorreo(hilos: p.correo?.hilos ?? [], misCorreos: mios, atendido: at)
                    // Vídeos pendientes y un correo mío posterior que manda sus enlaces: ya no están pendientes
                    if let d = r[p.id], let v = d.videoMasNuevo, let m = ec.ultimoMio, m.fecha > v, hablaDeEnlacesDeVideos(m) {
                        ec.enlacesVideos = m.fecha
                    }
                    // Vídeos pendientes avisados para subir después del más nuevo: esperando enlaces (o ya recibidos)
                    if let d = r[p.id], let v = d.videoMasNuevo, !d.videos.isEmpty,
                       let a = avisosVideos.last(where: { $0.aviso.fecha > v }) {
                        ec.videosAvisados = a.aviso.fecha
                        ec.enlacesRecibidos = a.respuesta?.fecha
                    }
                    // Vídeos mandados por correo (últimos 30 días) que aún no están en el disco
                    if let dv = carpetaVideos(t), p.sinNumero != true {
                        let marcas = [p.videosEnviados, p.videosGuardados].compactMap { $0.flatMap { formatoAtendido.date(from: $0) } }
                        let desde = max(marcas.max() ?? .distantPast, Date().addingTimeInterval(-30 * 86400))
                        let recientes = ec.suyos.filter { $0.fecha > desde }
                        if !recientes.isEmpty {
                            let enDisco = nombresEnDisco(t, [dv] + p.carpetas.originales)
                            for m in recientes {
                                for n in videosDelCorreo(m) where !enDisco.contains(nombreVideo(n)) && !ec.videosPorGuardar.contains(n) {
                                    ec.videosPorGuardar.append(n)
                                    ec.videosPorGuardarFecha = max(ec.videosPorGuardarFecha ?? .distantPast, m.fecha)
                                }
                            }
                        }
                    }
                    rc[p.id] = ec
                }
                let asignados = Set(t.piezas.flatMap { $0.correo?.hilos ?? [] } + (t.hilosIgnorados ?? [])).union(deOtros)
                sueltos = try hilosSinAsignar(contactos: suyos, excluir: asignados)
                    .map { HiloSuelto(hilo: $0.hilo, ultimo: $0.ultimo, correos: $0.correos) }
            } catch { errorC = error.localizedDescription }
            await MainActor.run { [r, rc, sueltos, errorC, nuevos] in
                self.sinIndice[docID] = nuevos
                self.correos[docID] = rc
                self.sinAsignar[docID] = sueltos
                self.errorCorreo = errorC
                self.discos[docID] = r
                self.revisando.remove(docID)
                self.ultimaRevision[docID] = Date()
                self.avanzarFases(docID, r)
                self.avanzarPorCorreo(docID, rc)
                self.releerInDesign(docID)
            }
        }
    }

    /// Lleva sola cada pieza a la fase que el disco dice sin dudas (solo hacia delante y solo entre
    /// Sin original, Word recibido, Galerada y Maquetado) y lo apunta en sus notas.
    func avanzarFases(_ docID: String, _ r: [String: EstadoDisco]) {
        // «Esperando instrucciones» cuenta como Maquetado: el «Finalizar» no la saca de ahí
        let orden: [Fase] = [.sinOriginal, .wordRecibido, .galerada, .enMaquetacion, .maquetadoEsperando]
        recargarSiCambiaron()
        guard let i = indice(docID) else { return }
        var cambios: [String: (fase: Fase, motivo: String)] = [:]
        for p in documentos[i].trabajo.piezas {
            guard let a = orden.firstIndex(of: p.faseEnum), let m = r[p.id]?.faseMinima,
                  let b = orden.firstIndex(of: m.fase), b > a else { continue }
            // Tras un cambio a mano, solo un paso de Crear publicación posterior la vuelve a mover
            if let mano = p.faseAMano.flatMap({ formatoAtendido.date(from: $0) }) {
                guard let f = m.fecha, f > mano else { continue }
            }
            cambios[p.id] = (m.fase, m.motivo)
        }
        guard !cambios.isEmpty else { return }
        modificar(docID) { t in
            for j in t.piezas.indices {
                guard let m = cambios[t.piezas[j].id] else { continue }
                t.piezas[j].notas.append(Nota(fecha: hoy(), texto: "Fase: \(t.piezas[j].faseEnum.nombre) → \(m.fase.nombre) (automático: \(m.motivo))"))
                t.piezas[j].fase = m.fase.rawValue
                t.piezas[j].faseConfirmada = true
            }
        }
    }

    /// La fase según el correo (ver cambiosPorCorreo): mi último PDF y lo que contestaron después, con nota.
    func avanzarPorCorreo(_ docID: String, _ rc: [String: EstadoCorreo]) {
        recargarSiCambiaron()
        guard let i = indice(docID), documentos[i].trabajo.tipo != "periodico" else { return }
        let coord = contactos.coordinador(para: documentos[i].trabajo.tipo)
        var cambios: [String: [(fase: Fase, version: String?, nota: String)]] = [:]
        for p in documentos[i].trabajo.piezas where p.publicidad != true {
            guard let ev = rc[p.id]?.eventos, !ev.isEmpty else { continue }
            let c = cambiosPorCorreo(p, ev, coordinador: coord)
            if !c.isEmpty { cambios[p.id] = c }
        }
        guard !cambios.isEmpty else { return }
        modificar(docID) { t in
            for j in t.piezas.indices {
                for c in cambios[t.piezas[j].id] ?? [] {
                    t.piezas[j].notas.append(Nota(fecha: hoy(), texto: c.nota))
                    t.piezas[j].fase = c.fase.rawValue
                    t.piezas[j].faseConfirmada = true
                    if let v = c.version { t.piezas[j].versionEnviada = v }
                }
            }
        }
    }

    /// Vuelve a leer con InDesign, sin avisar, los .indd que han cambiado desde la última lectura y ya
    /// están cerrados (guardados hace más de un minuto). Solo si InDesign 2027 ya está abierto: nunca
    /// lo arranca, y no toca los documentos que tienes abiertos.
    func releerInDesign(_ docID: String) {
        guard !releerParado, let i = indice(docID), !leyendoInDesign.contains(docID), inDesignAbierto() else { return }
        let t = documentos[i].trabajo
        let cache = indesign[docID] ?? [:]
        var rutas: [String: String] = [:], secciones: [String: String] = [:]
        for p in t.piezas {
            guard let d = discos[docID]?[p.id], let f = d.indd, !d.inddPlantilla, !d.inddAbierto,
                  Date().timeIntervalSince(f.fecha) > 60, let c = cache[p.id],
                  c.fechaArchivo != f.fecha || c.error == nil && c.videos == nil else { continue }
            rutas[p.id] = (t.carpeta as NSString).appendingPathComponent(f.ruta)
            if t.documento != nil, let k = p.seccion { secciones[p.id] = k }
        }
        if let doc = t.documento, case let ruta = (t.carpeta as NSString).appendingPathComponent(doc), rutas.values.contains(ruta) {
            for p in t.piezas where t.inddDe(p) == doc && rutas[p.id] == nil {
                rutas[p.id] = ruta
                if let k = p.seccion { secciones[p.id] = k }
            }
        }
        guard !rutas.isEmpty else { return }
        leyendoInDesign.insert(docID)
        Task.detached {
            let r = Result { try leerConInDesign(rutas, secciones: secciones) }
            await MainActor.run {
                self.leyendoInDesign.remove(docID)
                guard case .success(let nuevos) = r else { self.releerParado = true; return }
                var c = self.indesign[docID] ?? [:]
                for (k, v) in nuevos { c[k] = v }
                self.indesign[docID] = c
                guardarCacheInDesign(docID, c)
            }
        }
    }

    /// Al volver a la app: revisa si hace más de un minuto de la última vez.
    func revisarSiToca() {
        for d in documentos where Date().timeIntervalSince(ultimaRevision[d.id] ?? .distantPast) > 50 { revisar(d.id) }
    }

    func disco(_ doc: String, _ pieza: String) -> EstadoDisco? { discos[doc]?[pieza] }

    /// Correos sin asignar cuyo asunto apunta a esta pieza (no se asignan solos: se avisan en su fila)
    func sueltos(_ doc: String, _ pieza: String) -> [HiloSuelto] {
        guard let i = indice(doc) else { return [] }
        let ps = documentos[i].trabajo.piezas
        return (sinAsignar[doc] ?? []).filter { piezaSugerida($0.ultimo.asunto, ps)?.id == pieza }
    }
    func correo(_ doc: String, _ pieza: String) -> EstadoCorreo? { correos[doc]?[pieza] }

    /// Cambia el trabajo entero (p. ej. ignorar un hilo) y lo guarda.
    func modificar(_ doc: String, _ cambio: (inout Trabajo) -> Void) {
        guard let i = indice(doc) else { return }
        cambio(&documentos[i].trabajo)
        guardar(i)
    }

    /// Asigna un hilo de correo a una pieza (y su asunto como alias) y vuelve a revisar.
    func asignar(_ h: HiloSuelto, a piezaID: String, en doc: String) {
        modificar(doc) { t in
            guard let j = t.piezas.firstIndex(where: { $0.id == piezaID }) else { return }
            var c = t.piezas[j].correo ?? Correo()
            if !c.hilos.contains(h.hilo) { c.hilos.append(h.hilo) }
            let asunto = h.ultimo.asunto.replacingOccurrences(of: #"^(?i)(re|rv|fwd?|enc):\s*"#, with: "", options: .regularExpression)
            if !asunto.isEmpty, !c.asuntos.contains(asunto) { c.asuntos.append(asunto) }
            t.piezas[j].correo = c
        }
        for k in sinAsignar.keys { sinAsignar[k]?.removeAll { $0.hilo == h.hilo } }
        revisar(doc)
    }

    func ignorar(_ h: HiloSuelto, en doc: String) {
        modificar(doc) { t in t.hilosIgnorados = (t.hilosIgnorados ?? []) + [h.hilo] }
        sinAsignar[doc]?.removeAll { $0.hilo == h.hilo }
    }

    static func fechaArchivo(_ u: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date
    }

    func cargar() {
        aviso = nil
        let urls = ((try? FileManager.default.contentsOfDirectory(at: carpetaTrabajos, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var docs: [Documento] = []
        for u in urls {
            do {
                let t = try decodificador().decode(Trabajo.self, from: Data(contentsOf: u))
                docs.append(Documento(url: u, trabajo: t, fecha: Almacen.fechaArchivo(u)))
            } catch {
                aviso = "No puedo leer «\(u.lastPathComponent)»: \(error)"
            }
        }
        documentos = docs
        if let d = try? Data(contentsOf: archivoContactos), let c = try? decodificador().decode(Contactos.self, from: d) {
            contactos = c
        }
    }

    /// Recarga si alguien ha cambiado los JSON fuera de la app (a mano o desde Claude).
    func recargarSiCambiaron() {
        let cambiado = documentos.contains { Almacen.fechaArchivo($0.url) != $0.fecha }
        let urls = ((try? FileManager.default.contentsOfDirectory(at: carpetaTrabajos, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
        if cambiado || urls.count != documentos.count { cargar() }
    }

    func guardar(_ i: Int) {
        let d = documentos[i]
        if let f = Almacen.fechaArchivo(d.url), f != d.fecha {
            aviso = "«\(d.url.lastPathComponent)» ha cambiado fuera de la app; no lo sobrescribo. Pulsa «Recargar»."
            return
        }
        do {
            try datosJSON(d.trabajo).write(to: d.url, options: .atomic)
            documentos[i].fecha = Almacen.fechaArchivo(d.url)
        } catch {
            aviso = "No he podido guardar «\(d.url.lastPathComponent)»: \(error.localizedDescription)"
        }
    }

    func indice(_ id: String) -> Int? { documentos.firstIndex { $0.id == id } }

    /// Enlace a una pieza: cada cambio se guarda en el JSON al momento.
    func pieza(_ doc: String, _ pieza: String) -> Binding<Pieza>? {
        guard let i = indice(doc), documentos[i].trabajo.piezas.contains(where: { $0.id == pieza }) else { return nil }
        return Binding(
            get: { [self] in
                guard let i = indice(doc), let j = documentos[i].trabajo.piezas.firstIndex(where: { $0.id == pieza })
                else { return Pieza(id: pieza, numero: 0, titulo: "", fase: "", carpetas: Carpetas()) }
                return documentos[i].trabajo.piezas[j]
            },
            set: { [self] nueva in
                guard let i = indice(doc), let j = documentos[i].trabajo.piezas.firstIndex(where: { $0.id == pieza }),
                      documentos[i].trabajo.piezas[j] != nueva else { return }
                let vieja = documentos[i].trabajo.piezas[j]
                documentos[i].trabajo.piezas[j] = nueva
                guardar(i)
                // Lo que cambia lo que se ve del disco o del correo: revisar ya, sin esperar al minuto
                if vieja.correo != nueva.correo || vieja.videosEnviados != nueva.videosEnviados
                    || vieja.videosGuardados != nueva.videosGuardados || vieja.fase != nueva.fase || vieja.versionEnviada != nueva.versionEnviada {
                    revisar(doc)
                }
            })
    }
}

/// Cambio de fase: queda confirmada y se apunta en las notas.
func cambiarFase(_ p: inout Pieza, a nueva: Fase) {
    guard nueva != p.faseEnum || !p.confirmada else { return }
    if nueva != p.faseEnum {
        p.notas.append(Nota(fecha: hoy(), texto: "Fase: \(p.faseEnum.nombre) → \(nueva.nombre)"))
    } else {
        p.notas.append(Nota(fecha: hoy(), texto: "Fase confirmada: \(nueva.nombre)"))
    }
    p.fase = nueva.rawValue
    p.faseConfirmada = true
    p.faseAMano = formatoAtendido.string(from: Date())
}

// MARK: - Vistas

@main
struct SeguimientoApp: App {
    @State private var almacen = Almacen()
    var body: some Scene {
        WindowGroup("Seguimiento de trabajos") {
            Principal()
                .environment(almacen)
                .frame(minWidth: 1000, minHeight: 560)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    almacen.recargarSiCambiaron()
                    almacen.revisarSiToca()
                }
                // Al día sin tener que reabrirla: cada minuto, disco, correo y pasos de Crear publicación
                .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
                    almacen.recargarSiCambiaron()
                    almacen.revisarSiToca()
                }
        }
        .windowToolbarStyle(.unified)

        Window("Correo", id: "correo") {
            VisorCorreo()
                .environment(almacen)
                .frame(minWidth: 480, minHeight: 360)
        }
        .defaultSize(width: 720, height: 680)
    }
}

struct Principal: View {
    @Environment(Almacen.self) private var almacen
    @State private var trabajoElegido: String?
    @State private var verAlta = false

    var body: some View {
        NavigationSplitView {
            List(selection: $trabajoElegido) {
                Section("Trabajos") {
                    ForEach(almacen.documentos) { d in
                        VStack(alignment: .leading, spacing: 2) {
                            Label(d.trabajo.nombre, systemImage: d.trabajo.tipo == "revista" ? "magazine" : "book.closed")
                            Text(resumen(d.trabajo)).font(.caption).foregroundStyle(.secondary)
                        }
                        .tag(d.id)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 240)
        } detail: {
            if let id = trabajoElegido, almacen.indice(id) != nil {
                VistaTrabajo(docID: id)
            } else {
                ContentUnavailableView("Elige un trabajo", systemImage: "list.bullet.rectangle")
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { verAlta = true } label: { Label("Nuevo trabajo…", systemImage: "plus") }
                    .help("Dar de alta un trabajo nuevo (libro o revista)")
            }
            ToolbarItem {
                Button { almacen.cargar(); almacen.revisarTodos() } label: { Label("Recargar", systemImage: "arrow.clockwise") }
                    .help("Vuelve a leer los trabajos y revisa el correo y el disco de todos")
            }
            ToolbarItem {
                Button { NSWorkspace.shared.open(carpetaTrabajos) } label: { Label("Carpeta de datos", systemImage: "folder") }
                    .help("Abre la carpeta trabajos/ con los JSON")
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let a = almacen.aviso {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(a).textSelection(.enabled)
                    Spacer()
                    Button("Cerrar") { almacen.aviso = nil }
                }
                .padding(10).background(.bar)
            }
        }
        .onAppear { if trabajoElegido == nil { trabajoElegido = almacen.documentos.first?.id } }
        .sheet(isPresented: $verAlta) {
            HojaNuevoTrabajo { id in trabajoElegido = id }.environment(almacen)
        }
    }

    func resumen(_ t: Trabajo) -> String {
        let hechas = t.piezas.filter { $0.faseEnum == .terminado }.count
        let espera = t.piezas.filter { p in p.avisos.contains { $0.tipoAviso == .esperandoAutor } }.count
        var s = "\(hechas) de \(t.piezas.count) terminados"
        if espera > 0 { s += " · \(espera) esperando" }
        return s
    }
}

struct VistaTrabajo: View {
    @Environment(Almacen.self) private var almacen
    let docID: String
    @State private var elegida: String?
    @State private var verDetalle = true
    @State private var verAnadir = false
    @State private var verNuevaPieza = false

    var body: some View {
        let doc = almacen.documentos[almacen.indice(docID)!]
        let t = doc.trabajo
        let periodico = t.tipo == "periodico"
        let filas = periodico ? ordenIndice(t.piezas) : t.piezas
        VStack(alignment: .leading, spacing: 0) {
            Cabecera(doc: doc, contactos: almacen.contactos.trabajos[doc.id] ?? [],
                     sueltos: almacen.sinAsignar[doc.id] ?? [], errorCorreo: almacen.errorCorreo,
                     alAnadir: { if periodico { verAnadir = true } else { verNuevaPieza = true } })
                .padding(.horizontal, 16).padding(.vertical, 12)
            if periodico {
                Planillo(trabajo: t, elegida: $elegida).padding(.horizontal, 16).padding(.bottom, 10)
                let sueltosIndd = almacen.sinIndice[docID] ?? []
                if !sueltosIndd.isEmpty {
                    SinIndice(docID: docID, archivos: sueltosIndd, sinInDesign: t.piezas.filter { $0.carpetas.indd == nil })
                        .padding(.horizontal, 16).padding(.bottom, 8)
                }
            }
            Divider()
            Table(filas, selection: $elegida) {
                TableColumn(periodico ? "Pág." : "Nº") { p in
                    Text(periodico ? (p.paginas ?? "—") : p.sinNumero == true ? "" : "\(p.numero)").monospacedDigit().foregroundStyle(.secondary)
                }
                .width(periodico ? 40 : 24)
                TableColumn(periodico ? "Contenido" : "Capítulo") { p in
                    Text(p.titulo.isEmpty ? "—" : p.titulo)
                        .foregroundStyle(p.titulo.isEmpty ? Color.secondary : p.publicidad == true ? Color.pink : Color.primary)
                        .help(p.notas.last.map { "\(fechaLegible($0.fecha)): \($0.texto)" } ?? "")
                }
                .width(min: 140, ideal: 230)
                TableColumn("Fase") { p in
                    if let b = almacen.pieza(docID, p.id) {
                        CeldaFase(pieza: b, disco: almacen.disco(docID, p.id), correo: almacen.correo(docID, p.id))
                    }
                }
                .width(min: 220, ideal: 250)
                TableColumn("Correo") { p in CeldaCorreo(estado: almacen.correo(docID, p.id)) }
                    .width(min: 70, ideal: 90)
                TableColumn("PDF") { p in CeldaPDF(pieza: p, disco: almacen.disco(docID, p.id)) }
                    .width(min: 80, ideal: 100)
                TableColumn(periodico ? "Original" : "Word") { p in CeldaWord(disco: almacen.disco(docID, p.id)) }
                    .width(min: 70, ideal: 90)
                TableColumn("Correcciones") { p in CeldaCorrecciones(disco: almacen.disco(docID, p.id)) }
                    .width(min: 80, ideal: 100)
                TableColumn("InDesign") { p in CeldaInDesign(disco: almacen.disco(docID, p.id), indd: almacen.indd(docID, p.id)) }
                    .width(min: 100, ideal: 150)
                TableColumn("Avisos") { p in
                    CeldaAvisos(avisos: p.avisos, videos: almacen.correo(docID, p.id)?.enlacesVideos != nil ? 0
                                                          : almacen.disco(docID, p.id)?.videos.count ?? 0,
                                enlaces: estadoReferencias(almacen.disco(docID, p.id), almacen.indd(docID, p.id), libro: t.tipo == "libro",
                                                           propio: p.sinNumero == true ? nil : p.numero).pendientes.count,
                                qr: almacen.indd(docID, p.id)?.videosPendientes ?? [],
                                sueltos: almacen.sueltos(docID, p.id), docID: docID, pieza: p,
                                porGuardar: almacen.correo(docID, p.id)?.videosPorGuardar ?? [],
                                avisados: almacen.correo(docID, p.id)?.videosAvisados,
                                enlacesRecibidos: almacen.correo(docID, p.id)?.enlacesRecibidos)
                }
                    .width(min: 140, ideal: 280)
            }
            .contextMenu(forSelectionType: String.self) { ids in
                Button(periodico ? "Añadir al índice…" : "Añadir pieza…") { if periodico { verAnadir = true } else { verNuevaPieza = true } }
                Divider()
                if let id = ids.first, let i = almacen.disco(docID, id)?.indd?.ruta {
                    Button("Abrir en InDesign") { abrirDocumentoEnInDesign((t.carpeta as NSString).appendingPathComponent(i)) }
                    Button("Mostrar en el Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: (t.carpeta as NSString).appendingPathComponent(i))])
                    }
                }
            }
            .alert("InDesign 2027 no está abierto", isPresented: Binding(
                get: { almacen.pedirAbrirInDesign == docID }, set: { if !$0 && almacen.pedirAbrirInDesign == docID { almacen.pedirAbrirInDesign = nil } })) {
                Button("Abrir InDesign y revisar") { almacen.abrirInDesignYRevisar() }
                Button("Cancelar", role: .cancel) { almacen.pedirAbrirInDesign = nil }
            } message: {
                Text("Para revisar los .indd hay que abrir InDesign 2027. Cuando termine de arrancar, la revisión empezará sola.")
            }
        }
        .navigationTitle(t.nombre)
        .inspector(isPresented: $verDetalle) {
            Group {
                if let e = elegida, let b = almacen.pieza(docID, e) {
                    DetallePieza(pieza: b, carpetaBase: t.carpeta, periodico: periodico,
                                 titulos: Dictionary(t.piezas.filter { $0.sinNumero != true }.map { ($0.numero, $0.titulo) }, uniquingKeysWith: { a, _ in a }),
                                 disco: almacen.disco(docID, e),
                                 estadoCorreo: almacen.correo(docID, e), indd: almacen.indd(docID, e), docID: docID, libro: t.tipo == "libro").id(e)
                } else {
                    ContentUnavailableView("Elige un capítulo", systemImage: "sidebar.right")
                }
            }
            .inspectorColumnWidth(min: 300, ideal: 360, max: 520)
        }
        .toolbar {
            ToolbarItem {
                Button { almacen.revisar(docID) } label: {
                    if almacen.revisando.contains(docID) {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Revisar ahora", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .help("Vuelve a mirar en el servidor los Word, correcciones, .indd, PDFs y vídeos")
                .disabled(almacen.revisando.contains(docID))
            }
            ToolbarItem {
                Button { almacen.revisarEnInDesign(docID) } label: {
                    if almacen.leyendoInDesign.contains(docID) {
                        HStack(spacing: 4) {
                            ProgressView().controlSize(.small)
                            Text(almacen.abriendoInDesign ? "Abriendo InDesign…" : "InDesign…")
                        }
                    } else {
                        Label("Revisar en InDesign", systemImage: "doc.text.magnifyingglass")
                    }
                }
                .help("Lee con InDesign 2027 páginas, desbordes, vínculos y dudas de los .indd que han cambiado (sin guardar ni cerrar los tuyos)")
                .disabled(almacen.leyendoInDesign.contains(docID))
                .contextMenu {
                    Button("Revisar todos los .indd en InDesign") { almacen.revisarEnInDesign(docID, todos: true) }
                }
            }
            if periodico {
                ToolbarItem {
                    Button { verAnadir = true } label: { Label("Añadir al índice…", systemImage: "text.badge.plus") }
                        .help("Nueva entrada del índice: un artículo o anuncio del número, con o sin .indd todavía")
                }
            } else {
                ToolbarItem {
                    Button { verNuevaPieza = true } label: { Label("Añadir pieza…", systemImage: "text.badge.plus") }
                        .help("Nuevo capítulo, apartado o sección (p. ej. una bibliografía), con sus rutas en el disco")
                }
            }
            ToolbarItem {
                Button { verDetalle.toggle() } label: { Label("Detalle", systemImage: "sidebar.right") }
            }
        }
        .sheet(isPresented: $verNuevaPieza) {
            HojaNuevaPieza(docID: docID, trabajo: t).environment(almacen)
        }
        .sheet(isPresented: $verAnadir) {
            HojaEntradaIndice(docID: docID, archivos: almacen.sinIndice[docID] ?? []).environment(almacen)
        }
    }
}

struct Cabecera: View {
    let doc: Documento
    let contactos: [Contacto]
    let sueltos: [HiloSuelto]
    let errorCorreo: String?
    var alAnadir: (() -> Void)?
    @State private var verSueltos = false
    var body: some View {
        let t = doc.trabajo
        let montada = FileManager.default.fileExists(atPath: t.carpeta)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    NSWorkspace.shared.open(URL(fileURLWithPath: t.carpeta))
                } label: {
                    Label(t.carpeta, systemImage: montada ? "externaldrive.connected.to.line.below" : "externaldrive.badge.xmark")
                        .lineLimit(1).truncationMode(.middle)
                }
                .buttonStyle(.link)
                .disabled(!montada)
                .help(montada ? "Abrir en el Finder" : "El servidor no está montado")
                if let alAnadir {
                    Button(action: alAnadir) {
                        Label(t.tipo == "periodico" ? "Añadir al índice…" : "Añadir pieza…", systemImage: "plus.circle")
                    }
                    .controlSize(.small)
                    .fixedSize()
                    .help(t.tipo == "periodico" ? "Nueva entrada del índice" : "Nuevo capítulo, apartado o sección")
                }
                Spacer()
                if let e = errorCorreo {
                    Label("Sin correo", systemImage: "lock.fill").foregroundStyle(.orange).help(e)
                } else if !sueltos.isEmpty {
                    Button { verSueltos = true } label: {
                        Label("\(sueltos.count) correo\(sueltos.count == 1 ? "" : "s") sin asignar", systemImage: "tray.and.arrow.down")
                    }
                    .popover(isPresented: $verSueltos, arrowEdge: .bottom) {
                        ListaSueltos(docID: doc.id, piezas: doc.trabajo.piezas, sueltos: sueltos)
                    }
                }
                if !contactos.isEmpty {
                    Menu {
                        ForEach(contactos, id: \.self) { c in
                            Button("\(c.nombre.isEmpty ? c.correo : c.nombre)\(c.papel.map { " — \($0)" } ?? "")") {
                                NSWorkspace.shared.open(URL(string: "mailto:\(c.correo)")!)
                            }
                        }
                        Divider()
                        Button("Editar contactos…") { NSWorkspace.shared.open(archivoContactos) }
                    } label: { Label("Contactos (\(contactos.count))", systemImage: "person.2") }
                    .fixedSize()
                }
            }
            HStack(spacing: 6) {
                ForEach(Fase.allCases) { f in
                    let n = t.piezas.filter { $0.faseEnum == f }.count
                    if n > 0 {
                        Label("\(f.nombre): \(n)", systemImage: f.icono)
                            .font(.caption).padding(.horizontal, 7).padding(.vertical, 3)
                            .background(f.color.opacity(0.15), in: Capsule()).foregroundStyle(f.color)
                    }
                }
                let sin = t.piezas.filter { !$0.confirmada }.count
                if sin > 0 {
                    Label("\(sin) sin confirmar", systemImage: "questionmark.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct CeldaFase: View {
    @Binding var pieza: Pieza
    let disco: EstadoDisco?
    let correo: EstadoCorreo?
    var body: some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(Fase.para(pieza)) { f in
                    Button { cambiarFase(&pieza, a: f) } label: { Label(f.nombre, systemImage: f.icono) }
                }
            } label: {
                Label(pieza.faseEnum.nombre, systemImage: pieza.faseEnum.icono)
                    .foregroundStyle(pieza.faseEnum.color)
                    .italic(!pieza.confirmada)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            if !pieza.confirmada {
                Button { cambiarFase(&pieza, a: pieza.faseEnum) } label: {
                    Image(systemName: "questionmark.circle.fill").foregroundStyle(.orange)
                }
                .buttonStyle(.borderless)
                .help("Fase propuesta, sin confirmar. Pulsa para confirmarla.")
            }
            let ps = propuestas(pieza, disco, correo)
            if !ps.isEmpty {
                Menu {
                    ForEach(ps) { pr in
                        Button(pr.titulo) { pr.aplicar(&pieza) }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "lightbulb.fill").foregroundStyle(.yellow)
                        Text(ps[0].titulo + (ps.count > 1 ? " (+\(ps.count - 1))" : ""))
                            .font(.caption).foregroundStyle(.orange).lineLimit(1).truncationMode(.tail)
                    }
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .help(ps.map(\.titulo).joined(separator: "\n"))
            }
        }
    }
}

/// Lo que el disco sugiere cambiar en la ficha (nunca se aplica solo).
struct Propuesta: Identifiable {
    let id: String
    let titulo: String
    let aplicar: (inout Pieza) -> Void
}

func numeroVersion(_ v: String?) -> Int { Int((v ?? "").filter(\.isNumber)) ?? 0 }

func propuestas(_ p: Pieza, _ d: EstadoDisco?, _ c: EstadoCorreo?) -> [Propuesta] {
    var r: [Propuesta] = []
    let atendido = p.correo?.atendidoHasta.flatMap { formatoAtendido.date(from: $0) }
    if let c, c.sinContestar, let s = c.ultimoSuyo, s.fecha > (atendido ?? .distantPast) {
        let dia = diaMes(s.fecha)
        if p.faseEnum == .enviado || p.faseEnum == .correccionesEnviadas {
            r.append(Propuesta(id: "c-corr", titulo: "Contestaron el \(dia): pasar a «Correcciones recibidas»") { p in
                cambiarFase(&p, a: .correccionesRecibidas) })
            r.append(Propuesta(id: "c-ok", titulo: "Contestaron el \(dia): pasar a «OK Autores»") { p in cambiarFase(&p, a: .okAutor) })
        }
        // Esperando instrucciones de periodistas o correctores: su respuesta resuelve la duda
        if p.faseEnum == .maquetadoEsperando {
            r.append(Propuesta(id: "c-instr", titulo: "Contestaron el \(dia): pasar a «Maquetado»") { p in
                cambiarFase(&p, a: .enMaquetacion) })
        }
        r.append(Propuesta(id: "c-atendido", titulo: "Su correo del \(dia) no necesita respuesta: marcar como atendido") { p in
            var co = p.correo ?? Correo()
            co.atendidoHasta = formatoAtendido.string(from: s.fecha)
            p.correo = co
        })
    }
    guard let d else { return r }
    // Un anuncio no se envía al autor; y esperando instrucciones, el PDF ya es el que se mandó para preguntar
    if p.publicidad != true, p.faseEnum != .maquetadoEsperando,
       let v = d.pdfVersion, numeroVersion(v) > numeroVersion(p.versionEnviada), let f = d.pdf?.fecha {
        // Si ya se le había enviado una versión, esta lleva sus correcciones
        let destino: Fase = p.versionEnviada != nil || numeroVersion(v) > 1 ? .correccionesEnviadas : .enviado
        r.append(Propuesta(id: "pdf", titulo: "Hay un PDF \(v) del \(diaMes(f)): marcar «\(destino.nombre) \(v)»") { p in
            p.versionEnviada = v
            cambiarFase(&p, a: destino)
            p.notas.append(Nota(fecha: hoy(), texto: "Enviado \(v) (\(d.pdf!.nombre))"))
        })
    }
    // Periódico: el .indd ya tiene página («PAGINA 30 Historia.indd») y la entrada no
    if let n = d.indd?.nombre, let (pag, _) = paginaYTema(n), !paginasDe(pag).isEmpty, paginasDe(pag) != paginasDe(p.paginas) {
        r.append(Propuesta(id: "pag", titulo: "El .indd está en la pág. \(pag): poner esas páginas en el índice") { p in
            p.paginas = pag
            p.notas.append(Nota(fecha: hoy(), texto: "Páginas: \(pag) (del nombre del .indd)"))
        })
    }
    // Publicidad: solo hacia delante
    let orden = Fase.para(p)
    let haciaAtras = p.publicidad == true && d.faseSugerida.map { (orden.firstIndex(of: $0) ?? 0) <= (orden.firstIndex(of: p.faseEnum) ?? 0) } == true
    // Ya aplicadas: las correcciones siguen siendo «nuevas» hasta el siguiente PDF, pero no hay que volver atrás
    if let f = d.faseSugerida, f != p.faseEnum, !haciaAtras, !(f == .correccionesRecibidas && p.faseEnum == .correccionesAplicadas) {
        let motivo: String
        switch f {
        case .sinOriginal: motivo = "no hay Word y el .indd es la plantilla vacía"
        case .wordRecibido where p.publicidad == true: motivo = "ha llegado \(d.word?.nombre ?? "el anuncio")"
        case .enMaquetacion where p.publicidad == true: motivo = "ya hay .indd (\(d.indd?.nombre ?? ""))"
        case .wordRecibido: motivo = "hay Word (\(d.word!.nombre)) y el .indd es la plantilla vacía"
        default:
            let ref = d.inddCompartido ? "al último PDF de la sección" : "al .indd y al último PDF"
            motivo = d.correccionesNuevas.isEmpty ? "el Word es más nuevo que el .indd y el último PDF"
                : "\(d.correccionesNuevas.count) archivo\(d.correccionesNuevas.count == 1 ? "" : "s") de correcciones posteriores \(ref)"
        }
        r.append(Propuesta(id: "fase", titulo: "Pasar a «\(f.nombre)»: \(motivo)") { p in cambiarFase(&p, a: f) })
    }
    return r
}

func diaMes(_ d: Date) -> String { let f = DateFormatter(); f.dateFormat = "dd-MM"; return f.string(from: d) }
func diaMesHora(_ d: Date) -> String { let f = DateFormatter(); f.dateFormat = "dd-MM-yy HH:mm"; return f.string(from: d) }

struct CeldaPDF: View {
    let pieza: Pieza
    let disco: EstadoDisco?
    var body: some View {
        if let d = disco, let pdf = d.pdf {
            let distinto = numeroVersion(d.pdfVersion) != numeroVersion(pieza.versionEnviada)
            HStack(spacing: 4) {
                Text(d.pdfVersion ?? "").monospacedDigit().bold()
                Text(diaMes(pdf.fecha)).foregroundStyle(.secondary)
                if distinto { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange) }
            }
            .help("\(pdf.nombre)\n\(diaMesHora(pdf.fecha))" + (distinto ? "\nLa ficha dice: \(pieza.versionEnviada ?? "nada enviado")" : ""))
        } else if let v = pieza.versionEnviada {
            Text(v).foregroundStyle(.secondary).help("Según la ficha; no encuentro el PDF")
        }
    }
}

struct CeldaWord: View {
    let disco: EstadoDisco?
    var body: some View {
        if let d = disco, let w = d.word {
            HStack(spacing: 4) {
                Text(versionEn(w.nombre) ?? "✓").monospacedDigit()
                Text(diaMes(w.fecha)).foregroundStyle(.secondary)
                if d.wordNuevo { Image(systemName: "sparkle").foregroundStyle(.orange) }
            }
            .help(w.ruta + "\n" + diaMesHora(w.fecha) + (d.wordNuevo ? "\nMás nuevo que el .indd y el último PDF" : ""))
        } else if disco != nil {
            Text("—").foregroundStyle(.tertiary).help("No hay Word en la carpeta de originales")
        }
    }
}

struct CeldaCorrecciones: View {
    let disco: EstadoDisco?
    var body: some View {
        if let d = disco, !d.correcciones.isEmpty {
            HStack(spacing: 4) {
                if !d.correccionesNuevas.isEmpty {
                    Label("\(d.correccionesNuevas.count) nueva\(d.correccionesNuevas.count == 1 ? "" : "s")", systemImage: "envelope.badge.fill")
                        .foregroundStyle(.orange)
                } else {
                    Text("\(d.correcciones.count)").foregroundStyle(.secondary)
                    Text(diaMes(d.correcciones[0].fecha)).foregroundStyle(.tertiary)
                }
            }
            .help(d.correcciones.prefix(12).map { "\(diaMes($0.fecha))  \($0.nombre)\(d.correccionesNuevas.contains($0) ? "  (nueva)" : "")" }
                .joined(separator: "\n"))
        }
    }
}

struct CeldaInDesign: View {
    let disco: EstadoDisco?
    var indd: EstadoIndd?
    var body: some View {
        if let d = disco {
            if let i = d.indd {
                HStack(spacing: 4) {
                    if d.inddPlantilla {
                        Text("vacío").foregroundStyle(.secondary)
                    } else {
                        Text(diaMes(i.fecha))
                    }
                    if let x = indd, !d.inddPlantilla { IconosIndd(x: x, actual: x.fechaArchivo == i.fecha, marcasRecorridas: d.pasos["marcas"] != nil) }
                    if d.inddAbierto { Image(systemName: "lock.fill").foregroundStyle(.blue) }
                    if d.cambiosSinEnviar { Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(.purple) }
                }
                .help("\(i.nombre)\n\(diaMesHora(i.fecha))" + (d.inddPlantilla ? "\nEs la plantilla vacía" : "")
                      + (d.cambiosSinEnviar ? "\nCambios sin enviar: más nuevo que el último PDF" : "")
                      + (d.inddAbierto ? "\nAbierto ahora en InDesign" : ""))
            } else {
                Text("no existe").foregroundStyle(.red.opacity(0.7))
            }
        }
    }
}

struct CeldaAvisos: View {
    let avisos: [Aviso]
    var videos = 0
    var enlaces = 0
    var qr: [VideoIndd] = []
    var sueltos: [HiloSuelto] = []
    var docID = ""
    var pieza: Pieza?
    var porGuardar: [String] = []
    var avisados: Date?
    var enlacesRecibidos: Date?
    var body: some View {
        HStack(spacing: 8) {
            if !porGuardar.isEmpty {
                Label("\(porGuardar.count)", systemImage: "film.stack").foregroundStyle(.orange)
                    .help("Vídeos recibidos por correo que aún no están en el disco:\n" + porGuardar.joined(separator: "\n"))
            }
            ForEach(sueltos) { h in AvisoSuelto(h: h, docID: docID, pieza: pieza) }
            if !qr.isEmpty {
                Label("\(qr.count)", systemImage: "qrcode").foregroundStyle(.red)
                    .help("Enlace de vídeo pendiente:\n" + qr.map { "Vídeo \($0.video) (pág. \($0.pagina)): \($0.motivo)" }.joined(separator: "\n"))
            }
            if enlaces > 0 {
                Label("\(enlaces)", systemImage: "link.badge.plus").foregroundStyle(.orange)
                    .help("\(enlaces) referencia\(enlaces == 1 ? "" : "s") (capítulos, apartados, figuras, tablas, vídeos o anexos) pendiente\(enlaces == 1 ? "" : "s") de enlazar en InDesign")
            }
            if videos > 0 {
                if let r = enlacesRecibidos {
                    Label("\(videos)", systemImage: "film").foregroundStyle(.green)
                        .help("Enlaces de los vídeos recibidos el \(diaMes(r)): ponlos en los QR y pulsa «Dar por subidos»")
                } else if let a = avisados {
                    Label("\(videos)", systemImage: "film").foregroundStyle(.blue)
                        .help("\(videos) vídeo\(videos == 1 ? "" : "s") avisado\(videos == 1 ? "" : "s") para subir el \(diaMes(a)): esperando los enlaces")
                } else {
                    Label("\(videos)", systemImage: "film").foregroundStyle(.secondary)
                        .help("\(videos) vídeo\(videos == 1 ? "" : "s") pendiente\(videos == 1 ? "" : "s") de subir")
                }
            }
            ForEach(Array(avisos.enumerated()).sorted { ($0.element.esMio ? 0 : 1) < ($1.element.esMio ? 0 : 1) }, id: \.offset) { _, a in
                if a.esMio {
                    Label { Text(a.texto).bold() } icon: { Image(systemName: "pencil.circle.fill").foregroundStyle(.yellow) }
                        .lineLimit(1)
                        .padding(.horizontal, 4).background(Color.yellow.opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
                        .help("Tuyo · \(a.tipoAviso.nombre) (\(fechaLegible(a.fecha))): \(a.texto)" + (a.detalle.map { "\n\($0)" } ?? ""))
                } else {
                    Label(a.texto, systemImage: a.tipoAviso.icono)
                        .foregroundStyle(a.tipoAviso.color)
                        .lineLimit(1)
                        .help("\(a.tipoAviso.nombre) (\(fechaLegible(a.fecha))): \(a.texto)")
                }
            }
        }
    }
}

/// Correo de un hilo sin asignar que, por su asunto, parece de esta pieza: verlo o asignarlo
struct AvisoSuelto: View {
    @Environment(Almacen.self) private var almacen
    @Environment(\.openWindow) private var openWindow
    let h: HiloSuelto
    let docID: String
    let pieza: Pieza?
    var enDetalle = false
    var nombre: String {
        guard let p = pieza else { return "" }
        return p.sinNumero == true ? "«\(p.titulo)»" : "cap. \(p.numero)"
    }
    var body: some View {
        if enDetalle {
            VStack(alignment: .leading, spacing: 3) {
                Label("\(diaMesHora(h.ultimo.fecha)) · \(h.ultimo.nombre.isEmpty ? h.ultimo.de : h.ultimo.nombre)", systemImage: "envelope.badge")
                    .foregroundStyle(.orange)
                Text(h.ultimo.asunto).font(.callout)
                HStack {
                    Button("Ver el correo") { almacen.correoAbierto = h.ultimo; openWindow(id: "correo") }
                    if let p = pieza { Button("Asignar al \(nombre)") { almacen.asignar(h, a: p.id, en: docID) } }
                }
                .controlSize(.small)
            }
        } else {
            Menu {
                Button("Ver el correo") { almacen.correoAbierto = h.ultimo; openWindow(id: "correo") }
                if let p = pieza { Button("Asignar al \(nombre)") { almacen.asignar(h, a: p.id, en: docID) } }
            } label: {
                Label("Sin asignar: \(h.ultimo.asunto)", systemImage: "envelope.badge")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .foregroundStyle(.orange)
            .help("Correo sin asignar del \(diaMesHora(h.ultimo.fecha)) que, por el asunto, parece de este capítulo. Ojo con la numeración antigua: compruébalo antes de asignarlo.")
        }
    }
}

struct DetallePieza: View {
    @Environment(Almacen.self) private var almacen
    @Binding var pieza: Pieza
    let carpetaBase: String
    var periodico = false
    var titulos: [Int: String] = [:]
    let disco: EstadoDisco?
    let estadoCorreo: EstadoCorreo?
    let indd: EstadoIndd?
    var docID = ""
    var libro = true
    @State private var notaNueva = ""
    @State private var historialAbierto = false
    @State private var avisoNuevoAbierto = false
    @State private var avisoNuevoTipo = TipoAviso.pendienteMio
    @State private var avisoNuevoTexto = ""
    @State private var avisoNuevoDetalle = ""
    @AppStorage("detalleTecnicoAbierto") private var tecnicoAbierto = false

    var body: some View {
        ScrollViewReader { desplazar in
        Form {
            if periodico {
                Section {
                    TextField("Contenido", text: $pieza.titulo, prompt: Text("Título de la entrada"))
                    TextField("Páginas", text: Binding(get: { pieza.paginas ?? "" },
                                                       set: { pieza.paginas = $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }),
                              prompt: Text("en blanco hasta paginar; «3-4»"))
                    Toggle("Publicidad", isOn: Binding(get: { pieza.publicidad == true },
                                                       set: { pieza.publicidad = $0 ? true : nil }))
                        .help("Los anuncios tienen fases abreviadas: Recibido → Colocado → Terminado")
                } header: { Text(pieza.paginas.map { "Pág. \($0)" } ?? "Sin página").font(.headline) }
            } else {
            Section {
                TextField("Título", text: $pieza.titulo, prompt: Text("Título del capítulo"))
                TextField("Autores", text: Binding(get: { pieza.autores ?? "" },
                                                   set: { pieza.autores = $0 }), prompt: Text("Sin autores"), axis: .vertical)
                    .lineLimit(1...4)
            } header: { Text(pieza.sinNumero == true ? pieza.titulo : "Capítulo \(pieza.numero)").font(.headline) }
            }

            Section {
                ForEach(pieza.avisos.indices.filter { pieza.avisos[$0].esMio && pieza.avisos[$0].tipoAviso == .pendienteMio }, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pieza.avisos[i].texto).bold()
                        if let d = pieza.avisos[i].detalle, !d.isEmpty { Text(d).font(.callout) }
                    }
                    .destacadoMio()
                }
                Picker("Fase", selection: Binding(get: { pieza.faseEnum }, set: { cambiarFase(&pieza, a: $0) })) {
                    ForEach(Fase.para(pieza)) { f in Label(f.nombre, systemImage: f.icono).tag(f) }
                }
                if !pieza.confirmada {
                    HStack {
                        Label("Propuesta, sin confirmar", systemImage: "questionmark.circle.fill").foregroundStyle(.orange)
                        Spacer()
                        Button("Confirmar") { cambiarFase(&pieza, a: pieza.faseEnum) }
                    }
                }
                TextField("Última versión enviada", text: Binding(get: { pieza.versionEnviada ?? "" },
                                                                  set: { pieza.versionEnviada = $0.isEmpty ? nil : $0 }),
                          prompt: Text("V1, V2…"))
                if let desde = desdeFase { Text("En esta fase desde el \(desde)").font(.caption).foregroundStyle(.secondary) }
                LineaCorreo(estado: estadoCorreo)
                ForEach(Array(alertas.enumerated()), id: \.offset) { _, a in
                    if let destino = a.destino {
                        Button {
                            withAnimation { desplazar.scrollTo(destino, anchor: .top) }
                        } label: {
                            Label(a.texto, systemImage: a.icono).foregroundStyle(a.color)
                        }
                        .buttonStyle(.borderless)
                        .help("Ir a la lista, con «Mostrar en InDesign» en cada una")
                    } else {
                        Label(a.texto, systemImage: a.icono).foregroundStyle(a.color)
                    }
                }
                if let i = disco?.indd {
                    Button {
                        abrirDocumentoEnInDesign((carpetaBase as NSString).appendingPathComponent(i.ruta))
                    } label: { Label("Abrir en InDesign", systemImage: "arrow.up.forward.app") }
                    .buttonStyle(.borderless)
                }
                ForEach(pieza.notas.indices.filter { pieza.notas[$0].fija == true }.reversed(), id: \.self) { i in
                    HStack(alignment: .top) {
                        Image(systemName: "pin.fill").foregroundStyle(.red).rotationEffect(.degrees(30))
                        Text(pieza.notas[i].texto).textSelection(.enabled).fontWeight(pieza.notas[i].esMia ? .bold : nil)
                        Spacer(minLength: 0)
                        Button { pieza.notas[i].fija = nil } label: { Image(systemName: "pin.slash") }
                            .buttonStyle(.borderless).help("Quitar la chincheta")
                    }
                    .destacadoMio(pieza.notas[i].esMia)
                }
            } header: { Text("Situación") }

            Section {
                ForEach(pieza.avisos.indices, id: \.self) { i in
                    HStack(alignment: .top) {
                        Image(systemName: pieza.avisos[i].tipoAviso.icono).foregroundStyle(pieza.avisos[i].tipoAviso.color)
                            .help(pieza.avisos[i].tipoAviso.nombre)
                        VStack(alignment: .leading, spacing: 2) {
                            TextField("", text: $pieza.avisos[i].texto, axis: .vertical).labelsHidden().lineLimit(1...6)
                                .fontWeight(pieza.avisos[i].esMio ? .bold : nil)
                            if pieza.avisos[i].detalle != nil {
                                TextField("", text: Binding(get: { pieza.avisos[i].detalle ?? "" },
                                                            set: { pieza.avisos[i].detalle = $0 }),
                                          prompt: Text("Detalles"), axis: .vertical)
                                    .labelsHidden().lineLimit(1...10).font(.callout).foregroundStyle(.secondary)
                                    .onSubmit { if (pieza.avisos[i].detalle ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { pieza.avisos[i].detalle = nil } }
                            }
                            HStack(spacing: 8) {
                                Text("\(pieza.avisos[i].tipoAviso.nombre) · desde \(fechaLegible(pieza.avisos[i].fecha))")
                                    .font(.caption).foregroundStyle(.secondary)
                                if pieza.avisos[i].detalle == nil {
                                    Button("+ Detalle") { pieza.avisos[i].detalle = "" }
                                        .buttonStyle(.borderless).font(.caption)
                                        .help("Añade una nota a este aviso; al resolverlo pasa al historial con él")
                                }
                            }
                        }
                        Button { quitarAviso(i) } label: { Image(systemName: "checkmark.circle") }
                            .buttonStyle(.borderless)
                            .help("Resuelto: lo quita y lo apunta en las notas")
                    }
                    .destacadoMio(pieza.avisos[i].esMio)
                }
                Button("Añadir aviso…") {
                    avisoNuevoTipo = .pendienteMio; avisoNuevoTexto = ""; avisoNuevoDetalle = ""
                    avisoNuevoAbierto = true
                }
                .popover(isPresented: $avisoNuevoAbierto, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Tipo", selection: $avisoNuevoTipo) {
                            ForEach(TipoAviso.allCases) { t in Label(t.nombre, systemImage: t.icono).tag(t) }
                        }
                        TextField("Aviso", text: $avisoNuevoTexto, prompt: Text("Qué hay que hacer"), axis: .vertical)
                            .lineLimit(1...4)
                        TextField("Detalle", text: $avisoNuevoDetalle, prompt: Text("Detalles (opcional)"), axis: .vertical)
                            .lineLimit(2...8)
                        HStack {
                            Spacer()
                            Button("Cancelar") { avisoNuevoAbierto = false }.keyboardShortcut(.cancelAction)
                            Button("Añadir") {
                                let t = avisoNuevoTexto.trimmingCharacters(in: .whitespacesAndNewlines)
                                let d = avisoNuevoDetalle.trimmingCharacters(in: .whitespacesAndNewlines)
                                pieza.avisos.append(Aviso(tipo: avisoNuevoTipo.rawValue, fecha: hoy(), texto: t,
                                                          detalle: d.isEmpty ? nil : d, mio: true))
                                avisoNuevoAbierto = false
                            }
                            .keyboardShortcut(.defaultAction)
                            .disabled(avisoNuevoTexto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .padding()
                    .frame(width: 380)
                }
            } header: { Text("Avisos") }

            // Justo debajo de Avisos (usuario, 2026-12-30: abajo del todo no se encontraba); «Referencias sin enlazar» lleva aquí
            let refs = estadoReferencias(disco, indd, libro: libro, propio: pieza.sinNumero == true || periodico ? nil : pieza.numero)
            if !refs.lista.isEmpty {
                SeccionReferencias(estado: refs, titulos: titulos, propio: pieza.sinNumero == true || periodico ? nil : pieza.numero, ruta: indd?.ruta)
                    .id("referencias")
            }

            let ps = propuestas(pieza, disco, estadoCorreo)
            if !ps.isEmpty {
                Section("Propuestas") {
                    ForEach(ps) { pr in
                        HStack(alignment: .top) {
                            Image(systemName: "lightbulb.fill").foregroundStyle(.yellow)
                            Text(pr.titulo)
                            Spacer()
                            Button("Aplicar") { pr.aplicar(&pieza) }
                        }
                    }
                }
            }
            Section("Notas") {
                HStack {
                    TextField("", text: $notaNueva, prompt: Text("Nota nueva"), axis: .vertical).labelsHidden()
                        .lineLimit(1...4)
                    Button("Añadir") {
                        let t = notaNueva.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        pieza.notas.append(Nota(fecha: hoy(), texto: t, tipo: "info", mia: true)); notaNueva = ""
                    }
                    .disabled(notaNueva.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ForEach(pieza.notas.indices.filter { !pieza.notas[$0].esHistorial && pieza.notas[$0].fija != true }
                            .sorted { (pieza.notas[$0].esMia ? 1 : 0, $0) > (pieza.notas[$1].esMia ? 1 : 0, $1) }, id: \.self) { i in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fechaLegible(pieza.notas[i].fecha)).font(.caption).foregroundStyle(.secondary)
                            Text(pieza.notas[i].texto).textSelection(.enabled).fontWeight(pieza.notas[i].esMia ? .bold : nil)
                        }
                        Spacer(minLength: 0)
                        Button { pieza.notas[i].fija = true } label: { Image(systemName: "pin") }
                            .buttonStyle(.borderless).help("Fijar arriba, en «Situación»")
                        Button { pieza.notas[i].tipo = "historial" } label: { Image(systemName: "arrow.down.to.line") }
                            .buttonStyle(.borderless).help("Pasar al historial")
                    }
                    .destacadoMio(pieza.notas[i].esMia)
                }
                let hist = pieza.notas.indices.filter { pieza.notas[$0].esHistorial && pieza.notas[$0].fija != true }
                if !hist.isEmpty {
                    DisclosureGroup(isExpanded: $historialAbierto) {
                        ForEach(hist.reversed(), id: \.self) { i in
                            HStack(alignment: .firstTextBaseline) {
                                Text(diaMesDe(pieza.notas[i].fecha)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                Text(pieza.notas[i].texto).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                                Spacer(minLength: 0)
                                Button { pieza.notas[i].tipo = "info" } label: { Image(systemName: "arrow.up.to.line") }
                                    .buttonStyle(.borderless).help("Pasar a las notas de información")
                            }
                        }
                    } label: {
                        Text("Historial (\(hist.count))").foregroundStyle(.secondary)
                    }
                }
            }

            if let e = estadoCorreo, !e.videosPorGuardar.isEmpty {
                Section {
                    ForEach(e.videosPorGuardar, id: \.self) { v in
                        Label(v, systemImage: "film").lineLimit(1).truncationMode(.middle).font(.callout)
                    }
                    Button("Ya están guardados") {
                        pieza.videosGuardados = formatoAtendido.string(from: Date())
                        pieza.notas.append(Nota(fecha: hoy(), texto: "Vídeos recibidos por correo dados por guardados (\(e.videosPorGuardar.count))"))
                    }
                    .controlSize(.small)
                    .help("Si los guardaste con otro nombre. Un vídeo que llegue después volverá a salir")
                } header: {
                    Text("Vídeos recibidos por correo sin guardar (\(e.videosPorGuardar.count))")
                } footer: {
                    Text("Adjuntos o enlaces de Drive del \(e.videosPorGuardarFecha.map(diaMes) ?? "") que no encuentro, por su nombre, en la carpeta de vídeos ni en la del original.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            let sueltos = almacen.sueltos(docID, pieza.id)
            if !sueltos.isEmpty {
                Section {
                    ForEach(sueltos) { h in AvisoSuelto(h: h, docID: docID, pieza: pieza, enDetalle: true) }
                } header: { Text("Correo sin asignar") } footer: {
                    Text("Por el asunto parece de este capítulo; no se asigna solo (ojo con la numeración antigua).")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            if let c = pieza.correo, !(c.asuntos.isEmpty && c.hilos.isEmpty) {
                Section {
                    ListaCorreos(hilos: c.hilos, misCorreos: almacen.contactos.misCorreos,
                                 coordinador: almacen.contactos.miCoordinador ?? [], eventos: estadoCorreo?.eventos ?? [], limite: 3)
                } header: {
                    Text("Correo").help("Hilos: " + c.asuntos.joined(separator: " · "))
                } footer: {
                    Text("Pulsa un correo para verlo; con el botón derecho, «Abrir en Mail».").font(.caption).foregroundStyle(.secondary)
                }
            }

            Section {
                Button { withAnimation { tecnicoAbierto.toggle() } } label: {
                    HStack {
                        Image(systemName: tecnicoAbierto ? "chevron.down" : "chevron.right").foregroundStyle(.secondary).frame(width: 12)
                        Text("Disco, InDesign y carpetas")
                        Spacer()
                        Text(alertas.isEmpty ? "sin novedades" : "\(alertas.count) para mirar (arriba)")
                            .font(.caption).foregroundStyle(alertas.isEmpty ? Color.secondary : Color.orange)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if tecnicoAbierto {
            if let d = disco {
                Section {
                    FilaDisco(titulo: "Word", archivo: d.word, base: carpetaBase,
                              nota: d.wordNuevo ? "más nuevo que el .indd y el último PDF" : nil)
                    FilaDisco(titulo: pieza.seccion == nil ? "InDesign" : "Número", archivo: d.indd, base: carpetaBase,
                              nota: [d.inddPlantilla ? "plantilla vacía" : nil, d.inddAbierto ? "abierto ahora" : nil,
                              d.cambiosSinEnviar ? "cambios sin enviar" : nil]
                                .compactMap { $0 }.joined(separator: " · ").nilSiVacio)
                    if let i = d.indd {
                        Button {
                            abrirDocumentoEnInDesign((carpetaBase as NSString).appendingPathComponent(i.ruta))
                        } label: { Label("Abrir en InDesign", systemImage: "arrow.up.forward.app") }
                        .buttonStyle(.borderless)
                    }
                    FilaDisco(titulo: "Último PDF", archivo: d.pdf, base: carpetaBase, nota: d.pdfVersion)
                    if !d.correcciones.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Correcciones (\(d.correcciones.count)\(d.correccionesNuevas.isEmpty ? "" : ", \(d.correccionesNuevas.count) nuevas"))")
                                .font(.caption).foregroundStyle(.secondary)
                            ForEach(d.correcciones.prefix(10), id: \.self) { a in
                                BotonArchivo(archivo: a, base: carpetaBase, destacado: d.correccionesNuevas.contains(a))
                            }
                        }
                    }
                    if let f = estadoCorreo?.enlacesVideos, !d.videos.isEmpty {
                        Label("Enlaces de los \(d.videos.count) vídeos enviados el \(diaMes(f)) (según tu correo)", systemImage: "film")
                            .font(.callout).foregroundStyle(.green)
                            .help(d.videos.joined(separator: "\n"))
                    } else if !d.videos.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                if let r = estadoCorreo?.enlacesRecibidos {
                                    Text("Vídeos (\(d.videos.count)): enlaces recibidos el \(diaMes(r))").font(.caption).foregroundStyle(.green)
                                } else if let a = estadoCorreo?.videosAvisados {
                                    Text("Vídeos (\(d.videos.count)) avisados para subir el \(diaMes(a)): esperando los enlaces").font(.caption).foregroundStyle(.blue)
                                } else {
                                    Text("Vídeos pendientes de subir (\(d.videos.count))").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Dar por subidos") {
                                    pieza.videosEnviados = formatoAtendido.string(from: Date())
                                    pieza.notas.append(Nota(fecha: hoy(), texto: "Vídeos dados por subidos (\(d.videos.count))"))
                                }
                                .controlSize(.small)
                                .help("Si los enlaces no fueron por correo. Un vídeo nuevo en la carpeta volverá a salir como pendiente")
                            }
                            ForEach(d.videos, id: \.self) { v in
                                Label(v, systemImage: "film").lineLimit(1).truncationMode(.middle).font(.callout)
                            }
                        }
                    }
                } header: { Text("En el disco") }
            }

            if let x = indd { SeccionInDesign(x: x, actual: x.fechaArchivo == disco?.indd?.fecha, marcasRecorridas: disco?.pasos["marcas"] != nil) }

            if let d = disco, !d.pasos.isEmpty || d.indd != nil && !d.inddPlantilla {
                Section("Crear Publicación") {
                    ForEach(pasosCrearPublicacion, id: \.clave) { paso in
                        HStack {
                            Image(systemName: d.pasos[paso.clave] != nil ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(d.pasos[paso.clave] != nil ? Color.green : Color.secondary)
                            Text(paso.nombre)
                            Spacer()
                            if let f = d.pasos[paso.clave] { Text(diaMesHora(f)).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }

            Section("Carpetas") {
                FilaRutas(titulo: "Originales", rutas: pieza.carpetas.originales, base: carpetaBase)
                FilaRutas(titulo: "Correcciones", rutas: pieza.carpetas.correcciones, base: carpetaBase)
                if let k = pieza.seccion {
                    LabeledContent("Sección del número", value: k)
                        .help("Clave que «Llevar al número» puso a esta sección en el .indd del número; el estado del disco y de InDesign sale de allí")
                    FilaRutas(titulo: "Galerada", rutas: pieza.carpetas.indd.map { [$0] } ?? [], base: carpetaBase)
                } else {
                    FilaRutas(titulo: "InDesign", rutas: pieza.carpetas.indd.map { [$0] } ?? [], base: carpetaBase)
                }
                FilaRutas(titulo: "PDFs", rutas: pieza.carpetas.pdfs, base: carpetaBase)
            }

            }
        }
        .formStyle(.grouped)
        }
    }

    /// Fecha de la última nota de cambio de fase (o del cambio a mano).
    var desdeFase: String? {
        if let n = pieza.notas.last(where: { $0.texto.hasPrefix("Fase:") || $0.texto.hasPrefix("Fase confirmada") || $0.texto.hasPrefix("Fase propuesta") }) {
            return fechaLegible(n.fecha)
        }
        return pieza.faseAMano.map { fechaLegible(String($0.prefix(10))) }
    }

    struct Alerta { let texto: String; let icono: String; let color: Color; var destino: String? = nil }

    /// Lo que hay que mirar de las secciones técnicas (plegadas abajo), en una línea cada cosa.
    var alertas: [Alerta] {
        var r: [Alerta] = []
        if let d = disco {
            if d.wordNuevo { r.append(Alerta(texto: "Word más nuevo que el .indd y el último PDF", icono: "doc.badge.clock", color: .orange)) }
            if !d.correccionesNuevas.isEmpty {
                r.append(Alerta(texto: "\(d.correccionesNuevas.count) corrección\(d.correccionesNuevas.count == 1 ? "" : "es") nueva\(d.correccionesNuevas.count == 1 ? "" : "s") en el disco",
                                icono: "pencil.and.list.clipboard", color: .orange))
            }
            if d.cambiosSinEnviar { r.append(Alerta(texto: "El .indd tiene cambios posteriores al último PDF", icono: "paperplane", color: .blue)) }
            if !d.videos.isEmpty, estadoCorreo?.enlacesVideos == nil {
                r.append(Alerta(texto: estadoCorreo?.enlacesRecibidos != nil ? "Enlaces de los vídeos recibidos: ponerlos (\(d.videos.count))"
                                : "Vídeos pendientes de subir (\(d.videos.count))", icono: "film", color: .orange))
            }
        }
        if let x = indd {
            if let e = x.error { r.append(Alerta(texto: "InDesign: \(e)", icono: "exclamationmark.triangle", color: .red)) }
            else {
                if !x.desbordesEnPagina.isEmpty { r.append(Alerta(texto: "Desborda en \(x.desbordesEnPagina.count) sitio\(x.desbordesEnPagina.count == 1 ? "" : "s")", icono: "text.badge.xmark", color: .red)) }
                if let p = x.perdidos, !p.isEmpty { r.append(Alerta(texto: "Vínculos perdidos: \(p.count)", icono: "link.badge.plus", color: .red)) }
                if let m = x.modificados, !m.isEmpty { r.append(Alerta(texto: "Vínculos modificados: \(m.count)", icono: "arrow.triangle.2.circlepath", color: .orange)) }
                if x.totalMarcas > 0, disco?.pasos["marcas"] == nil { r.append(Alerta(texto: "Marcas pendientes: \(x.totalMarcas)", icono: "flag.fill", color: .yellow)) }
                let pend = (x.videos ?? []).filter(\.pendiente)
                if !pend.isEmpty { r.append(Alerta(texto: "Enlaces de vídeo pendientes: " + pend.map(\.video).joined(separator: ", "), icono: "qrcode", color: .red)) }
                if x.sinGuardar == true { r.append(Alerta(texto: "Abierto en InDesign con cambios sin guardar", icono: "pencil.circle", color: .orange)) }
            }
        }
        let refs = estadoReferencias(disco, indd, libro: libro, propio: pieza.sinNumero == true || periodico ? nil : pieza.numero).pendientes
        if !refs.isEmpty { r.append(Alerta(texto: "Referencias sin enlazar: \(refs.count)", icono: "link.badge.plus", color: .orange, destino: "referencias")) }
        return r
    }

    func quitarAviso(_ i: Int) {
        let a = pieza.avisos[i]
        var p = pieza
        p.avisos.remove(at: i)
        if !a.texto.isEmpty {
            let d = (a.detalle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            p.notas.append(Nota(fecha: hoy(), texto: "Resuelto (\(a.tipoAviso.nombre.lowercased())): \(a.texto)" + (d.isEmpty ? "" : " — \(d)")))
        }
        pieza = p
    }
}

struct FilaRutas: View {
    let titulo: String
    let rutas: [String]
    let base: String
    var body: some View {
        if !rutas.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(titulo).font(.caption).foregroundStyle(.secondary)
                ForEach(rutas, id: \.self) { r in
                    let completa = (base as NSString).appendingPathComponent(r)
                    let comodin = r.contains("*")
                    let existe = comodin || FileManager.default.fileExists(atPath: completa)
                    Button {
                        let u = URL(fileURLWithPath: comodin ? (completa as NSString).deletingLastPathComponent : completa)
                        NSWorkspace.shared.activateFileViewerSelecting([u])
                    } label: {
                        Label(r, systemImage: existe ? (comodin ? "doc.on.doc" : "folder") : "questionmark.folder")
                            .lineLimit(1).truncationMode(.middle)
                            .foregroundStyle(existe ? Color.primary : Color.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help(existe ? "Mostrar en el Finder" : "No existe (o el servidor no está montado)")
                }
            }
        }
    }
}

extension String { var nilSiVacio: String? { isEmpty ? nil : self } }

struct FilaDisco: View {
    let titulo: String
    let archivo: ArchivoDisco?
    let base: String
    var nota: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(titulo).font(.caption).foregroundStyle(.secondary)
                if let n = nota { Text("· " + n).font(.caption).foregroundStyle(.orange) }
            }
            if let a = archivo { BotonArchivo(archivo: a, base: base) } else { Text("—").foregroundStyle(.tertiary) }
        }
    }
}

struct BotonArchivo: View {
    let archivo: ArchivoDisco
    let base: String
    var destacado = false
    var body: some View {
        Button {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: (base as NSString).appendingPathComponent(archivo.ruta))])
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(diaMes(archivo.fecha)).monospacedDigit().foregroundStyle(destacado ? Color.orange : Color.secondary)
                Text(archivo.nombre).lineLimit(1).truncationMode(.middle)
            }
            .font(.callout)
        }
        .buttonStyle(.borderless)
        .help(archivo.ruta + "\n" + diaMesHora(archivo.fecha) + "\nMostrar en el Finder")
    }
}

struct CeldaCorreo: View {
    let estado: EstadoCorreo?
    var body: some View {
        if let e = estado {
            if e.sinContestar, let s = e.ultimoSuyo {
                Label(diaMes(s.fecha), systemImage: "envelope.badge.fill").foregroundStyle(.orange)
                    .help("Correo suyo del \(diaMesHora(s.fecha)) sin contestar:\n\(s.asunto)\n\(s.resumen.prefix(160))")
            } else if e.esperando, let m = e.ultimoMio {
                Label("\(e.diasEsperando) d", systemImage: "paperplane").foregroundStyle(.secondary)
                    .help("Le escribiste el \(diaMesHora(m.fecha)); sin respuesta desde entonces")
            } else if e.total > 0 {
                Image(systemName: "checkmark").foregroundStyle(.tertiary).help("Al día")
            }
        }
    }
}

struct ResumenCorreo: View {
    let estado: EstadoCorreo
    var body: some View {
        if estado.sinContestar, let s = estado.ultimoSuyo {
            Label("Correo suyo del \(diaMesHora(s.fecha)) sin contestar", systemImage: "envelope.badge.fill")
                .foregroundStyle(.orange)
        } else if estado.esperando, let m = estado.ultimoMio {
            Label("Le escribiste el \(diaMesHora(m.fecha)): \(estado.diasEsperando) días sin respuesta", systemImage: "paperplane")
                .foregroundStyle(.secondary)
        }
    }
}

/// Una línea en «Situación»: sin contestar, esperando respuesta o al día, con el último correo.
struct LineaCorreo: View {
    let estado: EstadoCorreo?
    var body: some View {
        if let e = estado, e.total > 0 {
            if e.sinContestar, let s = e.ultimoSuyo {
                Label("Sin contestar: \(nombreCorto(s)) el \(diaMesHora(s.fecha))", systemImage: "envelope.badge.fill").foregroundStyle(.orange)
                    .help("\(s.asunto)\n\(s.resumen.prefix(200))")
            } else if e.esperando, let m = e.ultimoMio {
                Label("Le escribiste el \(diaMesHora(m.fecha)): \(e.diasEsperando == 0 ? "hoy" : "\(e.diasEsperando) días") sin respuesta", systemImage: "paperplane")
                    .foregroundStyle(.secondary)
            } else if let s = e.ultimoSuyo {
                Label("Correo al día · último suyo: \(nombreCorto(s)) el \(diaMesHora(s.fecha))", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            }
        }
    }
    func nombreCorto(_ m: MensajeCorreo) -> String {
        let n = m.nombre.isEmpty ? m.de : m.nombre
        return n.split(separator: " ").first.map(String.init) ?? n
    }
}

/// «2026-12-14» → «14-12»
func diaMesDe(_ iso: String) -> String {
    let p = iso.split(separator: "-")
    return p.count == 3 ? "\(p[2])-\(p[1])" : iso
}

/// Hilos con los contactos del trabajo que no están en ningún capítulo.
struct ListaSueltos: View {
    @Environment(Almacen.self) private var almacen
    @Environment(\.openWindow) private var openWindow
    let docID: String
    let piezas: [Pieza]
    let sueltos: [HiloSuelto]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Correos sin asignar").font(.headline).padding(12)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(sueltos) { h in fila(h); Divider() }
                }
                .padding(12)
            }
        }
        .frame(width: 520, height: min(520, CGFloat(90 + sueltos.count * 95)))
    }

    @ViewBuilder func fila(_ h: HiloSuelto) -> some View {
        let m = h.ultimo
        let sugerido = piezaSugerida(m.asunto, piezas)
        VStack(alignment: .leading, spacing: 4) {
            Button {
                almacen.correoAbierto = m
                openWindow(id: "correo")
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(diaMesHora(m.fecha)) · \(m.nombre.isEmpty ? m.de : m.nombre) · \(h.correos) correo\(h.correos == 1 ? "" : "s")")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(m.asunto).lineLimit(1)
                    if !m.resumen.isEmpty { Text(m.resumen).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Ver el correo")
            HStack {
                if let s = sugerido {
                    Button(s.sinNumero != true && (s.titulo.isEmpty || capituloEnAsunto(m.asunto) != nil) ? "Asignar al cap. \(s.numero)" : "Asignar a «\(s.titulo)»") {
                        almacen.asignar(h, a: s.id, en: docID)
                    }
                        .help("Según el asunto. Ojo con la numeración antigua.")
                }
                Menu(sugerido == nil ? "Asignar a…" : "Otro…") {
                    ForEach(piezas) { p in
                        Button(p.sinNumero == true ? p.titulo : "\(p.numero). \(p.titulo.isEmpty ? "—" : p.titulo)") { almacen.asignar(h, a: p.id, en: docID) }
                    }
                }
                .fixedSize()
                let otros = almacen.documentos.filter { $0.id != docID }
                if !otros.isEmpty {
                    Menu("Otro trabajo…") {
                        ForEach(otros, id: \.id) { d in
                            Menu(d.trabajo.nombre) {
                                ForEach(d.trabajo.piezas) { p in
                                    Button(p.sinNumero == true || d.trabajo.tipo == "periodico" ? (p.titulo.isEmpty ? "—" : p.titulo)
                                           : "\(p.numero). \(p.titulo.isEmpty ? "—" : p.titulo)") {
                                        almacen.asignar(h, a: p.id, en: d.id)
                                    }
                                }
                            }
                        }
                    }
                    .fixedSize()
                    .help("El correo es de otra publicación: se asigna allí y deja de salir aquí")
                }
                Spacer()
                Button("Ignorar") { almacen.ignorar(h, en: docID) }
                    .help("No es de ningún capítulo: no volverá a salir")
            }
            .controlSize(.small)
        }
    }
}

/// Iconos de lo leído con InDesign: páginas, desbordes, vínculos, marcas y QR.
struct IconosIndd: View {
    let x: EstadoIndd
    let actual: Bool
    /// «Recorrer marcas» ya hecho en Crear publicación: las que quedan se dejaron a propósito
    var marcasRecorridas = false
    var body: some View {
        HStack(spacing: 4) {
            if x.error != nil {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.red)
            } else {
                if let n = x.paginas { Text("\(n) p.").foregroundStyle(.secondary) }
                if !x.desbordesEnPagina.isEmpty { Image(systemName: "text.badge.xmark").foregroundStyle(.red) }
                else if !x.desbordesFuera.isEmpty { Image(systemName: "text.badge.xmark").foregroundStyle(.tertiary) }
                if (x.perdidos?.count ?? 0) + (x.modificados?.count ?? 0) > 0 { Image(systemName: "link.badge.plus").foregroundStyle(.orange) }
                if x.totalMarcas > 0 { Image(systemName: marcasRecorridas ? "flag" : "flag.fill").foregroundStyle(marcasRecorridas ? Color.secondary : .yellow) }
                if !x.videosPendientes.isEmpty { Image(systemName: "qrcode").foregroundStyle(.red) }
                else if let q = x.qr, !q.isEmpty { Image(systemName: "qrcode").foregroundStyle(.blue) }
                if x.sinGuardar == true { Image(systemName: "pencil.circle").foregroundStyle(.orange) }
            }
        }
        .opacity(actual ? 1 : 0.45)
        .help(resumenIndd(x) + (marcasRecorridas && x.totalMarcas > 0 ? "\n(«Recorrer marcas» ya hecho: estas marcas siguen en el texto)" : "")
              + (actual ? "" : "\n(El .indd ha cambiado desde esta lectura: se vuelve a leer solo al cerrarlo)"))
    }
}

func resumenIndd(_ x: EstadoIndd) -> String {
    if let e = x.error { return "InDesign: \(e)" }
    var l: [String] = []
    if let n = x.paginas { l.append("\(n) páginas (\(x.primera ?? "")–\(x.ultima ?? ""))") }
    let dp = x.desbordesEnPagina, df = x.desbordesFuera
    if !dp.isEmpty { l.append("Desborda: " + dp.map { "pág. \($0.pagina), \($0.caracteres) car." }.joined(separator: "; ")) }
    if !df.isEmpty { l.append("Desbordes fuera de página (no se imprimen): \(df.count)") }
    if let v = x.perdidos, !v.isEmpty { l.append("Vínculos perdidos: \(v.count)") }
    if let v = x.modificados, !v.isEmpty { l.append("Vínculos modificados: \(v.count)") }
    if x.totalMarcas > 0 { l.append("Marcas: " + (x.marcas ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")) }
    if let q = x.qr, !q.isEmpty { l.append("«código QR» en pág. " + q.joined(separator: ", ")) }
    for v in x.videosPendientes { l.append("Vídeo \(v.video): \(v.motivo)") }
    if x.sinGuardar == true { l.append("Abierto con cambios sin guardar") }
    if let f = x.leido { l.append("Leído el \(diaMesHora(f))") }
    return l.joined(separator: "\n")
}

struct SeccionInDesign: View {
    let x: EstadoIndd
    let actual: Bool
    var marcasRecorridas = false
    @State private var errorMostrar: String?
    var body: some View {
        Section {
            if let e = x.error {
                Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            } else {
                if let n = x.paginas {
                    LabeledContent(x.seccion == nil ? "Páginas" : "Páginas en el número", value: "\(n) (\(x.primera ?? "")–\(x.ultima ?? ""))")
                }
                let dp = x.desbordesEnPagina, df = x.desbordesFuera
                if !dp.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Label("Desborda", systemImage: "text.badge.xmark").foregroundStyle(.red)
                        ForEach(Array(dp.enumerated()), id: \.offset) { _, d in
                            HStack(alignment: .firstTextBaseline) {
                                Text("Pág. \(d.pagina): \(d.caracteres) caracteres («\(d.texto)»)").font(.callout).textSelection(.enabled)
                                Spacer()
                                if let id = d.id {
                                    Button("Mostrar en InDesign") {
                                        let ruta = x.ruta
                                        Task {
                                            if let e = await mostrarEnInDesign(ruta: ruta, id: id) { errorMostrar = e }
                                        }
                                    }
                                    .controlSize(.small)
                                    .help("Abre el documento si hace falta, selecciona el marco que desborda y lo encaja en la ventana")
                                }
                            }
                        }
                        if let e = errorMostrar { Text(e).font(.caption).foregroundStyle(.orange) }
                        if dp.contains(where: { $0.id == nil }) {
                            Text("Vuelve a pulsar «Revisar en InDesign» para poder mostrarlos.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Label("Sin desbordes en las páginas", systemImage: "checkmark").foregroundStyle(.secondary)
                }
                if !df.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Label("Fuera de los pliegos o en maestras (no se imprimen): \(df.count)", systemImage: "text.badge.xmark")
                            .foregroundStyle(.secondary)
                        Text(df.map { "«\($0.texto)» (\($0.pagina))" }.joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
                ListaNombres(titulo: "Vínculos perdidos", icono: "link.badge.plus", color: .red, nombres: x.perdidos ?? [])
                ListaNombres(titulo: "Vínculos modificados", icono: "arrow.triangle.2.circlepath", color: .orange, nombres: x.modificados ?? [])
                if x.totalMarcas > 0 {
                    VStack(alignment: .leading, spacing: 3) {
                        if marcasRecorridas {
                            Label("Marcas que siguen en el texto: \(x.totalMarcas)", systemImage: "flag").foregroundStyle(.secondary)
                            Text("«Recorrer marcas» ya está hecho en Crear publicación; si sobran, quítalas allí con «Quitar marca».")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Label("Marcas pendientes: \(x.totalMarcas)", systemImage: "flag.fill").foregroundStyle(.yellow)
                        }
                        ForEach((x.marcas ?? [:]).sorted { $0.key < $1.key }, id: \.key) { k, v in
                            Text("\(k): \(v)").font(.callout)
                        }
                    }
                }
                if let q = x.qr, !q.isEmpty {
                    Label("«código QR» en el texto: pág. " + q.joined(separator: ", "), systemImage: "qrcode").foregroundStyle(.blue)
                }
                if let vs = x.videos, !vs.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        let pend = vs.filter(\.pendiente)
                        Label(pend.isEmpty ? "Enlaces de los vídeos: \(vs.count), todos puestos" : "Enlaces de vídeo pendientes: \(pend.count) de \(vs.count)",
                              systemImage: "qrcode").foregroundStyle(pend.isEmpty ? Color.secondary : .red)
                        ForEach(vs, id: \.video) { v in
                            Text("Vídeo \(v.video) (pág. \(v.pagina)): \(v.motivo)")
                                .font(.callout).foregroundStyle(v.pendiente ? Color.red : .secondary)
                                .help(v.url.isEmpty ? "Sin hipervínculo" : v.url).textSelection(.enabled)
                        }
                    }
                }
                if x.sinGuardar == true {
                    Label("Abierto en InDesign con cambios sin guardar", systemImage: "pencil.circle").foregroundStyle(.orange)
                }
            }
        } header: {
            HStack {
                Text("InDesign")
                Spacer()
                if let f = x.leido {
                    Text("leído el \(diaMesHora(f))\(actual ? "" : " · el .indd ha cambiado")")
                        .font(.caption).foregroundStyle(actual ? Color.secondary : Color.orange)
                }
            }
        }
    }
}

struct ListaNombres: View {
    let titulo: String
    let icono: String
    let color: Color
    let nombres: [String]
    var body: some View {
        if !nombres.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Label("\(titulo): \(nombres.count)", systemImage: icono).foregroundStyle(color)
                ForEach(nombres.prefix(15), id: \.self) { n in Text(n).font(.callout).lineLimit(1).truncationMode(.middle) }
                if nombres.count > 15 { Text("… y \(nombres.count - 15) más").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

/// Pieza que sugiere el asunto: por número de capítulo o por la palabra clave del título («Artículo original»).
func piezaSugerida(_ asunto: String, _ piezas: [Pieza]) -> Pieza? {
    if let n = capituloEnAsunto(asunto), let p = piezas.first(where: { $0.numero == n }) { return p }
    let a = asunto.folding(options: .diacriticInsensitive, locale: Locale(identifier: "es_ES")).uppercased()
    let palabras = Set(a.split(whereSeparator: { !$0.isLetter }).map(String.init))
    return piezas.first { p in
        let k = palabraClave(p.titulo)
        return k.count >= 4 && (palabras.contains(k) || palabras.contains { $0.hasPrefix(String(k.prefix(6))) && k.count >= 6 })
    }
}

/// Lo escrito a mano por el usuario: fondo amarillo suave y la etiqueta «✎ Tú»
struct DestacadoMio: ViewModifier {
    let activo: Bool
    func body(content: Content) -> some View {
        if activo {
            HStack(alignment: .top, spacing: 6) {
                content
                Text("✎ Tú").font(.caption.bold()).foregroundStyle(.orange)
            }
            .padding(6)
            .background(Color.yellow.opacity(0.18), in: RoundedRectangle(cornerRadius: 6))
        } else {
            content
        }
    }
}
extension View {
    func destacadoMio(_ activo: Bool = true) -> some View { modifier(DestacadoMio(activo: activo)) }
}
