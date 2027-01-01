import AppKit
import CoreGraphics
import Metal
import MetalKit
import Observation
import QuartzCore
import StandooCore
import SwiftUI

// MARK: - Runtime-Compiled Metal Shader Library

enum MetalShaderPipelineKey: CaseIterable, Hashable, Sendable {
    case onboarding
    case chromaticRipple
    case atmosphericGradient

    var fragmentFunction: String {
        switch self {
        case .onboarding: return "onboardingPS"
        case .chromaticRipple: return "chromaticRipplePS"
        case .atmosphericGradient: return "atmosphericGradientPS"
        }
    }

    var enableBlending: Bool {
        switch self {
        case .onboarding, .chromaticRipple: return true
        case .atmosphericGradient: return false
        }
    }
}

private struct UncheckedSendableBox<Value>: @unchecked Sendable {
    let value: Value
}

/// Compiles Standoo's embedded MSL shaders once asynchronously off the main thread
/// via `makeLibrary(source:options:)` and caches compiled `MTLRenderPipelineState` objects.
/// Works cleanly under both `swift build` and `./scripts/build_app.sh` with zero `.metallib` build step.
@MainActor
@Observable
final class MetalShaderLibrary {
    static let shared = MetalShaderLibrary()

    @ObservationIgnored let device: MTLDevice?
    @ObservationIgnored let commandQueue: MTLCommandQueue?
    @ObservationIgnored private var library: MTLLibrary?
    @ObservationIgnored private var pipelineCache: [MetalShaderPipelineKey: MTLRenderPipelineState] = [:]
    @ObservationIgnored private var compilationTask: Task<Void, Never>?

    private(set) var isAvailable: Bool = false

    private init() {
        let dev = MTLCreateSystemDefaultDevice()
        self.device = dev
        self.commandQueue = dev?.makeCommandQueue()
        startAsyncCompilationIfNeeded()
    }

    func cachedPipeline(for key: MetalShaderPipelineKey) -> MTLRenderPipelineState? {
        pipelineCache[key]
    }

    private func startAsyncCompilationIfNeeded() {
        guard !isAvailable, compilationTask == nil, let device, commandQueue != nil else {
            return
        }
        let deviceBox = UncheckedSendableBox(value: device)
        let source = Self.mslSource
        compilationTask = Task.detached(priority: .userInitiated) {
            let compiled = Self.compileLibraryAndPipelinesOffMainThread(
                device: deviceBox.value,
                source: source
            )
            await MainActor.run {
                let shared = MetalShaderLibrary.shared
                shared.compilationTask = nil
                guard let compiled else {
                    shared.library = nil
                    shared.pipelineCache = [:]
                    shared.isAvailable = false
                    return
                }
                shared.library = compiled.value.library
                shared.pipelineCache = compiled.value.pipelines
                shared.isAvailable = !compiled.value.pipelines.isEmpty
            }
        }
    }

    private struct CompiledShaderBundle {
        let library: MTLLibrary
        let pipelines: [MetalShaderPipelineKey: MTLRenderPipelineState]
    }

