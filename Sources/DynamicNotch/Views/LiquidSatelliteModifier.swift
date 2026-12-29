import SwiftUI

/// Cuello líquido ("metaball") entre el extremo del notch y una bolita satélite.
///
/// Ambos se modelan como círculos: el extremo redondeado del notch (radio = media altura) y la bolita.
/// Cuando están cerca se dibuja un puente con curvas Bézier tangentes a ambos; al alejarse, el puente se
/// adelgaza de forma continua hasta desaparecer, como dos gotas que se separan. Al acercarse ocurre lo
/// inverso y la bolita queda absorbida dentro del notch.
public struct MetaballBridgeShape: Shape {
    /// Centro y radio del extremo del notch, en coordenadas del rectángulo de la bolita
    public var notchCenter: CGPoint
    public var notchRadius: CGFloat
    public var bubbleRadius: CGFloat
    /// Distancia entre centros a partir de la cual ya no hay puente
    public var maxDistance: CGFloat

    public func path(in rect: CGRect) -> Path {
        let c1 = notchCenter
        let r1 = notchRadius
        let c2 = CGPoint(x: rect.midX, y: rect.midY)
        let r2 = bubbleRadius
        let d = hypot(c2.x - c1.x, c2.y - c1.y)
        var path = Path()
        guard r1 > 0, r2 > 0, d > abs(r1 - r2), d < maxDistance else { return path }

        // El "esparcimiento" del cuello se reduce a cero antes de maxDistance: se rompe sin saltos
        let spread = 0.62 * Self.smoothstep((maxDistance - d) / (maxDistance * 0.30))
        guard spread > 0.002 else { return path }

        var u1: CGFloat = 0
        var u2: CGFloat = 0
        if d < r1 + r2 {
            u1 = acos(max(-1, min(1, (r1 * r1 + d * d - r2 * r2) / (2 * r1 * d))))
            u2 = acos(max(-1, min(1, (r2 * r2 + d * d - r1 * r1) / (2 * r2 * d))))
        }
        let between = atan2(c2.y - c1.y, c2.x - c1.x)
        let maxSpread = acos(max(-1, min(1, (r1 - r2) / d)))

        let a1 = between + u1 + (maxSpread - u1) * spread
        let a2 = between - u1 - (maxSpread - u1) * spread
        let a3 = between + .pi - u2 - (.pi - u2 - maxSpread) * spread
        let a4 = between - .pi + u2 + (.pi - u2 - maxSpread) * spread

        func point(_ c: CGPoint, _ r: CGFloat, _ a: CGFloat) -> CGPoint {
            CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
        }
        let p1 = point(c1, r1, a1), p2 = point(c1, r1, a2)
        let p3 = point(c2, r2, a3), p4 = point(c2, r2, a4)

        // Largo de las asas: proporcional a la separación para que el cuello sea curvo y no recto
        let handleSize: CGFloat = 3.0
        let total = r1 + r2
        let baseHandle = min(spread * handleSize, hypot(p3.x - p1.x, p3.y - p1.y) / total)
        let handle = baseHandle * min(1, d * 2 / total)
        let h1 = point(p1, r1 * handle, a1 - .pi / 2)
        let h2 = point(p2, r1 * handle, a2 + .pi / 2)
        let h3 = point(p3, r2 * handle, a3 + .pi / 2)
        let h4 = point(p4, r2 * handle, a4 - .pi / 2)

        path.move(to: p1)
        path.addCurve(to: p3, control1: h1, control2: h3)
        path.addLine(to: p4)
        path.addCurve(to: p2, control1: h4, control2: h2)
        path.closeSubpath()
        return path
    }

    private static func smoothstep(_ x: CGFloat) -> CGFloat {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }
}

