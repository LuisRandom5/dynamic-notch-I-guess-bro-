import SwiftUI
import AppKit

public enum VisualizerColorMode: Equatable {
    case fixedGradient
    case fromArtwork(NSImage?)
    
    public static func == (lhs: VisualizerColorMode, rhs: VisualizerColorMode) -> Bool {
        switch (lhs, rhs) {
        case (.fixedGradient, .fixedGradient):
            return true
        case (.fromArtwork(let img1), .fromArtwork(let img2)):
            return img1 == img2
        default:
            return false
        }
    }
}

public enum ArtworkGradientCache {
    private static var cache: [ObjectIdentifier: [Color]] = [:]
    private static var pendingKeys = Set<ObjectIdentifier>()
    private static let lock = NSLock()
    
    public static func colors(for nsImage: NSImage) -> (top: Color, bottom: Color) {
        let key = ObjectIdentifier(nsImage)
        lock.lock()
        if let cached = cache[key], cached.count >= 2 {
            lock.unlock()
            return (cached[0], cached[1])
        }
        
        let isPending = pendingKeys.contains(key)
        if !isPending {
            pendingKeys.insert(key)
            lock.unlock()
            
            // Extraer en cola de fondo para JAMÁS bloquear el hilo principal ni competir con ImageIO de SwiftUI
            DispatchQueue.global(qos: .utility).async {
                let extracted = extract(from: nsImage)
                lock.lock()
                pendingKeys.remove(key)
                if let extracted = extracted {
                    if cache.count > 32 {
                        cache.removeAll(keepingCapacity: true)
                    }
                    if cache.count > 64 { cache.removeAll() }
                    cache[key] = extracted
                }
                lock.unlock()
            }
        } else {
            lock.unlock()
        }
        
        return (PlayerMetrics.visualizerTopGradient, PlayerMetrics.visualizerBottomGradient)
    }
    
    public static func extract(from nsImage: NSImage) -> [Color]? {
        let key = ObjectIdentifier(nsImage)
        lock.lock()
        if let cached = cache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        
        let width = 16
        let height = 16
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var rawData = [UInt8](repeating: 0, count: width * height * 4)
        
        guard let context = CGContext(
            data: &rawData,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        
        // Renderizar un thumbnail pequeño de 16x16 de forma segura y aislada
        var drawn = false
        if let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            drawn = true
        } else if let tiff = nsImage.tiffRepresentation,
                  let source = CGImageSourceCreateWithData(tiff as CFData, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceThumbnailMaxPixelSize: 32,
                      kCGImageSourceCreateThumbnailWithTransform: true
                  ] as CFDictionary) {
            context.draw(thumbnail, in: CGRect(x: 0, y: 0, width: width, height: height))
            drawn = true
        }
        
        guard drawn else { return nil }
        
        var totalR: CGFloat = 0
        var totalG: CGFloat = 0
        var totalB: CGFloat = 0
        var count: CGFloat = 0
        
        for i in stride(from: 0, to: rawData.count, by: 4) {
            let a = CGFloat(rawData[i + 3]) / 255.0
            if a > 0.5 {
                totalR += CGFloat(rawData[i]) / 255.0
                totalG += CGFloat(rawData[i + 1]) / 255.0
                totalB += CGFloat(rawData[i + 2]) / 255.0
                count += 1
            }
        }
        
        guard count > 0 else { return nil }
        
        let avgR = totalR / count
        let avgG = totalG / count
        let avgB = totalB / count
        
        let nsColor = NSColor(red: avgR, green: avgG, blue: avgB, alpha: 1.0)
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        nsColor.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        
        let sat = max(0.65, min(0.95, s))
        let bri = max(0.70, min(1.0, b))
        
        let color1 = Color(hue: Double(h), saturation: Double(sat), brightness: Double(bri))
        let h2 = (Double(h) + (40.0 / 360.0)).truncatingRemainder(dividingBy: 1.0)
        let color2 = Color(hue: h2, saturation: Double(sat), brightness: Double(bri))
        
