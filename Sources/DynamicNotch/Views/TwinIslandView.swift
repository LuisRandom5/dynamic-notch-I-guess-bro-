import SwiftUI

/// La isla cerrada, para las pantallas donde no anda el cursor (TwinIslands). Usa las mismas piezas que `NotchContainerView`
/// para que al cambiar de lugar no se note cuál es cuál. No tiene gestos: con el cursor encima ya llegó la isla de verdad.
struct TwinIslandView: View {
    @ObservedObject var twin: TwinIslands.Twin
    /// Clic antes de que llegara la isla
    let open: () -> Void

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var screenService: ScreenService
    @EnvironmentObject private var musicService: MusicService
    @ObservedObject private var center = ActivityCenter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var geometry: SurfaceGeometry { screenService.currentGeometry }
    private var isFloating: Bool { geometry.kind == .floatingIsland }

    /// Sólo lo que dura, como el temporizador. Los avisos salen nada más donde estás
    private var activity: LiveActivity? {
        guard let current = center.currentActivity, current.style == .pill, !current.isSystemNotice, center.dismissingActivityId != current.id else { return nil }
        return current
    }

    private var showsMusic: Bool {
        activity == nil && appState.shouldShowCompact && !appState.isHoldingBareNotch && !appState.isCompactMinimized && twin.wings != .none
    }

    private var isMinimal: Bool { appState.minimalAttachedEnabled && !center.secondaryActivities.isEmpty }

    private enum Side { case left, right }
    /// Con una sola ala: de qué lado
    private var coverSide: Side? {
        guard showsMusic else { return nil }
        switch twin.wings {
        case .rightOnly: return .right
        case .leftOnly: return .left
        case .both, .none: return isMinimal ? .left : nil
        }
    }
    private var oneWing: CGFloat { center.isLimitedWidth ? NotchTuning.minimalWingLimitedWidth : NotchTuning.minimalWingWidth }

    private var width: CGFloat {
        if let activity {
            // El ancho propio se calculó con la isla de la otra pantalla
            return activity.customExpandedWidth.map { $0 - ScreenService.shared.currentGeometry.width + geometry.width } ?? geometry.width + 170
        }
        guard showsMusic else { return geometry.width }
        return geometry.width + (coverSide == nil ? NotchTuning.compactWingsExtraWidth : oneWing)
    }
    private var offsetX: CGFloat {
        switch coverSide {
        case .left: return -oneWing / 2
        case .right: return oneWing / 2
        case nil: return 0
        }
    }

    private var bubbles: [NotchContainerView.SatelliteSlot] {
        guard center.fusingActivityId == nil else { return [] }
        let bothSides = appState.bubblesOnBothSides
        let capacity = MenuBarSpace.bubbleCapacity(twin.free, musicIsShown: showsMusic, gap: appState.bolitaGap, diameter: diameter, bothSides: bothSides)
        // También las que esperan: en la pantalla de la isla pudieron no caber, y aquí sí
        return (center.secondaryActivities + center.overflowActivities).prefix(capacity).enumerated().map { index, activity in
            let place = center.satelliteLayout[activity.id] ?? SatellitePlacement(isLeft: bothSides && index == 1, slotIndex: bothSides ? 0 : index)
            return .init(activity: activity, index: place.slotIndex, isLeft: place.isLeft)
        }
    }
    /// La bolita mide lo que la isla de SU pantalla
    private var diameter: CGFloat { appState.bolitaDiameter > 0 ? appState.bolitaDiameter : max(24, geometry.height) }

    private var isHiddenAtRest: Bool {
        isFloating && !appState.islandVisibleAtRest && !showsMusic && activity == nil && bubbles.isEmpty && center.departingSatellites.isEmpty
    }

    private var spring: Animation { .spring(response: 0.46, dampingFraction: 0.86) }

    private var shape: ElasticPillShape {
        var shape = ElasticPillShape(topRadius: isFloating ? 17 : 0, bottomRadius: 17, stretch: 0, verticalStretch: 0)
        shape.surfaceSize = CGSize(width: width, height: geometry.height)
        return shape
    }

