import SwiftUI
import AppKit
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Appearance Mode

public enum AtelierAppearanceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case system = "system"
    case archivalLinen = "archivalLinen"
    case candlelitAtelier = "candlelitAtelier"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "Match macOS"
        case .archivalLinen: return "Archival Linen (Light)"
        case .candlelitAtelier: return "Candlelit Atelier (Dark Walnut)"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .archivalLinen: return "sun.max"
        case .candlelitAtelier: return "flame"
        }
    }

    public var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .archivalLinen: return .light
        case .candlelitAtelier: return .dark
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

        // Gentle gamut compression at extreme lightness poles before matrix projection
        let poleDamping = 1.0 - pow(abs(2.0 * clampedL - 1.0), 6.0) * 0.35
        let effectiveC = clampedC * max(0.0, poleDamping)

        let a = effectiveC * cos(hRad)
        let b = effectiveC * sin(hRad)

        // OKLab -> non-linear LMS
        let lPrime = clampedL + 0.3963377774 * a + 0.2158037573 * b
        let mPrime = clampedL - 0.1055613458 * a - 0.0638541728 * b
        let sPrime = clampedL - 0.0894841775 * a - 1.2914855480 * b

        let lLin = lPrime * lPrime * lPrime
        let mLin = mPrime * mPrime * mPrime
        let sLin = sPrime * sPrime * sPrime

        // LMS -> Linear sRGB (D65)
        let rLinSrgb = +4.0767416621 * lLin - 3.3077115913 * mLin + 0.2309699292 * sLin
        let gLinSrgb = -1.2684380046 * lLin + 2.6097574011 * mLin - 0.3413193965 * sLin
        let bLinSrgb = -0.0041960863 * lLin - 0.7034186147 * mLin + 1.7076147010 * sLin

        // Linear sRGB (D65) -> Linear Display-P3 (D65)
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

    private static func srgbTransferEncode(_ linear: Double) -> Double {
        let clamped = min(max(linear, 0.0), 1.0)
        if clamped <= 0.0031308 {
            return min(max(12.92 * clamped, 0.0), 1.0)
        } else {
            return min(max(1.055 * pow(clamped, 1.0 / 2.4) - 0.055, 0.0), 1.0)
        }
    }
}

// MARK: - Calibrated Theme Palettes

public struct AtelierPalette: Equatable, Sendable {
    public let isDark: Bool
    public let canvas: Color
    public let surfaceElevated: Color
    public let surfaceInset: Color
    public let surfaceHover: Color
    public let borderHairline: Color
    public let borderStrong: Color
    public let inkPrimary: Color
    public let inkSecondary: Color
    public let inkTertiary: Color
    public let accentLeather: Color
    public let accentNavy: Color
    public let statusEmerald: Color
    public let dangerCrimson: Color
    public let cardShadow: Color

    /// **Archival Linen** — Daylight editorial paper & saddle-leather palette.
    public static let archivalLinen = AtelierPalette(
        isDark: false,
        canvas: OklchColorEngine.displayP3Color(l: 0.972, c: 0.009, hDegrees: 84),
        surfaceElevated: OklchColorEngine.displayP3Color(l: 0.996, c: 0.003, hDegrees: 86),
        surfaceInset: OklchColorEngine.displayP3Color(l: 0.955, c: 0.011, hDegrees: 82),
        surfaceHover: OklchColorEngine.displayP3Color(l: 0.938, c: 0.014, hDegrees: 80),
        borderHairline: OklchColorEngine.displayP3Color(l: 0.902, c: 0.016, hDegrees: 80),
        borderStrong: OklchColorEngine.displayP3Color(l: 0.845, c: 0.020, hDegrees: 78),
        inkPrimary: OklchColorEngine.displayP3Color(l: 0.215, c: 0.010, hDegrees: 62),
        inkSecondary: OklchColorEngine.displayP3Color(l: 0.445, c: 0.012, hDegrees: 64),
        inkTertiary: OklchColorEngine.displayP3Color(l: 0.575, c: 0.012, hDegrees: 66),
        accentLeather: OklchColorEngine.displayP3Color(l: 0.525, c: 0.118, hDegrees: 54),
        accentNavy: OklchColorEngine.displayP3Color(l: 0.348, c: 0.076, hDegrees: 252),
        statusEmerald: OklchColorEngine.displayP3Color(l: 0.495, c: 0.105, hDegrees: 160),
        dangerCrimson: OklchColorEngine.displayP3Color(l: 0.510, c: 0.155, hDegrees: 24),
        cardShadow: Color.black.opacity(0.055)
    )