    private nonisolated static func compileLibraryAndPipelinesOffMainThread(
        device: MTLDevice,
        source: String
    ) -> UncheckedSendableBox<CompiledShaderBundle>? {
        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: source, options: nil)
        } catch {
            NSLog(
                "[Standoo MetalShaders] Runtime MSL compile failed, using Canvas fallback: %@",
                error.localizedDescription
            )
            return nil
        }

        guard let vertexFunction = library.makeFunction(name: "standooFullScreenVS") else {
            return nil
        }

        var pipelines: [MetalShaderPipelineKey: MTLRenderPipelineState] = [:]
        for key in MetalShaderPipelineKey.allCases {
            guard let fragmentFunction = library.makeFunction(name: key.fragmentFunction) else {
                continue
            }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vertexFunction
            desc.fragmentFunction = fragmentFunction
            desc.colorAttachments[0].pixelFormat = .rgba16Float
            if key.enableBlending {
                desc.colorAttachments[0].isBlendingEnabled = true
                desc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
                desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
                desc.colorAttachments[0].sourceAlphaBlendFactor = .one
                desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            if let state = try? device.makeRenderPipelineState(descriptor: desc) {
                pipelines[key] = state
            }
        }

        guard !pipelines.isEmpty else {
            return nil
        }
        return UncheckedSendableBox(value: CompiledShaderBundle(library: library, pipelines: pipelines))
    }

    static let mslSource = """
        #include <metal_stdlib>
        using namespace metal;

        struct FullscreenOut {
            float4 position [[position]];
            float2 uv;
        };

        struct OnboardingUniforms {
            float2 resolution;
            float time;
            float paletteMix;
        };

        struct RippleUniforms {
            float2 resolution;
            float progress;
            float cornerRadius;
            float aspectHeight;
            float intensity;
            float pad0;
            float pad1;
        };

        struct AtmosphereUniforms {
            float2 resolution;
            float time;
            int presetIndex;
        };

        // Single fullscreen triangle vertex shader (zero vertex buffer needed).
        vertex FullscreenOut standooFullScreenVS(uint vertexID [[vertex_id]]) {
            FullscreenOut out;
            float2 pos;
            pos.x = (vertexID == 1) ? 3.0 : -1.0;
            pos.y = (vertexID == 2) ? 3.0 : -1.0;
            out.position = float4(pos, 0.0, 1.0);
            out.uv = pos * 0.5 + 0.5;
            return out;
        }

        // Smooth hash & value noise helpers.
        static inline float hash21(float2 p) {
            p = fract(p * float2(123.34, 456.21));
            p += dot(p, p + 45.32);
            return fract(p.x * p.y);
        }

        static inline float noise2D(float2 p) {
            float2 i = floor(p);
            float2 f = fract(p);
            float2 u = f * f * (3.0 - 2.0 * f);
            float a = hash21(i);
            float b = hash21(i + float2(1.0, 0.0));
            float c = hash21(i + float2(0.0, 1.0));
            float d = hash21(i + float2(1.0, 1.0));
            return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
        }

        // LookAway 4-octave non-integer lacunarity FBM: [1.0, 2.02, 4.1006, 8.242206], weights [0.5..0.0625], norm 16/15.
        static inline float fbm4(float2 p) {
            float value = 0.0;
            value += 0.5000 * noise2D(p * 1.0);
            value += 0.2500 * noise2D(p * 2.02);
            value += 0.1250 * noise2D(p * 4.1006);
            value += 0.0625 * noise2D(p * 8.242206);
            return value * 1.066667;
        }

        // 8-bit TPDF anti-banding dither (exact LookAway onboardingPS constants).
        static inline float3 applyTPDFDither(float3 color, float2 fragCoord) {
            float h1 = fract(sin(dot(fragCoord, float2(12.9898, 78.233))) * 43758.54688);
            float h2 = fract(sin(dot(fragCoord, float2(39.346, 11.135))) * 43758.54688);
            return color + (h1 + h2 - 0.5) / 255.0;
        }

        // (a) LookAway onboardingPS: 4-octave FBM domain warp + tanh(2.0 * color) HDR tone map + TPDF dithering.
        fragment float4 onboardingPS(
            FullscreenOut in [[stage_in]],
            constant OnboardingUniforms &u [[buffer(0)]]
        ) {
            float2 res = max(u.resolution, float2(1.0));
            float aspect = res.x / res.y;
            float2 uv = in.uv;
            float2 p = float2((uv.x - 0.5) * aspect, uv.y - 0.5);
            float t = u.time;

            // Blob 1 (lower-right amber) and Blob 2 (upper-left violet) with LookAway drift vectors.
            float2 warp1 = float2(
                fbm4(p * 2.5 + t * float2(0.042, 0.030)) - 0.5,
                fbm4(p * 2.5 + t * float2(-0.036, 0.048) + float2(3.7, 1.9)) - 0.5
            ) * 0.15;

            float2 warp2 = float2(
                fbm4(p * 3.0 + t * float2(-0.048, -0.030) + float2(1.3, 5.2)) - 0.5,
                fbm4(p * 3.0 + t * float2(0.030, -0.042) + float2(4.1, 2.7)) - 0.5
            ) * 0.15;

            float2 c1 = float2(0.5 * aspect, -0.5) + float2(-0.08, 0.12) + warp1;
            float2 c2 = float2(-0.5 * aspect, 0.5) + float2(0.08, -0.10) + warp2;
            float2 c3 = float2(0.08 * sin(t * 0.025), -0.06 * cos(t * 0.021)) + warp1 * 0.65;

            float d1 = length(p - c1);
            float d2 = length(p - c2);
            float d3 = length(p - c3);

            float shimmer1 = 0.7 + 0.32 * fbm4(p * 4.0 + t * float2(0.024, 0.024));
            float shimmer2 = 0.7 + 0.32 * fbm4(p * 4.0 + t * float2(-0.018, -0.018) + float2(6.4, 2.1));

            float blob1 = 0.55 * smoothstep(0.95, 0.0, d1 * 0.85) * shimmer1;
            float blob2 = 0.55 * smoothstep(0.95, 0.0, d2 * 0.85) * shimmer2;
            float blob3 = 0.34 * smoothstep(1.05, 0.0, d3) * (0.78 + 0.22 * fbm4(p * 3.2 - t * float2(0.015, 0.012)));

            // Palette blend: 0 = LookAway warm amber & violet, 1 = Standoo deep teal/mint/indigo aurora.
            float3 col1LA = float3(0.55, 0.42, 0.02);
            float3 col2LA = float3(0.39, 0.09, 0.44);
            float3 col3LA = float3(0.14, 0.28, 0.36);

            float3 col1ST = float3(0.08, 0.48, 0.46);
            float3 col2ST = float3(0.20, 0.26, 0.58);
            float3 col3ST = float3(0.12, 0.58, 0.48);

            float m = saturate(u.paletteMix);
            float3 cAmber = mix(col1LA, col1ST, m);
            float3 cViolet = mix(col2LA, col2ST, m);
            float3 cBridge = mix(col3LA, col3ST, m);

            float3 baseDark = mix(float3(0.025, 0.022, 0.042), float3(0.018, 0.045, 0.072), m);
            float3 accum = baseDark + cAmber * blob1 + cViolet * blob2 + cBridge * blob3;

            float3 mapped = tanh(2.0 * accum);
            mapped = applyTPDFDither(mapped, in.position.xy);
            float alpha = saturate(max(0.28, blob1 + blob2 + blob3 * 0.5));
            return float4(clamp(mapped, 0.0, 1.0), alpha);
        }

        // Signed distance to rounded rectangle / capsule centered at origin.
        static inline float sdRoundBox(float2 p, float2 b, float r) {
            float2 q = abs(p) - b + r;
            return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
        }

        // (b) Display P3 chromatic dispersion ripple shader matching LookAway's 1.4s RGB wave.
        fragment float4 chromaticRipplePS(
            FullscreenOut in [[stage_in]],
            constant RippleUniforms &u [[buffer(0)]]
        ) {
            float prog = saturate(u.progress);
            if (prog <= 0.0 || prog >= 1.0) {
                return float4(0.0);
            }

            // LookAway expansion progress g(t) matching C^1 junction at t=0.18/1.4 (~0.1286).
            float t = prog * 1.4;
            float g;
            if (t < 0.18) {
                float k = t / 0.18;
                g = 0.12 * k * k * k;
            } else {
                float k = saturate((t - 0.18) / 1.22);
                g = 0.12 + 0.88 * (1.0 - pow(1.0 - k, 2.2));
            }

            float2 res = max(u.resolution, float2(1.0));
            float2 centered = (in.uv - 0.5) * res;

            // Inner capsule base half-size inferred cleanly inside the expanded ripple frame.
            float inset = min(res.x, res.y) * 0.18;
            float2 baseHalf = max(float2(6.0), res * 0.5 - inset);
            float baseR = min(u.cornerRadius, min(baseHalf.x, baseHalf.y));

            float dist = sdRoundBox(centered, baseHalf, baseR);
            float2 dir = centered / max(length(centered), 0.001);

            // Directional top-left key light matching LookAway (-0.6, -0.8).
            float lightAlign = saturate(dot(dir, normalize(float2(-0.6, 0.8))));
            float rimAlign = saturate(dot(dir, normalize(float2(0.55, -0.82))));

            // Asymmetric radial wave envelope traveling outward across 55pt.
            float waveRadius = g * max(16.0, min(res.x, res.y) * 0.22);
            float fade = min(1.0, prog / 0.1) * pow(1.0 - prog, 1.6);
            float visibility = (prog > 0.85) ? saturate((1.0 - prog) / 0.15) : 1.0;

            // RGB chromatic dispersion bends: [0.7, 1.0, 1.3].
            const float3 bends = float3(0.7, 1.0, 1.3);
            const float waveWidth = 14.0;
            const float wavePeriod = 26.0;

            float3 dispRGB = float3(0.0);
            for (int i = 0; i < 3; ++i) {
                float offset = (bends[i] - 1.0) * 10.0 * fade;
                float dRel = dist - (waveRadius + offset);
                float uu = dRel / waveWidth;
                float env = exp(-uu * uu) * (uu > 0.0 ? 1.0 : exp(0.6 * uu));
                float carrier = 0.5 + 0.5 * cos(6.2831853 * dRel / wavePeriod);
                float ring = env * carrier * (0.45 + 0.55 * lightAlign + 0.25 * rimAlign);
                dispRGB[i] = ring;
            }

            // Specular sheen highlight layer (plusL additive character, peak 0.3).
            float dCenter = dist - waveRadius;
            float uC = dCenter / (waveWidth * 0.85);
            float sheenEnv = exp(-uC * uC);
            float sheen = sheenEnv * (0.35 + 0.65 * pow(lightAlign, 1.8)) * 0.42;

            float3 color = dispRGB * float3(0.95, 0.90, 1.0) * 0.72 + float3(sheen);
            float alpha = saturate(max(max(color.r, color.g), color.b) * fade * visibility * u.intensity * 1.45);
            color *= fade * visibility * u.intensity;
            return float4(clamp(color, 0.0, 1.0), alpha);
        }

        // (c) GPU-accelerated silky atmospheric gradients for Break Screen (all 6 presets).
        fragment float4 atmosphericGradientPS(
            FullscreenOut in [[stage_in]],
            constant AtmosphereUniforms &u [[buffer(0)]]
        ) {
            float2 res = max(u.resolution, float2(1.0));
            float aspect = res.x / res.y;
            float2 uv = in.uv;
            float2 p = float2((uv.x - 0.5) * aspect, uv.y - 0.5);
            float t = u.time;
            int preset = u.presetIndex;

            float3 col = float3(0.02, 0.04, 0.08);

            if (preset == 0) {
                // Aurora: sweeping northern light curtains over deep arctic night.
                float2 w = float2(
                    fbm4(p * 1.9 + float2(t * 0.045, t * 0.025)) - 0.5,
                    fbm4(p * 2.1 + float2(-t * 0.032, t * 0.038) + 2.3) - 0.5
                );
                float r1 = (p.y - 0.06 - w.x * 0.42 - sin(p.x * 1.8 + t * 0.14) * 0.14) * 3.2;
                float r2 = (p.y + 0.14 - w.y * 0.38 + cos(p.x * 1.4 - t * 0.11) * 0.16) * 2.9;
                float ribbon1 = exp(-r1 * r1);
                float ribbon2 = exp(-r2 * r2);
                float glow = fbm4(p * 2.6 + w * 1.4 + float2(0.0, t * 0.03));

                col = mix(float3(0.015, 0.045, 0.085), float3(0.028, 0.068, 0.125), uv.y);
                col += float3(0.06, 0.54, 0.48) * ribbon1 * (0.55 + 0.45 * glow);
                col += float3(0.16, 0.36, 0.72) * ribbon2 * (0.50 + 0.50 * glow);
                col += float3(0.24, 0.62, 0.46) * smoothstep(0.9, 0.0, length(p - float2(0.18 * sin(t * 0.12), -0.25))) * 0.25;
            } else if (preset == 1) {
                // Vortex: hypnotic slow spiral energy field.
                float r = length(p);
                float ang = atan2(p.y, p.x);
                float swirl = ang + r * 3.8 - t * 0.22;
                float spiral = 0.5 + 0.5 * sin(swirl * 3.0 + fbm4(p * 2.5 + t * 0.04) * 2.2);
                float rings = smoothstep(0.95, 0.08, r) * pow(spiral, 1.5);
                float core = exp(-r * r * 5.2);

                col = mix(float3(0.02, 0.02, 0.06), float3(0.05, 0.03, 0.12), saturate(r));
                col += mix(float3(0.10, 0.52, 0.62), float3(0.32, 0.22, 0.74), uv.x) * rings * 0.46;
                col += float3(0.20, 0.68, 0.72) * core * 0.32;
            } else if (preset == 2) {
                // Nebula: layered cosmic dust clouds in orchid, sapphire, and rose.
                float2 q = float2(
                    fbm4(p * 1.8 + float2(t * 0.022, -t * 0.018)),
                    fbm4(p * 1.8 + float2(-t * 0.019, t * 0.024) + float2(5.2, 1.3))
                );
                float cloud = fbm4(p * 2.2 + 1.6 * q + float2(t * 0.012, -t * 0.01));
                float dust = fbm4(p * 3.5 - 1.2 * q);

                col = float3(0.032, 0.018, 0.072);
                col += float3(0.46, 0.16, 0.56) * smoothstep(0.25, 0.85, cloud) * 0.58;
                col += float3(0.16, 0.32, 0.72) * smoothstep(0.30, 0.90, q.x) * 0.50;
                col += float3(0.68, 0.28, 0.42) * smoothstep(0.42, 0.92, dust * cloud * 1.35) * 0.42;
            } else if (preset == 3) {
                // Galaxy: rotating luminous core with soft deterministic starlight.
                float r = length(p);
                float ang = atan2(p.y, p.x) + r * 2.4 - t * 0.06;
                float arm = pow(0.5 + 0.5 * sin(ang * 2.0 + fbm4(p * 2.4) * 1.6), 2.2);
                float disk = exp(-r * 2.1) * (0.35 + 0.65 * arm);
                float core = exp(-r * r * 9.5);

                col = float3(0.012, 0.018, 0.048);
                col += float3(0.20, 0.30, 0.64) * disk * 0.55;
                col += float3(0.62, 0.72, 0.95) * core * 0.42;

                // Subtle crisp star layer.
                float2 cell = floor(uv * float2(110.0 * aspect, 110.0));
                float2 f = fract(uv * float2(110.0 * aspect, 110.0)) - 0.5;
                float rnd = hash21(cell);
                if (rnd > 0.962) {
                    float twinkle = 0.55 + 0.45 * sin(t * (1.2 + rnd * 2.0) + rnd * 40.0);
                    float star = smoothstep(0.24, 0.02, length(f)) * twinkle;
                    col += float3(0.86, 0.92, 1.0) * star * 0.75;
                }
            } else if (preset == 4) {
                // Ocean Drift: calm pelagic blue with slow caustic light waves.
                float2 w = float2(
                    fbm4(p * 2.1 + float2(t * 0.04, 0.0)),
                    fbm4(p * 2.4 + float2(-t * 0.03, t * 0.025) + 4.1)
                );
                float caustic = pow(saturate(fbm4(p * 3.8 + w * 1.2 + float2(t * 0.025, -t * 0.02))), 2.2);
                float horizon = smoothstep(0.95, 0.0, length(p - float2(0.18 * sin(t * 0.11), 0.32)));

                col = mix(float3(0.012, 0.055, 0.105), float3(0.026, 0.145, 0.210), saturate(uv.y * 0.9));
                col += float3(0.10, 0.48, 0.58) * horizon * 0.48;
                col += float3(0.22, 0.66, 0.72) * caustic * (0.28 + 0.35 * uv.y);
            } else {
                // Warm Dusk: twilight amber horizon drifting into plum night.
                float2 w = float2(
                    fbm4(p * 1.7 + float2(t * 0.025, t * 0.012)) - 0.5,
                    fbm4(p * 2.0 + float2(-t * 0.02, t * 0.018) + 3.0) - 0.5
                );
                float horizon = smoothstep(0.98, 0.0, length(p * float2(0.75, 1.35) - float2(0.08 * sin(t * 0.09), -0.32) + w * 0.2));
                float duskBand = smoothstep(0.85, 0.0, abs(p.y + 0.08 + w.y * 0.25));

                col = mix(float3(0.085, 0.042, 0.088), float3(0.055, 0.042, 0.105), uv.y);
                col += float3(0.68, 0.30, 0.16) * horizon * 0.56;
                col += float3(0.56, 0.20, 0.34) * duskBand * 0.36;
            }

            float3 mapped = tanh(1.75 * col);
            mapped = applyTPDFDither(mapped, in.position.xy);
            return float4(clamp(mapped, 0.0, 1.0), 1.0);
        }
        """
}

