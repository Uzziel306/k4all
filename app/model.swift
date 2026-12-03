// Estado de la app. Cada libro se describe con tres cosas independientes:
// dónde está (carpeta, Kindle o respaldo), qué hay planeado hacer con él y
// cómo va eso. Los cambios se juntan en un plan y se aplican en una sola
// visita al Kindle; el script avisa el avance de cada libro con eventos.
import AppKit
import SwiftUI

/// Libro de la carpeta de la Mac.
struct Book: Identifiable, Equatable {
    let path: String
    let verdict: String  // aprobado | bloqueado | pendiente
    let onKindle: Bool
    let detail: String  // resultado de ClamAV
    let online: String  // resultado del registro de malware en línea
    var metaTitle = ""
    var author = ""
    var year = ""
    var cover = ""  // miniatura de la portada en la caché del script
    var kindleFile = ""  // nombre del archivo en el Kindle, si está ahí

    var id: String { path }
    var title: String {
        metaTitle.isEmpty ? URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent : metaTitle
    }
    var approved: Bool { verdict == "aprobado" }
    var byline: String { [author, year].filter { !$0.isEmpty }.joined(separator: " · ") }
}

/// Libro que está en el Kindle. Lo propio se puede quitar; lo de Amazon es solo lectura.
struct KindleBook: Identifiable, Equatable {
    let file: String  // como está en documents (lo de Amazon lleva su carpeta)
    let size: Int
    let fromAmazon: Bool
    var metaTitle = ""
    var author = ""
    var year = ""
    var cover = ""
    var inFolder = false  // hay un libro de la carpeta que le corresponde

    var id: String { file }
    var title: String { metaTitle.isEmpty ? readableName(file) : metaTitle }
    var byline: String { [author, year].filter { !$0.isEmpty }.joined(separator: " · ") }
    var isDictionary: Bool {
        let t = title.lowercased()
        return t.contains("diccionario") || t.contains("dictionary")
    }
    /// Qué es, para lo de Amazon: compra, muestra o documento enviado.
    var amazonKind: String {
        if file.contains("_sample") { return "Muestra" }
        if file.contains("cdeKey") || file.lowercased().hasSuffix(".pdf") { return "Documento" }
        return "Compra"
    }
}

/// Copia en la Mac de algo que se quitó del Kindle.
struct Backup: Identifiable, Equatable {
    let id: String
    let date: String
    let kindleName: String
    let file: String
    let title: String
    let author: String
    let bytes: Int
    let cover: String
    let restoredAt: String
}

struct HistoryEntry: Identifiable, Equatable {
    let id: Int
    let date: Date
    let kindleName: String
    let action: String  // enviado | quitado | restaurado | sanado | respaldo-eliminado
    let file: String
    let title: String
    let backup: String
    let ok: Bool

    var displayTitle: String { title.isEmpty ? readableName(file) : title }
}

/// Un cambio planeado sobre el Kindle.
enum PlanOp: Hashable, Identifiable {
    case send(String)  // ruta del EPUB
    case remove(String)  // archivo en el Kindle
    case restore(String)  // id del respaldo
    case fetch(String)  // archivo del Kindle que se trae a la carpeta

    var id: String {
        switch self {
        case .send(let p): return "enviar:" + p
        case .remove(let f): return "quitar:" + f
        case .restore(let b): return "restaurar:" + b
        case .fetch(let f): return "traer:" + f
        }
    }

    /// Nombre de la operación y del libro como los escribe el script en sus eventos.
    init?(event op: String, item: String) {
        switch op {
        case "enviar": self = .send(item)
        case "quitar": self = .remove(item)
        case "restaurar": self = .restore(item)
        case "traer": self = .fetch(item)
        default: return nil
        }
    }
}

enum OpState: Equatable {
    case queued
    case running(String)  // paso actual, por ejemplo "respaldando"
    case done
    case failed(String)

    var isRunning: Bool { if case .running = self { return true } else { return false } }
    var isFailed: Bool { if case .failed = self { return true } else { return false } }
}

