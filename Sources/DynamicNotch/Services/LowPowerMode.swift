import AppKit
import Combine

/// Modo de bajo consumo de la Mac. Saber si está activo es público; encenderlo, no: macOS sólo lo deja hacer a Ajustes y a
/// Atajos. Si hay un atajo con ese nombre se usa (sin salir de lo que hacías); si no, se abren los ajustes de la batería.
final class LowPowerMode: ObservableObject {
    static let shared = LowPowerMode()

    @Published private(set) var isOn = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published private(set) var isTurningOn = false
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.isOn = ProcessInfo.processInfo.isLowPowerModeEnabled
            if self?.isOn == true { self?.isTurningOn = false }
        }
    }

    /// El nombre que Atajos le pone solo al crearlo con esa acción, y el corto
    static func shortcut(in list: String) -> String? {
        let names = ["modo de bajo consumo", "bajo consumo", "low power mode"]
        return list.split(separator: "\n").map(String.init).first { names.contains($0.trimmingCharacters(in: .whitespaces).lowercased()) }
    }

    func turnOn() {
        guard !isOn, !isTurningOn else { return }
        isTurningOn = true
        DispatchQueue.global(qos: .userInitiated).async {
            let name = Self.shortcuts(["list"]).flatMap(Self.shortcut(in:))
            if let name { _ = Self.shortcuts(["run", name]) }
            // El aviso de macOS de que ya cambió puede tardar un instante
            DispatchQueue.main.asyncAfter(deadline: .now() + (name == nil ? 0 : 1.5)) {
                self.isTurningOn = false
                self.isOn = ProcessInfo.processInfo.isLowPowerModeEnabled
                if !self.isOn, let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") { NSWorkspace.shared.open(url) }
            }
        }
    }

    private static func shortcuts(_ arguments: [String]) -> String? {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        // Un atajo que se queda esperando algo no deja la tarjeta en "Activando…"
        let limit = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 6, execute: limit)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        limit.cancel()
        return process.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
    }

    /// Sólo para ver la animación: no cambia nada en la Mac
    func pretend(_ on: Bool) {
        guard BuildFlavor.hasDeveloperTools else { return }
        isOn = on
    }
}