// MARK: - Visibility-Pausing MTKView (mirrors LookAway VisibilityPausingMTKView)

final class VisibilityPausingMTKView: MTKView {
    nonisolated(unsafe) private var windowObservers: [NSObjectProtocol] = []

    var shouldAnimate: Bool = true {
        didSet { updatePauseState() }
    }

    deinit {
        for observer in windowObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        removeWindowObservers()
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeWindowObservers()
        if let window {
            installWindowObservers(for: window)
        }
        updatePauseState()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        updatePauseState()
    }

    override func viewDidHide() {
        super.viewDidHide()
        updatePauseState()
    }

    func updatePauseState() {
        let visible: Bool
        if let window {
            visible = MetalViewPausePolicy.isViewVisible(
                hasWindow: true,
                windowIsVisible: window.isVisible,
                windowIsOccluded: !window.occlusionState.contains(.visible),
                windowIsMiniaturized: window.isMiniaturized,
                isHiddenOrHasHiddenAncestor: isHiddenOrHasHiddenAncestor
            )
        } else {
            visible = false
        }
        let active = MetalViewPausePolicy.shouldRenderActiveFrames(
            isVisible: visible,
            shouldAnimate: shouldAnimate
        )
        isPaused = !active
        enableSetNeedsDisplay = !active
        if !active && visible {
            setNeedsDisplay(bounds)
        }
    }

