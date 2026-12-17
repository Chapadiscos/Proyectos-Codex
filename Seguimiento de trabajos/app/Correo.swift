// Correo: lee (solo lectura) el índice de Mail y abre en Mail el correo que se pulse.
// - Índice: ~/Library/Mail/V10/MailData/Envelope Index (SQLite). Necesita Acceso total al disco.
// - Para abrir un correo hace falta su Message-ID, que el índice no guarda: se lee de la cabecera
//   de su archivo .emlx (<cuenta>/<buzón>.mbox/<uuid>/Data/<cifras>/Messages/<ROWID>[.partial].emlx)
//   y se abre message://<Message-ID>. No se modifica nada de Mail.
import SwiftUI
import AppKit
import SQLite3

let carpetaMail = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mail/V10")

struct MensajeCorreo: Identifiable, Hashable {
    let id: Int              // ROWID del índice = nombre del .emlx
    let fecha: Date
    let de: String
    let nombre: String
    let asunto: String
    let resumen: String
    let buzon: String        // URL del buzón (imap://… o local://…)
    let tamano: Int
    let adjuntos: [String]

    var enPapelera: Bool {
        let b = buzon.removingPercentEncoding ?? buzon
        return ["Papelera", "Trash", "Deleted Messages", "Deleted%20Messages"].contains { b.hasSuffix("/" + $0) }
    }
}

enum ErrorCorreo: LocalizedError {
    case sinPermiso, fallo(String)
    var errorDescription: String? {
        switch self {
        case .sinPermiso: "No puedo leer el correo de Mail. Dale «Acceso total al disco» a «Seguimiento de trabajos» en Ajustes del Sistema › Privacidad y seguridad."
        case .fallo(let s): s
        }
    }
}

/// Correos de los hilos (conversation_id) indicados, del más nuevo al más antiguo.
func leerCorreos(hilos: [Int]) throws -> [MensajeCorreo] {
    guard !hilos.isEmpty else { return [] }
    let ruta = carpetaMail.appendingPathComponent("MailData/Envelope Index").path
    guard FileManager.default.isReadableFile(atPath: ruta) else { throw ErrorCorreo.sinPermiso }
    var db: OpaquePointer?
    guard sqlite3_open_v2(ruta, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
        sqlite3_close(db); throw ErrorCorreo.sinPermiso
    }
    defer { sqlite3_close(db) }
    sqlite3_busy_timeout(db, 2000)
    let lista = hilos.map(String.init).joined(separator: ",")
    let sql = """
        SELECT m.ROWID, m.date_sent, ifnull(ad.address,''), ifnull(ad.comment,''), ifnull(s.subject,''),
               ifnull(su.summary,''), ifnull(mb.url,''), m.size,
               ifnull((SELECT group_concat(name, char(1)) FROM attachments WHERE message = m.ROWID), '')
        FROM messages m
        LEFT JOIN subjects s ON s.ROWID = m.subject
        LEFT JOIN addresses ad ON ad.ROWID = m.sender
        LEFT JOIN summaries su ON su.ROWID = m.summary
        LEFT JOIN mailboxes mb ON mb.ROWID = m.mailbox
        WHERE m.conversation_id IN (\(lista)) AND m.deleted = 0
        ORDER BY m.date_sent DESC
        """
    var st: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else {
        let msg = String(cString: sqlite3_errmsg(db))
        if msg.contains("authoriz") || msg.contains("unable to open") { throw ErrorCorreo.sinPermiso }
        throw ErrorCorreo.fallo("Error al leer el índice de Mail: \(msg)")
    }
    defer { sqlite3_finalize(st) }
    func txt(_ i: Int32) -> String { sqlite3_column_text(st, i).map { String(cString: $0) } ?? "" }
    var r: [MensajeCorreo] = []
    var vistos = Set<String>()   // el mismo correo puede estar en Todos y en Enviados/Recibidos
    while sqlite3_step(st) == SQLITE_ROW {
        let m = MensajeCorreo(
            id: Int(sqlite3_column_int64(st, 0)),
            fecha: Date(timeIntervalSince1970: TimeInterval(sqlite3_column_int64(st, 1))),
            de: txt(2), nombre: txt(3), asunto: txt(4),
            resumen: txt(5).trimmingCharacters(in: .whitespacesAndNewlines),
            buzon: txt(6), tamano: Int(sqlite3_column_int64(st, 7)),
            adjuntos: txt(8).split(separator: "\u{1}").map(String.init))
        let clave = "\(Int(m.fecha.timeIntervalSince1970))|\(m.de.lowercased())|\(m.asunto)"
        if vistos.insert(clave).inserted { r.append(m) }
    }
    return r
}

