// Alta de un trabajo nuevo: la app detecta las piezas en la carpeta (un .indd por capítulo o sección,
// con sus originales, correcciones y PDFs) y escribe trabajos/<nombre>.json. Los contactos van al
// archivo local (fuera de git).
import SwiftUI
import AppKit

/// «Acta Estrabológica 2026 N.2» → «acta-estrabologica-2026-n-2»
func slug(_ s: String) -> String {
    let sin = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")).lowercased()
    return sin.map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
        .replacingOccurrences(of: #"-+"#, with: "-", options: .regularExpression)
        .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
}

/// «Artículo original» → «ARTICULO»
func palabraClave(_ s: String) -> String {
    let p = s.split(whereSeparator: { !$0.isLetter }).first.map(String.init) ?? s
    return p.folding(options: .diacriticInsensitive, locale: Locale(identifier: "es_ES")).uppercased()
}

private let carpetasQueNo: Set<String> = ["revisados", "correcciones", "links", "enlaces", "antiguas", "originales",
                                          "pdfs", "pdfs web", "web", "portadas jpg"]

private func subcarpetas(_ dir: String) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { n in
        var d: ObjCBool = false
        return !n.hasPrefix(".") && FileManager.default.fileExists(atPath: (dir as NSString).appendingPathComponent(n), isDirectory: &d) && d.boolValue
    }.sorted()
}

/// Primera carpeta del trabajo cuyo nombre empieza por alguno de los prefijos («REVISADOS», «CORRECCIONES»…)
private func carpetaTipo(_ base: String, _ prefijos: [String]) -> String? {
    subcarpetas(base).first { n in prefijos.contains { n.lowercased().hasPrefix($0) } }
}

/// .indd del trabajo (hasta 3 niveles), sin maquetas, plantillas ni carpetas de material.
private func inddsDe(_ base: String) -> [String] {
    var r: [String] = []
    func recorrer(_ rel: String, _ nivel: Int) {
        let dir = rel.isEmpty ? base : (base as NSString).appendingPathComponent(rel)
        for n in ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).sorted() where !n.hasPrefix(".") && !n.hasPrefix("~") {
            let r2 = rel.isEmpty ? n : (rel as NSString).appendingPathComponent(n)
            var d: ObjCBool = false
            FileManager.default.fileExists(atPath: (dir as NSString).appendingPathComponent(n), isDirectory: &d)
            if d.boolValue {
                if nivel < 3, !carpetasQueNo.contains(n.lowercased()) { recorrer(r2, nivel + 1) }
            } else if n.lowercased().hasSuffix(".indd") {
                let l = n.lowercased()
                if l.contains("maqueta") || l.contains("plantilla") || l == "blanca.indd" { continue }
                r.append(r2)
            }
        }
    }
    recorrer("", 0)
    return r
}

/// Maqueta vacía del trabajo («Maqueta base….indd», «… plantilla….indd»), mejor en la carpeta principal.
func detectarPlantilla(_ base: String) -> String? {
    var candidatas: [String] = []
    func mirar(_ rel: String, _ nivel: Int) {
        let dir = rel.isEmpty ? base : (base as NSString).appendingPathComponent(rel)
        for n in ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).sorted() where !n.hasPrefix(".") {
            let r2 = rel.isEmpty ? n : (rel as NSString).appendingPathComponent(n)
            let l = n.lowercased()
            if l.hasSuffix(".indd"), l.contains("maqueta base") || l.contains("plantilla") || l == "pagina maqueta.indd" { candidatas.append(r2) }
            else if nivel < 1, !l.contains("."), !carpetasQueNo.contains(l) { mirar(r2, nivel + 1) }
        }
    }
    mirar("", 0)
    return candidatas.first
}

/// Carpeta de vídeos pendientes de subir («Videos SEG (Para subir)»)
func detectarVideos(_ base: String) -> String? {
    subcarpetas(base).first { $0.folding(options: .diacriticInsensitive, locale: nil).lowercased().hasPrefix("video") }
}