    private func removeWindowObservers() {
        for observer in windowObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        windowObservers.removeAll()
    }

    private func installWindowObservers(for window: NSWindow) {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didChangeOcclusionStateNotification,
            NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification
        ]
        windowObservers = names.map { name in
            center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.updatePauseState()
                }
            }
        }
    }
}

// MARK: - (a) Onboarding Atmospheric Metal View (onboardingPS)

enum OnboardingAtmospherePalette: Sendable {
    case lookAwayWarmViolet
    case standooAurora
    case blended

    var paletteMix: Float {
        switch self {
        case .lookAwayWarmViolet: return 0.0
        case .blended: return 0.48
        case .standooAurora: return 1.0
        }
    }
}

struct OnboardingAtmosphericMetalView: View {
    var palette: OnboardingAtmospherePalette = .blended
    var isAnimating: Bool = true
    private let motionPolicy = MotionPolicy.shared

    var body: some View {
        let effectiveAnimating = isAnimating && !motionPolicy.shouldReduceMotion
        Group {
            if MetalShaderLibrary.shared.isAvailable {
                OnboardingMetalRepresentable(
                    paletteMix: palette.paletteMix,
                    isAnimating: effectiveAnimating
                )
            } else {
                OnboardingCanvasFallbackView(
                    palette: palette,
                    isAnimating: effectiveAnimating
                )
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

extension MetalShaderLibrary {
    @MainActor
    fileprivate func makePausingMTKView(
        fps: Int,
        clearColor: MTLClearColor,
        isOpaque: Bool = true,
        delegate: MTKViewDelegate,
        shouldAnimate: Bool? = nil
    ) -> VisibilityPausingMTKView {
        let view = VisibilityPausingMTKView()
        view.device = device
        view.colorPixelFormat = .rgba16Float
        view.framebufferOnly = true
        view.preferredFramesPerSecond = fps
        view.clearColor = clearColor
        if !isOpaque {
            view.wantsLayer = true
            view.layer?.isOpaque = false
        }
        if let metalLayer = view.layer as? CAMetalLayer {
            if !isOpaque {
                metalLayer.isOpaque = false
            }
            metalLayer.colorspace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        }
        view.delegate = delegate
        if let shouldAnimate {
            view.shouldAnimate = shouldAnimate
        }
        return view
    }

    @MainActor
    @discardableResult
    fileprivate func drawFullScreenTriangle<Uniforms>(
        in view: MTKView,
        pipelineState: MTLRenderPipelineState?,
        uniforms: Uniforms
    ) -> Bool {
        guard let pipelineState,
            let queue = commandQueue,
            let drawable = view.currentDrawable,
            let descriptor = view.currentRenderPassDescriptor,
            let commandBuffer = queue.makeCommandBuffer(),
            let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor)
        else {
            return false
        }

        var localUniforms = uniforms
        encoder.setRenderPipelineState(pipelineState)
        withUnsafeBytes(of: &localUniforms) { rawBuffer in
            if let baseAddress = rawBuffer.baseAddress {
                encoder.setFragmentBytes(baseAddress, length: rawBuffer.count, index: 0)
            }
        }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
        return true
    }
}

private struct OnboardingUniforms {
    var resolution: SIMD2<Float>
    var time: Float
    var paletteMix: Float
}

private struct OnboardingMetalRepresentable: NSViewRepresentable {
    let paletteMix: Float
    let isAnimating: Bool

    func makeCoordinator() -> OnboardingMetalRenderer {
        OnboardingMetalRenderer(paletteMix: paletteMix)
    }

    func makeNSView(context: Context) -> VisibilityPausingMTKView {
        MetalShaderLibrary.shared.makePausingMTKView(
            fps: 60,
            clearColor: MTLClearColorMake(0.02, 0.03, 0.05, 1.0),
            delegate: context.coordinator,
            shouldAnimate: isAnimating
        )
    }

    func updateNSView(_ nsView: VisibilityPausingMTKView, context: Context) {
        context.coordinator.paletteMix = paletteMix
        nsView.shouldAnimate = isAnimating
    }
}

private final class OnboardingMetalRenderer: NSObject, MTKViewDelegate {
    private let pipelineState: MTLRenderPipelineState?
    private let startTime: CFTimeInterval = CACurrentMediaTime()
    var paletteMix: Float

    @MainActor
    init(paletteMix: Float) {
        self.paletteMix = paletteMix
        self.pipelineState = MetalShaderLibrary.shared.cachedPipeline(for: .onboarding)
        super.init()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        // Exact LookAway time scalar: (CACurrentMediaTime() - startTime) * 10.0
        let uniforms = OnboardingUniforms(
            resolution: SIMD2<Float>(Float(max(1, view.bounds.width)), Float(max(1, view.bounds.height))),
            time: Float((CACurrentMediaTime() - startTime) * 10.0),
            paletteMix: paletteMix
        )
        MetalShaderLibrary.shared.drawFullScreenTriangle(
            in: view,
            pipelineState: pipelineState,
            uniforms: uniforms
        )
    }
}

private struct OnboardingCanvasFallbackView: View {
    let palette: OnboardingAtmospherePalette
    let isAnimating: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: isAnimating ? 1.0 / 30.0 : 60.0, paused: !isAnimating)) { timeline in
            let t = isAnimating ? timeline.date.timeIntervalSinceReferenceDate : 0
            Canvas { context, size in
                let rect = CGRect(origin: .zero, size: size)
                context.fill(Path(rect), with: .color(Color(red: 0.03, green: 0.04, blue: 0.07)))
                let maxDim = max(size.width, size.height)

                let c1: Color =
                    palette == .lookAwayWarmViolet
                    ? Color(red: 0.55, green: 0.42, blue: 0.04)
                    : Color(red: 0.14, green: 0.68, blue: 0.62)
                let c2: Color =
                    palette == .standooAurora
                    ? Color(red: 0.24, green: 0.36, blue: 0.80)
                    : Color(red: 0.48, green: 0.16, blue: 0.54)

                let p1 = CGPoint(x: size.width * (0.82 + 0.08 * sin(t * 0.25)), y: size.height * (0.78 + 0.08 * cos(t * 0.21)))
                let p2 = CGPoint(x: size.width * (0.18 + 0.08 * cos(t * 0.22)), y: size.height * (0.22 + 0.08 * sin(t * 0.19)))

                context.fill(
                    Path(ellipseIn: CGRect(x: p1.x - maxDim * 0.55, y: p1.y - maxDim * 0.55, width: maxDim * 1.1, height: maxDim * 1.1)),
                    with: .radialGradient(Gradient(colors: [c1.opacity(0.45), .clear]), center: p1, startRadius: 0, endRadius: maxDim * 0.55)
                )
                context.fill(
                    Path(ellipseIn: CGRect(x: p2.x - maxDim * 0.55, y: p2.y - maxDim * 0.55, width: maxDim * 1.1, height: maxDim * 1.1)),
                    with: .radialGradient(Gradient(colors: [c2.opacity(0.45), .clear]), center: p2, startRadius: 0, endRadius: maxDim * 0.55)
                )
            }
        }
    }
}

