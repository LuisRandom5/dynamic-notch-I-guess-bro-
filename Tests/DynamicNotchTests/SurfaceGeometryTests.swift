import CoreGraphics
import Testing
@testable import DynamicNotch

@Suite struct SurfaceGeometryTests {
    // MacBook Air 13" (1470×956 pt): zonas auxiliares a cada lado de un notch de ~185 pt × 32 pt
    let airFrame = CGRect(x: 0, y: 0, width: 1470, height: 956)
    let airLeft = CGRect(x: 0, y: 924, width: 642, height: 32)
    let airRight = CGRect(x: 827, y: 924, width: 643, height: 32)
    let monitorFrame = CGRect(x: 1470, y: 0, width: 2560, height: 1440)

    @Test func physicalNotchEmbracesTheBezel() throws {
        let g = try #require(SurfaceGeometry.physicalNotch(screenFrame: airFrame, auxiliaryTopLeft: airLeft, auxiliaryTopRight: airRight))
        #expect(g.kind == .physicalNotch)
        #expect(g.hasPhysicalNotch)
        // 185 + 3 de margen subpixel, 32 + 1
        #expect(g.width == 188)
        #expect(g.height == 33)
        #expect(g.notchBoundsInScreen.origin == CGPoint(x: 640.5, y: 923))
        #expect(g.cameraCutoutWidth == g.width)
        #expect(g.hangsFromTopEdge)
    }

    @Test func noAuxiliaryAreasMeansNoNotch() {
        #expect(SurfaceGeometry.physicalNotch(screenFrame: monitorFrame, auxiliaryTopLeft: nil, auxiliaryTopRight: nil) == nil)
        #expect(SurfaceGeometry.physicalNotch(screenFrame: monitorFrame, auxiliaryTopLeft: .zero, auxiliaryTopRight: .zero) == nil)
    }

    @Test func virtualNotchIsCenteredAndHangs() {
        let g = SurfaceGeometry.virtualNotch(screenFrame: monitorFrame)
        #expect(g.kind == .virtualNotch)
        #expect(!g.hasPhysicalNotch)
        #expect(g.notchBoundsInScreen == CGRect(x: 1470 + 1280 - 90, y: 1440 - 32, width: 180, height: 32))
        #expect(g.hangsFromTopEdge)
    }

    @Test func fallbackMatchesThePreviousDefault() {
        let g = SurfaceGeometry.fallback
        #expect(g.notchBoundsInScreen == CGRect(x: 645, y: 924, width: 180, height: 32))
        #expect(g.screenBounds == CGRect(x: 0, y: 0, width: 1470, height: 956))
    }

    @Test func floatingIslandSitsBelowTheTopEdge() {
        let g = SurfaceGeometry.floatingIsland(screenFrame: monitorFrame, size: CGSize(width: 126, height: 37), topInset: 6)
        #expect(g.kind == .floatingIsland)
        #expect(!g.hangsFromTopEdge)
        #expect(g.notchBoundsInScreen.maxY == CGFloat(1440 - 6))
        #expect(g.centerX == monitorFrame.midX)
        #expect(g.cameraCutoutWidth == 126)
    }

    @Test func resolvePrefersThePhysicalNotchScreen() {
        // El monitor externo va primero en la lista, pero la isla va en la pantalla con notch
        let r = SurfaceGeometry.resolve(
            screens: [(monitorFrame, nil, nil), (airFrame, airLeft, airRight)],
            preferredIndex: 0
        )
        #expect(r.geometry.kind == .physicalNotch)
        #expect(r.screenIndex == 1)
    }

    @Test func resolveWithoutNotchUsesThePreferredScreen() {
        let r = SurfaceGeometry.resolve(screens: [(airFrame, nil, nil), (monitorFrame, nil, nil)], preferredIndex: 1)
        #expect(r.geometry.kind == .virtualNotch)
        #expect(r.screenIndex == 1)
        #expect(r.geometry.screenBounds == monitorFrame)
    }

