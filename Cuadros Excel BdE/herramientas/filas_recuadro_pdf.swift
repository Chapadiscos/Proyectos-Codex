// filas_pdf <pdf> : filas del cuerpo del cuadro (página 1) de un recuadro publicado, por geometría: bandas de la primera
// columna de cifras separadas por líneas. Por fila: texto y sangría de la primera columna, letra, fondo, alto y la línea
// de debajo en la primera columna y en las cifras (blanca / oscura / ninguna)
import PDFKit; import AppKit
let a = CommandLine.arguments; let d = PDFDocument(url: URL(fileURLWithPath: a[1]))!; let pg = d.page(at: 0)!
let r = pg.bounds(for: .cropBox); let k: CGFloat = 6
let W = Int(r.width*k), H = Int(r.height*k)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext; NSColor.white.set(); NSRect(x:0,y:0,width:CGFloat(W),height:CGFloat(H)).fill()
ctx.scaleBy(x: k, y: k); ctx.translateBy(x: -r.minX, y: -r.minY); pg.draw(with: .cropBox, to: ctx); NSGraphicsContext.restoreGraphicsState()
typealias C3 = (Int, Int, Int)
func px(_ x: CGFloat, _ y: CGFloat) -> C3 {
  let xi = max(0, min(W-1, Int((x - r.minX)*k))), yi = max(0, min(H-1, Int((r.maxY - y)*k)))
  let c = rep.colorAt(x: xi, y: yi)!.usingColorSpace(.deviceRGB)!
  return (Int(round(c.redComponent*255)), Int(round(c.greenComponent*255)), Int(round(c.blueComponent*255))) }
func hx(_ c: C3) -> String { String(format: "%02X%02X%02X", c.0, c.1, c.2) }
func igual(_ a: C3, _ b: C3, _ t: Int = 4) -> Bool { abs(a.0-b.0) <= t && abs(a.1-b.1) <= t && abs(a.2-b.2) <= t }
let pag = px(r.minX + 3, r.maxY - 3)
func gris(_ c: C3) -> Bool { abs(c.0-c.1) < 5 && abs(c.1-c.2) < 5 && c.0 > 215 && c.0 < 250 && !igual(c, pag, 1) }
let paso = 1 / k
// 1) cabecera: primer tramo azulado/rosado que no es la página ni gris, recorriendo la página por el centro
var y = r.maxY - 3; var cabFin: CGFloat = -1
for fx in [0.5, 0.6, 0.7, 0.8, 0.9, 0.95] { let xMed = r.minX + r.width * CGFloat(fx); y = r.maxY - 3
  while y > r.minY { let c = px(xMed, y); if !igual(c, pag, 6) && !gris(c) && c.0 + c.1 + c.2 > 450 && c.0 + c.1 + c.2 < 735 {
      var y2 = y; while y2 > r.minY && igual(px(xMed, y2), c, 6) { y2 -= paso }; if y - y2 > 6 { cabFin = max(cabFin, y2); break } else { y = y2 } }
    y -= paso } }
// 2) primera columna: gris de la primera fila bajo la cabecera
var yFila = cabFin - 5; var x0: CGFloat = r.minX; var x1: CGFloat = r.minX
for dy in stride(from: 3.0, to: 80.0, by: 1.0) { yFila = cabFin - CGFloat(dy)
  var x = r.minX + 1; while x < r.maxX && !gris(px(x, yFila)) { x += 0.25 }; if x >= r.maxX - 5 { continue }
  x0 = x; while x < r.maxX && (gris(px(x, yFila)) || px(x, yFila).0 < 150) { x += 0.25 }; x1 = x; if x1 - x0 > 30 { break } }
// 3) bandas en la vertical de las cifras (x1 + 2,5): tramos de fondo separados por líneas
let xd = x1 + 2.5, xc = x1 - 1.5
// la cabecera, otra vez en la vertical de las cifras: el último tramo de color antes del cuerpo
do { var yy = r.maxY - 3; var fin: CGFloat = -1
  while yy > cabFin - 40 { let c = px(xd, yy); if !igual(c, pag, 6) && !gris(c) && c.0 + c.1 + c.2 > 450 && c.0 + c.1 + c.2 < 735 {
      var y2 = yy; while y2 > r.minY && igual(px(xd, y2), c, 6) { y2 -= paso }; if yy - y2 > 6 { fin = y2 }; yy = y2 }
    yy -= paso }
  if fin > 0 { cabFin = fin } }
var bandas: [(CGFloat, CGFloat)] = []; y = cabFin - 0.3; var ini: CGFloat? = nil; var vacio: CGFloat = 0
while y > r.minY + 2 { let c = px(xd, y); let fondo = igual(c, pag, 3)
  if fondo { if ini == nil { ini = y }; vacio += paso } else { if let i = ini, i - y > 4 { bandas.append((i, y + paso)) }; ini = nil; vacio = 0 }
  // fin del cuadro: la primera columna deja de ser gris durante 3 pt
  var finGris = true; for dy in stride(from: 0.0, to: 3.0, by: 0.5) { if gris(px(xc, y - CGFloat(dy))) || px(xc, y - CGFloat(dy)).0 < 200 { finGris = false; break } }
  if finGris && bandas.count > 0 && ini != nil { if let i = ini, i - y > 4 { bandas.append((i, y)) }; break }
  y -= paso }
func linea(_ x: CGFloat, _ yA: CGFloat, _ yB: CGFloat, _ base: C3) -> String {
  var blanca = false, oscura = false, grisL = false; var yy = yA; let lb = base.0 + base.1 + base.2
  while yy >= yB { let c = px(x, yy); let l = c.0 + c.1 + c.2
    if l < 600 { oscura = true } else if l > lb + 6 { blanca = true } else if l < lb - 25 { grisL = true }; yy -= paso }
  return oscura ? "oscura" : (blanca ? "blanca" : (grisL ? "gris" : "-")) }
var filas: [[String: Any]] = []
for (i, b) in bandas.enumerated() {
  let rect = CGRect(x: x0, y: b.1, width: x1 - x0, height: b.0 - b.1)
  let sel = pg.selection(for: rect); let t = (sel?.string ?? "").replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
  var fuente = "?"; if let at = sel?.attributedString, at.length > 0, let f = at.attribute(.font, at: 0, effectiveRange: nil) as? NSFont { fuente = f.fontName }
  let sb = sel?.bounds(for: pg) ?? .zero
  let f1 = px(x0 + 0.8, (b.0 + b.1) / 2)
  // sangría: primer píxel oscuro de la fila en la primera columna
  var xt = x0 + 0.3; var hallado = false
  while xt < x1 && !hallado { var yy = b.0 - 0.5; while yy > b.1 + 0.5 { let c = px(xt, yy); if c.0 + c.1 + c.2 < 380 { hallado = true; break }; yy -= paso }; if !hallado { xt += paso } }
  _ = sb
  var fila: [String: Any] = ["t": t, "sangria": Double(xt - x0), "fuente": fuente, "fondo": hx(f1), "alto": Double(b.0 - b.1)]
  if i + 1 < bandas.count { let yA = b.1, yB = bandas[i+1].0
    fila["linea1"] = linea(xc, yA + 0.5, yB - 0.5, f1); fila["linead"] = linea(xd, yA, yB, pag) }
  filas.append(fila) }
let out = try! JSONSerialization.data(withJSONObject: ["cabFin": Double(cabFin), "bandas": bandas.map { [Double($0.0), Double($0.1)] }, "pagina": hx(pag), "x0": Double(x0), "x1": Double(x1), "filas": filas], options: [])
print(String(data: out, encoding: .utf8)!)
