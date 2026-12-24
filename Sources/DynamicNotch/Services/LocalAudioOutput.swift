import CoreAudio
import Foundation

/// ¿La música suena en esta Mac o en otro aparato? (Spotify en la tele, la consola o una bocina: la Mac dice
/// "reproduciendo", pero no sale ni un sonido de ella.)
enum LocalAudioOutput {
    /// Programas que en este momento mandan audio a una salida de esta Mac
    struct Snapshot: Equatable {
        /// El reproductor manda audio aquí; nil si no se sabe con qué nombre lo hace
        var playerIsPlayingHere: Bool?
        /// Algún programa (sin contar esta app) manda audio aquí
        var anythingIsPlayingHere: Bool
    }

    /// Silencio seguido antes de darlo por hecho: deja pasar el arranque de una canción y los cortes de red
    static let silenceToConfirm: TimeInterval = 3

    /// Pura, para poder probarla
    static func isPlayingElsewhere(_ snapshot: Snapshot, silentFor: TimeInterval) -> Bool {
        if let here = snapshot.playerIsPlayingHere { return !here }
        return !snapshot.anythingIsPlayingHere && silentFor >= silenceToConfirm
    }

    /// Sólo reproductores comprobados: con otro nombre se creería que nunca suena aquí
    static func bundleId(forSource source: String) -> String? {
        source == "Spotify" ? "com.spotify.client" : nil
    }

    static func snapshot(playerBundleId: String?) -> Snapshot {
        let ownPid = UInt32(ProcessInfo.processInfo.processIdentifier)
        var player: Bool?
        var anything = false
        for object in processObjects() {
            let isOutputting = uint32(object, kAudioProcessPropertyIsRunningOutput) == 1
            if isOutputting, uint32(object, kAudioProcessPropertyPID) != ownPid { anything = true }
            if let playerBundleId, bundleId(of: object)?.hasPrefix(playerBundleId) == true {
                player = (player ?? false) || isOutputting
            }
        }
        return Snapshot(playerIsPlayingHere: player, anythingIsPlayingHere: anything)
    }

    // MARK: - Core Audio

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func processObjects() -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var list = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func uint32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32 {
        var property = address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value) == noErr ? value : 0
    }

    private static func bundleId(of object: AudioObjectID) -> String? {
        var property = address(kAudioProcessPropertyBundleID)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
