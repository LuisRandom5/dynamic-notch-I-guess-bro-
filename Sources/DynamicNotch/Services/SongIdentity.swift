import CryptoKit
import Foundation

/// Qué canción es. El título solo no basta: hay decenas que se llaman "Volver".
struct SongIdentity: Hashable {
    let title: String
    let artist: String
    let album: String

    init(title: String, artist: String, album: String = "") {
        self.title = Self.normalized(title)
        self.artist = Self.normalized(artist)
        self.album = Self.normalized(album)
    }

    init(_ track: MusicTrack) {
        self.init(title: track.title, artist: track.artist, album: track.album)
    }

    /// Nombre de archivo para la caché (un título largo no cabe como nombre)
    var fileName: String {
        let digest = SHA256.hash(data: Data("\(title)\n\(artist)\n\(album)".utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined() + ".jpg"
    }

    /// La misma canción contada por dos fuentes: una puede traer menos artistas ("Tainy" y "Tainy, Skrillex") o no
    /// traer el álbum
    func isSameSong(as other: SongIdentity) -> Bool {
        guard !title.isEmpty, title == other.title else { return false }
        guard album.isEmpty || other.album.isEmpty || album == other.album else { return false }
        return artist.isEmpty || other.artist.isEmpty || artist == other.artist
            || !Self.names(in: artist).isDisjoint(with: Self.names(in: other.artist))
    }

    // MARK: - Resultados de una búsqueda por nombre

    /// El resultado que de verdad es esta canción, o nil. El buscador ordena por popularidad: con "VOLVER Tainy" el
    /// primero es una ranchera. Sin carátula es mejor que con la de otra.
    static func bestMatch(in results: [[String: Any]], title: String, artist: String, album: String = "") -> [String: Any]? {
        let wanted = SongIdentity(title: title, artist: artist, album: album)
        let wantedNames = names(in: wanted.artist)
        guard !wanted.title.isEmpty, !wantedNames.isEmpty else { return nil }
        let wantedCore = core(title)
        var best: (score: Int, result: [String: Any])?
        for result in results {
            let foundTitle = result["trackName"] as? String ?? ""
            let found = SongIdentity(title: foundTitle, artist: result["artistName"] as? String ?? "",
                                     album: result["collectionName"] as? String ?? "")
            guard !names(in: found.artist).isDisjoint(with: wantedNames), core(foundTitle) == wantedCore else { continue }
            // Otra versión tiene otra portada (o es de alguien más)
            let versions = ["instrumental", "karaoke", "cover", "tribute", "remix", "live", "en vivo", "acoustic", "acustico"]
            let foundWords = " \(found.title) \(found.album) ", wantedWords = " \(wanted.title) \(wanted.album) "
            guard !versions.contains(where: { foundWords.contains(" \($0) ") != wantedWords.contains(" \($0) ") }) else { continue }
            let score = (found.title == wanted.title ? 1 : 0) + (!wanted.album.isEmpty && found.album == wanted.album ? 2 : 0)
            if score > (best?.score ?? -1) { best = (score, result) }
        }
        return best?.result
    }

    /// Sin mayúsculas, acentos ni signos (salvo que no tenga otra cosa: hay canciones que se llaman "???" o "🔥")
    static func normalized(_ text: String) -> String {
        let words = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
            .components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ",&")).inverted)
            .filter { !$0.isEmpty }.joined(separator: " ")
        return words.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() : words
    }

    /// El título sin "(feat. …)", "[Official Video]" ni " - Remastered 2011"
    private static func core(_ title: String) -> String {
        let result = normalized(plainTitle(title))
        return result.isEmpty ? normalized(title) : result
    }

    /// Igual, sin normalizar: para escribirlo en un buscador
    static func plainTitle(_ title: String) -> String {
        var text = title
        for pattern in ["\\s*\\([^)]*\\)", "\\s*\\[[^\\]]*\\]", "\\s+-\\s+.*$", "\\s+(feat|ft)\\.?\\s.*$"] {
            text = text.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        text = text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? title : text
    }

    private static func names(in artist: String) -> Set<String> {
        let separated = artist.replacingOccurrences(of: " (feat|ft|featuring|and|y|x|with|con) ", with: ",", options: .regularExpression)
        return Set(separated.components(separatedBy: CharacterSet(charactersIn: ",&"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }
}
