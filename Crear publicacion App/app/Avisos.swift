// Avisos de los pasos, con el mismo sistema que «Gráficos Excel BdE» y «Cuadros Excel BdE»
// (petición del usuario, 2026-12-10: «que todo vaya en la misma sintonía»). El motor escribe
// «Aviso: …» (lo que se aparta del autor o de la galerada, o pide mano), «Cambio: …» (arreglos
// hechos, con sus ejemplos sangrados debajo), ⟪ ⟫ en lo que cambia y, al final, la marca
// «⟦marco:doc|id⟧» o «⟦pagina:doc|nombre⟧» de dónde está en InDesign (ver AVISOS.md del motor).

import SwiftUI

// MARK: - Líneas del motor

/// La marca «⟦…⟧» del final de una línea, aparte
func partirMarca(_ linea: String) -> (texto: String, marca: String?) {
    guard linea.hasSuffix("⟧"), let r = linea.range(of: " ⟦", options: .backwards) else { return (linea, nil) }
    return (String(linea[..<r.lowerBound]), String(linea[r.upperBound..<linea.index(before: linea.endIndex)]))
}

/// Lo que va entre ⟪ ⟫, en rojo y negrita sobre fondo rosado (como en Gráficos y Cuadros)
func conResaltes(_ linea: String) -> AttributedString {
    var salida = AttributedString()
    var resto = Substring(linea)
    while let a = resto.range(of: "⟪"), let b = resto[a.upperBound...].range(of: "⟫") {
        salida += AttributedString(String(resto[..<a.lowerBound]))
        var rojo = AttributedString(String(resto[a.upperBound..<b.lowerBound]))
        rojo.foregroundColor = .red
        rojo.font = .system(size: 11.5, weight: .bold)
        rojo.backgroundColor = Color.red.opacity(0.12)
        salida += rojo
        resto = resto[b.upperBound...]
    }
    salida += AttributedString(String(resto))
    return salida
}

func esAviso(_ linea: String) -> Bool { linea.hasPrefix("Aviso:") }
func esCambio(_ linea: String) -> Bool { linea.hasPrefix("Cambio:") }

/// Las líneas «Aviso: …» de una salida
func lineasAviso(_ texto: String) -> [String] {
    texto.components(separatedBy: "\n").filter(esAviso)
}

/// Lo que se ve de una marca en la ayuda
func descripcionMarca(_ marca: String) -> String {
    let dos = marca.split(separator: ":", maxSplits: 1).map(String.init)
    guard dos.count == 2, let barra = dos[1].lastIndex(of: "|") else { return marca }
    let doc = String(dos[1][..<barra]), valor = String(dos[1][dos[1].index(after: barra)...])
    return dos[0] == "pagina" ? "la página \(valor) de «\(doc)»" : "el marco en «\(doc)»"
}

// MARK: - Avisos guardados

/// Los avisos de la última vez que se hizo una acción en un documento (se guardan entre sesiones:
/// el globo de cada paso los enseña aunque la consola ya no tenga esa ejecución)
struct RegistroAvisos: Codable, Identifiable {
    var id: String { titulo + "\(fecha.timeIntervalSince1970)" }
    let titulo: String
    let fecha: Date
    let lineas: [String]
    /// Los que el usuario ya ha visto y resuelto (o descartado) en el documento: dejan de contar
    /// (petición del usuario, 2026-12-11: «quitar el aviso de la app y centrarme en los que quedan»).
    /// Opcional: los guardados antes no lo traen.
    var resueltos: [Int]? = nil

    /// Los avisos que quedan por mirar, con su posición en «lineas»
    var pendientes: [(Int, String)] { lineas.enumerated().filter { !(resueltos ?? []).contains($0.offset) }.map { ($0.offset, $0.element) } }
    var hechos: [(Int, String)] { lineas.enumerated().filter { (resueltos ?? []).contains($0.offset) }.map { ($0.offset, $0.element) } }
}