    var body: some View {
        ZStack(alignment: .top) {
            island
            AnimatedValue(AnimatablePair(width, offsetX)) { surface in
                bubbleLayer(width: surface.first, offsetX: surface.second)
            }
            .allowsHitTesting(false)
            .zIndex(appState.effectiveAppearanceMode != .pureOLED ? 1 : -1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(isHiddenAtRest ? 0 : 1)
        .animation(.easeInOut(duration: 0.3), value: isHiddenAtRest)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : spring, value: width)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : spring, value: offsetX)
        .environment(\.colorScheme, .dark)
        .environment(\.controlActiveState, .key)
        .environment(\.notchGlassSurfaceVisible, appState.effectiveAppearanceMode != .pureOLED)
    }

    private var island: some View {
        ZStack(alignment: .top) {
            DynamicNotchBackgroundView(
                topRadius: isFloating ? 17 : 0, bottomRadius: 17,
                isLiquidGlass: appState.isLiquidGlassEnabled, darknessOpacity: appState.glassDarknessOpacity,
                isExpanded: false, topBleed: isFloating ? 0 : 2,
                trailingImpulse: center.pillImpulse, cameraCenterOffset: -offsetX, isFloatingSurface: isFloating,
                surfaceWidth: width, surfaceHeight: geometry.height
            )
            .frame(width: width, height: geometry.height, alignment: .top)
            Group {
                if let activity {
                    if let custom = activity.customView { custom } else { ActivityPillView(activity: activity) }
                } else if showsMusic {
                    NotchCompactView(minimalWingWidth: coverSide == nil ? nil : oneWing, coverOnRight: coverSide == .right)
                }
            }
            .transition(.opacity)
            .allowsHitTesting(false)
            .frame(width: width, height: geometry.height)
            .modifier(SurfaceClip(shape: shape))
        }
        .frame(width: width, height: geometry.height, alignment: .top)
        .contentShape(shape)
        .onTapGesture(perform: open)
        .offset(x: offsetX)
    }

    @ViewBuilder
    private func bubbleLayer(width: CGFloat, offsetX: CGFloat) -> some View {
        let gap = appState.bolitaGap
        let radius = geometry.height / 2
        let right = offsetX + width / 2, left = offsetX - width / 2
        let place: (Bool, Int) -> LiquidSatelliteModifier = { isLeft, index in
            LiquidSatelliteModifier(
                merge: 0,
                restingX: isLeft ? left - gap - diameter / 2 : right + gap + diameter / 2 + CGFloat(index) * (diameter + 8),
                notchEndX: isLeft ? left + radius : (index == 0 ? right + center.pillImpulse - radius : right + gap + diameter / 2 + CGFloat(index - 1) * (diameter + 8)),
                notchRadius: radius, bubbleDiameter: diameter, offsetY: (geometry.height - diameter) / 2,
                showsBridge: index == 0, isGlass: appState.effectiveAppearanceMode != .pureOLED, hangsFromTop: !isFloating
            )
        }
        ZStack(alignment: .top) {
            ForEach(center.departingSatellites) { departing in
                LiquidSatelliteHost(placement: place(departing.placement.isLeft, departing.placement.slotIndex), phase: departing.fades ? .fading : .departing, animated: !reduceMotion) {
                    bubble(departing.activity, isLeft: departing.placement.isLeft)
                }
                .zIndex(99)
            }
            ForEach(bubbles, id: \.key) { slot in
                LiquidSatelliteHost(placement: place(slot.isLeft, slot.index), phase: .appearing, animated: !reduceMotion) {
                    bubble(slot.activity, isLeft: slot.isLeft)
                }
                .zIndex(100 - Double(slot.index))
                .transition(.identity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// `NotchBolitaView` mide lo que la isla de verdad: aquí se ajusta a ésta
    private func bubble(_ activity: LiveActivity, isLeft: Bool) -> some View {
        NotchBolitaView(activity: activity, side: isLeft ? .left : .right)
            .scaleEffect(diameter / max(1, appState.effectiveBolitaDiameter))
            .frame(width: diameter, height: diameter)
    }
}
