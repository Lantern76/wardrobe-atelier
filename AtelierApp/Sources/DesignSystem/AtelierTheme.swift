import SwiftUI
import AppKit
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Appearance Mode (Defaults to macOS System Appearance)

public enum AtelierAppearanceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case system = "system"
    case carraraMarble = "carraraMarble"
    case pietraMarble = "pietraMarble"

    /// Backward-compatible static aliases for v2.0 call sites and tests.
    public static var archivalLinen: AtelierAppearanceMode { .carraraMarble }
    public static var candlelitAtelier: AtelierAppearanceMode { .pietraMarble }

    public var id: String { rawValue }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? "system"
        self = Self.fromPersistedRawValue(raw)
    }

    public static func fromPersistedRawValue(_ raw: String) -> AtelierAppearanceMode {
        switch raw {
        case "carraraMarble", "archivalLinen", "light":
            return .carraraMarble
        case "pietraMarble", "candlelitAtelier", "dark":
            return .pietraMarble
        default:
            return .system
        }
    }

    public var displayName: String {
        switch self {
        case .system: return "Match macOS"
        case .carraraMarble: return "Honed Carrara (Light)"
        case .pietraMarble: return "Pietra Grey (Dark)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .system: return "Auto"
        case .carraraMarble: return "Carrara"
        case .pietraMarble: return "Pietra"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .carraraMarble: return "sun.max"
        case .pietraMarble: return "moon"
        }
    }

    public var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .carraraMarble: return .light
        case .pietraMarble: return .dark
        }
    }
}

// MARK: - Studio Garment Lighting Environment (Chapter I / II / III Inspection)

public enum AtelierLightingEnvironment: String, CaseIterable, Identifiable, Sendable {
    case daylightGallery6500K = "6500K Gallery"
    case boutiqueTungsten3200K = "3200K Salon"
    case eveningLounge2700K = "2700K Evening"

    public var id: String { rawValue }

    public var temperatureTint: Color {
        switch self {
        case .daylightGallery6500K:
            return Color.clear
        case .boutiqueTungsten3200K:
            return OklchColorEngine.displayP3Color(l: 0.84, c: 0.065, hDegrees: 78, opacity: 0.09)
        case .eveningLounge2700K:
            return OklchColorEngine.displayP3Color(l: 0.76, c: 0.095, hDegrees: 66, opacity: 0.14)
        }
    }

    public var lightVectorOffset: CGSize {
        switch self {
        case .daylightGallery6500K: return .zero
        case .boutiqueTungsten3200K: return CGSize(width: 48, height: -36)
        case .eveningLounge2700K: return CGSize(width: -56, height: -48)
        }
    }
}

// MARK: - Perceptual OKLCH -> Display-P3 Color Science Engine

public enum OklchColorEngine {
    /// Converts perceptual OKLCH (`L` in 0...1, `C` in 0...0.4, `H` in 0...360 degrees)
    /// into wide-gamut Apple `Display-P3` via OKLab -> LMS -> Linear sRGB -> Linear Display-P3 (D65).
    public static func displayP3Color(
        l: Double,
        c: Double,
        hDegrees: Double,
        opacity: Double = 1.0
    ) -> Color {
        let clampedL = min(max(l, 0.0), 1.0)
        let clampedC = max(c, 0.0)
        let hRad = hDegrees * .pi / 180.0

        let poleDamping = 1.0 - pow(abs(2.0 * clampedL - 1.0), 6.0) * 0.35
        let effectiveC = clampedC * max(0.0, poleDamping)

        let a = effectiveC * cos(hRad)
        let b = effectiveC * sin(hRad)

        let lPrime = clampedL + 0.3963377774 * a + 0.2158037573 * b
        let mPrime = clampedL - 0.1055613458 * a - 0.0638541728 * b
        let sPrime = clampedL - 0.0894841775 * a - 1.2914855480 * b

        let lLin = lPrime * lPrime * lPrime
        let mLin = mPrime * mPrime * mPrime
        let sLin = sPrime * sPrime * sPrime

        let rLinSrgb = +4.0767416621 * lLin - 3.3077115913 * mLin + 0.2309699292 * sLin
        let gLinSrgb = -1.2684380046 * lLin + 2.6097574011 * mLin - 0.3413193965 * sLin
        let bLinSrgb = -0.0041960863 * lLin - 0.7034186147 * mLin + 1.7076147010 * sLin

        let rLinP3 = 0.8224621 * rLinSrgb + 0.1775380 * gLinSrgb
        let gLinP3 = 0.0331941 * rLinSrgb + 0.9668058 * gLinSrgb
        let bLinP3 = 0.0170827 * rLinSrgb + 0.0723974 * gLinSrgb + 0.9105199 * bLinSrgb

        let rP3 = srgbTransferEncode(rLinP3)
        let gP3 = srgbTransferEncode(gLinP3)
        let bP3 = srgbTransferEncode(bLinP3)

        return Color(.displayP3, red: rP3, green: gP3, blue: bP3, opacity: opacity)
    }