        let result = [color1, color2]
        lock.lock()
        if cache.count > 32 {
            cache.removeAll(keepingCapacity: true)
        }
        cache[key] = result
        lock.unlock()
        return result
    }
}


public struct AudioVisualizer: View {
    public var isPlaying: Bool
    public var colorMode: VisualizerColorMode = .fixedGradient
    public var customGradient: LinearGradient? = nil
    
    /// Sigue la música (y no, por ejemplo, la voz de una llamada): si suena en otro aparato, se queda quieto
    public var followsMusic: Bool = true
    /// Falso cuando está en su lugar pero tapado (la isla guardada en la cámara): ni se dibuja ni pide audio
    var isShown = true
    var place = LiveAudioDemand.Place.island

    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var location = PlaybackLocation.shared

    private var isMoving: Bool { isPlaying && isShown && !(followsMusic && location.isElsewhere) }
    
    @State private var gradientColors: [Color] = [
        PlayerMetrics.visualizerTopGradient,
        PlayerMetrics.visualizerBottomGradient
    ]
    // Fundido entre reproducir y pausa: momento del último cambio y si el reloj de pantalla debe correr
    @State private var playStateChangedAt: Date = .distantPast
    @State private var isAnimating: Bool = false
    @State private var stopToken: Int = 0
    
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    /// Cuadros por segundo de las barras: en las alas del notch (pequeñas) 30 se ve igual de fluido y cuesta la
    /// mitad del hilo principal que 60
    public var framesPerSecond: Double = 60

    public init(
        isPlaying: Bool,
        colorMode: VisualizerColorMode = .fixedGradient,
        customGradient: LinearGradient? = nil,
        framesPerSecond: Double = 60,
        followsMusic: Bool = true,
        isOnLockScreen: Bool = false,
        isShown: Bool = true
    ) {
        self.place = isOnLockScreen ? .lockScreen : .island
        self.isShown = isShown
        self.isPlaying = isPlaying
        self.colorMode = colorMode
        self.customGradient = customGradient
        self.framesPerSecond = framesPerSecond
        self.followsMusic = followsMusic
    }
    
    private var resolvedGradient: LinearGradient {
        if let custom = customGradient {
            return custom
        }
        return LinearGradient(
            colors: gradientColors,
            startPoint: .top,
            endPoint: .bottom
        )
    }
    
    public var body: some View {
        // Sincronizado al refresco de pantalla: cada cuadro lee el motor una vez, sin timers ni animaciones encadenadas
        TimelineView(.animation(minimumInterval: 1.0 / max(15, framesPerSecond), paused: !isAnimating)) { context in
            let heights = barHeights(at: context.date)
            // HStack centrado verticalmente: las barras crecen simétricamente hacia arriba y hacia abajo
            HStack(alignment: .center, spacing: PlayerMetrics.visualizerBarSpacing) {
                ForEach(0..<PlayerMetrics.visualizerBarCount, id: \.self) { index in
                    let h = heights[index]
                    let normH = Double((h - PlayerMetrics.visualizerMinHeight) / (PlayerMetrics.visualizerMaxHeight - PlayerMetrics.visualizerMinHeight))
                    let glowAlpha = min(0.42, max(0.0, normH * 0.42))
                    
                    Capsule(style: .continuous)
                        .fill(resolvedGradient)
                        .frame(
                            width: PlayerMetrics.visualizerBarWidth,
                            height: h
                        )
                        .shadow(
                            color: (gradientColors.first ?? Color.white).opacity(glowAlpha),
                            radius: 1.6,
                            x: 0,
                            y: 0
                        )
                }
            }
        }
        .frame(height: PlayerMetrics.visualizerMaxHeight, alignment: .center)
        .modifier(NeedsLiveAudio(isActive: followsMusic && isPlaying && isShown, place: place))
        .onAppear {
            updateColors()
            // Al aparecer (p. ej. al expandir el reproductor) no hay fundido: entra ya en movimiento
            isAnimating = isMoving
        }
        .onChange(of: isMoving) { _, playing in
            handlePlayingChange(playing)
        }
        .onChange(of: colorMode) { _, _ in
            updateColors()
        }
        .onChange(of: appState.visualizerColorStyle) { _, _ in
            updateColors()
        }
    }
    
