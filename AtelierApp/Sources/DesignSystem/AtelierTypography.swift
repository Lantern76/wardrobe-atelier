import SwiftUI
import AppKit
import CoreText

// MARK: - Offline Variable Editorial Font Triad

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
    // MARK: Display Serif (Newsreader / New York fallback)

    public static func serif(size: CGFloat, weight: Font.Weight = .semibold, relativeTo textStyle: Font.TextStyle = .title2) -> Font {
        if let name = AtelierFontRegistry.resolvedDisplaySerifName {
            return Font.custom(name, size: size, relativeTo: textStyle).weight(weight)
        }
        return Font.system(size: size, weight: weight, design: .serif)
    }

    public static var heroTitle: Font {
        serif(size: 26, weight: .semibold, relativeTo: .largeTitle)
    }

    public static var editorialTitle: Font {
        serif(size: 20, weight: .semibold, relativeTo: .title2)
    }

    public static var cardTitle: Font {
        serif(size: 16, weight: .semibold, relativeTo: .headline)
    }

    // MARK: Humanist Grotesque (Plus Jakarta Sans / SF Pro fallback)

    public static func sans(size: CGFloat, weight: Font.Weight = .regular, relativeTo textStyle: Font.TextStyle = .body) -> Font {
        if let name = AtelierFontRegistry.resolvedHumanistSansName {
            return Font.custom(name, size: size, relativeTo: textStyle).weight(weight)
        }
        return Font.system(size: size, weight: weight, design: .default)
    }

    public static var sectionEyebrow: Font {
        sans(size: 11, weight: .semibold, relativeTo: .caption2)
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
        sans(size: 12, weight: .regular, relativeTo: .caption)
    }

    public static var captionMedium: Font {
        sans(size: 12, weight: .medium, relativeTo: .caption)
    }

    public static var microBadge: Font {
        sans(size: 11, weight: .semibold, relativeTo: .caption2)
    }

    // MARK: Tabular-Nums Monospace (JetBrains Mono / SF Mono fallback)

    public static func mono(size: CGFloat, weight: Font.Weight = .medium, relativeTo textStyle: Font.TextStyle = .callout) -> Font {
        if let name = AtelierFontRegistry.resolvedMonoName {
            return Font.custom(name, size: size, relativeTo: textStyle).weight(weight).monospacedDigit()
        }
        return Font.system(size: size, weight: weight, design: .monospaced).monospacedDigit()
    }

    public static var kpiMetric: Font {
        serif(size: 28, weight: .bold, relativeTo: .title).monospacedDigit()
    }

    public static var ledgerNumber: Font {
        mono(size: 12.5, weight: .medium, relativeTo: .callout)
    }

    public static var monoSmall: Font {
        mono(size: 11, weight: .medium, relativeTo: .caption2)
    }
}