/// Coloca una bolita satélite y la funde con el notch según `merge` (0 = en reposo a su lado, 1 = absorbida).
/// Animable: sirve tanto para la fusión al tocarla como para las transiciones de aparecer y desaparecer.
public struct LiquidSatelliteModifier: ViewModifier, Animatable {
    public var merge: CGFloat
    /// Centro de la bolita en reposo, relativo al centro horizontal del contenedor
    public var restingX: CGFloat
    /// Centro del extremo redondeado del notch del mismo lado, relativo al centro horizontal
    public var notchEndX: CGFloat
    public var notchRadius: CGFloat
    public var bubbleDiameter: CGFloat
    /// Desplazamiento vertical de la bolita (su borde superior)
    public var offsetY: CGFloat
    /// El puente negro sólo tiene sentido cuando el notch es negro (no sobre la tarjeta de vidrio)
    public var showsBridge: Bool
    /// La bolita es de Liquid Glass (notch desplegado en cristal): el propio contenedor de vidrio la funde con
    /// el notch, así que en vez de cubrirla de negro se disuelve al final de la absorción
    public var isGlass: Bool = false
    /// El notch cuelga del borde de la pantalla (esquinas de arriba rectas). Si no, flota y es una cápsula
    public var hangsFromTop: Bool = false

    /// Salida o regreso de la bolita (1 = dentro del notch, 0 = en su lugar). Lo anima la transición
    /// `.liquidSatellite(_:)`, que aplica este mismo modificador con `emerge` en 1 o en 0
    public var emerge: CGFloat = 0

