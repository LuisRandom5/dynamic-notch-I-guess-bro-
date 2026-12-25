import AppKit
import Combine

/// Las capturas de pantalla aparecen un rato en la repisa: se arrastran, se copian o se tiran sin buscarlas en el
/// escritorio. Son una referencia: el archivo se queda donde macOS lo guardó.
///
/// Spotlight marca cada captura al guardarla (`kMDItemIsScreenCapture`), así que no hay que vigilar carpetas ni importa
/// dónde las guardes. Las que sólo se copian al portapapeles no son un archivo y no salen.
final class ScreenshotShelf {
    static let shared = ScreenshotShelf()

    static let maxCaptures = 3
    /// Se quitan solas de la repisa (el archivo se queda)
    static let lifetime: TimeInterval = 10 * 60
    /// Sólo las de ahora: Spotlight también avisa cuando indexa archivos viejos
    static let maxAge: TimeInterval = 60

    private var query: NSMetadataQuery?
    private var cancellable: AnyCancellable?
    private var modeCancellable: AnyCancellable?

    private init() {}

    func start() {
        guard cancellable == nil else { return }
        cancellable = AppState.shared.$capturesGoToShelf.removeDuplicates()
            .sink { [weak self] isOn in isOn ? self?.watch() : self?.stop() }
        modeCancellable = AppState.shared.$mode.removeDuplicates().filter { $0 == .shelf }
            .sink { [weak self] _ in DispatchQueue.main.async { self?.prune() } }
    }

    private func watch() {
        guard query == nil else { return }
        let query = NSMetadataQuery()
        query.predicate = NSPredicate(format: "kMDItemIsScreenCapture == 1")
        query.searchScopes = [NSMetadataQueryUserHomeScope]
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(updated(_:)), name: .NSMetadataQueryDidUpdate, object: query)
        query.start()
        self.query = query
    }

    private func stop() {
        guard let query else { return }
        NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidUpdate, object: query)
        query.stop()
        self.query = nil
    }

    @objc private func updated(_ notification: Notification) {
        func paths(_ key: String) -> [String] {
            ((notification.userInfo?[key] as? [NSMetadataItem]) ?? []).compactMap { $0.value(forAttribute: NSMetadataItemPathKey) as? String }
        }
        prune()
        for path in paths(NSMetadataQueryUpdateAddedItemsKey) {
            // Un momento: macOS termina de escribirla
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.add(URL(fileURLWithPath: path)) }
        }
    }

    /// Las que borraste o moviste: su lugar en la repisa ya no sirve. Se mira el archivo, no lo que diga Spotlight, que
    /// tarda o no dice cuál fue
    private func prune() {
        let missing = AppState.shared.shelfItems.filter { $0.isCapture && !FileManager.default.fileExists(atPath: $0.url.path) }
        guard !missing.isEmpty else { return }
        AppState.shared.shelfItems.removeAll { item in missing.contains { $0.id == item.id } }
    }

    func add(_ url: URL) {
        let created = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.creationDate] as? Date
        guard let created, Self.isRecent(created: created, now: Date()) else { return }
        let state = AppState.shared
        guard !state.shelfItems.contains(where: { $0.url.path == url.path }) else { return }
        var item = ShelfItem(url: url, isStashed: false, isReadOnlySource: true)
        item.isCapture = true
        var items = state.shelfItems
        items.append(item)
        for old in items.filter(\.isCapture).dropLast(Self.maxCaptures) { items.removeAll { $0.id == old.id } }
        state.shelfItems = items
        DNDLogger.log("ScreenshotShelf: captura en la repisa")
        expire(item.id)
        checkWhileNeeded()
    }

    private var isChecking = false

    /// Con alguna captura en la repisa, mira cada 3 s si sigue en su lugar (preguntar por un archivo no cuesta nada)
    private func checkWhileNeeded() {
        guard !isChecking, AppState.shared.shelfItems.contains(where: \.isCapture) else { return }
        isChecking = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.isChecking = false
            self?.prune()
            self?.checkWhileNeeded()
        }
    }

    private func expire(_ id: UUID) {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.lifetime) { [weak self] in
            // No desaparece mientras la estás viendo
            guard AppState.shared.mode != .shelf else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 30) { self?.expire(id) }
                return
            }
            AppState.shared.shelfItems.removeAll { $0.id == id }
        }
    }

    static func isRecent(created: Date, now: Date) -> Bool {
        abs(now.timeIntervalSince(created)) < maxAge
    }
}
