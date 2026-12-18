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
    /// Historial: los correos de la pieza clasificados, del más antiguo al más nuevo
    var eventos: [EventoCorreo] = []
    static func == (a: EstadoCorreo, b: EstadoCorreo) -> Bool {
        a.ultimoMio == b.ultimoMio && a.ultimoSuyo == b.ultimoSuyo && a.total == b.total && a.atendido == b.atendido
            && a.enlacesVideos == b.enlacesVideos && a.suyos == b.suyos && a.videosPorGuardar == b.videosPorGuardar
            && a.videosPorGuardarFecha == b.videosPorGuardarFecha && a.eventos == b.eventos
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
    e.eventos = historial(cs, misCorreos: misCorreos)
    return e
}

/// Lo que escribió el remitente (sin lo citado), del .emlx: texto, HTML (cortado donde empieza la cita) y
/// nombres de adjuntos (los del .emlx más los enlaces de Drive o de «adjunto grande» de Gmail). Con caché.
struct ContenidoCorreo { var texto: String; var html: String; var adjuntos: [String] }
private var cacheTexto: [Int: ContenidoCorreo] = [:]
private let candadoTexto = NSLock()
func contenidoPropio(_ m: MensajeCorreo) -> ContenidoCorreo {
    candadoTexto.lock()
    if let c = cacheTexto[m.id] { candadoTexto.unlock(); return c }
    candadoTexto.unlock()
    guard let f = archivoEmlx(m), let c = leerEmlx(f) else { return ContenidoCorreo(texto: m.resumen, html: "", adjuntos: m.adjuntos) }
    var html = c.html ?? ""
    // Fuera la cita: Gmail, Apple Mail, Outlook
    for marca in [#"<div[^>]*class="[^"]*gmail_quote"#, #"<blockquote"#, #"<div[^>]*id="(appendonsend|divRplyFwdMsg)""#, #"<hr[^>]*id="stopSpelling""#] {
        if let r = html.range(of: marca, options: [.regularExpression, .caseInsensitive]) { html = String(html[..<r.lowerBound]) }
    }
    var t = c.texto ?? html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        .replacingOccurrences(of: "&nbsp;", with: " ")
    // Fuera lo citado: desde la primera línea «> …» o «El … escribió:» / «On … wrote:» (puede ocupar dos líneas)
    if let r = t.range(of: #"(?m)^(>|El [^\n]{0,200}(\n[^\n]{0,200})?escribió:|On [^\n]{0,200}(\n[^\n]{0,200})?wrote:)"#, options: .regularExpression) {
        t = String(t[..<r.lowerBound])
    }
    var adj = m.adjuntos
    for a in c.adjuntos where !adj.contains(a) { adj.append(a) }
    // Enlaces cuyo texto es un nombre de archivo (Drive, adjuntos grandes de Gmail)
    let re = try! NSRegularExpression(pattern: #"<a\b[^>]*>(.*?)</a>"#, options: [.caseInsensitive, .dotMatchesLineSeparators])
    let ns = html as NSString
    for x in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
        var n = ns.substring(with: x.range(at: 1)).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        n = (CFXMLCreateStringByUnescapingEntities(nil, n as CFString, nil) as String?) ?? n
        n = n.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        if n.hasPrefix("Video ") && n.dropFirst(6).uppercased().hasPrefix("CAP") { n = String(n.dropFirst(6)) }
        let e = (n as NSString).pathExtension.lowercased()
        if !e.isEmpty, e.count <= 4, n.count < 200, !n.contains("/"), !n.lowercased().hasPrefix("http"), !adj.contains(n) { adj.append(n) }
    }
    let r = ContenidoCorreo(texto: t.trimmingCharacters(in: .whitespacesAndNewlines), html: html, adjuntos: adj)
    candadoTexto.lock(); cacheTexto[m.id] = r; candadoTexto.unlock()
    return r
}

let extensionesVideo: Set<String> = ["mp4", "avi", "mov", "m4v", "wmv", "mkv", "mpg", "mpeg"]