    public static func color(from oklch: OklchColor, opacity: Double = 1.0) -> Color {
        displayP3Color(
            l: Double(oklch.l),
            c: Double(oklch.c),
            hDegrees: Double(oklch.h),
            opacity: opacity
        )
    }

    public static func color(fromHex hex: String, opacity: Double = 1.0) -> Color {
        let oklch = colorHexToOklch(hex: hex)
        return color(from: oklch, opacity: opacity)
    }

    /// Clamps a garment's OKLCH stop so editorial serif text maintains >= 7:1 contrast against the ambient wash.
    public static func clampedBackdropTint(from oklch: OklchColor, isDark: Bool, opacity: Double = 0.58) -> Color {
        let safeL = isDark
            ? min(max(Double(oklch.l) * 0.34, 0.15), 0.24)
            : min(max(0.92 + (Double(oklch.l) - 0.5) * 0.05, 0.90), 0.965)
        let safeC = min(Double(oklch.c) * 0.36, isDark ? 0.048 : 0.034)
        return displayP3Color(l: safeL, c: safeC, hDegrees: Double(oklch.h), opacity: opacity)
    }

    private static func srgbTransferEncode(_ linear: Double) -> Double {
        let clamped = min(max(linear, 0.0), 1.0)
        if clamped <= 0.0031308 {
            return min(max(12.92 * clamped, 0.0), 1.0)
        } else {
            return min(max(1.055 * pow(clamped, 1.0 / 2.4) - 0.055, 0.0), 1.0)
        }
    }
}

// MARK: - Calibrated Honed Marble & Champagne Gold Palettes

public struct AtelierPalette: Equatable, Sendable {
    public let isDark: Bool
    public let canvas: Color
    public let surfaceElevated: Color
    public let surfaceInset: Color
    public let surfaceHover: Color
    public let borderHairline: Color
    public let borderStrong: Color
    public let goldHairline: Color
    public let inkPrimary: Color
    public let inkSecondary: Color
    public let inkTertiary: Color
    public let accentGold: Color
    /// Backward-compatible semantic alias mapped to Brushed Dore / 24k Champagne Gold.
    public var accentLeather: Color { accentGold }
    public let accentNavy: Color
    public let statusVerdigris: Color
    public var statusEmerald: Color { statusVerdigris }
    public let dangerCrimson: Color
    public let cardShadow: Color

