import Combine
import CoreImage
import Metal
import MetalKit
import QuartzCore
import SwiftUI
import UIKit

final class CodaBackgroundTimelineProxy: NSObject {
    weak var owner: CodaBackgroundTimeline?
    @objc func tick(_ link: CADisplayLink) {
        owner?.tick(link)
    }
}

final class CodaBackgroundTimeline: NSObject, ObservableObject {
    private(set) var elapsed: CFTimeInterval = 0
    private var lastTimestamp: CFTimeInterval?
    private var displayLink: CADisplayLink?
    private var linkProxy: CodaBackgroundTimelineProxy?

    func setRunning(_ running: Bool) {
        if running {
            if displayLink == nil {
                let proxy = CodaBackgroundTimelineProxy()
                proxy.owner = self
                linkProxy = proxy
                let link = CADisplayLink(target: proxy, selector: #selector(CodaBackgroundTimelineProxy.tick(_:)))
                link.add(to: .main, forMode: .common)
                displayLink = link
            }
            lastTimestamp = nil
        } else {
            displayLink?.invalidate()
            displayLink = nil
            linkProxy = nil
            lastTimestamp = nil
        }
    }

    fileprivate func tick(_ link: CADisplayLink) {
        if let lastTimestamp {
            let delta = link.timestamp - lastTimestamp
            if delta > 0, delta < 0.2 { elapsed += delta }
        }
        lastTimestamp = link.timestamp
    }

    deinit { displayLink?.invalidate() }
}

enum CodaBackgroundSettings {
    static let maxTextureSide: CGFloat = 320
    static let blurRadius: Double = 14
    static let crossfadeSeconds: Double = 0.8
    static let saturation: Double = 1.6
    static let brightness: Double = 0.73
    static let maxBrightness: Double = 0.7
    static let targetFramesPerSecond: Int = 30
    static let renderScale: CGFloat = 2.0
    static let cacheCapacity: Int = 16
}

enum CodaBackgroundTextureBuilder {
    static func blurredCGImage(from source: CGImage) -> CGImage? {
        let maxSide = Int(CodaBackgroundSettings.maxTextureSide)
        let longSide = max(source.width, source.height)
        let scale = longSide > maxSide ? CGFloat(maxSide) / CGFloat(longSide) : 1
        let width = max(1, Int((CGFloat(source.width) * scale).rounded()))
        let height = max(1, Int((CGFloat(source.height) * scale).rounded()))
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let resized = context.makeImage() else { return nil }

        let input = CIImage(cgImage: resized)
        let blurred = input.clampedToExtent()
            .applyingGaussianBlur(sigma: CodaBackgroundSettings.blurRadius)
            .cropped(to: input.extent)
        let ciContext = CIContext(options: [.useSoftwareRenderer: false])
        return ciContext.createCGImage(blurred, from: input.extent)
    }

    static func makeTexture(from image: CGImage, device: MTLDevice) -> MTLTexture? {
        let loader = MTKTextureLoader(device: device)
        let options: [MTKTextureLoader.Option: Any] = [
            .SRGB: false,
            .generateMipmaps: false,
            .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue)
        ]
        return try? loader.newTexture(cgImage: image, options: options)
    }
}

@MainActor
final class CodaBackgroundTextureCache {
    static let shared = CodaBackgroundTextureCache()

    private var textures: [String: MTLTexture] = [:]
    private var order: [String] = []
    private var inFlight: [String: Task<MTLTexture?, Never>] = [:]

