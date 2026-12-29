import CoreGraphics
import Testing
@testable import DynamicNotch

@Suite struct MenuBarSpaceTests {
    private let island = CGRect(x: 641, y: 0, width: 188, height: 33)
    private func menus(_ edges: [(CGFloat, CGFloat)]) -> [CGRect] {
        edges.map { CGRect(x: $0.0, y: 0, width: $0.1 - $0.0, height: 33) }
    }

    /// Safari llega a 619 y Claude a 434 (medidos en una MacBook Air)
    @Test func safariBlocksTheLeftWing() {
        let safari = MenuBarSpace.free(menus: menus([(10, 44), (574, 619)]), island: island)
        #expect(safari.left == 22 && safari.right == .infinity)
        #expect(MenuBarSpace.wings(safari, wingWidth: 42) == .rightOnly)
        let claude = MenuBarSpace.free(menus: menus([(10, 44), (380, 434)]), island: island)
        #expect(MenuBarSpace.wings(claude, wingWidth: 42) == .both)
    }

    /// Con tantos menús que siguen del otro lado del notch no queda lugar para ninguna ala
    @Test func manyMenusLeaveOnlyTheNotch() {
        let free = MenuBarSpace.free(menus: menus([(10, 44), (590, 640), (832, 900)]), island: island)
        #expect(free.left == 1 && free.right == 3)
        #expect(MenuBarSpace.wings(free, wingWidth: 42) == .none)
    }

    @Test func appStylesOverrideTheMeasure() {
        let xcode = MenuBarSpace.Free(left: 1, right: 3), claude = MenuBarSpace.Free(left: 210)
        func wings(_ free: MenuBarSpace.Free, _ style: IslandAppStyle) -> MenuBarSpace.Wings {
            MenuBarSpace.wings(MenuBarSpace.adjusted(free, to: style), wingWidth: 42)
        }
        #expect(wings(xcode, .automatic) == .none && wings(xcode, .full) == .both)
        #expect(wings(claude, .cover) == .rightOnly && wings(claude, .hidden) == .none)
        #expect(wings(xcode, .cover) == .none) // ni la portada cabe
    }

    @Test func bubblesHideWhenThereIsNoRoom() {
        func capacity(_ left: CGFloat, _ right: CGFloat, bothSides: Bool = false) -> Int {
            MenuBarSpace.bubbleCapacity(.init(left: left, right: right), musicIsShown: true, gap: 11, diameter: 33, bothSides: bothSides)
        }
        #expect(capacity(210, .infinity, bothSides: true) == 2)
        #expect(capacity(25, .infinity) == 2) // Safari: las dos a la derecha
        #expect(capacity(9, 8) == 0) // Xcode: los menús siguen del otro lado de la cámara
        #expect(capacity(9, 100) == 1)
    }

    /// Se quita de inmediato, pero espera antes de volver
    @Test func givesWayAtOnceAndReturnsLater() {
        let claude = MenuBarSpace.Free(left: 210), safari = MenuBarSpace.Free(left: 25)
        let xcode = MenuBarSpace.Free(left: 1, right: 3)
        #expect(!MenuBarSpace.mustWait(from: claude, to: safari))
        #expect(!MenuBarSpace.mustWait(from: safari, to: xcode))
        #expect(MenuBarSpace.mustWait(from: safari, to: claude))
        #expect(MenuBarSpace.mustWait(from: xcode, to: claude))
    }

    /// Con la app apenas pasando al frente, macOS congelaba la isla y el movimiento se veía como un corte
    @Test func waitsForTheAppToArrive() {
        let claude = MenuBarSpace.Free(left: 210), safari = MenuBarSpace.Free(left: 25)
        #expect(MenuBarSpace.delay(from: claude, to: safari, sinceActivation: 0) == MenuBarSpace.activationTime)
        #expect(MenuBarSpace.delay(from: claude, to: safari, sinceActivation: 5) == 0)
        #expect(MenuBarSpace.delay(from: safari, to: claude, sinceActivation: 5) == MenuBarSpace.returnDelay)
        #expect(MenuBarSpace.delay(from: claude, to: safari, sinceActivation: -3) == MenuBarSpace.activationTime) // reloj cambiado
    }

    /// Lo guardado vuelve igual: "sin límite" regresaba como 100000 y la isla se acomodaba dos veces
    @Test func savedMeasuresComeBackTheSame() {
        let safari = MenuBarSpace.Free(left: 25)
        #expect(MenuBarSpace.free(saved: MenuBarSpace.saved(safari)) == safari)
        #expect(MenuBarSpace.free(saved: [1]) == nil)
    }

    @Test func withoutDataNothingChanges() {
        #expect(MenuBarSpace.wings(MenuBarSpace.free(menus: [], island: island), wingWidth: 42) == .both)
    }

    /// Si un lado se queda, la isla no desaparece para acomodarse
    @Test func onlyCrossingGoesThroughTheCamera() {
        #expect(MenuBarSpace.keepsASide(from: .both, to: .rightOnly))
        #expect(MenuBarSpace.keepsASide(from: .rightOnly, to: .both))
        #expect(!MenuBarSpace.keepsASide(from: .leftOnly, to: .rightOnly))
        #expect(!MenuBarSpace.keepsASide(from: .both, to: .none))
        #expect(!MenuBarSpace.keepsASide(from: .both, to: .both))
    }