/// Número de capítulo de una carpeta: «Capitulo 15 - Ahora 14» → 14; «Capirulo 4» → 4
func numeroDeCarpeta(_ n: String) -> Int? {
    if let r = n.range(of: #"(?i)ahora\s+(\d+)"#, options: .regularExpression) { return Int(n[r].filter(\.isNumber)) }
    guard let r = n.range(of: #"(?i)^cap[a-zíú]*\.?\s*0*(\d+)"#, options: .regularExpression) else { return nil }
    return Int(n[r].filter(\.isNumber))
}

/// Clave de sección de Crear Publicación («Llevar al número») que se deduce del nombre de la galerada
func claveSeccion(_ nombre: String) -> String? {
    let n = nombre.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")).lowercased()
    // En orden: «Foros de casos clínicos» es «foro», no «caso»
    let tabla: [(String, String)] = [("foro", "foro"), ("monograf", "monografia"), ("video", "videoarticulo"),
                                     ("comentario", "comentarios"), ("caso", "comunicacion"), ("comunicaci", "comunicacion"),
                                     ("articulo", "articulo")]
    return tabla.first { n.contains($0.0) }?.1
}

/// Revista: el .indd del número completo es el más grande de los que no tienen carpeta de originales propia
private func detectarDocumento(_ base: String, _ indds: [String], revisados: String?) -> String? {
    guard indds.count > 1 else { return nil }
    let conOriginales = Set(revisados.map { subcarpetas((base as NSString).appendingPathComponent($0)) } ?? [])
    func tamano(_ rel: String) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: (base as NSString).appendingPathComponent(rel)))?[.size] as? Int) ?? 0
    }
    return indds.filter { !conOriginales.contains((($0 as NSString).lastPathComponent as NSString).deletingPathExtension) }
        .max { tamano($0) < tamano($1) }
}