// MARK: - (b) Display P3 Chromatic Dispersion Ripple View (1.4s RGB Dispersion)

struct ChromaticRippleView: View {
    var trigger: Int
    var cornerRadius: CGFloat = 30
    var delay: Double = MotionTokens.rippleTriggerDelay
    var duration: Double = MotionTokens.rippleDuration
    var intensity: Double = 1.0
    private let motionPolicy = MotionPolicy.shared

    var body: some View {
        Group {
            if motionPolicy.shouldReduceMotion || trigger <= 0 {
                Color.clear
            } else if MetalShaderLibrary.shared.isAvailable {
                ChromaticRippleMetalRepresentable(
                    trigger: trigger,
                    cornerRadius: cornerRadius,
                    delay: delay,
                    duration: duration,
                    intensity: intensity
                )
            } else {
                ChromaticRippleCanvasFallback(
                    trigger: trigger,
                    cornerRadius: cornerRadius,
                    delay: delay,
                    duration: duration,
                    intensity: intensity
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct RippleUniforms {
    var resolution: SIMD2<Float>
    var progress: Float
    var cornerRadius: Float
    var aspectHeight: Float
    var intensity: Float
    var pad0: Float
    var pad1: Float
}

private struct ChromaticRippleMetalRepresentable: NSViewRepresentable {
    let trigger: Int
    let cornerRadius: CGFloat
    let delay: Double
    let duration: Double
    let intensity: Double

    func makeCoordinator() -> ChromaticRippleRenderer {
        ChromaticRippleRenderer(cornerRadius: cornerRadius, delay: delay, duration: duration, intensity: intensity)
    }

    func makeNSView(context: Context) -> VisibilityPausingMTKView {
        let view = MetalShaderLibrary.shared.makePausingMTKView(
            fps: 60,
            clearColor: MTLClearColorMake(0, 0, 0, 0),
            isOpaque: false,
            delegate: context.coordinator
        )
        context.coordinator.fire(trigger: trigger, in: view)
        return view
    }

    func updateNSView(_ nsView: VisibilityPausingMTKView, context: Context) {
        let coord = context.coordinator
        coord.cornerRadius = cornerRadius
        coord.delay = delay
        coord.duration = duration
        coord.intensity = intensity
        if coord.lastTrigger != trigger {
            coord.fire(trigger: trigger, in: nsView)
        }
    }
}

private final class ChromaticRippleRenderer: NSObject, MTKViewDelegate {
    private let pipelineState: MTLRenderPipelineState?
    var cornerRadius: CGFloat
    var delay: Double
    var duration: Double
    var intensity: Double
    var lastTrigger: Int = 0
    private var rippleStartTime: CFTimeInterval?

    @MainActor
    init(cornerRadius: CGFloat, delay: Double, duration: Double, intensity: Double) {
        self.cornerRadius = cornerRadius
        self.delay = delay
        self.duration = duration
        self.intensity = intensity
        self.pipelineState = MetalShaderLibrary.shared.cachedPipeline(for: .chromaticRipple)
        super.init()
    }

    func fire(trigger: Int, in view: VisibilityPausingMTKView) {
        lastTrigger = trigger
        rippleStartTime = CACurrentMediaTime() + delay
        view.shouldAnimate = true
        view.setNeedsDisplay(view.bounds)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let rawProgress: Double
        if let start = rippleStartTime {
            rawProgress = (now - start) / max(0.05, duration)
        } else {
            rawProgress = 1.0
        }

        let clampedProgress = Float(max(0.0, min(1.0, rawProgress)))
        let uniforms = RippleUniforms(
            resolution: SIMD2<Float>(Float(max(1, view.bounds.width)), Float(max(1, view.bounds.height))),
            progress: rawProgress < 0 ? 0.0 : clampedProgress,
            cornerRadius: Float(cornerRadius),
            aspectHeight: Float(max(1, view.bounds.height)),
            intensity: Float(intensity),
            pad0: 0,
            pad1: 0
        )

        let encoded = MetalShaderLibrary.shared.drawFullScreenTriangle(
            in: view,
            pipelineState: pipelineState,
            uniforms: uniforms
        )
        if encoded && rawProgress >= 1.0, let pausingView = view as? VisibilityPausingMTKView {
            DispatchQueue.main.async {
                pausingView.shouldAnimate = false
            }
        }
    }
}

private struct ChromaticRippleCanvasFallback: View {
    let trigger: Int
    let cornerRadius: CGFloat
    let delay: Double
    let duration: Double
    let intensity: Double

    @State private var progress: Double = 0
    @State private var visible: Bool = false

    var body: some View {
        ZStack {
            if visible {
                let fade = min(1.0, progress / 0.1) * pow(max(0.0, 1.0 - progress), 1.6) * intensity
                let expandR = CGFloat(progress * 44.0)
                let bends: [(Double, Color)] = [
                    (0.7, Color(red: 1.0, green: 0.25, blue: 0.35)),
                    (1.0, Color(red: 0.35, green: 1.0, blue: 0.72)),
                    (1.3, Color(red: 0.35, green: 0.55, blue: 1.0))
                ]
                ForEach(0..<3, id: \.self) { idx in
                    let bend = bends[idx].0
                    let color = bends[idx].1
                    let delta = expandR * CGFloat(bend)
                    RoundedRectangle(cornerRadius: cornerRadius + delta * 0.6, style: .continuous)
                        .stroke(color.opacity(0.45 * fade), lineWidth: 2.2)
                        .padding(-delta)
                        .blendMode(.plusLighter)
                }
            }
        }
        .onChange(of: trigger) { _, _ in
            runPulse()
        }
        .onAppear {
            if trigger > 0 {
                runPulse()
            }
        }
    }

    private func runPulse() {
        visible = false
        progress = 0
        Task { @MainActor in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            visible = true
            withAnimation(.timingCurve(0.22, 0.85, 0.36, 1.0, duration: duration)) {
                progress = 1.0
            }
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            visible = false
        }
    }
}

// MARK: - (c) GPU-Accelerated Atmospheric Gradient Metal View for Break Screen

struct AtmosphericGradientMetalView: View {
    let preset: AnimatedBackgroundPreset
    var isAnimating: Bool = true
    private let motionPolicy = MotionPolicy.shared

    var body: some View {
        let active = isAnimating && !motionPolicy.shouldReduceMotion
        if MetalShaderLibrary.shared.isAvailable {
            AtmosphericMetalRepresentable(
                presetIndex: Self.presetIndex(for: preset),
                isAnimating: active
            )
            .ignoresSafeArea()
            .accessibilityHidden(true)
        } else {
            EmptyView()
        }
    }

    static func presetIndex(for preset: AnimatedBackgroundPreset) -> Int32 {
        switch preset {
        case .aurora: return 0
        case .vortex: return 1
        case .nebula: return 2
        case .galaxy: return 3
        case .oceanDrift: return 4
        case .warmDusk: return 5
        }
    }
}

private struct AtmosphereUniforms {
    var resolution: SIMD2<Float>
    var time: Float
    var presetIndex: Int32
}

private struct AtmosphericMetalRepresentable: NSViewRepresentable {
    let presetIndex: Int32
    let isAnimating: Bool

    func makeCoordinator() -> AtmosphericMetalRenderer {
        AtmosphericMetalRenderer(presetIndex: presetIndex)
    }

    func makeNSView(context: Context) -> VisibilityPausingMTKView {
        MetalShaderLibrary.shared.makePausingMTKView(
            fps: 30,
            clearColor: MTLClearColorMake(0.02, 0.04, 0.08, 1.0),
            delegate: context.coordinator,
            shouldAnimate: isAnimating
        )
    }

    func updateNSView(_ nsView: VisibilityPausingMTKView, context: Context) {
        let changed = context.coordinator.presetIndex != presetIndex
        context.coordinator.presetIndex = presetIndex
        nsView.shouldAnimate = isAnimating
        if changed {
            nsView.setNeedsDisplay(nsView.bounds)
        }
    }
}

private final class AtmosphericMetalRenderer: NSObject, MTKViewDelegate {
    private let pipelineState: MTLRenderPipelineState?
    private let startTime: CFTimeInterval = CACurrentMediaTime()
    var presetIndex: Int32

    @MainActor
    init(presetIndex: Int32) {
        self.presetIndex = presetIndex
        self.pipelineState = MetalShaderLibrary.shared.cachedPipeline(for: .atmosphericGradient)
        super.init()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let uniforms = AtmosphereUniforms(
            resolution: SIMD2<Float>(Float(max(1, view.bounds.width)), Float(max(1, view.bounds.height))),
            time: Float(CACurrentMediaTime() - startTime),
            presetIndex: presetIndex
        )
        MetalShaderLibrary.shared.drawFullScreenTriangle(
            in: view,
            pipelineState: pipelineState,
            uniforms: uniforms
        )
    }
}