    /// **Candlelit Atelier (Dark Walnut)** — OLED / XDR deep walnut & burnished cognac palette.
    public static let candlelitAtelier = AtelierPalette(
        isDark: true,
        canvas: OklchColorEngine.displayP3Color(l: 0.165, c: 0.013, hDegrees: 58),
        surfaceElevated: OklchColorEngine.displayP3Color(l: 0.218, c: 0.015, hDegrees: 56),
        surfaceInset: OklchColorEngine.displayP3Color(l: 0.140, c: 0.011, hDegrees: 58),
        surfaceHover: OklchColorEngine.displayP3Color(l: 0.258, c: 0.018, hDegrees: 56),
        borderHairline: OklchColorEngine.displayP3Color(l: 0.295, c: 0.018, hDegrees: 56),
        borderStrong: OklchColorEngine.displayP3Color(l: 0.380, c: 0.024, hDegrees: 56),
        inkPrimary: OklchColorEngine.displayP3Color(l: 0.948, c: 0.012, hDegrees: 82),
        inkSecondary: OklchColorEngine.displayP3Color(l: 0.725, c: 0.014, hDegrees: 72),
        inkTertiary: OklchColorEngine.displayP3Color(l: 0.560, c: 0.014, hDegrees: 68),
        accentLeather: OklchColorEngine.displayP3Color(l: 0.685, c: 0.128, hDegrees: 58),
        accentNavy: OklchColorEngine.displayP3Color(l: 0.655, c: 0.088, hDegrees: 248),
        statusEmerald: OklchColorEngine.displayP3Color(l: 0.720, c: 0.115, hDegrees: 158),
        dangerCrimson: OklchColorEngine.displayP3Color(l: 0.650, c: 0.155, hDegrees: 22),
        cardShadow: Color.black.opacity(0.32)
    )

    public static func resolve(for colorScheme: ColorScheme, mode: AtelierAppearanceMode) -> AtelierPalette {
        switch mode {
        case .archivalLinen:
            return .archivalLinen
        case .candlelitAtelier:
            return .candlelitAtelier
        case .system:
            return colorScheme == .dark ? .candlelitAtelier : .archivalLinen
        }
    }
}

private struct AtelierPaletteKey: EnvironmentKey {
    static let defaultValue: AtelierPalette = .archivalLinen
}

public extension EnvironmentValues {
    var atelierPalette: AtelierPalette {
        get { self[AtelierPaletteKey.self] }
        set { self[AtelierPaletteKey.self] = newValue }
    }
}

// MARK: - Ambient Garment-Harmonized Backdrop (macOS 15 MeshGradient + macOS 14 Display-P3 Fallback)

public struct AmbientGarmentBackdropView: View {
    @Environment(\.atelierPalette) private var palette
    public let harmonizedOklch: OklchColor?

    public init(harmonizedOklch: OklchColor? = nil) {
        self.harmonizedOklch = harmonizedOklch
    }

