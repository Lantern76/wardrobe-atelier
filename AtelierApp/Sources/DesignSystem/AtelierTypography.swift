import SwiftUI
import AppKit
import CoreText

// MARK: - Offline Variable Editorial Font Triad (Newsreader + Plus Jakarta Sans + JetBrains Mono)

public enum AtelierFontRegistry {
    private static let registerOnce: Void = {
        let fontFilenames = [
            "Newsreader-Variable",
            "PlusJakartaSans-Variable",
            "JetBrainsMono-Variable"
        ]
        for name in fontFilenames {
            let candidateURLs: [URL?] = [
                Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts"),
                Bundle.main.url(forResource: name, withExtension: "ttf")
            ]
            for case let url? in candidateURLs {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                break
            }
        }
    }()

    public static func ensureRegistered() {
        _ = registerOnce
    }

    public static let resolvedDisplaySerifName: String? = {
        ensureRegistered()
        let candidates = ["Newsreader", "Newsreader 16pt", "Newsreader16pt-Regular", "Fraunces"]
        return candidates.first { NSFont(name: $0, size: 16) != nil }
    }()

    public static let resolvedHumanistSansName: String? = {
        ensureRegistered()
        let candidates = ["Plus Jakarta Sans", "PlusJakartaSans-Regular"]
        return candidates.first { NSFont(name: $0, size: 14) != nil }
    }()

    public static let resolvedMonoName: String? = {
        ensureRegistered()
        let candidates = ["JetBrains Mono", "JetBrainsMono-Regular"]
        return candidates.first { NSFont(name: $0, size: 13) != nil }
    }()
}

public enum AtelierTypography {
    // MARK: Display Serif (Newsreader Light/Regular Optical Display & Italic Monograph)

    public static func serif(size: CGFloat, weight: Font.Weight = .regular, relativeTo textStyle: Font.TextStyle = .title2) -> Font {
        if let name = AtelierFontRegistry.resolvedDisplaySerifName {
            return Font.custom(name, size: size, relativeTo: textStyle).weight(weight)
        }
        return Font.system(size: size, weight: weight, design: .serif)
    }

    public static func serifItalic(size: CGFloat, weight: Font.Weight = .regular, relativeTo textStyle: Font.TextStyle = .body) -> Font {
        serif(size: size, weight: weight, relativeTo: textStyle).italic()
    }

    /// High-fashion editorial masthead / dossier title (30pt Regular/Light optical serif).
    public static var folioDisplayTitle: Font {
        serif(size: 30, weight: .regular, relativeTo: .largeTitle)
    }

    public static var heroTitle: Font {
        serif(size: 26, weight: .regular, relativeTo: .largeTitle)
    }

    public static var monographTitle: Font {
        serif(size: 22, weight: .regular, relativeTo: .title)
    }

    public static var editorialTitle: Font {
        serif(size: 19, weight: .medium, relativeTo: .title2)
    }

    public static var cardTitle: Font {
        serif(size: 15.5, weight: .medium, relativeTo: .headline)
    }

    // MARK: Architectural Humanist Grotesque (Plus Jakarta Sans)

    public static func sans(size: CGFloat, weight: Font.Weight = .regular, relativeTo textStyle: Font.TextStyle = .body) -> Font {
        if let name = AtelierFontRegistry.resolvedHumanistSansName {
            return Font.custom(name, size: size, relativeTo: textStyle).weight(weight)
        }
        return Font.system(size: size, weight: weight, design: .default)
    }

    public static var architecturalEyebrow: Font {
        sans(size: 10, weight: .medium, relativeTo: .caption2)
    }

    public static var sectionEyebrow: Font {
        sans(size: 10.5, weight: .medium, relativeTo: .caption2)
    }

    public static var body: Font {
        sans(size: 13, weight: .regular, relativeTo: .body)
    }

    public static var bodyMedium: Font {
        sans(size: 13, weight: .medium, relativeTo: .body)
    }

    public static var bodySemibold: Font {
        sans(size: 13, weight: .semibold, relativeTo: .body)
    }

    public static var caption: Font {
        sans(size: 11.5, weight: .regular, relativeTo: .caption)
    }

    public static var captionMedium: Font {
        sans(size: 11.5, weight: .medium, relativeTo: .caption)
    }

    public static var microBadge: Font {
        sans(size: 10.5, weight: .medium, relativeTo: .caption2)
    }

    // MARK: Tabular Archival Monospace (JetBrains Mono — Folio Indices, Coordinates & Calipers)

    public static func mono(size: CGFloat, weight: Font.Weight = .regular, relativeTo textStyle: Font.TextStyle = .callout) -> Font {
        if let name = AtelierFontRegistry.resolvedMonoName {
            return Font.custom(name, size: size, relativeTo: textStyle).weight(weight).monospacedDigit()
        }
        return Font.system(size: size, weight: weight, design: .monospaced).monospacedDigit()
    }

    public static var kpiMetric: Font {
        serif(size: 26, weight: .regular, relativeTo: .title).monospacedDigit()
    }

    public static var ledgerNumber: Font {
        mono(size: 12, weight: .regular, relativeTo: .callout)
    }

    public static var folioIndex: Font {
        mono(size: 10.5, weight: .regular, relativeTo: .caption2)
    }

    public static var monoSmall: Font {
        mono(size: 10.5, weight: .regular, relativeTo: .caption2)
    }
}