    public var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(merge, emerge) }
        set { merge = newValue.first; emerge = newValue.second }
    }

    public func body(content: Content) -> some View {
        // `raw` puede bajar de 0 un instante: el resorte de desprendimiento sobrepasa el lugar de reposo y la
        // gota se aleja un poco antes de asentarse (rebote sutil). Todo lo demás usa el valor acotado.
        let raw = max(merge, emerge)
        let m = min(1, max(0, raw))
        let bubbleRadius = bubbleDiameter / 2
        // Absorbida: el centro de la bolita queda concéntrico con el extremo del notch
        let mergedX = notchEndX
        // Perfil de la gota (de los cuadros del iPhone): nace desde cero en el extremo, sale como óvalo apretado
        // y largo con el icono comprimido, forma el cuello y se recoge en círculo. Parámetros: LiquidMotionTuning
        let profile = LiquidDropProfile(raw: raw)
        let travel = profile.travel
        let x = restingX + (mergedX - restingX) * travel
        let scaleX = profile.scaleX
        let scaleY = profile.scaleY
        
        // Mismo umbral que el cuello: el cuello aguanta casi hasta la posición de reposo
        let gapTravel = abs(restingX - notchEndX - copysign(notchRadius + bubbleRadius, restingX - notchEndX))
        let maxDistance = notchRadius + bubbleRadius + gapTravel * 0.92
        let distance = abs(x - notchEndX)
        // Cuánto está unida la bolita al notch (0 separada · 1 cuello pleno)
        let attached = showsBridge ? Self.smoothstep((maxDistance - distance) / (maxDistance * 0.30)) : 0
        let notchCenterOffset = CGPoint(x: notchEndX - x, y: notchRadius - (offsetY + bubbleRadius))
        
        // El dibujo se apaga antes de tocar la isla y sale cuando ya la libró. Si no, la orilla lo rebanaba con una línea recta
        let drawing = Self.drawingOpacity(centerToEdge: distance - notchRadius, bubbleRadius: bubbleRadius, scaleX: scaleX, m: m)
        
        // Cristal: mientras la gota está en movimiento (desprendiéndose, fundiéndose o rebotando), la bolita y su
        // cuello se dibujan como UNA sola forma de vidrio (círculo ∪ cuello) que se estira, adelgaza y se corta.
        // En reposo vuelve la bolita normal; el relevo es invisible porque ahí ambas son el mismo círculo.
        let drawsGlassDroplet = isGlass && showsBridge && abs(raw) > 0.001
        let glassFade = isGlass ? 1 - Double(Self.smoothstep((m - 0.70) / 0.28)) : 1
        
        // Todo lo de abajo se calcula por cuadro a partir de `merge`/`emerge`, que ya vienen interpolados. Sin este
        // `animation(nil)`, cuando algo más se animaba a la vez, la posición, la escala y el marco de la silueta
        // volvían a interpolarse cada uno por su lado: el negro quedaba corrido respecto a la bolita.
        return content.animation(nil) { content in
            content
            .environment(\.liquidBubbleGlassSuppressed, drawsGlassDroplet)
            // Sin costuras: mientras comparten superficie, el borde fino de la bolita se funde con el negro
            .overlay(
                Circle()
                    .strokeBorder(Color.black, lineWidth: 2)
                    // También recién soltada: el cuello ya no existe, pero la bolita aún se está redondeando
                    .opacity(isGlass ? 0 : Double(max(attached, Self.smoothstep((m - 0.02) / 0.12))))
                    .allowsHitTesting(false)
            )
            // Primero sólo se ve la protuberancia del propio notch; el anillo y el icono aparecen cuando ya caben afuera
            .overlay(
                Circle()
                    .fill(Color.black)
                    .opacity(isGlass ? 0 : 1 - drawing)
                    .allowsHitTesting(false)
            )
            .opacity(drawsGlassDroplet ? glassFade * drawing : glassFade)
            .scaleEffect(x: scaleX, y: scaleY, anchor: .center)
            // La gota sale de DEBAJO de la isla: lo que cae dentro del notch no se dibuja (si no, al nacer en el
            // extremo tapaba el contenido del notch, p. ej. la carátula de la mínima pegada)
            .mask(
                NotchEndExclusionShape(
                    endCenter: CGPoint(x: bubbleRadius + notchCenterOffset.x, y: bubbleRadius + notchCenterOffset.y),
                    radius: notchRadius,
                    notchIsLeading: notchEndX < restingX,
                    // En negro la bolita va debajo del notch, que la tapa él mismo
                    isEnabled: isGlass
                )
                .fill(style: FillStyle(eoFill: true))
            )
            .background(
                ZStack {
                    if drawsGlassDroplet {
                        // Cristal: el MISMO contorno líquido, con el vidrio de las bolitas (sin la parte que ya
                        // ocupa el notch, para no apilar vidrio)
                        LiquidGlassContour(
                            notchCenterOffset: notchCenterOffset,
                            notchRadius: notchRadius,
                            bubbleRadius: bubbleRadius,
                            scaleX: scaleX,
                            scaleY: scaleY,
                            notchIsLeading: notchEndX < restingX,
                            hangsFromTop: hangsFromTop
                        )
                        .opacity(glassFade)
                    } else if !isGlass && showsBridge && abs(raw) > 0.001 {
                        // Silueta líquida ÚNICA: el extremo del notch y la gota se dibujan juntos, se desenfocan y
                        // se cortan por umbral (metaball). El propio borde del notch se abomba, forma un cuello
                        // curvo que se adelgaza y se rompe solo; al regresar, el contacto se ensancha y se funde.
                        LiquidGooSilhouette(
                            notchCenterOffset: notchCenterOffset,
                            notchRadius: notchRadius,
                            bubbleRadius: bubbleRadius,
                            scaleX: scaleX,
                            scaleY: scaleY,
                            notchIsLeading: notchEndX < restingX,
                            hangsFromTop: hangsFromTop
                        )
                    }
                }
                .allowsHitTesting(false)
            )
            .offset(x: x, y: offsetY)
        }
    }
    
    /// Cuánto se ve el anillo con su ícono. `centerToEdge`: del centro de la bolita a la orilla de la isla
    static func drawingOpacity(centerToEdge: CGFloat, bubbleRadius: CGFloat, scaleX: CGFloat, m: CGFloat) -> Double {
        let halfDrawing = bubbleRadius * 0.68 * scaleX
        let clear = smoothstep((centerToEdge - halfDrawing) / (bubbleRadius * 0.4))
        // En su lugar siempre completo, aunque quede muy pegada
        return Double(max(clear, 1 - smoothstep(m / 0.12)))
    }

    private static func smoothstep(_ x: CGFloat) -> CGFloat {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }
}

/// Todo menos el extremo del notch (cápsula, 1 pt hacia adentro para que el borde se encime sin costura)
struct NotchEndExclusionShape: Shape {
    let endCenter: CGPoint
    let radius: CGFloat
    /// El cuerpo del notch está a la izquierda del extremo (bolita del lado derecho)
    let notchIsLeading: Bool
    var isEnabled = true

