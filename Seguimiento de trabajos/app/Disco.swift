// Estado automático de cada pieza leído del disco (sin abrir InDesign ni Mail, sin modificar nada):
// Word vigente, correcciones (y cuáles son nuevas), .indd (plantilla vacía, abierto), último PDF y vídeos.
import Foundation
import Darwin

struct ArchivoDisco: Hashable {
    let ruta: String         // relativa a la carpeta del trabajo
    let fecha: Date
    let tamano: Int
    var nombre: String { (ruta as NSString).lastPathComponent }
}

struct EstadoDisco: Hashable {
    var word: ArchivoDisco?
    var correcciones: [ArchivoDisco] = []
    var correccionesNuevas: [ArchivoDisco] = []
    var indd: ArchivoDisco?
    var inddPlantilla = false
    var inddAbierto = false
    var pdf: ArchivoDisco?
    var pdfVersion: String?
    var videos: [String] = []
    /// Referencias a otros capítulos en el Word vigente
    var referenciasWord: [ReferenciaCap] = []
    /// Fecha del vídeo pendiente más nuevo (para ver si un correo mío posterior ya mandó sus enlaces)
    var videoMasNuevo: Date?
    /// Pasos de Crear Publicación hechos: [paso: fecha]
    var pasos: [String: Date] = [:]
    /// Sección del número de una revista: el .indd es el del número, compartido con las demás secciones,
    /// y su fecha no dice nada de esta sección (cualquier cambio en otra la movería).
    var inddCompartido = false
    /// Periódico: anuncio (el original es cualquier archivo y las fases son las abreviadas)
    var publicidad = false
    /// Fecha que marca «lo último que hice»: el .indd (si no es la plantilla) o el último PDF.
    /// Con el .indd compartido, solo el último PDF de la sección.
    var referencia: Date? {
        if inddCompartido { return pdf?.fecha }
        return [inddPlantilla ? nil : indd?.fecha, pdf?.fecha].compactMap { $0 }.max()
    }
    /// El .indd se ha tocado después del último PDF (más de 10 minutos). No vale con el .indd compartido.
    var cambiosSinEnviar: Bool {
        guard !inddCompartido, let i = indd, !inddPlantilla, let p = pdf else { return false }
        return i.fecha.timeIntervalSince(p.fecha) > 600
    }
    var wordNuevo: Bool {
        guard let w = word, let r = referencia else { return false }
        return w.fecha > r
    }

    /// Fase a la que la pieza llega sola, sin preguntar: solo el principio del trabajo, que el disco
    /// dice sin dudas (Word recibido → Galerada → Maquetado). Con el motivo, para la nota.
    /// `fecha`: la del paso de Crear publicación (nil si sale del .indd o del Word).
    var faseMinima: (fase: Fase, motivo: String, fecha: Date?)? {
        if publicidad || inddCompartido { return nil }
        if let f = pasos["cierre"] { return (.enMaquetacion, "«Finalizar» hecho en Crear publicación", f) }
        if let f = pasos["galerada"] { return (.galerada, "galerada hecha en Crear publicación", f) }
        if indd != nil && !inddPlantilla { return (.galerada, "el .indd ya está maquetado", nil) }
        if word != nil { return (.wordRecibido, "hay Word", nil) }
        return nil
    }

    /// Fase que sugiere el disco (nil si el disco no dice nada claro).
    var faseSugerida: Fase? {
        if publicidad {
            if indd != nil && !inddPlantilla { return .enMaquetacion }
            return word != nil ? .wordRecibido : .sinOriginal
        }
        if indd == nil || inddPlantilla { return word == nil ? .sinOriginal : .wordRecibido }
        if !correccionesNuevas.isEmpty || wordNuevo { return .correccionesRecibidas }
        return nil
    }
}

/// Carpeta de vídeos del trabajo (relativa). Admite comodín en el nombre («Videos SEG (Para subir*)»)
/// para que siga valiendo si se renombra («… (Para subir-NUEVOS)»); si casan varias, la más reciente.
func carpetaVideos(_ t: Trabajo) -> String? {
    guard let v = t.videos else { return nil }
    guard v.contains("*") || v.contains("?") else { return v }
    let padre = (v as NSString).deletingLastPathComponent
    let dir = (t.carpeta as NSString).appendingPathComponent(padre)
    let pat = (v as NSString).lastPathComponent.precomposedStringWithCanonicalMapping
    let fm = FileManager.default
    let casan = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter { n in
        var esDir: ObjCBool = false
        return fnmatch(pat, n.precomposedStringWithCanonicalMapping, 0) == 0
            && fm.fileExists(atPath: (dir as NSString).appendingPathComponent(n), isDirectory: &esDir) && esDir.boolValue
    }
    func fecha(_ n: String) -> Date {
        (try? fm.attributesOfItem(atPath: (dir as NSString).appendingPathComponent(n)))?[.modificationDate] as? Date ?? .distantPast
    }
    return casan.max { fecha($0) < fecha($1) }.map { (padre as NSString).appendingPathComponent($0) }
}

