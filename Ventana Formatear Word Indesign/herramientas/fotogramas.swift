// Fotogramas de un vídeo para la imagen del videoartículo (formatear/videoarticulo.py), con
// AVFoundation y CoreGraphics: así el motor no necesita ffmpeg ni librerías de Python (la app
// lanza Python aislado, «-I», sin los paquetes del usuario). Usos:
//   fotogramas analizar <vídeo> <segundo> [<segundo> …]
//     «duracion <s> <ancho> <alto>» y, por cada segundo, «f <s> <media> <desviación> <filas con texto>»
//     (en grises 0–255; filas con texto = filas, una de cada dos, con 10 o más trazos claros
//     (>180) de 1 a 7 px: subtítulos y rótulos incrustados)
//   fotogramas captura <vídeo> <segundo> <ancho> <alto> <salida.png>
//     el fotograma sin las barras negras de los bordes, escalado para llenar ancho×alto y
//     recortado centrado; saca «bandas <izq> <arr> <der> <abj> escala <e> perdido <%>»
import AVFoundation
import AppKit

let args = CommandLine.arguments
func uso() -> Never {
    print("uso: fotogramas analizar <vídeo> <segundo>… | fotogramas captura <vídeo> <segundo> <ancho> <alto> <salida.png>")
    exit(2)
}
guard args.count >= 3 else { uso() }
let asset = AVURLAsset(url: URL(fileURLWithPath: args[2]))
guard let pista = asset.tracks(withMediaType: .video).first else { print("ERROR sin pista de vídeo"); exit(1) }
let tam = pista.naturalSize.applying(pista.preferredTransform)
print("duracion", CMTimeGetSeconds(asset.duration), Int(abs(tam.width)), Int(abs(tam.height)))
let gen = AVAssetImageGenerator(asset: asset)
gen.appliesPreferredTrackTransform = true
gen.requestedTimeToleranceBefore = .zero
gen.requestedTimeToleranceAfter = .zero

func fotograma(_ t: Double) -> CGImage? {
    try? gen.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil)
}

// Píxeles RGBA de 8 bits
struct Pixeles {
    let w: Int, h: Int
    var d: [UInt8]
    init(_ img: CGImage) {
        w = img.width; h = img.height
        d = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &d, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    // Gris como el modo «L» (ITU-R 601)
    func gris(_ x: Int, _ y: Int) -> Double {
        let i = (y * w + x) * 4
        return 0.299 * Double(d[i]) + 0.587 * Double(d[i + 1]) + 0.114 * Double(d[i + 2])
    }
}

func filasConTexto(_ p: Pixeles, umbral: Double = 180) -> Int {
    var n = 0
    for y in stride(from: 0, to: p.h, by: 2) {
        var trazos = 0, largo = 0
        for x in 0..<p.w {
            if p.gris(x, y) > umbral { largo += 1 } else {
                if largo >= 1 && largo <= 7 { trazos += 1 }
                largo = 0
            }
        }
        if trazos >= 10 { n += 1 }
    }
    return n
}

switch args[1] {
case "analizar":
    for t in args.dropFirst(3).compactMap({ Double($0) }) {
        guard let img = fotograma(t) else { print("ERROR", t); continue }
        let p = Pixeles(img)
        var s = 0.0, s2 = 0.0
        for y in 0..<p.h { for x in 0..<p.w { let g = p.gris(x, y); s += g; s2 += g * g } }
        let n = Double(p.w * p.h), media = s / n
        let desv = (max(0, s2 / n - media * media)).squareRoot()
        print("f", String(format: "%.2f %.2f %.2f", t, media, desv), filasConTexto(p))
    }
case "captura":
    guard args.count == 7, let t = Double(args[3]), let ancho = Int(args[4]), let alto = Int(args[5]),
          let img = fotograma(t) else { uso() }
    let p = Pixeles(img)
    // Barras negras: columnas y filas de media < 24 (el negro del vídeo puede salir a 16), hasta un 10 % por lado
    func mediaCol(_ x: Int) -> Double { var s = 0.0; for y in 0..<p.h { s += p.gris(x, y) }; return s / Double(p.h) }
    func mediaFila(_ y: Int) -> Double { var s = 0.0; for x in 0..<p.w { s += p.gris(x, y) }; return s / Double(p.w) }
    var x0 = 0, x1 = p.w, y0 = 0, y1 = p.h
    while Double(x0) < Double(p.w) * 0.1 && mediaCol(x0) < 24 { x0 += 1 }
    while Double(p.w - x1) < Double(p.w) * 0.1 && mediaCol(x1 - 1) < 24 { x1 -= 1 }
    while Double(y0) < Double(p.h) * 0.1 && mediaFila(y0) < 24 { y0 += 1 }
    while Double(p.h - y1) < Double(p.h) * 0.1 && mediaFila(y1 - 1) < 24 { y1 -= 1 }
    if (x0, y0, x1, y1) != (0, 0, p.w, p.h) {      // tres píxeles más: el borde de la barra va fundido
        if x0 > 0 { x0 += 3 }; if y0 > 0 { y0 += 3 }
        if x1 < p.w { x1 -= 3 }; if y1 < p.h { y1 -= 3 }
    }
    // CGImage.cropping cuenta desde arriba a la izquierda
    let recorte = img.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0))!
    let cw = Double(x1 - x0), ch = Double(y1 - y0)
    let e = max(Double(ancho) / cw, Double(alto) / ch)
    let gw = (cw * e).rounded(), gh = (ch * e).rounded()
    let perdido = 100 * (1 - Double(ancho * alto) / (gw * gh))
    let ctx = CGContext(data: nil, width: ancho, height: alto, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.draw(recorte, in: CGRect(x: -((gw - Double(ancho)) / 2).rounded(.down), y: -((gh - Double(alto)) / 2).rounded(.down),
                                 width: gw, height: gh))
    let datos = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
    do { try datos.write(to: URL(fileURLWithPath: args[6])) } catch { print("ERROR", error); exit(1) }
    print("bandas", x0, y0, p.w - x1, p.h - y1, "escala", String(format: "%.3f", e), "perdido", String(format: "%.2f", perdido))
default:
    uso()
}
