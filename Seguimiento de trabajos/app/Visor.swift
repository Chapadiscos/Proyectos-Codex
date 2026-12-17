// Visor de correo dentro de la app: lee el .emlx de Mail (MIME) y lo muestra en la ventana «Correo»,
// sin cambiar a Mail. Solo lectura. El contenido remoto (imágenes de internet) se bloquea, como en Mail.
import SwiftUI
import AppKit
import WebKit

struct CorreoCompleto {
    var de = "", para = "", cc = "", asunto = "", fecha = ""
    var html: String?
    var texto: String?
    var adjuntos: [String] = []
}

// MARK: - MIME

private func encoding(_ charset: String?) -> String.Encoding {
    guard let c = charset?.trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")), !c.isEmpty else { return .utf8 }
    let cf = CFStringConvertIANACharSetNameToEncoding(c as CFString)
    if cf == kCFStringEncodingInvalidId { return .utf8 }
    return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
}

private func cadena(_ d: Data, _ charset: String?) -> String {
    String(data: d, encoding: encoding(charset)) ?? String(data: d, encoding: .utf8)
        ?? String(data: d, encoding: .isoLatin1) ?? ""
}

/// «=?UTF-8?Q?CAP=C3=8DTULO?=» → «CAPÍTULO»
func decodificarCabecera(_ s: String) -> String {
    let re = try! NSRegularExpression(pattern: #"=\?([^?]+)\?([bBqQ])\?([^?]*)\?="#)
    // Entre dos palabras codificadas seguidas, el espacio no cuenta
    let junto = s.replacingOccurrences(of: #"(\?=)\s+(=\?)"#, with: "$1$2", options: .regularExpression)
    let ns = junto as NSString
    var r = "", ultimo = 0
    for m in re.matches(in: junto, range: NSRange(location: 0, length: ns.length)) {
        r += ns.substring(with: NSRange(location: ultimo, length: m.range.location - ultimo))
        let cs = ns.substring(with: m.range(at: 1)), tipo = ns.substring(with: m.range(at: 2)).lowercased()
        let txt = ns.substring(with: m.range(at: 3))
        let datos: Data
        if tipo == "b" {
            datos = Data(base64Encoded: txt, options: .ignoreUnknownCharacters) ?? Data()
        } else {
            datos = quotedPrintable(Data(txt.replacingOccurrences(of: "_", with: " ").utf8))
        }
        r += cadena(datos, cs.split(separator: "*").first.map(String.init))
        ultimo = m.range.location + m.range.length
    }
    r += ns.substring(from: ultimo)
    return r
}

func quotedPrintable(_ d: Data) -> Data {
    var r = Data(); r.reserveCapacity(d.count)
    let b = [UInt8](d); var i = 0
    func hex(_ c: UInt8) -> UInt8? {
        switch c { case 48...57: c - 48; case 65...70: c - 55; case 97...102: c - 87; default: nil }
    }
    while i < b.count {
        if b[i] == 61 { // «=»
            if i + 1 < b.count, b[i + 1] == 10 { i += 2; continue }
            if i + 2 < b.count, b[i + 1] == 13, b[i + 2] == 10 { i += 3; continue }
            if i + 2 < b.count, let h = hex(b[i + 1]), let l = hex(b[i + 2]) { r.append(h << 4 | l); i += 3; continue }
        }
        r.append(b[i]); i += 1
    }
    return r
}

/// Cabeceras (claves en minúscula, líneas plegadas unidas) y cuerpo.
private func separar(_ d: Data) -> ([String: String], Data) {
    let b = [UInt8](d)
    var fin = b.count, inicioCuerpo = b.count
    // Parte sin cabeceras: empieza directamente con la línea vacía
    if b.first == 10 { return ([:], Data(b.dropFirst())) }
    if b.count > 1, b[0] == 13, b[1] == 10 { return ([:], Data(b.dropFirst(2))) }
    var i = 0
    while i < b.count {
        if b[i] == 10 {
            if i + 1 < b.count, b[i + 1] == 10 { fin = i; inicioCuerpo = i + 2; break }
            if i + 2 < b.count, b[i + 1] == 13, b[i + 2] == 10 { fin = i; inicioCuerpo = i + 3; break }
        }
        i += 1
    }
    let texto = cadena(Data(b[0..<fin]), "utf-8").replacingOccurrences(of: "\r", with: "")
    var cab: [String: String] = [:]
    var actual: String?
    for l in texto.components(separatedBy: "\n") {
        if let p = l.first, p == " " || p == "\t", let k = actual {
            cab[k, default: ""] += " " + l.trimmingCharacters(in: .whitespaces)
        } else if let dos = l.firstIndex(of: ":") {
            let k = l[..<dos].lowercased().trimmingCharacters(in: .whitespaces)
            if cab[k] == nil { cab[k] = String(l[l.index(after: dos)...]).trimmingCharacters(in: .whitespaces); actual = k } else { actual = nil }
        }
    }
    return (cab, inicioCuerpo < b.count ? Data(b[inicioCuerpo...]) : Data())
}

/// «text/html; charset="utf-8"» → («text/html», [charset: utf-8])
private func valorYParametros(_ v: String?) -> (String, [String: String]) {
    guard let v else { return ("text/plain", [:]) }
    var partes: [String] = [], actual = "", comillas = false
    for c in v {
        if c == "\"" { comillas.toggle() }
        if c == ";" && !comillas { partes.append(actual); actual = "" } else { actual.append(c) }
    }
    partes.append(actual)
    var ps: [String: String] = [:]
    for p in partes.dropFirst() {
        guard let ig = p.firstIndex(of: "=") else { continue }
        let k = p[..<ig].trimmingCharacters(in: .whitespaces).lowercased()
        let val = p[p.index(after: ig)...].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        ps[k] = val
    }
    return (partes[0].trimmingCharacters(in: .whitespaces).lowercased(), ps)
}

private func nombreAdjunto(_ cab: [String: String]) -> String? {
    let (_, disp) = valorYParametros(cab["content-disposition"])
    let (_, tipo) = valorYParametros(cab["content-type"])
    if let f = disp["filename*"] ?? tipo["name*"] {   // RFC 2231: utf-8''Nombre%20con%20espacios
        let s = f.components(separatedBy: "''").last ?? f
        return s.removingPercentEncoding ?? s
    }
    // RFC 2231 troceado: filename*0*, filename*1*… (o name*0…), ordenado por número (*10 va tras *2).
    // Los trozos con «*» final van en %XX; Outlook mete además «=?UTF-8?Q?…?=» dentro de los trozos sin «*».
    for (ps, base) in [(disp, "filename*"), (tipo, "name*")] {
        let trozos = ps.keys.compactMap { k -> (Int, String)? in
            guard k.hasPrefix(base) else { return nil }
            let resto = k.dropFirst(base.count)
            guard let n = Int(resto.hasSuffix("*") ? resto.dropLast() : resto) else { return nil }
            return (n, k)
        }.sorted { $0.0 < $1.0 }
        guard !trozos.isEmpty else { continue }
        var s = ""
        for (i, (_, k)) in trozos.enumerated() {
            var v = ps[k]!
            if k.hasSuffix("*") {
                if i == 0, let r = v.range(of: "''") { v = String(v[r.upperBound...]) }
                v = v.removingPercentEncoding ?? v
            }
            s += v
        }
        return decodificarCabecera(s)
    }
    return (disp["filename"] ?? tipo["name"]).map(decodificarCabecera)
}

private func recorrer(_ d: Data, _ c: inout CorreoCompleto) {
    let (cab, cuerpo) = separar(d)
    let (tipo, ps) = valorYParametros(cab["content-type"])
    if tipo.hasPrefix("multipart/"), let limite = ps["boundary"] {
        for parte in trocear(cuerpo, limite) { recorrer(parte, &c) }
        return
    }
    let disp = valorYParametros(cab["content-disposition"]).0
    if let n = nombreAdjunto(cab), disp == "attachment" || !tipo.hasPrefix("text/") {
        c.adjuntos.append(n); return
    }
    if disp == "attachment" { return }
    let cte = (cab["content-transfer-encoding"] ?? "").lowercased()
    let datos: Data
    switch cte {
    case "base64": datos = Data(base64Encoded: cuerpo, options: .ignoreUnknownCharacters) ?? Data()
    case "quoted-printable": datos = quotedPrintable(cuerpo)
    default: datos = cuerpo
    }
    if tipo == "text/html", c.html == nil { c.html = cadena(datos, ps["charset"]) }
    else if tipo == "text/plain", c.texto == nil { c.texto = cadena(datos, ps["charset"]) }
}

private func trocear(_ d: Data, _ limite: String) -> [Data] {
    let marca = Data(("--" + limite).utf8)
    var trozos: [Data] = []
    var desde = d.startIndex
    var anterior: Data.Index?
    while let r = d.range(of: marca, in: desde..<d.endIndex) {
        if let a = anterior { trozos.append(d[a..<r.lowerBound]) }
        // ¿Marca final «--límite--»?
        if r.upperBound + 2 <= d.endIndex, d[r.upperBound] == 45, d[r.upperBound + 1] == 45 { anterior = nil; break }
        var s = r.upperBound
        while s < d.endIndex, d[s] != 10 { s += 1 }   // resto de la línea de la marca
        anterior = min(s + 1, d.endIndex)
        desde = anterior!
    }
    return trozos.map { t in
        var t = Data(t)
        while let u = t.last, u == 10 || u == 13 { t.removeLast() }
        return t
    }
}

/// Lee un .emlx: 1.ª línea = longitud del mensaje; después, el mensaje (y un plist que no se usa).
func leerEmlx(_ url: URL) -> CorreoCompleto? {
    guard let d = try? Data(contentsOf: url), let nl = d.firstIndex(of: 10) else { return nil }
    let n = Int(String(decoding: d[d.startIndex..<nl], as: UTF8.self).trimmingCharacters(in: .whitespaces)) ?? (d.count - nl - 1)
    let msg = Data(d[(nl + 1)..<min(nl + 1 + n, d.endIndex)])
    var c = CorreoCompleto()
    let (cab, _) = separar(msg)
    c.de = decodificarCabecera(cab["from"] ?? "")
    c.para = decodificarCabecera(cab["to"] ?? "")
    c.cc = decodificarCabecera(cab["cc"] ?? "")
    c.asunto = decodificarCabecera(cab["subject"] ?? "")
    c.fecha = cab["date"] ?? ""
    recorrer(msg, &c)
    return c
}

// MARK: - Vista

struct VisorCorreo: View {
    @Environment(Almacen.self) private var almacen
    @State private var correo: CorreoCompleto?
    @State private var error: String?
    @State private var cargando = false

    var body: some View {
        Group {
            if let m = almacen.correoAbierto {
                VStack(alignment: .leading, spacing: 0) {
                    cabecera(m)
                        .padding(14)
                    Divider()
                    if cargando {
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let e = error {
                        ContentUnavailableView(e, systemImage: "envelope.badge.shield.half.filled")
                    } else if let html = correo?.html {
                        WebHTML(html: html)
                    } else if let t = correo?.texto {
                        ScrollView { Text(t).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14) }
                    } else {
                        ContentUnavailableView("El correo no tiene texto descargado", systemImage: "envelope")
                    }
                }
                .task(id: m.id) { await cargar(m) }
                .navigationTitle(m.asunto)
            } else {
                ContentUnavailableView("Pulsa un correo en el panel de un capítulo", systemImage: "envelope.open")
            }
        }
        .toolbar {
            ToolbarItem {
                Button {
                    if let m = almacen.correoAbierto { Task.detached { _ = abrirEnMail(m) } }
                } label: { Label("Abrir en Mail", systemImage: "envelope.arrow.triangle.branch") }
                .help("Abre este correo en Mail (para contestar o reenviar)")
                .disabled(almacen.correoAbierto == nil)
            }
        }
    }

    func cargar(_ m: MensajeCorreo) async {
        cargando = true; error = nil; correo = nil
        // Un correo recién enviado o recibido puede estar en el índice de Mail antes que su archivo:
        // se reintenta durante medio minuto mientras siga elegido
        var r: CorreoCompleto?
        for intento in 0..<10 {
            r = await Task.detached { () -> CorreoCompleto? in
                guard let f = archivoEmlx(m) else { return nil }
                return leerEmlx(f)
            }.value
            if r != nil || almacen.correoAbierto != m { break }
            if intento == 0 { error = "Mail aún no ha descargado este correo; lo vuelvo a intentar…" }
            try? await Task.sleep(for: .seconds(3))
        }
        guard almacen.correoAbierto == m else { return }
        if let r { correo = r; error = nil } else {
            error = "Mail todavía no ha descargado este correo. Vuelve a abrirlo en un momento o pulsa «Abrir en Mail»."
                + (m.resumen.isEmpty ? "" : "\n\n\(m.resumen)")
        }
        cargando = false
    }

    @ViewBuilder func cabecera(_ m: MensajeCorreo) -> some View {
        let c = correo
        VStack(alignment: .leading, spacing: 4) {
            Text(c?.asunto.isEmpty == false ? c!.asunto : m.asunto).font(.title3).bold().textSelection(.enabled)
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 2) {
                fila("De", c?.de ?? (m.nombre.isEmpty ? m.de : "\(m.nombre) <\(m.de)>"))
                if let p = c?.para, !p.isEmpty { fila("Para", p) }
                if let p = c?.cc, !p.isEmpty { fila("Cc", p) }
                fila("Fecha", fechaLarga(m.fecha) + (m.enPapelera ? "  · en la Papelera" : ""))
            }
            .font(.callout)
            let adj = (c?.adjuntos.isEmpty == false) ? c!.adjuntos : m.adjuntos
            if !adj.isEmpty {
                Label(adj.joined(separator: " · "), systemImage: "paperclip")
                    .font(.callout).foregroundStyle(.secondary).textSelection(.enabled).padding(.top, 2)
            }
        }
    }

    func fila(_ k: String, _ v: String) -> some View {
        GridRow {
            Text(k).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            Text(v).textSelection(.enabled).lineLimit(3)
        }
    }

    func fechaLarga(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "es_ES"); f.dateFormat = "EEEE d 'de' MMMM 'de' yyyy, HH:mm"
        return f.string(from: d)
    }
}

/// HTML del correo, sin JavaScript y sin cargar nada de internet.
struct WebHTML: NSViewRepresentable {
    let html: String
    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.ultimo = html
        let conf = WKWebViewConfiguration()
        conf.defaultWebpagePreferences.allowsContentJavaScript = false
        let w = WKWebView(frame: .zero, configuration: conf)
        w.setValue(false, forKey: "drawsBackground")
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "bloquear-remoto",
            encodedContentRuleList: #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}}]"#) { lista, _ in
            if let lista { w.configuration.userContentController.add(lista) }
            w.loadHTMLString(envolver(html), baseURL: nil)
        }
        return w
    }
    func updateNSView(_ w: WKWebView, context: Context) {
        if context.coordinator.ultimo != html {
            context.coordinator.ultimo = html
            w.loadHTMLString(envolver(html), baseURL: nil)
        }
    }
    func makeCoordinator() -> Coord { Coord() }
    final class Coord { var ultimo: String? }

    private func envolver(_ h: String) -> String {
        // Fondo blanco y letra del sistema si el correo no trae estilo propio
        "<meta charset=\"utf-8\"><style>html{background:#fff;color:#111;font:14px -apple-system,Helvetica,sans-serif;padding:6px 10px}</style>" + h
    }
}
