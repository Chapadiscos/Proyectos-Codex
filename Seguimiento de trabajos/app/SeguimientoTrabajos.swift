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
    case enMaquetacion = "en_maquetacion"
    case enviado
    case correccionesRecibidas = "correcciones_recibidas"
    case correccionesAplicadas = "correcciones_aplicadas"
    case okAutor = "ok_autor"
    case terminado

    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .sinOriginal: "Sin original"
        case .wordRecibido: "Word recibido"
        case .galerada: "Galerada"
        case .enMaquetacion: "En maquetación"
        case .enviado: "Enviado al autor"
        case .correccionesRecibidas: "Correcciones recibidas"
        case .correccionesAplicadas: "Correcciones aplicadas"
        case .okAutor: "OK autor"
        case .terminado: "Terminado"
        }
    }
    var icono: String {
        switch self {
        case .sinOriginal: "tray"
        case .wordRecibido: "doc.text"
        case .galerada: "doc.richtext"
        case .enMaquetacion: "rectangle.3.group"
        case .enviado: "paperplane"
        case .correccionesRecibidas: "envelope.badge"
        case .correccionesAplicadas: "pencil.and.list.clipboard"
        case .okAutor: "hand.thumbsup"
        case .terminado: "checkmark.seal.fill"
        }
    }
    var color: Color {
        switch self {
        case .sinOriginal: .gray
        case .wordRecibido, .galerada, .enMaquetacion: .blue
        case .enviado: .purple
        case .correccionesRecibidas: .orange
        case .correccionesAplicadas: .teal
        case .okAutor, .terminado: .green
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

struct Correo: Codable, Hashable { var asuntos: [String] = []; var hilos: [Int] = [] }

struct Aviso: Codable, Hashable { var tipo: String; var fecha: String; var texto: String
    var tipoAviso: TipoAviso { TipoAviso(rawValue: tipo) ?? .pendienteMio }
}

struct Nota: Codable, Hashable { var fecha: String; var texto: String }

struct Pieza: Codable, Hashable, Identifiable {
    var id: String
    var numero: Int
    var titulo: String
    var parte: Int?
    var autores: String?
    var fase: String
    var faseConfirmada: Bool?
    var versionEnviada: String?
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
    var partes: [Parte]?
    var piezas: [Pieza]
}

struct Contacto: Codable, Hashable { var nombre: String; var correo: String; var papel: String? }
struct Contactos: Codable { var misCorreos: [String] = []; var trabajos: [String: [Contacto]] = [:] }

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
        if let x = p.parte { c.append(("parte", .num(x))) }
        if let x = p.autores { c.append(("autores", .str(x))) }
        c.append(("fase", .str(p.fase)))
        c.append(("fase_confirmada", .bool(p.confirmada)))
        if let x = p.versionEnviada { c.append(("version_enviada", .str(x))) }
        var k: [(String, JV)] = [("originales", ss(p.carpetas.originales)), ("correcciones", ss(p.carpetas.correcciones))]
        if let x = p.carpetas.indd { k.append(("indd", .str(x))) }
        k.append(("pdfs", ss(p.carpetas.pdfs)))
        if let x = p.carpetas.excluirPdfs { k.append(("excluir_pdfs", ss(x))) }
        c.append(("carpetas", .obj(k)))
        if let x = p.correo { c.append(("correo", .obj([("asuntos", ss(x.asuntos)), ("hilos", .arr(x.hilos.map { .num($0) }))]))) }
        c.append(("avisos", .arr(p.avisos.map { .obj([("tipo", .str($0.tipo)), ("fecha", .str($0.fecha)), ("texto", .str($0.texto))]) })))
        c.append(("notas", .arr(p.notas.map { .obj([("fecha", .str($0.fecha)), ("texto", .str($0.texto))]) })))
        return .obj(c)
    }
    var c: [(String, JV)] = [("nombre", .str(t.nombre)), ("tipo", .str(t.tipo)), ("carpeta", .str(t.carpeta))]
    if let x = t.partes { c.append(("partes", .arr(x.map { .obj([("numero", .num($0.numero)), ("titulo", .str($0.titulo))]) }))) }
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

    init() { cargar() }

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
                documentos[i].trabajo.piezas[j] = nueva
                guardar(i)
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
                }
        }
        .windowToolbarStyle(.unified)
    }
}

