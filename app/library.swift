// Vistas: tu carpeta a la izquierda, el Kindle a la derecha y el historial
// como panel lateral. Arrastrar de un lado al otro arma un plan; el plan se
// ve como tarjetas "fantasma" en el Kindle y se aplica desde la barra de abajo.
// Los destinos de arrastre solo se iluminan para lo que aceptan.
import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Piezas comunes

enum Palette {
    static let kindle = Color(red: 0, green: 0.66, blue: 0.88)  // azul Kindle del ícono
    static let amazon = Color(red: 1, green: 0.6, blue: 0)  // naranja Amazon del ícono
    static let remove = Color.red
}

/// Miniaturas ya leídas del disco, para no abrirlas en cada redibujo.
@MainActor
enum CoverCache {
    private static var images: [String: NSImage] = [:]

    static func image(_ path: String) -> NSImage? {
        guard !path.isEmpty else { return nil }
        if let image = images[path] { return image }
        let image = NSImage(contentsOfFile: path)
        images[path] = image
        return image
    }
}

/// Portada del libro, o una tapa lisa con el título si no tiene.
struct CoverView: View {
    let title: String
    let cover: String
    var tint: Color = Color(white: 0.45)

    var body: some View {
        Group {
            if let image = CoverCache.image(cover) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(colors: [tint.opacity(0.85), tint], startPoint: .top, endPoint: .bottom)
                    Text(title)
                        .font(.system(size: 11, weight: .semibold, design: .serif))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(8)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

struct Chip: View {
    let text: String
    var icon: String?
    let color: Color

    var body: some View {
        HStack(spacing: 3) {
            if let icon { Image(systemName: icon).font(.system(size: 9, weight: .bold)) }
            Text(text).font(.system(size: 10, weight: .semibold))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .foregroundStyle(color)
        .background(color.opacity(0.14), in: Capsule())
    }
}

/// Indicador del avance de un libro en el plan.
struct OpBadge: View {
    let state: OpState
    let label: String
    let color: Color

    var body: some View {
        switch state {
        case .queued: Chip(text: label, icon: "clock", color: color)
        case .running(let step):
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
                Text(step.isEmpty ? "en curso" : step).font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(color)
        case .done: Chip(text: "listo", icon: "checkmark", color: .green)
        case .failed(let why): Chip(text: why.isEmpty ? "falló" : why, icon: "exclamationmark.triangle.fill", color: .red)
        }
    }
}

/// Botón circular que aparece al pasar el mouse sobre una tarjeta.
struct HoverAction: View {
    let icon: String
    let color: Color
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(color, in: Circle())
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
        }
        .buttonStyle(.plain)
        .help(help)
        .transition(.scale.combined(with: .opacity))
    }
}

/// Lo que se ve bajo el puntero al arrastrar: la portada y cuántos van.
struct DragPreview: View {
    let title: String
    let cover: String
    let count: Int

    var body: some View {
        CoverView(title: title, cover: cover)
            .frame(width: 70, height: 105)
            .overlay(alignment: .topTrailing) {
                if count > 1 {
                    Text("\(count)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(minWidth: 22, minHeight: 22)
                        .background(Palette.kindle, in: Circle())
                        .offset(x: 8, y: -8)
                }
            }
            .padding(10)
    }
}

/// En la captura de --snapshot no hay arrastre: sus piezas nativas no se dibujan.
@MainActor var snapshotMode = false

/// Selección al hacer clic: ⌘ suma o quita; clic solo deja ese libro.
func clickSelect(_ id: String, in selection: inout Set<String>) {
    if NSEvent.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.shift) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    } else {
        selection = selection == [id] ? [] : [id]
    }
}

extension View {
    /// Recibe arrastres de texto (nuestros paneles) y, si se pide, archivos de Finder.
    func acceptDrops(
        files: Bool = false, isTargeted: Binding<Bool>, text: @escaping (String) -> Void,
        urls: @escaping ([URL]) -> Void = { _ in }
    ) -> some View {
        Group {
            if snapshotMode { self } else { dropTarget(files: files, isTargeted: isTargeted, text: text, urls: urls) }
        }
    }

    private func dropTarget(
        files: Bool, isTargeted: Binding<Bool>, text: @escaping (String) -> Void, urls: @escaping ([URL]) -> Void
    ) -> some View {
        onDrop(of: files ? [.utf8PlainText, .fileURL] : [.utf8PlainText], isTargeted: isTargeted) { providers in
            for provider in providers {
                if files, provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        if let url { DispatchQueue.main.async { urls([url]) } }
                    }
                } else {
                    _ = provider.loadObject(ofClass: NSString.self) { text_, _ in
                        if let s = text_ as? String { DispatchQueue.main.async { text(s) } }
                    }
                }
            }
            return true
        }
    }
}

/// Velo que cubre un panel cuando se le puede soltar algo.
struct DropVeil: View {
    let active: Bool
    let targeted: Bool
    let icon: String
    let text: String
    let color: Color

    var body: some View {
        if active {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(color, style: StrokeStyle(lineWidth: targeted ? 3 : 2, dash: targeted ? [] : [8, 6]))
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(color.opacity(targeted ? 0.12 : 0.04))
                )
                .overlay {
                    VStack(spacing: 8) {
                        Image(systemName: icon).font(.system(size: 30, weight: .semibold))
                        Text(text).font(.headline)
                    }
                    .foregroundStyle(color)
                    .padding(16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .scaleEffect(targeted ? 1.05 : 1)
                }
                .padding(8)
                .allowsHitTesting(false)
                .transition(.opacity)
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: targeted)
        }
    }
}

// MARK: - Gemelos

/// Dónde está dibujada cada tarjeta que tiene gemelo ("mac:" o "kindle:" + nombre en el Kindle).
struct TwinAnchors: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Reporta la posición de la tarjeta e ilumina si su gemelo está bajo el mouse.
    func twin(_ side: String, link: String, model: Model) -> some View {
        let lit = !link.isEmpty && model.hoverLink == link
        return self
            .anchorPreference(key: TwinAnchors.self, value: .bounds) { link.isEmpty ? [:] : [side + link: $0] }
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Palette.kindle.opacity(lit ? 0.14 : 0))
                    .padding(-6)
            }
            .animation(.easeOut(duration: 0.15), value: lit)
    }
}

/// Línea curva entre un libro y su gemelo del otro panel.
struct TwinLink: View {
    let from: CGRect
    let to: CGRect

