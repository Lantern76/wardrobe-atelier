import SwiftUI
import AppKit
import Metal
import CoreGraphics
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Metal Runtime & Headless Capability Probe

public enum AtelierMetalRuntime {
    public static let sharedDevice: MTLDevice? = MTLCreateSystemDefaultDevice()

    /// Safely detects both a hardware/paravirtualized Metal device and compiled stitchable shader symbols,
    /// ensuring headless CI / VM test runners gracefully fall back without shader-binding traps.
    public static let supportsStitchableShaders: Bool = {
        guard let device = sharedDevice,
              let defaultLibrary = device.makeDefaultLibrary() else {
            return false
        }
        return defaultLibrary.makeFunction(name: "pebbleGrainCalfskin") != nil
    }()
}

// MARK: - Layout-Neutral Swatch Geometry Preference

private struct MaterialSwatchSizeKey: PreferenceKey {
    static var defaultValue: CGSize = CGSize(width: 120, height: 120)
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let candidate = nextValue()
        if candidate.width > 1 && candidate.height > 1 {
            value = candidate
        }
    }
}

// MARK: - Physically-Based Material Swatch ViewModifier (120fps Cursor Light Tracking)

private struct AtelierMaterialSwatchModifier: ViewModifier {
    let fabricType: FabricType
    let sheen: Float
    let roughness: Float
    let lightOffset: CGSize

    @State private var measuredSize: CGSize = CGSize(width: 120, height: 120)
    @State private var hoverLightVector: CGPoint = CGPoint(x: -0.36, y: -0.48)
    @State private var isPointerInside: Bool = false

    private var effectiveLightVector: SIMD2<Float> {
        let offsetNormX = Float(max(min(lightOffset.width / 180.0, 0.65), -0.65))
        let offsetNormY = Float(max(min(lightOffset.height / 180.0, 0.65), -0.65))
        let lx = max(min(Float(hoverLightVector.x) + offsetNormX, 1.15), -1.15)
        let ly = max(min(Float(hoverLightVector.y) + offsetNormY, 1.15), -1.15)
        return SIMD2<Float>(lx, ly)
    }

    private var calibratedRoughness: Float {
        let base = min(max(roughness, 0.05), 0.98)
        switch fabricType {
        case .shellCordovan:
            return min(base * 0.55, 0.24)
        case .boxCalf:
            return min(base * 0.72, 0.36)
        case .silk:
            return min(base * 0.65, 0.32)
        case .suede, .woolFlannel, .cashmereKnit:
            return max(base, 0.52)
        default:
            return base
        }
    }

    private var calibratedSheen: Float {
        let base = min(max(sheen, 0.0), 1.0)
        switch fabricType {
        case .shellCordovan:
            return max(base, 0.82)
        case .boxCalf, .silk:
            return max(base, 0.64)
        case .worstedWool, .waxedCotton:
            return max(base, 0.42)
        default:
            return base
        }
    }

    private var resolvedShader: Shader {
        let w = Float(max(measuredSize.width, 12.0))
        let h = Float(max(measuredSize.height, 12.0))
        let lv = effectiveLightVector
        let r = calibratedRoughness
        let s = calibratedSheen

        switch fabricType {
        case .pebbleGrainCalf, .boxCalf, .shellCordovan, .waxedCotton:
            return ShaderLibrary.pebbleGrainCalfskin(
                .float2(w, h),
                .float2(lv.x, lv.y),
                .float(r),
                .float(s)
            )
        case .suede, .woolFlannel, .cashmereKnit:
            return ShaderLibrary.suedeAndFlannelNap(
                .float2(w, h),
                .float2(lv.x, lv.y),
                .float(r),
                .float(s)
            )
        case .worstedWool, .selvedgeOxford, .twillChino, .silk, .linen, .denim, .custom:
            return ShaderLibrary.anisotropicTwillSheen(
                .float2(w, h),
                .float2(lv.x, lv.y),
                .float(r),
                .float(s)
            )
        }
    }

    func body(content: Content) -> some View {
        let useMetal = AtelierMetalRuntime.supportsStitchableShaders

        content
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .preference(key: MaterialSwatchSizeKey.self, value: proxy.size)
                }
            )
            .onPreferenceChange(MaterialSwatchSizeKey.self) { newSize in
                if abs(newSize.width - measuredSize.width) > 0.5 || abs(newSize.height - measuredSize.height) > 0.5 {
                    measuredSize = newSize
                }
            }
            .colorEffect(resolvedShader, isEnabled: useMetal)
            .overlay {
                if !useMetal {
                    headlessFallbackSheenOverlay
                        .allowsHitTesting(false)
                }
            }
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let location):
                    let w = max(measuredSize.width, 1.0)
                    let h = max(measuredSize.height, 1.0)
                    let nx = ((location.x / w) * 2.0 - 1.0)
                    let ny = ((location.y / h) * 2.0 - 1.0)
                    isPointerInside = true
                    hoverLightVector = CGPoint(
                        x: max(min(nx, 1.0), -1.0),
                        y: max(min(ny, 1.0), -1.0)
                    )
                case .ended:
                    isPointerInside = false
                    withAnimation(.interactiveSpring(response: 0.34, dampingFraction: 0.84)) {
                        hoverLightVector = CGPoint(x: -0.36, y: -0.48)
                    }
                }
            }
    }

    private var headlessFallbackSheenOverlay: some View {
        let lv = effectiveLightVector
        let center = UnitPoint(
            x: Double(0.5 + lv.x * 0.35),
            y: Double(0.5 + lv.y * 0.35)
        )
        return RadialGradient(
            colors: [
                Color.white.opacity(Double(calibratedSheen) * (isPointerInside ? 0.22 : 0.12)),
                Color.clear
            ],
            center: center,
            startRadius: 2,
            endRadius: max(measuredSize.width, measuredSize.height) * 0.75
        )
        .blendMode(.plusLighter)
    }
}

