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

    @Test func withoutDataNothingChanges() {
        #expect(MenuBarSpace.wings(MenuBarSpace.free(menus: [], island: island), wingWidth: 42) == .both)
    }
}