/// Qué se está arrastrando, para mostrar solo los destinos que lo aceptan.
enum DragKind { case macBooks, kindleBooks, backup }

/// Contenido arrastrado entre paneles: tipo y lista de identificadores.
enum DragPayload {
    static let prefix = "k4all:"

    static func encode(_ kind: DragKind, _ ids: [String]) -> String {
        let name: String
        switch kind {
        case .macBooks: name = "mac"
        case .kindleBooks: name = "kindle"
        case .backup: name = "respaldo"
        }
        return ([prefix + name] + ids).joined(separator: "\n")
    }

    static func decode(_ text: String) -> (DragKind, [String])? {
        var lines = text.components(separatedBy: "\n")
        guard let head = lines.first, head.hasPrefix(prefix) else { return nil }
        lines.removeFirst()
        switch head.dropFirst(prefix.count) {
        case "mac": return (.macBooks, lines)
        case "kindle": return (.kindleBooks, lines)
        case "respaldo": return (.backup, lines)
        default: return nil
        }
    }
}

/// Valor que sigue a una opción de la línea de comandos (`--leer x` da x).
func launchArgument(after flag: String) -> String? {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: flag), i + 1 < args.count, !args[i + 1].hasPrefix("--") else { return nil }
    return args[i + 1]
}

