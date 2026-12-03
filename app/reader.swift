// Ventana de lectura. EPUB, MOBI, AZW3, FB2 y CBZ se abren con foliate-js
// (Resources/lector) dentro de un WKWebView; PDF con PDFKit. La página sirve
// sus archivos y el libro por el esquema k4all:// (sin internet) y avisa dónde
// va; aquí se guarda para retomar en la misma página.
import AppKit
import PDFKit
import SwiftUI
import WebKit

/// Dónde se quedó cada libro (por ruta) y las preferencias del lector.
enum Reading {
    static let changed = Notification.Name("k4all.lectura")

    static func progress(_ path: String) -> Double? {
        (UserDefaults.standard.dictionary(forKey: "lectura:" + path)?["fraccion"] as? Double).flatMap { $0 > 0 ? $0 : nil }
    }

    static func location(_ path: String) -> String? {
        UserDefaults.standard.dictionary(forKey: "lectura:" + path)?["cfi"] as? String
    }

    static func save(_ path: String, location: String?, fraction: Double) {
        var entry: [String: Any] = ["fraccion": fraction, "fecha": Date().timeIntervalSince1970]
        if let location { entry["cfi"] = location }
        UserDefaults.standard.set(entry, forKey: "lectura:" + path)
        NotificationCenter.default.post(name: changed, object: path)
    }
}

struct ReaderWindow: View {
    let path: String
    /// Título guardado al abrirlo desde la app; si no hay, el lector usa el del libro.
    var title: String { UserDefaults.standard.string(forKey: "titulo:" + path) ?? "" }

    var body: some View {
        Group {
            if !FileManager.default.fileExists(atPath: path) {
                VStack(spacing: 8) {
                    Image(systemName: "questionmark.folder").font(.system(size: 36)).foregroundStyle(.secondary)
                    Text("Este libro ya no está en la carpeta.").font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if path.lowercased().hasSuffix(".pdf") {
                PDFReader(path: path)
            } else {
                WebReader(path: path, title: title)
            }
        }
        .frame(minWidth: 520, minHeight: 600)
        .navigationTitle(title.isEmpty ? URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent : title)
    }
}

/// Visor de PDF de Apple; recuerda la página.
struct PDFReader: NSViewRepresentable {
    let path: String

    final class Coordinator: NSObject {
        let path: String
        init(path: String) { self.path = path }

        @objc func pageChanged(_ note: Notification) {
            guard let view = note.object as? PDFView, let doc = view.document, let page = view.currentPage else { return }
            let index = doc.index(for: page)
            Reading.save(path, location: String(index), fraction: Double(index + 1) / Double(max(doc.pageCount, 1)))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(path: path) }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = PDFDocument(url: URL(fileURLWithPath: path))
        if let saved = Reading.location(path).flatMap(Int.init), let page = view.document?.page(at: saved) {
            view.go(to: page)
        }
        NotificationCenter.default.addObserver(
            context.coordinator, selector: #selector(Coordinator.pageChanged), name: .PDFViewPageChanged, object: view)
        return view
    }

    func updateNSView(_ nsView: PDFView, context: Context) {}
}

/// foliate-js dentro de un WKWebView.
struct WebReader: NSViewRepresentable {
    let path: String
    let title: String

    final class Coordinator: NSObject, WKURLSchemeHandler, WKScriptMessageHandler {
        let path: String
        let title: String
        let base = Bundle.main.resourceURL!.appendingPathComponent("lector").standardizedFileURL

        init(path: String, title: String) {
            self.path = path
            self.title = title
        }

        func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
            guard let url = task.request.url else { return }
            var data: Data?
            var mime = "application/octet-stream"
            switch url.path {
            case "/libro":
                data = try? Data(contentsOf: URL(fileURLWithPath: path))
            case "/estado":
                let defaults = UserDefaults.standard
                let state: [String: Any] = [
                    "nombre": URL(fileURLWithPath: path).lastPathComponent,
                    "titulo": title,
                    "ubicacion": Reading.location(path) ?? "",
                    // Sin tema elegido, el de macOS.
                    "tema": defaults.string(forKey: "lectorTema")
                        ?? (NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? "oscuro" : "claro"),
                    "letra": defaults.integer(forKey: "lectorLetra") == 0 ? 100 : defaults.integer(forKey: "lectorLetra"),
                ]
                data = try? JSONSerialization.data(withJSONObject: state)
                mime = "application/json"
            default:
                // Solo archivos dentro de Resources/lector.
                let file = base.appendingPathComponent(String(url.path.dropFirst())).standardizedFileURL
                if file.path.hasPrefix(base.path + "/") {
                    data = try? Data(contentsOf: file)
                    switch file.pathExtension {
                    case "html": mime = "text/html; charset=utf-8"
                    case "js", "mjs": mime = "text/javascript; charset=utf-8"
                    case "css": mime = "text/css; charset=utf-8"
                    default: break
                    }
                }
            }
            guard let data else {
                task.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            let response = HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": mime, "Content-Length": String(data.count)])!
            task.didReceive(response)
            task.didReceive(data)
            task.didFinish()
        }

        func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let kind = body["tipo"] as? String else { return }
            switch kind {
            case "avance":
                Reading.save(path, location: body["cfi"] as? String, fraction: body["fraccion"] as? Double ?? 0)
            case "titulo":
                if let t = body["titulo"] as? String, !t.isEmpty {
                    message.webView?.window?.title = t
                    UserDefaults.standard.set(t, forKey: "titulo:" + path)
                }
            case "preferencias":
                if let theme = body["tema"] as? String { UserDefaults.standard.set(theme, forKey: "lectorTema") }
                if let size = body["letra"] as? Int { UserDefaults.standard.set(size, forKey: "lectorLetra") }
            default: break
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(path: path, title: title) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(context.coordinator, forURLScheme: "k4all")
        config.userContentController.add(context.coordinator, name: "k4all")
        let view = WKWebView(frame: .zero, configuration: config)
        view.setValue(false, forKey: "drawsBackground")
        view.load(URLRequest(url: URL(string: "k4all://app/lector.html")!))
        return view
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "k4all")
    }
}

/// Abre la app oficial de Kindle para Mac, o su página en la App Store si no está.
func openKindleApp() {
    for id in ["com.amazon.Lassen", "com.amazon.Kindle"] {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
            return
        }
    }
    NSWorkspace.shared.open(URL(string: "https://apps.apple.com/app/kindle/id405399194")!)
}