    @Test func resolveWithNoScreensFallsBack() {
        let r = SurfaceGeometry.resolve(screens: [], preferredIndex: nil)
        #expect(r.geometry == .fallback)
        #expect(r.screenIndex == nil)
    }

    // MARK: Preferencia de pantalla (Fase B)

    var twoScreens: [(frame: CGRect, auxiliaryTopLeft: CGRect?, auxiliaryTopRight: CGRect?)] {
        [(airFrame, airLeft, airRight), (monitorFrame, nil, nil)]
    }

    @Test func automaticKeepsTheNotch() {
        let r = SurfaceGeometry.resolve(screens: twoScreens, placement: .automatic, mainIndex: 0, cursorIndex: 1, islandStyle: .floating)
        #expect(r.geometry.kind == .physicalNotch)
        #expect(r.screenIndex == 0)
    }

    @Test func withoutNotchPicksTheMonitorAsAFloatingIsland() {
        let r = SurfaceGeometry.resolve(screens: twoScreens, placement: .withoutNotch, mainIndex: 0, cursorIndex: nil, islandStyle: .floating)
        #expect(r.geometry.kind == .floatingIsland)
        #expect(r.screenIndex == 1)
        #expect(r.geometry.notchBoundsInScreen.size == SurfaceGeometry.floatingIslandSize)
        #expect(r.geometry.topInset == SurfaceGeometry.floatingIslandTopInset)
        #expect(r.geometry.centerX == monitorFrame.midX)
    }

    @Test func hangingStyleDrawsAVirtualNotch() {
        let r = SurfaceGeometry.resolve(screens: twoScreens, placement: .withoutNotch, mainIndex: 0, cursorIndex: nil, islandStyle: .hanging)
        #expect(r.geometry.kind == .virtualNotch)
        #expect(r.geometry.hangsFromTopEdge)
    }

    @Test func followCursorUsesTheCursorScreen() {
        let onMonitor = SurfaceGeometry.resolve(screens: twoScreens, placement: .followCursor, mainIndex: 0, cursorIndex: 1, islandStyle: .floating)
        #expect(onMonitor.geometry.kind == .floatingIsland)
        let onAir = SurfaceGeometry.resolve(screens: twoScreens, placement: .followCursor, mainIndex: 0, cursorIndex: 0, islandStyle: .floating)
        #expect(onAir.geometry.kind == .physicalNotch)
    }

    @Test func withoutNotchFallsBackWhenEveryScreenHasOne() {
        let r = SurfaceGeometry.resolve(screens: [(airFrame, airLeft, airRight)], placement: .withoutNotch, mainIndex: 0, cursorIndex: nil, islandStyle: .floating)
        #expect(r.geometry.kind == .physicalNotch)
    }

    @Test func singlePlainScreenGetsTheIsland() {
        let r = SurfaceGeometry.resolve(screens: [(monitorFrame, nil, nil)], placement: .automatic, mainIndex: 0, cursorIndex: nil, islandStyle: .floating)
        #expect(r.geometry.kind == .floatingIsland)
    }

    @Test func menuBarIslandIsSizedToTheBar() {
        let m = SurfaceGeometry.menuBarIslandMetrics(menuBarHeight: 24)
        #expect(m.size.height == 22)
        // Separada del borde como en el iPhone (≈ 30 % del alto)
        #expect(m.topInset == 7)
        // Barra oculta: alto típico
        #expect(SurfaceGeometry.menuBarIslandMetrics(menuBarHeight: 0).size.height == 22)
    }

    @Test func islandMetricsProviderIsUsed() {
        let r = SurfaceGeometry.resolve(screens: twoScreens, placement: .withoutNotch, mainIndex: 0, cursorIndex: nil,
                                        islandStyle: .floating, islandMetrics: { _ in (CGSize(width: 90, height: 22), 1) })
        #expect(r.geometry.notchBoundsInScreen.size == CGSize(width: 90, height: 22))
        #expect(r.geometry.topInset == 1)
    }

