import Foundation
import SwiftUI
import AppKit
import ImageIO
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Domain Enum Display & Formatting Extensions

public extension GarmentCategory {
    static let allOrder: [GarmentCategory] = [
        .shirts, .trousers, .footwear, .outerwear, .knitwear, .tailoring, .accessories, .other
    ]

    var displayLabel: String {
        switch self {
        case .shirts: return "Shirts"
        case .trousers: return "Trousers"
        case .footwear: return "Footwear"
        case .outerwear: return "Outerwear"
        case .knitwear: return "Knitwear"
        case .tailoring: return "Tailoring"
        case .accessories: return "Accessories"
        case .other: return "Other"
        }
    }

    var sfSymbol: String {
        switch self {
        case .shirts: return "tshirt"
        case .trousers: return "rectangle.split.2x1"
        case .footwear: return "shoe.2"
        case .outerwear: return "shield.lefthalf.filled"
        case .knitwear: return "sparkles"
        case .tailoring: return "briefcase"
        case .accessories: return "watch.analog"
        case .other: return "tag"
        }
    }

    static func fromLooseLabel(_ raw: String) -> GarmentCategory {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "shirts", "shirt", "dress shirts": return .shirts
        case "trousers", "pants", "chinos", "denim": return .trousers
        case "footwear", "shoes", "boots": return .footwear
        case "outerwear", "coats", "jackets": return .outerwear
        case "knitwear", "sweaters", "knits": return .knitwear
        case "tailoring", "suits", "blazers", "sportcoats": return .tailoring
        case "accessories", "leather goods", "ties", "belts": return .accessories
        default: return .other
        }
    }
}

public extension GarmentStatus {
    static let allOrder: [GarmentStatus] = [
        .owned, .inTransit, .watchlist, .archived
    ]

    var displayLabel: String {
        switch self {
        case .owned: return "Owned"
        case .inTransit: return "In Transit"
        case .watchlist: return "Watchlist"
        case .archived: return "Archived"
        }
    }

    var sortPriority: Int {
        switch self {
        case .inTransit: return 0
        case .owned: return 1
        case .watchlist: return 2
        case .archived: return 3
        }
    }

    static func fromLooseLabel(_ raw: String) -> GarmentStatus {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower == "in transit" || lower == "intransit" || lower == "shipping" {
            return .inTransit
        } else if lower == "watchlist" || lower == "wishlist" {
            return .watchlist
        } else if lower == "archived" || lower == "retired" || lower == "sold" {
            return .archived
        }
        return .owned
    }
}

public extension SeasonTag {
    static let allOrder: [SeasonTag] = [
        .allSeason, .fallWinter, .springSummer, .resort
    ]

    var displayLabel: String {
        switch self {
        case .allSeason: return "All-Season"
        case .springSummer: return "Spring / Summer"
        case .fallWinter: return "Fall / Winter"
        case .resort: return "Resort"
        }
    }

    static func fromLooseLabel(_ raw: String) -> SeasonTag {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.contains("fall") || lower.contains("autumn") || lower.contains("winter") {
            return .fallWinter
        } else if lower.contains("spring") || lower.contains("summer") {
            return .springSummer
        } else if lower.contains("resort") {
            return .resort
        }
        return .allSeason
    }
}

public extension CurrencyCode {
    static let allOrder: [CurrencyCode] = [
        .usd, .gbp, .eur, .jpy, .cad, .chf, .aud
    ]

    var isoCode: String {
        switch self {
        case .usd: return "USD"
        case .gbp: return "GBP"
        case .eur: return "EUR"
        case .jpy: return "JPY"
        case .cad: return "CAD"
        case .chf: return "CHF"
        case .aud: return "AUD"
        }
    }

    var symbol: String {
        switch self {
        case .usd: return "$"
        case .gbp: return "£"
        case .eur: return "€"
        case .jpy: return "¥"
        case .cad: return "CA$"
        case .chf: return "CHF "
        case .aud: return "A$"
        }
    }

    var minorUnitScale: Double {
        switch self {
        case .jpy: return 1.0
        default: return 100.0
        }
    }

    var approxUsdRate: Double {
        switch self {
        case .usd: return 1.0
        case .gbp: return 1.27
        case .eur: return 1.08
        case .jpy: return 0.0067
        case .cad: return 0.73
        case .chf: return 1.13
        case .aud: return 0.65
        }
    }

    func formatMinor(_ minor: Int64?) -> String {
        guard let minor = minor else { return "—" }
        let major = Double(minor) / minorUnitScale
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US")
        let fractionDigits = self == .jpy ? 0 : 2
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        let formatted = formatter.string(from: NSNumber(value: major)) ?? String(format: "%.\(fractionDigits)f", major)
        return "\(symbol)\(formatted)"
    }

    func majorToMinor(_ major: Double) -> Int64 {
        Int64((major * minorUnitScale).rounded())
    }

    func minorToMajor(_ minor: Int64) -> Double {
        Double(minor) / minorUnitScale
    }

    static func fromIso(_ raw: String) -> CurrencyCode {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "GBP": return .gbp
        case "EUR": return .eur
        case "JPY": return .jpy
        case "CAD": return .cad
        case "CHF": return .chf
        case "AUD": return .aud
        default: return .usd
        }
    }
}

public extension FabricType {
    var displayLabel: String {
        switch self {
        case .pebbleGrainCalf: return "Pebble Grain Calf"
        case .boxCalf: return "Box Calfskin"
        case .suede: return "Reverse Calf Suede"
        case .shellCordovan: return "Shell Cordovan"
        case .waxedCotton: return "Waxed Cotton"
        case .worstedWool: return "Worsted Wool"
        case .woolFlannel: return "Wool Flannel"
        case .selvedgeOxford: return "Selvedge Oxford"
        case .twillChino: return "Twill / Gabardine"
        case .linen: return "Irish / Belgian Linen"
        case .silk: return "Grenadine / Woven Silk"
        case .cashmereKnit: return "Cashmere / Merino Knit"
        case .denim: return "Selvedge Denim"
        case .custom: return "Heritage Textile"
        }
    }
}

public extension WeatherExposure {
    static let allOrder: [WeatherExposure] = [
        .clear, .rain, .snow, .humid
    ]

    var displayLabel: String {
        switch self {
        case .clear: return "Clear / Dry"
        case .rain: return "Rain / Wet Pavement"
        case .snow: return "Snow / Salt"
        case .humid: return "Humid"
        }
    }

    var sfSymbol: String {
        switch self {
        case .clear: return "sun.max"
        case .rain: return "cloud.rain"
        case .snow: return "snowflake"
        case .humid: return "humidity"
        }
    }
}

public struct VisionCutoutIngestionResult: Sendable {
    public let asset: MediaAsset
    public let primaryOklch: OklchColor?
    public let paletteOklch: [OklchColor]
}

// MARK: - Care Checklist Catalog (100% v1.0 Parity + Conditioning Intelligence)

public struct CareChecklistTask: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let isConditioning: Bool
}

public enum CareChecklistCatalog {
    public static func tasks(for category: GarmentCategory) -> [CareChecklistTask] {
        switch category {
        case .footwear:
            return [
                CareChecklistTask(id: "shoe-trees", label: "Insert cedar shoe trees after wear", isConditioning: false),
                CareChecklistTask(id: "horsehair-brush", label: "Brush off dust & grit with horsehair brush", isConditioning: false),
                CareChecklistTask(id: "condition-leather", label: "Condition grain / calfskin & edge dressing", isConditioning: true),
                CareChecklistTask(id: "sole-check", label: "Inspect welt, heel taps & tread wear", isConditioning: false)
            ]
        case .trousers:
            return [
                CareChecklistTask(id: "hang-clips", label: "Hang cleanly along crease on trouser bar", isConditioning: false),
                CareChecklistTask(id: "garment-brush", label: "Brush wool / chino nap before storage", isConditioning: false),
                CareChecklistTask(id: "steam-press", label: "Light steam to release knee/seat wrinkles", isConditioning: false)
            ]
        case .shirts:
            return [
                CareChecklistTask(id: "collar-check", label: "Pre-treat collar & cuffs before cold wash", isConditioning: false),
                CareChecklistTask(id: "hang-dry", label: "Reshape collar roll & hang dry off dryer", isConditioning: false),
                CareChecklistTask(id: "press-placket", label: "Steam or iron placket & cuffs", isConditioning: false)
            ]
        case .outerwear:
            return [
                CareChecklistTask(id: "air-out", label: "Air out 24h on wide-shoulder hanger", isConditioning: false),
                CareChecklistTask(id: "brush-wax", label: "Brush dry mud or reproof waxed cotton / collar", isConditioning: true),
                CareChecklistTask(id: "pocket-empty", label: "Empty pockets to prevent fabric sag", isConditioning: false)
            ]
        default:
            return [
                CareChecklistTask(id: "air-out", label: "Air out 24h before returning to closet", isConditioning: false),
                CareChecklistTask(id: "brush-steam", label: "Brush or steam fabric gently", isConditioning: false),
                CareChecklistTask(id: "storage-check", label: "Store on wide-shoulder hanger or folded flat", isConditioning: false)
            ]
        }
    }
}

// MARK: - Item Financial & Carrier Helpers

