// Referencias a otros capítulos («véase el capítulo 12»): quedan pendientes hasta que en InDesign tengan
// un hipervínculo o una referencia cruzada (petición del usuario, 2026-12-16).
// - Antes de maquetar (o sin leer en InDesign): las del Word vigente, todas pendientes.
// - Leído en InDesign: las de los pliegos, con «enlazado» según haya un origen de hipervínculo encima.
// Ojo: los Word pueden venir con la numeración antigua; por eso se enseña el título actual de cada número.
// Desde el 2026-12-30 (petición del usuario), también apartados («apartado 12.7.3»), figuras, tablas y vídeos
// de OTROS capítulos («Vídeo 13.3» en el cap. 12) y anexos; cada una con «Mostrar en InDesign» para enlazarla.
import SwiftUI
import Foundation

struct ReferenciaCap: Codable, Hashable {
    /// capitulo (o nil, lo leído antes del 2026-12-30), apartado, figura, tabla, video, anexo
    var tipo: String? = nil
    var texto: String
    var capitulos: [Int]
    var pagina: String?
    var enlazado: Bool
    var contexto: String
}

/// Los mismos patrones que revisar_indd.jsx (RE_REFS)
private let patronesRef: [(tipo: String, re: NSRegularExpression)] = [
    ("capitulo", try! NSRegularExpression(pattern: #"(?i)\b(cap[íi]tulos?|cap\.)\s+(\d+)((\s*(,|y|e|-|–|a)\s*\d+)*)"#)),
    ("apartado", try! NSRegularExpression(pattern: #"(?i)\b(apartados?|secci[oó]n|secciones|ep[ií]grafes?)\s+(\d+(\.\d+)*)((\s*(,|y|e|-|–|a)\s*\d+(\.\d+)*)*)"#)),
    ("figura", try! NSRegularExpression(pattern: #"(?i)\b(figuras?|figs?\.|tablas?|v[íi]deos?)\s+(\d+\.\d+[a-zA-Z]?)((\s*(,|y|e|-|–|a)\s*(\d+\.)?\d+[a-zA-Z]?)*)"#)),
    ("anexo", try! NSRegularExpression(pattern: #"(?i)\b(anexos?)\b(\s+([IVX]+|\d+|[A-Z])\b)?"#)),
]

/// Capítulos a los que apunta: «capítulos 5 y 6» → 5, 6; «12.7.3» → 12; «apartado 9» → ninguno
private func capitulosDe(_ tipo: String, _ texto: String) -> [Int] {
    if tipo == "capitulo" { return texto.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) } }
    if tipo == "anexo" { return [] }
    var r: [Int] = []
    let re = try! NSRegularExpression(pattern: #"(\d+)\.\d+"#)
    for m in re.matches(in: texto, range: NSRange(texto.startIndex..., in: texto)) {
        if let n = Int((texto as NSString).substring(with: m.range(at: 1))), !r.contains(n) { r.append(n) }
    }
    return r
}

private func tipoDe(_ tipo: String, _ palabra: String) -> String {
    guard tipo == "figura" else { return tipo }
    let p = palabra.lowercased()
    return p.hasPrefix("tab") ? "tabla" : p.hasPrefix("v") ? "video" : "figura"
}

/// ¿Es una cita bibliográfica? Lo de antes en el mismo párrafo acaba en un año («Springer; 2006. Capítulo 2»)
/// o lleva «En:» / «In:» / «Ed.» / «pp.» (libros citados en la bibliografía, no capítulos de este libro).
func esCitaBibliografica(_ antes: String) -> Bool {
    let linea = antes.components(separatedBy: .newlines).last ?? antes
    let cerca = String(linea.suffix(160))
    if cerca.range(of: #"\b(1[89]|20)\d{2}[a-z]?\s*[.;:,)]\s*$"#, options: .regularExpression) != nil { return true }
    return cerca.range(of: #"(?i)(\bEn:|\bIn:|\bEds?\.|\bpp\.|\bed\.)"#, options: .regularExpression) != nil
}

/// Encabezado del apartado de bibliografía (lo que va detrás no son referencias del autor)
private let reBibliografia = try! NSRegularExpression(
    pattern: #"(?im)^\s*(bibliograf[ií]a( recomendada)?|referencias( bibliogr[aá]ficas)?|lecturas recomendadas|bibliography|references)\s*:?\s*$"#)

/// Referencias a capítulos en un texto (sin los títulos «CAPÍTULO 3» en mayúsculas ni la bibliografía)
func referenciasEnTexto(_ t: String) -> [ReferenciaCap] {
    let ns = t as NSString
    var r: [(Int, ReferenciaCap)] = []
    let finTexto = reBibliografia.matches(in: t, range: NSRange(location: 0, length: ns.length)).last?.range.location ?? ns.length
    for (tipo0, re) in patronesRef {
        for m in re.matches(in: t, range: NSRange(location: 0, length: finTexto)) {
            let antes = ns.substring(to: m.range.location)
            if esCitaBibliografica(antes) { continue }
            let palabra = ns.substring(with: m.range(at: 1))
            if palabra == palabra.uppercased() && palabra.count > 4 { continue }
            let texto = ns.substring(with: m.range)
            if tipo0 == "anexo" {
                // Un párrafo que es solo «Anexo 1» es el título del anexo
                let linea = antes.components(separatedBy: .newlines).last ?? ""
                let despues = (ns.substring(from: m.range.location + m.range.length).components(separatedBy: .newlines).first ?? "")
                // y «Anexo. Catálogo de…» al principio del párrafo, también
                if linea.trimmingCharacters(in: .whitespaces).isEmpty
                    && (despues.trimmingCharacters(in: CharacterSet(charactersIn: " .:\t")).count < 3
                        || despues.hasPrefix(".") || despues.hasPrefix(":")) { continue }
            }
            let ini = max(0, m.range.location - 45), fin = min(ns.length, m.range.location + m.range.length + 45)
            let ctx = ns.substring(with: NSRange(location: ini, length: fin - ini))
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            r.append((m.range.location, ReferenciaCap(tipo: tipoDe(tipo0, palabra), texto: texto, capitulos: capitulosDe(tipo0, texto),
                                                      pagina: nil, enlazado: false, contexto: ctx)))
        }
    }
    // El Word puede traer la numeración antigua («CAPÍTULO 11» en el que hoy es el 10): sus figuras, tablas y
    // vídeos con ese número son del propio capítulo, no de otro
    var propioWord: Int?
    if let m = try! NSRegularExpression(pattern: #"CAP[ÍI]TULO\s+(\d+)"#).firstMatch(in: t, range: NSRange(location: 0, length: min(ns.length, 3000))) {
        propioWord = Int(ns.substring(with: m.range(at: 1)))
    }
    if let pw = propioWord {
        r.removeAll { ["figura", "tabla", "video"].contains($0.1.tipo ?? "") && $0.1.capitulos.allSatisfy { $0 == pw } }
    }
    return r.sorted { $0.0 < $1.0 }.map(\.1)   // en el orden del texto
}

private let cerrojo = NSLock()
nonisolated(unsafe) private var cacheWord: [String: (Date, [ReferenciaCap])] = [:]

/// Referencias del Word (con textutil de macOS; se guardan mientras el archivo no cambie)
func referenciasWord(_ ruta: String, fecha: Date) -> [ReferenciaCap] {
    cerrojo.lock()
    if let c = cacheWord[ruta], c.0 == fecha { cerrojo.unlock(); return c.1 }
    cerrojo.unlock()
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
    p.arguments = ["-convert", "txt", "-stdout", ruta]
    let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
    guard (try? p.run()) != nil else { return [] }
    let datos = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    let r = referenciasEnTexto(String(data: datos, encoding: .utf8) ?? "")
    cerrojo.lock(); cacheWord[ruta] = (fecha, r); cerrojo.unlock()
    return r
}

/// Referencias que valen para una pieza y de dónde salen
struct EstadoReferencias {
    var lista: [ReferenciaCap] = []
    var desdeInDesign = false
    var pendientes: [ReferenciaCap] { lista.filter { !$0.enlazado } }
}

/// Solo en los libros: en una revista o un periódico no hay «otros capítulos» que enlazar.
/// Las figuras, tablas y vídeos del propio capítulo (`propio`) no cuentan: solo las que apuntan a otro.
func estadoReferencias(_ d: EstadoDisco?, _ x: EstadoIndd?, libro: Bool = true, propio: Int? = nil) -> EstadoReferencias {
    guard libro else { return EstadoReferencias() }
    func vale(_ r: ReferenciaCap) -> Bool {
        guard let propio, ["figura", "tabla", "video"].contains(r.tipo ?? "") else { return true }
        return r.capitulos.contains { $0 != propio }
    }
    if let x, x.error == nil, let rs = x.referencias, let d, d.indd != nil, !d.inddPlantilla {
        return EstadoReferencias(lista: rs.filter { vale($0) && !esCitaBibliografica($0.contexto.components(separatedBy: $0.texto).first ?? "") },
                                 desdeInDesign: true)
    }
    return EstadoReferencias(lista: (d?.referenciasWord ?? []).filter(vale), desdeInDesign: false)
}

struct SeccionReferencias: View {
    let estado: EstadoReferencias
    /// Título actual de cada número de capítulo (para ver si el Word usa la numeración antigua)
    let titulos: [Int: String]
    /// Número de la propia pieza: si se cita a sí misma, seguramente es la numeración antigua
    var propio: Int?
    /// .indd leído (para «Mostrar en InDesign»)
    var ruta: String?
    @State private var errorMostrar: String?

    /// «→ 13 «MIGS»», en rojo si no existe o, en un «capítulo N», si es el mismo capítulo
    func destino(_ r: ReferenciaCap) -> (String, Bool) {
        let tipo = r.tipo ?? "capitulo"
        if tipo == "anexo" { return ("→ anexo", false) }
        if r.capitulos.isEmpty { return ("sin número de capítulo: ¿numeración antigua?", true) }
        if tipo == "apartado", let n = r.capitulos.first, n != propio,
           let num = r.texto.range(of: #"\d+(\.\d+)*"#, options: .regularExpression),
           r.texto[num].filter({ $0 == "." }).count < 2 {
            // «apartado 7.3»: ¿el 7.3 de este capítulo sin su número delante, o el apartado 3 del capítulo 7?
            return ("¿apartado de este capítulo sin su número delante, o del cap. \(n) «\(titulos[n] ?? "no existe")»?", true)
        }
        let partes = r.capitulos.map { n -> String in
            if n == propio { return tipo == "capitulo" ? "→ \(n): ¡este mismo capítulo! ¿numeración antigua?" : "→ este capítulo" }
            return "→ cap. \(n) «\(titulos[n] ?? "no existe")»"
        }
        let mal = r.capitulos.contains { titulos[$0] == nil || (tipo == "capitulo" && $0 == propio) }
        return (partes.joined(separator: " "), mal)
    }

    var body: some View {
        Section {
            if !estado.desdeInDesign {
                Text("Según el Word: todas pendientes hasta enlazarlas en InDesign y pulsar «Revisar en InDesign».")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(estado.lista.enumerated()), id: \.offset) { _, r in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: r.enlazado ? "link" : "link.badge.plus")
                            .foregroundStyle(r.enlazado ? .green : .orange)
                        Text(r.texto).bold()
                        let (texto, mal) = destino(r)
                        Text(texto).foregroundStyle(mal ? .red : .secondary)
                        Spacer()
                        if let p = r.pagina { Text("pág. \(p)").font(.caption).foregroundStyle(.secondary) }
                        if estado.desdeInDesign, let ruta {
                            Button("Mostrar en InDesign") {
                                Task {
                                    errorMostrar = await mostrarTextoEnInDesign(ruta: ruta, texto: r.texto, contexto: r.contexto, pagina: r.pagina)
                                }
                            }
                            .controlSize(.small)
                            .help("Abre el documento si hace falta y selecciona la referencia, para crear ahí el hipervínculo")
                        }
                    }
                    Text("…\(r.contexto)…").font(.caption).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(3)
                }
                .help(r.enlazado ? "Ya tiene hipervínculo o referencia cruzada en InDesign" : "Pendiente de enlazar en InDesign")
            }
            if let e = errorMostrar { Text(e).font(.caption).foregroundStyle(.orange) }
            if estado.desdeInDesign, estado.lista.allSatisfy({ $0.tipo == nil }) {
                Text("Pulsa «Revisar en InDesign» para buscar también apartados, figuras, tablas, vídeos y anexos.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("Referencias por enlazar (\(estado.pendientes.count) pendiente\(estado.pendientes.count == 1 ? "" : "s"))")
        }
    }
}