    var body: some View {
        let a = CGPoint(x: from.maxX + 4, y: from.minY + from.height * 0.35)
        let b = CGPoint(x: to.minX - 4, y: to.minY + to.height * 0.35)
        let bend = max(60, abs(b.x - a.x) * 0.4)
        ZStack {
            Path { p in
                p.move(to: a)
                p.addCurve(to: b, control1: CGPoint(x: a.x + bend, y: a.y), control2: CGPoint(x: b.x - bend, y: b.y))
            }
            .stroke(Palette.kindle, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [7, 5]))
            .shadow(color: Palette.kindle.opacity(0.5), radius: 3)
            Circle().fill(Palette.kindle).frame(width: 9, height: 9).position(a)
            Circle().fill(Palette.kindle).frame(width: 9, height: 9).position(b)
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

// MARK: - Ventana

struct RootView: View {
    @ObservedObject var model: Model
    var animated = true  // false solo para la captura de --snapshot
    @State var showHistory = false
    @State private var renaming = false
    @State private var newName = ""
    @Environment(\.openWindow) private var openWindow

    init(model: Model, animated: Bool = true, showHistory: Bool = false) {
        self.model = model
        self.animated = animated
        self._showHistory = State(initialValue: showHistory)
    }

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(model: model, showHistory: $showHistory) {
                newName = model.kindleName
                renaming = true
            }
            Divider()
            if model.update != nil {
                UpdateBanner(model: model)
                    .transition(.move(edge: .top).combined(with: .opacity))
                Divider()
            }
            panes
            PlanBar(model: model)
        }
        .frame(minWidth: 900, minHeight: 600)
        .background(Color(nsColor: .windowBackgroundColor))
        .onExitCommand {
            model.macSelection.removeAll()
            model.kindleSelection.removeAll()
        }
        .overlay {
            if !model.requirements.isEmpty, !model.ready || model.translocated {
                SetupView(model: model).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: model.ready)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.update?.version)
        .task {
            // `--leer <archivo>` al abrir la app: abre ese libro en el lector.
            if animated, let path = launchArgument(after: "--leer") { openWindow(id: "lector", value: path) }
        }
        .alert("Nombre de este Kindle en la app", isPresented: $renaming) {
            TextField("Nombre", text: $newName)
            Button("Guardar") { Task { await model.rename(newName) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Es la etiqueta con la que la app reconoce este Kindle. El nombre del aparato se cambia en el Kindle o en Amazon.")
        }
    }

    // Paneles fijos (no HSplitView): la línea entre gemelos tiene que cruzar de
    // un panel al otro, y la división nativa de macOS no lo deja dibujar.
    private var panes: some View {
        HStack(spacing: 0) {
            MacPane(model: model, scrolls: animated).frame(minWidth: 340, maxWidth: .infinity)
            Divider()
            KindlePane(model: model, scrolls: animated).frame(minWidth: 340, maxWidth: .infinity)
            if showHistory {
                Divider()
                HistoryPanel(model: model, scrolls: animated)
                    .frame(width: 320)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .overlayPreferenceValue(TwinAnchors.self) { anchors in
            GeometryReader { proxy in
                if let link = model.hoverLink, let a = anchors["mac:" + link], let b = anchors["kindle:" + link] {
                    TwinLink(from: proxy[a], to: proxy[b])
                }
            }
            .clipped()
        }
    }
}

/// Aviso de versión nueva: un clic la baja, la verifica y reinicia la app.
struct UpdateBanner: View {
    @ObservedObject var model: Model
    @State private var showNotes = false

    var body: some View {
        if let update = model.update {
            HStack(spacing: 10) {
                Image(systemName: model.updating ? "arrow.triangle.2.circlepath" : "arrow.down.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Palette.kindle)
                    .symbolEffect(.pulse, isActive: model.updating)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Kindle 4 All \(update.version) disponible").font(.headline)
                    Text(model.updating ? model.status : "Tienes la \(Model.currentVersion). Se actualiza en un momento y conserva tus datos.")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if !update.notes.isEmpty, !model.updating {
                    Button("Qué cambió") { showNotes.toggle() }
                        .buttonStyle(.link)
                        .popover(isPresented: $showNotes, arrowEdge: .bottom) {
                            ScrollView {
                                Text(update.notes).frame(maxWidth: .infinity, alignment: .leading).padding(14)
                            }
                            .frame(width: 360, height: 180)
                        }
                }
                Spacer()
                if model.updating {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Más tarde") { withAnimation { model.update = nil } }.buttonStyle(.bordered)
                    Button("Actualizar") { Task { await model.installUpdate() } }
                        .buttonStyle(.borderedProminent)
                        .tint(Palette.kindle)
                        .disabled(model.busy)
                        .help(model.busy ? "Espera a que termine la tarea en curso" : "Baja, verifica y reinicia la app")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Palette.kindle.opacity(0.08))
        }
    }
}

struct HeaderBar: View {
    @ObservedObject var model: Model
    @Binding var showHistory: Bool
    let rename: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Circle()
                    .fill(model.kindleConnected ? Color.green : Color.secondary.opacity(0.5))
                    .frame(width: 9, height: 9)
                    .shadow(color: model.kindleConnected ? .green.opacity(0.6) : .clear, radius: 3)
                Text(!model.kindleChecked ? "Buscando Kindle…" : model.kindleConnected ? model.kindleName : "Kindle no conectado")
                    .font(.headline)
            }
            if model.kindleConnected {
                Menu {
                    Button("Cambiar etiqueta en la app…", action: rename)
                    Button("Cambiar el nombre del aparato en Amazon…") {
                        NSWorkspace.shared.open(URL(string: "https://www.amazon.com.mx/hz/mycd/digital-console/alldevices")!)
                    }
                } label: {
                    Image(systemName: "pencil")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Nombre de este Kindle")
                .disabled(model.busy)
            }
            if let activity = model.activity {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(activity).foregroundStyle(.secondary)
                }
                .transition(.opacity)
            }
            Spacer()
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showHistory.toggle() }
            } label: {
                Label("Historial", systemImage: "clock.arrow.circlepath")
            }
            .buttonStyle(.bordered)
            .tint(showHistory ? Palette.kindle : nil)
            .keyboardShortcut("y", modifiers: .command)
            .help("Historial y respaldos (⌘Y)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

// MARK: - Carpeta

struct MacPane: View {
    @ObservedObject var model: Model
    let scrolls: Bool
    @State private var targeted = false

    /// Lo que va a llegar a la carpeta desde el Kindle.
    private var incoming: [PlanOp] { model.plan.filter { if case .fetch = $0 { return true } else { return false } } }

    private let columns = [GridItem(.adaptive(minimum: 112, maximum: 132), spacing: 16, alignment: .top)]

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(
                icon: "folder.fill", title: "Mi carpeta",
                countText: model.showAllMac ? "\(model.books.count)" : "\(model.visibleBooks.count) de \(model.books.count)",
                color: .secondary, subtitle: (model.folder as NSString).abbreviatingWithTildeInPath
            ) {
                Picker("Mostrar", selection: $model.showAllMac) {
                    Text("Faltan").tag(false)
                    Text("Todos").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("Faltan: solo lo que aún no está en el Kindle. Todos: toda la carpeta.")
                if !model.macSelection.isEmpty {
                    Button {
                        model.planSend(Array(model.macSelection))
                    } label: {
                        Label("Al Kindle", systemImage: "arrow.right")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Palette.kindle)
                    .disabled(model.applying)
                }
                Button("Cambiar…") { model.chooseFolder() }
                    .buttonStyle(.bordered)
                    .disabled(model.busy)
            }
            if let step = model.folderStep, !model.books.isEmpty {
                PaneLoading(icon: "folder", title: "", step: step, note: "", color: .secondary, full: false)
            } else if model.reviewingFolder {
                PaneLoading(
                    icon: "shield", title: "", step: "Revisando libros nuevos con el antivirus…",
                    note: "Hasta que pasen no se pueden enviar", color: .orange, full: false)
            }
            if !model.suggestions.isEmpty, model.plan.isEmpty {
                SuggestionBanner(count: model.suggestions.count, kindle: model.kindleName) {
                    model.planSend(model.suggestions.map(\.path))
                }
            }
            content
        }
        .overlay {
            DropVeil(
                active: model.dragging == .kindleBooks, targeted: targeted, icon: "square.and.arrow.down",
                text: "Suelta para traerlo a tu carpeta\n(se revisa con el antivirus)", color: .green)
        }
        .acceptDrops(
            files: true, isTargeted: $targeted,
            text: { text in
                if let (kind, ids) = DragPayload.decode(text), kind == .kindleBooks { model.planFetch(ids) }
            },
            urls: { model.importFiles($0) })
    }

    @ViewBuilder private var content: some View {
        if model.folder.isEmpty || (model.folderStep != nil && model.books.isEmpty) {
            PaneLoading(
                icon: "folder.fill", title: "Leyendo tu carpeta", step: model.folderStep ?? "Abriendo tu carpeta…",
                note: "La primera vez se leen el título, el autor y la portada de cada libro.",
                color: .secondary, full: true)
        } else if model.books.isEmpty && incoming.isEmpty {
            EmptyState(
                icon: "books.vertical", title: "No hay libros .epub en esta carpeta",
                text: "Arrastra aquí archivos .epub desde Finder; se revisan solos con el antivirus.")
        } else if model.visibleBooks.isEmpty && incoming.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 40)).foregroundStyle(Palette.kindle)
                Text("Todo tu carpeta ya está en \(model.kindleName.isEmpty ? "el Kindle" : model.kindleName)")
                    .font(.headline)
                Text("Agrega libros arrastrando .epub desde Finder.").font(.callout).foregroundStyle(.secondary)
                Button("Mostrar todos") { withAnimation { model.showAllMac = true } }.buttonStyle(.link)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let grid = LazyVGrid(columns: columns, spacing: 20) {
                ForEach(incoming) { op in GhostCard(model: model, op: op) }
                ForEach(model.visibleBooks) { book in MacCard(model: model, book: book) }
            }
            .padding(16)
            if scrolls { ScrollView { grid } } else { grid; Spacer(minLength: 0) }
        }
    }
}

struct PaneHeader<Actions: View>: View {
    let icon: String
    let title: String
    let countText: String
    let color: Color
    let subtitle: String
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(title).font(.title3.weight(.semibold))
                    Text(countText)
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.15), in: Capsule())
                }
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
            Spacer(minLength: 8)
            actions
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

