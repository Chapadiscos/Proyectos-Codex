// Fotogramas exactos de un vídeo (AVFoundation; no hace falta ffmpeg), para la imagen del
// videoartículo (formatear/videoarticulo.py). Uso:
//   fotogramas <vídeo> <carpeta de salida> <segundo> [<segundo> …]
// Escribe f_<segundo>.png (con dos decimales) y saca por la salida «duracion <s> <ancho> <alto>».
// Con un solo argumento de tiempo «-» solo da la duración.
import AVFoundation
import AppKit

let args = CommandLine.arguments
guard args.count >= 3 else { print("uso: fotogramas <vídeo> <carpeta> <segundo>…"); exit(2) }
let asset = AVURLAsset(url: URL(fileURLWithPath: args[1]))
guard let pista = asset.tracks(withMediaType: .video).first else { print("ERROR sin pista de vídeo"); exit(1) }
let tam = pista.naturalSize.applying(pista.preferredTransform)
print("duracion", CMTimeGetSeconds(asset.duration), Int(abs(tam.width)), Int(abs(tam.height)))
let gen = AVAssetImageGenerator(asset: asset)
gen.appliesPreferredTrackTransform = true
gen.requestedTimeToleranceBefore = .zero
gen.requestedTimeToleranceAfter = .zero
for t in args.dropFirst(3).compactMap({ Double($0) }) {
    do {
        let cg = try gen.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil)
        let datos = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!
        try datos.write(to: URL(fileURLWithPath: String(format: "%@/f_%.2f.png", args[2], t)))
    } catch { print("ERROR", t, error) }
}