public extension View {
    /// Applies physically-based 120fps Metal textile/leather micro-surface shading (`pebbleGrainCalfskin`,
    /// `suedeAndFlannelNap`, or `anisotropicTwillSheen`) driven by continuous cursor light-vector tracking.
    func atelierMaterialSwatch(
        fabricType: FabricType,
        sheen: Float,
        roughness: Float,
        lightOffset: CGSize = .zero
    ) -> some View {
        modifier(
            AtelierMaterialSwatchModifier(
                fabricType: fabricType,
                sheen: sheen,
                roughness: roughness,
                lightOffset: lightOffset
            )
        )
    }

    /// Applies the stitchable CIELAB ΔE2000 thermal patina overlay shader against a summary reference color.
    func atelierPatinaDeltaE2000ShaderOverlay(
        referenceColor: Color,
        intensity: Float = 0.85,
        isEnabled: Bool = true
    ) -> some View {
        let active = isEnabled && AtelierMetalRuntime.supportsStitchableShaders
        return self.colorEffect(
            ShaderLibrary.patinaDeltaE2000Overlay(
                .color(referenceColor),
                .float(min(max(intensity, 0.0), 1.0))
            ),
            isEnabled: active
        )
    }

    /// Applies the stitchable Honed Carrara (Light) / Pietra Grey (Dark) mineral stone plinth shader.
    func atelierHonedMarblePlinth(
        isDark: Bool,
        veinSubtlety: Float = 0.85,
        isEnabled: Bool = true
    ) -> some View {
        modifier(
            AtelierHonedMarblePlinthModifier(
                isDark: isDark,
                veinSubtlety: veinSubtlety,
                isEnabled: isEnabled
            )
        )
    }

    /// Applies anisotropic brushed 24k Champagne / Dore Gold metallic sheen to seals and brass hardware.
    func atelierBrushedGoldSheen(
        lightOffset: CGSize = .zero,
        isEnabled: Bool = true
    ) -> some View {
        modifier(
            AtelierBrushedGoldModifier(
                lightOffset: lightOffset,
                isEnabled: isEnabled
            )
        )
    }

    /// Applies cached Z-axis optical depth pushback (blur + atmospheric stone haze) for Spatial Dossier layers.
    func atelierSpatialDepthPushback(
        depth: Double,
        isDark: Bool
    ) -> some View {
        modifier(
            AtelierSpatialDepthPushbackModifier(
                depth: depth,
                isDark: isDark
            )
        )
    }
}

private struct AtelierHonedMarblePlinthModifier: ViewModifier {
    let isDark: Bool
    let veinSubtlety: Float
    let isEnabled: Bool
    @State private var measuredSize: CGSize = CGSize(width: 320, height: 380)

    func body(content: Content) -> some View {
        let active = isEnabled && AtelierMetalRuntime.supportsStitchableShaders && AtelierMetalRuntime.supportsMarbleShaders
        content
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: MaterialSwatchSizeKey.self, value: proxy.size)
                }
            )
            .onPreferenceChange(MaterialSwatchSizeKey.self) { sz in
                if abs(sz.width - measuredSize.width) > 1 || abs(sz.height - measuredSize.height) > 1 {
                    measuredSize = sz
                }
            }
            .colorEffect(
                ShaderLibrary.honedMarblePlinth(
                    .float2(Float(max(measuredSize.width, 32)), Float(max(measuredSize.height, 32))),
                    .float(isDark ? 1.0 : 0.0),
                    .float(min(max(veinSubtlety, 0.0), 1.0))
                ),
                isEnabled: active
            )
    }
}

private struct AtelierBrushedGoldModifier: ViewModifier {
    let lightOffset: CGSize
    let isEnabled: Bool
    @State private var measuredSize: CGSize = CGSize(width: 180, height: 64)
    @State private var hoverLight: CGPoint = CGPoint(x: -0.28, y: -0.35)

