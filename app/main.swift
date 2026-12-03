// Kindle 4 All: ventana sobre el script kindle-send. La revisión, la
// conversión, el envío, los respaldos y el historial viven en el script; aquí
// se muestran y se disparan. El estado está en model.swift y las vistas en
// library.swift.
import AppKit
import SwiftUI

enum Engine {
    static let script: String = {
        guard let path = Bundle.main.path(forResource: "kindle-send", ofType: nil) else {
            fatalError("falta kindle-send en Contents/Resources")
        }
        return path
    }()

    /// Corre el script y entrega cada línea de salida conforme llega.
    static func run(
        _ args: [String], env: [String: String] = [:],
        onLine: (@Sendable (String) -> Void)? = nil
    ) async -> (status: Int32, lines: [String]) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/bash")
                process.arguments = [script] + args
                var environment = ProcessInfo.processInfo.environment
                // Las apps abiertas desde Finder no heredan el PATH de Homebrew.
                environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
                environment.merge(env) { _, new in new }
                process.environment = environment
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                } catch {
                    continuation.resume(
                        returning: (127, ["No pude ejecutar kindle-send: \(error.localizedDescription)"]))
                    return
                }
                var lines: [String] = []
                var buffer = Data()
                func emit(_ data: Data) {
                    let line = String(decoding: data, as: UTF8.self)
                    lines.append(line)
                    onLine?(line)
                }
                while true {
                    let chunk = pipe.fileHandleForReading.availableData
                    if chunk.isEmpty { break }
                    buffer.append(chunk)
                    while let newline = buffer.firstIndex(of: 0x0A) {
                        emit(buffer.subdata(in: buffer.startIndex..<newline))
                        buffer.removeSubrange(buffer.startIndex...newline)
                    }
                }
                if !buffer.isEmpty { emit(buffer) }
                process.waitUntilExit()
                continuation.resume(returning: (process.terminationStatus, lines))
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Al abrir no se restauran ventanas de la sesión anterior (por ejemplo,
    // varios lectores): la app arranca siempre con su ventana principal.
    func applicationWillFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct KindleSendApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = Model()

    var body: some Scene {
        Window("Kindle 4 All", id: "main") {
            RootView(model: model).onAppear { model.start() }
        }
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Buscar actualizaciones…") { Task { await model.checkForUpdate(manual: true) } }
            }
        }
        WindowGroup("Lector", id: "lector", for: String.self) { $path in
            ReaderWindow(path: path ?? "")
        }
        .defaultSize(width: 860, height: 980)
    }
}

/// Autoprueba: dibuja la ventana a un PNG sin abrirla.
@MainActor
func snapshot(to output: String, demo: Bool, history: Bool) async {
    snapshotMode = true
    let model = Model()
    await model.loadOnce()
    if demo { model.loadDemoPlan() }
    if arguments.contains("--cargando") {
        model.kindleChecked = false
        model.books = []
        model.folderStep = "Leyendo tu carpeta (3 de 8): Homo Deus (Yuval Noah Harari)…"
    }
    if arguments.contains("--actualizacion") {
        model.update = ("1.0.4", "Ejemplo de notas.")
    }
    if arguments.contains("--leyendo") {
        model.kindleBooks = []
        model.activity = Model.readingKindle
        model.status = "Leyendo datos de tus libros (3 de 7): Homo Deus Yuval Noah Harari..."
    }
    if arguments.contains("--asistente") {
        model.requirements = ["calibre": "falta", "antivirus": "sin-firmas", "mtp": "ok"]
        model.downloadingSignatures = true
        model.status = "daily.cvd 45%"
    }
    let view = RootView(model: model, animated: false, showHistory: history).frame(width: 1180, height: 1500)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
        let bitmap = NSBitmapImageRep(data: tiff),
        let png = bitmap.representation(using: .png, properties: [:])
    else {
        fputs("no pude generar la captura\n", stderr)
        exit(1)
    }
    try? png.write(to: URL(fileURLWithPath: output))
    print(
        "kindle=\(model.kindleConnected) carpeta=\(model.books.count) kindle=\(model.ownKindleBooks.count)+\(model.amazonBooks.count) plan=\(model.plan.count) historial=\(model.history.count)"
    )
}

// KindleSend --snapshot salida.png [--demo] [--historial] [--asistente] [--leyendo] [--actualizacion] [--cargando]
let arguments = CommandLine.arguments
if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
    Task { @MainActor in
        await snapshot(
            to: arguments[index + 1], demo: arguments.contains("--demo"), history: arguments.contains("--historial"))
        exit(0)
    }
    // No dispatchMain(): SwiftUI exige el hilo principal real para dibujar.
    while true { CFRunLoopRunInMode(.defaultMode, 1, false) }
}
KindleSendApp.main()