    func path(in rect: CGRect) -> Path {
        let far: CGFloat = 4000
        guard isEnabled else { return Path(rect.insetBy(dx: -far, dy: -far)) }
        let pill = notchIsLeading
            ? CGRect(x: endCenter.x - far, y: endCenter.y - radius, width: far + radius, height: radius * 2)
            : CGRect(x: endCenter.x - radius, y: endCenter.y - radius, width: far + radius, height: radius * 2)
        let inner = pill.insetBy(dx: 1, dy: 1)
        var path = Path(rect.insetBy(dx: -far, dy: -far))
        path.addRoundedRect(in: inner, cornerSize: CGSize(width: inner.height / 2, height: inner.height / 2))
        return path
    }
}

// MARK: - Silueta líquida (metaball por desenfoque + umbral)

/// El extremo del notch y la gota dibujados en un mismo lienzo, desenfocados y cortados por umbral de
/// opacidad: donde sus campos se suman aparece un único contorno continuo (protuberancia → cuello → corte).
/// Centro del lienzo = centro de la bolita.
struct LiquidGooSilhouette: View {
    let notchCenterOffset: CGPoint
    let notchRadius: CGFloat
    let bubbleRadius: CGFloat
    let scaleX: CGFloat
    let scaleY: CGFloat
    /// El notch está a la izquierda de la gota (bolita del lado derecho)
    let notchIsLeading: Bool
    let hangsFromTop: Bool

    var body: some View {
        let geometry = LiquidDropGeometry(
            notchCenterOffset: notchCenterOffset, notchRadius: notchRadius, bubbleRadius: bubbleRadius,
            scaleX: scaleX, scaleY: scaleY, notchIsLeading: notchIsLeading, hangsFromTop: hangsFromTop
        )
        LiquidContourShape(pillRect: geometry.pillRect, cornerRadius: geometry.cornerRadius, drop: geometry.dropRect, notchIsLeading: notchIsLeading)
            .fill(Color.black)
            .frame(width: geometry.size, height: geometry.size)
            .allowsHitTesting(false)
    }
}

/// Geometría compartida por el modo negro y el de cristal, en un lienzo cuadrado centrado en la gota
struct LiquidDropGeometry {
    let size: CGFloat
    let pillRect: CGRect
    /// Radio del extremo (media altura visible del notch)
    let cornerRadius: CGFloat
    let dropRect: CGRect

    init(notchCenterOffset: CGPoint, notchRadius R: CGFloat, bubbleRadius: CGFloat, scaleX: CGFloat, scaleY: CGFloat, notchIsLeading: Bool, hangsFromTop: Bool = false) {
        let reach = abs(notchCenterOffset.x) + R * 5 + bubbleRadius * 2 + 24
        size = 2 * reach
        let c = CGPoint(x: reach, y: reach)
        let pillEnd = CGPoint(x: c.x + notchCenterOffset.x, y: c.y + notchCenterOffset.y)
        // El cuerpo del notch se extiende HACIA DENTRO (lado opuesto a la gota). Sólo lo necesario para que el
        // extremo sea recto donde se corta: cada punto de más se traza en la rejilla en cada cuadro
        let bodyLength = R * 1.6
        // Colgado de la pantalla, el costado es recto hasta arriba: el extremo se alarga fuera de la pantalla para
        // que el cuello se una a ese borde con una curva (con la cápsula quedaba un escalón en la esquina)
        let above: CGFloat = hangsFromTop ? R * 1.5 : 0
        pillRect = CGRect(x: notchIsLeading ? pillEnd.x - bodyLength : pillEnd.x - R, y: pillEnd.y - R - above,
                          width: bodyLength + R, height: 2 * R + above)
        cornerRadius = R
        let w = 2 * bubbleRadius * scaleX
        let h = 2 * bubbleRadius * scaleY
        dropRect = CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
    }
}