    /// **Honed Carrara & Brushed Dore** — Daylight architectural marble & muted Dore gold palette (`#F5F4F0` / `#9A7B3E`).
    public static let carraraMarble = AtelierPalette(
        isDark: false,
        canvas: OklchColorEngine.displayP3Color(l: 0.966, c: 0.004, hDegrees: 86),
        surfaceElevated: OklchColorEngine.displayP3Color(l: 0.989, c: 0.003, hDegrees: 88),
        surfaceInset: OklchColorEngine.displayP3Color(l: 0.946, c: 0.005, hDegrees: 250),
        surfaceHover: OklchColorEngine.displayP3Color(l: 0.934, c: 0.006, hDegrees: 250),
        borderHairline: OklchColorEngine.displayP3Color(l: 0.885, c: 0.006, hDegrees: 252),
        borderStrong: OklchColorEngine.displayP3Color(l: 0.815, c: 0.008, hDegrees: 252),
        goldHairline: OklchColorEngine.displayP3Color(l: 0.585, c: 0.092, hDegrees: 82, opacity: 0.34),
        inkPrimary: OklchColorEngine.displayP3Color(l: 0.185, c: 0.008, hDegrees: 258),
        inkSecondary: OklchColorEngine.displayP3Color(l: 0.435, c: 0.010, hDegrees: 256),
        inkTertiary: OklchColorEngine.displayP3Color(l: 0.575, c: 0.008, hDegrees: 255),
        accentGold: OklchColorEngine.displayP3Color(l: 0.565, c: 0.098, hDegrees: 82),
        accentNavy: OklchColorEngine.displayP3Color(l: 0.355, c: 0.056, hDegrees: 254),
        statusVerdigris: OklchColorEngine.displayP3Color(l: 0.465, c: 0.072, hDegrees: 164),
        dangerCrimson: OklchColorEngine.displayP3Color(l: 0.495, c: 0.135, hDegrees: 24),
        cardShadow: Color.black.opacity(0.05)
    )

    /// **Pietra Grey & 24k Champagne Gold** — Evening architectural charcoal marble & warm champagne gold (`#15171A` / `#D4AF6A`).
    public static let pietraMarble = AtelierPalette(
        isDark: true,
        canvas: OklchColorEngine.displayP3Color(l: 0.182, c: 0.006, hDegrees: 256),
        surfaceElevated: OklchColorEngine.displayP3Color(l: 0.224, c: 0.007, hDegrees: 256),
        surfaceInset: OklchColorEngine.displayP3Color(l: 0.156, c: 0.005, hDegrees: 256),
        surfaceHover: OklchColorEngine.displayP3Color(l: 0.256, c: 0.008, hDegrees: 255),
        borderHairline: OklchColorEngine.displayP3Color(l: 0.295, c: 0.008, hDegrees: 255),
        borderStrong: OklchColorEngine.displayP3Color(l: 0.375, c: 0.012, hDegrees: 255),
        goldHairline: OklchColorEngine.displayP3Color(l: 0.775, c: 0.106, hDegrees: 84, opacity: 0.36),
        inkPrimary: OklchColorEngine.displayP3Color(l: 0.942, c: 0.007, hDegrees: 86),
        inkSecondary: OklchColorEngine.displayP3Color(l: 0.705, c: 0.009, hDegrees: 255),
        inkTertiary: OklchColorEngine.displayP3Color(l: 0.545, c: 0.009, hDegrees: 255),
        accentGold: OklchColorEngine.displayP3Color(l: 0.775, c: 0.106, hDegrees: 84),
        accentNavy: OklchColorEngine.displayP3Color(l: 0.665, c: 0.065, hDegrees: 250),
        statusVerdigris: OklchColorEngine.displayP3Color(l: 0.705, c: 0.082, hDegrees: 162),
        dangerCrimson: OklchColorEngine.displayP3Color(l: 0.640, c: 0.135, hDegrees: 22),
        cardShadow: Color.black.opacity(0.36)
    )

    /// Backward-compatible static aliases.
    public static var archivalLinen: AtelierPalette { .carraraMarble }
    public static var candlelitAtelier: AtelierPalette { .pietraMarble }