    func body(content: Content) -> some View {
        let active = isEnabled && AtelierMetalRuntime.supportsStitchableShaders && AtelierMetalRuntime.supportsMarbleShaders
        let lx = Float(hoverLight.x) + Float(max(min(lightOffset.width / 200.0, 0.5), -0.5))
        let ly = Float(hoverLight.y) + Float(max(min(lightOffset.height / 200.0, 0.5), -0.5))
        content
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: MaterialSwatchSizeKey.self, value: proxy.size)
                }
            )
            .onPreferenceChange(MaterialSwatchSizeKey.self) { sz in
                if abs(sz.width - measuredSize.width) > 1 || abs(sz.height - measuredSize.height) > 1 {
                    measuredSize = sz
                }
            }
            .colorEffect(
                ShaderLibrary.brushedChampagneGold(
                    .float2(Float(max(measuredSize.width, 16)), Float(max(measuredSize.height, 16))),
                    .float2(lx, ly)
                ),
                isEnabled: active
            )
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let pt):
                    let w = max(measuredSize.width, 1.0)
                    let h = max(measuredSize.height, 1.0)
                    hoverLight = CGPoint(
                        x: max(min((pt.x / w) * 2.0 - 1.0, 1.0), -1.0),
                        y: max(min((pt.y / h) * 2.0 - 1.0, 1.0), -1.0)
                    )
                case .ended:
                    withAnimation(.easeOut(duration: 0.25)) {
                        hoverLight = CGPoint(x: -0.28, y: -0.35)
                    }
                }
            }
    }
}

private struct AtelierSpatialDepthPushbackModifier: ViewModifier {
    let depth: Double
    let isDark: Bool
    @State private var measuredSize: CGSize = CGSize(width: 640, height: 640)

    func body(content: Content) -> some View {
        let clamped = min(max(depth, 0.0), 1.0)
        let active = clamped > 0.01 && AtelierMetalRuntime.supportsStitchableShaders && AtelierMetalRuntime.supportsMarbleShaders
        content
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: MaterialSwatchSizeKey.self, value: proxy.size)
                }
            )
            .onPreferenceChange(MaterialSwatchSizeKey.self) { sz in
                if abs(sz.width - measuredSize.width) > 2 || abs(sz.height - measuredSize.height) > 2 {
                    measuredSize = sz
                }
            }
            .scaleEffect(1.0 - clamped * 0.085)
            .blur(radius: clamped * 9.0, opaque: false)
            .colorEffect(
                ShaderLibrary.dossierDepthAtmosphere(
                    .float2(Float(max(measuredSize.width, 64)), Float(max(measuredSize.height, 64))),
                    .float(Float(clamped)),
                    .float(isDark ? 1.0 : 0.0)
                ),
                isEnabled: active
            )
            .opacity(1.0 - clamped * 0.34)
    }
}

public extension AtelierMetalRuntime {
    static let supportsMarbleShaders: Bool = {
        guard let device = sharedDevice,
              let defaultLibrary = device.makeDefaultLibrary() else {
            return false
        }
        return defaultLibrary.makeFunction(name: "honedMarblePlinth") != nil
    }()
}

// MARK: - Ambient Cedar-Rest Halo Countdown Badge (36h–48h Shoe-Tree & Wool Recovery Window)

public struct CedarRestHaloBadge: View {
    @Environment(\.atelierPalette) private var palette

    public let cedarRestUntilMs: Int64?
    public let nowMs: Int64
    public let compact: Bool

    private let mountDate: Date = Date()

    public init(
        cedarRestUntilMs: Int64?,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        compact: Bool = false
    ) {
        self.cedarRestUntilMs = cedarRestUntilMs
        self.nowMs = nowMs
        self.compact = compact
    }

    public var isActive: Bool {
        guard let until = cedarRestUntilMs else { return false }
        return until > nowMs
    }

    public static func progress(remainingMs: Int64) -> Double {
        guard remainingMs > 0 else { return 0.0 }
        let thirtySixHoursMs = 36.0 * 3_600_000.0
        let fortyEightHoursMs = 48.0 * 3_600_000.0
        let windowMs = Double(remainingMs) > thirtySixHoursMs ? fortyEightHoursMs : thirtySixHoursMs
        return min(max(Double(remainingMs) / windowMs, 0.04), 1.0)
    }

    public static func remainingHours(remainingMs: Int64) -> Int {
        guard remainingMs > 0 else { return 0 }
        return max(1, Int((Double(remainingMs) / 3_600_000.0).rounded(.up)))
    }

    public var body: some View {
        TimelineView(.periodic(from: mountDate, by: 60.0)) { context in
            let elapsedMs = Int64(max(0.0, context.date.timeIntervalSince(mountDate)) * 1000.0)
            let effectiveNowMs = nowMs + elapsedMs

            if let untilMs = cedarRestUntilMs, untilMs > effectiveNowMs {
                let remainingMs = untilMs - effectiveNowMs
                let ringProgress = Self.progress(remainingMs: remainingMs)
                let hours = Self.remainingHours(remainingMs: remainingMs)
                activeHaloContent(progress: ringProgress, hoursRemaining: hours)
            }
        }
    }