    /// Una ventana grande en la Mac no tapa un monitor más chico que está al lado
    @Test func onlyAWindowOnThatScreenCoversIt() {
        let monitor = CGRect(x: 1470, y: 0, width: 1280, height: 720)
        #expect(!FullScreenDetectorService.covers(CGRect(x: 0, y: 33, width: 1470, height: 923), screen: monitor))
        #expect(!FullScreenDetectorService.covers(CGRect(x: 400, y: 33, width: 1470, height: 923), screen: monitor)) // se asoma
        #expect(FullScreenDetectorService.covers(CGRect(x: 1470, y: 0, width: 1280, height: 720), screen: monitor))
        #expect(!FullScreenDetectorService.covers(CGRect(x: 1470, y: 24, width: 1280, height: 696), screen: monitor)) // maximizada
    }

    /// "En todas": la isla va con el cursor, y su lugar lo cubre la gemela hasta que llega
    @Test func theTwinCoversForTheIsland() {
        #expect(TwinIslands.isShown(isHere: false, islandIsSettled: true, isFullScreen: false))
        #expect(!TwinIslands.isShown(isHere: true, islandIsSettled: true, isFullScreen: false)) // ahí está la de verdad
        #expect(TwinIslands.isShown(isHere: true, islandIsSettled: false, isFullScreen: false)) // va en camino
        #expect(!TwinIslands.isShown(isHere: false, islandIsSettled: true, isFullScreen: true)) // no estorba una película
    }

    @Test func everywhereFollowsTheCursor() {
        let screens: [(frame: CGRect, auxiliaryTopLeft: CGRect?, auxiliaryTopRight: CGRect?)] = [(airFrame, airLeft, airRight), (monitorFrame, nil, nil)]
        let there = SurfaceGeometry.resolve(screens: screens, placement: .everywhere, mainIndex: 0, cursorIndex: 1, islandStyle: .floating)
        #expect(there.screenIndex == 1 && there.geometry.kind == .floatingIsland)
        let here = SurfaceGeometry.resolve(screens: screens, placement: .everywhere, mainIndex: 0, cursorIndex: 0, islandStyle: .floating)
        #expect(here.screenIndex == 0 && here.geometry.kind == .physicalNotch)
    }

    /// Al conectar un monitor la isla se va a ése; al quitarlo, a otro que siga o de vuelta al notch
    @Test func theIslandGoesToTheMonitorYouConnect() {
        let mac = (id: 1, isBuiltIn: true), desk = (id: 2, isBuiltIn: false), tv = (id: 3, isBuiltIn: false)
        #expect(SurfaceGeometry.newestMonitor([mac], before: [1], current: nil) == nil)
        #expect(SurfaceGeometry.newestMonitor([mac, desk], before: [1], current: nil) == 2)
        #expect(SurfaceGeometry.newestMonitor([mac, tv, desk], before: [1, 2], current: 2) == 3) // el nuevo, sin importar el orden
        #expect(SurfaceGeometry.newestMonitor([mac, tv, desk], before: [1, 2, 3], current: 3) == 3) // sin cambios, se queda
        #expect(SurfaceGeometry.newestMonitor([mac, desk], before: [1, 2, 3], current: 3) == 2)
        #expect(SurfaceGeometry.newestMonitor([mac, desk], before: [], current: nil) == 2) // ya estaba al abrir la app
        // Una Mac mini con dos monitores: la principal, como siempre
        #expect(SurfaceGeometry.newestMonitor([desk, tv], before: [2, 3], current: nil) == nil)
    }

    /// También en una Mac vieja, donde ninguna pantalla tiene notch
    @Test func theConnectedMonitorWinsOverAMacWithoutNotch() {
        let r = SurfaceGeometry.resolve(screens: [(airFrame, nil, nil), (monitorFrame, nil, nil)], placement: .withoutNotch, mainIndex: 0,
                                        cursorIndex: nil, monitorIndex: 1, islandStyle: .floating)
        #expect(r.screenIndex == 1)
    }
}