/// Vídeos que manda un correo: adjuntos y enlaces (Drive) cuyo texto es un nombre de vídeo (sin lo citado)
func videosDelCorreo(_ m: MensajeCorreo) -> [String] {
    contenidoPropio(m).adjuntos.filter { extensionesVideo.contains(($0 as NSString).pathExtension.lowercased()) }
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

// MARK: - Historial: qué significa cada correo

enum TipoEvento: String {
    case version, correcciones, ok, videos, enlaces, avisoVideos, pregunta, mensaje
    var icono: String {
        switch self {
        case .version: "doc.richtext"
        case .correcciones: "pencil.and.list.clipboard"
        case .ok: "checkmark.seal.fill"
        case .videos: "film"
        case .enlaces: "link"
        case .avisoVideos: "film.stack"
        case .pregunta: "questionmark.bubble"
        case .mensaje: "envelope"
        }
    }
}

struct EventoCorreo: Hashable {
    let correo: MensajeCorreo
    let mio: Bool
    let tipo: TipoEvento
    /// «Enviado V3», «Correcciones: 2 adjuntos», «OK»…
    let texto: String
    var version: String?
    var fecha: Date { correo.fecha }
    /// Lo suyo pide cambios (correcciones, o vídeos con correcciones)
    var pideCambios: Bool { !mio && (tipo == .correcciones || tipo == .videos && texto.hasSuffix("correcciones")) }
}

/// Lo que el correo hace con la fase de una pieza. Solo cuentan mi último envío de PDF y lo que el autor contestó
/// después (no el coordinador), si es de los últimos 30 días y no está ya apuntado en las notas («correo del dd-mm-aa hh:mm»):
/// - Mi PDF (sin respuesta con cambios después): versión nueva → «Enviado al autor» (la primera) o «Correcciones enviadas».
/// - Su última respuesta tras mi PDF: OK → «OK Autores»; correcciones → «Correcciones recibidas» (desde Enviado / Correcciones enviadas).
func cambiosPorCorreo(_ p: Pieza, _ eventos: [EventoCorreo], coordinador: [String], ahora: Date = Date())
    -> [(fase: Fase, version: String?, nota: String)] {
    var fase = p.faseEnum
    var r: [(fase: Fase, version: String?, nota: String)] = []
    let desde = ahora.addingTimeInterval(-30 * 86400)
    func marca(_ e: EventoCorreo) -> String { "correo del \(diaMesHora(e.fecha))" }
    // Lo anterior a un cambio de fase a mano ya no cuenta: manda lo manual
    let mano = p.faseAMano.flatMap { formatoAtendido.date(from: $0) } ?? .distantPast
    func nuevo(_ e: EventoCorreo) -> Bool { e.fecha > max(desde, mano) && !p.notas.contains { $0.texto.contains(marca(e)) } }
    func pasar(_ f: Fase, _ v: String?, _ e: EventoCorreo) {
        let quien = e.mio ? "mío" : "de " + (e.correo.nombre.isEmpty ? e.correo.de : e.correo.nombre)
        r.append((f, v, "Fase: \(fase.nombre) → \(f.nombre) (automático: \(marca(e)) \(quien), \(e.texto))"))
        fase = f
    }
    let orden = eventos.sorted { $0.fecha < $1.fecha }
    guard let envio = orden.last(where: { $0.mio && $0.tipo == .version }) else { return [] }
    let respuesta = orden.last { e in
        !e.mio && e.fecha > envio.fecha && (e.tipo == .ok || e.pideCambios)
            && !coordinador.contains(where: { $0.caseInsensitiveCompare(e.correo.de) == .orderedSame })
    }
    if let a = respuesta {
        if nuevo(a), fase == .enviado || fase == .correccionesEnviadas {
            pasar(a.tipo == .ok ? .okAutor : .correccionesRecibidas, nil, a)
        }
        return r
    }
    guard nuevo(envio), ![.okAutor, .terminado, .sinOriginal, .wordRecibido].contains(fase) else { return r }
    let ver = p.versionEnviada
    let pdf = contenidoPropio(envio.correo).adjuntos.contains { $0.lowercased().hasSuffix(".pdf") }
    if let v = envio.version ?? (ver == nil && pdf ? "V1" : nil) {
        if numeroVersion(v) > numeroVersion(ver) { pasar(ver == nil && numeroVersion(v) <= 1 ? .enviado : .correccionesEnviadas, v, envio) }
    } else if [.galerada, .maquetadoEsperando, .enMaquetacion, .correccionesRecibidas, .correccionesAplicadas].contains(fase) {
        pasar(ver == nil ? .enviado : .correccionesEnviadas, nil, envio)
    }
    return r
}

private func plano(_ s: String) -> String {
    s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")).lowercased()
}

/// Qué es un correo, por reglas (sin mandar nada fuera): mi PDF = versión enviada; lo suyo = correcciones
/// (adjuntos, vídeos, texto largo o con «cambiar / corregir / sustituir…»), OK (corto y de acuerdo), pregunta o mensaje.
/// `enviado`: ya les había mandado alguna versión (si no, sus adjuntos son el material de partida).
func clasificar(_ m: MensajeCorreo, mio: Bool, enviado: Bool = true) -> EventoCorreo {
    let c = contenidoPropio(m)
    // Sin enlaces (su «?» no es una pregunta)
    let texto = c.texto.replacingOccurrences(of: #"https?://\S+"#, with: "", options: .regularExpression)
    let t = plano(m.asunto + "\n" + texto)
    let cuerpo = plano(texto)      // el asunto se repite en todo el hilo: las pistas, solo en lo escrito
    let adj = c.adjuntos.filter { a in
        let e = (a as NSString).pathExtension.lowercased()
        return !["ics", "vcf", "p7s", "asc"].contains(e) && a.range(of: #"(?i)^(image|imagen|outlook)[-_]?\d*\.(png|jpe?g|gif)$"#, options: .regularExpression) == nil
    }
    if mio {
        let pdfs = adj.filter { ($0 as NSString).pathExtension.lowercased() == "pdf" }
        let v = pdfs.compactMap(versionEn).max { numeroVersion($0) < numeroVersion($1) }
        let hablaPDF = t.contains("archivo adjunto disponible hasta") || t.range(of: #"\b(envi[oó]|adjunt[oa]|te paso|os paso|vuelvo a enviar|reenv[ií]o)\b[^.\n]{0,40}\bpdf\b"#, options: .regularExpression) != nil
            || t.range(of: #"\bpdf\b[^.\n]{0,60}\b(maquetaci|correcci|modificaci|remaquet|revisi)"#, options: .regularExpression) != nil
        if !pdfs.isEmpty || hablaPDF {
            return EventoCorreo(correo: m, mio: true, tipo: .version, texto: "Enviado PDF" + (v.map { " " + $0 } ?? ""), version: v)
        }
        if t.contains("video") && t.contains("subir") { return EventoCorreo(correo: m, mio: true, tipo: .avisoVideos, texto: "Vídeos listos para subir") }
        if hablaDeEnlacesDeVideos(m) { return EventoCorreo(correo: m, mio: true, tipo: .enlaces, texto: "Enlaces de los vídeos") }
        return EventoCorreo(correo: m, mio: true, tipo: t.contains("?") ? .pregunta : .mensaje, texto: t.contains("?") ? "Pregunta" : "Mensaje")
    }
    let videos = adj.filter { extensionesVideo.contains(($0 as NSString).pathExtension.lowercased()) }
    let docs = adj.filter { !extensionesVideo.contains(($0 as NSString).pathExtension.lowercased()) }
    let pistas = ["cambi", "correg", "correcc", "sustitu", "anadi", "anad", "quitar", "quitamos", "quita ", "elimin", "falta", "error", "fallo",
                  "modific", "en vez de", "en lugar de", "habria que", "hay que", "debe ", "deberia", "esta mal", "peticion", "pedirte", "te pido", "podrias"]
    let pide = pistas.contains { cuerpo.contains($0) }
    if !videos.isEmpty {
        let extra = pide || texto.count > 400 ? " y correcciones" : ""
        return EventoCorreo(correo: m, mio: false, tipo: .videos, texto: "\(videos.count) vídeo\(videos.count == 1 ? "" : "s")" + extra)
    }
    if !docs.isEmpty {
        return enviado ? EventoCorreo(correo: m, mio: false, tipo: .correcciones, texto: "Correcciones: \(docs.count) adjunto\(docs.count == 1 ? "" : "s")")
                       : EventoCorreo(correo: m, mio: false, tipo: .mensaje, texto: "Material: \(docs.count) adjunto\(docs.count == 1 ? "" : "s")")
    }
    let reserva = ["pero", "a primera vista", "lo miraremos", "lo revisaremos", "lo miramos", "revisaremos", "con calma", "casi"]
    let acuerdo = cuerpo.range(of: #"\b(ok|okey|vale|conforme|confirmad[oa]|visto bueno|todo (esta )?(bien|correcto|perfecto)|(lo vemos|esta|queda) (muy )?(bien|perfecto|correcto)|perfect[oa]|adelante|aprobad[oa]|de acuerdo|me parece (bien|perfecto|genial))\b"#,
                          options: .regularExpression) != nil
    if acuerdo && !pide && texto.count <= 600 && !reserva.contains(where: { cuerpo.contains($0) }) {
        return EventoCorreo(correo: m, mio: false, tipo: .ok, texto: "OK")
    }
    if pide || texto.count > 400 { return EventoCorreo(correo: m, mio: false, tipo: .correcciones, texto: "Correcciones en el texto") }
    if texto.contains("?") { return EventoCorreo(correo: m, mio: false, tipo: .pregunta, texto: "Pregunta") }
    return EventoCorreo(correo: m, mio: false, tipo: .mensaje, texto: "Mensaje")
}

/// Historial de una pieza: sus correos del más antiguo al más nuevo, clasificados (sabiendo si ya se había enviado algo).
func historial(_ cs: [MensajeCorreo], misCorreos: [String]) -> [EventoCorreo] {
    let mios = Set(misCorreos.map { $0.lowercased() })
    var enviado = false
    var r: [EventoCorreo] = []
    for m in cs.sorted(by: { $0.fecha < $1.fecha }) {
        let e = clasificar(m, mio: mios.contains(m.de.lowercased()), enviado: enviado)
        if e.tipo == .version { enviado = true }
        r.append(e)
    }
    return r
}

/// Mi correo habla de los enlaces de los vídeos o de sus QR (solo lo que escribí, sin lo citado)
func hablaDeEnlacesDeVideos(_ m: MensajeCorreo) -> Bool {
    var t = m.asunto + "\n" + contenidoPropio(m).texto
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
    /// Qué significa cada correo (del estado de la pieza)
    var eventos: [EventoCorreo] = []
    /// Cuántos enseñar (los más nuevos); el resto, con «Ver los N correos»
    var limite: Int? = nil
    @State private var todos = false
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
                ForEach(todos || limite == nil ? cs : Array(cs.prefix(limite!))) { c in fila(c) }
                if let l = limite, cs.count > l {
                    Button(todos ? "Ver solo los \(l) últimos" : "Ver los \(cs.count) correos") { withAnimation { todos.toggle() } }
                        .buttonStyle(.borderless).font(.callout)
                }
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
                    if let e = eventos.first(where: { $0.correo.id == c.id }), e.tipo != .mensaje || e.texto != "Mensaje" {
                        Label(e.texto, systemImage: e.tipo.icono)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(e.tipo == .ok ? Color.green : e.pideCambios ? Color.orange : e.tipo == .version ? Color.purple : Color.secondary)
                    }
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