struct SuggestionBanner: View {
    let count: Int
    let kindle: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles").foregroundStyle(Palette.amazon)
            Text("\(count) \(count == 1 ? "libro aprobado no está" : "libros aprobados no están") en \(kindle.isEmpty ? "el Kindle" : kindle)")
                .font(.callout)
            Spacer()
            Button("Agregar todos", action: action).buttonStyle(.link)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Palette.amazon.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 36)).foregroundStyle(.tertiary)
            Text(title).font(.headline)
            Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MacCard: View {
    @ObservedObject var model: Model
    let book: Book
    @State private var hover = false
    @Environment(\.openWindow) private var openWindow

    private func read() {
        UserDefaults.standard.set(book.title, forKey: "titulo:" + book.path)
        openWindow(id: "lector", value: book.path)
    }

    /// Cuánto se lleva leído en el lector de la app (nada si no se ha abierto).
    private var readFraction: Double? {
        _ = model.readingTick
        return Reading.progress(book.path)
    }

    private var selected: Bool { model.macSelection.contains(book.path) }
    private var planState: OpState? { model.state(.send(book.path)) }
    private var sendable: Bool { model.canSend(book) }

    /// Este libro, o la selección si es parte de ella (solo lo que se puede enviar).
    private var dragged: [String] {
        let ids = model.dragIDs(book.path, selection: model.macSelection).filter { model.book($0).map(model.canSend) ?? false }
        return ids.isEmpty ? [book.path] : ids
    }

    private func link(_ inside: Bool, _ file: String) {
        guard !file.isEmpty else { return }
        withAnimation(.easeOut(duration: 0.15)) {
            if inside { model.hoverLink = file } else if model.hoverLink == file { model.hoverLink = nil }
        }
    }

    private var help: String {
        switch book.verdict {
        case "aprobado":
            let checks = "ClamAV: \(book.detail) · En línea: \(book.online)"
            if book.onKindle { return checks + "\nYa está en el Kindle." }
            return checks + "\nArrástralo al Kindle para enviarlo."
        case "bloqueado": return "Bloqueado por el antivirus: \(book.detail) · \(book.online). No se puede enviar."
        default: return "Sin veredicto del antivirus todavía; no se puede enviar."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CoverView(title: book.title, cover: book.cover)
                .frame(width: 112, height: 168)
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(selected ? Palette.kindle : Color.black.opacity(0.1), lineWidth: selected ? 3 : 0.5)
                }
                .overlay(alignment: .topTrailing) {
                    if book.onKindle {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.white, Palette.kindle)
                            .padding(5)
                            .help("Ya está en el Kindle")
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if hover, sendable, !model.applying {
                        HoverAction(icon: "arrow.right", color: Palette.kindle, help: "Agregar al plan para el Kindle") {
                            model.planSend([book.path])
                        }
                        .padding(6)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if hover, book.verdict != "bloqueado" {
                        HoverAction(icon: "book.fill", color: .black.opacity(0.7), help: "Leer (doble clic)", action: read)
                            .padding(6)
                    }
                }
                .overlay(alignment: .bottom) {
                    if let f = readFraction {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(.black.opacity(0.35))
                                Rectangle().fill(Palette.amazon).frame(width: geo.size.width * f)
                            }
                        }
                        .frame(height: 4)
                        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 5, bottomTrailingRadius: 5))
                        .help("Llevas \(Int(f * 100))% leído")
                    }
                }
                .shadow(color: .black.opacity(selected ? 0.3 : 0.18), radius: selected ? 6 : 3, y: 2)
                .saturation(book.verdict == "bloqueado" ? 0 : 1)
                .opacity(planState != nil ? 0.55 : (book.verdict == "bloqueado" ? 0.5 : 1))
                .scaleEffect(hover ? 1.03 : 1)
            Text(book.title).font(.system(size: 12, weight: .semibold)).lineLimit(2).frame(height: 30, alignment: .topLeading)
            Text(book.author.isEmpty ? "Autor desconocido" : book.author)
                .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            statusLine
        }
        .frame(width: 112)
        .twin("mac:", link: book.onKindle ? book.kindleFile : "", model: model)
        .contentShape(Rectangle())
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.15)) { hover = inside }
            link(inside, book.onKindle ? book.kindleFile : "")
        }
        .onTapGesture { clickSelect(book.path, in: &model.macSelection) }
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            if book.verdict != "bloqueado" {
                model.macSelection = [book.path]
                read()
            }
        })
        .contextMenu {
            Button("Leer", action: read).disabled(book.verdict == "bloqueado")
            if sendable { Button("Agregar al Kindle") { model.planSend([book.path]) } }
            Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: book.path)]) }
        }
        .help(help)
        .modifier(DragSource(enabled: sendable && !model.applying) {
            model.beginDrag(.macBooks)
            return DragPayload.encode(.macBooks, dragged)
        } count: {
            dragged.count
        } preview: { count in
            DragPreview(title: book.title, cover: book.cover, count: count)
        })
    }

    @ViewBuilder private var statusLine: some View {
        if let f = readFraction, planState == nil, book.approved {
            HStack(spacing: 4) {
                Chip(text: "\(Int(f * 100))% leído", icon: "book", color: Palette.amazon)
                if book.onKindle { Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(Palette.kindle).help("En el Kindle") }
            }
        } else if let planState {
            OpBadge(state: planState, label: "por enviar", color: Palette.kindle)
        } else {
            switch book.verdict {
            case "aprobado":
                if book.onKindle { Chip(text: "En el Kindle", icon: "checkmark", color: Palette.kindle) } else { Chip(text: "Aprobado", color: .green) }
            case "bloqueado": Chip(text: "Bloqueado", icon: "xmark.shield", color: .red)
            default:
                if model.activity != nil { Chip(text: "Revisando…", color: .orange) } else { Chip(text: "Sin revisar", color: .gray) }
            }
        }
    }
}

