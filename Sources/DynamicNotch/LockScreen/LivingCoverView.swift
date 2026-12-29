import SwiftUI
import MetalKit
import Vision
import CoreImage

/// La portada a lo alto de la pantalla y en movimiento. Las portadas en video de Apple Music son de Apple y no se pueden usar;
/// ésta se hace aquí mismo con la imagen de la canción: se separa a la persona (o el objeto) del fondo y cada uno se mueve a
/// su ritmo, como si hubiera profundidad. Los lados se funden con los colores de la portada.
struct LivingCoverView: NSViewRepresentable {
    let image: NSImage
    let isPlaying: Bool
    /// Centro de la portada, de 0 (izquierda) a 1 (derecha)
    let center: CGFloat

    static let isAvailable = MTLCreateSystemDefaultDevice() != nil

    /// 0 = negro, 1 = blanco, en la franja de arriba al centro (con la portada llenando la pantalla, ahí cae la hora)
    static func brightnessBehindClock(_ image: NSImage) -> Double {
        let side = 20
        var pixels = [UInt8](repeating: 0, count: side * side)
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return 0 }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        // La mitad más clara manda: basta con que unos números caigan sobre algo blanco para que no se lean
        let behind = (1..<5).flatMap { row in (6..<14).map { Int(pixels[row * side + $0]) } }.sorted(by: >).prefix(16)
        return Double(behind.reduce(0, +)) / Double(behind.count) / 255
    }

    func makeCoordinator() -> LivingCoverRenderer { LivingCoverRenderer() }

    func makeNSView(context: Context) -> MTKView {
        let view = PassThroughMetalView(frame: .zero, device: context.coordinator.device)
        view.colorPixelFormat = .bgra8Unorm
        // Se mueve despacio: 30 cuadros bastan y gastan la mitad
        view.preferredFramesPerSecond = 30
        view.layer?.isOpaque = true
        view.delegate = context.coordinator
        context.coordinator.center = Float(center)
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) {
        let renderer = context.coordinator
        renderer.show(image)
        renderer.targetCenter = Float(center)
        renderer.isMoving = isPlaying && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        view.isPaused = false // él mismo se detiene cuando ya nada cambia
    }

    static func dismantleNSView(_ view: MTKView, coordinator: LivingCoverRenderer) {
        view.isPaused = true
        view.delegate = nil
    }
}

/// Los clics y el desplazamiento son de lo que va encima
private final class PassThroughMetalView: MTKView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class LivingCoverRenderer: NSObject, MTKViewDelegate {
    let device = MTLCreateSystemDefaultDevice()
    var targetCenter: Float = 0.5
    var center: Float = 0.5
    var isMoving = true

    /// `back`: la portada sin lo de enfrente; `soft`: sus puros colores, para los lados
    private struct Layers {
        let cover: MTLTexture, back: MTLTexture, soft: MTLTexture, subject: MTLTexture
        var all: [MTLTexture] { [cover, back, soft, subject] }
    }
    private struct Uniforms { var size: SIMD2<Float>; var time: Float; var center: Float; var mix: Float }

    private lazy var queue = device?.makeCommandQueue()
    private var pipeline: MTLRenderPipelineState?
    private var shown: Layers?, previous: Layers?
    private var wanted: NSImage?
    private var mix: Float = 1
    private var time: Float = 0
    private var energy: Float = 1
    private var lastFrame = CACurrentMediaTime()

    private static let work = DispatchQueue(label: "com.luisrandom.DynamicNotch.LivingCover", qos: .userInitiated)
    private static let ciContext = CIContext(options: [.cacheIntermediates: false])
    private static var compiled: MTLRenderPipelineState?

    override init() {
        super.init()
        guard let device else { return }
        Self.work.async { [weak self] in
            if Self.compiled == nil { Self.compiled = Self.makePipeline(device) }
            let pipeline = Self.compiled
            DispatchQueue.main.async { self?.pipeline = pipeline }
        }
    }