    @ViewBuilder
    private func activeHaloContent(progress: Double, hoursRemaining: Int) -> some View {
        let cedarWarmAmber = OklchColorEngine.displayP3Color(
            l: palette.isDark ? 0.75 : 0.56,
            c: 0.135,
            hDegrees: 64
        )
        let cedarBrightGold = OklchColorEngine.displayP3Color(
            l: palette.isDark ? 0.86 : 0.68,
            c: 0.145,
            hDegrees: 78
        )
        let ringDiameter: CGFloat = compact ? 15 : 20
        let strokeWidth: CGFloat = compact ? 2.0 : 2.5

        HStack(spacing: compact ? 6 : 8) {
            ZStack {
                // Ambient Cedar Halo Bloom
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                cedarBrightGold.opacity(palette.isDark ? 0.34 : 0.24),
                                cedarWarmAmber.opacity(0.0)
                            ],
                            center: .center,
                            startRadius: 1,
                            endRadius: ringDiameter * 0.9
                        )
                    )
                    .frame(width: ringDiameter + 6, height: ringDiameter + 6)

                // Track Ring
                Circle()
                    .stroke(cedarWarmAmber.opacity(0.22), lineWidth: strokeWidth)
                    .frame(width: ringDiameter, height: ringDiameter)

                // Countdown Arc (0.0 ... 1.0)
                Circle()
                    .trim(from: 0.0, to: CGFloat(progress))
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [cedarWarmAmber, cedarBrightGold, cedarWarmAmber]),
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: ringDiameter, height: ringDiameter)

                Image(systemName: "leaf.fill")
                    .font(.system(size: compact ? 6.5 : 8.5, weight: .bold))
                    .foregroundStyle(cedarWarmAmber)
            }

            Text("\(hoursRemaining)h cedar rest")
                .font(AtelierTypography.monoSmall)
                .foregroundStyle(palette.isDark ? cedarBrightGold : palette.inkPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, compact ? 8 : 11)
        .padding(.vertical, compact ? 4 : 6)
        .background(
            Capsule(style: .continuous)
                .fill(cedarWarmAmber.opacity(palette.isDark ? 0.16 : 0.11))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(cedarWarmAmber.opacity(0.36), lineWidth: 0.9)
        )
        .shadow(color: cedarWarmAmber.opacity(palette.isDark ? 0.25 : 0.12), radius: compact ? 4 : 7, x: 0, y: 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(hoursRemaining) hours of cedar rest remaining")
    }
}

// MARK: - Pixel-Pair CIELAB ΔE2000 Perceptual Patina Heatmap Renderer

public struct PatinaDeltaEResult: @unchecked Sendable {
    public let heatmapCGImage: CGImage
    public let meanDeltaE: Float
    public let peakDeltaE: Float
    public let p95DeltaE: Float
    public let burnishedFraction: Float
    public let evaluatedPixelCount: Int

    public init(
        heatmapCGImage: CGImage,
        meanDeltaE: Float,
        peakDeltaE: Float,
        p95DeltaE: Float,
        burnishedFraction: Float,
        evaluatedPixelCount: Int
    ) {
        self.heatmapCGImage = heatmapCGImage
        self.meanDeltaE = meanDeltaE
        self.peakDeltaE = peakDeltaE
        self.p95DeltaE = p95DeltaE
        self.burnishedFraction = burnishedFraction
        self.evaluatedPixelCount = evaluatedPixelCount
    }

    public var heatmapNSImage: NSImage {
        NSImage(
            cgImage: heatmapCGImage,
            size: NSSize(width: heatmapCGImage.width, height: heatmapCGImage.height)
        )
    }

    public var patinaCharacterization: String {
        if meanDeltaE < 1.5 {
            return "Mint / Unchanged Grain"
        } else if meanDeltaE < 4.5 {
            return "Subtle Break-In & Creasing"
        } else if meanDeltaE < 10.0 {
            return "Rich Honey Burnish"
        } else {
            return "Deep High-Contrast Patina"
        }
    }
}

/// Computes pixel-accurate Sharma-Wu-Dalal (2005) CIELAB ΔE2000 (kL = kC = kH = 1, full G, T, and RT rotation term)
/// between two aligned garment photographs and maps differences onto a museum archival thermal ramp.
public enum PatinaDeltaERenderer {
    private static let srgbLinearLUT: [Float] = {
        (0..<256).map { byteVal in
            let v = Float(byteVal) / 255.0
            if v <= 0.04045 {
                return v / 12.92
            }
            return powf((v + 0.055) / 1.055, 2.4)
        }
    }()

    @inline(__always)
    public static func srgbToLinear(_ c: Float) -> Float {
        let v = min(max(c, 0.0), 1.0)
        if v <= 0.04045 {
            return v / 12.92
        }
        return powf((v + 0.055) / 1.055, 2.4)
    }