/// Ruta del .emlx de un correo. Primero la calculada desde el buzón; si no, se busca en la cuenta.
func archivoEmlx(_ m: MensajeCorreo) -> URL? {
    let fm = FileManager.default
    let nombres = ["\(m.id).emlx", "\(m.id).partial.emlx"]
    guard let u = URL(string: m.buzon), let cuenta = u.host else { return nil }
    let cuentaURL = carpetaMail.appendingPathComponent(cuenta)
    var buzonURL = cuentaURL
    for c in u.path.split(separator: "/") {
        buzonURL.appendPathComponent((String(c).removingPercentEncoding ?? String(c)) + ".mbox")
    }
    // Data/<cifras de ROWID/1000 al revés>/Messages
    var datos = "Data"
    let miles = m.id / 1000
    if miles > 0 { datos += "/" + String(String(miles).reversed()).map(String.init).joined(separator: "/") }
    datos += "/Messages"
    if let subs = try? fm.contentsOfDirectory(at: buzonURL, includingPropertiesForKeys: nil) {
        for s in subs + [buzonURL] {
            for n in nombres {
                let f = s.appendingPathComponent(datos).appendingPathComponent(n)
                if fm.fileExists(atPath: f.path) { return f }
            }
        }
    }
    // Plan B: recorrer la cuenta
    if let e = fm.enumerator(at: cuentaURL, includingPropertiesForKeys: nil) {
        for case let f as URL in e where nombres.contains(f.lastPathComponent) { return f }
    }
    return nil
}

/// Message-ID de la cabecera de un .emlx (la 1.ª línea es el tamaño; la cabecera acaba en una línea vacía).
func messageID(_ archivo: URL) -> String? {
    guard let h = try? FileHandle(forReadingFrom: archivo) else { return nil }
    defer { try? h.close() }
    let datos = (try? h.read(upToCount: 128 * 1024)) ?? Data()
    let texto = String(data: datos, encoding: .utf8) ?? String(decoding: datos, as: UTF8.self)
    let lineas = texto.components(separatedBy: "\n").dropFirst().map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
    var i = 0
    while i < lineas.count, !lineas[i].isEmpty {
        if lineas[i].lowercased().hasPrefix("message-id:") {
            var valor = String(lineas[i].dropFirst("message-id:".count))
            var j = i + 1
            while j < lineas.count, let p = lineas[j].first, p == " " || p == "\t" { valor += lineas[j]; j += 1 }
            let v = valor.trimmingCharacters(in: .whitespaces)
            return v.trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
        }
        i += 1
    }
    return nil
}

/// Abre el correo en Mail. Devuelve un texto de error si no puede.
func abrirEnMail(_ m: MensajeCorreo) -> String? {
    guard let f = archivoEmlx(m) else {
        return "No encuentro el archivo de ese correo en Mail (puede que no esté descargado)."
    }
    guard let id = messageID(f) else {
        // Sin Message-ID: se abre el archivo tal cual, en una ventana de Mail.
        NSWorkspace.shared.open(f); return nil
    }
    var permitidos = CharacterSet.urlPathAllowed
    permitidos.remove(charactersIn: "<>/?#%+=&")
    let cod = id.addingPercentEncoding(withAllowedCharacters: permitidos) ?? id
    guard let url = URL(string: "message://%3C\(cod)%3E") else { NSWorkspace.shared.open(f); return nil }
    NSWorkspace.shared.open(url)
    return nil
}

// MARK: - Estado del correo de una pieza

