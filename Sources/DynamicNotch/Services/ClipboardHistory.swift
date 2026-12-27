import AppKit
import Combine
import ImageIO

struct ClipboardEntry: Identifiable, Equatable {
    enum Kind: String, CaseIterable { case text, link, image }
    enum Content: Equatable {
        case text(String)
        /// Siempre PNG
        case image(Data)
    }

    var id = UUID()
    let kind: Kind
    let content: Content
    var thumbnail: NSImage?
    var date = Date()

    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.date == b.date }

    /// Lo que se lee en la tarjeta: el texto en una pieza, o el sitio del enlace
    var title: String {
        switch content {
        case .image: return L("Imagen")
        case .text(let text):
            if isSecret { return "••••••••" }
            if kind == .link, let host = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines))?.host {
                return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            }
            return text.prefix(400).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
    }

    /// Parece una contraseña (copiada de un chat o una nota): se puede volver a copiar, pero no se enseña
    var isSecret: Bool {
        guard kind == .text, case .text(let text) = content else { return false }
        return Self.looksLikePassword(text)
    }

    /// Una sola palabra con letras, números y algún signo raro. Es una suposición: una contraseña de puras letras no se nota.
    static func looksLikePassword(_ text: String) -> Bool {
        let word = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (8...64).contains(word.count), !word.contains(where: \.isWhitespace), !word.contains("/"), !word.contains("@.") else { return false }
        let signs = Set("!#$%&*+=?¿¡^~<>{}[]|\\")
        return word.contains(where: \.isLetter) && word.contains(where: \.isNumber) && word.contains(where: signs.contains)
    }

    var byteCount: Int {
        switch content {
        case .text(let text): return text.utf8.count
        case .image(let data): return data.count
        }
    }
}

/// Lo último que copiaste, para volver a copiarlo. Vive sólo en la memoria: nunca se escribe en el disco ni en el
/// registro, y se va al cerrar la app. Apagado (así viene) no mira el portapapeles.
final class ClipboardHistory: ObservableObject {
    static let shared = ClipboardHistory()

    enum Page { case files, copied }
    enum Access: String { case allowed, needsPermission, denied }

    @Published private(set) var entries: [ClipboardEntry] = []
    @Published private(set) var access: Access = .allowed
    /// Lo que muestra la repisa cuando lo copiado vive ahí
    @Published var page: Page = .files

    static let maxTextBytes = 1_000_000
    /// Lo que parece contraseña se va pronto, elijas lo que elijas
    static let secretLifetime: TimeInterval = 5 * 60
    /// Entre todas las imágenes; al pasarse se van las más viejas
    static let maxImageBytes = 40_000_000

    private var timer: Timer?
    private var isWatching = false
    private var cancellables = Set<AnyCancellable>()
    private var lastChange = 0
    /// Leer puede esperar a que contestes el permiso de macOS: nunca en el hilo principal
    private let queue = DispatchQueue(label: "clipboard-history", qos: .utility)
    private var isReading = false

    private init() {}

    func start() {
        guard cancellables.isEmpty else { return }
        let state = AppState.shared
        state.$clipboardPlace.map { $0 != .off }.removeDuplicates()
            .sink { [weak self] isOn in isOn ? self?.watch() : self?.stop() }
            .store(in: &cancellables)
        // Un ajuste nuevo también vale para lo que ya estaba
        Publishers.MergeMany(state.$clipboardTexts.map { _ in () }.eraseToAnyPublisher(),
                             state.$clipboardLinks.map { _ in () }.eraseToAnyPublisher(),
                             state.$clipboardImages.map { _ in () }.eraseToAnyPublisher(),
                             state.$clipboardLimit.map { _ in () }.eraseToAnyPublisher(),
                             state.$clipboardRetention.map { _ in () }.eraseToAnyPublisher())
            .debounce(for: .seconds(0.05), scheduler: DispatchQueue.main)
            .sink { [weak self] in self?.tidy() }
            .store(in: &cancellables)
    }

    private func watch() {
        guard !isWatching else { return }
        isWatching = true
        // Lo que ya estaba copiado antes de prenderlo no se guarda
        lastChange = NSPasteboard.general.changeCount
        refreshAccess()
        scheduleCheck()
    }