    @inline(__always)
    private static func labPivot(_ t: Float) -> Float {
        let epsilon: Float = 216.0 / 24389.0
        let kappa: Float = 24389.0 / 27.0
        if t > epsilon {
            return cbrtf(t)
        }
        return (kappa * t + 16.0) / 116.0
    }

    @inline(__always)
    public static func linearRgbToLabD65(r: Float, g: Float, b: Float) -> SIMD3<Float> {
        let x = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047
        let y = (0.2126729 * r + 0.7151522 * g + 0.0721750 * b) / 1.00000
        let z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883

        let fx = labPivot(max(x, 0.0))
        let fy = labPivot(max(y, 0.0))
        let fz = labPivot(max(z, 0.0))

        return SIMD3<Float>(
            116.0 * fy - 16.0,
            500.0 * (fx - fy),
            200.0 * (fy - fz)
        )
    }

    public static func srgbToLabD65(_ srgb: SIMD3<Float>) -> SIMD3<Float> {
        linearRgbToLabD65(
            r: srgbToLinear(srgb.x),
            g: srgbToLinear(srgb.y),
            b: srgbToLinear(srgb.z)
        )
    }

    /// Exact CIEDE2000 perceptual color difference (kL = kC = kH = 1) with full G, T, and RT rotation term.
    @inline(__always)
    public static func ciede2000(lab1: SIMD3<Float>, lab2: SIMD3<Float>) -> Float {
        let deg2rad: Float = .pi / 180.0
        let rad2deg: Float = 180.0 / .pi

        let L1 = lab1.x, a1 = lab1.y, b1 = lab1.z
        let L2 = lab2.x, a2 = lab2.y, b2 = lab2.z

        let c1Ab = sqrtf(a1 * a1 + b1 * b1)
        let c2Ab = sqrtf(a2 * a2 + b2 * b2)
        let cBarAb = 0.5 * (c1Ab + c2Ab)

        let cRatio = max(cBarAb / 25.0, 0.0)
        let cRatio2 = cRatio * cRatio
        let cRatio7 = cRatio2 * cRatio2 * cRatio2 * cRatio
        let G: Float = 0.5 * (1.0 - sqrtf(cRatio7 / (cRatio7 + 1.0)))

        let a1Prime = (1.0 + G) * a1
        let a2Prime = (1.0 + G) * a2

        let c1Prime = sqrtf(a1Prime * a1Prime + b1 * b1)
        let c2Prime = sqrtf(a2Prime * a2Prime + b2 * b2)

        let h1Prime: Float = {
            if abs(b1) < 1e-6 && abs(a1Prime) < 1e-6 { return 0.0 }
            let deg = atan2f(b1, a1Prime) * rad2deg
            return deg < 0.0 ? deg + 360.0 : deg
        }()

        let h2Prime: Float = {
            if abs(b2) < 1e-6 && abs(a2Prime) < 1e-6 { return 0.0 }
            let deg = atan2f(b2, a2Prime) * rad2deg
            return deg < 0.0 ? deg + 360.0 : deg
        }()

        let deltaLPrime = L2 - L1
        let deltaCPrime = c2Prime - c1Prime

        let cProd = c1Prime * c2Prime
        var deltahPrime: Float = 0.0
        if cProd > 1e-8 {
            let diff = h2Prime - h1Prime
            if abs(diff) <= 180.0 {
                deltahPrime = diff
            } else if diff > 180.0 {
                deltahPrime = diff - 360.0
            } else {
                deltahPrime = diff + 360.0
            }
        }

        let deltaHPrime = 2.0 * sqrtf(max(cProd, 0.0)) * sinf(0.5 * deltahPrime * deg2rad)

        let lBarPrime = 0.5 * (L1 + L2)
        let cBarPrime = 0.5 * (c1Prime + c2Prime)

        let hBarPrime: Float = {
            guard cProd > 1e-8 else { return h1Prime + h2Prime }
            if abs(h1Prime - h2Prime) <= 180.0 {
                return 0.5 * (h1Prime + h2Prime)
            } else if (h1Prime + h2Prime) < 360.0 {
                return 0.5 * (h1Prime + h2Prime + 360.0)
            } else {
                return 0.5 * (h1Prime + h2Prime - 360.0)
            }
        }()

        let T: Float = 1.0
            - 0.17 * cosf((hBarPrime - 30.0) * deg2rad)
            + 0.24 * cosf((2.0 * hBarPrime) * deg2rad)
            + 0.32 * cosf((3.0 * hBarPrime + 6.0) * deg2rad)
            - 0.20 * cosf((4.0 * hBarPrime - 63.0) * deg2rad)

        let hOffset = (hBarPrime - 275.0) / 25.0
        let deltaThetaDeg: Float = 30.0 * expf(-(hOffset * hOffset))

        let cpRatio = max(cBarPrime / 25.0, 0.0)
        let cpRatio2 = cpRatio * cpRatio
        let cpRatio7 = cpRatio2 * cpRatio2 * cpRatio2 * cpRatio
        let Rc: Float = 2.0 * sqrtf(cpRatio7 / (cpRatio7 + 1.0))

        let lMinus50Sq = (lBarPrime - 50.0) * (lBarPrime - 50.0)
        let Sl: Float = 1.0 + (0.015 * lMinus50Sq) / sqrtf(20.0 + lMinus50Sq)
        let Sc: Float = 1.0 + 0.045 * cBarPrime
        let Sh: Float = 1.0 + 0.015 * cBarPrime * T

        let Rt: Float = -sinf(2.0 * deltaThetaDeg * deg2rad) * Rc

        let termL = deltaLPrime / Sl
        let termC = deltaCPrime / Sc
        let termH = deltaHPrime / Sh

        let sumSq = termL * termL + termC * termC + termH * termH + Rt * termC * termH
        return sqrtf(max(sumSq, 0.0))
    }