public extension ItemRecord {
    var effectiveLandedMinor: Int64? {
        if let computed = financials.computedLandedMinor {
            return computed
        }
        guard let base = financials.priceMinor else { return nil }
        let ship = financials.shippingMinor ?? 0
        var total = base + ship
        if let dutyUsd = financials.dutyUsdMinor, dutyUsd > 0 {
            if financials.currency == .usd {
                total += dutyUsd
            } else {
                let usdDollars = Double(dutyUsd) / 100.0
                let convertedMajor = usdDollars / financials.currency.approxUsdRate
                total += financials.currency.majorToMinor(convertedMajor)
            }
        }
        return total
    }

    var retailSavingsMinor: Int64? {
        guard let price = financials.priceMinor,
              let retail = financials.retailPriceMinor,
              retail > price else {
            return nil
        }
        return retail - price
    }

    var costPerWearMinor: Int64? {
        guard wearCount > 0, let landed = effectiveLandedMinor ?? financials.priceMinor, landed > 0 else {
            return nil
        }
        return landed / Int64(wearCount)
    }

    var approxUsdValue: Double {
        guard let minor = effectiveLandedMinor ?? financials.priceMinor else { return -1.0 }
        return financials.currency.minorToMajor(minor) * financials.currency.approxUsdRate
    }

    var resolvedTrackingURL: URL? {
        if let explicit = shipment.trackingUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
           !explicit.isEmpty,
           (explicit.lowercased().hasPrefix("http://") || explicit.lowercased().hasPrefix("https://")),
           let url = URL(string: explicit) {
            return url
        }
        let codeRaw = shipment.tracking.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !codeRaw.isEmpty, codeRaw != "—", !codeRaw.uppercased().hasPrefix("DEMO") else {
            return nil
        }
        guard let encoded = codeRaw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return nil
        }
        let carrierLower = shipment.carrier.lowercased()
        let urlString: String?
        if carrierLower.contains("ups") {
            urlString = "https://www.ups.com/track?tracknum=\(encoded)"
        } else if carrierLower.contains("dhl") {
            urlString = "https://www.dhl.com/us-en/home/tracking/tracking-express.html?submit=1&tracking-id=\(encoded)"
        } else if carrierLower.contains("fedex") {
            urlString = "https://www.fedex.com/fedextrack/?trknbr=\(encoded)"
        } else if carrierLower.contains("usps") {
            urlString = "https://tools.usps.com/go/TrackConfirmAction?tLabels=\(encoded)"
        } else if carrierLower.contains("royal mail") {
            urlString = "https://www.royalmail.com/track-your-item#/tracking-results/\(encoded)"
        } else {
            urlString = nil
        }
        return urlString.flatMap(URL.init(string:))
    }

    var primaryMediaAsset: MediaAsset? {
        if let cutout = media.first(where: { $0.role == .cutout || $0.cutoutHash != nil }) {
            return cutout
        }
        return media.first(where: { $0.role == .primary }) ?? media.first
    }
}

// MARK: - Off-Main-Thread 120Hz Mipmap Image Decoder & NSCache

public final class AtelierMipmapImageCache: @unchecked Sendable {
    public static let shared = AtelierMipmapImageCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 450
        cache.totalCostLimit = 192 * 1024 * 1024 // 192 MB decoded bitmap budget
    }

    public func cachedImage(forKey key: String) -> NSImage? {
        cache.object(forKey: key as NSString)
    }

    public func decodeImageOffMainThread(filePath: String, cacheKey: String, maxPixelSize: Int) async -> NSImage? {
        if let hit = cachedImage(forKey: cacheKey) {
            return hit
        }

        let decoded: NSImage? = await Task.detached(priority: .userInitiated) {
            let url = URL(fileURLWithPath: filePath)
            guard FileManager.default.fileExists(atPath: url.path) else {
                return nil
            }
            let sourceOptions: [CFString: Any] = [
                kCGImageSourceShouldCache: false
            ]
            guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
                return NSImage(contentsOf: url)
            }
            let downsampleOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(128, maxPixelSize)
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary) else {
                return NSImage(contentsOf: url)
            }
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }.value

        if let image = decoded {
            let approxBytes = Int(image.size.width * image.size.height * 4)
            cache.setObject(image, forKey: cacheKey as NSString, cost: max(1, approxBytes))
        }
        return decoded
    }

    public func removeAll() {
        cache.removeAllObjects()
    }
}

// MARK: - Navigation, Layout & Presentation Models

public enum AtelierSection: String, CaseIterable, Identifiable, Sendable {
    case closet = "closet"
    case shipments = "shipments"
    case analytics = "analytics"
    case sizingAndOutfits = "sizing"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .closet: return "Overview & Closet"
        case .shipments: return "Shipments"
        case .analytics: return "Analytics"
        case .sizingAndOutfits: return "Sizing & Outfits"
        }
    }

    public var shortcutHint: String {
        switch self {
        case .closet: return "⌘1"
        case .shipments: return "⌘2"
        case .analytics: return "⌘3"
        case .sizingAndOutfits: return "⌘4"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .closet: return "square.grid.2x2"
        case .shipments: return "shippingbox"
        case .analytics: return "chart.pie"
        case .sizingAndOutfits: return "ruler"
        }
    }
}

public enum ClosetLayoutMode: String, CaseIterable, Identifiable, Sendable {
    case editorialMasonry = "masonry"
    case galleryGrid = "grid"
    case compactLedger = "ledger"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .editorialMasonry: return "Masonry"
        case .galleryGrid: return "Grid"
        case .compactLedger: return "Ledger"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .editorialMasonry: return "rectangle.3.group"
        case .galleryGrid: return "square.grid.2x2"
        case .compactLedger: return "list.bullet.rectangle"
        }
    }
}

public enum ClosetSortOption: String, CaseIterable, Identifiable, Sendable {
    case status = "status"
    case name = "name"
    case brand = "brand"
    case mostWorn = "wears"
    case priceHighToLow = "priceDesc"
    case lowestCpw = "lowestCpw"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .status: return "Sort: Status"
        case .name: return "Sort: Name (A–Z)"
        case .brand: return "Sort: Brand"
        case .mostWorn: return "Sort: Most Worn"
        case .priceHighToLow: return "Sort: Price (High–Low)"
        case .lowestCpw: return "Sort: Best CPW"
        }
    }
}

public enum GarmentEditorMode: Identifiable {
    case create(presetStatus: GarmentStatus?)
    case edit(ItemRecord)

    public var id: String {
        switch self {
        case .create(let status):
            return "create-\(status?.displayLabel ?? "default")"
        case .edit(let record):
            return "edit-\(record.id)"
        }
    }
}

public struct AtelierToast: Identifiable {
    public let id: UUID
    public let message: String
    public let undoTitle: String?
    public let undoAction: (@MainActor () -> Void)?

    public init(
        id: UUID = UUID(),
        message: String,
        undoTitle: String? = nil,
        undoAction: (@MainActor () -> Void)? = nil
    ) {
        self.id = id
        self.message = message
        self.undoTitle = undoTitle
        self.undoAction = undoAction
    }
}

// MARK: - Main-Actor AtelierStore Coordinator

@MainActor
public final class AtelierStore: ObservableObject {
    public let appSupportRootURL: URL
    public let vaultRootURL: URL
    public let legacyV1JsonURL: URL
    public private(set) var engine: AtelierVaultEngine?

    // Core Vault State
    @Published public private(set) var items: [ItemRecord] = []
    @Published public private(set) var sizes: [SizingProfile] = []
    @Published public private(set) var outfits: [SpatialOutfit] = []
    @Published public private(set) var analyticsSnapshot: WardrobeAnalyticsSnapshot?
    @Published public private(set) var heritageLasts: [LastGeometrySpec] = []
    @Published public private(set) var startupErrorMessage: String?

    // Workspace & Filter State
    @Published public var activeSection: AtelierSection = .closet
    @Published public var layoutMode: ClosetLayoutMode = .editorialMasonry
    @Published public var sortOption: ClosetSortOption = .status
    @Published public var selectedCategory: GarmentCategory? = nil
    @Published public var selectedStatus: GarmentStatus? = nil
    @Published public var selectedSeason: SeasonTag? = nil
    @Published public var favoritesOnly: Bool = false
    @Published public var searchQuery: String = ""
    @Published public var searchFocusToken: UUID = UUID()

    // Closet Time Scrubber State
    @Published public var isTimeScrubbing: Bool = false
    @Published public var scrubTimestampMs: Int64 = AtelierStore.currentTimestampMs()
    @Published public private(set) var scrubbedItems: [ItemRecord] = []

