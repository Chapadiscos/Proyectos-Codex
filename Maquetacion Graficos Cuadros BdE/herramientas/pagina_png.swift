// Primera página de un PDF → PNG (para comparar el Excel maquetado con el .ai).
// Uso: swift pagina_png.swift <entrada.pdf> <salida.png> [escala, 300 % por defecto]
import AppKit
import PDFKit

let args = CommandLine.arguments
guard args.count >= 3, let doc = PDFDocument(url: URL(fileURLWithPath: args[1])), let pagina = doc.page(at: 0) else {
    print("No puedo abrir el PDF"); exit(1)
}
let escala = args.count > 3 ? (Double(args[3]) ?? 3) : 3
let caja = pagina.bounds(for: .mediaBox)
let img = pagina.thumbnail(of: NSSize(width: caja.width * escala, height: caja.height * escala), for: .mediaBox)
guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else { print("No puedo hacer el PNG"); exit(1) }
try png.write(to: URL(fileURLWithPath: args[2]))