    public static func resolve(for colorScheme: ColorScheme, mode: AtelierAppearanceMode) -> AtelierPalette {
        switch mode {
        case .carraraMarble:
            return .carraraMarble
        case .pietraMarble:
            return .pietraMarble
        case .system:
            return colorScheme == .dark ? .pietraMarble : .carraraMarble
        }
    }
}

private struct AtelierPaletteKey: EnvironmentKey {
    static let defaultValue: AtelierPalette = .carraraMarble
}

public extension EnvironmentValues {
    var atelierPalette: AtelierPalette {
        get { self[AtelierPaletteKey.self] }
        set { self[AtelierPaletteKey.self] = newValue }
    }
}

// MARK: - Ambient Garment-Harmonized Backdrop (Multi-Stop OKLCH MeshGradient with Contrast Clamping)

public struct AmbientGarmentBackdropView: View {
    @Environment(\.atelierPalette) private var palette
    public let paletteStops: [OklchColor]
    public let intensity: Double

    public init(harmonizedOklch: OklchColor? = nil) {
        if let ok = harmonizedOklch {
            self.paletteStops = [ok]
            self.intensity = 0.72
        } else {
            self.paletteStops = []
            self.intensity = 0.45
        }
    }

    public init(paletteOklch: [OklchColor], intensity: Double = 0.82) {
        self.paletteStops = paletteOklch
        self.intensity = min(max(intensity, 0.0), 1.0)
    }

    private var primaryTint: Color {
        guard let first = paletteStops.first else {
            return palette.isDark
                ? OklchColorEngine.displayP3Color(l: 0.20, c: 0.012, hDegrees: 256, opacity: 0.45)
                : OklchColorEngine.displayP3Color(l: 0.952, c: 0.008, hDegrees: 84, opacity: 0.50)
        }
        return OklchColorEngine.clampedBackdropTint(from: first, isDark: palette.isDark, opacity: 0.62 * intensity)
    }

    private var secondaryTint: Color {
        if paletteStops.count >= 2 {
            return OklchColorEngine.clampedBackdropTint(
                from: paletteStops[1],
                isDark: palette.isDark,
                opacity: 0.48 * intensity
            )
        }
        guard let first = paletteStops.first else {
            return palette.isDark
                ? OklchColorEngine.displayP3Color(l: 0.19, c: 0.016, hDegrees: 84, opacity: 0.25)
                : OklchColorEngine.displayP3Color(l: 0.96, c: 0.010, hDegrees: 82, opacity: 0.30)
        }
        var shifted = first
        shifted.h = Float(fmod(Double(first.h) + 28.0, 360.0))
        return OklchColorEngine.clampedBackdropTint(from: shifted, isDark: palette.isDark, opacity: 0.44 * intensity)
    }

    private var tertiaryTint: Color {
        if paletteStops.count >= 3 {
            return OklchColorEngine.clampedBackdropTint(
                from: paletteStops[2],
                isDark: palette.isDark,
                opacity: 0.36 * intensity
            )
        }
        return palette.canvas
    }

    public var body: some View {
        ZStack {
            palette.canvas

            MeshGradient(
                width: 3,
                height: 3,
                points: [
                    SIMD2<Float>(0.0, 0.0), SIMD2<Float>(0.5, 0.0), SIMD2<Float>(1.0, 0.0),
                    SIMD2<Float>(0.0, 0.5), SIMD2<Float>(0.54, 0.44), SIMD2<Float>(1.0, 0.5),
                    SIMD2<Float>(0.0, 1.0), SIMD2<Float>(0.5, 1.0), SIMD2<Float>(1.0, 1.0)
                ],
                colors: [
                    palette.canvas, secondaryTint, primaryTint,
                    palette.canvas, primaryTint, tertiaryTint,
                    palette.canvas, palette.canvas, secondaryTint
                ]
            )
            .opacity(palette.isDark ? 0.68 : 0.76)
            .animation(.easeInOut(duration: 0.5), value: paletteStops.first?.fallbackHex ?? "marble-default")
        }
        .ignoresSafeArea()
    }
}