struct Principal: View {
    @Environment(Almacen.self) private var almacen
    @State private var trabajoElegido: String?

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
            ToolbarItem {
                Button { almacen.cargar() } label: { Label("Recargar", systemImage: "arrow.clockwise") }
                    .help("Vuelve a leer los archivos de trabajos/")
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

    var body: some View {
        let doc = almacen.documentos[almacen.indice(docID)!]
        let t = doc.trabajo
        VStack(alignment: .leading, spacing: 0) {
            Cabecera(doc: doc, contactos: almacen.contactos.trabajos[doc.id] ?? [])
                .padding(.horizontal, 16).padding(.vertical, 12)
            Divider()
            Table(t.piezas, selection: $elegida) {
                TableColumn("Nº") { p in Text("\(p.numero)").monospacedDigit().foregroundStyle(.secondary) }
                    .width(28)
                TableColumn("Capítulo") { p in
                    Text(p.titulo.isEmpty ? "—" : p.titulo).foregroundStyle(p.titulo.isEmpty ? .secondary : .primary)
                }
                .width(min: 160, ideal: 260)
                TableColumn("Parte") { p in Text(p.parte.map { "\($0)" } ?? "").foregroundStyle(.secondary) }
                    .width(40)
                TableColumn("Fase") { p in
                    if let b = almacen.pieza(docID, p.id) { CeldaFase(pieza: b) }
                }
                .width(min: 230, ideal: 260)
                TableColumn("Enviado") { p in Text(p.versionEnviada ?? "").monospacedDigit() }
                    .width(56)
                TableColumn("Avisos") { p in CeldaAvisos(avisos: p.avisos) }
                    .width(min: 160, ideal: 300)
                TableColumn("Última nota") { p in
                    if let n = p.notas.last {
                        Text("\(fechaLegible(n.fecha).prefix(5))  \(n.texto)").lineLimit(1).foregroundStyle(.secondary)
                            .help(n.texto)
                    }
                }
                .width(min: 120, ideal: 260)
            }
        }
        .navigationTitle(t.nombre)
        .inspector(isPresented: $verDetalle) {
            Group {
                if let e = elegida, let b = almacen.pieza(docID, e) {
                    DetallePieza(pieza: b, carpetaBase: t.carpeta).id(e)
                } else {
                    ContentUnavailableView("Elige un capítulo", systemImage: "sidebar.right")
                }
            }
            .inspectorColumnWidth(min: 300, ideal: 360, max: 520)
        }
        .toolbar {
            ToolbarItem {
                Button { verDetalle.toggle() } label: { Label("Detalle", systemImage: "sidebar.right") }
            }
        }
    }
}

struct Cabecera: View {
    let doc: Documento
    let contactos: [Contacto]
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
                Spacer()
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
    var body: some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(Fase.allCases) { f in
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
        }
    }
}

struct CeldaAvisos: View {
    let avisos: [Aviso]
    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(avisos.enumerated()), id: \.offset) { _, a in
                Label(a.texto, systemImage: a.tipoAviso.icono)
                    .foregroundStyle(a.tipoAviso.color)
                    .lineLimit(1)
                    .help("\(a.tipoAviso.nombre) (\(fechaLegible(a.fecha))): \(a.texto)")
            }
        }
    }
}

struct DetallePieza: View {
    @Environment(Almacen.self) private var almacen
    @Binding var pieza: Pieza
    let carpetaBase: String
    @State private var notaNueva = ""

