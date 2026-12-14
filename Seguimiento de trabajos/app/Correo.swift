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

// MARK: - Vista

struct ListaCorreos: View {
    let hilos: [Int]
    let misCorreos: [String]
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

    @ViewBuilder func fila(_ c: MensajeCorreo) -> some View {
        let mio = esMio(c)
        Button {
            abriendo = c.id; errorAbrir = nil
            Task.detached {
                let e = abrirEnMail(c)
                await MainActor.run { errorAbrir = e; abriendo = nil }
            }
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: mio ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                    .foregroundStyle(mio ? Color.purple : Color.orange)
                    .help(mio ? "Enviado por ti" : "Recibido")
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(fechaHora(c.fecha))
                        Text("·")
                        Text(mio ? "Tú" : (c.nombre.isEmpty ? c.de : c.nombre)).lineLimit(1)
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
        .help("Abrir en Mail")
    }

    func fechaHora(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "dd-MM-yy HH:mm"; return f.string(from: d)
    }
}