    func texture(for url: URL, fallbackURL: URL?, device: MTLDevice) async -> MTLTexture? {
        let key = url.absoluteString
        if let cached = textures[key] {
            touch(key)
            CodaLog.logger.notice("background texture ready key=\(key, privacy: .public) size=\(cached.width, privacy: .public)x\(cached.height, privacy: .public) cache=hit")
            return cached
        }
        if let pending = inFlight[key] {
            let texture = await pending.value
            if let texture {
                store(texture, forKey: key)
                CodaLog.logger.notice("background texture ready key=\(key, privacy: .public) size=\(texture.width, privacy: .public)x\(texture.height, privacy: .public) cache=shared-hit")
            } else {
                CodaLog.logger.notice("background texture failed key=\(key, privacy: .public) reason=shared-inflight-failed")
            }
            return texture
        }

        CodaLog.logger.notice("background texture prepare start key=\(key, privacy: .public)")
        let task = Task<MTLTexture?, Never> {
            var source = await ArtworkCache.shared.image(for: url,
                                                         pixelSize: Int(CodaBackgroundSettings.maxTextureSide))
            if source == nil, let fallbackURL, fallbackURL != url {
                source = await ArtworkCache.shared.image(for: fallbackURL,
                                                         pixelSize: Int(CodaBackgroundSettings.maxTextureSide))
            }
            guard let source, let cgImage = source.cgImage else { return nil }
            let blurred = await Task.detached(priority: .utility) {
                CodaBackgroundTextureBuilder.blurredCGImage(from: cgImage)
            }.value
            guard let blurred else { return nil }
            return CodaBackgroundTextureBuilder.makeTexture(from: blurred, device: device)
        }
        inFlight[key] = task
        let texture = await task.value
        inFlight[key] = nil
        if let texture {
            store(texture, forKey: key)
            CodaLog.logger.notice("background texture ready key=\(key, privacy: .public) size=\(texture.width, privacy: .public)x\(texture.height, privacy: .public) cache=miss")
        } else {
            CodaLog.logger.notice("background texture failed key=\(key, privacy: .public) reason=download-or-blur")
        }
        return texture
    }

    private func store(_ texture: MTLTexture, forKey key: String) {
        textures[key] = texture
        touch(key)
        while order.count > CodaBackgroundSettings.cacheCapacity {
            let evicted = order.removeFirst()
            textures.removeValue(forKey: evicted)
        }
    }

    private func touch(_ key: String) {
        order.removeAll { $0 == key }
        order.append(key)
    }
}

private struct CodaMetalUniforms {
    var resolution: SIMD4<Float>
    var params: SIMD4<Float>
    var params2: SIMD4<Float>
}

