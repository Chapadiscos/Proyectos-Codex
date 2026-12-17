// Referencias a otros capítulos («véase el capítulo 12»): quedan pendientes hasta que en InDesign tengan
// un hipervínculo o una referencia cruzada (petición del usuario, 2026-12-16).
// - Antes de maquetar (o sin leer en InDesign): las del Word vigente, todas pendientes.
// - Leído en InDesign: las de los pliegos, con «enlazado» según haya un origen de hipervínculo encima.
// Ojo: los Word pueden venir con la numeración antigua; por eso se enseña el título actual de cada número.
import SwiftUI
import Foundation

struct ReferenciaCap: Codable, Hashable {
    var texto: String
    var capitulos: [Int]
    var pagina: String?
    var enlazado: Bool
    var contexto: String
}

private let reCap = try! NSRegularExpression(
    pattern: #"(?i)\b(cap[íi]tulos?|cap\.)\s+(\d+)((\s*(,|y|e|-|–|a)\s*\d+)*)"#)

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
    var r: [ReferenciaCap] = []
    let finTexto = reBibliografia.matches(in: t, range: NSRange(location: 0, length: ns.length)).last?.range.location ?? ns.length
    for m in reCap.matches(in: t, range: NSRange(location: 0, length: finTexto)) {
        if esCitaBibliografica(ns.substring(to: m.range.location)) { continue }
        let palabra = ns.substring(with: m.range(at: 1))
        if palabra == palabra.uppercased() && palabra.count > 4 { continue }
        let texto = ns.substring(with: m.range)
        let nums = (ns.substring(with: m.range(at: 2)) + (m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : ""))
            .split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        let ini = max(0, m.range.location - 45), fin = min(ns.length, m.range.location + m.range.length + 45)
        let ctx = ns.substring(with: NSRange(location: ini, length: fin - ini))
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        r.append(ReferenciaCap(texto: texto, capitulos: nums, pagina: nil, enlazado: false, contexto: ctx))
    }
    return r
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
func estadoReferencias(_ d: EstadoDisco?, _ x: EstadoIndd?, libro: Bool = true) -> EstadoReferencias {
    guard libro else { return EstadoReferencias() }
    if let x, x.error == nil, let rs = x.referencias, let d, d.indd != nil, !d.inddPlantilla {
        return EstadoReferencias(lista: rs.filter { !esCitaBibliografica($0.contexto.components(separatedBy: $0.texto).first ?? "") }, desdeInDesign: true)
    }
    return EstadoReferencias(lista: d?.referenciasWord ?? [], desdeInDesign: false)
}

struct SeccionReferencias: View {
    let estado: EstadoReferencias
    /// Título actual de cada número de capítulo (para ver si el Word usa la numeración antigua)
    let titulos: [Int: String]
    /// Número de la propia pieza: si se cita a sí misma, seguramente es la numeración antigua
    var propio: Int?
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
                        Text(r.capitulos.map { n in n == propio ? "→ \(n): ¡este mismo capítulo! ¿numeración antigua?" : "→ \(n) «\(titulos[n] ?? "no existe")»" }
                                .joined(separator: " "))
                            .foregroundStyle(r.capitulos.contains { titulos[$0] == nil || $0 == propio } ? .red : .secondary)
                        Spacer()
                        if let p = r.pagina { Text("pág. \(p)").font(.caption).foregroundStyle(.secondary) }
                    }
                    Text("…\(r.contexto)…").font(.caption).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(3)
                }
                .help(r.enlazado ? "Ya tiene hipervínculo o referencia cruzada en InDesign" : "Pendiente de enlazar en InDesign")
            }
        } header: {
            Text("Referencias a otros capítulos (\(estado.pendientes.count) pendiente\(estado.pendientes.count == 1 ? "" : "s"))")
        }
    }
}