/// La gota de cristal con el contorno líquido real
private struct LiquidGlassContour: View {
    let notchCenterOffset: CGPoint
    let notchRadius: CGFloat
    let bubbleRadius: CGFloat
    let scaleX: CGFloat
    let scaleY: CGFloat
    let notchIsLeading: Bool
    let hangsFromTop: Bool

    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var backdrop = BackdropBrightnessMonitor.shared

    var body: some View {
        let geometry = LiquidDropGeometry(
            notchCenterOffset: notchCenterOffset, notchRadius: notchRadius, bubbleRadius: bubbleRadius,
            scaleX: scaleX, scaleY: scaleY, notchIsLeading: notchIsLeading, hangsFromTop: hangsFromTop
        )
        let shape = LiquidContourShape(pillRect: geometry.pillRect, cornerRadius: geometry.cornerRadius, drop: geometry.dropRect, subtractPill: true,
                                       notchIsLeading: notchIsLeading)
        ZStack {
            if #available(macOS 26.0, *) {
                Color.black.opacity(max(0.22, NotchGlassMetrics.veilOpacity(for: appState.effectiveAppearanceMode)))
                    .clipShape(shape)
                Color.clear
                    .glassEffect(backdrop.isBackdropBright ? Glass.regular : Glass.clear, in: shape)
                    .glassEffectTransition(.identity)
            } else {
                shape.fill(Color.black)
            }
        }
        .frame(width: geometry.size, height: geometry.size)
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(false)
    }
}

// MARK: - Gota de cristal (bolita ∪ cuello)

/// Gota (con su escala de nacimiento: comprimida al salir, plena al separarse) unida con el cuello metaball
/// hacia el notch, como una sola silueta. Coordenadas: el centro del rectángulo es el centro de la bolita.
struct LiquidDropletShape: Shape {
    var notchCenterOffset: CGPoint
    var notchRadius: CGFloat
    var bubbleRadius: CGFloat
    var maxDistance: CGFloat
    var scaleX: CGFloat
    var scaleY: CGFloat

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = bubbleRadius
        let w = 2 * r * scaleX
        let h = 2 * r * scaleY
        let drop = Path(ellipseIn: CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h))
        let bubbleRect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
        let neck = MetaballBridgeShape(
            notchCenter: CGPoint(x: r + notchCenterOffset.x, y: r + notchCenterOffset.y),
            notchRadius: notchRadius,
            bubbleRadius: r * scaleY,
            maxDistance: maxDistance
        ).path(in: CGRect(origin: .zero, size: bubbleRect.size))
            .offsetBy(dx: bubbleRect.minX, dy: bubbleRect.minY)
        return neck.isEmpty ? drop : drop.union(neck)
    }
}

/// La gota de vidrio con el mismo material y velo que las bolitas
private struct LiquidGlassDroplet: View {
    let shape: LiquidDropletShape
    /// Margen alrededor de la bolita para que el cuello quepa dentro del marco
    let reach: CGFloat

    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var backdrop = BackdropBrightnessMonitor.shared

    var body: some View {
        let size = 2 * (shape.bubbleRadius + reach)
        ZStack {
            if #available(macOS 26.0, *) {
                Color.black.opacity(max(0.22, NotchGlassMetrics.veilOpacity(for: appState.effectiveAppearanceMode)))
                    .clipShape(shape)
                Color.clear
                    .glassEffect(backdrop.isBackdropBright ? Glass.regular : Glass.clear, in: shape)
                    .glassEffectTransition(.identity)
            } else {
                shape.fill(Color.black)
            }
        }
        .frame(width: size, height: size)
        .environment(\.colorScheme, .dark)
    }
}

private struct LiquidBubbleGlassSuppressedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// La gota de vidrio (bolita ∪ cuello) la dibuja LiquidSatelliteModifier: el fondo propio de la bolita se oculta
    var liquidBubbleGlassSuppressed: Bool {
        get { self[LiquidBubbleGlassSuppressedKey.self] }
        set { self[LiquidBubbleGlassSuppressedKey.self] = newValue }
    }
}

// MARK: - Valor interpolado

