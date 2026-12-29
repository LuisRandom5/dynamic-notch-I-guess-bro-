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
}