/// Hace arrastrable una tarjeta. `start` arma el contenido y avisa que empezó
/// el arrastre; `count` (sin efectos) dice cuántos van, para la miniatura.
struct DragSource<Preview: View>: ViewModifier {
    let enabled: Bool
    let start: () -> String
    let count: () -> Int
    let preview: (Int) -> Preview

    init(
        enabled: Bool, start: @escaping () -> String, count: @escaping () -> Int,
        @ViewBuilder preview: @escaping (Int) -> Preview
    ) {
        self.enabled = enabled
        self.start = start
        self.count = count
        self.preview = preview
    }

    func body(content: Content) -> some View {
        if enabled && !snapshotMode {
            content.onDrag {
                NSItemProvider(object: MainActor.assumeIsolated { start() } as NSString)
            } preview: {
                preview(MainActor.assumeIsolated { count() })
            }
        } else {
            content
        }
    }
}

// MARK: - Kindle

struct KindlePane: View {
    @ObservedObject var model: Model
    let scrolls: Bool
    @State private var targeted = false
    @State private var trashTargeted = false
    @State private var showDictionaries = false

    private let columns = [GridItem(.adaptive(minimum: 112, maximum: 132), spacing: 16, alignment: .top)]

    private var incoming: [PlanOp] {
        model.plan.filter {
            switch $0 {
            case .remove, .fetch: return false
            default: return true
            }
        }
    }

