// Dibuja el icono de Maquetacion Excels BdE (fondo azul oscuro y un gráfico de líneas en blanco y naranja)
// en la carpeta .iconset que se le pasa; compilar_app.sh lo convierte en icono.icns con iconutil.
import AppKit

let destino = CommandLine.arguments[1]
// Azul oscuro (#1F3A5F), para distinguirla de las apps de Gráficos y Cuadros
let verdeExcel = NSColor(red: 31 / 255, green: 58 / 255, blue: 95 / 255, alpha: 1)

func dibujar(_ lado: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: lado, pixelsHigh: lado, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(lado)
    // El margen y el redondeo de los iconos de macOS
    let forma = NSBezierPath(roundedRect: NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8),
                             xRadius: s * 0.18, yRadius: s * 0.18)
    verdeExcel.setFill()
    forma.fill()
    // Un gráfico de líneas: rejilla fina, ejes y dos series con sus puntos
    let x0 = s * 0.24, x1 = s * 0.78, y0 = s * 0.25, y1 = s * 0.75
    let fino = max(1, s * 0.008)
    NSColor.white.withAlphaComponent(0.25).setStroke()
    for i in 1...3 {
        let y = y0 + (y1 - y0) * CGFloat(i) / 3
        let g = NSBezierPath(); g.move(to: NSPoint(x: x0, y: y)); g.line(to: NSPoint(x: x1, y: y))
        g.lineWidth = fino; g.stroke()
    }
    NSColor.white.setStroke()
    let ejes = NSBezierPath()
    ejes.move(to: NSPoint(x: x0, y: y1)); ejes.line(to: NSPoint(x: x0, y: y0)); ejes.line(to: NSPoint(x: x1, y: y0))
    ejes.lineWidth = max(1, s * 0.018); ejes.lineCapStyle = .round; ejes.stroke()
    func serie(_ v: [CGFloat], _ color: NSColor, _ grosor: CGFloat, puntos: Bool) {
        let pts = v.enumerated().map { i, f in
            NSPoint(x: x0 + s * 0.05 + (x1 - x0 - s * 0.08) * CGFloat(i) / CGFloat(v.count - 1), y: y0 + (y1 - y0) * f)
        }
        let l = NSBezierPath(); l.move(to: pts[0]); pts.dropFirst().forEach { l.line(to: $0) }
        l.lineWidth = max(1, s * grosor); l.lineJoinStyle = .round; l.lineCapStyle = .round
        color.setStroke(); l.stroke()
        if puntos && s >= 64 {
            color.setFill()
            let r = s * 0.025
            pts.forEach { NSBezierPath(ovalIn: NSRect(x: $0.x - r, y: $0.y - r, width: 2 * r, height: 2 * r)).fill() }
        }
    }
    // Naranja BdE suave para la segunda serie
    serie([0.30, 0.45, 0.38, 0.62, 0.55, 0.80], NSColor(red: 1, green: 0.72, blue: 0.45, alpha: 1), 0.022, puntos: false)
    serie([0.12, 0.28, 0.22, 0.40, 0.58, 0.68], .white, 0.026, puntos: true)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for lado in [16, 32, 128, 256, 512] {
    try! dibujar(lado).write(to: URL(fileURLWithPath: "\(destino)/icon_\(lado)x\(lado).png"))
    try! dibujar(lado * 2).write(to: URL(fileURLWithPath: "\(destino)/icon_\(lado)x\(lado)@2x.png"))
}