/// Lo que enseña la hoja de avisos: uno o varios pasos (acciones) de un documento; los avisos se
/// leen al vuelo del taller, para que al resolver uno la hoja cambie en el momento
struct VistaAvisos: Identifiable {
    let id = UUID()
    let titulo: String
    let documento: String
    let acciones: [String]
}

// MARK: - Vistas

/// Una línea del detalle: triángulo rojo en los avisos, flechas naranjas en los cambios, texto con
/// resaltes y, si tiene marca, diana: al pulsarla InDesign va allí (jsx/ver_marca.jsx del motor).
struct FilaDetalle: View {
    @ObservedObject var taller: Taller
    let entera: String
    var color: Color = .accentColor
    var monoespaciada = false

    var body: some View {
        let (linea, marca) = partirMarca(entera)
        let aviso = esAviso(linea), cambio = esCambio(linea)
        let fila = HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: aviso ? "exclamationmark.triangle.fill" : cambio ? "arrow.left.arrow.right" : "circle.fill")
                .font(.system(size: aviso || cambio ? 10 : 4))
                .foregroundStyle(aviso ? Color.red : cambio ? Color.orange : color)
            Text(conResaltes(linea))
                .font(monoespaciada && !aviso && !cambio ? .system(size: 11.5, design: .monospaced)
                                                         : .system(size: 11.5, weight: aviso ? .bold : .regular))
                .foregroundStyle(aviso ? Color.red : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if marca != nil {
                Image(systemName: "scope").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(aviso ? Color.red : cambio ? Color.orange : color)
            }
        }
        if let marca {
            Button { taller.verEnInDesign(marca) } label: { fila.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .help("Ir en InDesign a \(descripcionMarca(marca))")
        } else {
            fila.textSelection(.enabled)
        }
    }
}

/// Globo rojo «⚠ N» de un paso; al pulsarlo, sus avisos
struct GloboAvisos: View {
    let avisos: Int
    let ver: () -> Void

    var body: some View {
        Button(action: ver) {
            Text("⚠ \(avisos)").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(Color.red))
        }
        .buttonStyle(.plain)
        .help("\(avisos) aviso\(avisos == 1 ? "" : "s") en este paso: pulsa para verlos")
    }
}

/// La salida de un paso en la consola: los avisos, a la vista (arriba, en una caja, y en su sitio);
/// los cambios, plegados con sus ejemplos; lo demás, como siempre
struct SalidaPaso: View {
    @ObservedObject var taller: Taller
    let ejecucion: Ejecucion
    let color: (String) -> Color

    /// Cada línea con las sangradas que la siguen (los ejemplos de un cambio)
    struct Bloque: Identifiable {
        let id: Int
        let linea: String
        var hijos: [String]
    }

    var bloques: [Bloque] {
        var r: [Bloque] = []
        for (k, l) in ejecucion.texto.components(separatedBy: "\n").enumerated() {
            if l.hasPrefix(" "), let ult = r.last, esCambio(ult.linea) { r[r.count - 1].hijos.append(l) }
            else { r.append(Bloque(id: k, linea: l, hijos: [])) }
        }
        return r
    }