    private var subtitle: String {
        if model.kindleConnected { return "Conectado · lo que ves es lo que hay en el aparato" }
        if let seen = model.kindleSeen {
            return "Desconectado · así estaba " + seen.formatted(.relative(presentation: .named))
        }
        return "Conecta tu Kindle por USB"
    }

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(
                icon: "book.closed.fill", title: model.kindleName.isEmpty ? "Kindle" : model.kindleName,
                countText: "\(model.ownKindleBooks.count + model.amazonBooks.count)", color: Palette.kindle, subtitle: subtitle
            ) {
                if model.kindleSelection.contains(where: { f in model.kindleBooks.contains { $0.file == f && model.canFetch($0) } }) {
                    Button {
                        model.planFetch(Array(model.kindleSelection))
                    } label: {
                        Label("A tu carpeta", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.applying)
                }
                if !model.kindleSelection.isEmpty {
                    Button(role: .destructive) {
                        model.planRemove(Array(model.kindleSelection))
                    } label: {
                        Label("Quitar", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.delete, modifiers: [])
                    .disabled(model.applying)
                }
            }
            content
            if model.dragging == .kindleBooks || trashTargeted {
                TrashZone(targeted: trashTargeted)
                    .acceptDrops(isTargeted: $trashTargeted) { text in
                        if let (kind, ids) = DragPayload.decode(text), kind == .kindleBooks { model.planRemove(ids) }
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(Palette.kindle.opacity(0.03))
        .overlay {
            DropVeil(
                active: model.dragging == .macBooks || model.dragging == .backup, targeted: targeted,
                icon: model.dragging == .backup ? "arrow.uturn.backward.circle" : "arrow.down.to.line.circle",
                text: model.dragging == .backup ? "Suelta para restaurarlo al Kindle" : "Suelta para enviarlo al Kindle",
                color: Palette.kindle)
        }
        .acceptDrops(isTargeted: $targeted) { text in
            guard let (kind, ids) = DragPayload.decode(text) else { return }
            switch kind {
            case .macBooks: model.planSend(ids)
            case .backup: model.planRestore(ids)
            case .kindleBooks: break
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: model.dragging)
    }

    @ViewBuilder private var content: some View {
        if !model.kindleChecked {
            PaneLoading(
                icon: "magnifyingglass", title: "Buscando tu Kindle", step: "Revisando los puertos USB…",
                note: "Si ya está conectado, desbloquéalo.", color: Palette.kindle, full: true)
        } else if model.readingKindle && model.kindleBooks.isEmpty {
            PaneLoading(
                icon: "book.closed.fill", title: "Leyendo tu Kindle", step: model.kindleStep,
                note: "La primera vez puede tardar un poco: se leen las portadas de tus libros.\nNo desconectes el Kindle.",
                color: Palette.kindle, full: true)
        } else if model.kindleBooks.isEmpty && incoming.isEmpty {
            EmptyState(
                icon: model.kindleConnected ? "tray" : "cable.connector",
                title: model.kindleConnected ? "Este Kindle no tiene libros tuyos" : "Conecta tu Kindle",
                text: model.kindleConnected
                    ? "Arrastra libros desde tu carpeta para enviarlos."
                    : "Por USB y desbloqueado. Mientras, puedes ir armando el plan.")
        } else {
            let stack = VStack(alignment: .leading, spacing: 0) {
                if model.readingKindle {
                    PaneLoading(
                        icon: "book.closed.fill", title: "", step: model.kindleStep, note: "No desconectes el Kindle",
                        color: Palette.kindle, full: false)
                }
                SectionTitle(
                    icon: "person.crop.circle", title: "Tuyos", count: model.ownKindleBooks.count,
                    note: "los que mandaste; puedes quitarlos", color: Palette.kindle)
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(incoming) { op in GhostCard(model: model, op: op) }
                    ForEach(model.ownKindleBooks) { item in KindleCard(model: model, item: item) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                if !model.amazonBooks.isEmpty || !model.amazonDictionaries.isEmpty { amazonSection }
            }
            .opacity(model.kindleConnected ? 1 : 0.6)
            if scrolls { ScrollView { stack } } else { stack; Spacer(minLength: 0) }
        }
    }

    // Lo de Amazon: se ve con su portada pero no se arrastra ni se quita.
    private var amazonSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider().padding(.horizontal, 16)
            SectionTitle(
                icon: "lock.fill", title: "De Amazon", count: model.amazonBooks.count,
                note: "solo lectura · se administran desde el Kindle o Amazon", color: Palette.amazon)
            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(model.amazonBooks) { item in AmazonCard(item: item) }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            if !model.amazonDictionaries.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { showDictionaries.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                                .rotationEffect(.degrees(showDictionaries ? 90 : 0))
                            Image(systemName: "character.book.closed").foregroundStyle(Palette.amazon)
                            Text("\(model.amazonDictionaries.count) diccionarios").foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if showDictionaries {
                        ForEach(model.amazonDictionaries) { item in
                            Text(item.title).font(.caption).foregroundStyle(.secondary).padding(.leading, 30)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
    }
}

/// Indicador de que un panel está trabajando: el paso actual y un aviso.
/// Sin contenido en pantalla ocupa el panel; si ya hay, es una franja arriba.
struct PaneLoading: View {
    let icon: String
    let title: String
    let step: String
    let note: String
    let color: Color
    let full: Bool
    @State private var pulse = false

    var body: some View {
        if full {
            VStack(spacing: 14) {
                ZStack {
                    Circle().fill(color.opacity(0.12)).frame(width: 96, height: 96)
                        .scaleEffect(pulse ? 1.12 : 0.92)
                    Image(systemName: icon).font(.system(size: 38)).foregroundStyle(color)
                }
                .onAppear {
                    withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { pulse = true }
                }
                Text(title).font(.title3.weight(.semibold))
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(step).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                        .multilineTextAlignment(.center)
                        .animation(.easeInOut(duration: 0.2), value: step)
                }
                if !note.isEmpty {
                    Text(note).font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                }
            }
            .padding(30)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(step).font(.callout).lineLimit(1)
                Spacer()
                if !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

extension Model {
    /// Paso que se muestra al leer el Kindle (el script dice "Kindle: …" al empezar).
    var kindleStep: String {
        let s = status.trimmingCharacters(in: .whitespaces)
        return s.isEmpty || s.hasPrefix("Kindle:") ? "Conectando con el Kindle…" : s
    }
}

struct SectionTitle: View {
    let icon: String
    let title: String
    let count: Int
    let note: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(color)
            Text(title).font(.headline)
            Text("\(count)").font(.caption.weight(.bold)).foregroundStyle(.secondary)
            Text(note).font(.caption).foregroundStyle(.tertiary).lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }
}

/// Libro de Amazon: con su portada y un candado; no se arrastra ni se quita.
/// Para leerlo, la app oficial de Kindle (viene cifrado para tu cuenta).
struct AmazonCard: View {
    let item: KindleBook
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CoverView(title: item.title, cover: item.cover, tint: Palette.amazon)
                .frame(width: 112, height: 168)
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.black.opacity(0.1), lineWidth: 0.5)
                }
                .overlay(alignment: .bottomLeading) {
                    if hover {
                        HoverAction(icon: "book.fill", color: Palette.amazon, help: "Leer en la app Kindle", action: openKindleApp)
                            .padding(6)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(Palette.amazon, in: Circle())
                        .padding(5)
                }
                .shadow(color: .black.opacity(0.15), radius: 3, y: 2)
            Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(2).frame(height: 30, alignment: .topLeading)
            Text(" ").font(.system(size: 11))
            Chip(text: item.amazonKind, icon: "a.circle", color: Palette.amazon)
        }
        .frame(width: 112)
        .contentShape(Rectangle())
        .onHover { inside in withAnimation(.easeOut(duration: 0.15)) { hover = inside } }
        .onTapGesture(count: 2, perform: openKindleApp)
        .contextMenu { Button("Leer en la app Kindle", action: openKindleApp) }
        .help("De Amazon, solo lectura. Doble clic para leerlo en la app Kindle (viene cifrado para tu cuenta).")
    }
}

struct KindleCard: View {
    @ObservedObject var model: Model
    let item: KindleBook
    @State private var hover = false

    private var selected: Bool { model.kindleSelection.contains(item.file) }
    private var planState: OpState? { model.state(.remove(item.file)) }
    private var fetchState: OpState? { model.state(.fetch(item.file)) }

    private func link(_ inside: Bool, _ file: String) {
        guard !file.isEmpty else { return }
        withAnimation(.easeOut(duration: 0.15)) {
            if inside { model.hoverLink = file } else if model.hoverLink == file { model.hoverLink = nil }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CoverView(title: item.title, cover: item.cover, tint: Palette.kindle.opacity(0.8))
                .frame(width: 112, height: 168)
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(
                            planState != nil ? Palette.remove : (selected ? Palette.kindle : Color.black.opacity(0.1)),
                            lineWidth: planState != nil || selected ? 3 : 0.5)
                }
                .overlay {
                    if planState != nil {
                        Image(systemName: "trash.fill")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(12)
                            .background(Palette.remove.opacity(0.85), in: Circle())
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if hover, !model.applying {
                        if planState != nil {
                            HoverAction(icon: "arrow.uturn.backward", color: .gray, help: "Deshacer: dejarlo en el Kindle") {
                                model.cancel(.remove(item.file))
                            }
                            .padding(6)
                        } else {
                            HoverAction(icon: "trash", color: Palette.remove, help: "Quitar del Kindle (queda copia en la Mac)") {
                                model.planRemove([item.file])
                            }
                            .padding(6)
                        }
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if hover, !model.applying, planState == nil, model.canFetch(item) {
                        HoverAction(icon: "square.and.arrow.down", color: .green, help: "Traer a tu carpeta (se revisa con el antivirus)") {
                            model.planFetch([item.file])
                        }
                        .padding(6)
                    }
                }
                .shadow(color: .black.opacity(selected ? 0.3 : 0.18), radius: selected ? 6 : 3, y: 2)
                .saturation(planState != nil ? 0.1 : 1)
                .opacity(planState == .done ? 0.3 : 1)
                .scaleEffect(hover ? 1.03 : 1)
            Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(2).frame(height: 30, alignment: .topLeading)
                .strikethrough(planState != nil, color: Palette.remove)
            Text(item.author.isEmpty ? " " : item.author).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            if let planState {
                OpBadge(state: planState, label: "por quitar", color: Palette.remove)
            } else if let fetchState {
                OpBadge(state: fetchState, label: "por traer", color: .green)
            } else if !item.inFolder {
                Chip(text: "Sin copia en la carpeta", icon: "exclamationmark.circle", color: Palette.amazon)
                    .help("Si lo quitas, queda un respaldo en la Mac que puedes restaurar desde el Historial.")
            } else {
                Chip(text: "También en tu carpeta", icon: "link", color: Palette.kindle)
            }
        }
        .frame(width: 112)
        .twin("kindle:", link: item.inFolder ? item.file : "", model: model)
        .contentShape(Rectangle())
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.15)) { hover = inside }
            link(inside, item.inFolder ? item.file : "")
        }
        .onTapGesture { clickSelect(item.file, in: &model.kindleSelection) }
        .contextMenu {
            if model.canFetch(item) { Button("Traer a tu carpeta") { model.planFetch([item.file]) } }
            if planState == nil { Button("Quitar del Kindle…", role: .destructive) { model.planRemove([item.file]) } }
        }
        .modifier(DragSource(enabled: planState == nil && !model.applying) {
            model.beginDrag(.kindleBooks)
            return DragPayload.encode(.kindleBooks, model.dragIDs(item.file, selection: model.kindleSelection))
        } count: {
            model.dragIDs(item.file, selection: model.kindleSelection).count
        } preview: { count in
            DragPreview(title: item.title, cover: item.cover, count: count)
        })
    }
}

/// Lo que va a llegar al Kindle: un envío o una restauración planeados.
struct GhostCard: View {
    @ObservedObject var model: Model
    let op: PlanOp
    @State private var hover = false

    private var info: (title: String, author: String, cover: String, label: String) {
        switch op {
        case .send(let path):
            let book = model.book(path)
            return (book?.title ?? readableName(path), book?.author ?? "", book?.cover ?? "", "por enviar")
        case .restore(let id):
            let b = model.backup(id)
            return (b.map { $0.title.isEmpty ? readableName($0.file) : $0.title } ?? id, b?.author ?? "", b?.cover ?? "", "por restaurar")
        case .remove(let file): return (readableName(file), "", "", "por quitar")
        case .fetch(let file):
            let item = model.kindleBooks.first { $0.file == file }
            return (item?.title ?? readableName(file), item?.author ?? "", item?.cover ?? "", "por traer")
        }
    }

    var body: some View {
        let state = model.state(op) ?? .queued
        VStack(alignment: .leading, spacing: 4) {
            CoverView(title: info.title, cover: info.cover)
                .frame(width: 112, height: 168)
                .opacity(state == .done ? 1 : 0.45)
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(
                            state.isFailed ? Color.red : Palette.kindle,
                            style: StrokeStyle(lineWidth: 2, dash: state == .done ? [] : [6, 4]))
                }
                .overlay {
                    if state.isRunning {
                        ProgressView().controlSize(.large).padding(10).background(.regularMaterial, in: Circle())
                    } else if state == .done {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(.white, .green)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if hover, !model.applying, state != .done {
                        Button {
                            model.cancel(op)
                        } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 20)).foregroundStyle(.white, .gray)
                        }
                        .buttonStyle(.plain)
                        .help("Sacar del plan")
                        .padding(4)
                    }
                }
            Text(info.title).font(.system(size: 12, weight: .semibold)).lineLimit(2).frame(height: 30, alignment: .topLeading)
                .foregroundStyle(.secondary)
            Text(info.author.isEmpty ? " " : info.author).font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
            OpBadge(state: state, label: info.label, color: { if case .fetch = op { return Color.green } else { return Palette.kindle } }())
        }
        .frame(width: 112)
        .onHover { inside in withAnimation(.easeOut(duration: 0.15)) { hover = inside } }
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }
}