struct EstadoCorreo: Hashable {
    var ultimoMio: MensajeCorreo?
    var ultimoSuyo: MensajeCorreo?
    var total = 0
    var atendido: Date?
    /// Fecha de mi correo que manda los enlaces de los vídeos pendientes (posterior a todos ellos)
    var enlacesVideos: Date?
    /// Correos de los demás (del más nuevo al más antiguo)
    var suyos: [MensajeCorreo] = []
    /// Vídeos que han mandado por correo (adjuntos o enlaces de Drive) y aún no están en el disco
    var videosPorGuardar: [String] = []
    /// Mi correo (p. ej. a Macline) avisando de que los vídeos pendientes están listos para subir, y su respuesta
    var videosAvisados: Date?
    var enlacesRecibidos: Date?
    var videosPorGuardarFecha: Date?
    /// Su último correo sin contestar trae correcciones (adjuntos, vídeos o texto largo): fecha y motivo
    var correcciones: (fecha: Date, motivo: String)?
    static func == (a: EstadoCorreo, b: EstadoCorreo) -> Bool {
        a.ultimoMio == b.ultimoMio && a.ultimoSuyo == b.ultimoSuyo && a.total == b.total && a.atendido == b.atendido
            && a.enlacesVideos == b.enlacesVideos && a.suyos == b.suyos && a.videosPorGuardar == b.videosPorGuardar
            && a.videosPorGuardarFecha == b.videosPorGuardarFecha && a.correcciones?.fecha == b.correcciones?.fecha
            && a.videosAvisados == b.videosAvisados && a.enlacesRecibidos == b.enlacesRecibidos
    }
    func hash(into h: inout Hasher) { h.combine(ultimoMio); h.combine(ultimoSuyo); h.combine(total); h.combine(videosPorGuardar) }
    /// Su último correo es posterior al mío (y no lo he marcado como atendido): falta contestar.
    var sinContestar: Bool {
        guard let s = ultimoSuyo else { return false }
        return s.fecha > (ultimoMio?.fecha ?? .distantPast) && s.fecha > (atendido ?? .distantPast)
    }
    /// Mi último correo es posterior al suyo: espero respuesta.
    var esperando: Bool {
        guard let m = ultimoMio else { return false }
        return m.fecha > (ultimoSuyo?.fecha ?? .distantPast)
    }
    var diasEsperando: Int {
        guard esperando, let m = ultimoMio else { return 0 }
        return Calendar.current.dateComponents([.day], from: m.fecha, to: Date()).day ?? 0
    }
}

func estadoCorreo(hilos: [Int], misCorreos: [String], atendido: Date? = nil) throws -> EstadoCorreo {
    let cs = try leerCorreos(hilos: hilos)
    let mios = Set(misCorreos.map { $0.lowercased() })
    var e = EstadoCorreo(total: cs.count, atendido: atendido)
    e.ultimoMio = cs.first { mios.contains($0.de.lowercased()) }
    e.ultimoSuyo = cs.first { !mios.contains($0.de.lowercased()) }
    e.suyos = cs.filter { !mios.contains($0.de.lowercased()) }
    return e
}

/// Lo que escribió el remitente (sin lo citado), del .emlx; con caché (el .emlx ya no cambia)
private var cacheTexto: [Int: (texto: String, html: String)] = [:]
private let candadoTexto = NSLock()
func contenidoPropio(_ m: MensajeCorreo) -> (texto: String, html: String) {
    candadoTexto.lock()
    if let c = cacheTexto[m.id] { candadoTexto.unlock(); return c }
    candadoTexto.unlock()
    guard let f = archivoEmlx(m), let c = leerEmlx(f) else { return (m.resumen, "") }
    var t = c.texto ?? (c.html ?? "").replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
    // Fuera lo citado: desde la primera línea «> …» o «El … escribió:» / «On … wrote:»
    if let r = t.range(of: #"(?m)^(>|El .{0,120}escribió:|On .{0,120}wrote:)"#, options: .regularExpression) {
        t = String(t[..<r.lowerBound])
    }
    let r = (t.trimmingCharacters(in: .whitespacesAndNewlines), c.html ?? "")
    candadoTexto.lock(); cacheTexto[m.id] = r; candadoTexto.unlock()
    return r
}

let extensionesVideo: Set<String> = ["mp4", "avi", "mov", "m4v", "wmv", "mkv", "mpg", "mpeg"]

