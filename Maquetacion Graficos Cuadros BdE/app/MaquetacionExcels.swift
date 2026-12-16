// Maquetacion Excels BdE: una sola app del Excel del autor al .ai (gráficos y cuadros).
// Lleva dentro los dos módulos, copias de las apps «Gráficos Excel BdE» y «Cuadros Excel BdE» (que siguen como
// están), cada uno con su motor; esta ventana elige cuál se ve según el archivo abierto.
import AppKit
import SwiftUI
@testable import Graficos
@testable import Cuadros

enum Modo: String, CaseIterable, Identifiable {
    case graficos = "Gráficos", cuadros = "Cuadros"
    var id: String { rawValue }

    /// Cuadro si el nombre empieza por «C_»/«CIng_» o lleva «_C3» (recuadros: «RecIng LATAM 1_C3»); si no, gráfico
    static func de(_ url: URL) -> Modo {
        let n = url.deletingPathExtension().lastPathComponent
        return n.range(of: #"^C(Ing)?_|_C\d+\b"#, options: .regularExpression) != nil ? .cuadros : .graficos
    }
}

final class Delegado: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.activate(ignoringOtherApps: true) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor
final class Principal: ObservableObject {
    let graficos = Graficos.Taller()
    let cuadros = Cuadros.Taller()
    @Published var modo: Modo = Modo(rawValue: UserDefaults.standard.string(forKey: "modo") ?? "") ?? .graficos {
        didSet { UserDefaults.standard.set(modo.rawValue, forKey: "modo") }
    }

    init() {
        // Un archivo del otro tipo, abierto desde el módulo que no es, se abre en el suyo
        Graficos.Taller.desviar = { [weak self] url in
            guard let self, Modo.de(url) == .cuadros else { return false }
            self.modo = .cuadros
            self.cuadros.abrir(url)
            return true
        }
        Cuadros.Taller.desviar = { [weak self] url in
            guard let self, Modo.de(url) == .graficos else { return false }
            self.modo = .graficos
            self.graficos.abrir(url)
            return true
        }
    }

    func abrir(_ url: URL) {
        modo = Modo.de(url)
        switch modo {
        case .graficos: graficos.abrir(url)
        case .cuadros: cuadros.abrir(url)
        }
    }

    func elegir() {
        switch modo {
        case .graficos: graficos.elegir()
        case .cuadros: cuadros.elegir()
        }
    }
}

struct VentanaPrincipal: View {
    @ObservedObject var principal: Principal

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $principal.modo) {
                    ForEach(Modo.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)
                Spacer()
                Text("Maquetacion Excels BdE").font(.headline).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            Divider()
            switch principal.modo {
            case .graficos: Graficos.Ventana(taller: principal.graficos)
            case .cuadros: Cuadros.Ventana(taller: principal.cuadros)
            }
        }
    }
}

@main
struct MaquetacionExcelsApp: App {
    @NSApplicationDelegateAdaptor(Delegado.self) private var delegado
    @StateObject private var principal = Principal()

    var body: some Scene {
        Window("Maquetacion Excels BdE", id: "principal") {
            VentanaPrincipal(principal: principal)
                .frame(minWidth: 960, minHeight: 680)
        }
        .defaultSize(width: 1080, height: 800)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Elegir Excel…") { principal.elegir() }.keyboardShortcut("o")
            }
        }
    }
}