struct TrashZone: View {
    let targeted: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: targeted ? "trash.fill" : "trash").font(.system(size: 18, weight: .semibold))
            Text(targeted ? "Suelta para quitarlo del Kindle" : "Arrastra aquí para quitar del Kindle · queda copia en la Mac")
                .font(.callout.weight(.medium))
        }
        .foregroundStyle(targeted ? .white : Palette.remove)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(targeted ? Palette.remove : Palette.remove.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Palette.remove, style: StrokeStyle(lineWidth: 2, dash: targeted ? [] : [8, 5]))
        )
        .scaleEffect(targeted ? 1.02 : 1)
        .padding(12)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: targeted)
    }
}

// MARK: - Plan

struct PlanBar: View {
    @ObservedObject var model: Model

    private var progress: (done: Int, total: Int) {
        (model.plan.filter { model.state($0) == .done || (model.state($0)?.isFailed ?? false) }.count, model.plan.count)
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                if model.applying {
                    applyingView
                } else if !model.plan.isEmpty {
                    planSummary
                } else if let result = model.lastResult {
                    resultView(result)
                } else {
                    Text(model.ticker)
                        .font(.callout)
                        .foregroundStyle(model.statusIsError ? Color.red : Color.secondary)
                        .lineLimit(1)
                    Spacer()
                    if model.hasPending, !model.busy {
                        Button("Revisar con el antivirus") { Task { await model.review() } }.buttonStyle(.bordered)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(model.plan.isEmpty ? Color.clear : Palette.kindle.opacity(0.07))
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.plan.count)
        .animation(.easeInOut(duration: 0.2), value: model.applying)
    }

    private var planSummary: some View {
        let p = model.planned
        let failed = model.plan.filter { model.state($0)?.isFailed ?? false }.count
        return Group {
            Image(systemName: "list.bullet.clipboard").foregroundStyle(Palette.kindle)
            Text("Plan para \(model.kindleName.isEmpty ? "el Kindle" : model.kindleName)").font(.headline)
            if p.send > 0 { Chip(text: "\(p.send) por enviar", icon: "arrow.right", color: Palette.kindle) }
            if p.remove > 0 { Chip(text: "\(p.remove) por quitar", icon: "trash", color: Palette.remove) }
            if p.restore > 0 { Chip(text: "\(p.restore) por restaurar", icon: "arrow.uturn.backward", color: .green) }
            if p.fetch > 0 {
                Chip(text: "\(p.fetch) por traer", icon: "square.and.arrow.down", color: .green)
                    .help("Se copian a una cuarentena, se revisan con el antivirus y solo si pasan entran a tu carpeta como EPUB.")
            }
            if failed > 0 { Chip(text: "\(failed) con error", icon: "exclamationmark.triangle.fill", color: .red) }
            Spacer()
            if !model.kindleConnected {
                Text("Conecta el Kindle para aplicar").font(.callout).foregroundStyle(.secondary)
            }
            Button("Descartar", role: .cancel) { model.discardPlan() }.buttonStyle(.bordered)
            Button {
                Task { await model.apply() }
            } label: {
                Label(failed > 0 ? "Reintentar" : "Aplicar", systemImage: "checkmark")
                    .padding(.horizontal, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.kindle)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!model.kindleConnected || model.busy)
            .help("Aplicar el plan en el Kindle (⌘↩)")
        }
    }

    private var applyingView: some View {
        let p = progress
        return Group {
            ProgressView(value: Double(p.done), total: Double(max(p.total, 1)))
                .progressViewStyle(.linear)
                .tint(Palette.kindle)
                .frame(width: 180)
            Text("Aplicando \(p.done) de \(p.total)…").font(.headline)
            Text(model.status).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            Text("No desconectes el Kindle").font(.callout.weight(.medium)).foregroundStyle(Palette.amazon)
        }
    }

    private func resultView(_ r: (done: Int, failed: Int)) -> some View {
        Group {
            Image(systemName: r.failed == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(r.failed == 0 ? .green : .orange)
            Text(r.failed == 0 ? "Listo: \(r.done) \(r.done == 1 ? "cambio aplicado" : "cambios aplicados")" : "\(r.done) aplicados · \(r.failed) con error")
                .font(.headline)
            Text(model.status).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            if model.status.contains("«Todos»") {
                Button("Ver en Todos") {
                    withAnimation {
                        model.showAllMac = true
                        model.lastResult = nil
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            Button("Entendido") { withAnimation { model.lastResult = nil } }.buttonStyle(.bordered)
        }
    }
}

// MARK: - Historial

struct HistoryPanel: View {
    @ObservedObject var model: Model
    let scrolls: Bool
    @State private var filter = "todo"
    @State private var confirmClean: [String] = []

    private var entries: [HistoryEntry] {
        model.history.filter { e in
            switch filter {
            case "envios": return e.action == "enviado" || e.action == "sanado"
            case "quitados": return e.action == "quitado"
            case "restaurados": return e.action == "restaurado" || e.action == "traido"
            default: return true
            }
        }
    }

    private var days: [(String, [HistoryEntry])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { day in
            let name: String
            if calendar.isDateInToday(day) {
                name = "Hoy"
            } else if calendar.isDateInYesterday(day) {
                name = "Ayer"
            } else {
                name = day.formatted(.dateTime.weekday(.wide).day().month(.wide))
            }
            return (name, grouped[day]!.sorted { $0.id > $1.id })
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "clock.arrow.circlepath").foregroundStyle(Palette.kindle)
                    Text("Historial").font(.title3.weight(.semibold))
                    Spacer()
                }
                Picker("Filtro", selection: $filter) {
                    Text("Todo").tag("todo")
                    Text("Envíos").tag("envios")
                    Text("Quitados").tag("quitados")
                    Text("A la Mac").tag("restaurados")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .padding(14)
            Divider()
            if entries.isEmpty {
                EmptyState(
                    icon: "clock", title: "Sin movimientos todavía",
                    text: "Aquí verás lo que envíes, quites y restaures, en cada Kindle.")
            } else if scrolls {
                ScrollView { timeline }
            } else {
                timeline
                Spacer(minLength: 0)
            }
            Divider()
            footer
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .confirmationDialog(
            confirmClean.count == 1 ? "¿Eliminar este respaldo de la Mac?" : "¿Eliminar \(confirmClean.count) respaldos de la Mac?",
            isPresented: Binding(get: { !confirmClean.isEmpty }, set: { if !$0 { confirmClean = [] } })
        ) {
            Button("Eliminar", role: .destructive) {
                let ids = confirmClean
                confirmClean = []
                Task { await model.deleteBackups(ids) }
            }
            Button("Cancelar", role: .cancel) { confirmClean = [] }
        } message: {
            Text("Ya no se podrán restaurar al Kindle. Esto no se puede deshacer.")
        }
    }

    private var timeline: some View {
        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
            ForEach(days, id: \.0) { day, items in
                Section {
                    ForEach(items) { entry in
                        HistoryRow(model: model, entry: entry, delete: { confirmClean = [$0] })
                    }
                } header: {
                    Text(day.capitalized)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Color(nsColor: .controlBackgroundColor))
                }
            }
        }
        .padding(.bottom, 10)
    }

    private var footer: some View {
        let total = model.backups.reduce(0) { $0 + $1.bytes }
        let restored = model.backups.filter { !$0.restoredAt.isEmpty }.map(\.id)
        return HStack(spacing: 8) {
            Image(systemName: "externaldrive").foregroundStyle(.secondary)
            Text("\(model.backups.count) \(model.backups.count == 1 ? "respaldo" : "respaldos") · \(ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file))")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Menu("Limpiar") {
                Button("Respaldos ya restaurados (\(restored.count))") { confirmClean = restored }
                    .disabled(restored.isEmpty)
                Button("Todos los respaldos…", role: .destructive) { confirmClean = model.backups.map(\.id) }
                    .disabled(model.backups.isEmpty)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(model.backups.isEmpty || model.busy)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

struct HistoryRow: View {
    @ObservedObject var model: Model
    let entry: HistoryEntry
    let delete: (String) -> Void
    @State private var hover = false

    private var look: (icon: String, color: Color, verb: String) {
        switch entry.action {
        case "enviado": return ("arrow.right.circle.fill", Palette.kindle, "Enviado a")
        case "sanado": return ("wand.and.stars", .purple, "Portada arreglada en")
        case "quitado": return ("trash.circle.fill", Palette.remove, "Quitado de")
        case "restaurado": return ("arrow.uturn.backward.circle.fill", .green, "Restaurado a")
        case "traido": return ("square.and.arrow.down.fill", .green, "Traído a tu carpeta desde")
        case "respaldo-eliminado": return ("externaldrive.badge.xmark", .gray, "Respaldo eliminado · era de")
        default: return ("circle.fill", .gray, entry.action)
        }
    }

    /// El respaldo de un quitado, si sigue en la Mac.
    private var backup: Backup? { entry.action == "quitado" && entry.ok ? model.backup(entry.backup) : nil }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: entry.ok ? look.icon : "exclamationmark.triangle.fill")
                .font(.system(size: 18))
                .foregroundStyle(entry.ok ? look.color : .red)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.displayTitle).font(.system(size: 12, weight: .semibold)).lineLimit(2)
                Text("\(entry.ok ? look.verb : "Falló: " + look.verb.lowercased()) \(entry.kindleName) · \(entry.date.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let backup { backupLine(backup) }
            }
            Spacer(minLength: 0)
            if let backup, !backup.cover.isEmpty {
                CoverView(title: entry.displayTitle, cover: backup.cover).frame(width: 30, height: 45)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(hover && backup != nil ? Color.secondary.opacity(0.08) : Color.clear)
        .onHover { hover = $0 }
        .contextMenu {
            if let backup {
                Button("Restaurar al Kindle") { model.planRestore([backup.id]) }
                Button("Eliminar respaldo…", role: .destructive) { delete(backup.id) }
            }
        }
        .modifier(DragSource(enabled: backup != nil && !model.applying) {
            model.beginDrag(.backup)
            return DragPayload.encode(.backup, [entry.backup])
        } count: {
            1
        } preview: { _ in
            DragPreview(title: entry.displayTitle, cover: backup?.cover ?? "", count: 1)
        })
    }

    @ViewBuilder private func backupLine(_ backup: Backup) -> some View {
        HStack(spacing: 6) {
            if model.plan.contains(.restore(backup.id)) {
                OpBadge(state: model.state(.restore(backup.id)) ?? .queued, label: "por restaurar", color: .green)
            } else if !backup.restoredAt.isEmpty {
                Chip(text: "restaurado", icon: "checkmark", color: .green)
                Button("Restaurar otra vez") { model.planRestore([backup.id]) }
                    .buttonStyle(.link).font(.caption)
            } else {
                Button {
                    model.planRestore([backup.id])
                } label: {
                    Label("Restaurar", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.applying)
                Text("o arrástralo al Kindle").font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(.top, 2)
    }
}

// MARK: - Primer arranque

/// Asistente que aparece mientras falte algo para funcionar: las firmas del
/// antivirus (se bajan solas), Calibre (se guía su instalación) o MTP.
struct SetupView: View {
    @ObservedObject var model: Model

    var body: some View {
        ZStack {
            Rectangle().fill(.regularMaterial).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                if model.translocated {
                    Label(
                        "Mueve Kindle 4 All a la carpeta Aplicaciones con Finder y ábrela desde ahí; así puede preparar su antivirus.",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(.orange)
                    .font(.callout.weight(.medium))
                }
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Preparemos Kindle 4 All").font(.title2.weight(.semibold))
                        Text("Una sola vez. Lo que ya está listo se palomea solo.").foregroundStyle(.secondary)
                    }
                }
                VStack(spacing: 0) {
                    antivirus
                    Divider().padding(.leading, 44)
                    calibre
                    Divider().padding(.leading, 44)
                    mtp
                }
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.15)))
                Label("Hasta que el antivirus esté listo no se revisa ni se envía ningún libro.", systemImage: "lock.shield")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(28)
            .frame(width: 560)
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 18))
            .shadow(color: .black.opacity(0.2), radius: 30, y: 10)
        }
    }

    private var antivirus: some View {
        let state = model.requirements["antivirus"] ?? ""
        return SetupStep(
            done: state == "ok", working: model.downloadingSignatures, failed: state == "falta",
            title: "Antivirus (ClamAV, incluido)",
            detail: state == "ok" ? "Firmas de virus al día; se actualizan solas cada día."
                : state == "falta" ? "No encontré el antivirus dentro de la app. Vuelve a instalarla."
                : model.downloadingSignatures ? "Descargando firmas de virus (unos 110 MB)… \(model.status)"
                : "Faltan las firmas de virus (unos 110 MB)."
        ) {
            if state == "sin-firmas", !model.downloadingSignatures {
                Button("Descargar firmas") { Task { await model.downloadSignatures() } }.buttonStyle(.borderedProminent)
            }
        }
    }

    private var calibre: some View {
        let ok = model.requirements["calibre"] == "ok"
        let where_ = (model.calibrePath as NSString).abbreviatingWithTildeInPath
        return SetupStep(
            done: ok, working: model.installingCalibre, failed: false, title: "Calibre",
            detail: ok ? "Encontrado en \(where_). Convierte los libros al formato del Kindle."
                : model.installingCalibre ? "\(model.status)\nSolo se instala si trae la firma de su autor y de Apple."
                : "Convierte los libros al formato del Kindle. Se baja de su página oficial (unos 400 MB) y se verifica su firma; no hace falta Homebrew."
        ) {
            if !ok, !model.installingCalibre {
                VStack(alignment: .trailing, spacing: 4) {
                    Button("Instalar Calibre") { Task { await model.installCalibre() } }.buttonStyle(.borderedProminent)
                    Button("Descargar a mano") {
                        NSWorkspace.shared.open(URL(string: "https://calibre-ebook.com/download_osx")!)
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
        }
    }

    private var mtp: some View {
        let ok = model.requirements["mtp"] == "ok"
        return SetupStep(
            done: ok, working: false, failed: !ok, title: "Conexión con Kindle",
            detail: ok ? "Lista para Kindles nuevos (MTP) y viejos (disco USB)."
                : "No encontré la herramienta de conexión dentro de la app. Vuelve a instalarla."
        ) { EmptyView() }
    }
}

struct SetupStep<Action: View>: View {
    let done: Bool
    let working: Bool
    let failed: Bool
    let title: String
    let detail: String
    @ViewBuilder let action: Action

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Group {
                if done {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else if working {
                    ProgressView().controlSize(.small)
                } else if failed {
                    Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                } else {
                    Image(systemName: "circle.dashed").foregroundStyle(Palette.amazon)
                }
            }
            .font(.system(size: 20))
            .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            action
        }
        .padding(14)
    }
}