/// Nombres (normalizados, ver nombreVideo) de los vídeos que hay en esas carpetas del trabajo, recursivo
func nombresEnDisco(_ t: Trabajo, _ rutas: [String]) -> Set<String> {
    var r = Set<String>()
    for rel in rutas {
        let dir = (t.carpeta as NSString).appendingPathComponent(rel)
        let e = FileManager.default.enumerator(atPath: dir)
        while let n = e?.nextObject() as? String {
            let nombre = (n as NSString).lastPathComponent
            if extensionesVideo.contains((nombre as NSString).pathExtension.lowercased()) { r.insert(nombreVideo(nombre)) }
        }
    }
    return r
}

/// «CAP 3. V5.docx» → «V5»; sin número → nil
func versionEn(_ nombre: String) -> String? {
    guard let r = nombre.range(of: #"(?i)(?<![A-Za-z])V ?(\d+)(?!\d)"#, options: .regularExpression) else { return nil }
    return "V" + nombre[r].filter(\.isNumber)
}

private let extensionesWord: Set<String> = ["doc", "docx", "rtf", "odt"]

private func archivo(_ url: URL, base: String) -> ArchivoDisco? {
    guard let v = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]),
          v.isRegularFile == true else { return nil }
    var rel = url.path
    if rel.hasPrefix(base + "/") { rel.removeFirst(base.count + 1) }
    return ArchivoDisco(ruta: rel, fecha: v.contentModificationDate ?? .distantPast, tamano: v.fileSize ?? 0)
}

private func esBasura(_ n: String) -> Bool {
    n.hasPrefix(".") || n.hasPrefix("~$") || n.hasPrefix("~") && n.hasSuffix(".idlk") || n == "Icon\r"
}

/// Archivos de una ruta: si es carpeta, todo lo que contiene (recursivo); si es archivo, él mismo.
private func archivos(en rel: String, base: String) -> [ArchivoDisco] {
    let fm = FileManager.default
    let completa = (base as NSString).appendingPathComponent(rel)
    var esDir: ObjCBool = false
    guard fm.fileExists(atPath: completa, isDirectory: &esDir) else { return [] }
    if !esDir.boolValue { return archivo(URL(fileURLWithPath: completa), base: base).map { [$0] } ?? [] }
    var r: [ArchivoDisco] = []
    let e = fm.enumerator(at: URL(fileURLWithPath: completa),
                          includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey],
                          options: [.skipsHiddenFiles, .skipsPackageDescendants])
    while let u = e?.nextObject() as? URL {
        if esBasura(u.lastPathComponent) { continue }
        if let a = archivo(u, base: base) { r.append(a) }
    }
    return r
}

/// «PDFs/03 Monografia SEG 2027*.pdf» → archivos que casan (el comodín solo en el nombre).
private func patron(_ rel: String, base: String) -> [ArchivoDisco] {
    guard rel.contains("*") || rel.contains("?") else { return archivos(en: rel, base: base) }
    let dir = (base as NSString).appendingPathComponent((rel as NSString).deletingLastPathComponent)
    let pat = (rel as NSString).lastPathComponent
    let nombres = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
    // En forma compuesta los dos: el servidor puede guardar «í» descompuesta
    let patC = pat.precomposedStringWithCanonicalMapping
    return nombres.filter { !esBasura($0) && fnmatch(patC, $0.precomposedStringWithCanonicalMapping, 0) == 0 }
        .compactMap { archivo(URL(fileURLWithPath: (dir as NSString).appendingPathComponent($0)), base: base) }
}