    public static func ciede2000(srgbA: SIMD3<Float>, srgbB: SIMD3<Float>) -> Float {
        ciede2000(lab1: srgbToLabD65(srgbA), lab2: srgbToLabD65(srgbB))
    }

    /// Museum archival thermal ramp:
    /// Deep Obsidian -> Burnished Amber -> Warm Brass -> Bright Ivory Gold.
    @inline(__always)
    public static func archivalThermalRamp(deltaE: Float) -> SIMD3<Float> {
        let deepObsidian    = SIMD3<Float>(0.078, 0.067, 0.063) // #141110
        let burnishedAmber  = SIMD3<Float>(0.494, 0.247, 0.094) // #7E3F18
        let warmBrass       = SIMD3<Float>(0.796, 0.592, 0.243) // #CB973E
        let brightIvoryGold = SIMD3<Float>(0.980, 0.918, 0.714) // #FAEABA

        let t = min(max(deltaE / 24.0, 0.0), 1.0)
        if t < 0.30 {
            let u = smoothHermite(0.0, 0.30, t)
            return deepObsidian + (burnishedAmber - deepObsidian) * u
        } else if t < 0.65 {
            let u = smoothHermite(0.30, 0.65, t)
            return burnishedAmber + (warmBrass - burnishedAmber) * u
        } else {
            let u = smoothHermite(0.65, 1.0, t)
            return warmBrass + (brightIvoryGold - warmBrass) * u
        }
    }