    /// macOS no avisa cuando copias algo: hay que mirar. Seguido sólo mientras usas la Mac; sin tocarla no puedes copiar nada.
    static func interval(idle: TimeInterval, isSaving: Bool, isScreenOff: Bool) -> TimeInterval {
        if isScreenOff { return 10 }
        if idle > 10 { return idle > 60 ? 5 : 2.5 }
        return isSaving ? 1 : 0.6
    }

    private func scheduleCheck() {
        guard isWatching else { return }
        let interval = Self.interval(idle: AttentionReminder.idle, isSaving: EnergySaver.shared.isActive, isScreenOff: SystemIdleState.isScreenUnavailable)
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            self?.check()
            self?.scheduleCheck()
        }
        timer.tolerance = interval * 0.25
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stop() {
        isWatching = false
        timer?.invalidate()
        timer = nil
        entries = []
        page = .files
    }

    /// Mirar el número de cambios no lee nada ni pide permiso
    private func check() {
        if let limit = AppState.shared.clipboardRetention.seconds, let oldest = entries.last?.date,
           Date().timeIntervalSince(oldest) > limit { tidy() }
        if entries.contains(where: { $0.isSecret && Date().timeIntervalSince($0.date) > Self.secretLifetime }) { tidy() }
        let board = NSPasteboard.general
        guard board.changeCount != lastChange, !isReading else { return }
        refreshAccess()
        guard access == .allowed else {
            lastChange = board.changeCount
            return
        }
        let change = board.changeCount
        lastChange = change
        let source = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard !Self.isPrivate(types: board.types ?? [], source: source) else { return }
        isReading = true
        queue.async { [weak self] in
            let entry = Self.read(board)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isReading = false
                self.refreshAccess()
                // Si copiaste otra cosa mientras se leía, esa entra en la siguiente vuelta
                guard self.isWatching, let entry, board.changeCount == change else { return }
                self.insert(entry)
            }
        }
    }

    /// macOS pregunta la primera vez que una app lee lo copiado; después hay que darle permiso fijo en Ajustes del
    /// Sistema o preguntaría en cada copia. Mientras no lo tenga, no se lee nada.
    func refreshAccess() {
        let new: Access
        if #available(macOS 15.4, *) { new = Self.access(for: NSPasteboard.general.accessBehavior) } else { new = .allowed }
        if new != access { access = new }
    }

    func openPermission() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard") else { return }
        NSWorkspace.shared.open(url)
    }

    func insert(_ entry: ClipboardEntry) {
        entries = Self.inserting(entry, into: entries)
        tidy()
    }

    private func tidy() {
        let state = AppState.shared
        var kinds = Set<ClipboardEntry.Kind>()
        if state.clipboardTexts { kinds.insert(.text) }
        if state.clipboardLinks { kinds.insert(.link) }
        if state.clipboardImages { kinds.insert(.image) }
        let kept = Self.tidied(entries, kinds: kinds, limit: state.clipboardLimit.rawValue,
                               lifetime: state.clipboardRetention.seconds, now: Date())
        if kept != entries { entries = kept }
    }

    func copy(_ entry: ClipboardEntry) {
        let board = NSPasteboard.general
        board.clearContents()
        switch entry.content {
        case .text(let text): board.setString(text, forType: .string)
        case .image(let data): board.setData(data, forType: .png)
        }
        // Lo nuestro no vuelve a entrar ni cambia de lugar
        lastChange = board.changeCount
    }

    func remove(_ entry: ClipboardEntry) { entries.removeAll { $0.id == entry.id } }
    func clear() { entries = [] }

    // MARK: - Reglas (puras)

    @available(macOS 15.4, *)
    static func access(for behavior: NSPasteboard.AccessBehavior) -> Access {
        switch behavior {
        case .alwaysDeny: return .denied
        case .ask: return .needsPermission
        default: return .allowed
        }
    }

    /// Los gestores de contraseñas marcan lo que copian (nspasteboard.org); por si acaso, tampoco lo que sale de ellos
    static func isPrivate(types: [NSPasteboard.PasteboardType], source: String?) -> Bool {
        let marks: Set<String> = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType",
                                  "org.nspasteboard.AutoGeneratedType", "com.agilebits.onepassword",
                                  "de.petermaurer.TransientPasteboardType", "com.typeit4me.clipping"]
        let apps = ["com.apple.Passwords", "com.apple.keychainaccess", "com.1password", "com.agilebits", "com.bitwarden",
                    "org.keepassxc", "com.dashlane", "com.lastpass", "com.apple.SecurityAgent"]
        if types.contains(where: { marks.contains($0.rawValue) }) { return true }
        return source.map { id in apps.contains { id.lowercased().hasPrefix($0.lowercased()) } } ?? false
    }

    /// Un archivo copiado en Finder no entra: para eso está la repisa
    static func read(_ board: NSPasteboard) -> ClipboardEntry? {
        let types = board.types ?? []
        if types.contains(.fileURL) && !types.contains(.png) { return nil }
        let hasImage = types.contains(.png) || types.contains(.tiff)
        if let text = board.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let kind = kind(of: text)
            // Una imagen copiada del navegador trae también su dirección, y una de archivo, su nombre
            if !(hasImage && (kind == .link || types.contains(.fileURL))) {
                return text.utf8.count <= maxTextBytes ? ClipboardEntry(kind: kind, content: .text(text)) : nil
            }
        }
        guard hasImage, let raw = board.data(forType: .png) ?? board.data(forType: .tiff),
              let source = CGImageSourceCreateWithData(raw as CFData, nil) else { return nil }
        let png: Data
        if types.contains(.png) {
            png = raw
        } else {
            guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return nil }
            png = data
        }
        guard png.count <= maxImageBytes else { return nil }
        let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 240
        ] as CFDictionary)
        return ClipboardEntry(kind: .image, content: .image(png), thumbnail: small.map { NSImage(cgImage: $0, size: .zero) })
    }

    static func kind(of text: String) -> ClipboardEntry.Kind {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace), let url = URL(string: trimmed),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host?.isEmpty == false else { return .text }
        return .link
    }

    /// Lo nuevo va primero; si ya estaba, sólo sube
    static func inserting(_ entry: ClipboardEntry, into entries: [ClipboardEntry]) -> [ClipboardEntry] {
        [entry] + entries.filter { $0.content != entry.content }
    }

    static func tidied(_ entries: [ClipboardEntry], kinds: Set<ClipboardEntry.Kind>, limit: Int, lifetime: TimeInterval?,
                       now: Date) -> [ClipboardEntry] {
        var imageBytes = 0
        let kept = entries.filter { entry in
            guard kinds.contains(entry.kind), lifetime.map({ now.timeIntervalSince(entry.date) <= $0 }) ?? true else { return false }
            guard !entry.isSecret || now.timeIntervalSince(entry.date) <= secretLifetime else { return false }
            guard entry.kind == .image else { return true }
            imageBytes += entry.byteCount
            return imageBytes <= maxImageBytes
        }
        return Array(kept.prefix(limit))
    }

    static func age(of date: Date, now: Date = Date()) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 1 { return L("ahora") }
        if minutes < 60 { return String(format: L("hace %d min"), minutes) }
        return String(format: L("hace %d h"), minutes / 60)
    }
}

extension ClipboardHistory {
    /// Ejemplos para el diagnóstico, sin tocar el portapapeles
    static func insertDemo() {
        let image = NSImage(size: NSSize(width: 120, height: 80), flipped: false) { rect in
            NSColor.systemTeal.setFill(); rect.fill()
            NSColor.white.setFill(); NSBezierPath(ovalIn: rect.insetBy(dx: 40, dy: 20)).fill()
            return true
        }
        let samples: [(ClipboardEntry.Kind, ClipboardEntry.Content, TimeInterval)] = [
            (.text, .text("Av. Reforma 123, col. Centro"), 1_200),
            (.link, .text("https://www.youtube.com/watch?v=demo"), 540),
            (.image, .image(image.tiffRepresentation ?? Data()), 240),
            (.text, .text("Nos vemos a las 8 en la casa de siempre, lleven los controles"), 0)
        ]
        for (kind, content, age) in samples {
            shared.insert(ClipboardEntry(kind: kind, content: content, thumbnail: kind == .image ? image : nil,
                                         date: Date().addingTimeInterval(-age)))
        }
    }
}
