// Periódico («Información Oftalmológica»): un .indd por página o grupo de páginas («PAGINA 03-04 Congreso SEO.indd»;
// «PAGINA 00 …» mientras no tiene página). El trabajo es el índice del número: cada entrada con sus páginas
// (en blanco hasta paginar) y sus fases; encima, el planillo con el color de la fase de cada página.
// Las rutas de cada entrada llevan comodín en la página («PAGINA * Historia.indd») para seguirla cuando se pagina.
import SwiftUI
import AppKit
import Darwin

/// «3-4» → [3, 4]; «20-22» → [20, 21, 22]; «3, 5» → [3, 5]; nil, «» o «00» → []
func paginasDe(_ s: String?) -> [Int] {
    guard let s else { return [] }
    var r: [Int] = []
    for trozo in s.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == " " }) {
        let ns = trozo.split(separator: "-").compactMap { Int($0) }
        if ns.count == 2, ns[0] <= ns[1], ns[1] - ns[0] < 100 { r += Array(ns[0]...ns[1]) } else if let n = ns.first { r.append(n) }
    }
    return r.filter { $0 > 0 }
}

/// «PAGINA 03-04 Congreso SEO.indd» → («03-04», «Congreso SEO»)
func paginaYTema(_ nombre: String) -> (paginas: String, tema: String)? {
    let base = (nombre as NSString).deletingPathExtension
    guard let r = base.range(of: #"^(?i)PAGINA\s+[0-9]+(-[0-9]+)?\s+"#, options: .regularExpression) else { return nil }
    let pag = base[r].replacingOccurrences(of: #"(?i)PAGINA"#, with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespaces)
    let tema = String(base[r.upperBound...]).trimmingCharacters(in: .whitespaces)
    return tema.isEmpty ? nil : (pag, tema)
}

/// Escapa los caracteres especiales de fnmatch
private func escFn(_ s: String) -> String {
    s.map { "*?[]\\".contains($0) ? "\\\($0)" : String($0) }.joined()
}

private func palabras(_ s: String) -> Set<String> {
    let f = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")).lowercased()
    let fuera: Set<String> = ["pagina", "articulo", "del", "las", "los", "por", "para", "pdf", "docx", "indd"]
    return Set(f.split(whereSeparator: { !$0.isLetter }).map(String.init).filter { $0.count >= 3 && !fuera.contains($0) })
}

private func contenido(_ dir: String) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { !$0.hasPrefix(".") && !$0.hasPrefix("~") }.sorted()
}

/// Original de una entrada: la subcarpeta de «textos» o el archivo de «publis» que más palabras comparte con el tema
private func originalPara(_ tema: String, base: String) -> String? {
    let pt = palabras(tema)
    var mejor: (String, Int)?
    for carpeta in ["textos", "publis"] {
        for n in contenido((base as NSString).appendingPathComponent(carpeta)) {
            let k = pt.intersection(palabras(n)).count
            if k > 0, k > (mejor?.1 ?? 0) { mejor = ("\(carpeta)/\(n)", k) }
        }
    }
    return mejor?.0
}

/// Entrada del índice a partir de su .indd («PAGINA 00 BVI_publi.indd»), con las rutas en comodín
func piezaPeriodico(base: String, indd rel: String) -> Pieza? {
    let nombre = (rel as NSString).lastPathComponent
    guard let (pag, tema) = paginaYTema(nombre) else { return nil }
    let dir = (rel as NSString).deletingLastPathComponent
    func en(_ x: String) -> String { dir.isEmpty ? x : "\(dir)/\(x)" }
    let t = escFn(tema)
    var p = Pieza(id: slug(tema), numero: 0, titulo: tema.replacingOccurrences(of: "_", with: " "),
                  fase: Fase.sinOriginal.rawValue, carpetas: Carpetas())
    p.paginas = paginasDe(pag).isEmpty ? nil : pag
    p.publicidad = palabras(tema).contains("publi") ? true : nil
    p.carpetas.indd = en("PAGINA * \(t).indd")
    p.carpetas.pdfs = [en("PAGINA * \(t)*.pdf"), en("PDFs/PAGINA * \(t)*.pdf")]   // los PDF de página, sueltos o en PDFs/
    p.carpetas.correcciones = ["correcciones/PAGINA * \(t)*.pdf"]
    if let o = originalPara(tema, base: base) { p.carpetas.originales = [o] }
    p.carpetas.excluirPdfs = []
    p.faseConfirmada = false
    p.correo = Correo()
    return p
}

/// «PAGINA ….indd» de la carpeta del número que no son de ninguna entrada del índice
func inddSinIndice(_ t: Trabajo) -> [String] {
    let patrones = t.piezas.compactMap { $0.carpetas.indd }
    return contenido(t.carpeta).filter { n in
        n.lowercased().hasSuffix(".indd") && paginaYTema(n) != nil && !n.lowercased().contains("maqueta")
            && !patrones.contains { fnmatch($0, n, 0) == 0 }
    }
}

/// Orden del índice: por la primera página; las que aún no tienen página, al final
func ordenIndice(_ ps: [Pieza]) -> [Pieza] {
    ps.sorted { a, b in
        let pa = paginasDe(a.paginas).first ?? Int.max, pb = paginasDe(b.paginas).first ?? Int.max
        return pa != pb ? pa < pb : a.numero < b.numero
    }
}

extension Almacen {
    /// Añade una entrada al índice: desde un .indd de la carpeta, o a mano (título, páginas, publicidad)
    func anadirAlIndice(_ doc: String, indd: String? = nil, titulo: String = "", paginas: String = "", publicidad: Bool = false) {
        guard let i = indice(doc) else { return }
        let t = documentos[i].trabajo
        var p: Pieza
        if let indd, let x = piezaPeriodico(base: t.carpeta, indd: indd) {
            p = x
        } else {
            p = Pieza(id: slug(titulo), numero: 0, titulo: titulo, fase: Fase.sinOriginal.rawValue, carpetas: Carpetas())
            p.faseConfirmada = false
            p.correo = Correo()
            p.carpetas.excluirPdfs = []
        }
        if !titulo.isEmpty { p.titulo = titulo }
        if !paginas.trimmingCharacters(in: .whitespaces).isEmpty { p.paginas = paginas.trimmingCharacters(in: .whitespaces) }
        if publicidad { p.publicidad = true }
        if p.id.isEmpty { p.id = "entrada" }
        var id = p.id, n = 1
        while t.piezas.contains(where: { $0.id == id }) { n += 1; id = "\(p.id)-\(n)" }
        p.id = id
        p.numero = (t.piezas.map(\.numero).max() ?? 0) + 1
        let d = leerDisco(trabajo: t, pieza: p)
        if let f = d.faseSugerida { p.fase = f.rawValue }
        p.notas = [Nota(fecha: hoy(), texto: "Añadida al índice" + (indd.map { " desde «\(($0 as NSString).lastPathComponent)»" } ?? "")
                         + "; fase propuesta: \(p.faseEnum.nombre).")]
        modificar(doc) { $0.piezas.append(p) }
        revisar(doc)
    }

    /// Vincula un .indd de la carpeta a una entrada del índice que aún no tenía (rutas en comodín; título y páginas se quedan)
    func vincular(_ doc: String, indd: String, a piezaID: String) {
        guard let i = indice(doc), let x = piezaPeriodico(base: documentos[i].trabajo.carpeta, indd: indd) else { return }
        modificar(doc) { t in
            guard let j = t.piezas.firstIndex(where: { $0.id == piezaID }) else { return }
            var c = t.piezas[j].carpetas
            c.indd = x.carpetas.indd
            c.pdfs = x.carpetas.pdfs
            c.correcciones = x.carpetas.correcciones
            if c.originales.isEmpty { c.originales = x.carpetas.originales }
            t.piezas[j].carpetas = c
            if t.piezas[j].paginas == nil { t.piezas[j].paginas = x.paginas }
            t.piezas[j].notas.append(Nota(fecha: hoy(), texto: "Vinculada a «\((indd as NSString).lastPathComponent)»"))
        }
        revisar(doc)
    }
}

// MARK: - Planillo

struct Planillo: View {
    let trabajo: Trabajo
    @Binding var elegida: String?

    var body: some View {
        var mapa: [Int: Pieza] = [:]
        for p in trabajo.piezas { for n in paginasDe(p.paginas) where mapa[n] == nil { mapa[n] = p } }
        let total = max(trabajo.paginas ?? 32, mapa.keys.max() ?? 0)
        let pares = Array(stride(from: 1, through: total, by: 2))
        let sinPagina = trabajo.piezas.filter { paginasDe($0.paginas).isEmpty }.count
        return VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(pares, id: \.self) { n in
                    HStack(spacing: 0) {
                        casilla(n, mapa[n])
                        if n + 1 <= total { casilla(n + 1, mapa[n + 1]) }
                    }
                }
            }
            if sinPagina > 0 {
                Text("\(sinPagina) entrada\(sinPagina == 1 ? "" : "s") sin página todavía (al final de la tabla)")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    func casilla(_ n: Int, _ p: Pieza?) -> some View {
        let color = p?.faseEnum.color ?? .clear
        let elegidaAqui = p != nil && p?.id == elegida
        return VStack(spacing: 2) {
            Text(p?.titulo ?? "")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(p?.publicidad == true ? Color.pink : Color.primary)
                .multilineTextAlignment(.center).lineLimit(4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text("\(n)").font(.system(size: 9).monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(3)
        .frame(width: 60, height: 74)
        .background(color.opacity(p == nil ? 0 : 0.22))
        .overlay(Rectangle().stroke(elegidaAqui ? Color.accentColor : Color.secondary.opacity(0.5), lineWidth: elegidaAqui ? 2 : 0.5))
        .contentShape(Rectangle())
        .onTapGesture { if let p { elegida = p.id } }
        .help(p.map { "Pág. \(n): \($0.titulo) — \($0.faseEnum.nombre)" } ?? "Pág. \(n): libre")
    }
}

// MARK: - .indd de la carpeta que aún no están en el índice

struct SinIndice: View {
    @Environment(Almacen.self) private var almacen
    let docID: String
    let archivos: [String]
    /// Entradas del índice que aún no tienen .indd
    let sinInDesign: [Pieza]
    var body: some View {
        HStack(spacing: 8) {
            Label("En la carpeta y no en el índice:", systemImage: "doc.badge.plus").foregroundStyle(.orange).font(.callout)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(archivos, id: \.self) { a in
                        Menu {
                            Button("Añadir como entrada nueva") { almacen.anadirAlIndice(docID, indd: a) }
                            if !sinInDesign.isEmpty {
                                Divider()
                                ForEach(sinInDesign) { p in
                                    Button("Es «\(p.titulo)»") { almacen.vincular(docID, indd: a, a: p.id) }
                                }
                            }
                        } label: {
                            Label((a as NSString).deletingPathExtension, systemImage: "plus.circle")
                        } primaryAction: { almacen.anadirAlIndice(docID, indd: a) }
                        .menuStyle(.borderedButton)
                        .controlSize(.small)
                        .fixedSize()
                        .help("Clic: añadir «\(a)» al índice. Flecha: vincularlo a una entrada que aún no tiene .indd")
                    }
                }
            }
        }
    }
}

// MARK: - Hoja «Añadir al índice»

struct HojaEntradaIndice: View {
    @Environment(Almacen.self) private var almacen
    @Environment(\.dismiss) private var cerrar
    let docID: String
    let archivos: [String]
    @State private var titulo = ""
    @State private var paginas = ""
    @State private var publicidad = false
    @State private var indd = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Añadir al índice").font(.title2).bold()
            Form {
                TextField("Contenido", text: $titulo, prompt: Text("Entrevista, Calendario, PUBLI Thea…"))
                TextField("Páginas", text: $paginas, prompt: Text("en blanco hasta paginar; «3-4», «31»"))
                Toggle("Publicidad (fases: Recibido → Colocado → Terminado)", isOn: $publicidad)
                Picker("InDesign", selection: $indd) {
                    Text("Todavía no hay .indd").tag("")
                    ForEach(archivos, id: \.self) { Text($0).tag($0) }
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancelar") { cerrar() }.keyboardShortcut(.cancelAction)
                Button("Añadir") {
                    almacen.anadirAlIndice(docID, indd: indd.isEmpty ? nil : indd,
                                           titulo: titulo.trimmingCharacters(in: .whitespaces), paginas: paginas, publicidad: publicidad)
                    cerrar()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(titulo.trimmingCharacters(in: .whitespaces).isEmpty && indd.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