    /// Los íconos de la derecha también estorban, y con la barra escondida no estorba nada
    @Test func iconsCountAndAHiddenBarDoesNot() {
        let safari = MenuBarSpace.Free(left: 25)
        #expect(MenuBarSpace.actual(menus: safari, icons: 136, barIsHidden: false) == MenuBarSpace.Free(left: 25, right: 136))
        #expect(MenuBarSpace.actual(menus: .init(left: 9, right: 8), icons: 136, barIsHidden: false).right == 8)
        #expect(MenuBarSpace.actual(menus: safari, icons: 20, barIsHidden: true) == MenuBarSpace.Free())
        #expect(MenuBarSpace.wings(.init(left: 200, right: 20), wingWidth: 42) == .leftOnly)
    }

    @Test func findsTheFirstIcon() {
        let icons = [CGRect(x: 1305, y: 0, width: 145, height: 33), CGRect(x: 962, y: 4, width: 36, height: 24),
                     CGRect(x: 840, y: -40, width: 30, height: 24), // no cupo: macOS lo deja fuera
                     CGRect(x: 100, y: 4, width: 30, height: 24)]
        #expect(MenuBarIcons.leftmost(icons, after: 735) == 962)
        #expect(MenuBarIcons.leftmost([], after: 735) == nil)
    }

    /// macOS da los íconos de una sola pantalla: en el monitor están a la misma distancia de la orilla derecha
    @Test func iconsAreMeasuredOnTheIslandsScreen() {
        let mac = CGRect(x: 0, y: 0, width: 1470, height: 956), monitor = CGRect(x: 1470, y: -124, width: 1920, height: 1080)
        let icon = CGRect(x: 962, y: 4, width: 36, height: 24)
        let there = MenuBarIcons.placed(icon, screens: [mac, monitor], rightEdge: monitor.maxX)
        #expect(there.minX == monitor.maxX - (mac.maxX - 962))
        #expect(MenuBarIcons.leftmost([there], after: monitor.midX) == there.minX)
        #expect(MenuBarIcons.placed(icon, screens: [mac, monitor], rightEdge: mac.maxX) == icon)
    }

    /// Un monitor arriba de la Mac ocupa el mismo ancho: hay que ver también la altura
    @Test func aMonitorAboveIsNotConfusedWithTheMac() {
        let mac = CGRect(x: 0, y: 0, width: 1470, height: 956), above = CGRect(x: -225, y: -1080, width: 1920, height: 1080)
        #expect(MenuBarScreens.home(of: CGRect(x: 100, y: -1078, width: 60, height: 24), in: [mac, above]) == above)
        #expect(MenuBarScreens.home(of: CGRect(x: 100, y: 4, width: 60, height: 24), in: [mac, above]) == mac)
        // Con la barra escondida quedan fuera de toda pantalla
        #expect(MenuBarScreens.home(of: CGRect(x: 100, y: -40, width: 60, height: 24), in: [mac]) == mac)
    }

    /// En pantalla completa la barra baja al llevar el cursor arriba, y se queda mientras sigas en ella
    @Test func theBarComesDownWithTheCursor() {
        var bar = MenuBarVisibility().updated(hidesItself: true, distance: 500)
        #expect(bar.isHidden)
        bar = bar.updated(hidesItself: true, distance: 30)
        #expect(bar.isHidden) // de paso cerca, pero sin llegar a la orilla
        bar = bar.updated(hidesItself: true, distance: 1)
        #expect(!bar.isHidden)
        bar = bar.updated(hidesItself: true, distance: 30)
        #expect(!bar.isHidden)
        #expect(bar.updated(hidesItself: true, distance: 200).isHidden)
        #expect(!MenuBarVisibility().updated(hidesItself: false, distance: 500).isHidden)
    }
}

struct AppVisibilityReadingTests {
    /// La primera vez se cree de inmediato (la bolita de Claude salía y se escondía); los cambios se confirman
    @Test func theFirstLookCountsAtOnce() {
        var reading = AppVisibilityMonitor.Reading()
        reading = reading.next(seen: ["claude"], targets: ["claude"], confirms: false)
        #expect(reading.visible == ["claude"] && reading.checked == ["claude"])
        reading = reading.next(seen: [], targets: ["claude", "teams"], confirms: false)
        #expect(reading.visible == ["claude"] && reading.checked == ["claude", "teams"])
        reading = reading.next(seen: [], targets: ["claude", "teams"], confirms: true)
        #expect(reading.visible.isEmpty)
    }

    /// Al volver a Claude, Safari sigue encima un instante en la lista de macOS
    @Test func theFrontAppIsAlwaysSeen() {
        let full = CGRect(x: 0, y: 33, width: 1470, height: 900)
        let windows: [(pid: pid_t, bounds: CGRect)] = [(pid: 2, bounds: full), (pid: 1, bounds: full)]
        func seen(front: pid_t) -> Set<String> {
            AppVisibilityMonitor.visibleBundles(pidsByBundle: ["claude": [1]], front: front, windows: windows)
        }
        #expect(seen(front: 1) == ["claude"])
        #expect(seen(front: 2).isEmpty)
    }
}
