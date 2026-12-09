// recortar <pdf publicado> <prefijo, p. ej. Rec_IA2025_> <carpeta de salida> [--de-verdad]
import PDFKit; import Foundation
let a = CommandLine.arguments
let d = PDFDocument(url: URL(fileURLWithPath: a[1]))!; let prefijo = a[2]; let salida = a[3]
let hacer = a.contains("--de-verdad")
var marcas: [(Int, String)] = []
if let r = d.outlineRoot { for i in 0..<r.numberOfChildren { let c = r.child(at: i)!
  if let p = c.destination?.page, let m = (c.label ?? "").range(of: #"\d+(\.\d+)?"#, options: .regularExpression) {
    marcas.append((d.index(for: p), String((c.label ?? "")[m]))) } } }
func recuadro(_ i: Int) -> String? { marcas.filter { $0.0 <= i }.last?.1 }
var docs: [String: (PDFDocument, Int)] = [:]; var orden: [String] = []
for i in 0..<d.pageCount {
  let pg = d.page(at: i)!; let caja = pg.bounds(for: .cropBox)
  guard let todo = pg.selection(for: caja) else { continue }
  let lineas = todo.selectionsByLine().compactMap { s -> (String, CGRect)? in
    let t = (s.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : (t, s.bounds(for: pg)) }
    .sorted { $0.1.maxY > $1.1.maxY }
  for (k, l) in lineas.enumerated() {
    guard let m = l.0.range(of: #"^(\S{1,2}\s+)?(Cuadro|Table)\s+(\d+)\b(?=\s*(\(cont[^)]*\))?\s*$)"#, options: .regularExpression) else { continue }
    let num = l.0[m].components(separatedBy: .whitespaces).last!
    let cont = (lineas[k...].prefix(3).map { $0.0 }.joined(separator: " ").range(of: #"\(cont(\.|'d)\)"#, options: .regularExpression) != nil)
    // hacia abajo: hasta un hueco grande después de FUENTE/SOURCE, o el pie de página
    var ultimo = l.1; var fuente = false; var arriba = l.1.maxY
    for j in (k + 1)..<lineas.count {
      let x = lineas[j]
      if x.1.minY < caja.minY + 0.07 * caja.height { break }   // pie
      if fuente && ultimo.minY - x.1.maxY > 14 { break }
      if !fuente && ultimo.minY - x.1.maxY > 60 { break }
      if x.0.range(of: #"^(FUENTES?|SOURCES?|NOTA|NOTE)S?\b"#, options: .regularExpression) != nil { fuente = true }
      ultimo = x.1
    }
    let xs = lineas.filter { $0.1.maxY <= arriba + 1 && $0.1.minY >= ultimo.minY - 1 }.map { $0.1 }
    // a lo ancho, la mancha de texto de toda la página (las tablas llegan hasta su borde y las cifras no)
    let cuerpo = lineas.filter { $0.1.minY > caja.minY + 0.07 * caja.height && $0.1.maxY < caja.maxY - 0.12 * caja.height }.map { $0.1 }
    let x0 = min(xs.map { $0.minX }.min()!, cuerpo.map { $0.minX }.min() ?? 1e9) - 10
    let x1 = max(xs.map { $0.maxX }.max()!, cuerpo.map { $0.maxX }.max() ?? 0) + 14
    let rect = CGRect(x: x0, y: ultimo.minY - 14, width: x1 - x0, height: arriba + 10 - (ultimo.minY - 14))
    guard let rec = recuadro(i) else { continue }
    let nombre = "\(prefijo)\(rec)_C\(num)" + (cont ? "_cont" : "")
    let copia = pg.copy() as! PDFPage
    copia.setBounds(rect, for: .cropBox); copia.setBounds(rect, for: .mediaBox)
    if let (doc, ult) = docs[nombre], ult == i - 1 {
      // el mismo cuadro sigue en la página siguiente: una página más del mismo PDF
      doc.insert(copia, at: doc.pageCount); docs[nombre] = (doc, i)
      print("p\(i + 1)   + página 2 de \(nombre).pdf  \(Int(rect.height / 72 * 25.4)) mm\(fuente ? "" : "  ¡SIN FUENTE!")")
    } else if docs[nombre] != nil {
      print("p\(i + 1) ¡\(nombre) REPETIDO, no se guarda!")
    } else {
      let doc = PDFDocument(); doc.insert(copia, at: 0); docs[nombre] = (doc, i); orden.append(nombre)
      print("p\(i + 1) \(nombre).pdf  \(Int(rect.height / 72 * 25.4)) mm de alto\(fuente ? "" : "  (sigue)")")
    }
    arriba = 0
  }
}

if hacer { for n in orden { docs[n]!.0.write(to: URL(fileURLWithPath: salida + "/" + n + ".pdf")) } }
print("\(orden.count) cuadros")
