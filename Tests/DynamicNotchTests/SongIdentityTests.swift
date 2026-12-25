import Testing
@testable import DynamicNotch

@Suite struct SongIdentityTests {
    private func song(_ title: String, _ artist: String, _ album: String = "") -> SongIdentity {
        SongIdentity(title: title, artist: artist, album: album)
    }

    @Test func sameNameIsNotSameSong() {
        #expect(!song("VOLVER", "Tainy").isSameSong(as: song("Volver", "Vicente Fernández")))
        #expect(song("VOLVER", "Tainy", "DATA").isSameSong(as: song("Volver", "Tainy, Skrillex, Four Tet")))
        #expect(!song("Volver", "Luis Miguel", "Mis Romances").isSameSong(as: song("Volver", "Luis Miguel", "Vivo")))
        #expect(song("🔥", "A").isSameSong(as: song("🔥", "A")) && !song("🔥", "A").isSameSong(as: song("???", "A")))
        #expect(!song("", "").isSameSong(as: song("", "")))
        #expect(song("Volver", "Tainy", "DATA").fileName != song("Volver", "Vicente Fernández", "").fileName)
    }

    /// Lo que contesta iTunes al buscar "VOLVER Tainy", en su orden
    private let volver: [[String: Any]] = [
        ["trackName": "Volver", "artistName": "Los Inquietos", "collectionName": "Orquídeas Vallenatas"],
        ["trackName": "Volver Volver", "artistName": "Vicente Fernández", "collectionName": "Arriba Huentitán"],
        ["trackName": "VOLVER (instrumental)", "artistName": "Tainy", "collectionName": "DATA (Instrumental)"],
    ]

    @Test func searchRejectsOtherArtistsAndVersions() {
        #expect(SongIdentity.bestMatch(in: volver, title: "VOLVER", artist: "Tainy", album: "DATA") == nil)
        let right: [String: Any] = ["trackName": "VOLVER", "artistName": "Tainy, Skrillex & Four Tet", "collectionName": "DATA"]
        let match = SongIdentity.bestMatch(in: volver + [right], title: "VOLVER", artist: "Tainy", album: "DATA")
        #expect(match?["collectionName"] as? String == "DATA")
        #expect(SongIdentity.bestMatch(in: volver, title: "VOLVER", artist: "") == nil)
    }

    @Test func searchPrefersTheAlbum() {
        let results: [[String: Any]] = [
            ["trackName": "Starboy (feat. Daft Punk)", "artistName": "The Weeknd", "collectionName": "The Highlights"],
            ["trackName": "Starboy (feat. Daft Punk)", "artistName": "The Weeknd", "collectionName": "Starboy"],
        ]
        let match = SongIdentity.bestMatch(in: results, title: "Starboy", artist: "The Weeknd", album: "Starboy")
        #expect(match?["collectionName"] as? String == "Starboy")
    }
}