/// Piezas que se deducen de la carpeta. tipo «libro»: el número sale del nombre del .indd («03 SEG 2027»);
/// «revista»: una sección por .indd, en orden alfabético; si hay un .indd del número completo, se sigue
/// sobre él (cada sección con su clave) y va el último como «Número completo».
func detectarPiezas(carpeta base: String, tipo: String) -> (piezas: [Pieza], documento: String?) {
    let revisados = carpetaTipo(base, ["revisados", "originales"])
    let correcciones = carpetaTipo(base, ["correcciones"])
    let pdfs = carpetaTipo(base, ["pdfs", "pdf"])
    var piezas: [Pieza] = []
    let indds = inddsDe(base)
    if tipo == "periodico" {
        // Un .indd por página o grupo de páginas en la carpeta principal
        piezas = indds.filter { !$0.contains("/") }.compactMap { piezaPeriodico(base: base, indd: $0) }
        let t = Trabajo(nombre: "", tipo: tipo, carpeta: base, plantilla: detectarPlantilla(base), paginas: 32, piezas: piezas)
        for i in piezas.indices {
            piezas[i].numero = i + 1
            let d = leerDisco(trabajo: t, pieza: piezas[i])
            let f: Fase = d.faseSugerida ?? (d.pdf != nil ? .enviado : .enMaquetacion)
            piezas[i].fase = f.rawValue
            if f == .enviado { piezas[i].versionEnviada = d.pdfVersion }
        }
        return (ordenIndice(piezas), nil)
    }
    let documento = tipo == "revista" ? detectarDocumento(base, indds, revisados: revisados) : nil
    var claves: [String: Int] = [:]
    for (k, rel) in indds.enumerated() {
        let nombre = ((rel as NSString).lastPathComponent as NSString).deletingPathExtension
        var p = Pieza(id: "", numero: k + 1, titulo: "", fase: Fase.sinOriginal.rawValue, carpetas: Carpetas())
        p.carpetas.indd = rel
        p.faseConfirmada = false
        if tipo == "libro", let r = nombre.range(of: #"^\d+"#, options: .regularExpression) {
            let txt = String(nombre[r]), n = Int(txt) ?? (k + 1)
            p.numero = n
            p.id = String(format: "%02d", n)
            if let rv = revisados {
                p.carpetas.originales = subcarpetas((base as NSString).appendingPathComponent(rv))
                    .filter { numeroDeCarpeta($0) == n }.map { "\(rv)/\($0)" }
            }
            if let co = correcciones {
                p.carpetas.correcciones = subcarpetas((base as NSString).appendingPathComponent(co))
                    .filter { numeroDeCarpeta($0) == n }.map { "\(co)/\($0)" }
            }
            if let pd = pdfs { p.carpetas.pdfs = ["\(pd)/\(txt) *.pdf"] }
        } else {
            p.id = slug(nombre)
            p.titulo = nombre
            if let doc = documento {
                if rel == doc {
                    p.titulo = "Número completo (\(nombre))"
                    p.numero = indds.count + 1   // el último
                } else if var c = claveSeccion(nombre) {
                    let n = (claves[c] ?? 0) + 1
                    claves[c] = n
                    if n > 1 { c += "#\(n)" }
                    p.seccion = c
                }
            }
            if let rv = revisados, subcarpetas((base as NSString).appendingPathComponent(rv)).contains(nombre) {
                p.carpetas.originales = ["\(rv)/\(nombre)"]
            }
            if let co = correcciones, subcarpetas((base as NSString).appendingPathComponent(co)).contains(nombre) {
                p.carpetas.correcciones = ["\(co)/\(nombre)"]
            }
            if let pd = pdfs {
                let clave = palabraClave(nombre)
                let hay = ((try? FileManager.default.contentsOfDirectory(atPath: (base as NSString).appendingPathComponent(pd))) ?? [])
                    .contains { palabraClave($0) == clave }
                p.carpetas.pdfs = [hay ? "\(pd)/\(clave)*.pdf" : "\(pd)/*\(nombre)*.pdf"]
            }
        }
        p.correo = Correo()
        p.carpetas.excluirPdfs = []
        piezas.append(p)
    }
    // ids únicos
    var vistos: [String: Int] = [:]
    for i in piezas.indices {
        let n = (vistos[piezas[i].id] ?? 0) + 1
        vistos[piezas[i].id] = n
        if n > 1 { piezas[i].id += "-\(n)" }
    }
    // Fase de partida según el disco (sin confirmar)
    let t = Trabajo(nombre: "", tipo: tipo, carpeta: base, plantilla: detectarPlantilla(base), documento: documento,
                    videos: detectarVideos(base), piezas: [])
    for i in piezas.indices {
        let d = leerDisco(trabajo: t, pieza: piezas[i])
        let f: Fase = d.faseSugerida ?? (d.pdf != nil ? .enviado : (d.word != nil ? .galerada : .enMaquetacion))
        piezas[i].fase = f.rawValue
        if f == .enviado {
            piezas[i].versionEnviada = d.pdfVersion
            if numeroVersion(d.pdfVersion) > 1 { piezas[i].fase = Fase.correccionesEnviadas.rawValue }
        }
    }
    piezas.sort { $0.numero < $1.numero }
    for i in piezas.indices { piezas[i].numero = i + 1 }
    return (piezas, documento)
}

// MARK: - Hoja «Nuevo trabajo»

struct HojaNuevoTrabajo: View {
    @Environment(Almacen.self) private var almacen
    @Environment(\.dismiss) private var cerrar
    var alCrear: (String) -> Void

    @State private var nombre = ""
    @State private var tipo = "libro"
    @State private var carpeta = ""
    @State private var contactos = ""
    @State private var piezas: [Pieza] = []
    @State private var documento: String?
    @State private var incluidas: Set<String> = []
    @State private var buscando = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nuevo trabajo").font(.title2).bold()
            Form {
                TextField("Nombre", text: $nombre, prompt: Text("Monografía SEG 2028, Acta Estrabológica 2027 N.1…"))
                Picker("Tipo", selection: $tipo) {
                    Text("Libro por capítulos").tag("libro")
                    Text("Revista por secciones").tag("revista")
                    Text("Periódico por páginas").tag("periodico")
                }
                .pickerStyle(.segmented)
                LabeledContent("Carpeta") {
                    HStack {
                        Text(carpeta.isEmpty ? "Ninguna" : carpeta).lineLimit(1).truncationMode(.middle)
                            .foregroundStyle(carpeta.isEmpty ? .secondary : .primary)
                        Spacer()
                        Button("Elegir…") { elegirCarpeta() }
                    }
                }
                TextField("Contactos", text: $contactos, prompt: Text("correos de autores/coordinación, separados por comas"))
                    .help("Se guardan en el archivo local de contactos (fuera de git) y sirven para encontrar sus correos")
            }
            .formStyle(.grouped)

