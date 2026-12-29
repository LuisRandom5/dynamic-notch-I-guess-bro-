import AppKit
import ApplicationServices

/// Los íconos de la derecha de la barra (reloj, Wi-Fi, apps…): hasta dónde llegan hacia el notch. Cada uno es de una app
/// distinta, así que primero se busca quién tiene y luego sólo se les pregunta a ésas.
final class MenuBarIcons {
    private var owners: Set<pid_t>?
    /// Aire que cada ícono trae a los lados: ahí todavía no hay nada que tapar
    static let padding: CGFloat = 6

    /// Volver a buscar quién tiene íconos (se abrió o cerró una app)
    func forgetOwners() { owners = nil }

    /// Orilla izquierda del primer ícono a la derecha de `middle`. nil = ninguno, o no se pudo leer
    func leftmost(after middle: CGFloat, apps: [pid_t]) -> CGFloat? {
        let asked = owners.map { known in apps.filter(known.contains) } ?? apps
        var found: Set<pid_t> = [], frames: [CGRect] = []
        for pid in asked {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.2)
            guard let bar = AXReader.element(app, kAXExtrasMenuBarAttribute),
                  let icons = AXReader.children(bar), !icons.isEmpty else { continue }
            found.insert(pid)
            frames += icons.compactMap(AXReader.frame)
        }
        if owners == nil { owners = found }
        return Self.leftmost(frames, after: middle)
    }

    /// Los que no caben, macOS los deja fuera de la pantalla: ésos no cuentan
    static func leftmost(_ icons: [CGRect], after middle: CGFloat) -> CGFloat? {
        icons.filter { $0.width > 1 && $0.minX > middle && $0.minY > -8 && $0.minY < 30 }.map(\.minX).min()
    }
}

/// ¿Está a la vista la barra de menús? En pantalla completa (o si la ocultas desde Ajustes) sólo baja al llevar el cursor
/// hasta arriba; el resto del tiempo los lados del notch están libres aunque la app tenga muchos menús.
struct MenuBarVisibility: Equatable {
    /// La barra se esconde sola en este escritorio
    var hidesItself = false
    /// Bajó porque el cursor llegó arriba
    var isPulledDown = false

    var isHidden: Bool { hidesItself && !isPulledDown }

    /// `distance`: del cursor a la orilla de arriba
    func updated(hidesItself: Bool, distance: CGFloat) -> MenuBarVisibility {
        MenuBarVisibility(hidesItself: hidesItself, isPulledDown: distance <= 6 || (isPulledDown && distance <= 44))
    }

    static var hidesItselfNow: Bool {
        Spaces.isFullScreen || UserDefaults.standard.bool(forKey: "_HIHideMenuBar")
    }
}

enum AXReader {
    static func value(_ element: AXUIElement, _ name: String) -> (value: CFTypeRef?, error: AXError) {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return (error == .success ? value : nil, error)
    }

    static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let found = value(element, name).value, CFGetTypeID(found) == AXUIElementGetTypeID() else { return nil }
        return (found as! AXUIElement)
    }

    static func children(_ element: AXUIElement) -> [AXUIElement]? {
        value(element, kAXChildrenAttribute).value as? [AXUIElement]
    }

    static func frame(_ element: AXUIElement) -> CGRect? {
        guard let position = value(element, kAXPositionAttribute).value, CFGetTypeID(position) == AXValueGetTypeID(),
              let size = value(element, kAXSizeAttribute).value, CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin), AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        return CGRect(origin: origin, size: extent)
    }
}
