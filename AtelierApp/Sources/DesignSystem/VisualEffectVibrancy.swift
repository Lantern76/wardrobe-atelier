import SwiftUI
import AppKit

/// Native AppKit `NSVisualEffectView` bridge for translucent macOS 15+ chrome,
/// floating command pills, spatial margin callouts, and bottom toast overlays.
public struct VisualEffectVibrancyView: NSViewRepresentable {
    public var material: NSVisualEffectView.Material
    public var blendingMode: NSVisualEffectView.BlendingMode
    public var state: NSVisualEffectView.State
    public var isEmphasized: Bool

    public init(
        material: NSVisualEffectView.Material = .hudWindow,
        blendingMode: NSVisualEffectView.BlendingMode = .withinWindow,
        state: NSVisualEffectView.State = .active,
        isEmphasized: Bool = false
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.state = state
        self.isEmphasized = isEmphasized
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.isEmphasized = isEmphasized
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material {
            nsView.material = material
        }
        if nsView.blendingMode != blendingMode {
            nsView.blendingMode = blendingMode
        }
        if nsView.state != state {
            nsView.state = state
        }
        if nsView.isEmphasized != isEmphasized {
            nsView.isEmphasized = isEmphasized
        }
    }
}

// MARK: - macOS 26 Tahoe Native Liquid Glass + macOS 15 Sequoia Translucent Marble-Glass Chrome

/// Wraps floating navigation pills in macOS 26 `GlassEffectContainer` when built with the macOS 26 SDK,
/// falling back cleanly to a unified compositing group on macOS 15 Sequoia / Xcode 16 SDKs.
public struct AtelierLiquidGlassContainer<Content: View>: View {
    public let spacing: CGFloat
    @ViewBuilder public let content: () -> Content

    public init(spacing: CGFloat = 10, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

private struct AtelierFloatingGlassCapsuleModifier: ViewModifier {
    @Environment(\.atelierPalette) private var palette
    let goldRimOpacity: Double

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: .capsule)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(palette.accentGold.opacity(goldRimOpacity * 0.65), lineWidth: 0.75)
                )
        } else {
            sequoiaFallback(content: content)
        }
        #else
        sequoiaFallback(content: content)
        #endif
    }

    private func sequoiaFallback(content: Content) -> some View {
        content
            .background(
                ZStack {
                    VisualEffectVibrancyView(
                        material: palette.isDark ? .hudWindow : .headerView,
                        blendingMode: .withinWindow,
                        state: .active
                    )
                    palette.surfaceElevated.opacity(palette.isDark ? 0.72 : 0.80)
                }
                .clipShape(Capsule(style: .continuous))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                palette.accentGold.opacity(goldRimOpacity),
                                palette.borderHairline,
                                palette.accentGold.opacity(goldRimOpacity * 0.45)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
            )
            .shadow(
                color: Color.black.opacity(palette.isDark ? 0.42 : 0.09),
                radius: 16,
                x: 0,
                y: 6
            )
    }
}

private struct AtelierFloatingGlassPlinthModifier: ViewModifier {
    @Environment(\.atelierPalette) private var palette
    let cornerRadius: CGFloat
    let isHighlighted: Bool

    func body(content: Content) -> some View {
        let r = min(cornerRadius, 6)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: .rect(cornerRadius: r))
                .overlay(
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .strokeBorder(
                            isHighlighted ? palette.accentGold.opacity(0.68) : palette.borderHairline,
                            lineWidth: isHighlighted ? 1.0 : 0.75
                        )
                )
        } else {
            sequoiaPlinth(content: content, radius: r)
        }
        #else
        sequoiaPlinth(content: content, radius: r)
        #endif
    }

    private func sequoiaPlinth(content: Content, radius: CGFloat) -> some View {
        content
            .background(
                ZStack {
                    VisualEffectVibrancyView(
                        material: palette.isDark ? .hudWindow : .popover,
                        blendingMode: .withinWindow,
                        state: .active
                    )
                    palette.surfaceElevated.opacity(palette.isDark ? 0.78 : 0.84)
                }
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        isHighlighted ? palette.accentGold.opacity(0.68) : palette.goldHairline,
                        lineWidth: isHighlighted ? 1.0 : 0.75
                    )
            )
            .shadow(
                color: Color.black.opacity(palette.isDark ? 0.44 : 0.08),
                radius: 14,
                x: 0,
                y: 5
            )
    }
}

public extension View {
    /// Applies a floating OS-level Liquid Glass capsule (macOS 26 Tahoe) or brushed-gold specular glass pill (macOS 15 Sequoia).
    /// Reserved exclusively for floating navigation & chapter chrome—never for content cards.
    func atelierFloatingGlassCapsule(goldRimOpacity: Double = 0.42) -> some View {
        modifier(AtelierFloatingGlassCapsuleModifier(goldRimOpacity: goldRimOpacity))
    }

    /// Applies a crisp `3pt–4pt` architectural glass plinth for spatial globe cards & margin callouts.
    func atelierFloatingGlassPlinth(cornerRadius: CGFloat = 4, isHighlighted: Bool = false) -> some View {
        modifier(AtelierFloatingGlassPlinthModifier(cornerRadius: cornerRadius, isHighlighted: isHighlighted))
    }
}