// MARK: - Architectural Gallery Plinth Modifiers, Gold Registration Ticks & Status Tags

public struct AtelierCardModifier: ViewModifier {
    @Environment(\.atelierPalette) private var palette
    public let cornerRadius: CGFloat
    public let isHighlighted: Bool

    public func body(content: Content) -> some View {
        let clampedRadius = min(cornerRadius, 6)
        content
            .background(
                RoundedRectangle(cornerRadius: clampedRadius, style: .continuous)
                    .fill(palette.surfaceElevated)
                    .atelierHonedMarblePlinth(isDark: palette.isDark, veinSubtlety: 0.75)
            )
            .overlay(
                RoundedRectangle(cornerRadius: clampedRadius, style: .continuous)
                    .strokeBorder(
                        isHighlighted ? palette.accentGold.opacity(0.62) : palette.borderHairline,
                        lineWidth: isHighlighted ? 1.0 : 0.85
                    )
            )
            .shadow(color: palette.cardShadow, radius: isHighlighted ? 14 : 5, x: 0, y: isHighlighted ? 6 : 2)
    }
}

/// 1pt Brushed Champagne Gold architectural registration corner marks (`⌜ ⌝`) for active/hovered folios & technical callouts.
public struct AtelierGoldRegistrationCorners: View {
    @Environment(\.atelierPalette) private var palette
    public var length: CGFloat = 8
    public var lineWidth: CGFloat = 1.0
    public var inset: CGFloat = 5
    public var opacity: Double = 0.85

    public init(length: CGFloat = 8, lineWidth: CGFloat = 1.0, inset: CGFloat = 5, opacity: Double = 0.85) {
        self.length = length
        self.lineWidth = lineWidth
        self.inset = inset
        self.opacity = opacity
    }

    public var body: some View {
        Canvas { ctx, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
            guard rect.width > length * 2, rect.height > length * 2 else { return }

            var path = Path()
            // Top-left
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + length))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX + length, y: rect.minY))
            // Top-right
            path.move(to: CGPoint(x: rect.maxX - length, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + length))
            // Bottom-left
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY - length))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + length, y: rect.maxY))
            // Bottom-right
            path.move(to: CGPoint(x: rect.maxX - length, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - length))

            ctx.stroke(
                path,
                with: .color(palette.accentGold.opacity(opacity)),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .square, lineJoin: .miter)
            )
        }
        .allowsHitTesting(false)
    }
}

public extension View {
    func atelierCard(cornerRadius: CGFloat = 4, isHighlighted: Bool = false) -> some View {
        modifier(AtelierCardModifier(cornerRadius: cornerRadius, isHighlighted: isHighlighted))
    }
}

public struct GarmentStatusBadge: View {
    @Environment(\.atelierPalette) private var palette
    public let status: GarmentStatus

    public init(status: GarmentStatus) {
        self.status = status
    }

    private var badgeTint: Color {
        switch status {
        case .owned: return palette.statusVerdigris
        case .commissioned: return palette.accentGold
        case .inTransit: return palette.accentGold
        case .watchlist: return palette.accentNavy
        case .archived: return palette.inkSecondary
        }
    }

    private var badgeLabel: String {
        switch status {
        case .owned: return "OWNED"
        case .commissioned: return "COMMISSIONED"
        case .inTransit: return "IN TRANSIT"
        case .watchlist: return "WATCHLIST"
        case .archived: return "ARCHIVED"
        }
    }

    public var body: some View {
        Text(badgeLabel)
            .font(AtelierTypography.architecturalEyebrow)
            .tracking(1.0)
            .foregroundStyle(badgeTint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(badgeTint.opacity(palette.isDark ? 0.14 : 0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .strokeBorder(badgeTint.opacity(0.32), lineWidth: 0.75)
            )
    }
}