    func show(_ image: NSImage) {
        guard image !== wanted, let device else { return }
        wanted = image
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        Self.work.async { [weak self] in
            guard let layers = Self.layers(of: cgImage, device: device) else { return }
            DispatchQueue.main.async {
                guard let self, self.wanted === image else { return }
                self.previous = self.shown
                self.shown = layers
                self.mix = self.previous == nil ? 1 : 0
            }
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime(), delta = Float(min(0.1, now - lastFrame))
        lastFrame = now
        // En pausa se va deteniendo; no se congela de golpe
        energy += ((isMoving ? 1 : 0) - energy) * min(1, delta * 1.8)
        time += delta * energy
        center += (targetCenter - center) * min(1, delta * 6)
        mix = min(1, mix + delta / 0.9)

        guard let pipeline, let shown, view.drawableSize.width > 1, let queue, let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable, let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let old = previous ?? shown
        var uniforms = Uniforms(size: SIMD2(Float(view.drawableSize.width), Float(view.drawableSize.height)), time: time, center: center,
                                mix: mix * mix * (3 - 2 * mix))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        for (index, texture) in (shown.all + old.all).enumerated() {
            encoder.setFragmentTexture(texture, index: index)
        }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()

        if mix >= 1 { previous = nil }
        if energy < 0.01, !isMoving, mix >= 1, abs(targetCenter - center) < 0.0005 { view.isPaused = true }
    }

    // MARK: - Capas de la portada

    private static func layers(of image: CGImage, device: MTLDevice) -> Layers? {
        let side: CGFloat = 1024
        let input = CIImage(cgImage: image)
        guard input.extent.width > 0, input.extent.height > 0 else { return nil }
        // Cuadrada y de un solo tamaño (las de YouTube son anchas: se recorta el centro)
        let scale = side / min(input.extent.width, input.extent.height)
        let scaled = input.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale])
        let crop = CGRect(x: scaled.extent.midX - side / 2, y: scaled.extent.midY - side / 2, width: side, height: side).integral
        let square = scaled.cropped(to: crop).transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        let soft = square.clampedToExtent().applyingGaussianBlur(sigma: 70).cropped(to: bounds)
        let mask = subject(of: square, bounds: bounds)
        let back = mask.map { filled(square, without: $0, soft: soft, bounds: bounds) } ?? square
        guard let cover = texture(square, bounds, device), let backTexture = texture(back, bounds, device),
              let softTexture = texture(soft, bounds, device),
              let subject = texture(mask ?? CIImage(color: .black).cropped(to: bounds), bounds, device) else { return nil }
        return Layers(cover: cover, back: backTexture, soft: softTexture, subject: subject)
    }

    /// El fondo como se vería sin lo de enfrente: los colores de alrededor se extienden hacia el hueco. Con el original
    /// abajo, al moverse asomaba una segunda orilla.
    private static func filled(_ image: CIImage, without subject: CIImage, soft: CIImage, bounds: CGRect) -> CIImage {
        // Un poco más grande que la silueta, para que no quede ni su contorno
        let hole = subject.clampedToExtent().applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: 4])
            .applyingGaussianBlur(sigma: 2).cropped(to: bounds)
        let around = CIImage(color: .clear).cropped(to: bounds).applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: image, kCIInputMaskImageKey: hole])
        var fill = soft
        for sigma in [130.0, 55, 22, 7] {
            // Encimada varias veces: cerca de la orilla manda el color de al lado y no el de la portada completa
            let spread = around.applyingGaussianBlur(sigma: sigma).cropped(to: bounds)
            for _ in 0..<3 { fill = spread.composited(over: fill) }
        }
        return around.composited(over: fill).cropped(to: bounds)
    }

    /// La silueta de lo que está al frente, si hay algo claro (todo se hace en la Mac). nil en portadas planas.
    private static func subject(of image: CIImage, bounds: CGRect) -> CIImage? {
        let handler = VNImageRequestHandler(ciImage: image)
        let request = VNGenerateForegroundInstanceMaskRequest()
        guard (try? handler.perform([request])) != nil, let result = request.results?.first,
              let buffer = try? result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler) else { return nil }
        let mask = CIImage(cvPixelBuffer: buffer)
        let average = mask.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: mask.extent)])
        var pixel = [UInt8](repeating: 0, count: 4)
        ciContext.render(average, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        // Casi nada o casi todo: no hay un "frente" que separar
        guard pixel[0] > 12, pixel[0] < 200 else { return nil }
        // Orilla suave: si no, al moverse se nota recortada
        return mask.clampedToExtent().applyingGaussianBlur(sigma: 3).cropped(to: bounds)
    }

    private static func texture(_ image: CIImage, _ bounds: CGRect, _ device: MTLDevice) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Int(bounds.width), height: Int(bounds.height), mipmapped: false)
        descriptor.usage = [.shaderRead, .shaderWrite, .renderTarget]
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        // Core Image cuenta desde abajo y Metal desde arriba
        let flipped = image.transformed(by: CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -bounds.height))
        ciContext.render(flipped, to: texture, commandBuffer: nil, bounds: bounds, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        return texture
    }

    // MARK: - Dibujo

    private static func makePipeline(_ device: MTLDevice) -> MTLRenderPipelineState? {
        do {
            let library = try device.makeLibrary(source: shader, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "coverVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "coverFragment")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            return try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            DNDLogger.log("LivingCover: no se pudo preparar el dibujo: \(error)")
            return nil
        }
    }

    /// Va como texto porque la compilación por terminal no arma archivos .metal
    static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms { float2 size; float time; float center; float mix; };
    struct Point { float4 position [[position]]; };

    vertex Point coverVertex(uint id [[vertex_id]]) {
        float2 corner = float2(id == 1 ? 3 : -1, id == 2 ? 3 : -1);
        return { float4(corner, 0, 1) };
    }

    static float hash(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }

    static float3 cover(float2 at, float t, texture2d<float> art, texture2d<float> behind, texture2d<float> soft, texture2d<float> subject) {
        constexpr sampler s(filter::linear, address::mirrored_repeat);
        float2 fromMiddle = at - 0.5;
        // El fondo: se acerca y pasea muy despacio, con una ondulación apenas visible
        float2 drift = float2(sin(t * 0.13), cos(t * 0.17)) * 0.012;
        float2 wave = float2(sin(at.y * 7.0 + t * 0.55) + sin(at.y * 3.1 - t * 0.31),
                             cos(at.x * 6.0 - t * 0.47) + sin(at.x * 2.7 + t * 0.23)) * 0.0022;
        float zoom = 1.09 + 0.032 * sin(t * 0.19);
        float2 back = 0.5 + fromMiddle / zoom + drift + wave;
        // Lo de enfrente se mueve menos y crece un poco más, como si estuviera cerca. La diferencia es chica a propósito: con
        // más, junto a la silueta asomaba el relleno borroso del fondo
        float2 front = 0.5 + fromMiddle / (zoom * (1.014 + 0.007 * sin(t * 0.23 + 0.9))) + drift * 0.4 + wave * 0.35
                     + float2(0, 0.0035 * sin(t * 0.8) * (1.0 - at.y));

        float3 color = mix(behind.sample(s, back).rgb, art.sample(s, front).rgb, smoothstep(0.12, 0.88, subject.sample(s, front).r));

        // Una luz que cruza despacio
        float2 lamp = float2(0.5 + 0.55 * sin(t * 0.21), 0.35 + 0.3 * cos(t * 0.16));
        color += color * 0.16 * smoothstep(0.75, 0.0, distance(at, lamp));

        // Hacia los lados se deshace en sus colores
        float side = smoothstep(0.0, 0.30, at.x) * smoothstep(0.0, 0.30, 1.0 - at.x);
        float2 wide = 0.5 + float2(clamp(fromMiddle.x, -0.75, 0.75) * 0.62, fromMiddle.y * 0.8) + drift * 2.0
                    + float2(sin(at.y * 2.0 + t * 0.2), cos(at.x * 1.6 - t * 0.17)) * 0.05;
        float3 far = soft.sample(s, wide).rgb * 0.78;
        return mix(far, color, side);
    }

    fragment float4 coverFragment(Point in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                                  array<texture2d<float>, 4> now [[texture(0)]], array<texture2d<float>, 4> old [[texture(4)]]) {
        // Tan alta como la pantalla
        float2 at = float2((in.position.x - u.center * u.size.x) / u.size.y + 0.5, in.position.y / u.size.y);
        float3 color = cover(at, u.time, now[0], now[1], now[2], now[3]);
        if (u.mix < 1.0) { color = mix(cover(at, u.time, old[0], old[1], old[2], old[3]), color, u.mix); }
        // Grano finísimo: sin él, los degradados se ven a franjas
        color += (hash(in.position.xy + fract(u.time) * 61.0) - 0.5) / 160.0;
        return float4(saturate(color), 1);
    }
    """
}