    var body: some View {
        Form {
            Section {
                TextField("Título", text: $pieza.titulo, prompt: Text("Título del capítulo"))
                TextField("Autores", text: Binding(get: { pieza.autores ?? "" },
                                                   set: { pieza.autores = $0 }), prompt: Text("Sin autores"), axis: .vertical)
                    .lineLimit(1...4)
            } header: { Text("Capítulo \(pieza.numero)").font(.headline) }

            Section("Fase") {
                Picker("Fase", selection: Binding(get: { pieza.faseEnum }, set: { cambiarFase(&pieza, a: $0) })) {
                    ForEach(Fase.allCases) { f in Label(f.nombre, systemImage: f.icono).tag(f) }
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
            }

            Section {
                ForEach(pieza.avisos.indices, id: \.self) { i in
                    HStack(alignment: .top) {
                        Image(systemName: pieza.avisos[i].tipoAviso.icono).foregroundStyle(pieza.avisos[i].tipoAviso.color)
                            .help(pieza.avisos[i].tipoAviso.nombre)
                        VStack(alignment: .leading, spacing: 2) {
                            TextField("", text: $pieza.avisos[i].texto, axis: .vertical).labelsHidden().lineLimit(1...6)
                            Text("\(pieza.avisos[i].tipoAviso.nombre) · desde \(fechaLegible(pieza.avisos[i].fecha))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Button { quitarAviso(i) } label: { Image(systemName: "checkmark.circle") }
                            .buttonStyle(.borderless)
                            .help("Resuelto: lo quita y lo apunta en las notas")
                    }
                }
                Menu("Añadir aviso") {
                    ForEach(TipoAviso.allCases) { t in
                        Button { pieza.avisos.append(Aviso(tipo: t.rawValue, fecha: hoy(), texto: "")) } label: {
                            Label(t.nombre, systemImage: t.icono)
                        }
                    }
                }
                .fixedSize()
            } header: { Text("Avisos") }

            Section("Notas") {
                HStack {
                    TextField("", text: $notaNueva, prompt: Text("Nota nueva"), axis: .vertical).labelsHidden()
                        .lineLimit(1...4)
                    Button("Añadir") {
                        let t = notaNueva.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        pieza.notas.append(Nota(fecha: hoy(), texto: t)); notaNueva = ""
                    }
                    .disabled(notaNueva.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ForEach(Array(pieza.notas.enumerated().reversed()), id: \.offset) { _, n in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fechaLegible(n.fecha)).font(.caption).foregroundStyle(.secondary)
                        Text(n.texto).textSelection(.enabled)
                    }
                }
            }

            Section("Carpetas") {
                FilaRutas(titulo: "Originales", rutas: pieza.carpetas.originales, base: carpetaBase)
                FilaRutas(titulo: "Correcciones", rutas: pieza.carpetas.correcciones, base: carpetaBase)
                FilaRutas(titulo: "InDesign", rutas: pieza.carpetas.indd.map { [$0] } ?? [], base: carpetaBase)
                FilaRutas(titulo: "PDFs", rutas: pieza.carpetas.pdfs, base: carpetaBase)
            }

            if let c = pieza.correo, !(c.asuntos.isEmpty && c.hilos.isEmpty) {
                Section {
                    ListaCorreos(hilos: c.hilos, misCorreos: almacen.contactos.misCorreos)
                } header: {
                    Text("Correo").help("Hilos: " + c.asuntos.joined(separator: " · "))
                } footer: {
                    Text("Pulsa un correo para abrirlo en Mail.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    func quitarAviso(_ i: Int) {
        let a = pieza.avisos[i]
        var p = pieza
        p.avisos.remove(at: i)
        if !a.texto.isEmpty {
            p.notas.append(Nota(fecha: hoy(), texto: "Resuelto (\(a.tipoAviso.nombre.lowercased())): \(a.texto)"))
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