private enum CodaMetalShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct CodaVOut {
        float4 position [[position]];
        float2 uv;
    };

    struct CodaUniforms {
        float4 resolution;
        float4 params;
        float4 params2;
    };

    constant float2 kCodaZero = float2(0.0, 0.0);

    vertex CodaVOut codaVertex(uint vid [[vertex_id]]) {
        float2 positions[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
        float2 p = positions[vid];
        CodaVOut out;
        out.position = float4(p, 0.0, 1.0);
        out.uv = float2(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5);
        return out;
    }

    float2 codaRotate(float2 p, float angle) {
        float c = cos(angle);
        float s = sin(angle);
        return float2(c * p.x - s * p.y, s * p.x + c * p.y);
    }

    float codaFeather(float2 uv, float width) {
        float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
        return smoothstep(0.0, width, edge);
    }

    float3 codaSampleScene(texture2d<float, access::sample> tex, float2 uv, float t, float aspect,
                           float saturation, float brightness, float maxBrightness) {
        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 p = uv - 0.5;
        p.x = p.x * aspect;
        p = codaRotate(p, sin(t * 0.18) * 0.025);
        float2 fold = float2(
            sin(p.y * 4.2 + t * 0.55) + 0.5 * sin((p.x + p.y) * 2.4 - t * 0.37),
            cos(p.x * 3.8 - t * 0.47) + 0.5 * cos((p.x - p.y) * 3.1 + t * 0.29)
        );
        p = p + fold * 0.045;

        float longSide = max(aspect, 1.0);
        float shortSide = min(aspect, 1.0);

        float2 q1 = codaRotate(p, t * 0.045);
        float2 uv1 = q1 / (longSide * 1.16) + 0.5;
        float3 col = tex.sample(s, clamp(uv1, float2(0.001), float2(0.999))).rgb;

        float2 q2 = codaRotate(p, -t * 0.062);
        q2 = q2 + float2(0.08 * sin(t * 0.31 + 0.8), 0.06 * cos(t * 0.27 + 0.2));
        float2 uv2 = q2 / (longSide * 0.94) + 0.5;
        float3 layer2 = tex.sample(s, clamp(uv2, kCodaZero, float2(1.0))).rgb;
        float amount2 = 0.58 * codaFeather(uv2, 0.16);
        col = mix(col, layer2, amount2);

        float2 q3 = codaRotate(p, t * 0.075 + 1.7);
        q3 = q3 + float2(0.07 * cos(t * 0.23 + 0.5), 0.09 * sin(t * 0.29 + 1.4));
        float2 uv3 = q3 / (longSide * 0.78) + 0.5;
        float3 layer3 = tex.sample(s, clamp(uv3, kCodaZero, float2(1.0))).rgb;
        float amount3 = 0.50 * codaFeather(uv3, 0.18);
        col = mix(col, layer3, amount3);

        float2 q4 = codaRotate(
            p - float2(0.035 * sin(t * 0.21), 0.03 * cos(t * 0.19)),
            0.055 * sin(t * 0.17) + 0.06
        );
        q4 = q4 + float2(0.018 * sin(t * 0.24 + 0.4), 0.025 * sin(t * 0.19));
        float2 uv4 = q4 / (shortSide * 0.68) + 0.5;
        float3 centerColor = tex.sample(s, clamp(uv4, kCodaZero, float2(1.0))).rgb;
        float amount4 = 0.88 * codaFeather(uv4, 0.22);
        col = mix(col, centerColor, amount4);

        float luma = dot(col, float3(0.2126, 0.7152, 0.0722));
        col = mix(float3(luma), col, saturation);
        col = col * brightness;
        col = min(col, float3(maxBrightness));

        float bottom = smoothstep(0.28, 1.08, uv.y);
        col = col * mix(1.0, 0.46, bottom);
        float2 v = (uv - 0.5) * float2(aspect, 1.0);
        float vig = 1.0 - smoothstep(0.35, 0.98, length(v) * 0.82);
        col = col * mix(0.48, 1.0, vig);

        return clamp(col, float3(0.0), float3(1.0));
    }

    fragment float4 codaFragment(CodaVOut in [[stage_in]],
                                 texture2d<float, access::sample> currentTex [[texture(0)]],
                                 texture2d<float, access::sample> previousTex [[texture(1)]],
                                 constant CodaUniforms &u [[buffer(0)]]) {
        float t = u.params.x;
        float aspect = u.params.y;
        float mixAmount = u.params.z;
        float hasPrevious = u.params.w;
        float hasCurrent = u.params2.x;
        float saturation = u.params2.y;
        float brightness = u.params2.z;
        float maxBrightness = u.params2.w;
        float3 col;
        if (hasCurrent > 0.5) {
            col = codaSampleScene(currentTex, in.uv, t, aspect, saturation, brightness, maxBrightness);
            if (hasPrevious > 0.5) {
                float3 previousColor = codaSampleScene(previousTex, in.uv, t, aspect,
                                                       saturation, brightness, maxBrightness);
                col = mix(previousColor, col, mixAmount);
            }
        } else {
            float wave = 0.5 + 0.5 * sin((in.uv.x * 2.8 + in.uv.y * 1.7) + t * 0.25);
            col = mix(float3(0.14, 0.07, 0.22), float3(0.42, 0.12, 0.38), wave);
            float stripe = 0.86 + 0.10 * sin(in.uv.y * 3.0 - t * 0.2);
            col = col * stripe;
            col = min(col * brightness, float3(maxBrightness));
            float falloff = smoothstep(0.35, 0.9, length(in.uv - 0.5));
            col = col * mix(1.0, 0.60, falloff);
        }
        float dither = fract(sin(dot(in.position.xy + float2(t * 17.0, t * 9.0),
                                   float2(12.9898, 78.233))) * 43758.5453);
        col = clamp(col + float3((dither - 0.5) / 255.0 * 1.4), float3(0.0), float3(1.0));
        return float4(col, 1.0);
    }
    """
}

final class CodaBackgroundDisplayLinkProxy: NSObject {
    weak var owner: CodaMetalBackgroundView?
    @objc func tick(_ link: CADisplayLink) {
        owner?.displayTick(link)
    }
}

final class CodaMetalBackgroundView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    private let device: MTLDevice?
    private let commandQueue: MTLCommandQueue?
    private let pipeline: MTLRenderPipelineState?
    private let placeholderTexture: MTLTexture?

    private var displayLink: CADisplayLink?
    private var linkProxy: CodaBackgroundDisplayLinkProxy?
    private var accumulatedTime: CFTimeInterval = 0
    var timeline: CodaBackgroundTimeline?
    private var lastTimestamp: CFTimeInterval?
    private var isRunning = false
    private var requestedKey: String?
    private var requestedFallbackKey: String?
    private var loadGeneration = UUID()
    private var loadTask: Task<Void, Never>?
    private var currentTexture: MTLTexture?
    private var currentTextureKey: String?
    private var previousTexture: MTLTexture?
    private var transitionStart: CFTimeInterval?
    private var didLogFirstFrame = false

    override init(frame: CGRect) {
        let metalDevice = MTLCreateSystemDefaultDevice()
        device = metalDevice
        commandQueue = metalDevice?.makeCommandQueue()
        var builtPipeline: MTLRenderPipelineState?
        if let metalDevice {
            do {
                builtPipeline = try CodaMetalBackgroundView.makeRenderPipeline(device: metalDevice)
                CodaLog.logger.notice("metal setup ready device=\(metalDevice.name, privacy: .public)")
            } catch {
                CodaLog.logger.notice("metal setup failed reason=\(String(reflecting: error), privacy: .public)")
            }
        } else {
            CodaLog.logger.notice("metal setup failed reason=no-metal-device")
        }
        pipeline = builtPipeline
        placeholderTexture = CodaMetalBackgroundView.makePlaceholderTexture(device: metalDevice)
        super.init(frame: frame)
        backgroundColor = .black
        setupLayer()
    }

    required init?(coder: NSCoder) {
        let metalDevice = MTLCreateSystemDefaultDevice()
        device = metalDevice
        commandQueue = metalDevice?.makeCommandQueue()
        pipeline = nil
        placeholderTexture = CodaMetalBackgroundView.makePlaceholderTexture(device: metalDevice)
        super.init(coder: coder)
        backgroundColor = .black
        setupLayer()
    }

    deinit {
        displayLink?.invalidate()
        loadTask?.cancel()
    }

    private func setupLayer() {
        metalLayer.device = device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.contentsScale = min(UIScreen.main.scale, CodaBackgroundSettings.renderScale)
        metalLayer.isOpaque = true
        updateDrawableSize()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateDrawableSize()
        renderFrame()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            displayLink?.isPaused = true
            lastTimestamp = nil
        } else if isRunning {
            startDisplayLink()
            renderFrame()
        }
    }

    func setRunning(_ running: Bool) {
        guard running != isRunning else { return }
        isRunning = running
        if running {
            lastTimestamp = nil
            if window != nil { startDisplayLink() }
            displayLink?.isPaused = false
        } else {
            displayLink?.isPaused = true
            lastTimestamp = nil
            renderFrame()
        }
    }

    func setArtwork(url: URL?, fallbackURL: URL?) {
        let key = url?.absoluteString
        let fallbackKey = fallbackURL?.absoluteString
        guard key != requestedKey || fallbackKey != requestedFallbackKey else { return }
        requestedKey = key
        requestedFallbackKey = fallbackKey
        loadTask?.cancel()
        let generation = UUID()
        loadGeneration = generation
        guard let url else {
            CodaLog.logger.notice("background texture failed key=nil reason=no-url")
            renderFrame()
            return
        }
        let metalDevice = device
        loadTask = Task { [weak self] in
            guard let metalDevice else { return }
            let texture = await CodaBackgroundTextureCache.shared.texture(for: url,
                                                                          fallbackURL: fallbackURL,
                                                                          device: metalDevice)
            guard let self, self.loadGeneration == generation, !Task.isCancelled else { return }
            guard let texture else {
                CodaLog.logger.notice("background texture failed key=\(url.absoluteString, privacy: .public) reason=texture-unavailable")
                self.renderFrame()
                return
            }
            self.apply(texture: texture, key: url.absoluteString)
        }
    }

    private func apply(texture: MTLTexture, key: String) {
        let now = CACurrentMediaTime()
        if let currentTexture, currentTextureKey != key {
            previousTexture = currentTexture
            transitionStart = now
        } else if currentTexture == nil {
            previousTexture = nil
            transitionStart = nil
        }
        currentTexture = texture
        currentTextureKey = key
        let crossfade = previousTexture != nil ? "yes" : "no"
        CodaLog.logger.notice("metal texture applied key=\(key, privacy: .public) crossfade=\(crossfade, privacy: .public)")
        renderFrame()
    }

    private func startDisplayLink() {
        if displayLink == nil {
            let proxy = CodaBackgroundDisplayLinkProxy()
            proxy.owner = self
            linkProxy = proxy
            let link = CADisplayLink(target: proxy, selector: #selector(CodaBackgroundDisplayLinkProxy.tick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 24,
                                                             maximum: Float(CodaBackgroundSettings.targetFramesPerSecond),
                                                             preferred: Float(CodaBackgroundSettings.targetFramesPerSecond))
            link.add(to: .main, forMode: .common)
            displayLink = link
            lastTimestamp = nil
        }
        displayLink?.isPaused = !isRunning
    }

    fileprivate func displayTick(_ link: CADisplayLink) {
        guard isRunning else {
            lastTimestamp = nil
            return
        }
        if let timeline {
            accumulatedTime = timeline.elapsed
        } else if let lastTimestamp {
            let delta = link.timestamp - lastTimestamp
            if delta > 0, delta < 0.2 { accumulatedTime += delta }
        }
        lastTimestamp = link.timestamp
        renderFrame()
    }

    private func updateDrawableSize() {
        let scale = min(UIScreen.main.scale, CodaBackgroundSettings.renderScale)
        let size = CGSize(width: max(1, bounds.width * scale), height: max(1, bounds.height * scale))
        if metalLayer.drawableSize != size {
            metalLayer.drawableSize = size
        }
    }

    private func renderFrame() {
        guard bounds.width >= 2, bounds.height >= 2 else { return }
        guard let commandQueue, let pipeline else { return }
        guard let drawable = metalLayer.nextDrawable() else { return }
        let width = Float(drawable.texture.width)
        let height = Float(drawable.texture.height)
        guard width > 0, height > 0 else { return }

        let now = CACurrentMediaTime()
        var mixAmount: Float = 1
        var hasPrevious: Float = 0
        if let transitionStart {
            mixAmount = Float(min(max((now - transitionStart) / CodaBackgroundSettings.crossfadeSeconds, 0), 1))
            hasPrevious = mixAmount < 1 ? 1 : 0
            if mixAmount >= 1 {
                previousTexture = nil
                self.transitionStart = nil
            }
        }
        let animationTime = timeline?.elapsed ?? accumulatedTime
        var uniforms = CodaMetalUniforms(
            resolution: SIMD4<Float>(width, height, 1 / width, 1 / height),
            params: SIMD4<Float>(Float(animationTime), width / height, mixAmount, hasPrevious),
            params2: SIMD4<Float>(currentTexture == nil ? 0 : 1,
                                  Float(CodaBackgroundSettings.saturation),
                                  Float(CodaBackgroundSettings.brightness),
                                  Float(CodaBackgroundSettings.maxBrightness))
        )
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(currentTexture ?? placeholderTexture, index: 0)
        encoder.setFragmentTexture(previousTexture ?? placeholderTexture, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<CodaMetalUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
        if !didLogFirstFrame {
            didLogFirstFrame = true
            CodaLog.logger.notice("metal first frame size=\(width, privacy: .public)x\(height, privacy: .public) animated=\(self.isRunning, privacy: .public)")
        }
    }

    static func makeRenderPipeline(device: MTLDevice) throws -> MTLRenderPipelineState {
        let library = try device.makeLibrary(source: CodaMetalShader.source, options: nil)
        guard let vertex = library.makeFunction(name: "codaVertex"),
              let fragment = library.makeFunction(name: "codaFragment") else {
            throw NSError(domain: "CodaMetal", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "shader functions unavailable"])
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    private static func makePlaceholderTexture(device: MTLDevice?) -> MTLTexture? {
        guard let device else { return nil }
        let size = 64
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: size,
            height: size,
            mipmapped: false
        )
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        var bytes = [UInt8](repeating: 255, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let fx = Double(x) / Double(size - 1)
                let fy = Double(y) / Double(size - 1)
                let red = UInt8(min(255, max(0, (40 + 150 * fx + 20 * fy))))
                let green = UInt8(min(255, max(0, (30 + 35 * fx + 55 * (1 - fy)))))
                let blue = UInt8(min(255, max(0, (70 + 80 * (1 - fx) + 35 * fy))))
                let offset = (y * size + x) * 4
                bytes[offset] = blue
                bytes[offset + 1] = green
                bytes[offset + 2] = red
                bytes[offset + 3] = 255
            }
        }
        bytes.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                texture.replace(
                    region: MTLRegionMake2D(0, 0, size, size),
                    mipmapLevel: 0,
                    withBytes: base,
                    bytesPerRow: size * 4
                )
            }
        }
        return texture
    }
}

struct CodaMetalBackgroundRepresentable: UIViewRepresentable {
    var artworkURL: URL?
    var fallbackURL: URL?
    var isRunning: Bool
    var timeline: CodaBackgroundTimeline? = nil

    func makeUIView(context: Context) -> CodaMetalBackgroundView {
        let view = CodaMetalBackgroundView(frame: .zero)
        view.timeline = timeline
        view.setArtwork(url: artworkURL, fallbackURL: fallbackURL)
        view.setRunning(isRunning)
        return view
    }

    func updateUIView(_ uiView: CodaMetalBackgroundView, context: Context) {
        uiView.timeline = timeline
        uiView.setArtwork(url: artworkURL, fallbackURL: fallbackURL)
        uiView.setRunning(isRunning)
    }
}