    // Modal, Inspection Drawer & Appearance State
    @Published public var inspectedItemId: String? = nil
    @Published public var activeEditorMode: GarmentEditorMode? = nil
    @Published public var isVaultSheetPresented: Bool = false
    @Published public var activeToast: AtelierToast? = nil
    @Published public var pendingContinuityPayload: ContinuityCapturePayload? = nil
    @Published public var appearanceMode: AtelierAppearanceMode {
        didSet {
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: Self.appearanceDefaultsKey)
        }
    }

    private var toastDismissTask: Task<Void, Never>?
    private static let appearanceDefaultsKey = "com.wardrobeatelier.appearanceMode"
    private static let firstLaunchSeededKey = "com.wardrobeatelier.v2FirstLaunchSeeded"

    public init(customAppSupportDirectory: URL? = nil) {
        let baseSupport = customAppSupportDirectory ?? (
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        )
        let appRoot = baseSupport.appendingPathComponent("com.wardrobeatelier.app", isDirectory: true)
        let vaultDir = appRoot.appendingPathComponent("v2_vault", isDirectory: true)
        let legacyJson = appRoot.appendingPathComponent("wardrobe.json", isDirectory: false)

        self.appSupportRootURL = appRoot
        self.vaultRootURL = vaultDir
        self.legacyV1JsonURL = legacyJson

        if let storedRaw = UserDefaults.standard.string(forKey: Self.appearanceDefaultsKey),
           let mode = AtelierAppearanceMode(rawValue: storedRaw) {
            self.appearanceMode = mode
        } else {
            self.appearanceMode = .system
        }

        bootstrapVault()
    }

    // MARK: - Vault Bootstrap & Automatic v1.0 -> v2.0 Migration

    private func bootstrapVault() {
        do {
            try FileManager.default.createDirectory(at: vaultRootURL, withIntermediateDirectories: true)
            let openedEngine = try AtelierVaultEngine.open(vaultRootDir: vaultRootURL.path)
            self.engine = openedEngine
            self.heritageLasts = openedEngine.listHeritageLasts()

            // 1. Automatic non-destructive migration of v1.0 wardrobe.json if present
            var migratedFromV1 = false
            if FileManager.default.fileExists(atPath: legacyV1JsonURL.path) {
                if let report = try? openedEngine.migrateLegacyV1IfPresent(legacyJsonPath: legacyV1JsonURL.path),
                   report.migrated {
                    migratedFromV1 = true
                    presentToast("Migrated \(report.itemsMigrated) pieces from v1.0 vault")
                }
            }

            // 2. Seed demo closet on clean first launch if vault is empty
            let currentItems = (try? openedEngine.listItems()) ?? []
            let alreadySeededOnce = UserDefaults.standard.bool(forKey: Self.firstLaunchSeededKey)
            if currentItems.isEmpty && !migratedFromV1 && !alreadySeededOnce {
                let seededCount = (try? openedEngine.seedDemoClosetIfEmpty()) ?? 0
                if seededCount == 0 {
                    // Fallback seed if core demo seeder returned 0
                    seedBuiltinSampleRecords(using: openedEngine)
                }
                UserDefaults.standard.set(true, forKey: Self.firstLaunchSeededKey)
            } else if !currentItems.isEmpty && !alreadySeededOnce {
                UserDefaults.standard.set(true, forKey: Self.firstLaunchSeededKey)
            }

            reloadAllVaultState()
        } catch {
            self.startupErrorMessage = error.localizedDescription
        }
    }

    public func reloadAllVaultState() {
        guard let engine = engine else { return }
        do {
            self.items = try engine.listItems()
            self.sizes = try engine.listSizes()
            self.outfits = try engine.listOutfits()
            self.analyticsSnapshot = try? engine.computeAnalytics(asOfTimestampMs: nil)
            if isTimeScrubbing {
                self.scrubbedItems = (try? engine.scrubClosetAt(asOfTimestampMs: scrubTimestampMs)) ?? items
            }
        } catch {
            presentToast("Vault read warning: \(error.localizedDescription)")
        }
    }

    // MARK: - Computed Wardrobe Views & Filters

    public var displayedItemsSource: [ItemRecord] {
        isTimeScrubbing ? scrubbedItems : items
    }

    public var inspectedItem: ItemRecord? {
        guard let id = inspectedItemId else { return nil }
        return displayedItemsSource.first(where: { $0.id == id }) ?? items.first(where: { $0.id == id })
    }

    public var filteredClosetItems: [ItemRecord] {
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return displayedItemsSource
            .filter { item in
                if let category = selectedCategory, item.category != category { return false }
                if let status = selectedStatus, item.status != status { return false }
                if let season = selectedSeason, item.season != season { return false }
                if favoritesOnly && !item.favorite { return false }
                if !trimmedQuery.isEmpty {
                    let haystack = [
                        item.name,
                        item.brand,
                        item.category.displayLabel,
                        item.sizeLabel,
                        item.material.colorName,
                        item.material.fabricType.displayLabel,
                        item.shipment.orderRef,
                        item.shipment.tracking,
                        item.shipment.carrier,
                        item.notes
                    ]
                    .joined(separator: " ")
                    .lowercased()
                    if !haystack.contains(trimmedQuery) {
                        return false
                    }
                }
                return true
            }
            .sorted { lhs, rhs in
                switch sortOption {
                case .name:
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                case .brand:
                    let cmp = lhs.brand.localizedCaseInsensitiveCompare(rhs.brand)
                    if cmp != .orderedSame { return cmp == .orderedAscending }
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                case .mostWorn:
                    if lhs.wearCount != rhs.wearCount { return lhs.wearCount > rhs.wearCount }
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                case .priceHighToLow:
                    if lhs.approxUsdValue != rhs.approxUsdValue { return lhs.approxUsdValue > rhs.approxUsdValue }
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                case .lowestCpw:
                    let lCpw = lhs.costPerWearMinor.map { Double($0) / lhs.financials.currency.minorUnitScale * lhs.financials.currency.approxUsdRate } ?? Double.greatestFiniteMagnitude
                    let rCpw = rhs.costPerWearMinor.map { Double($0) / rhs.financials.currency.minorUnitScale * rhs.financials.currency.approxUsdRate } ?? Double.greatestFiniteMagnitude
                    if lCpw != rCpw { return lCpw < rCpw }
                    return lhs.wearCount > rhs.wearCount
                case .status:
                    if lhs.status.sortPriority != rhs.status.sortPriority {
                        return lhs.status.sortPriority < rhs.status.sortPriority
                    }
                    let lhsHasMedia = !lhs.media.isEmpty
                    let rhsHasMedia = !rhs.media.isEmpty
                    if lhsHasMedia != rhsHasMedia {
                        return lhsHasMedia && !rhsHasMedia
                    }
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                }
            }
    }

    public var hasActiveFilters: Bool {
        selectedCategory != nil
            || selectedStatus != nil
            || selectedSeason != nil
            || favoritesOnly
            || !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func resetFilters() {
        selectedCategory = nil
        selectedStatus = nil
        selectedSeason = nil
        favoritesOnly = false
        searchQuery = ""
    }

    public var inTransitItemsCount: Int {
        items.filter { $0.status == .inTransit }.count
    }

    public var ownedItemsCount: Int {
        displayedItemsSource.filter { $0.status == .owned }.count
    }

    public var watchlistItemsCount: Int {
        displayedItemsSource.filter { $0.status == .watchlist }.count
    }

    public var totalLoggedWearsCount: Int {
        displayedItemsSource.reduce(0) { $0 + Int($1.wearCount) }
    }

    public var earliestTimelineTimestampMs: Int64 {
        let now = Self.currentTimestampMs()
        let sixMonthsAgo = now - Int64(180) * 86_400_000
        let minItemCreated = items.map(\.createdAtMs).filter { $0 > 0 }.min() ?? sixMonthsAgo
        return min(minItemCreated, sixMonthsAgo)
    }

    // MARK: - Multi-Currency Financial Summary

    public struct VerifiedFinancialSummary {
        public let spendByCurrency: [(CurrencyCode, Int64)]
        public let savingsByCurrency: [(CurrencyCode, Int64)]
        public let dutiesAndShippingByCurrency: [(CurrencyCode, Int64)]

        public var formattedVerifiedSpend: String {
            Self.joinCurrencyPairs(spendByCurrency, fallback: "$0.00")
        }

        public var formattedRetailSavings: String {
            Self.joinCurrencyPairs(savingsByCurrency, fallback: "")
        }

        public var formattedDutiesAndShipping: String {
            Self.joinCurrencyPairs(dutiesAndShippingByCurrency, fallback: "$0.00")
        }

        public static func joinCurrencyPairs(_ pairs: [(CurrencyCode, Int64)], fallback: String) -> String {
            let nonZero = pairs.filter { $0.1 > 0 }
            guard !nonZero.isEmpty else { return fallback }
            return nonZero.map { $0.0.formatMinor($0.1) }.joined(separator: " + ")
        }
    }

    public func computeVerifiedFinancialSummary(for subset: [ItemRecord]? = nil) -> VerifiedFinancialSummary {
        let source = subset ?? displayedItemsSource
        var spend: [CurrencyCode: Int64] = [:]
        var savings: [CurrencyCode: Int64] = [:]
        var shipDuty: [CurrencyCode: Int64] = [:]

        for item in source where item.status != .watchlist {
            let cur = item.financials.currency
            if let price = item.financials.priceMinor, price > 0 {
                spend[cur, default: 0] += price
                if let retail = item.financials.retailPriceMinor, retail > price {
                    savings[cur, default: 0] += (retail - price)
                }
            }
            if let ship = item.financials.shippingMinor, ship > 0 {
                spend[cur, default: 0] += ship
                shipDuty[cur, default: 0] += ship
            }
            if let dutyUsd = item.financials.dutyUsdMinor, dutyUsd > 0 {
                spend[.usd, default: 0] += dutyUsd
                shipDuty[.usd, default: 0] += dutyUsd
            }
        }

        let orderedSpend = CurrencyCode.allOrder.compactMap { code -> (CurrencyCode, Int64)? in
            guard let v = spend[code], v > 0 else { return nil }
            return (code, v)
        }
        let orderedSavings = CurrencyCode.allOrder.compactMap { code -> (CurrencyCode, Int64)? in
            guard let v = savings[code], v > 0 else { return nil }
            return (code, v)
        }
        let orderedShipDuty = CurrencyCode.allOrder.compactMap { code -> (CurrencyCode, Int64)? in
            guard let v = shipDuty[code], v > 0 else { return nil }
            return (code, v)
        }

        return VerifiedFinancialSummary(
            spendByCurrency: orderedSpend,
            savingsByCurrency: orderedSavings,
            dutiesAndShippingByCurrency: orderedShipDuty
        )
    }

    // MARK: - Closet Time Scrubber

    public func setTimeScrubber(enabled: Bool, timestampMs: Int64? = nil) {
        isTimeScrubbing = enabled
        if let ts = timestampMs {
            scrubTimestampMs = ts
        } else if !enabled {
            scrubTimestampMs = Self.currentTimestampMs()
        }

        guard enabled, let engine = engine else {
            scrubbedItems = []
            return
        }
        if let replayed = try? engine.scrubClosetAt(asOfTimestampMs: scrubTimestampMs) {
            scrubbedItems = replayed
        } else {
            scrubbedItems = items.filter { $0.createdAtMs <= scrubTimestampMs }
        }
    }

    // MARK: - Image Resolution & Off-Main-Thread Mipmap Loading

    public func loadThumbnail(for asset: MediaAsset, preferredWidthPx: UInt32) async -> NSImage? {
        let hashToResolve = asset.cutoutHash ?? asset.blake3Hash
        let cacheKey = "\(hashToResolve)@\(preferredWidthPx)"
        if let hit = AtelierMipmapImageCache.shared.cachedImage(forKey: cacheKey) {
            return hit
        }

        var candidatePaths: [String] = []
        if let engine = engine,
           let resolved = try? engine.resolveBlobPath(blake3Hash: hashToResolve, preferredWidthPx: preferredWidthPx) {
            candidatePaths.append(resolved)
        }
        if let cutoutPath = asset.cutoutPath, !cutoutPath.isEmpty {
            candidatePaths.append(resolvePathAgainstVault(cutoutPath))
        }
        if let bestTier = asset.mipmaps
            .sorted(by: { abs(Int($0.widthPx) - Int(preferredWidthPx)) < abs(Int($1.widthPx) - Int(preferredWidthPx)) })
            .first {
            candidatePaths.append(resolvePathAgainstVault(bestTier.relativePath))
        }
        if !asset.originalPath.isEmpty {
            candidatePaths.append(resolvePathAgainstVault(asset.originalPath))
        }

        for path in candidatePaths {
            if let decoded = await AtelierMipmapImageCache.shared.decodeImageOffMainThread(
                filePath: path,
                cacheKey: cacheKey,
                maxPixelSize: Int(preferredWidthPx)
            ) {
                return decoded
            }
        }
        return nil
    }

    private func resolvePathAgainstVault(_ rawPath: String) -> String {
        if rawPath.hasPrefix("/") {
            return rawPath
        }
        return vaultRootURL.appendingPathComponent(rawPath).path
    }

    // MARK: - Item CRUD, Wear Logging, Care & Provenance Actions

    public func openInspectionDrawer(for itemId: String) {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
            inspectedItemId = itemId
        }
        AtelierHaptics.drawerTransition()
    }

    public func closeInspectionDrawer() {
        guard inspectedItemId != nil else { return }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            inspectedItemId = nil
        }
        AtelierHaptics.drawerTransition()
    }

    public func logWear(for itemId: String, weather: WeatherExposure = .clear) {
        guard let engine = engine,
              let previous = items.first(where: { $0.id == itemId }) else { return }
        do {
            let nowMs = Self.currentTimestampMs()
            var updated = try engine.logWear(
                itemId: itemId,
                outfitId: nil,
                weather: weather,
                timestampMs: nowMs
            )
            if updated.lastWornLabel == nil || updated.lastWornLabel?.isEmpty == true {
                updated.lastWornLabel = Self.formattedTodayLabel()
                updated = try engine.upsertItem(item: updated)
            }
            AtelierHaptics.wearLogged()
            reloadAllVaultState()
            presentToast("Logged wear #\(updated.wearCount) for \(updated.name)", undoTitle: "Undo") { [weak self] in
                guard let self, let engine = self.engine else { return }
                _ = try? engine.upsertItem(item: previous)
                self.reloadAllVaultState()
            }
        } catch {
            presentToast("Could not log wear: \(error.localizedDescription)")
        }
    }

    public func decrementWear(for itemId: String) {
        guard let engine = engine,
              var item = items.first(where: { $0.id == itemId }),
              item.wearCount > 0 else { return }
        item.wearCount -= 1
        if item.wearCount == 0 {
            item.lastWornMs = nil
            item.lastWornLabel = nil
        }
        item.updatedAtMs = Self.currentTimestampMs()
        do {
            _ = try engine.upsertItem(item: item)
            AtelierHaptics.wearLogged()
            reloadAllVaultState()
            presentToast("Updated wears to \(item.wearCount) for \(item.name)")
        } catch {
            presentToast("Could not adjust wears: \(error.localizedDescription)")
        }
    }

    public func toggleFavorite(for itemId: String) {
        guard let engine = engine,
              var item = items.first(where: { $0.id == itemId }) else { return }
        item.favorite.toggle()
        item.updatedAtMs = Self.currentTimestampMs()
        do {
            _ = try engine.upsertItem(item: item)
            AtelierHaptics.drawerTransition()
            reloadAllVaultState()
        } catch {
            presentToast("Could not update favorite: \(error.localizedDescription)")
        }
    }

    public func toggleCareTask(for itemId: String, task: CareChecklistTask) {
        guard let engine = engine,
              var item = items.first(where: { $0.id == itemId }) else { return }
        let alreadyDone = item.care.completedTaskIds.contains(task.id)
        let nowMs = Self.currentTimestampMs()

        do {
            if alreadyDone {
                item.care.completedTaskIds.removeAll { $0 == task.id }
                item.updatedAtMs = nowMs
                _ = try engine.upsertItem(item: item)
            } else {
                _ = try engine.completeCareTask(
                    itemId: itemId,
                    taskId: task.id,
                    isConditioning: task.isConditioning,
                    timestampMs: nowMs
                )
            }
            AtelierHaptics.careTaskCompleted()
            reloadAllVaultState()
        } catch {
            presentToast("Could not update care task: \(error.localizedDescription)")
        }
    }

    public func markItemsDelivered(_ itemIds: [String], toastLabel: String? = nil) {
        guard let engine = engine else { return }
        let targets = items.filter { itemIds.contains($0.id) && $0.status != .owned }
        guard !targets.isEmpty else { return }

        let previousSnapshots = targets
        let nowMs = Self.currentTimestampMs()
        do {
            for var item in targets {
                item.status = .owned
                item.updatedAtMs = nowMs
                _ = try engine.upsertItem(item: item)
            }
            AtelierHaptics.deliveryMarked()
            reloadAllVaultState()
            let msg = toastLabel ?? (targets.count == 1
                ? "Moved \"\(targets[0].name)\" to your Closet"
                : "Marked \(targets.count) pieces as delivered")
            presentToast(msg, undoTitle: "Undo") { [weak self] in
                guard let self, let engine = self.engine else { return }
                for prev in previousSnapshots {
                    _ = try? engine.upsertItem(item: prev)
                }
                self.reloadAllVaultState()
            }
        } catch {
            presentToast("Could not update delivery status: \(error.localizedDescription)")
        }
    }

    public func revertShipmentToInTransit(_ itemIds: [String], orderRef: String) {
        guard let engine = engine else { return }
        let targets = items.filter { itemIds.contains($0.id) }
        let nowMs = Self.currentTimestampMs()
        for var item in targets {
            item.status = .inTransit
            item.updatedAtMs = nowMs
            _ = try? engine.upsertItem(item: item)
        }
        reloadAllVaultState()
        presentToast("Reverted \(orderRef) back to In Transit")
    }

    public func saveItem(_ record: ItemRecord, isNew: Bool) {
        guard let engine = engine else { return }
        do {
            let saved = try engine.upsertItem(item: record)
            reloadAllVaultState()
            presentToast(isNew ? "Added \"\(saved.name)\" to wardrobe" : "Updated \"\(saved.name)\"")
        } catch {
            presentToast("Failed to save piece: \(error.localizedDescription)")
        }
    }

    public func deleteItem(id: String) {
        guard let engine = engine,
              let removed = items.first(where: { $0.id == id }) else { return }
        do {
            if inspectedItemId == id {
                inspectedItemId = nil
            }
            _ = try engine.deleteItem(itemId: id)
            reloadAllVaultState()
            presentToast("Removed \"\(removed.name)\"", undoTitle: "Undo") { [weak self] in
                guard let self, let engine = self.engine else { return }
                _ = try? engine.upsertItem(item: removed)
                self.reloadAllVaultState()
            }
        } catch {
            presentToast("Failed to delete piece: \(error.localizedDescription)")
        }
    }

    public func ingestMedia(from fileURL: URL, role: MediaRole = .primary) throws -> MediaAsset {
        guard let engine = engine else {
            throw NSError(domain: "AtelierStore", code: 1, userInfo: [NSLocalizedDescriptionKey: "Vault engine unavailable"])
        }
        let didStartScope = fileURL.startAccessingSecurityScopedResource()
        defer {
            if didStartScope {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }
        return try engine.ingestMediaFile(
            sourceFilePath: fileURL.path,
            role: role,
            capturedAtMs: Self.currentTimestampMs()
        )
    }

    /// Stages a security-scoped file URL to a local temporary path so asynchronous Apple Vision
    /// tasks retain deterministic read access after the picker callback completes.
    private func stageAccessibleFileCopy(for fileURL: URL) throws -> URL {
        let didStartScope = fileURL.startAccessingSecurityScopedResource()
        defer {
            if didStartScope {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }
        let stageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WardrobeAtelierStaging", isDirectory: true)
        try FileManager.default.createDirectory(at: stageDir, withIntermediateDirectories: true)
        let ext = fileURL.pathExtension.isEmpty ? "img" : fileURL.pathExtension
        let stagedURL = stageDir.appendingPathComponent("staged-\(UUID().uuidString).\(ext)")
        try FileManager.default.copyItem(at: fileURL, to: stagedURL)
        return stagedURL
    }

    public func ingestPhotoWithVisionCutout(
        from fileURL: URL,
        role: MediaRole = .primary
    ) async throws -> VisionCutoutIngestionResult {
        guard let engine = engine else {
            throw NSError(domain: "AtelierStore", code: 1, userInfo: [NSLocalizedDescriptionKey: "Vault engine unavailable"])
        }
        let stagedURL = try stageAccessibleFileCopy(for: fileURL)
        defer {
            try? FileManager.default.removeItem(at: stagedURL)
        }

        let baseAsset = try engine.ingestMediaFile(
            sourceFilePath: stagedURL.path,
            role: role,
            capturedAtMs: Self.currentTimestampMs()
        )

        if let cutout = try? await Tier0VisionPipeline.extractForegroundCutoutAndPalette(from: stagedURL) {
            let finalAsset = (try? engine.attachCutoutToMedia(
                originalBlake3Hash: baseAsset.blake3Hash,
                cutoutFilePath: cutout.cutoutPngURL.path
            )) ?? baseAsset
            return VisionCutoutIngestionResult(
                asset: finalAsset,
                primaryOklch: cutout.primaryOklch,
                paletteOklch: cutout.paletteOklch
            )
        }

        return VisionCutoutIngestionResult(
            asset: baseAsset,
            primaryOklch: nil,
            paletteOklch: []
        )
    }

    public func attachPhoto(to itemId: String, fileURL: URL) {
        Task { @MainActor in
            await attachPhotoWithVisionCutout(to: itemId, fileURL: fileURL)
        }
    }

    public func attachPhotoWithVisionCutout(to itemId: String, fileURL: URL) async {
        guard let engine = engine,
              items.contains(where: { $0.id == itemId }) else { return }
        do {
            let result = try await ingestPhotoWithVisionCutout(from: fileURL, role: .primary)
            guard var latestItem = items.first(where: { $0.id == itemId }) else { return }
            latestItem.media.insert(result.asset, at: 0)
            if let primary = result.primaryOklch {
                latestItem.material.oklchPrimary = primary
                if !result.paletteOklch.isEmpty {
                    latestItem.material.oklchPalette = result.paletteOklch
                }
            }
            latestItem.updatedAtMs = Self.currentTimestampMs()
            _ = try engine.upsertItem(item: latestItem)
            reloadAllVaultState()
            let suffix = result.primaryOklch != nil ? " with foreground cutout & OKLCH palette" : ""
            presentToast("Added photo\(suffix) to \"\(latestItem.name)\"")
        } catch {
            presentToast("Photo ingestion failed: \(error.localizedDescription)")
        }
    }

    public func addPatinaPhoto(
        to itemId: String,
        fileURL: URL,
        homographyDx: Float = 0,
        homographyDy: Float = 0,
        homographyRotationRad: Float = 0
    ) {
        guard let engine = engine,
              var item = items.first(where: { $0.id == itemId }) else { return }
        do {
            var asset = try ingestMedia(from: fileURL, role: .patina)
            asset.homographyDx = homographyDx
            asset.homographyDy = homographyDy
            asset.homographyRotationRad = homographyRotationRad
            item.media.append(asset)
            item.updatedAtMs = Self.currentTimestampMs()
            _ = try engine.upsertItem(item: item)
            AtelierHaptics.careTaskCompleted()
            reloadAllVaultState()
            presentToast("Logged Chrono-Patina snapshot for \"\(item.name)\"")
        } catch {
            presentToast("Patina photo ingestion failed: \(error.localizedDescription)")
        }
    }

    public func recognizeReceiptOrCareTagScoped(from fileURL: URL) async throws -> ExtractedReceiptMetadata {
        let stagedURL = try stageAccessibleFileCopy(for: fileURL)
        defer {
            try? FileManager.default.removeItem(at: stagedURL)
        }
        return try await Tier0VisionPipeline.recognizeReceiptOrCareTag(from: stagedURL)
    }

    public func scanAndApplyReceiptOrCareTag(to itemId: String, from fileURL: URL) async {
        guard let engine = engine,
              items.contains(where: { $0.id == itemId }) else { return }
        do {
            let meta = try await recognizeReceiptOrCareTagScoped(from: fileURL)
            guard var item = items.first(where: { $0.id == itemId }) else { return }

            if let iso = meta.currencyIso, !iso.isEmpty {
                item.financials.currency = CurrencyCode.fromIso(iso)
            }
            let cur = item.financials.currency
            if let p = meta.price {
                item.financials.priceMinor = cur.majorToMinor(Double(p))
            }
            if let rp = meta.retailPrice {
                item.financials.retailPriceMinor = cur.majorToMinor(Double(rp))
            }
            if let sc = meta.shippingCost {
                item.financials.shippingMinor = cur.majorToMinor(Double(sc))
            }
            if let duty = meta.dutyUsd {
                item.financials.dutyUsdMinor = CurrencyCode.usd.majorToMinor(Double(duty))
            }
            item.financials.computedLandedMinor = item.effectiveLandedMinor

            if let ref = meta.orderRef, !ref.isEmpty {
                item.shipment.orderRef = ref
            }
            if let car = meta.carrier, !car.isEmpty {
                item.shipment.carrier = car
            }
            if let trk = meta.tracking, !trk.isEmpty {
                item.shipment.tracking = trk
            }
            if let fiber = meta.fiberComposition, !fiber.isEmpty {
                item.material.fiberComposition = fiber
            }

            let ext = fileURL.pathExtension.lowercased()
            if ext != "pdf", let receiptAsset = try? ingestMedia(from: fileURL, role: .receipt) {
                item.media.append(receiptAsset)
            }

            item.updatedAtMs = Self.currentTimestampMs()
            _ = try engine.upsertItem(item: item)
            AtelierHaptics.careTaskCompleted()
            reloadAllVaultState()
            openInspectionDrawer(for: itemId)
            presentToast("Extracted receipt & care-tag metadata for \"\(item.name)\"")
        } catch {
            presentToast("Receipt OCR failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Sizing Profiles & Outfits Studio (100% v1.0 Parity + v2.0 SpatialOutfit)

    public func saveSizingProfile(_ profile: SizingProfile) {
        guard let engine = engine else { return }
        do {
            _ = try engine.upsertSize(profile: profile)
            reloadAllVaultState()
            presentToast("Sizing profile updated")
        } catch {
            presentToast("Could not save measurement: \(error.localizedDescription)")
        }
    }

    public func deleteSizingProfile(id: String) {
        guard let engine = engine,
              let previous = sizes.first(where: { $0.id == id }) else { return }
        do {
            _ = try engine.deleteSize(sizeId: id)
            reloadAllVaultState()
            presentToast("Measurement removed", undoTitle: "Undo") { [weak self] in
                guard let self, let engine = self.engine else { return }
                _ = try? engine.upsertSize(profile: previous)
                self.reloadAllVaultState()
            }
        } catch {
            presentToast("Could not remove measurement: \(error.localizedDescription)")
        }
    }

    public func saveOutfit(_ outfit: SpatialOutfit) {
        guard let engine = engine else { return }
        do {
            let saved = try engine.upsertOutfit(outfit: outfit)
            reloadAllVaultState()
            presentToast("Saved \"\(saved.name)\"")
        } catch {
            presentToast("Could not save outfit: \(error.localizedDescription)")
        }
    }

    public func deleteOutfit(id: String) {
        guard let engine = engine,
              let previous = outfits.first(where: { $0.id == id }) else { return }
        do {
            _ = try engine.deleteOutfit(outfitId: id)
            reloadAllVaultState()
            presentToast("Outfit removed", undoTitle: "Undo") { [weak self] in
                guard let self, let engine = self.engine else { return }
                _ = try? engine.upsertOutfit(outfit: previous)
                self.reloadAllVaultState()
            }
        } catch {
            presentToast("Could not remove outfit: \(error.localizedDescription)")
        }
    }

    public func logSavedOutfitWear(outfitId: String, weather: WeatherExposure = .clear) {
        guard let engine = engine,
              let outfit = outfits.first(where: { $0.id == outfitId }) else { return }
        do {
            let updated = try engine.logOutfitWear(
                outfitId: outfitId,
                weather: weather,
                timestampMs: Self.currentTimestampMs()
            )
            let todayLabel = Self.formattedTodayLabel()
            for var piece in updated {
                piece.lastWornLabel = todayLabel
                _ = try? engine.upsertItem(item: piece)
            }
            AtelierHaptics.wearLogged()
            reloadAllVaultState()
            presentToast("Logged wear for \"\(outfit.name)\" (\(updated.count) pieces)")
        } catch {
            presentToast("Could not log outfit wear: \(error.localizedDescription)")
        }
    }

    public func logStudioSelectionWear(itemIds: [String], label: String) {
        guard let engine = engine else { return }
        let uniqueIds = Array(Set(itemIds.filter { !$0.isEmpty }))
        guard !uniqueIds.isEmpty else {
            presentToast("Select at least one piece to log an outfit wear")
            return
        }
        let nowMs = Self.currentTimestampMs()
        let todayLabel = Self.formattedTodayLabel()
        var count = 0
        for id in uniqueIds {
            if var updated = try? engine.logWear(itemId: id, outfitId: nil, weather: .clear, timestampMs: nowMs) {
                updated.lastWornLabel = todayLabel
                _ = try? engine.upsertItem(item: updated)
                count += 1
            }
        }
        if count > 0 {
            AtelierHaptics.wearLogged()
            reloadAllVaultState()
            presentToast("Logged wear for \(label) (\(count) pieces)")
        }
    }

    // MARK: - Watchlist Simulator & Heritage Last Fit Prediction

    public func simulateWatchlistCandidate(itemId: String) -> WatchlistSimulationReport? {
        guard let engine = engine else { return nil }
        return try? engine.simulateWatchlistAcquisition(candidateItemId: itemId)
    }

    public func predictHeritageLastFit(
        benchmarkLastId: String,
        benchmarkSizeLabel: String,
        targetLastId: String,
        footLengthMm: Float? = nil,
        ballGirthMm: Float? = nil
    ) -> LastFitPrediction? {
        guard let engine = engine else { return nil }
        return try? engine.predictLastFit(
            benchmarkLastId: benchmarkLastId,
            benchmarkSizeLabel: benchmarkSizeLabel,
            targetLastId: targetLastId,
            footLengthMm: footLengthMm,
            ballGirthMm: ballGirthMm
        )
    }

    // MARK: - Backup Import / Export, CSV, APFS Snapshots & Sample Closet

    @discardableResult
    public func importRawPayload(_ rawText: String) -> Bool {
        guard let engine = engine else { return false }
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            presentToast("No content found to import")
            return false
        }

        // 1. Try native Rust v1/v2 JSON backup importer first
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            if let report = try? engine.importV1JsonString(jsonPayload: trimmed),
               (report.migrated || report.itemsMigrated > 0 || report.sizesMigrated > 0 || report.outfitsMigrated > 0) {
                reloadAllVaultState()
                presentToast("Imported \(report.itemsMigrated) pieces, \(report.sizesMigrated) sizes, \(report.outfitsMigrated) outfits")
                return true
            }
            // Fallback JSON parser for plain JSON item arrays or custom v1 payloads
            if let data = trimmed.data(using: .utf8),
               let jsonObj = try? JSONSerialization.jsonObject(with: data) {
                let importedCount = importParsedJsonFallback(jsonObj, using: engine)
                if importedCount > 0 {
                    reloadAllVaultState()
                    presentToast("Imported \(importedCount) wardrobe record\(importedCount == 1 ? "" : "s")")
                    return true
                }
            }
        }

        // 2. CSV Spreadsheet fallback (100% v1.0 parity)
        let lines = trimmed
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var csvImported = 0
        let nowMs = Self.currentTimestampMs()

        for (index, line) in lines.enumerated() {
            if index == 0 && line.lowercased().hasPrefix("name,") { continue }
            let cols = Self.parseCsvRow(line)
            guard let first = cols.first, !first.isEmpty else { continue }
            let brand = cols.count > 1 && !cols[1].isEmpty ? cols[1] : "Unbranded"
            let category = cols.count > 2 ? GarmentCategory.fromLooseLabel(cols[2]) : .shirts
            let size = cols.count > 3 ? cols[3] : ""
            let colorName = cols.count > 4 ? cols[4] : "Classic Navy"
            let status = cols.count > 5 ? GarmentStatus.fromLooseLabel(cols[5]) : .owned
            let season = cols.count > 6 ? SeasonTag.fromLooseLabel(cols[6]) : .allSeason
            let priceDouble: Double? = {
                if cols.count > 7, let v = Double(cols[7]) { return v }
                if cols.count > 6, let v = Double(cols[6]) { return v }
                return nil
            }()
            let currency = cols.count > 8 ? CurrencyCode.fromIso(cols[8]) : .usd
            let wears = cols.count > 9 ? (UInt32(cols[9]) ?? 0) : 0
            let lastWorn = cols.count > 10 && !cols[10].isEmpty ? cols[10] : nil
            let notes = cols.count > 11 ? cols[11] : ""

            let hex = Self.inferDefaultHex(colorName: colorName, category: category)
            let material = inferMaterialFromDescription(
                colorName: colorName,
                hex: hex,
                description: "\(first) \(notes)",
                category: category
            )
            let priceMinor = priceDouble.map { currency.majorToMinor($0) }
            let record = ItemRecord(
                id: "csv-\(nowMs)-\(index)",
                name: first,
                brand: brand,
                category: category,
                categoryLabel: category.displayLabel,
                sizeLabel: size,
                status: status,
                season: season,
                favorite: false,
                notes: notes,
                material: material,
                financials: AcquisitionFinancials(
                    priceMinor: priceMinor,
                    retailPriceMinor: nil,
                    shippingMinor: nil,
                    dutyUsdMinor: nil,
                    currency: currency,
                    computedLandedMinor: priceMinor
                ),
                shipment: ShipmentProvenance(orderRef: "", orderDate: "", carrier: "", tracking: "", trackingUrl: nil),
                care: CareStateSnapshot(
                    completedTaskIds: [],
                    lastConditionedAtMs: nil,
                    cedarRestUntilMs: nil,
                    wearsSinceConditioning: 0,
                    rainExposuresSinceConditioning: 0,
                    needsConditioningAlert: false,
                    conditioningAlertMessage: nil
                ),
                media: [],
                wearCount: wears,
                lastWornMs: wears > 0 ? nowMs : nil,
                lastWornLabel: lastWorn,
                embeddingSiglip2: nil,
                createdAtMs: nowMs,
                updatedAtMs: nowMs
            )
            if (try? engine.upsertItem(item: record)) != nil {
                csvImported += 1
            }
        }

        if csvImported > 0 {
            reloadAllVaultState()
            presentToast("Imported \(csvImported) item\(csvImported == 1 ? "" : "s") from CSV")
            return true
        }

        presentToast("Could not parse items — check JSON or CSV format")
        return false
    }

    public func exportJsonBackup(to destinationURL: URL) {
        guard let engine = engine else { return }
        let didStart = destinationURL.startAccessingSecurityScopedResource()
        defer { if didStart { destinationURL.stopAccessingSecurityScopedResource() } }

        do {
            _ = try engine.exportVaultJsonBackup(targetPath: destinationURL.path)
            presentToast("Exported Wardrobe Atelier backup (.json)")
        } catch {
            presentToast("JSON export failed: \(error.localizedDescription)")
        }
    }

    public func buildCsvExportPayload() -> String {
        let header = "name,brand,category,size,color,status,season,price,currency,wears,lastWorn,notes"
        let rows = items.map { item -> String in
            let priceStr: String = {
                guard let p = item.financials.priceMinor else { return "" }
                return String(format: "%.2f", item.financials.currency.minorToMajor(p))
            }()
            let fields: [String] = [
                item.name,
                item.brand,
                item.category.displayLabel,
                item.sizeLabel,
                item.material.colorName,
                item.status.displayLabel,
                item.season.displayLabel,
                priceStr,
                item.financials.currency.isoCode,
                String(item.wearCount),
                item.lastWornLabel ?? "",
                item.notes
            ]
            return fields.map { field in
                let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
                return "\"\(escaped)\""
            }.joined(separator: ",")
        }
        return ([header] + rows).joined(separator: "\n")
    }

    public func createVaultSnapshot(label: String = "manual") {
        guard let engine = engine else { return }
        do {
            let snapPath = try engine.createVaultSnapshot(label: label)
            let snapName = URL(fileURLWithPath: snapPath).lastPathComponent
            AtelierHaptics.careTaskCompleted()
            presentToast("Created APFS snapshot: \(snapName)")
        } catch {
            presentToast("Snapshot failed: \(error.localizedDescription)")
        }
    }

    public func revealVaultInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([vaultRootURL])
    }

    public func loadSampleDemoCloset() {
        guard let engine = engine else { return }
        let prevItems = items
        let prevSizes = sizes
        let prevOutfits = outfits

        seedBuiltinSampleRecords(using: engine)
        reloadAllVaultState()
        presentToast("Loaded sample demo closet", undoTitle: "Undo") { [weak self] in
            guard let self, let engine = self.engine else { return }
            for cur in self.items { _ = try? engine.deleteItem(itemId: cur.id) }
            for cur in self.sizes { _ = try? engine.deleteSize(sizeId: cur.id) }
            for cur in self.outfits { _ = try? engine.deleteOutfit(outfitId: cur.id) }
            for prev in prevItems { _ = try? engine.upsertItem(item: prev) }
            for prev in prevSizes { _ = try? engine.upsertSize(profile: prev) }
            for prev in prevOutfits { _ = try? engine.upsertOutfit(outfit: prev) }
            self.reloadAllVaultState()
        }
    }

    public func clearEntireWardrobe() {
        guard let engine = engine else { return }
        if items.isEmpty && sizes.isEmpty && outfits.isEmpty {
            presentToast("Wardrobe vault is already empty")
            return
        }
        let prevItems = items
        let prevSizes = sizes
        let prevOutfits = outfits
        inspectedItemId = nil

        for item in prevItems { _ = try? engine.deleteItem(itemId: item.id) }
        for sz in prevSizes { _ = try? engine.deleteSize(sizeId: sz.id) }
        for out in prevOutfits { _ = try? engine.deleteOutfit(outfitId: out.id) }

        reloadAllVaultState()
        presentToast("Cleared wardrobe vault", undoTitle: "Undo") { [weak self] in
            guard let self, let engine = self.engine else { return }
            for prev in prevItems { _ = try? engine.upsertItem(item: prev) }
            for prev in prevSizes { _ = try? engine.upsertSize(profile: prev) }
            for prev in prevOutfits { _ = try? engine.upsertOutfit(outfit: prev) }
            self.reloadAllVaultState()
        }
    }

    // MARK: - Keyboard Shortcut & URL Scheme Deep-Link Handlers

    public func focusClosetSearch() {
        activeSection = .closet
        searchFocusToken = UUID()
    }

    public func handleEscapeCommand() {
        if activeEditorMode != nil {
            activeEditorMode = nil
        } else if isVaultSheetPresented {
            isVaultSheetPresented = false
        } else if inspectedItemId != nil {
            closeInspectionDrawer()
        } else if isTimeScrubbing {
            setTimeScrubber(enabled: false)
        }
    }

    public func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "wardrobe" else { return }
        let host = url.host?.lowercased() ?? ""
        let pathParts = url.pathComponents.filter { $0 != "/" }

        if host == "item", let targetId = pathParts.first, !targetId.isEmpty {
            activeSection = .closet
            if items.contains(where: { $0.id == targetId }) {
                openInspectionDrawer(for: targetId)
            } else {
                presentToast("Item \(targetId) not found in local vault")
            }
        } else if host == "shipments" {
            activeSection = .shipments
        } else if host == "analytics" {
            activeSection = .analytics
        } else if host == "sizing" || host == "outfits" {
            activeSection = .sizingAndOutfits
        } else if host == "closet" {
            activeSection = .closet
        }
    }

    public func triggerGlobalContinuityCamera() {
        ContinuityCameraCoordinator.shared.triggerQuickContinuityCapture { [weak self] payload in
            self?.handleGlobalContinuityPayload(payload)
        }
    }

    public func handleGlobalContinuityPayload(_ payload: ContinuityCapturePayload) {
        if let targetId = inspectedItemId {
            switch payload {
            case .capturedPhoto(let url):
                Task { @MainActor in
                    await attachPhotoWithVisionCutout(to: targetId, fileURL: url)
                }
            case .scannedDocument(let url):
                Task { @MainActor in
                    await scanAndApplyReceiptOrCareTag(to: targetId, from: url)
                }
            }
        } else {
            pendingContinuityPayload = payload
            activeEditorMode = .create(presetStatus: nil)
        }
    }

    // MARK: - Toast Presentation

    public func presentToast(
        _ message: String,
        undoTitle: String? = nil,
        undoAction: (@MainActor () -> Void)? = nil
    ) {
        toastDismissTask?.cancel()
        let toast = AtelierToast(
            message: message,
            undoTitle: undoAction != nil ? (undoTitle ?? "Undo") : nil,
            undoAction: undoAction
        )
        withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
            activeToast = toast
        }
        let durationNs: UInt64 = undoAction != nil ? 5_000_000_000 : 2_800_000_000
        let expectedId = toast.id
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: durationNs)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if self?.activeToast?.id == expectedId {
                    withAnimation(.easeOut(duration: 0.22)) {
                        self?.activeToast = nil
                    }
                }
            }
        }
    }

    public func dismissActiveToast() {
        toastDismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            activeToast = nil
        }
    }

    // MARK: - Static Utilities & Builtin Sample Seeder

    nonisolated public static func currentTimestampMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000.0)
    }

    nonisolated public static func formattedTodayLabel(from timestampMs: Int64? = nil) -> String {
        let date: Date
        if let ms = timestampMs {
            date = Date(timeIntervalSince1970: TimeInterval(ms) / 1000.0)
        } else {
            date = Date()
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    nonisolated public static func inferDefaultHex(colorName: String, category: GarmentCategory) -> String {
        let c = colorName.lowercased()
        if c.contains("navy") || c.contains("blue") { return "#1F3352" }
        if c.contains("charcoal") || c.contains("slate") || c.contains("black") { return "#34363A" }
        if c.contains("gray") || c.contains("grey") { return "#7E8287" }
        if c.contains("tan") || c.contains("camel") || c.contains("oak") || c.contains("chestnut") { return "#5C3822" }
        if c.contains("brown") || c.contains("espresso") || c.contains("grain") || c.contains("leather") { return "#4E311F" }
        if c.contains("olive") || c.contains("green") { return "#3E523F" }
        if c.contains("burgundy") || c.contains("oxblood") || c.contains("cordovan") { return "#5E232B" }
        if c.contains("cream") || c.contains("ecru") || c.contains("white") || c.contains("ivory") { return "#EAE5D9" }
        return category == .footwear ? "#523A28" : "#2C3E50"
    }

    nonisolated private static func parseCsvRow(_ line: String) -> [String] {
        var result: [String] = []
        var current = ""
        var insideQuotes = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "\"" {
                if insideQuotes && i + 1 < chars.count && chars[i + 1] == "\"" {
                    current.append("\"")
                    i += 2
                    continue
                } else {
                    insideQuotes.toggle()
                }
            } else if ch == "," && !insideQuotes {
                result.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
            i += 1
        }
        result.append(current.trimmingCharacters(in: .whitespaces))
        return result
    }

    private func importParsedJsonFallback(_ jsonObj: Any, using engine: AtelierVaultEngine) -> Int {
        var count = 0
        let nowMs = Self.currentTimestampMs()

        let itemDicts: [[String: Any]]
        if let root = jsonObj as? [String: Any], let arr = root["items"] as? [[String: Any]] {
            itemDicts = arr
        } else if let arr = jsonObj as? [[String: Any]] {
            itemDicts = arr
        } else if let single = jsonObj as? [String: Any], single["name"] != nil {
            itemDicts = [single]
        } else {
            itemDicts = []
        }

        for (idx, dict) in itemDicts.enumerated() {
            guard let name = dict["name"] as? String, !name.isEmpty else { continue }
            let id = (dict["id"] as? String) ?? "imp-\(nowMs)-\(idx)"
            let brand = (dict["brand"] as? String) ?? "Unbranded"
            let catStr = (dict["category"] as? String) ?? "Shirts"
            let category = GarmentCategory.fromLooseLabel(catStr)
            let size = (dict["size"] as? String) ?? (dict["sizeLabel"] as? String) ?? ""
            let colorName = (dict["color"] as? String) ?? ""
            let hex = (dict["swatchHex"] as? String) ?? Self.inferDefaultHex(colorName: colorName, category: category)
            let status = GarmentStatus.fromLooseLabel((dict["status"] as? String) ?? "Owned")
            let season = SeasonTag.fromLooseLabel((dict["season"] as? String) ?? "All-Season")
            let currency = CurrencyCode.fromIso((dict["currency"] as? String) ?? "USD")
            let priceMinor = (dict["price"] as? NSNumber).map { currency.majorToMinor($0.doubleValue) }
            let retailMinor = (dict["retailPrice"] as? NSNumber).map { currency.majorToMinor($0.doubleValue) }
            let shipMinor = (dict["shippingCost"] as? NSNumber).map { currency.majorToMinor($0.doubleValue) }
            let dutyMinor = (dict["dutyUsd"] as? NSNumber).map { CurrencyCode.usd.majorToMinor($0.doubleValue) }
            let wears = UInt32(max(0, (dict["wears"] as? Int) ?? 0))
            let notes = (dict["notes"] as? String) ?? ""
            let careChecks = (dict["careChecks"] as? [String]) ?? []

            let material = inferMaterialFromDescription(
                colorName: colorName.isEmpty ? category.displayLabel : colorName,
                hex: hex,
                description: "\(name) \(notes)",
                category: category
            )
            let record = ItemRecord(
                id: id,
                name: name,
                brand: brand,
                category: category,
                categoryLabel: category.displayLabel,
                sizeLabel: size,
                status: status,
                season: season,
                favorite: (dict["favorite"] as? Bool) ?? false,
                notes: notes,
                material: material,
                financials: AcquisitionFinancials(
                    priceMinor: priceMinor,
                    retailPriceMinor: retailMinor,
                    shippingMinor: shipMinor,
                    dutyUsdMinor: dutyMinor,
                    currency: currency,
                    computedLandedMinor: nil
                ),
                shipment: ShipmentProvenance(
                    orderRef: (dict["orderRef"] as? String) ?? "",
                    orderDate: (dict["orderDate"] as? String) ?? "",
                    carrier: (dict["carrier"] as? String) ?? "",
                    tracking: (dict["tracking"] as? String) ?? "",
                    trackingUrl: dict["trackingUrl"] as? String
                ),
                care: CareStateSnapshot(
                    completedTaskIds: careChecks,
                    lastConditionedAtMs: nil,
                    cedarRestUntilMs: nil,
                    wearsSinceConditioning: wears,
                    rainExposuresSinceConditioning: 0,
                    needsConditioningAlert: false,
                    conditioningAlertMessage: nil
                ),
                media: [],
                wearCount: wears,
                lastWornMs: wears > 0 ? nowMs : nil,
                lastWornLabel: dict["lastWorn"] as? String,
                embeddingSiglip2: nil,
                createdAtMs: nowMs,
                updatedAtMs: nowMs
            )
            if (try? engine.upsertItem(item: record)) != nil {
                count += 1
            }
        }
        return count
    }

    private func seedBuiltinSampleRecords(using engine: AtelierVaultEngine) {
        let nowMs = Self.currentTimestampMs()

        let demoItems: [ItemRecord] = [
            ItemRecord(
                id: "demo-oxford-shirt",
                name: "Heavyweight Selvedge Oxford Button-Down",
                brand: "Atelier Mercer (Sample)",
                category: .shirts,
                categoryLabel: "Shirts",
                sizeLabel: "M Regular",
                status: .owned,
                season: .allSeason,
                favorite: true,
                notes: "Sample piece illustrating cost-per-wear and retail discount tracking.",
                material: inferMaterialFromDescription(
                    colorName: "Classic Navy",
                    hex: "#1F3352",
                    description: "Heavyweight Selvedge Oxford Button-Down",
                    category: .shirts
                ),
                financials: AcquisitionFinancials(
                    priceMinor: 9500,
                    retailPriceMinor: 12000,
                    shippingMinor: nil,
                    dutyUsdMinor: nil,
                    currency: .usd,
                    computedLandedMinor: 9500
                ),
                shipment: ShipmentProvenance(orderRef: "", orderDate: "", carrier: "", tracking: "", trackingUrl: nil),
                care: CareStateSnapshot(
                    completedTaskIds: ["collar-check", "hang-dry"],
                    lastConditionedAtMs: nil,
                    cedarRestUntilMs: nil,
                    wearsSinceConditioning: 6,
                    rainExposuresSinceConditioning: 0,
                    needsConditioningAlert: false,
                    conditioningAlertMessage: nil
                ),
                media: [],
                wearCount: 6,
                lastWornMs: nowMs - 86_400_000 * 3,
                lastWornLabel: "Sample Entry",
                embeddingSiglip2: nil,
                createdAtMs: nowMs - 86_400_000 * 60,
                updatedAtMs: nowMs
            ),
            ItemRecord(
                id: "demo-flannel-trousers",
                name: "High-Rise Pleated Flannel Trousers",
                brand: "Cotswold Tailors (Sample)",
                category: .trousers,
                categoryLabel: "Trousers",
                sizeLabel: "34 Regular",
                status: .owned,
                season: .fallWinter,
                favorite: false,
                notes: "Cuffed to 1.75 inches with side adjusters.",
                material: inferMaterialFromDescription(
                    colorName: "Charcoal Wool",
                    hex: "#34363A",
                    description: "High-Rise Pleated Flannel Trousers",
                    category: .trousers
                ),
                financials: AcquisitionFinancials(
                    priceMinor: 18500,
                    retailPriceMinor: 22000,
                    shippingMinor: nil,
                    dutyUsdMinor: nil,
                    currency: .usd,
                    computedLandedMinor: 18500
                ),
                shipment: ShipmentProvenance(orderRef: "", orderDate: "", carrier: "", tracking: "", trackingUrl: nil),
                care: CareStateSnapshot(
                    completedTaskIds: ["hang-clips"],
                    lastConditionedAtMs: nil,
                    cedarRestUntilMs: nil,
                    wearsSinceConditioning: 4,
                    rainExposuresSinceConditioning: 0,
                    needsConditioningAlert: false,
                    conditioningAlertMessage: nil
                ),
                media: [],
                wearCount: 4,
                lastWornMs: nowMs - 86_400_000 * 5,
                lastWornLabel: "Sample Entry",
                embeddingSiglip2: nil,
                createdAtMs: nowMs - 86_400_000 * 45,
                updatedAtMs: nowMs
            ),
            ItemRecord(
                id: "demo-derby-boots",
                name: "Goodyear-Welted Country Grain Boots",
                brand: "Benchmade Heritage (Sample)",
                category: .footwear,
                categoryLabel: "Footwear",
                sizeLabel: "9.5 D",
                status: .inTransit,
                season: .fallWinter,
                favorite: true,
                notes: "Sample incoming shipment demonstrating landed cost & delivery tracking.",
                material: inferMaterialFromDescription(
                    colorName: "Chestnut Pebble Grain",
                    hex: "#5C3822",
                    description: "Goodyear-Welted Country Pebble Grain Boots",
                    category: .footwear
                ),
                financials: AcquisitionFinancials(
                    priceMinor: 42000,
                    retailPriceMinor: nil,
                    shippingMinor: 2500,
                    dutyUsdMinor: 1850,
                    currency: .usd,
                    computedLandedMinor: 46350
                ),
                shipment: ShipmentProvenance(
                    orderRef: "Sample Order #DEMO-104",
                    orderDate: "2026-12-01",
                    carrier: "Express Courier",
                    tracking: "DEMO-TRACK-104",
                    trackingUrl: nil
                ),
                care: CareStateSnapshot(
                    completedTaskIds: [],
                    lastConditionedAtMs: nil,
                    cedarRestUntilMs: nil,
                    wearsSinceConditioning: 0,
                    rainExposuresSinceConditioning: 0,
                    needsConditioningAlert: false,
                    conditioningAlertMessage: nil
                ),
                media: [],
                wearCount: 0,
                lastWornMs: nil,
                lastWornLabel: nil,
                embeddingSiglip2: nil,
                createdAtMs: nowMs - 86_400_000 * 7,
                updatedAtMs: nowMs
            ),
            ItemRecord(
                id: "demo-chore-coat",
                name: "Waxed Cotton Field Jacket",
                brand: "Harbor Outerwear (Sample)",
                category: .outerwear,
                categoryLabel: "Outerwear",
                sizeLabel: "40R",
                status: .watchlist,
                season: .fallWinter,
                favorite: false,
                notes: "Sample watchlist item for seasonal wardrobe planning.",
                material: inferMaterialFromDescription(
                    colorName: "Olive Drab",
                    hex: "#3E523F",
                    description: "Waxed Cotton Field Jacket",
                    category: .outerwear
                ),
                financials: AcquisitionFinancials(
                    priceMinor: 29000,
                    retailPriceMinor: nil,
                    shippingMinor: nil,
                    dutyUsdMinor: nil,
                    currency: .usd,
                    computedLandedMinor: 29000
                ),
                shipment: ShipmentProvenance(orderRef: "", orderDate: "", carrier: "", tracking: "", trackingUrl: nil),
                care: CareStateSnapshot(
                    completedTaskIds: [],
                    lastConditionedAtMs: nil,
                    cedarRestUntilMs: nil,
                    wearsSinceConditioning: 0,
                    rainExposuresSinceConditioning: 0,
                    needsConditioningAlert: false,
                    conditioningAlertMessage: nil
                ),
                media: [],
                wearCount: 0,
                lastWornMs: nil,
                lastWornLabel: nil,
                embeddingSiglip2: nil,
                createdAtMs: nowMs - 86_400_000 * 14,
                updatedAtMs: nowMs
            )
        ]

        for record in demoItems {
            _ = try? engine.upsertItem(item: record)
        }

        let demoSizes: [SizingProfile] = [
            SizingProfile(
                id: "demo-sz-shirt",
                label: "Dress & Casual Shirts",
                value: "15.5 / 34 (Sample)",
                note: "Click any card to customize or delete sample measurements",
                category: .shirts,
                chestMm: 1080, shoulderMm: 465, sleeveMm: 865, lengthMm: 775,
                waistMm: nil, riseMm: nil, thighMm: nil, inseamMm: nil, hemMm: nil,
                footLengthMm: nil, ballGirthMm: nil, instepGirthMm: nil, heelWidthMm: nil,
                benchmarkLastId: nil
            ),
            SizingProfile(
                id: "demo-sz-trouser",
                label: "Tailored Trousers",
                value: "34W × 31L (Sample)",
                note: "Standard mid-to-high rise tailored cut",
                category: .trousers,
                chestMm: nil, shoulderMm: nil, sleeveMm: nil, lengthMm: nil,
                waistMm: 865, riseMm: 295, thighMm: 630, inseamMm: 787, hemMm: 205,
                footLengthMm: nil, ballGirthMm: nil, instepGirthMm: nil, heelWidthMm: nil,
                benchmarkLastId: nil
            ),
            SizingProfile(
                id: "demo-sz-footwear",
                label: "Welted Footwear",
                value: "US 9.5 D / UK 8.5 E (Sample)",
                note: "Standard medium width dress & boot last",
                category: .footwear,
                chestMm: nil, shoulderMm: nil, sleeveMm: nil, lengthMm: nil,
                waistMm: nil, riseMm: nil, thighMm: nil, inseamMm: nil, hemMm: nil,
                footLengthMm: 273, ballGirthMm: 248, instepGirthMm: 252, heelWidthMm: 66,
                benchmarkLastId: nil
            )
        ]

        for sz in demoSizes {
            _ = try? engine.upsertSize(profile: sz)
        }

        let demoOutfit = SpatialOutfit(
            id: "demo-outfit-1",
            name: "Autumn Flannel & Grain Boot Pairing (Sample)",
            layers: [
                SpatialCanvasLayer(itemId: "demo-oxford-shirt", zIndex: 0, x: 0.25, y: 0.20, scale: 1.0, rotationDeg: 0.0, relitAssetHash: nil),
                SpatialCanvasLayer(itemId: "demo-flannel-trousers", zIndex: 1, x: 0.50, y: 0.52, scale: 1.0, rotationDeg: 0.0, relitAssetHash: nil),
                SpatialCanvasLayer(itemId: "demo-derby-boots", zIndex: 2, x: 0.72, y: 0.80, scale: 1.0, rotationDeg: 0.0, relitAssetHash: nil)
            ],
            createdAtMs: nowMs,
            updatedAtMs: nowMs
        )
        _ = try? engine.upsertOutfit(outfit: demoOutfit)
    }
}