/// Nombre legible a partir del nombre de archivo en el Kindle.
func readableName(_ file: String) -> String {
    var name = URL(fileURLWithPath: file).deletingPathExtension().lastPathComponent
    // Lo de Amazon lleva el ASIN (_B0XXXXXXXX) y a veces _sample o -cdeKey_...
    let sample = name.contains("_sample")
    name = name.replacingOccurrences(of: "_sample", with: "")
    if let r = name.range(of: #"_B0[0-9A-Z]{8}$"#, options: .regularExpression) { name.removeSubrange(r) }
    if let r = name.range(of: #"(\.pdf)?-cdeKey_.*$"#, options: .regularExpression) { name.removeSubrange(r) }
    name = name.replacingOccurrences(of: "_", with: " ")
    return sample ? name + " (muestra)" : name
}

@MainActor
final class Model: ObservableObject {
    // Lo que hay
    @Published var books: [Book] = []
    @Published var kindleBooks: [KindleBook] = []
    @Published var backups: [Backup] = []
    @Published var history: [HistoryEntry] = []
    @Published var folder = ""

    // El Kindle
    @Published var kindleConnected = false
    @Published var kindleName = ""
    @Published var kindleSeen: Date?  // última lectura del Kindle mostrado
    /// Ya se preguntó al menos una vez si hay Kindle (antes no se sabe y no se dice "no conectado").
    @Published var kindleChecked = false
    /// Paso actual mientras se lee la carpeta (nil = no se está leyendo).
    @Published var folderStep: String?
    private var readingFolder = false  // para ignorar avisos que lleguen ya terminada la lectura

    // Lo planeado y su avance
    @Published var plan: [PlanOp] = []
    @Published var states: [PlanOp: OpState] = [:]
    @Published var applying = false
    @Published var lastResult: (done: Int, failed: Int)?

    // Interacción
    @Published var macSelection: Set<String> = []
    @Published var kindleSelection: Set<String> = []
    @Published var dragging: DragKind?
    /// Libro bajo el mouse (su nombre en el Kindle), para iluminar su gemelo del otro lado.
    @Published var hoverLink: String?
    /// Cambia cuando el lector guarda un avance, para redibujar las barras de lectura.
    @Published var readingTick = 0
    /// La carpeta muestra todo, o solo lo que le falta al Kindle (lo predeterminado).
    @Published var showAllMac = UserDefaults.standard.bool(forKey: "carpetaTodos") {
        didSet { if !snapshotMode { UserDefaults.standard.set(showAllMac, forKey: "carpetaTodos") } }
    }
    @Published var activity: String?  // tarea en curso fuera del plan (revisar, leer el Kindle)
    @Published var status = ""
    @Published var statusIsError = false

    // Lo que hace falta para funcionar (asistente de primer arranque):
    // calibre, antivirus y mtp, cada uno "ok", "falta" o "sin-firmas".
    @Published var requirements: [String: String] = [:]
    @Published var downloadingSignatures = false
    @Published var installingCalibre = false
    @Published var calibrePath = ""  // dónde se encontró Calibre
    var ready: Bool { ["calibre", "antivirus", "mtp"].allSatisfy { requirements[$0] == "ok" } }

    // Actualizaciones: versión nueva publicada (y sus notas) y si se está instalando.
    @Published var update: (version: String, notes: String)?
    @Published var updating = false
    private var lastUpdateCheck: Date?
    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    private var lastSignature: String?
    private var triedPending: Set<String> = []
    private var ticking = false
    private var timer: Timer?

    // MARK: Consultas

    var busy: Bool { applying || activity != nil }
    static let readingKindle = "Leyendo el Kindle…"
    static let reviewing = "Revisando con el antivirus…"
    var reviewingFolder: Bool { activity == Self.reviewing }
    /// Se está leyendo el Kindle recién conectado (contenido, portadas, autocuración).
    var readingKindle: Bool { activity == Self.readingKindle }
    var hasPending: Bool { books.contains { $0.verdict == "pendiente" } }
    var ownKindleBooks: [KindleBook] { kindleBooks.filter { !$0.fromAmazon } }
    var amazonBooks: [KindleBook] { kindleBooks.filter { $0.fromAmazon && !$0.isDictionary } }
    var amazonDictionaries: [KindleBook] { kindleBooks.filter { $0.fromAmazon && $0.isDictionary } }

    func book(_ path: String) -> Book? { books.first { $0.path == path } }
    func backup(_ id: String) -> Backup? { backups.first { $0.id == id } }

    /// Se puede planear su envío: aprobado, no está en el Kindle y no está ya en el plan.
    func canSend(_ book: Book) -> Bool { book.approved && !book.onKindle && !plan.contains(.send(book.path)) }

    /// Aprobados que este Kindle no tiene y que aún no están en el plan.
    var suggestions: [Book] { books.filter(canSend) }

    /// Lo que muestra la carpeta: todo, o lo que falta en el Kindle (incluye lo
    /// planeado, lo bloqueado y lo pendiente, para que no se pierda de vista).
    var visibleBooks: [Book] { showAllMac ? books : books.filter { !$0.onKindle } }

    var planned: (send: Int, remove: Int, restore: Int, fetch: Int) {
        plan.reduce(into: (0, 0, 0, 0)) { r, op in
            switch op {
            case .send: r.0 += 1
            case .remove: r.1 += 1
            case .restore: r.2 += 1
            case .fetch: r.3 += 1
            }
        }
    }

    /// Libro propio del Kindle que no tiene copia en la carpeta: se puede traer.
    func canFetch(_ item: KindleBook) -> Bool { !item.fromAmazon && !item.inFolder && !plan.contains(.fetch(item.file)) }

    func state(_ op: PlanOp) -> OpState? { plan.contains(op) ? (states[op] ?? .queued) : nil }

    var hint: String {
        if !kindleConnected { return "Conecta el Kindle por USB y desbloquéalo." }
        if !plan.isEmpty { return "Revisa el plan y presiona Aplicar." }
        if !suggestions.isEmpty { return "Arrastra libros de tu carpeta al Kindle para enviarlos." }
        return "Todo al día."
    }

    var ticker: String { activity ?? (status.isEmpty ? hint : status) }

    // MARK: Ciclo

    /// macOS corre la app desde una copia temporal (App Translocation) si no se
    /// movió a Aplicaciones con Finder; ahí no puede preparar sus herramientas.
    var translocated: Bool { Bundle.main.bundlePath.contains("/AppTranslocation/") }

    /// Las herramientas internas (antivirus, conexión) heredan la marca de
    /// "descargado de internet" del instalador y macOS las bloquearía una por
    /// una. Como la app ya fue autorizada al abrirla, les quita esa marca.
    private func trustBundledTools() {
        guard !translocated, let resources = Bundle.main.resourcePath else { return }
        for folder in ["bin", "lib"] {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
            process.arguments = ["-dr", "com.apple.quarantine", resources + "/" + folder]
            try? process.run()
            process.waitUntilExit()
        }
    }

    func start() {
        guard timer == nil else { return }
        trustBundledTools()
        NotificationCenter.default.addObserver(forName: Reading.changed, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.readingTick += 1 }
        }
        Task {
            // Solo para probar el actualizador: `--actualizar-ahora` actualiza al abrir.
            if CommandLine.arguments.contains("--actualizar-ahora") {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                await installUpdate()
            }
            reportUpdateResult()
            await checkRequirements()
            // La primera vez las firmas del antivirus se bajan solas, sin
            // detener la lectura del Kindle y de la carpeta, que no las necesitan.
            if requirements["antivirus"] == "sin-firmas" { Task { await downloadSignatures() } }
            await loadFolder()
            await tick()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.tick() }
        }
    }

    private func tick() async {
        guard !ticking else { return }
        ticking = true
        defer { ticking = false }
        // Versión nueva: al abrir y luego cada 6 horas.
        if lastUpdateCheck.map({ Date().timeIntervalSince($0) > 6 * 3600 }) ?? true {
            lastUpdateCheck = Date()
            Task { await checkForUpdate(manual: false) }
        }
        // Mientras falte algo (por ejemplo, Calibre), se revisa en cada vuelta.
        if !ready, !downloadingSignatures, !installingCalibre { await checkRequirements() }
        await checkKindle()
        let signature = Self.folderSignature(folder)
        if signature != lastSignature, !busy {
            lastSignature = signature
            await refresh(autoReview: true, announce: true)
        }
    }

    /// Al conectar un Kindle (o cambiar de Kindle) se lee su contenido y se
    /// reemplaza lo que tenga en versión vieja; al desconectarlo se muestra
    /// la última lectura.
    private func checkKindle() async {
        let result = await Engine.run(["conectado"])
        let connected = result.status == 0
        let name = connected ? (result.lines.first.map { String($0.dropFirst("conectado: ".count)) } ?? "") : ""
        let changed = connected != kindleConnected || (connected && name != kindleName) || !kindleChecked
        kindleConnected = connected
        kindleChecked = true
        guard changed, !busy else { return }
        if connected {
            kindleName = name
            kindleSelection.removeAll()
            await readKindle()
        }
        await refresh(autoReview: false)
    }

    /// Lee el Kindle conectado (contenido, portadas) y reemplaza lo que tenga
    /// en versión vieja, mostrando el avance en su panel.
    func readKindle() async {
        guard kindleConnected, activity == nil, !applying else { return }
        status = ""
        activity = Self.readingKindle
        _ = await run(["sanar"])
        activity = nil
    }

    func loadFolder() async {
        folder = await Engine.run(["carpeta"]).lines.first ?? ""
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Usar esta carpeta"
        panel.directoryURL = URL(fileURLWithPath: folder)
        guard !busy, panel.runModal() == .OK, let url = panel.url else { return }
        // Se ve al instante que se está abriendo la carpeta nueva.
        folderStep = "Abriendo tu carpeta…"
        Task {
            let result = await Engine.run(["carpeta", url.path])
            guard result.status == 0, let chosen = result.lines.first else {
                fail(result.lines.last ?? "No pude cambiar la carpeta.")
                return
            }
            folder = chosen
            status = ""
            books = []
            macSelection.removeAll()
            plan.removeAll { if case .send = $0 { return true } else { return false } }
            lastSignature = Self.folderSignature(chosen)
            await refresh(autoReview: true, announce: true)
        }
    }

    /// Copia EPUB soltados desde Finder a la carpeta de libros; se revisan solos.
    func importFiles(_ urls: [URL]) {
        let epubs = urls.filter { $0.pathExtension.lowercased() == "epub" }
        guard !epubs.isEmpty else {
            fail("Solo se aceptan archivos .epub.")
            return
        }
        var copied = 0
        for url in epubs {
            let target = URL(fileURLWithPath: folder).appendingPathComponent(url.lastPathComponent)
            if FileManager.default.fileExists(atPath: target.path) { continue }
            if (try? FileManager.default.copyItem(at: url, to: target)) != nil { copied += 1 }
        }
        status = copied == 0 ? "Esos libros ya estaban en la carpeta." : "Agregué \(copied) a la carpeta; se revisan con el antivirus."
        statusIsError = false
    }

    // MARK: Lectura

    /// Lee carpeta y Kindle juntos, más historial y respaldos. Con `announce`
    /// la carpeta muestra que se está leyendo, con el avance que manda el script.
    func refresh(autoReview: Bool, announce: Bool = false) async {
        if announce, folderStep == nil { folderStep = "Leyendo tu carpeta…" }
        readingFolder = true
        let result = await Engine.run(["catalogo"]) { [weak self] line in
            guard line.hasPrefix("Leyendo tu carpeta") else { return }
            Task { @MainActor in
                guard let self, self.readingFolder else { return }
                self.folderStep = line.replacingOccurrences(of: "...", with: "…")
            }
        }
        readingFolder = false
        folderStep = nil
        guard result.status == 0 else {
            fail(result.lines.last ?? "No pude leer el estado de los libros.")
            return
        }
        var fresh: [Book] = []
        var kindle: [KindleBook] = []
        var seen: Date?
        var shownName = ""
        for line in result.lines {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            switch f.first {
            case "mac" where f.count >= 11:
                fresh.append(
                    Book(
                        path: f[5], verdict: f[1], onKindle: f[2] == "1", detail: f[3], online: f[4], metaTitle: f[6],
                        author: f[7], year: f[8], cover: f[9], kindleFile: f[10]))
            case "kindle-info" where f.count >= 5:
                shownName = f[2]
                let stamp = Double(f[4]) ?? 0
                seen = stamp > 0 ? Date(timeIntervalSince1970: stamp) : nil
            case "kindle" where f.count >= 9:
                kindle.append(
                    KindleBook(
                        file: f[1], size: Int(f[2]) ?? 0, fromAmazon: f[3] == "amazon", metaTitle: f[4], author: f[5],
                        year: f[6], cover: f[7], inFolder: f[8] == "1"))
            default: break
            }
        }
        books = fresh
        kindleBooks = kindle
        kindleSeen = seen
        if !kindleConnected, !shownName.isEmpty { kindleName = shownName }
        macSelection.formIntersection(Set(fresh.map(\.path)))
        kindleSelection.formIntersection(Set(kindle.map(\.file)))
        // Lo planeado que ya no aplica (el libro desapareció o ya está donde debía) sale del plan.
        plan.removeAll { op in
            switch op {
            case .send(let p): return book(p) == nil || book(p)!.onKindle
            case .remove(let f): return !kindle.contains { $0.file == f }
            case .restore: return false
            case .fetch(let f): return !kindle.contains { $0.file == f && !$0.inFolder }
            }
        }
        await loadHistory()
        let pending = Set(fresh.filter { $0.verdict == "pendiente" }.map(\.path))
        if autoReview, ready, !busy, !pending.isEmpty, pending != triedPending {
            await review()
        }
    }

    func loadHistory() async {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let lines = await Engine.run(["historial"]).lines
        history = lines.enumerated().compactMap { i, line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 8, let date = formatter.date(from: f[0]) else { return nil }
            return HistoryEntry(
                id: lines.count - i, date: date, kindleName: f[2], action: f[3], file: f[4], title: f[5], backup: f[6],
                ok: f[7] == "ok")
        }
        backups = await Engine.run(["respaldos"]).lines.compactMap { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 10 else { return nil }
            return Backup(
                id: f[0], date: f[1], kindleName: f[2], file: f[3], title: f[4], author: f[5], bytes: Int(f[7]) ?? 0,
                cover: f[8], restoredAt: f[9])
        }
    }

    func checkRequirements() async {
        let wasReady = ready
        defer {
            // Recién quedó todo listo (por ejemplo, se instaló Calibre): se relee
            // para traer portadas y revisar lo pendiente con el antivirus.
            if !wasReady, ready, !requirements.isEmpty {
                Task {
                    await readKindle()
                    await refresh(autoReview: true, announce: true)
                }
            }
        }
        var found: [String: String] = [:]
        for line in await Engine.run(["requisitos"]).lines {
            let f = line.split(separator: "\t").map(String.init)
            if f.count >= 2 { found[f[0]] = f[1] }
            if f.count >= 3, f[0] == "calibre" { calibrePath = f[2] }
        }
        requirements = found
    }

    func downloadSignatures() async {
        guard !downloadingSignatures else { return }
        downloadingSignatures = true
        _ = await run(["firmas"])
        downloadingSignatures = false
        await checkRequirements()
    }

    /// Baja Calibre oficial, verifica que lo firmó su autor y lo instala (sin Homebrew).
    func installCalibre() async {
        guard !installingCalibre else { return }
        installingCalibre = true
        _ = await run(["instalar-calibre"])
        installingCalibre = false
        await checkRequirements()
    }

    /// Pregunta a GitHub por la versión publicada más reciente.
    func checkForUpdate(manual: Bool) async {
        let result = await Engine.run(["ultima-version"])
        guard result.status == 0, let latest = result.lines.first?.trimmingCharacters(in: .whitespaces),
            !latest.isEmpty
        else {
            if manual { fail("No pude revisar si hay versión nueva; revisa tu conexión.") }
            return
        }
        if Self.isNewer(latest, than: Self.currentVersion) {
            update = (latest, result.lines.dropFirst().joined(separator: "\n"))
        } else {
            update = nil
            if manual {
                status = "Tienes la versión más reciente (\(Self.currentVersion))."
                statusIsError = false
            }
        }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0
            let r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    /// Si la última actualización falló al cambiar la app, lo dice al abrir.
    private func reportUpdateResult() {
        let log = NSHomeDirectory() + "/Library/Caches/kindle-send/actualizacion.log"
        guard let text = try? String(contentsOfFile: log, encoding: .utf8),
            let last = text.split(separator: "\n").last
        else { return }
        if last.contains("FALLO") {
            fail("No pude completar la actualización; sigues en la \(Self.currentVersion). Vuelve a intentarlo desde el aviso.")
        }
        try? FileManager.default.removeItem(atPath: log)
    }

    /// Baja la versión nueva, la verifica y reinicia la app ya actualizada.
    func installUpdate() async {
        guard !busy, !updating else { return }
        updating = true
        let code = await run(["actualizar"])
        if code == 0 {
            NSApp.terminate(nil)
        } else {
            updating = false
        }
    }

    func review() async {
        guard !busy, ready else { return }
        triedPending = Set(books.filter { $0.verdict == "pendiente" }.map(\.path))
        activity = Self.reviewing
        _ = await run(["revisar"])
        activity = nil
        await refresh(autoReview: false)
    }

    // MARK: Plan

    func planSend(_ paths: [String]) {
        guard !applying else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            for path in paths {
                guard let book = book(path) else { continue }
                // Arrastrarlo de vuelta deshace un "quitar" planeado de ese mismo libro.
                if book.onKindle, plan.contains(.remove(book.kindleFile)) {
                    cancel(.remove(book.kindleFile))
                } else if canSend(book) {
                    plan.append(.send(path))
                    states[.send(path)] = .queued
                }
            }
            macSelection.removeAll()
        }
        lastResult = nil
    }

    func planRemove(_ files: [String]) {
        guard !applying else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            for file in files {
                guard let item = kindleBooks.first(where: { $0.file == file }), !item.fromAmazon else { continue }
                if !plan.contains(.remove(file)) {
                    plan.append(.remove(file))
                    states[.remove(file)] = .queued
                }
            }
            kindleSelection.removeAll()
        }
        lastResult = nil
    }

    func planRestore(_ ids: [String]) {
        guard !applying else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            for id in ids {
                guard let backup = backup(id), !plan.contains(.restore(id)) else { continue }
                // No se restaura encima de algo que ya está (salvo que se esté quitando).
                if kindleBooks.contains(where: { $0.file == backup.file }), !plan.contains(.remove(backup.file)) {
                    fail("«\(backup.title.isEmpty ? readableName(backup.file) : backup.title)» ya está en el Kindle.")
                    continue
                }
                plan.append(.restore(id))
                states[.restore(id)] = .queued
            }
        }
        lastResult = nil
    }

    /// Trae a la carpeta libros propios del Kindle que no están en ella. Los que
    /// ya tienen copia no hacen falta y se avisa.
    func planFetch(_ files: [String]) {
        guard !applying else { return }
        var already = 0
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            for file in files {
                guard let item = kindleBooks.first(where: { $0.file == file }), !item.fromAmazon else { continue }
                if item.inFolder {
                    already += 1
                } else if canFetch(item) {
                    plan.append(.fetch(file))
                    states[.fetch(file)] = .queued
                }
            }
            kindleSelection.removeAll()
        }
        if already > 0 {
            status = already == 1 ? "Ese libro ya está en tu carpeta." : "\(already) de esos libros ya están en tu carpeta."
            statusIsError = false
        }
        lastResult = nil
    }

    func cancel(_ op: PlanOp) {
        guard !applying else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            plan.removeAll { $0 == op }
            states[op] = nil
        }
    }

    func discardPlan() {
        guard !applying else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            plan.removeAll()
            states.removeAll()
            lastResult = nil
        }
    }

    /// Ejecuta el plan en una sola visita al Kindle y sigue el avance de cada libro.
    func apply() async {
        guard !plan.isEmpty, kindleConnected, !busy, ready else { return }
        let ops = plan
        var args = ["aplicar"]
        for op in ops {
            switch op {
            case .send(let p): args += ["--enviar", p]
            case .remove(let f): args += ["--quitar", f]
            case .restore(let b): args += ["--restaurar", b]
            case .fetch(let f): args += ["--traer", f]
            }
            states[op] = .queued
        }
        applying = true
        lastResult = nil
        status = "Aplicando el plan…"
        statusIsError = false
        let code = await run(args, env: ["KINDLE_SEND_EVENTOS": "1", "KINDLE_SEND_WAIT": "20"])
        // Lo que el script no reportó como listo quedó sin confirmar.
        for op in ops where states[op] != .done && !(states[op]?.isFailed ?? false) {
            states[op] = .failed(code == 0 ? "sin confirmar" : "no se aplicó")
        }
        let done = ops.filter { states[$0] == .done }
        lastResult = (done.count, ops.count - done.count)
        applying = false
        await refresh(autoReview: false)
        // Lo traído está también en el Kindle: en "Faltan" no se ve; se dice dónde está.
        let fetched = done.filter { if case .fetch = $0 { return true } else { return false } }.count
        if fetched > 0, !showAllMac {
            status = "Traídos a tu carpeta: \(fetched). Como también están en el Kindle, los ves en «Todos»."
            statusIsError = false
        }
        // Las palomitas se ven un momento antes de que lo aplicado salga del plan.
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            plan.removeAll { done.contains($0) }
            for op in done { states[op] = nil }
        }
    }

    // MARK: Respaldos y nombre

    func deleteBackups(_ ids: [String]) async {
        guard !ids.isEmpty, !busy else { return }
        _ = await run(["respaldo-borrar"] + ids)
        withAnimation { plan.removeAll { if case .restore(let b) = $0 { return ids.contains(b) } else { return false } } }
        await loadHistory()
    }

    func rename(_ name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !busy else { return }
        let result = await Engine.run(["nombre", trimmed])
        if result.status == 0, let line = result.lines.last {
            kindleName = line
        } else {
            fail(result.lines.last ?? "No pude cambiar el nombre.")
        }
    }

    // MARK: Arrastre

    /// Marca qué se arrastra y lo olvida al soltar el botón del mouse, aunque
    /// el arrastre se cancele (SwiftUI no avisa cuando termina).
    func beginDrag(_ kind: DragKind) {
        dragging = kind
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            while NSEvent.pressedMouseButtons != 0 {
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
            if dragging == kind { dragging = nil }
        }
    }

    /// Lo arrastrado: la selección si el libro tomado es parte de ella; si no, solo él.
    func dragIDs(_ id: String, selection: Set<String>) -> [String] {
        selection.contains(id) ? Array(selection) : [id]
    }

    // MARK: Utilidades

    private func fail(_ message: String) {
        status = message
        statusIsError = true
    }

    private func run(_ args: [String], env: [String: String] = [:]) async -> Int32 {
        let result = await Engine.run(args, env: env) { [weak self] line in
            Task { @MainActor in self?.handle(line) }
        }
        let visible = result.lines.filter { !$0.hasPrefix("§") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if let last = visible.last { status = last.trimmingCharacters(in: .whitespaces) }
        statusIsError = result.status != 0
        return result.status
    }

    /// Una línea del script: evento de avance de un libro, o mensaje para el pie.
    private func handle(_ line: String) {
        if line.hasPrefix("§") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 4, let op = PlanOp(event: f[1], item: f[3]) else { return }
            let detail = f.count > 4 ? f[4] : ""
            withAnimation(.easeInOut(duration: 0.2)) {
                switch f[2] {
                case "en-curso": states[op] = .running(detail)
                case "listo": states[op] = .done
                case "fallo": states[op] = .failed(detail)
                default: break
                }
            }
            return
        }
        status = line.trimmingCharacters(in: .whitespaces)
        statusIsError = false
    }

    /// Nombres, tamaños y fechas de los .epub de la carpeta, para notar cambios.
    private static func folderSignature(_ folder: String) -> String {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let items =
            (try? FileManager.default.contentsOfDirectory(
                at: URL(fileURLWithPath: folder), includingPropertiesForKeys: Array(keys))) ?? []
        return items.filter { $0.pathExtension == "epub" }
            .map { url -> String in
                let values = try? url.resourceValues(forKeys: keys)
                let modified = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
                return "\(url.lastPathComponent)|\(values?.fileSize ?? 0)|\(modified)"
            }
            .sorted().joined(separator: "\n")
    }

    // MARK: Captura

    // Solo para --snapshot: carga el estado una vez, sin temporizador ni revisión.
    func loadOnce() async {
        await loadFolder()
        let result = await Engine.run(["conectado"])
        kindleConnected = result.status == 0
        kindleChecked = true
        kindleName = result.lines.first.map { String($0.dropFirst("conectado: ".count)) } ?? ""
        await refresh(autoReview: false)
    }

    // Solo para --snapshot --demo: un plan a medio aplicar sobre los libros reales.
    func loadDemoPlan() {
        let sendable = books.filter(\.approved).prefix(2)
        for b in sendable {
            plan.append(.send(b.path))
        }
        if let first = sendable.first { states[.send(first.path)] = .running("convirtiendo") }
        if let own = ownKindleBooks.first {
            plan.append(.remove(own.file))
            states[.remove(own.file)] = .failed("no pude respaldarlo")
        }
        if let last = ownKindleBooks.last {
            plan.append(.fetch(last.file))
            states[.fetch(last.file)] = .running("revisando con el antivirus")
        }
        showAllMac = true
        hoverLink = ownKindleBooks.dropFirst(3).first?.file
    }
}