    @inline(__always)
    private static func smoothHermite(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
        let t = min(max((x - edge0) / max(edge1 - edge0, 1e-5), 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    /// Renders a pixel-accurate CIELAB ΔE2000 thermal difference map and summary telemetry
    /// between an aligned baseline `CGImage` and a condition/patina `CGImage`.
    public static func renderHeatmap(
        baseline: CGImage,
        patina: CGImage,
        homographyDx: Float = 0.0,
        homographyDy: Float = 0.0,
        homographyRotationRad: Float = 0.0,
        blendIntensity: Float = 0.88,
        maxDimension: Int = 560
    ) -> PatinaDeltaEResult? {
        let srcW = max(baseline.width, 1)
        let srcH = max(baseline.height, 1)
        let scale = min(1.0, Double(max(64, maxDimension)) / Double(max(srcW, srcH)))
        let width = max(16, Int((Double(srcW) * scale).rounded()))
        let height = max(16, Int((Double(srcH) * scale).rounded()))

        guard let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let bytesPerRow = width * 4
        let totalBytes = bytesPerRow * height
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        var basePixels = [UInt8](repeating: 0, count: totalBytes)
        var patinaPixels = [UInt8](repeating: 0, count: totalBytes)
        var outPixels = [UInt8](repeating: 0, count: totalBytes)

        let drawRect = CGRect(x: 0, y: 0, width: width, height: height)

        // 1. Rasterize baseline into standardized sRGB grid
        let drewBase: Bool = basePixels.withUnsafeMutableBytes { rawBuf in
            guard let ptr = rawBuf.baseAddress,
                  let ctx = CGContext(
                      data: ptr,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: srgbSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.interpolationQuality = .high
            ctx.draw(baseline, in: drawRect)
            return true
        }
        guard drewBase else { return nil }

        // 2. Rasterize patina into standardized sRGB grid with alignment homography applied
        let drewPatina: Bool = patinaPixels.withUnsafeMutableBytes { rawBuf in
            guard let ptr = rawBuf.baseAddress,
                  let ctx = CGContext(
                      data: ptr,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: srgbSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.interpolationQuality = .high
            let cx = CGFloat(width) * 0.5
            let cy = CGFloat(height) * 0.5
            ctx.saveGState()
            ctx.translateBy(
                x: cx + CGFloat(homographyDx) * CGFloat(width),
                y: cy - CGFloat(homographyDy) * CGFloat(height)
            )
            ctx.rotate(by: CGFloat(homographyRotationRad))
            ctx.translateBy(x: -cx, y: -cy)
            ctx.draw(patina, in: drawRect)
            ctx.restoreGState()
            return true
        }
        guard drewPatina else { return nil }

        // 3. Multi-core row-parallel CIEDE2000 evaluation + museum thermal ramp generation
        let histBins = 64
        var rowSums = [Double](repeating: 0.0, count: height)
        var rowMaxes = [Float](repeating: 0.0, count: height)
        var rowCounts = [Int](repeating: 0, count: height)
        var rowBurnished = [Int](repeating: 0, count: height)
        var rowHistograms = [Int](repeating: 0, count: height * histBins)

        let lut = srgbLinearLUT
        let blend = min(max(blendIntensity, 0.0), 1.0)

        Self.withImagePointers(
            basePixels: basePixels,
            patinaPixels: patinaPixels,
            outPixels: &outPixels
        ) { bBase, pBase, oBase in
            Self.withStatsPointers(
                rowSums: &rowSums,
                rowMaxes: &rowMaxes,
                rowCounts: &rowCounts,
                rowBurnished: &rowBurnished,
                rowHistograms: &rowHistograms
            ) { sBase, mBase, cBase, brBase, hBase in
                let bufs = RowKernelBuffers(
                    bBase: bBase,
                    pBase: pBase,
                    oBase: oBase,
                    sBase: sBase,
                    mBase: mBase,
                    cBase: cBase,
                    brBase: brBase,
                    hBase: hBase
                )
                Self.evaluateDeltaERows(
                    width: width,
                    height: height,
                    bytesPerRow: bytesPerRow,
                    histBins: histBins,
                    blend: blend,
                    lut: lut,
                    bufs: bufs
                )
            }
        }

        let totalPixels = rowCounts.reduce(0, +)
        let totalSum = rowSums.reduce(0.0, +)
        let peakDE = rowMaxes.max() ?? 0.0
        let totalBurnished = rowBurnished.reduce(0, +)

        var mergedHist = [Int](repeating: 0, count: histBins)
        for y in 0..<height {
            let base = y * histBins
            for b in 0..<histBins {
                mergedHist[b] += rowHistograms[base + b]
            }
        }

        var p95: Float = 0.0
        if totalPixels > 0 {
            let targetRank = Int(Double(totalPixels) * 0.95)
            var cumulative = 0
            for b in 0..<histBins {
                cumulative += mergedHist[b]
                if cumulative >= targetRank {
                    p95 = (Float(b) + 0.5) / Float(histBins) * 32.0
                    break
                }
            }
        }

        let meanDE = totalPixels > 0 ? Float(totalSum / Double(totalPixels)) : 0.0
        let burnFraction = totalPixels > 0 ? Float(totalBurnished) / Float(totalPixels) : 0.0

        let outCGImage: CGImage? = outPixels.withUnsafeMutableBytes { rawBuf in
            guard let ptr = rawBuf.baseAddress,
                  let ctx = CGContext(
                      data: ptr,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: srgbSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return nil
            }
            return ctx.makeImage()
        }

        guard let finalImage = outCGImage else { return nil }
        return PatinaDeltaEResult(
            heatmapCGImage: finalImage,
            meanDeltaE: meanDE,
            peakDeltaE: peakDE,
            p95DeltaE: min(p95, peakDE),
            burnishedFraction: burnFraction,
            evaluatedPixelCount: totalPixels
        )
    }

    private struct RowKernelBuffers: @unchecked Sendable {
        let bBase: UnsafePointer<UInt8>
        let pBase: UnsafePointer<UInt8>
        let oBase: UnsafeMutablePointer<UInt8>
        let sBase: UnsafeMutablePointer<Double>
        let mBase: UnsafeMutablePointer<Float>
        let cBase: UnsafeMutablePointer<Int>
        let brBase: UnsafeMutablePointer<Int>
        let hBase: UnsafeMutablePointer<Int>
    }

    private static func withImagePointers(
        basePixels: [UInt8],
        patinaPixels: [UInt8],
        outPixels: inout [UInt8],
        body: (UnsafePointer<UInt8>, UnsafePointer<UInt8>, UnsafeMutablePointer<UInt8>) -> Void
    ) {
        basePixels.withUnsafeBufferPointer { baseBuf in
            patinaPixels.withUnsafeBufferPointer { patBuf in
                outPixels.withUnsafeMutableBufferPointer { outBuf in
                    guard let bPtr = baseBuf.baseAddress,
                          let pPtr = patBuf.baseAddress,
                          let oPtr = outBuf.baseAddress else { return }
                    body(bPtr, pPtr, oPtr)
                }
            }
        }
    }

    private static func withStatsPointers(
        rowSums: inout [Double],
        rowMaxes: inout [Float],
        rowCounts: inout [Int],
        rowBurnished: inout [Int],
        rowHistograms: inout [Int],
        body: (
            UnsafeMutablePointer<Double>,
            UnsafeMutablePointer<Float>,
            UnsafeMutablePointer<Int>,
            UnsafeMutablePointer<Int>,
            UnsafeMutablePointer<Int>
        ) -> Void
    ) {
        rowSums.withUnsafeMutableBufferPointer { sumsPtr in
            rowMaxes.withUnsafeMutableBufferPointer { maxPtr in
                rowCounts.withUnsafeMutableBufferPointer { cntPtr in
                    rowBurnished.withUnsafeMutableBufferPointer { burnPtr in
                        rowHistograms.withUnsafeMutableBufferPointer { histPtr in
                            guard let sPtr = sumsPtr.baseAddress,
                                  let mPtr = maxPtr.baseAddress,
                                  let cPtr = cntPtr.baseAddress,
                                  let brPtr = burnPtr.baseAddress,
                                  let hPtr = histPtr.baseAddress else { return }
                            body(sPtr, mPtr, cPtr, brPtr, hPtr)
                        }
                    }
                }
            }
        }
    }

    private static func evaluateDeltaERows(
        width: Int,
        height: Int,
        bytesPerRow: Int,
        histBins: Int,
        blend: Float,
        lut: [Float],
        bufs: RowKernelBuffers
    ) {
        DispatchQueue.concurrentPerform(iterations: height) { y in
            let bBase = bufs.bBase
            let pBase = bufs.pBase
            let oBase = bufs.oBase
            let rowStart = y * bytesPerRow
            var localSum: Double = 0.0
            var localMax: Float = 0.0
            var localCount: Int = 0
            var localBurn: Int = 0
            let histOffset = y * histBins

            for x in 0..<width {
                let idx = rowStart + (x << 2)
                let a1 = bBase[idx + 3]
                let a2 = pBase[idx + 3]
                let maxAlpha = max(a1, a2)

                if maxAlpha < 16 {
                    oBase[idx] = 0
                    oBase[idx + 1] = 0
                    oBase[idx + 2] = 0
                    oBase[idx + 3] = 0
                    continue
                }

                let a1Int = max(Int(a1), 1)
                let r1Byte = a1 == 255 ? Int(bBase[idx]) : min(255, (Int(bBase[idx]) * 255) / a1Int)
                let g1Byte = a1 == 255 ? Int(bBase[idx + 1]) : min(255, (Int(bBase[idx + 1]) * 255) / a1Int)
                let b1Byte = a1 == 255 ? Int(bBase[idx + 2]) : min(255, (Int(bBase[idx + 2]) * 255) / a1Int)

                let a2Int = max(Int(a2), 1)
                let r2Byte = a2 == 255 ? Int(pBase[idx]) : min(255, (Int(pBase[idx]) * 255) / a2Int)
                let g2Byte = a2 == 255 ? Int(pBase[idx + 1]) : min(255, (Int(pBase[idx + 1]) * 255) / a2Int)
                let b2Byte = a2 == 255 ? Int(pBase[idx + 2]) : min(255, (Int(pBase[idx + 2]) * 255) / a2Int)

                let labA = linearRgbToLabD65(r: lut[r1Byte], g: lut[g1Byte], b: lut[b1Byte])
                let labB = linearRgbToLabD65(r: lut[r2Byte], g: lut[g2Byte], b: lut[b2Byte])
                let dE = ciede2000(lab1: labA, lab2: labB)

                localSum += Double(dE)
                if dE > localMax { localMax = dE }
                localCount += 1
                if dE >= 3.0 { localBurn += 1 }
                let bin = min(histBins - 1, max(0, Int((dE / 32.0) * Float(histBins))))
                bufs.hBase[histOffset + bin] += 1

                let inv255: Float = 1.0 / 255.0
                let patR = Float(r2Byte) * inv255
                let patG = Float(g2Byte) * inv255
                let patB = Float(b2Byte) * inv255
                let luma: Float = 0.2126 * patR + 0.7152 * patG + 0.0722 * patB
                let reliefScale: Float = 0.85 + 0.28 * luma
                let ramp = archivalThermalRamp(deltaE: dE)
                let tR = min(max(ramp.x * reliefScale, 0.0), 1.0)
                let tG = min(max(ramp.y * reliefScale, 0.0), 1.0)
                let tB = min(max(ramp.z * reliefScale, 0.0), 1.0)

                let keep = 1.0 - blend
                let mR = patR * keep + tR * blend
                let mG = patG * keep + tG * blend
                let mB = patB * keep + tB * blend

                let alphaScale = Float(maxAlpha)
                oBase[idx]     = UInt8(min(255, max(0, Int((mR * alphaScale).rounded()))))
                oBase[idx + 1] = UInt8(min(255, max(0, Int((mG * alphaScale).rounded()))))
                oBase[idx + 2] = UInt8(min(255, max(0, Int((mB * alphaScale).rounded()))))
                oBase[idx + 3] = maxAlpha
            }

            bufs.sBase[y] = localSum
            bufs.mBase[y] = localMax
            bufs.cBase[y] = localCount
            bufs.brBase[y] = localBurn
        }
    }
}