func leerDisco(trabajo t: Trabajo, pieza p: Pieza, recorrido: [String: [String: Date]] = [:]) -> EstadoDisco {
    let base = t.carpeta
    var e = EstadoDisco()
    // El periódico: solo los pasos de su .indd de página (su número de entrada no es un «Capitulo N.indd»)
    e.pasos = pasosDe(p, recorrido, periodico: t.tipo == "periodico")

    // Word vigente: el más reciente de las carpetas de originales
    let originales = p.carpetas.originales.flatMap { patron($0, base: base) }
    e.publicidad = p.publicidad == true
    let words = originales.filter { extensionesWord.contains(($0.nombre as NSString).pathExtension.lowercased()) }
    // Mismo nombre en .doc y .docx: vale el .docx. Empate de fecha: gana el que lleva versión («V6»).
    let docx = Set(words.filter { $0.nombre.lowercased().hasSuffix(".docx") }.map { ($0.ruta as NSString).deletingPathExtension.lowercased() })
    let candidatos = words.filter { w in
        !(w.nombre.lowercased().hasSuffix(".doc") && docx.contains((w.ruta as NSString).deletingPathExtension.lowercased()))
    }
    // Publicidad, o periódico sin Word (una nota de prensa en PDF): vale cualquier original
    let cualquiera = e.publicidad || (t.tipo == "periodico" && candidatos.isEmpty)
    e.word = cualquiera ? originales.max { $0.fecha < $1.fecha } : candidatos.max { a, b in
        let fa = a.fecha.timeIntervalSince1970.rounded(), fb = b.fecha.timeIntervalSince1970.rounded()
        if abs(fa - fb) > 60 { return fa < fb }
        return (versionEn(a.nombre) == nil ? 0 : 1) < (versionEn(b.nombre) == nil ? 0 : 1)
    }

    if let w = e.word, ["doc", "docx", "rtf", "odt"].contains((w.nombre as NSString).pathExtension.lowercased()) {
        e.referenciasWord = referenciasWord((base as NSString).appendingPathComponent(w.ruta), fecha: w.fecha)
    }

    // InDesign
    e.inddCompartido = p.seccion != nil && t.documento != nil
    if let rel = t.inddDe(p) {
        // Con comodín («PAGINA * Historia.indd», periódico): el más reciente que case
        e.indd = rel.contains("*") ? patron(rel, base: base).max { $0.fecha < $1.fecha }
                                   : archivo(URL(fileURLWithPath: (base as NSString).appendingPathComponent(rel)), base: base)
        if let i = e.indd {
            let completa = (base as NSString).appendingPathComponent(i.ruta)
            if let pl = t.plantilla, let b = archivo(URL(fileURLWithPath: (base as NSString).appendingPathComponent(pl)), base: base) {
                e.inddPlantilla = Double(i.tamano) <= Double(b.tamano) * 1.05
            }
            // Bloqueo de InDesign: «~08 seg 2027~g)ik_v.idlk» junto al documento
            let dir = (completa as NSString).deletingLastPathComponent
            let raiz = "~" + ((i.nombre as NSString).deletingPathExtension).lowercased()
            let otros = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
            e.inddAbierto = otros.contains { n in
                let l = n.lowercased()
                return l.hasSuffix(".idlk") && l.hasPrefix(raiz + "~")
            }
        }
    }

    // Último PDF (por fecha), quitando los excluidos
    let excluir = Set(p.carpetas.excluirPdfs ?? [])
    let pdfs = p.carpetas.pdfs.flatMap { patron($0, base: base) }.filter { !excluir.contains($0.ruta) }
    e.pdf = pdfs.max { $0.fecha < $1.fecha }
    if let pdf = e.pdf { e.pdfVersion = versionEn(pdf.nombre) ?? "V1" }

    // Correcciones y cuáles son posteriores a lo último que hice
    e.correcciones = p.carpetas.correcciones.flatMap { patron($0, base: base) }.sorted { $0.fecha > $1.fecha }
    if let r = e.referencia {
        e.correccionesNuevas = e.correcciones.filter { $0.fecha > r }
    } else {
        e.correccionesNuevas = e.correcciones
    }

    // Vídeos pendientes de subir: «CAP 4. VIDEO…», «CAP11. VIDEO…» o una subcarpeta «Capitulo 3»
    if let v = carpetaVideos(t), p.sinNumero != true {
        let dir = (base as NSString).appendingPathComponent(v)
        let marca = p.videosEnviados.flatMap { formatoAtendido.date(from: $0) }
        // Un vídeo cuenta si es posterior a la marca «dados por subidos»
        func cuenta(_ ruta: String) -> Bool {
            let f = (try? FileManager.default.attributesOfItem(atPath: ruta))?[.modificationDate] as? Date ?? .distantPast
            guard f > (marca ?? .distantPast) else { return false }
            e.videoMasNuevo = max(e.videoMasNuevo ?? .distantPast, f)
            return true
        }
        let n = p.numero
        let archivoCap = #"(?i)^CAP\.?\s*0*\#(n)(?!\d)"#
        let carpetaCap = #"(?i)^Cap[ií]tulo\s*0*\#(n)(?!\d)"#
        for nombre in ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).sorted() where !esBasura(nombre) {
            let ruta = (dir as NSString).appendingPathComponent(nombre)
            var esDir: ObjCBool = false
            FileManager.default.fileExists(atPath: ruta, isDirectory: &esDir)
            if esDir.boolValue {
                if nombre.range(of: carpetaCap, options: .regularExpression) != nil {
                    let dentro = (try? FileManager.default.contentsOfDirectory(atPath: ruta)) ?? []
                    e.videos += dentro.filter { !esBasura($0) && cuenta((ruta as NSString).appendingPathComponent($0)) }
                        .sorted().map { "\(nombre)/\($0)" }
                }
            } else if nombre.range(of: archivoCap, options: .regularExpression) != nil, cuenta(ruta) {
                e.videos.append(nombre)
            }
        }
    }
    return e
}

func carpetaMontada(_ t: Trabajo) -> Bool { FileManager.default.fileExists(atPath: t.carpeta) }