    private var primaryTint: Color {
        guard let ok = harmonizedOklch else {
            return palette.isDark
                ? OklchColorEngine.displayP3Color(l: 0.22, c: 0.032, hDegrees: 56, opacity: 0.55)
                : OklchColorEngine.displayP3Color(l: 0.94, c: 0.022, hDegrees: 72, opacity: 0.60)
        }
        let targetL = palette.isDark ? 0.24 : 0.93
        let targetC = min(Double(ok.c) * 0.42, palette.isDark ? 0.055 : 0.042)
        return OklchColorEngine.displayP3Color(
            l: targetL,
            c: targetC,
            hDegrees: Double(ok.h),
            opacity: palette.isDark ? 0.62 : 0.68
        )
    }

    private var secondaryTint: Color {
        guard let ok = harmonizedOklch else {
            return palette.isDark
                ? OklchColorEngine.displayP3Color(l: 0.19, c: 0.024, hDegrees: 245, opacity: 0.40)
                : OklchColorEngine.displayP3Color(l: 0.955, c: 0.016, hDegrees: 248, opacity: 0.45)
        }
        let targetL = palette.isDark ? 0.19 : 0.955
        let targetC = min(Double(ok.c) * 0.28, 0.035)
        let complementaryHue = fmod(Double(ok.h) + 38.0, 360.0)
        return OklchColorEngine.displayP3Color(
            l: targetL,
            c: targetC,
            hDegrees: complementaryHue,
            opacity: 0.50
        )
    }

    public var body: some View {
        ZStack {
            palette.canvas

            if #available(macOS 15.0, *) {
                MeshGradient(
                    width: 3,
                    height: 3,
                    points: [
                        SIMD2<Float>(0.0, 0.0), SIMD2<Float>(0.5, 0.0), SIMD2<Float>(1.0, 0.0),
                        SIMD2<Float>(0.0, 0.5), SIMD2<Float>(0.55, 0.45), SIMD2<Float>(1.0, 0.5),
                        SIMD2<Float>(0.0, 1.0), SIMD2<Float>(0.5, 1.0), SIMD2<Float>(1.0, 1.0)
                    ],
                    colors: [
                        palette.canvas, secondaryTint, primaryTint,
                        palette.canvas, primaryTint, secondaryTint,
                        palette.canvas, palette.canvas, secondaryTint
                    ]
                )
                .opacity(palette.isDark ? 0.72 : 0.80)
                .animation(.easeInOut(duration: 0.55), value: harmonizedOklch?.fallbackHex ?? "default")
            } else {
                RadialGradient(
                    colors: [primaryTint, secondaryTint, palette.canvas.opacity(0.0)],
                    center: .topTrailing,
                    startRadius: 40,
                    endRadius: 680
                )
                .animation(.easeInOut(duration: 0.55), value: harmonizedOklch?.fallbackHex ?? "default")
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Editorial Surface Modifiers & Badges

public struct AtelierCardModifier: ViewModifier {
    @Environment(\.atelierPalette) private var palette
    public let cornerRadius: CGFloat
    public let isHighlighted: Bool

    public func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(palette.surfaceElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isHighlighted ? palette.accentLeather.opacity(0.55) : palette.borderHairline,
                        lineWidth: isHighlighted ? 1.25 : 1.0
                    )
            )
            .shadow(color: palette.cardShadow, radius: isHighlighted ? 14 : 6, x: 0, y: isHighlighted ? 6 : 2)
    }
}

public extension View {
    func atelierCard(cornerRadius: CGFloat = 14, isHighlighted: Bool = false) -> some View {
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
        case .owned: return palette.statusEmerald
        case .inTransit: return palette.accentLeather
        case .watchlist: return palette.accentNavy
        case .archived: return palette.inkSecondary
        }
    }

    public var body: some View {
        Text(status.displayLabel)
            .font(AtelierTypography.microBadge)
            .foregroundStyle(badgeTint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule(style: .continuous)
                    .fill(badgeTint.opacity(palette.isDark ? 0.18 : 0.12))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(badgeTint.opacity(0.28), lineWidth: 0.75)
            )
    }
}