/// Vídeos que manda un correo: adjuntos y enlaces (Drive) cuyo texto es un nombre de vídeo
func videosDelCorreo(_ m: MensajeCorreo) -> [String] {
    var r = m.adjuntos.filter { extensionesVideo.contains(($0 as NSString).pathExtension.lowercased()) }
    let html = contenidoPropio(m).html
    let re = try! NSRegularExpression(pattern: #"<a\b[^>]*>(.*?)</a>"#, options: [.caseInsensitive, .dotMatchesLineSeparators])
    let ns = html as NSString
    for x in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
        var n = ns.substring(with: x.range(at: 1)).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        n = (CFXMLCreateStringByUnescapingEntities(nil, n as CFString, nil) as String?) ?? n
        n = n.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        if n.hasPrefix("Video ") && n.dropFirst(6).uppercased().hasPrefix("CAP") { n = String(n.dropFirst(6)) }
        if extensionesVideo.contains((n as NSString).pathExtension.lowercased()), !r.contains(n) { r.append(n) }
    }
    return r
}

/// Nombre de vídeo para comparar con el disco: sin extensión, minúsculas, NFC, espacios sencillos, sin espacios
/// antes de un signo y sin el «CAP 14.» del principio (se guardan renumerados: «CAP14.» → «CAP13.»)
func nombreVideo(_ n: String) -> String {
    ((n as NSString).deletingPathExtension as String).precomposedStringWithCanonicalMapping.lowercased()
        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        .replacingOccurrences(of: #" ([.,;:)])"#, with: "$1", options: .regularExpression)
        .replacingOccurrences(of: #"^\s*cap\s*\d+\s*[.\-_]?\s*"#, with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespaces)
}

/// ¿El correo trae correcciones? Adjuntos (no firmas ni invitaciones), vídeos o más de 400 caracteres escritos.
func motivoCorrecciones(_ m: MensajeCorreo) -> String? {
    let adj = m.adjuntos.filter { a in
        let e = (a as NSString).pathExtension.lowercased()
        return !["ics", "vcf", "p7s", "asc"].contains(e) && a.range(of: #"(?i)^(image|imagen|outlook)[-_]?\d*\.(png|jpe?g|gif)$"#, options: .regularExpression) == nil
    }
    let v = videosDelCorreo(m)
    if !v.isEmpty { return "\(v.count) vídeo\(v.count == 1 ? "" : "s")" + (adj.isEmpty ? "" : " y adjuntos") }
    if !adj.isEmpty { return "\(adj.count) adjunto\(adj.count == 1 ? "" : "s")" }
    if contenidoPropio(m).texto.count > 400 { return "texto largo" }
    return nil
}

/// Mi correo habla de los enlaces de los vídeos o de sus QR (solo lo que escribí, sin lo citado)
func hablaDeEnlacesDeVideos(_ m: MensajeCorreo) -> Bool {
    var t = m.asunto + "\n" + m.resumen + "\n" + contenidoPropio(m).texto
    if let r = t.range(of: #"(?m)^(>|El .{0,120}escribió:|On .{0,120}wrote:)"#, options: .regularExpression) {
        t = String(t[..<r.lowerBound])
    }
    let f = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")).lowercased()
    return f.contains("video") && (f.contains("enlace") || f.contains("qr") || f.contains("link") || f.contains("url"))
}

/// Hilos recientes con los contactos del trabajo que no están en ninguna pieza ni ignorados.
/// Devuelve el último correo de cada hilo (para verlo) con su conversation_id.
/// Mis correos de los últimos días que avisan de vídeos listos para subir (asunto con «vídeo»; el texto habla de
/// subir y nombra la carpeta o el trabajo), con la primera respuesta de otro en su hilo (los enlaces).
func avisosSubidaVideos(misCorreos: [String], nombres: [String], dias: Int = 30) throws -> [(aviso: MensajeCorreo, respuesta: MensajeCorreo?)] {
    guard !misCorreos.isEmpty else { return [] }
    let ruta = carpetaMail.appendingPathComponent("MailData/Envelope Index").path
    guard FileManager.default.isReadableFile(atPath: ruta) else { throw ErrorCorreo.sinPermiso }
    var db: OpaquePointer?
    guard sqlite3_open_v2(ruta, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); throw ErrorCorreo.sinPermiso }
    defer { sqlite3_close(db) }
    sqlite3_busy_timeout(db, 2000)
    let lista = misCorreos.map { "'" + $0.lowercased().replacingOccurrences(of: "'", with: "''") + "'" }.joined(separator: ",")
    let desde = Int(Date().timeIntervalSince1970) - dias * 86400
    let sql = """
        SELECT DISTINCT m.conversation_id FROM messages m JOIN subjects s ON s.ROWID = m.subject
        WHERE m.date_sent > \(desde) AND m.deleted = 0 AND m.conversation_id <> 0
          AND (s.subject LIKE '%video%' OR s.subject LIKE '%vídeo%' OR s.subject LIKE '%VÍDEO%')
          AND m.sender IN (SELECT ROWID FROM addresses WHERE lower(address) IN (\(lista)))
        """
    var st: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else {
        throw ErrorCorreo.fallo("Error al buscar avisos de vídeos: \(String(cString: sqlite3_errmsg(db)))")
    }
    var hilos: [Int] = []
    while sqlite3_step(st) == SQLITE_ROW { hilos.append(Int(sqlite3_column_int64(st, 0))) }
    sqlite3_finalize(st)
    let mios = Set(misCorreos.map { $0.lowercased() })
    func plano(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")).lowercased() }
    let claves = nombres.map(plano).filter { !$0.isEmpty }
    var r: [(aviso: MensajeCorreo, respuesta: MensajeCorreo?)] = []
    for h in hilos {
        let cs = try leerCorreos(hilos: [h]).reversed()      // del más antiguo al más nuevo
        for m in cs where mios.contains(m.de.lowercased()) {
            let t = plano(m.asunto + "\n" + contenidoPropio(m).texto)
            guard t.contains("subir"), claves.contains(where: { t.contains($0) }) else { continue }
            r.append((m, cs.first { $0.fecha > m.fecha && !mios.contains($0.de.lowercased()) }))
        }
    }
    return r.sorted { $0.aviso.fecha < $1.aviso.fecha }
}

func hilosSinAsignar(contactos: [String], excluir: Set<Int>, dias: Int = 120) throws -> [(hilo: Int, ultimo: MensajeCorreo, correos: Int)] {
    guard !contactos.isEmpty else { return [] }
    let ruta = carpetaMail.appendingPathComponent("MailData/Envelope Index").path
    guard FileManager.default.isReadableFile(atPath: ruta) else { throw ErrorCorreo.sinPermiso }
    var db: OpaquePointer?
    guard sqlite3_open_v2(ruta, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); throw ErrorCorreo.sinPermiso }
    defer { sqlite3_close(db) }
    sqlite3_busy_timeout(db, 2000)
    let lista = contactos.map { "'" + $0.lowercased().replacingOccurrences(of: "'", with: "''") + "'" }.joined(separator: ",")
    let desde = Int(Date().timeIntervalSince1970) - dias * 86400
    let sql = """
        SELECT m.conversation_id, count(*) FROM messages m
        WHERE m.date_sent > \(desde) AND m.deleted = 0 AND m.conversation_id <> 0 AND (
          m.sender IN (SELECT ROWID FROM addresses WHERE lower(address) IN (\(lista)))
          OR m.ROWID IN (SELECT r.message FROM recipients r JOIN addresses a ON a.ROWID = r.address
                         WHERE lower(a.address) IN (\(lista))))
        GROUP BY m.conversation_id
        """
    var st: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else {
        throw ErrorCorreo.fallo("Error al buscar hilos: \(String(cString: sqlite3_errmsg(db)))")
    }
    var hilos: [(Int, Int)] = []
    while sqlite3_step(st) == SQLITE_ROW {
        let h = Int(sqlite3_column_int64(st, 0))
        if !excluir.contains(h) { hilos.append((h, Int(sqlite3_column_int64(st, 1)))) }
    }
    sqlite3_finalize(st)
    var r: [(hilo: Int, ultimo: MensajeCorreo, correos: Int)] = []
    for (h, n) in hilos {
        if let u = try leerCorreos(hilos: [h]).first { r.append((h, u, n)) }
    }
    return r.sorted { $0.ultimo.fecha > $1.ultimo.fecha }
}

/// «CAPÍTULO 3 - Cambios», «capitulo 16.», «Modificaciones CAP 11» → número que dice el asunto
func capituloEnAsunto(_ asunto: String) -> Int? {
    guard let r = asunto.range(of: #"(?i)\bcap(?:[íi]tulo|irulo)?\.?\s*(\d{1,2})(?!\d)"#, options: .regularExpression) else { return nil }
    return Int(asunto[r].filter(\.isNumber))
}

struct HiloSuelto: Identifiable, Hashable {
    let hilo: Int
    let ultimo: MensajeCorreo
    let correos: Int
    var id: Int { hilo }
}

let formatoAtendido: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"; return f }()

// MARK: - Vista

struct ListaCorreos: View {
    @Environment(Almacen.self) private var almacen
    @Environment(\.openWindow) private var openWindow
    let hilos: [Int]
    let misCorreos: [String]
    var coordinador: [String] = []
    @State private var correos: [MensajeCorreo]?
    @State private var error: String?
    @State private var errorAbrir: String?
    @State private var abriendo: Int?

    var body: some View {
        Group {
            if let e = error {
                VStack(alignment: .leading, spacing: 6) {
                    Label(e, systemImage: "lock.fill").foregroundStyle(.orange)
                    Button("Abrir Privacidad y seguridad") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                    }
                }
            } else if let cs = correos {
                if cs.isEmpty {
                    Text("Ningún correo en los hilos asignados.").foregroundStyle(.secondary)
                }
                ForEach(cs) { c in fila(c) }
                if let e = errorAbrir { Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.caption) }
            } else {
                HStack { ProgressView().controlSize(.small); Text("Leyendo el correo…").foregroundStyle(.secondary) }
            }
        }
        .task(id: hilos) { await cargar() }
    }

    func cargar() async {
        let h = hilos
        let r = await Task.detached { () -> Result<[MensajeCorreo], Error> in
            Result { try leerCorreos(hilos: h) }
        }.value
        switch r {
        case .success(let cs): correos = cs; error = nil
        case .failure(let e): error = e.localizedDescription
        }
    }

    func esMio(_ c: MensajeCorreo) -> Bool { misCorreos.contains { $0.caseInsensitiveCompare(c.de) == .orderedSame } }
    func esCoordinador(_ c: MensajeCorreo) -> Bool { coordinador.contains { $0.caseInsensitiveCompare(c.de) == .orderedSame } }

    @ViewBuilder func fila(_ c: MensajeCorreo) -> some View {
        let mio = esMio(c)
        let coord = !mio && esCoordinador(c)
        Button {
            almacen.correoAbierto = c
            openWindow(id: "correo")
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: mio ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                    .foregroundStyle(mio ? Color.purple : (coord ? Color.blue : Color.orange))
                    .help(mio ? "Enviado por ti" : (coord ? "De tu coordinador" : "Recibido"))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(fechaHora(c.fecha))
                        Text("·")
                        Text(mio ? "Tú" : (c.nombre.isEmpty ? c.de : c.nombre)).lineLimit(1)
                        if coord { Text("· Coordinador").foregroundStyle(.blue) }
                        if c.enPapelera { Text("· Papelera").foregroundStyle(.red.opacity(0.8)) }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    Text(c.asunto).lineLimit(1)
                    if !c.resumen.isEmpty {
                        Text(c.resumen).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                    }
                    if !c.adjuntos.isEmpty {
                        Label(c.adjuntos.joined(separator: ", "), systemImage: "paperclip")
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                    } else if c.tamano > 2_000_000 {
                        Label("Adjunto de unos \(Int((Double(c.tamano) / 1.35 / 1_048_576).rounded())) MB", systemImage: "paperclip")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if abriendo == c.id { ProgressView().controlSize(.mini) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(almacen.correoAbierto?.id == c.id ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .help("Ver el correo")
        .contextMenu {
            Button("Abrir en Mail") {
                abriendo = c.id; errorAbrir = nil
                Task.detached {
                    let e = abrirEnMail(c)
                    await MainActor.run { errorAbrir = e; abriendo = nil }
                }
            }
        }
    }

    func fechaHora(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "dd-MM-yy HH:mm"; return f.string(from: d)
    }
}