            HStack {
                Text(tipo == "libro" ? "Capítulos detectados" : "Secciones detectadas").font(.headline)
                if buscando { ProgressView().controlSize(.small) }
                Spacer()
                Button("Volver a detectar") { detectar() }.disabled(carpeta.isEmpty || buscando)
            }
            if let doc = documento {
                Text("Seguimiento sobre el número completo: \(doc). Las secciones toman su clave del nombre de la galerada; si dos son de la misma clase («comunicacion», «comunicacion#2»), van por orden alfabético y en el número cuentan por orden de páginas: compruébalo tras «Revisar en InDesign».")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            List {
                if piezas.isEmpty && !buscando {
                    Text(carpeta.isEmpty ? "Elige la carpeta del trabajo." : "No encuentro ningún .indd en esa carpeta.")
                        .foregroundStyle(.secondary)
                }
                ForEach(piezas) { p in
                    Toggle(isOn: Binding(get: { incluidas.contains(p.id) },
                                         set: { if $0 { incluidas.insert(p.id) } else { incluidas.remove(p.id) } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tipo == "libro" ? "\(p.numero). \((p.carpetas.indd.map { ($0 as NSString).lastPathComponent }) ?? "")"
                                                 : p.titulo)
                            Text(detalle(p)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
            }
            .frame(minHeight: 220)
            if let e = error { Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            HStack {
                Text("Las fases salen sin confirmar; revísalas en la tabla.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancelar") { cerrar() }.keyboardShortcut(.cancelAction)
                Button("Crear") { crear() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(nombre.trimmingCharacters(in: .whitespaces).isEmpty || carpeta.isEmpty || incluidas.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 640, height: 680)
        .onChange(of: tipo) { if !carpeta.isEmpty { detectar() } }
    }

    func detalle(_ p: Pieza) -> String {
        var l: [String] = []
        if let i = p.carpetas.indd { l.append(i) }
        if let k = p.seccion { l.append("sección «\(k)»") }
        if !p.carpetas.originales.isEmpty { l.append("originales: " + p.carpetas.originales.joined(separator: ", ")) }
        if !p.carpetas.correcciones.isEmpty { l.append("correcciones: " + p.carpetas.correcciones.joined(separator: ", ")) }
        l.append("fase: " + p.faseEnum.nombre)
        return l.joined(separator: " · ")
    }

    func elegirCarpeta() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = false
        p.message = "Carpeta del trabajo (la que contiene los .indd y las carpetas de originales)"
        if p.runModal() == .OK, let u = p.url {
            carpeta = u.path
            if nombre.isEmpty { nombre = u.lastPathComponent.capitalized }
            if subcarpetas(u.path).contains(where: { $0.lowercased().hasPrefix("partes") }) { tipo = "libro" }
            detectar()
        }
    }

    func detectar() {
        buscando = true; error = nil
        let c = carpeta, t = tipo
        Task.detached {
            let r = detectarPiezas(carpeta: c, tipo: t)
            await MainActor.run { piezas = r.piezas; documento = r.documento; incluidas = Set(r.piezas.map(\.id)); buscando = false }
        }
    }

    func crear() {
        let id = slug(nombre)
        let url = carpetaTrabajos.appendingPathComponent(id + ".json")
        if FileManager.default.fileExists(atPath: url.path) { error = "Ya existe un trabajo «\(id)»."; return }
        var ps = piezas.filter { incluidas.contains($0.id) }
        for i in ps.indices {
            ps[i].notas = [Nota(fecha: hoy(), texto: "Alta del trabajo; fase propuesta por el disco: \(ps[i].faseEnum.nombre).")]
        }
        let t = Trabajo(nombre: nombre.trimmingCharacters(in: .whitespaces), tipo: tipo, carpeta: carpeta,
                        plantilla: detectarPlantilla(carpeta), documento: documento, paginas: tipo == "periodico" ? 32 : nil,
                        videos: detectarVideos(carpeta), piezas: ps)
        do {
            try FileManager.default.createDirectory(at: carpetaTrabajos, withIntermediateDirectories: true)
            try datosJSON(t).write(to: url, options: .atomic)
        } catch { self.error = "No he podido crear el trabajo: \(error.localizedDescription)"; return }
        let correos = contactos.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace })
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.contains("@") }
        if !correos.isEmpty { almacen.guardarContactos(id, correos) }
        almacen.cargar()
        almacen.indesign[id] = leerCacheInDesign(id)
        almacen.revisar(id)
        alCrear(id)
        cerrar()
    }
}

// MARK: - Hoja «Añadir pieza» (libro o revista)

/// Rutas de una pieza nueva copiadas de la última pieza del trabajo, cambiando su número y su parte
/// («REVISADOS/Capitulo 15» → «REVISADOS/Capitulo 16», «Parte 3/15 SEG 2027.indd» → «Parte 3/16 SEG 2027.indd»).
func rutasSegun(_ t: Trabajo, numero n: Int, parte: Int?) -> Carpetas {
    guard let m = t.piezas.filter({ $0.carpetas.indd != nil }).max(by: { $0.numero < $1.numero }) else { return Carpetas() }
    func cambia(_ s: String) -> String {
        var r = s
        if let rg = try? NSRegularExpression(pattern: "(?<![0-9])0?\(m.numero)(?![0-9])") {
            let ns = r as NSString
            for x in rg.matches(in: r, range: NSRange(location: 0, length: ns.length)).reversed() {
                let largo = x.range.length
                r = (r as NSString).replacingCharacters(in: x.range, with: largo == 2 ? String(format: "%02d", n) : "\(n)")
            }
        }
        if let a = m.parte, let b = parte, a != b { r = r.replacingOccurrences(of: "Parte \(a)", with: "Parte \(b)") }
        // Sin parte (un apartado independiente): fuera la carpeta «Parte N/»
        if let a = m.parte, parte == nil { r = r.replacingOccurrences(of: "Parte \(a)/", with: "") }
        return r
    }
    var c = Carpetas()
    c.originales = m.carpetas.originales.map(cambia)
    c.correcciones = m.carpetas.correcciones.map(cambia)
    c.indd = m.carpetas.indd.map(cambia)
    c.pdfs = m.carpetas.pdfs.map(cambia)
    c.excluirPdfs = []
    return c
}

extension Almacen {
    func anadirPieza(_ doc: String, _ nueva: Pieza) {
        guard let i = indice(doc) else { return }
        let t = documentos[i].trabajo
        var p = nueva
        var id = p.id, k = 1
        while t.piezas.contains(where: { $0.id == id }) { k += 1; id = "\(p.id)-\(k)" }
        p.id = id
        let d = leerDisco(trabajo: t, pieza: p)
        p.fase = (d.faseSugerida ?? .sinOriginal).rawValue
        p.faseConfirmada = false
        p.notas = [Nota(fecha: hoy(), texto: "Añadida desde la app; fase propuesta por el disco: \(p.faseEnum.nombre).")]
        modificar(doc) { $0.piezas.append(p); $0.piezas.sort { $0.numero < $1.numero } }
        revisar(doc)
    }
}

struct HojaNuevaPieza: View {
    @Environment(Almacen.self) private var almacen
    @Environment(\.dismiss) private var cerrar
    let docID: String
    let trabajo: Trabajo
    @State private var titulo = ""
    @State private var numero = 1
    @State private var parte = 0
    @State private var originales = ""
    @State private var correcciones = ""
    @State private var indd = ""
    @State private var pdfs = ""
    @State private var sinNumero = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(trabajo.tipo == "libro" ? "Añadir capítulo o apartado" : "Añadir sección").font(.title2).bold()
            Form {
                TextField("Título", text: $titulo, prompt: Text("Bibliografía recomendada, Índice…"))
                Toggle("Apartado sin número (se muestra y se nombra por el título)", isOn: $sinNumero)
                if !sinNumero {
                    Stepper("Número: \(numero)", value: $numero, in: 1...999)
                        .help("Orden en la tabla y en los nombres de archivo («16 SEG 2027.indd»)")
                }
                if let ps = trabajo.partes, !ps.isEmpty {
                    Picker("Parte", selection: $parte) {
                        Text("Ninguna").tag(0)
                        ForEach(ps, id: \.numero) { Text("\($0.numero). \($0.titulo)").tag($0.numero) }
                    }
                }
                Section {
                    TextField("Originales", text: $originales, prompt: Text("carpeta o archivo; varias, separadas por «;»"))
                    TextField("Correcciones", text: $correcciones)
                    TextField("InDesign", text: $indd)
                    TextField("PDFs", text: $pdfs, prompt: Text("con comodín: «PDFs/16 Monografia SEG 2027*.pdf»"))
                } header: {
                    Text("Rutas dentro de la carpeta del trabajo (copiadas de la última pieza con el número cambiado; no hace falta que existan todavía)")
                        .font(.caption)
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancelar") { cerrar() }.keyboardShortcut(.cancelAction)
                Button("Añadir") { anadir(); cerrar() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(titulo.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 600)
        .onAppear {
            numero = (trabajo.piezas.map(\.numero).max() ?? 0) + 1
            parte = trabajo.piezas.max(by: { $0.numero < $1.numero })?.parte ?? 0
            rellenar()
        }
        .onChange(of: numero) { rellenar() }
        .onChange(of: sinNumero) { if sinNumero { parte = 0 }; rellenar() }
        .onChange(of: titulo) { if sinNumero { rellenar() } }
        .onChange(of: parte) { rellenar() }
    }

    func rellenar() {
        var c = rutasSegun(trabajo, numero: numero, parte: parte == 0 ? nil : parte)
        if sinNumero {
            // Por el título: «REVISADOS/Bibliografía recomendada», «Partes - Capitulos/Bibliografía recomendada.indd»…
            let n = titulo.trimmingCharacters(in: .whitespaces).isEmpty ? "Título" : titulo.trimmingCharacters(in: .whitespaces)
            func dir(_ r: String?) -> String? { r.map { ($0 as NSString).deletingLastPathComponent } }
            c.originales = c.originales.map { "\(($0 as NSString).deletingLastPathComponent)/\(n)" }
            c.correcciones = c.correcciones.map { "\(($0 as NSString).deletingLastPathComponent)/\(n)" }
            if c.correcciones.isEmpty, let o = c.originales.first, o.hasPrefix("REVISADOS/") { c.correcciones = ["CORRECCIONES/\(n)"] }
            c.indd = dir(c.indd).map { $0.isEmpty ? "\(n).indd" : "\($0)/\(n).indd" }
            c.pdfs = c.pdfs.map { d in let x = (d as NSString).deletingLastPathComponent; return x.isEmpty ? "\(n)*.pdf" : "\(x)/\(n)*.pdf" }
        }
        originales = c.originales.joined(separator: "; ")
        correcciones = c.correcciones.joined(separator: "; ")
        indd = c.indd ?? ""
        pdfs = c.pdfs.joined(separator: "; ")
    }

    func anadir() {
        func lista(_ s: String) -> [String] {
            s.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        let t = titulo.trimmingCharacters(in: .whitespaces)
        let n = sinNumero ? (trabajo.piezas.map(\.numero).max() ?? 0) + 1 : numero
        var p = Pieza(id: trabajo.tipo == "libro" && !sinNumero ? String(format: "%02d", n) : slug(t), numero: n, titulo: t,
                      fase: Fase.sinOriginal.rawValue, carpetas: Carpetas())
        if sinNumero { p.sinNumero = true }
        p.parte = parte == 0 ? nil : parte
        p.carpetas.originales = lista(originales)
        p.carpetas.correcciones = lista(correcciones)
        let i = indd.trimmingCharacters(in: .whitespaces)
        p.carpetas.indd = i.isEmpty ? nil : i
        p.carpetas.pdfs = lista(pdfs)
        p.carpetas.excluirPdfs = []
        p.correo = Correo()
        almacen.anadirPieza(docID, p)
    }
}