/// Entrega a su contenido un valor animable cuadro por cuadro. Sirve para que vistas distintas (incluso una que
/// acaba de insertarse) usen la geometría que se está dibujando y no la de destino.
struct AnimatedValue<Value: VectorArithmetic, Content: View>: View, Animatable {
    var animatableData: Value
    let content: (Value) -> Content

    init(_ value: Value, @ViewBuilder content: @escaping (Value) -> Content) {
        animatableData = value
        self.content = content
    }

    var body: some View { content(animatableData) }
}

// MARK: - Aparecer / desaparecer

/// Coloca la bolita y anima su salida del notch (al aparecer) o su regreso a él (al irse).
///
/// No es una transición de SwiftUI: en macOS 27 el valor de una transición `.modifier` no llegaba a la bolita
/// (ni por el entorno ni como modificador de identidad, que se queda con la geometría del momento en que
/// apareció), y las bolitas aparecían y desaparecían de golpe. Aquí el avance es estado propio de la vista:
/// - `.appearing`: nace dentro del notch (`emerge` = 1) y brota hasta su lugar.
/// - `.departing`: la dibuja ActivityCenter.departingSatellites mientras se reabsorbe (`emerge` 0 → 1).
/// - Desprendimiento: resorte con poco amortiguamiento → la gota se separa, sobrepasa apenas su lugar y se
///   asienta (como mercurio que se suelta).
/// - Absorción: curva que ACELERA (como atraída por un imán) hasta tocar el notch; ahí la cápsula se abulta
///   y rebota (ActivityCenter.pillImpulse).
public struct LiquidSatelliteHost<Content: View>: View {
    public enum Phase { case appearing, departing, fading }

    let placement: LiquidSatelliteModifier
    let phase: Phase
    let animated: Bool
    /// Espera escondida bajo la isla antes de brotar (p. ej. mientras otra se reabsorbe en el mismo extremo)
    let delay: TimeInterval
    let content: Content
    @State private var emerge: CGFloat

    public init(placement: LiquidSatelliteModifier, phase: Phase, animated: Bool, delay: TimeInterval = 0, @ViewBuilder content: () -> Content) {
        self.placement = placement
        self.phase = phase
        self.animated = animated
        self.delay = delay
        self.content = content()
        _emerge = State(initialValue: animated && phase == .appearing ? 1 : 0)
    }

    @State private var fade: CGFloat = 1

    public var body: some View {
        var placed = placement
        placed.emerge = emerge
        return content
            .modifier(placed)
            // Se va mientras el notch se despliega: no hay extremo fijo donde reabsorberse, se desvanece
            .scaleEffect(phase == .fading ? 0.55 + 0.45 * fade : 1)
            .opacity(phase == .fading ? Double(fade) : 1)
            .onAppear {
                guard animated else { return }
                let tuning = LiquidMotionTuning.v
                switch phase {
                case .appearing:
                    withAnimation(.spring(response: tuning.emergeResponse, dampingFraction: tuning.emergeDamping).delay(delay)) {
                        emerge = 0
                    }
                case .departing:
                    withAnimation(.spring(response: tuning.absorbResponse, dampingFraction: tuning.absorbDamping)) {
                        emerge = 1
                    }
                case .fading:
                    withAnimation(.easeIn(duration: Self.fadeDuration)) {
                        fade = 0
                    }
                }
            }
    }

    /// Desvanecerse cuando el notch se despliega
    public static var fadeDuration: TimeInterval { 0.22 }

    /// Cuánto espera la que entra cuando otra se reabsorbe en el mismo extremo: la que se va ya casi está dentro
    public static var handoverDelay: TimeInterval { LiquidMotionTuning.v.absorbResponse * 0.45 }

    /// Cuánto espera para salir del otro lado la que está cruzando la isla
    public static var crossingDelay: TimeInterval { LiquidMotionTuning.v.absorbResponse * 0.72 }

    /// Cuánto tarda en reabsorberse (ActivityCenter la quita de la lista al terminar)
    public static var departureDuration: TimeInterval { LiquidMotionTuning.v.absorbResponse * 1.05 }
}