    var body: some View {
        let avisos = lineasAviso(ejecucion.texto)
        VStack(alignment: .leading, spacing: 1) {
            if ejecucion.fin != nil && !avisos.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Label("\(avisos.count) aviso\(avisos.count == 1 ? "" : "s") en este paso", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(.red)
                    ForEach(Array(avisos.enumerated()), id: \.offset) { _, a in
                        FilaDetalle(taller: taller, entera: a, color: .red)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.red.opacity(0.25)))
                .padding(.bottom, 8)
            }
            ForEach(bloques) { b in
                if esAviso(b.linea) {
                    // Terminado el paso, los avisos ya están en el recuadro de arriba: no se repiten
                    if ejecucion.fin == nil || avisos.isEmpty {
                        FilaDetalle(taller: taller, entera: b.linea, color: .red)
                    }
                } else if esCambio(b.linea) {
                    if b.hijos.isEmpty {
                        FilaDetalle(taller: taller, entera: b.linea, color: .orange)
                    } else {
                        DisclosureGroup {
                            VStack(alignment: .leading, spacing: 1) {
                                ForEach(Array(b.hijos.enumerated()), id: \.offset) { _, h in
                                    Text(h).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        } label: {
                            FilaDetalle(taller: taller, entera: b.linea, color: .orange)
                        }
                    }
                } else {
                    let (texto, marca) = partirMarca(b.linea)
                    if let marca {
                        FilaDetalle(taller: taller, entera: b.linea, monoespaciada: true)
                            .help("Ir en InDesign a \(descripcionMarca(marca))")
                    } else {
                        Text(texto.isEmpty ? " " : texto)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(color(texto))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }
}

/// Hoja con los avisos de un paso o de toda la maquetación del documento. Cada aviso tiene su
/// casilla: marcado como resuelto pasa abajo, a «Resueltos», y deja de contar en los globos.
struct HojaAvisos: View {
    @ObservedObject var taller: Taller
    let vista: VistaAvisos
    @Environment(\.dismiss) private var cerrar
    @State private var verResueltos = false

    var body: some View {
        let grupos = taller.registros(vista.documento, vista.acciones)
        let quedan = grupos.reduce(0) { $0 + $1.registro.pendientes.count }
        let resueltos = grupos.reduce(0) { $0 + $1.registro.hechos.count }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(quedan > 0 ? .red : .secondary)
                Text(vista.titulo).font(.title3.bold())
            }
            Text(quedan > 0 ? "Pulsa una línea con diana para ir a ese sitio en InDesign; cuando lo hayas resuelto o descartado, márcalo con su casilla."
                            : resueltos > 0 ? "Todos los avisos resueltos." : "Sin avisos.")
                .font(.callout).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(grupos, id: \.accion) { g in
                        if !g.registro.pendientes.isEmpty || (verResueltos && !g.registro.hechos.isEmpty) {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(g.registro.titulo).font(.system(size: 12.5, weight: .semibold))
                                    Spacer()
                                    if g.registro.pendientes.count > 1 {
                                        Button("Resolver los \(g.registro.pendientes.count)") {
                                            taller.resolver(vista.documento, g.accion, g.registro.pendientes.map { $0.0 }, true)
                                        }
                                        .controlSize(.small).buttonStyle(.borderless)
                                    }
                                    Text(cuando(g.registro.fecha)).font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                ForEach(g.registro.pendientes, id: \.0) { k, l in
                                    filaConCasilla(g.accion, k, l, hecho: false)
                                }
                                if verResueltos {
                                    ForEach(g.registro.hechos, id: \.0) { k, l in
                                        filaConCasilla(g.accion, k, l, hecho: true)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
            HStack {
                if resueltos > 0 {
                    Toggle("Ver los \(resueltos) resuelto\(resueltos == 1 ? "" : "s")", isOn: $verResueltos)
                        .toggleStyle(.checkbox).font(.callout)
                }
                Spacer()
                Button("Cerrar") { cerrar() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 760, height: 500)
    }

    @ViewBuilder
    func filaConCasilla(_ accion: String, _ k: Int, _ linea: String, hecho: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button { taller.resolver(vista.documento, accion, [k], !hecho) } label: {
                Image(systemName: hecho ? "checkmark.square.fill" : "square")
                    .font(.system(size: 13)).foregroundStyle(hecho ? Color.green : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(hecho ? "Volver a dejarlo pendiente" : "Resuelto o descartado: deja de contar")
            FilaDetalle(taller: taller, entera: linea, color: .red)
                .opacity(hecho ? 0.45 : 1)
                .strikethrough(hecho)
        }
    }
}
