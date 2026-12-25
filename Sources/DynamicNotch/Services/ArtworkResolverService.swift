import AppKit
import Foundation

/// Carátulas en memoria y en disco, por canción (título, artista y álbum). La fuente buena es el propio reproductor;
/// buscarla por nombre es el último recurso, y sólo se acepta si coinciden el título y el artista.
public final class ArtworkResolverService {
    public static let shared = ArtworkResolverService()

    private let lock = NSLock()
    private var memory: [SongIdentity: NSImage] = [:]
    /// Guardadas en disco desde que se abrió la app: lo que dice el reproductor reemplaza a lo que hubiera de antes
    private var savedThisSession: Set<SongIdentity> = []
    /// Última vez que se intentó conseguir cada una: "Ahora suena" se actualiza seguido y no hay que insistir
    private var attempts: [SongIdentity: Date] = [:]
    private let diskQueue = DispatchQueue(label: "com.luisrandom.DynamicNotch.Artwork", qos: .utility)

    private static let maxFiles = 500
    private static let retryAfter: TimeInterval = 20

    private static let directory: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let directory = caches.appendingPathComponent("com.luisrandom.DynamicNotch/Covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    private init() {
        diskQueue.async { Self.cleanUp() }
    }

    // MARK: - Caché

    func cachedArtwork(for song: SongIdentity) -> NSImage? {
        guard !song.title.isEmpty else { return nil }
        lock.lock()
        let inMemory = memory[song]
        lock.unlock()
        if let inMemory { return inMemory }
        guard let url = Self.directory?.appendingPathComponent(song.fileName),
              let data = try? Data(contentsOf: url), let image = NSImage.decodedImage(from: data) else { return nil }
        remember(image, for: song)
        return image
    }

    func store(_ image: NSImage, for song: SongIdentity) {
        guard !song.title.isEmpty else { return }
        lock.lock()
        let isKnown = memory[song] === image || (memory[song] != nil && savedThisSession.contains(song))
        savedThisSession.insert(song)
        lock.unlock()
        if isKnown { return }
        let bitmap = image.rasterized()
        remember(bitmap, for: song)
        diskQueue.async {
            guard let url = Self.directory?.appendingPathComponent(song.fileName) else { return }
            let rep = (bitmap.representations.compactMap { $0 as? NSBitmapImageRep }.first)
                ?? bitmap.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }
            if let jpeg = rep?.representation(using: .jpeg, properties: [.compressionFactor: 0.88]) {
                try? jpeg.write(to: url, options: .atomic)
            }
        }
    }

    private func remember(_ image: NSImage, for song: SongIdentity) {
        lock.lock()
        // Pocas en memoria: cada una decodificada pesa ~1–2 MB
        if memory.count > 12 { memory.removeAll(keepingCapacity: true) }
        memory[song] = image
        lock.unlock()
    }

    /// Conserva las más recientes. La carpeta de antes ("Artworks") se identificaba sólo por título y artista y tenía
    /// carátulas de otras canciones: se quita entera, se vuelven a bajar solas.
    private static func cleanUp() {
        guard let directory else { return }
        try? FileManager.default.removeItem(at: directory.deletingLastPathComponent().appendingPathComponent("Artworks"))
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? []
        guard files.count > maxFiles else { return }
        let dated = files.map { ($0, (try? $0.resourceValues(forKeys: keys))?.contentModificationDate ?? .distantPast) }
        for (url, _) in dated.sorted(by: { $0.1 > $1.1 }).dropFirst(maxFiles) { try? FileManager.default.removeItem(at: url) }
    }

    // MARK: - Conseguirla

    /// false si se acaba de intentar con esta canción
    func beginAttempt(for song: SongIdentity) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let last = attempts[song], Date().timeIntervalSince(last) < Self.retryAfter { return false }
        if attempts.count > 100 { attempts.removeAll() }
        attempts[song] = Date()
        return true
    }

    func forgetAttempt(for song: SongIdentity) {
        lock.lock()
        attempts[song] = nil
        lock.unlock()
    }

    /// La dirección que da el propio reproductor: es la de esa canción, sin buscar nada
    func download(_ url: URL, for song: SongIdentity, completion: @escaping (NSImage?) -> Void) {
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 8)) { [weak self] data, _, _ in
            let image = data.flatMap { NSImage.decodedImage(from: $0) }
            if let image { self?.store(image, for: song) }
            DispatchQueue.main.async { completion(image) }
        }.resume()
    }

    /// Último recurso: el buscador de iTunes, comprobando que sea la misma canción
    func search(title: String, artist: String, album: String, completion: @escaping (NSImage?) -> Void) {
        let query = "\(SongIdentity.plainTitle(title)) \(artist)".trimmingCharacters(in: .whitespacesAndNewlines)
        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [.init(name: "term", value: query), .init(name: "entity", value: "song"), .init(name: "limit", value: "15")]
        guard !artist.isEmpty, let url = components?.url else { return completion(nil) }
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 5)) { [weak self] data, _, _ in
            guard let self, let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["results"] as? [[String: Any]],
                  let match = SongIdentity.bestMatch(in: results, title: title, artist: artist, album: album),
                  let small = match["artworkUrl100"] as? String,
                  let large = URL(string: small.replacingOccurrences(of: "100x100bb", with: "600x600bb")) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self.download(large, for: SongIdentity(title: title, artist: artist, album: album), completion: completion)
        }.resume()
    }
}