    // MARK: - Movimiento
    
    private static let fadeIn: TimeInterval = VisualizerMotionMetrics.fadeIn
    private static let fadeOut: TimeInterval = VisualizerMotionMetrics.fadeOut
    
    /// Alturas de las barras en este cuadro: niveles del motor × fundido de reproducción/pausa.
    private func barHeights(at date: Date) -> [CGFloat] {
        let rest = PlayerMetrics.visualizerPausedDotSize
        let maxH = PlayerMetrics.visualizerMaxHeight
        let count = PlayerMetrics.visualizerBarCount
        
        let sinceChange = date.timeIntervalSince(playStateChangedAt)
        let gain: Double = isMoving
            ? Self.smoothstep(sinceChange / Self.fadeIn)
            : 1 - Self.smoothstep(sinceChange / Self.fadeOut)
        guard gain > 0.001 else { return Array(repeating: rest, count: count) }
        
        // Reducir movimiento: perfil fijo y tranquilo en lugar de ritmo
        let levels: [Float] = reduceMotion
            ? [0.45, 0.70, 0.55, 0.80, 0.60, 0.50]
            : AudioSpectrumEngine.shared.getMagnitudes()
        
        return (0..<count).map { i in
            let level = CGFloat(levels.indices.contains(i) ? levels[i] : 0)
            let shaped = followsMusic && !reduceMotion ? Self.expressive(level, bar: i) : level
            let ceiling = maxH * (followsMusic ? Self.ceiling(bar: i) : 1)
            return max(rest, min(ceiling, rest + shaped * CGFloat(gain) * (ceiling - rest)))
        }
    }

    /// Como en la isla del iPhone: poco sonido casi no levanta la barra y un golpe la lleva hasta arriba. En los graves (las
    /// dos primeras) la diferencia es mayor.
    static func expressive(_ level: CGFloat, bar: Int) -> CGFloat {
        let x = min(1, max(0, level))
        return bar <= 1 ? min(1, pow(x, 1.55) * 1.42) : min(1, pow(x, 1.2) * 1.14)
    }

    /// Los graves pasan un poco de las demás
    static func ceiling(bar: Int) -> CGFloat { bar == 0 ? 1.24 : (bar == 1 ? 1.14 : 1) }
    
    private func handlePlayingChange(_ playing: Bool) {
        playStateChangedAt = Date()
        isAnimating = true
        stopToken += 1
        guard !playing else { return }
        // Tras el fundido a pausa, detener el reloj de pantalla (cero CPU mientras está pausado)
        let token = stopToken
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fadeOut + 0.1) {
            if token == stopToken && !isMoving {
                isAnimating = false
            }
        }
    }
    
    private static func smoothstep(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }
    
    private func updateColors() {
        switch appState.visualizerColorStyle {
        case .pureWhite:
            gradientColors = [
                Color.white.opacity(0.95),
                Color.white.opacity(0.65)
            ]
            return
        case .vibrant:
            gradientColors = [
                PlayerMetrics.visualizerTopGradient,
                PlayerMetrics.visualizerBottomGradient
            ]
            return
        case .adaptive:
            break
        }
        
        switch colorMode {
        case .fixedGradient:
            gradientColors = [
                PlayerMetrics.visualizerTopGradient,
                PlayerMetrics.visualizerBottomGradient
            ]
        case .fromArtwork(let image):
            if let image = image {
                let pair = ArtworkGradientCache.colors(for: image)
                gradientColors = [pair.top, pair.bottom]
            } else {
                gradientColors = [
                    PlayerMetrics.visualizerTopGradient,
                    PlayerMetrics.visualizerBottomGradient
                ]
            }
        }
    }
}

// Extensión segura para arrays
private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
