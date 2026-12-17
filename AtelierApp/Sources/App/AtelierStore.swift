import Foundation
import SwiftUI
import AppKit
import ImageIO
import CryptoKit
import UniformTypeIdentifiers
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
        case .knitwear: return "circle.grid.cross"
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
        .owned, .commissioned, .inTransit, .watchlist, .archived
    ]

    var displayLabel: String {
        switch self {
        case .owned: return "Owned"
        case .commissioned: return "Commissioned"
        case .inTransit: return "In Transit"
        case .watchlist: return "Watchlist"
        case .archived: return "Archived"
        }
    }

    var sortPriority: Int {
        switch self {
        case .commissioned: return 0
        case .inTransit: return 1
        case .owned: return 2
        case .watchlist: return 3
        case .archived: return 4
        }
    }

    static func fromLooseLabel(_ raw: String) -> GarmentStatus {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower == "commissioned" || lower == "mto" || lower == "made to order" || lower == "bespoke" {
            return .commissioned
        } else if lower == "in transit" || lower == "intransit" || lower == "shipping" {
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
        let rasterAssets = media.filter { $0.role == .primary || $0.role == .cutout || $0.role == .patina }
        if let cutout = rasterAssets.first(where: { $0.role == .cutout || $0.cutoutHash != nil }) {
            return cutout
        }
        return rasterAssets.first(where: { $0.role == .primary }) ?? rasterAssets.first
    }

    var turntable3DAsset: MediaAsset? {
        media.first(where: { $0.role == .turntable3D })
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
    case lookbook = "lookbook"
    case sizing = "sizing"

    /// Backwards-compatible alias for callers referencing `.sizingAndOutfits`.
    public static var sizingAndOutfits: AtelierSection { .sizing }

    /// Primary 4-stop top-center floating command pill destinations (`Wardrobe · Journeys · Fit & Tailor · Archive`).
    public static let commandPillSections: [AtelierSection] = [
        .closet, .shipments, .sizing, .analytics
    ]

    public var id: String { rawValue }

    public var pillTitle: String {
        switch self {
        case .closet: return "Wardrobe"
        case .shipments: return "Journeys"
        case .sizing: return "Fit & Tailor"
        case .analytics: return "Archive"
        case .lookbook: return "Cutting Table"
        }
    }

    public var title: String {
        switch self {
        case .closet: return "Wardrobe"
        case .shipments: return "Journeys & Dispatches"
        case .analytics: return "Houses, Mills & Archive"
        case .lookbook: return "Ensemble Cutting Table"
        case .sizing: return "Fit & Tailor"
        }
    }

    public var shortcutHint: String {
        switch self {
        case .closet: return "⌘1"
        case .shipments: return "⌘2"
        case .sizing: return "⌘3"
        case .analytics: return "⌘4"
        case .lookbook: return "⌘5"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .closet: return "square.grid.2x2"
        case .shipments: return "globe.europe.africa"
        case .analytics: return "building.columns"
        case .lookbook: return "rectangle.3.group"
        case .sizing: return "ruler"
        }
    }
}

public enum WardrobeSubMode: String, CaseIterable, Identifiable, Sendable {
    case pieces = "Pieces"
    case ensembles = "Ensembles"

    public var id: String { rawValue }
}

public enum SpatialDossierChapter: Int, CaseIterable, Identifiable, Sendable {
    case folio = 0
    case craftAndFit = 1
    case houseAndCloth = 2

    public var id: Int { rawValue }

    public var romanTitle: String {
        switch self {
        case .folio: return "I · Folio"
        case .craftAndFit: return "II · Craft & Fit"
        case .houseAndCloth: return "III · House & Cloth"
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
        case .status: return "Folio Order"
        case .name: return "Piece (A–Z)"
        case .brand: return "House (A–Z)"
        case .mostWorn: return "Most Worn"
        case .priceHighToLow: return "Acquisition Value"
        case .lowestCpw: return "Lowest Cost / Wear"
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
    @Published public private(set) var makers: [MakerRecord] = []
    @Published public private(set) var materialMills: [MaterialMillRecord] = []
    @Published public private(set) var itemDossiers: [String: ItemSpatialDossier] = [:]
    @Published public private(set) var analyticsSnapshot: WardrobeAnalyticsSnapshot?
    @Published public private(set) var heritageLasts: [LastGeometrySpec] = []
    @Published public private(set) var startupErrorMessage: String?

    // Workspace & Filter State
    @Published public var activeSection: AtelierSection = .closet
    @Published public var wardrobeSubMode: WardrobeSubMode = .pieces
    @Published public var layoutMode: ClosetLayoutMode = .galleryGrid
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

    // Spatial Dossier, Unified Search, Discreet Mode & Modal State
    @Published public var inspectedItemId: String? = nil
    @Published public var activeDossierChapter: SpatialDossierChapter = .folio
    @Published public var isUnifiedSearchPresented: Bool = false
    @Published public var activeEditorMode: GarmentEditorMode? = nil
    @Published public var isVaultSheetPresented: Bool = false
    @Published public var activeToast: AtelierToast? = nil
    @Published public var pendingContinuityPayload: ContinuityCapturePayload? = nil

    // Phase 3 Semantic Vibe Search & Lookbook Ensemble Handoff
    @Published public var isSemanticSearchMode: Bool = false
    @Published public private(set) var semanticSearchResults: [ItemRecord] = []
    @Published public private(set) var semanticSearchLatencyMs: Double? = nil
    @Published public private(set) var isIndexingEmbeddings: Bool = false
    @Published public var pendingLookbookEnsembleItemIds: [String] = []

    // Phase 4 P2P Sync, Cryptographic Provenance & Insurance Dossier State
    @Published public private(set) var syncStatus: SyncStatusSnapshot? = nil
    @Published public private(set) var activePairingTicket: SyncPairingTicket? = nil
    @Published public private(set) var isSyncSessionActive: Bool = false
    @Published public private(set) var lastDossierExportReport: DossierExportResult? = nil
    @Published public private(set) var isExportingDossier: Bool = false
    @Published public private(set) var signedProvenanceProofs: [String: MerkleProvenanceProof] = [:]

    @Published public var appearanceMode: AtelierAppearanceMode {
        didSet {
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: Self.appearanceDefaultsKey)
        }
    }

    @Published public var isDiscreetMode: Bool {
        didSet {
            UserDefaults.standard.set(isDiscreetMode, forKey: Self.discreetModeDefaultsKey)
        }
    }

    @Published public var destinationCityLabel: String {
        didSet {
            UserDefaults.standard.set(destinationCityLabel, forKey: Self.destinationCityDefaultsKey)
        }
    }

    @Published public var destinationCoord: GeoCoordinate = GeoCoordinate(lat: 29.9511, lon: -90.0715)

    private var toastDismissTask: Task<Void, Never>?
    private static let appearanceDefaultsKey = "com.wardrobeatelier.appearanceMode"
    private static let discreetModeDefaultsKey = "com.wardrobeatelier.isDiscreetMode"
    private static let destinationCityDefaultsKey = "com.wardrobeatelier.destinationCityLabel"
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

        if let storedRaw = UserDefaults.standard.string(forKey: Self.appearanceDefaultsKey) {
            self.appearanceMode = AtelierAppearanceMode.fromPersistedRawValue(storedRaw)
        } else {
            self.appearanceMode = .system
        }
        self.isDiscreetMode = UserDefaults.standard.bool(forKey: Self.discreetModeDefaultsKey)
        self.destinationCityLabel = UserDefaults.standard.string(forKey: Self.destinationCityDefaultsKey) ?? "New Orleans, LA"

        bootstrapVault()
    }

    // MARK: - Vault Bootstrap & Automatic v1.0 / v2.0 -> v3.0 Migration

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
                    seedBuiltinSampleRecords(using: openedEngine)
                }
                UserDefaults.standard.set(true, forKey: Self.firstLaunchSeededKey)
            } else if !currentItems.isEmpty && !alreadySeededOnce {
                UserDefaults.standard.set(true, forKey: Self.firstLaunchSeededKey)
            }

            reloadAllVaultState()
            loadPersistedProvenanceProofs()
            Task { @MainActor [weak self] in
                await self?.indexAllMissingEmbeddings()
            }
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
            self.makers = ((try? engine.listMakers()) ?? []).sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            self.materialMills = ((try? engine.listMaterialMills()) ?? []).sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let loadedDossiers = (try? engine.listItemDossiers()) ?? []
            self.itemDossiers = Dictionary(uniqueKeysWithValues: loadedDossiers.map { ($0.itemId, $0) })
            self.heritageLasts = engine.listHeritageLasts()
            self.analyticsSnapshot = try? engine.computeAnalytics(asOfTimestampMs: nil)
            self.syncStatus = engine.getSyncStatus()
            if isTimeScrubbing {
                self.scrubbedItems = (try? engine.scrubClosetAt(asOfTimestampMs: scrubTimestampMs)) ?? items
            }
            CoreSpotlightIndexer.shared.synchronizeVaultItems(
                self.items,
                vaultRootURL: vaultRootURL,
                engine: engine
            )
            TearOffPanelController.shared.syncInspectedItemIfVisible(store: self)
        } catch {
            presentToast("Vault read warning: \(error.localizedDescription)")
        }
    }

    // MARK: - Computed Wardrobe Views, Counts & Discreet Mode Formatting

    public func formatMoney(_ minor: Int64?, currency: CurrencyCode) -> String {
        guard let minor = minor else { return "—" }
        if isDiscreetMode {
            return "••••"
        }
        return currency.formatMinor(minor)
    }

    public func maskMoneyString(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "—" else { return raw }
        return isDiscreetMode ? "••••" : raw
    }

    public var displayedItemsSource: [ItemRecord] {
        isTimeScrubbing ? scrubbedItems : items
    }

    public var inspectedItem: ItemRecord? {
        guard let id = inspectedItemId else { return nil }
        return displayedItemsSource.first(where: { $0.id == id }) ?? items.first(where: { $0.id == id })
    }

    public var filteredClosetItems: [ItemRecord] {
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if isSemanticSearchMode && !trimmedQuery.isEmpty {
            let source = semanticSearchResults
            return source.filter { item in
                if let category = selectedCategory, item.category != category { return false }
                if let status = selectedStatus, item.status != status { return false }
                if let season = selectedSeason, item.season != season { return false }
                if favoritesOnly && !item.favorite { return false }
                return true
            }
        }

        return displayedItemsSource
            .filter { item in
                if let category = selectedCategory, item.category != category { return false }
                if let status = selectedStatus, item.status != status { return false }
                if let season = selectedSeason, item.season != season { return false }
                if favoritesOnly && !item.favorite { return false }
                if !trimmedQuery.isEmpty {
                    let makerInfo = maker(for: item)
                    let millInfo = mill(for: item)
                    let haystack = [
                        item.name,
                        item.brand,
                        item.category.displayLabel,
                        item.sizeLabel,
                        item.material.colorName,
                        item.material.fabricType.displayLabel,
                        item.material.fiberComposition ?? "",
                        item.shipment.orderRef,
                        item.shipment.tracking,
                        item.shipment.carrier,
                        item.notes,
                        makerInfo?.workshopCity ?? "",
                        makerInfo?.country ?? "",
                        millInfo?.name ?? "",
                        millInfo?.region ?? ""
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

    public var commissionedItemsCount: Int {
        items.filter { $0.status == .commissioned }.count
    }

    public var activeDispatchesCount: Int {
        items.filter { $0.status == .inTransit || $0.status == .commissioned }.count
    }

    public var cedarRestActiveCount: Int {
        let now = Self.currentTimestampMs()
        return displayedItemsSource.filter { ($0.care.cedarRestUntilMs ?? 0) > now }.count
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

    // MARK: - Item CRUD, Spatial Dossier Chapters, Wear Logging, Care & Provenance Actions

    public func openInspectionDrawer(for itemId: String, chapter: SpatialDossierChapter = .folio) {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
            activeDossierChapter = chapter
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
            Task { @MainActor [weak self] in
                await self?.computeAndPersistEmbedding(for: saved)
            }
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
            if signedProvenanceProofs.removeValue(forKey: id) != nil {
                persistProvenanceProofs()
            }
            CoreSpotlightIndexer.shared.removeItem(id: id)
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
            let saved = try engine.upsertItem(item: latestItem)
            reloadAllVaultState()
            let suffix = result.primaryOklch != nil ? " with foreground cutout & OKLCH palette" : ""
            presentToast("Added photo\(suffix) to \"\(latestItem.name)\"")
            await computeAndPersistEmbedding(for: saved)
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
            guard !updated.isEmpty else {
                presentToast("All pieces in \"\(outfit.name)\" are still In Transit or Watchlisted")
                return
            }
            let todayLabel = Self.formattedTodayLabel()
            for var piece in updated {
                piece.lastWornLabel = todayLabel
                _ = try? engine.upsertItem(item: piece)
            }
            AtelierHaptics.wearLogged()
            reloadAllVaultState()
            let skipped = max(0, outfit.layers.count - updated.count)
            let suffix = skipped > 0 ? " · skipped \(skipped) incoming/watch" : ""
            presentToast("Logged wear for \"\(outfit.name)\" (\(updated.count) owned piece\(updated.count == 1 ? "" : "s")\(suffix))")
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
        let ownedIds = uniqueIds.filter { id in
            items.first(where: { $0.id == id })?.status == .owned
        }
        guard !ownedIds.isEmpty else {
            presentToast("Selected pieces are still In Transit or Watchlisted — mark delivered before logging wears")
            return
        }
        let nowMs = Self.currentTimestampMs()
        let todayLabel = Self.formattedTodayLabel()
        var count = 0
        for id in ownedIds {
            if var updated = try? engine.logWear(itemId: id, outfitId: nil, weather: .clear, timestampMs: nowMs) {
                updated.lastWornLabel = todayLabel
                _ = try? engine.upsertItem(item: updated)
                count += 1
            }
        }
        if count > 0 {
            AtelierHaptics.wearLogged()
            reloadAllVaultState()
            presentToast("Logged wear for \(label) (\(count) owned piece\(count == 1 ? "" : "s"))")
        }
    }

    // MARK: - Watchlist Simulator & Heritage Last Fit Prediction

    public func simulateWatchlistCandidate(itemId: String) -> WatchlistSimulationReport? {
        guard let engine = engine else { return nil }
        return try? engine.simulateWatchlistAcquisition(candidateItemId: itemId)
    }

    public func listHeritageLasts() -> [LastGeometrySpec] {
        if let engine = engine {
            let lasts = engine.listHeritageLasts()
            if !lasts.isEmpty {
                return lasts
            }
        }
        return heritageLasts
    }

    public func predictLastFit(
        benchmarkLastId: String,
        benchmarkSizeLabel: String,
        targetLastId: String,
        footLengthMm: Float? = nil,
        ballGirthMm: Float? = nil
    ) -> LastFitPrediction? {
        predictHeritageLastFit(
            benchmarkLastId: benchmarkLastId,
            benchmarkSizeLabel: benchmarkSizeLabel,
            targetLastId: targetLastId,
            footLengthMm: footLengthMm,
            ballGirthMm: ballGirthMm
        )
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

    // MARK: - Phase 3: 768-D Semantic Vibe Search, Reverse Editorial Ensemble & 3D Turntable

    public func resolvePrimaryImageFileURL(for item: ItemRecord) -> URL? {
        guard let asset = item.primaryMediaAsset else { return nil }
        let hashToResolve = asset.cutoutHash ?? asset.blake3Hash
        if let engine = engine,
           let resolved = try? engine.resolveBlobPath(blake3Hash: hashToResolve, preferredWidthPx: 800),
           FileManager.default.fileExists(atPath: resolved) {
            return URL(fileURLWithPath: resolved)
        }
        let origPath = resolvePathAgainstVault(asset.originalPath)
        if FileManager.default.fileExists(atPath: origPath) {
            return URL(fileURLWithPath: origPath)
        }
        return nil
    }

    public func computeAndPersistEmbedding(for item: ItemRecord) async {
        guard let engine = engine else { return }
        let imgURL = resolvePrimaryImageFileURL(for: item)
        let embedding = await SemanticIntelligenceEngine.embedItem(item, primaryImageURL: imgURL)
        guard !embedding.isEmpty else { return }
        do {
            try engine.updateItemEmbedding(itemId: item.id, embedding: embedding)
            self.items = (try? engine.listItems()) ?? self.items
            self.analyticsSnapshot = try? engine.computeAnalytics(asOfTimestampMs: nil)
        } catch {
            // Keep UI responsive even if background embedding update is skipped
        }
    }

    public func indexAllMissingEmbeddings() async {
        guard let engine = engine, !isIndexingEmbeddings else { return }
        let missing = items.filter { $0.embeddingSiglip2 == nil || $0.embeddingSiglip2?.isEmpty == true }
        guard !missing.isEmpty else { return }

        isIndexingEmbeddings = true
        defer { isIndexingEmbeddings = false }

        for item in missing {
            let imgURL = resolvePrimaryImageFileURL(for: item)
            let vec = await SemanticIntelligenceEngine.embedItem(item, primaryImageURL: imgURL)
            if !vec.isEmpty {
                try? engine.updateItemEmbedding(itemId: item.id, embedding: vec)
            }
        }
        self.items = (try? engine.listItems()) ?? self.items
        self.analyticsSnapshot = try? engine.computeAnalytics(asOfTimestampMs: nil)
    }

    public func executeSemanticVibeSearch(query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let engine = engine else {
            semanticSearchResults = []
            semanticSearchLatencyMs = nil
            return
        }

        if items.contains(where: { $0.embeddingSiglip2 == nil || $0.embeddingSiglip2?.isEmpty == true }) {
            await indexAllMissingEmbeddings()
        }

        let queryVector = await SemanticIntelligenceEngine.embedTextQuery(trimmed)
        let startNs = DispatchTime.now().uptimeNanoseconds
        let hits = (try? engine.semanticSearch(queryEmbedding: queryVector, limit: 36)) ?? []
        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - startNs) / 1_000_000.0

        self.semanticSearchResults = hits
        self.semanticSearchLatencyMs = elapsedMs
    }

    public func openEnsembleInSpatialLookbook(
        matchedItems: [ItemRecord],
        title: String = "Editorial Match Ensemble"
    ) {
        guard !matchedItems.isEmpty else {
            presentToast("No matching closet pieces to load into Lookbook Studio")
            return
        }
        let nowMs = Self.currentTimestampMs()
        let layers: [SpatialCanvasLayer] = matchedItems.enumerated().map { idx, piece in
            let slotPos: (Float, Float) = {
                switch piece.category {
                case .outerwear, .tailoring: return (0.30, 0.22)
                case .shirts, .knitwear: return (0.48, 0.26)
                case .trousers: return (0.46, 0.56)
                case .footwear: return (0.52, 0.82)
                case .accessories: return (0.72, 0.34)
                case .other: return (Float(0.28 + Double(idx) * 0.14), Float(0.30 + Double(idx) * 0.14))
                }
            }()
            return SpatialCanvasLayer(
                itemId: piece.id,
                zIndex: Int32(idx),
                x: slotPos.0,
                y: slotPos.1,
                scale: 1.0,
                rotationDeg: 0.0,
                relitAssetHash: nil
            )
        }

        let outfit = SpatialOutfit(
            id: "outfit-editorial-\(nowMs)",
            name: title,
            layers: layers,
            createdAtMs: nowMs,
            updatedAtMs: nowMs
        )
        if let engine = engine {
            _ = try? engine.upsertOutfit(outfit: outfit)
            reloadAllVaultState()
        }
        pendingLookbookEnsembleItemIds = matchedItems.map(\.id)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            activeSection = .lookbook
        }
        AtelierHaptics.drawerTransition()
        presentToast("Opened \(matchedItems.count)-piece ensemble in Spatial Lookbook Studio")
    }

    public func attachTurntable3DModel(to itemId: String, usdzFileURL: URL) {
        guard let engine = engine,
              var item = items.first(where: { $0.id == itemId }) else { return }
        do {
            let stagedURL = try stageAccessibleFileCopy(for: usdzFileURL)
            defer { try? FileManager.default.removeItem(at: stagedURL) }

            let asset = try engine.ingestMediaFile(
                sourceFilePath: stagedURL.path,
                role: .turntable3D,
                capturedAtMs: Self.currentTimestampMs()
            )
            // Materialize a .usdz-extension link in <vaultRoot>/turntable_usdz/ so SceneKit/ModelIO dispatches USDZ cleanly
            _ = materializeUsdzExtensionURL(for: asset, fallbackSourceURL: stagedURL)

            item.media.removeAll { $0.role == .turntable3D }
            item.media.append(asset)
            item.updatedAtMs = Self.currentTimestampMs()
            _ = try engine.upsertItem(item: item)
            AtelierHaptics.careTaskCompleted()
            reloadAllVaultState()
            presentToast("Attached 3D Heritage Turntable (.usdz) to \"\(item.name)\"")
        } catch {
            presentToast("3D Turntable import failed: \(error.localizedDescription)")
        }
    }

    public func reconstructAndAttachTurntable3D(to itemId: String, inputURL: URL) async {
        let didScope = inputURL.startAccessingSecurityScopedResource()
        defer { if didScope { inputURL.stopAccessingSecurityScopedResource() } }

        let outDir = vaultRootURL.appendingPathComponent("turntable_usdz", isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let tempOutURL = outDir.appendingPathComponent("recon-\(itemId)-\(UUID().uuidString).usdz")

        do {
            let generatedUsdz = try await PhotogrammetryReconstructionCoordinator.shared.reconstructModel(
                fromInputFolder: inputURL,
                outputUsdzURL: tempOutURL
            )
            attachTurntable3DModel(to: itemId, usdzFileURL: generatedUsdz)
            try? FileManager.default.removeItem(at: tempOutURL)
        } catch {
            presentToast("3D reconstruction failed: \(error.localizedDescription)")
        }
    }

    public func resolveTurntable3DModelURL(for asset: MediaAsset) -> URL? {
        materializeUsdzExtensionURL(for: asset, fallbackSourceURL: nil)
    }

    private func materializeUsdzExtensionURL(for asset: MediaAsset, fallbackSourceURL: URL?) -> URL? {
        let cacheDir = vaultRootURL.appendingPathComponent("turntable_usdz", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let targetUsdzURL = cacheDir.appendingPathComponent("\(asset.blake3Hash).usdz")

        if FileManager.default.fileExists(atPath: targetUsdzURL.path) {
            return targetUsdzURL
        }

        var candidateBlobPaths: [String] = []
        if let engine = engine,
           let resolved = try? engine.resolveBlobPath(blake3Hash: asset.blake3Hash, preferredWidthPx: 0) {
            candidateBlobPaths.append(resolved)
        }
        if !asset.originalPath.isEmpty {
            candidateBlobPaths.append(resolvePathAgainstVault(asset.originalPath))
        }
        if let fallback = fallbackSourceURL {
            candidateBlobPaths.append(fallback.path)
        }

        for srcPath in candidateBlobPaths where FileManager.default.fileExists(atPath: srcPath) {
            let srcURL = URL(fileURLWithPath: srcPath)
            if (try? FileManager.default.linkItem(at: srcURL, to: targetUsdzURL)) != nil {
                return targetUsdzURL
            }
            if (try? FileManager.default.copyItem(at: srcURL, to: targetUsdzURL)) != nil {
                return targetUsdzURL
            }
        }
        return nil
    }

    // MARK: - Backup Import / Export, CSV, APFS Snapshots & Sample Closet

    @discardableResult
    public func importRawPayload(_ rawText: String) -> Bool {
        guard let engine = engine else { return false }
        let bomAndWhitespace = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))
        let trimmed = rawText.trimmingCharacters(in: bomAndWhitespace)
        guard !trimmed.isEmpty else {
            presentToast("No content found to import")
            return false
        }

        let isJsonLike = trimmed.hasPrefix("{") || trimmed.hasPrefix("[")
        let isHtmlLike = trimmed.hasPrefix("<")
        let hasAtelierDashboardScript = trimmed.range(of: "DEFAULT_ITEMS", options: .caseInsensitive) != nil
            || trimmed.range(of: "DEFAULT_SIZES", options: .caseInsensitive) != nil
            || trimmed.range(of: "DEFAULT_OUTFITS", options: .caseInsensitive) != nil

        // 1. Try native Rust v1/v2 JSON, .atelier archive & standalone .html dashboard importer first
        if isJsonLike || isHtmlLike || hasAtelierDashboardScript {
            if let report = try? engine.importV1JsonString(jsonPayload: trimmed),
               (report.migrated || report.itemsMigrated > 0 || report.sizesMigrated > 0 || report.outfitsMigrated > 0) {
                reloadAllVaultState()
                let photoSuffix = report.blobsExtracted > 0
                    ? " · \(report.blobsExtracted) photo\(report.blobsExtracted == 1 ? "" : "s")"
                    : ""
                presentToast("Imported \(report.itemsMigrated) pieces, \(report.sizesMigrated) sizes, \(report.outfitsMigrated) outfits\(photoSuffix)")
                Task { @MainActor [weak self] in await self?.indexAllMissingEmbeddings() }
                return true
            }
            // Fallback JSON parser for plain JSON item arrays or custom v1 payloads
            if isJsonLike,
               let data = trimmed.data(using: .utf8),
               let jsonObj = try? JSONSerialization.jsonObject(with: data) {
                let importedCount = importParsedJsonFallback(jsonObj, using: engine)
                if importedCount > 0 {
                    reloadAllVaultState()
                    presentToast("Imported \(importedCount) wardrobe record\(importedCount == 1 ? "" : "s")")
                    Task { @MainActor [weak self] in await self?.indexAllMissingEmbeddings() }
                    return true
                }
            }
            // Safety guard: never allow HTML/XML or JS script payloads to fall through into the CSV row splitter
            if isHtmlLike {
                presentToast("Could not find Wardrobe Atelier items in HTML file")
                return false
            }
            if hasAtelierDashboardScript {
                presentToast("Could not parse Wardrobe Atelier items from script payload")
                return false
            }
        }

        // 2. CSV Spreadsheet fallback (RFC-4180 quote-aware multi-line record parser)
        let parsedRows = Self.parseCsvRecords(trimmed)
        var csvImported = 0
        let nowMs = Self.currentTimestampMs()

        for (index, cols) in parsedRows.enumerated() {
            guard let first = cols.first, !first.isEmpty else { continue }
            if index == 0 && first.lowercased() == "name" && cols.count > 1 { continue }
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
            Task { @MainActor [weak self] in await self?.indexAllMissingEmbeddings() }
            return true
        }

        presentToast("Could not parse items — check .atelier, .html, .json, or .csv format")
        return false
    }

    public func exportJsonBackup(to destinationURL: URL) {
        guard let engine = engine else { return }
        let didStart = destinationURL.startAccessingSecurityScopedResource()
        defer { if didStart { destinationURL.stopAccessingSecurityScopedResource() } }

        do {
            _ = try engine.exportVaultJsonBackup(targetPath: destinationURL.path)
            let isAtelierArchive = destinationURL.pathExtension.lowercased() == "atelier"
            presentToast(
                isAtelierArchive
                    ? "Exported lossless Wardrobe Atelier archive (.atelier)"
                    : "Exported lossless Wardrobe Atelier backup (.json)"
            )
        } catch {
            presentToast("Backup export failed: \(error.localizedDescription)")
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
        Task { @MainActor [weak self] in await self?.indexAllMissingEmbeddings() }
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
        let prevProofs = signedProvenanceProofs
        inspectedItemId = nil

        for item in prevItems { _ = try? engine.deleteItem(itemId: item.id) }
        for sz in prevSizes { _ = try? engine.deleteSize(sizeId: sz.id) }
        for out in prevOutfits { _ = try? engine.deleteOutfit(outfitId: out.id) }
        signedProvenanceProofs.removeAll()
        persistProvenanceProofs()
        CoreSpotlightIndexer.shared.removeAllItems()

        reloadAllVaultState()
        presentToast("Cleared wardrobe vault", undoTitle: "Undo") { [weak self] in
            guard let self, let engine = self.engine else { return }
            for prev in prevItems { _ = try? engine.upsertItem(item: prev) }
            for prev in prevSizes { _ = try? engine.upsertSize(profile: prev) }
            for prev in prevOutfits { _ = try? engine.upsertOutfit(outfit: prev) }
            self.signedProvenanceProofs = prevProofs
            self.persistProvenanceProofs()
            self.reloadAllVaultState()
        }
    }

    // MARK: - Keyboard Shortcut, Spotlight & URL Scheme Deep-Link Handlers

    public func focusClosetSearch() {
        isUnifiedSearchPresented = true
        searchFocusToken = UUID()
    }

    public func stepDossierChapter(_ delta: Int) {
        guard inspectedItemId != nil else { return }
        let all = SpatialDossierChapter.allCases
        guard let idx = all.firstIndex(of: activeDossierChapter) else { return }
        let nextIdx = min(max(idx + delta, 0), all.count - 1)
        if nextIdx != idx {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                activeDossierChapter = all[nextIdx]
            }
            AtelierHaptics.drawerTransition()
        }
    }

    public func handleEscapeCommand() {
        if TearOffPanelController.shared.isOpticalLoupeVisible {
            TearOffPanelController.shared.closeOpticalLoupe()
        } else if isUnifiedSearchPresented {
            isUnifiedSearchPresented = false
        } else if activeEditorMode != nil {
            activeEditorMode = nil
        } else if isVaultSheetPresented {
            isVaultSheetPresented = false
        } else if inspectedItemId != nil {
            closeInspectionDrawer()
        } else if isTimeScrubbing {
            setTimeScrubber(enabled: false)
        }
    }

    public func handleSpotlightUserActivity(_ userActivity: NSUserActivity) {
        guard let targetId = CoreSpotlightIndexer.extractItemId(from: userActivity) else {
            return
        }
        activeSection = .closet
        NSApp.activate()
        for window in NSApp.windows where !(window is NSPanel) {
            window.makeKeyAndOrderFront(nil)
        }
        if items.contains(where: { $0.id == targetId }) {
            openInspectionDrawer(for: targetId)
        } else {
            presentToast("Item \(targetId) not found in local vault")
        }
    }

    public func handleIncomingURL(_ url: URL) {
        if url.isFileURL {
            let ext = url.pathExtension.lowercased()
            if ext == "atelier" || ext == "json" || ext == "html" || ext == "htm" || ext == "csv" {
                let didScope = url.startAccessingSecurityScopedResource()
                defer { if didScope { url.stopAccessingSecurityScopedResource() } }
                let payload = (try? String(contentsOf: url, encoding: .utf8))
                    ?? (try? String(contentsOf: url, encoding: .isoLatin1))
                if let payload {
                    _ = importRawPayload(payload)
                }
            }
            return
        }

        guard url.scheme?.lowercased() == "wardrobe" else { return }
        let host = url.host?.lowercased() ?? ""
        let pathParts = url.pathComponents.filter { $0 != "/" }

        NSApp.activate()
        for window in NSApp.windows where !(window is NSPanel) {
            window.makeKeyAndOrderFront(nil)
        }

        if host == "item", let targetId = pathParts.first, !targetId.isEmpty {
            activeSection = .closet
            if items.contains(where: { $0.id == targetId }) {
                openInspectionDrawer(for: targetId)
            } else {
                presentToast("Item \(targetId) not found in local vault")
            }
        } else if host == "shipments" || host == "journeys" {
            activeSection = .shipments
        } else if host == "analytics" || host == "archive" {
            activeSection = .analytics
        } else if host == "outfits" || host == "ensembles" {
            activeSection = .closet
            wardrobeSubMode = .ensembles
        } else if host == "lookbook" {
            activeSection = .lookbook
        } else if host == "sizing" || host == "lasts" || host == "fit" {
            activeSection = .sizing
        } else if host == "closet" || host == "wardrobe" {
            activeSection = .closet
            wardrobeSubMode = .pieces
        }
    }

    // MARK: - Wardrobe Atelier v3.0: Spatial Dossiers, Houses, Material Mills, Routes & Work Orders

    public func maker(for item: ItemRecord) -> MakerRecord? {
        if let explicitId = itemDossiers[item.id]?.makerId,
           let matched = makers.first(where: { $0.id == explicitId }) {
            return matched
        }
        let cleanBrand = item.brand.replacingOccurrences(of: "(Sample)", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanBrand.isEmpty else { return nil }
        if let exact = makers.first(where: { $0.name.caseInsensitiveCompare(cleanBrand) == .orderedSame }) {
            return exact
        }
        return makers.first(where: {
            cleanBrand.localizedCaseInsensitiveContains($0.name) || $0.name.localizedCaseInsensitiveContains(cleanBrand)
        })
    }

    public func mill(for item: ItemRecord) -> MaterialMillRecord? {
        if let explicitId = itemDossiers[item.id]?.millId,
           let matched = materialMills.first(where: { $0.id == explicitId }) {
            return matched
        }
        let hay = "\(item.name) \(item.material.colorName) \(item.notes) \(item.material.fiberComposition ?? "")".lowercased()
        if hay.contains("cordovan") || hay.contains("horween") {
            return materialMills.first(where: { $0.id == "mill-horween" })
        } else if hay.contains("donegal") || hay.contains("tweed") || hay.contains("moon") {
            return materialMills.first(where: { $0.id == "mill-abraham-moon" })
        } else if hay.contains("suede") || item.material.fabricType == .suede {
            return materialMills.first(where: { $0.id == "mill-cf-stead" })
        } else if hay.contains("wax") || item.material.fabricType == .waxedCotton {
            return materialMills.first(where: { $0.id == "mill-halley-stevensons" })
        } else if hay.contains("grain") || hay.contains("pebble") || item.material.fabricType == .pebbleGrainCalf {
            return materialMills.first(where: { $0.id == "mill-annonay" })
        } else if item.category == .footwear || item.material.fabricType == .boxCalf {
            return materialMills.first(where: { $0.id == "mill-du-puy" })
        } else if hay.contains("flannel") || item.material.fabricType == .woolFlannel {
            return materialMills.first(where: { $0.id == "mill-fox-brothers" })
        } else if item.material.fabricType == .worstedWool || item.material.fabricType == .cashmereKnit {
            return materialMills.first(where: { $0.id == "mill-vbc" })
        }
        return nil
    }

    /// Returns the persisted `ItemSpatialDossier` for `itemId`, or synthesizes an editorial starter dossier
    /// with category-appropriate blueprint construction pins so Chapter II is immediately interactive.
    public func dossier(for item: ItemRecord) -> ItemSpatialDossier {
        if let existing = itemDossiers[item.id] {
            return existing
        }
        let defaultPins: [SpatialDetailPin]
        switch item.category {
        case .footwear:
            defaultPins = [
                SpatialDetailPin(
                    id: "pin-\(item.id)-welt",
                    u: 0.34,
                    v: 0.74,
                    z: 0.03,
                    marginSide: .left,
                    kind: .craft,
                    title: "Goodyear Welt & Sole Edge",
                    note: "\(item.material.fabricType.displayLabel) upper · full channel stitched welt",
                    alterationCostMinor: nil,
                    macroAssetHash: nil
                ),
                SpatialDetailPin(
                    id: "pin-\(item.id)-toe",
                    u: 0.71,
                    v: 0.80,
                    z: 0.04,
                    marginSide: .right,
                    kind: .alteration,
                    title: "Flush Brass Toe Plates",
                    note: "Cobbler inspection · sole tip & heel lift tolerance",
                    alterationCostMinor: nil,
                    macroAssetHash: nil
                )
            ]
        case .trousers:
            defaultPins = [
                SpatialDetailPin(
                    id: "pin-\(item.id)-waist",
                    u: 0.36,
                    v: 0.22,
                    z: 0.02,
                    marginSide: .left,
                    kind: .craft,
                    title: "Curtained Waistband & Side Adjusters",
                    note: "\(item.material.fabricType.displayLabel) · split rear waistband allowance",
                    alterationCostMinor: nil,
                    macroAssetHash: nil
                ),
                SpatialDetailPin(
                    id: "pin-\(item.id)-hem",
                    u: 0.66,
                    v: 0.84,
                    z: 0.02,
                    marginSide: .right,
                    kind: .alteration,
                    title: "Turn-Up Cuff Finish",
                    note: "1.75 in turn-up weighted cleanly over shoe vamp",
                    alterationCostMinor: nil,
                    macroAssetHash: nil
                )
            ]
        case .tailoring, .outerwear:
            defaultPins = [
                SpatialDetailPin(
                    id: "pin-\(item.id)-lapel",
                    u: 0.38,
                    v: 0.30,
                    z: 0.04,
                    marginSide: .left,
                    kind: .craft,
                    title: "Floating Canvas & Lapel Roll",
                    note: "Pad-stitched chest canvas · natural horn hardware",
                    alterationCostMinor: nil,
                    macroAssetHash: nil
                ),
                SpatialDetailPin(
                    id: "pin-\(item.id)-cuff",
                    u: 0.74,
                    v: 0.66,
                    z: 0.03,
                    marginSide: .right,
                    kind: .alteration,
                    title: "Working Surgeon's Cuffs",
                    note: "0.5 in linen cuff exposure at wrist bone",
                    alterationCostMinor: nil,
                    macroAssetHash: nil
                )
            ]
        default:
            defaultPins = [
                SpatialDetailPin(
                    id: "pin-\(item.id)-collar",
                    u: 0.44,
                    v: 0.22,
                    z: 0.03,
                    marginSide: .left,
                    kind: .craft,
                    title: "Unfused Collar Roll & Placket",
                    note: "\(item.material.fabricType.displayLabel) · single-needle side seams",
                    alterationCostMinor: nil,
                    macroAssetHash: nil
                ),
                SpatialDetailPin(
                    id: "pin-\(item.id)-buttons",
                    u: 0.62,
                    v: 0.56,
                    z: 0.03,
                    marginSide: .right,
                    kind: .craft,
                    title: "Mother-of-Pearl Shank Buttons",
                    note: "Crow's-foot hand shanking · gusseted hem",
                    alterationCostMinor: nil,
                    macroAssetHash: nil
                )
            ]
        }

        return ItemSpatialDossier(
            itemId: item.id,
            makerId: maker(for: item)?.id,
            millId: mill(for: item)?.id,
            measurements: nil,
            detailPins: defaultPins,
            waypoints: [],
            commissionStage: item.status == .commissioned ? "Benchroom pattern cutting & lasting" : nil,
            targetDispatchLabel: item.status == .commissioned ? "SCHEDULED DISPATCH" : nil,
            updatedAtMs: item.updatedAtMs
        )
    }

    public func saveItemDossier(_ dossier: ItemSpatialDossier) {
        guard let engine = engine else { return }
        var stamped = dossier
        stamped.updatedAtMs = Self.currentTimestampMs()
        do {
            let saved = try engine.upsertItemDossier(dossier: stamped)
            itemDossiers[saved.itemId] = saved
            AtelierHaptics.careTaskCompleted()
        } catch {
            presentToast("Could not save spatial dossier: \(error.localizedDescription)")
        }
    }

    public func saveMaker(_ maker: MakerRecord) {
        guard let engine = engine else { return }
        var stamped = maker
        stamped.updatedAtMs = Self.currentTimestampMs()
        do {
            _ = try engine.upsertMaker(maker: stamped)
            reloadAllVaultState()
            presentToast("Saved house \"\(stamped.name)\"")
        } catch {
            presentToast("Could not save house: \(error.localizedDescription)")
        }
    }

    public func deleteMaker(id: String) {
        guard let engine = engine else { return }
        _ = try? engine.deleteMaker(makerId: id)
        reloadAllVaultState()
    }

    public func saveMaterialMill(_ mill: MaterialMillRecord) {
        guard let engine = engine else { return }
        var stamped = mill
        stamped.updatedAtMs = Self.currentTimestampMs()
        do {
            _ = try engine.upsertMaterialMill(mill: stamped)
            reloadAllVaultState()
            presentToast("Saved mill \"\(stamped.name)\"")
        } catch {
            presentToast("Could not save mill: \(error.localizedDescription)")
        }
    }

    public func deleteMaterialMill(id: String) {
        guard let engine = engine else { return }
        _ = try? engine.deleteMaterialMill(millId: id)
        reloadAllVaultState()
    }

    public func saveCustomHeritageLast(_ spec: LastGeometrySpec) {
        guard let engine = engine else { return }
        do {
            let saved = try engine.upsertCustomHeritageLast(spec: spec)
            self.heritageLasts = engine.listHeritageLasts()
            presentToast("Added \(saved.maker) \(saved.lastName) last to sizing matrix")
        } catch {
            presentToast("Could not save custom last: \(error.localizedDescription)")
        }
    }

    public func lookupGazetteer(query: String) -> [WorkshopGazetteerEntry] {
        guard let engine = engine else { return [] }
        return engine.lookupWorkshopGazetteer(query: query)
    }

    public func resolveRouteWaypoints(for itemId: String, supplyChainMode: Bool) -> [ShipmentWaypoint] {
        guard let engine = engine else { return [] }
        return (try? engine.resolveItemRoute(
            itemId: itemId,
            destinationCity: destinationCityLabel,
            destinationLat: destinationCoord.lat,
            destinationLon: destinationCoord.lon,
            supplyChainMode: supplyChainMode
        )) ?? []
    }

    public func exportTailorWorkOrderPDF(for item: ItemRecord) {
        guard let engine = engine else { return }
        // Persist current dossier first so any starter/edited pins are included in the PDF ticket
        if itemDossiers[item.id] == nil {
            let synth = dossier(for: item)
            _ = try? engine.upsertItemDossier(dossier: synth)
            itemDossiers[item.id] = synth
        }

        let savePanel = NSSavePanel()
        savePanel.title = "Export Tailor & Cobbler Work-Order Ticket (PDF)"
        let safeSlug = item.name
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "/", with: "-")
        savePanel.nameFieldStringValue = "WorkOrder_\(safeSlug).pdf"
        savePanel.allowedContentTypes = [.pdf]
        savePanel.canCreateDirectories = true

        guard savePanel.runModal() == .OK, let destinationURL = savePanel.url else {
            return
        }

        let didScope = destinationURL.startAccessingSecurityScopedResource()
        defer { if didScope { destinationURL.stopAccessingSecurityScopedResource() } }

        let ownerName: String = {
            let full = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
            return full.isEmpty ? "Private Wardrobe Client" : full
        }()

        do {
            let result = try engine.exportTailorWorkOrder(
                itemId: item.id,
                outputPdfPath: destinationURL.path,
                ownerDisplayName: ownerName
            )
            AtelierHaptics.deliveryMarked()
            presentToast("Exported work-order ticket (\(result.pinCount) specification\(result.pinCount == 1 ? "" : "s"))")
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                NSWorkspace.shared.open(destinationURL)
            }
        } catch {
            presentToast("Work-order export failed: \(error.localizedDescription)")
        }
    }

    /// Blends exact lexical matches (maker, piece, fabric, city, mill, tracking) ahead of visual/semantic matches.
    public func unifiedSearchMatches(query: String) -> [ItemRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else {
            return Array(displayedItemsSource.prefix(8))
        }

        var ordered: [ItemRecord] = []
        var seen = Set<String>()

        for item in displayedItemsSource {
            let mk = maker(for: item)
            let ml = mill(for: item)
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
                item.notes,
                mk?.workshopCity ?? "",
                mk?.country ?? "",
                ml?.name ?? "",
                ml?.region ?? ""
            ].joined(separator: " ").lowercased()

            if haystack.contains(trimmed) {
                ordered.append(item)
                seen.insert(item.id)
            }
        }

        for hit in semanticSearchResults where !seen.contains(hit.id) {
            ordered.append(hit)
            seen.insert(hit.id)
        }

        return Array(ordered.prefix(16))
    }

    // MARK: - Phase 4.2: Serverless P2P Sync (Iroh QUIC + Loro CRDT + XChaCha20-Poly1305 E2EE)

    public func refreshSyncStatus() {
        guard let engine = engine else { return }
        self.syncStatus = engine.getSyncStatus()
    }

    /// Generates an ephemeral 5-minute P2P pairing QR ticket bound to the Keychain 256-bit E2EE sync key.
    /// Zero background sockets open unless explicitly invoked by user click.
    public func generateEphemeralPairingTicket(overrideEncryptionKeyHex: String? = nil) throws -> SyncPairingTicket {
        guard let engine = engine else {
            throw NSError(domain: "AtelierStore", code: 2, userInfo: [NSLocalizedDescriptionKey: "Vault engine unavailable"])
        }
        let keyHex: String
        if let custom = overrideEncryptionKeyHex?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            try TouchIdProvenanceEnclave.shared.updateSyncEncryptionKeyHex(custom)
            keyHex = custom
        } else {
            keyHex = try TouchIdProvenanceEnclave.shared.loadOrCreateSyncEncryptionKeyHex()
        }
        let ticket = try engine.generateSyncPairingTicket(encryptionKeyHex: keyHex)
        self.activePairingTicket = ticket
        self.syncStatus = engine.getSyncStatus()
        AtelierHaptics.careTaskCompleted()
        return ticket
    }

    /// Connects to a peer Mac via an ephemeral Iroh pairing ticket and merges Loro CRDT operations over E2EE QUIC.
    public func pairAndSyncWithPeer(
        ticketPayload: String,
        overrideEncryptionKeyHex: String? = nil
    ) async throws -> SyncStatusSnapshot {
        guard let engine = engine else {
            throw NSError(domain: "AtelierStore", code: 2, userInfo: [NSLocalizedDescriptionKey: "Vault engine unavailable"])
        }
        let cleanTicket = ticketPayload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTicket.isEmpty else {
            throw NSError(domain: "AtelierStore", code: 3, userInfo: [NSLocalizedDescriptionKey: "Paste a peer pairing ticket first."])
        }

        let keyHex: String
        if let custom = overrideEncryptionKeyHex?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            try TouchIdProvenanceEnclave.shared.updateSyncEncryptionKeyHex(custom)
            keyHex = custom
        } else {
            keyHex = try TouchIdProvenanceEnclave.shared.loadOrCreateSyncEncryptionKeyHex()
        }

        isSyncSessionActive = true
        defer { isSyncSessionActive = false }

        let snapshot = try await Task.detached(priority: .userInitiated) {
            try engine.syncWithPeerTicket(
                peerTicketPayload: cleanTicket,
                encryptionKeyHex: keyHex
            )
        }.value

        self.syncStatus = snapshot
        reloadAllVaultState()
        Task { @MainActor [weak self] in
            await self?.indexAllMissingEmbeddings()
        }
        AtelierHaptics.deliveryMarked()
        presentToast("P2P Vault Sync completed (\(snapshot.crdtOpCount) CRDT ops)")
        return snapshot
    }

    // MARK: - Phase 4.3: Touch ID Ed25519 BLAKE3 Merkle Provenance & PDF/A Insurance Dossier

    /// Returns the live BLAKE3 Merkle provenance proof for `itemId`, preserving any verified Touch ID Ed25519
    /// signature from the current session as long as the item's Merkle root remains unchanged.
    public func liveItemProvenanceProof(for itemId: String) -> MerkleProvenanceProof? {
        guard let engine = engine,
              let unsigned = try? engine.computeItemProvenance(
                  itemId: itemId,
                  signerPubHex: nil,
                  signatureHex: nil
              ) else {
            return nil
        }
        if let cachedSigned = signedProvenanceProofs[itemId],
           cachedSigned.merkleRootBlake3 == unsigned.merkleRootBlake3 {
            return cachedSigned
        }
        return unsigned
    }

    /// Prompts Touch ID, signs the raw 32-byte decoded BLAKE3 Merkle root with Keychain Ed25519,
    /// and verifies `proof.verified == true` deterministically inside `atelier-core`.
    public func signAndVerifyItemProvenanceWithTouchId(for item: ItemRecord) async throws -> MerkleProvenanceProof {
        guard let engine = engine else {
            throw NSError(domain: "AtelierStore", code: 2, userInfo: [NSLocalizedDescriptionKey: "Vault engine unavailable"])
        }
        let unsigned = try engine.computeItemProvenance(
            itemId: item.id,
            signerPubHex: nil,
            signatureHex: nil
        )
        let signature = try await TouchIdProvenanceEnclave.shared.authenticateAndSignHexPayload(
            unsigned.merkleRootBlake3,
            reason: "Sign cryptographic BLAKE3 Merkle provenance root for \"\(item.name)\""
        )
        let verifiedProof = try engine.computeItemProvenance(
            itemId: item.id,
            signerPubHex: signature.publicKeyHex,
            signatureHex: signature.signatureHex
        )
        signedProvenanceProofs[item.id] = verifiedProof
        persistProvenanceProofs()
        AtelierHaptics.careTaskCompleted()
        if verifiedProof.verified {
            presentToast("Touch ID Ed25519 provenance signature verified for \"\(item.name)\"")
        } else {
            presentToast("Signed provenance root for \"\(item.name)\"")
        }
        return verifiedProof
    }

    private struct PersistedProvenanceSignatureRecord: Codable {
        let itemId: String
        let merkleRootBlake3: String
        let signerPublicKeyHex: String
        let signatureEd25519Hex: String
        let signedAtMs: Int64?
    }

    private var provenanceSignaturesFileURL: URL {
        vaultRootURL
            .appendingPathComponent("v2", isDirectory: true)
            .appendingPathComponent("provenance_signatures.json", isDirectory: false)
    }

    private func persistProvenanceProofs() {
        let records: [PersistedProvenanceSignatureRecord] = signedProvenanceProofs.values.compactMap { proof in
            guard let pub = proof.signerPublicKeyHex,
                  let sig = proof.signatureEd25519Hex,
                  !pub.isEmpty,
                  !sig.isEmpty else {
                return nil
            }
            return PersistedProvenanceSignatureRecord(
                itemId: proof.itemId,
                merkleRootBlake3: proof.merkleRootBlake3,
                signerPublicKeyHex: pub,
                signatureEd25519Hex: sig,
                signedAtMs: proof.signedAtMs
            )
        }
        let targetURL = provenanceSignaturesFileURL
        do {
            try FileManager.default.createDirectory(
                at: targetURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(records)
            try data.write(to: targetURL, options: .atomic)
        } catch {
            // Non-fatal if disk is read-only
        }
    }

    private func loadPersistedProvenanceProofs() {
        guard let engine = engine else { return }
        let sourceURL = provenanceSignaturesFileURL
        guard let data = try? Data(contentsOf: sourceURL),
              let records = try? JSONDecoder().decode([PersistedProvenanceSignatureRecord].self, from: data) else {
            return
        }
        var restored: [String: MerkleProvenanceProof] = [:]
        for entry in records {
            if var proof = try? engine.computeItemProvenance(
                itemId: entry.itemId,
                signerPubHex: entry.signerPublicKeyHex,
                signatureHex: entry.signatureEd25519Hex
            ),
            proof.verified,
            proof.merkleRootBlake3 == entry.merkleRootBlake3 {
                if let ts = entry.signedAtMs {
                    proof.signedAtMs = ts
                }
                restored[entry.itemId] = proof
            }
        }
        self.signedProvenanceProofs = restored
    }

    /// Prompts Touch ID to sign the collection BLAKE3 Merkle digest, runs `NSSavePanel` (`allowedContentTypes: [.pdf]`),
    /// compiles the archival PDF/A insurance dossier in `< 150ms`, and reveals/opens the generated PDF/A.
    public func exportTouchIdSignedInsuranceDossier(ownerDisplayName: String) async {
        guard let engine = engine else { return }
        guard !isExportingDossier else { return }

        let cleanOwner: String = {
            let trimmed = ownerDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
            let fullUser = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
            return fullUser.isEmpty ? "Wardrobe Atelier Collector" : fullUser
        }()

        isExportingDossier = true
        defer { isExportingDossier = false }

        do {
            // 1. Query canonical collection BLAKE3 Merkle root from Rust prior to Touch ID signing
            let probeURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("atelier-dossier-probe-\(UUID().uuidString).pdf")
            defer { try? FileManager.default.removeItem(at: probeURL) }

            let unsignedProbe = try? engine.exportInsuranceDossier(
                outputPdfPath: probeURL.path,
                ownerDisplayName: cleanOwner,
                signerPubHex: nil,
                signatureHex: nil
            )

            let collectionRootHex: String = {
                if let root = unsignedProbe?.merkleRootBlake3, !root.isEmpty {
                    return root
                }
                // Deterministic 32-byte fallback digest if probe root is empty
                let manifest = items
                    .sorted { $0.id < $1.id }
                    .map { "\($0.id):\($0.updatedAtMs)" }
                    .joined(separator: "|")
                let sha = SHA256.hash(data: Data(manifest.utf8))
                return Data(sha).atelierHexLowerString
            }()

            // 2. Prompt Touch ID & sign the 32-byte collection Merkle digest with Keychain Ed25519
            let signed = try await TouchIdProvenanceEnclave.shared.authenticateAndSignHexPayload(
                collectionRootHex,
                reason: "Sign Wardrobe Atelier Archival Insurance Dossier (PDF/A)"
            )

            // 3. Present native NSSavePanel for PDF/A output
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let dateStamp = dateFormatter.string(from: Date())

            let savePanel = NSSavePanel()
            savePanel.title = "Export Touch ID Signed Insurance Dossier (PDF/A)"
            savePanel.nameFieldStringValue = "Wardrobe_Atelier_Insurance_Dossier_\(dateStamp).pdf"
            savePanel.allowedContentTypes = [.pdf]
            savePanel.canCreateDirectories = true

            guard savePanel.runModal() == .OK, let destinationURL = savePanel.url else {
                return
            }

            let didScope = destinationURL.startAccessingSecurityScopedResource()
            defer { if didScope { destinationURL.stopAccessingSecurityScopedResource() } }

            // 4. Compile signed PDF/A Insurance Dossier via atelier-core
            let report = try engine.exportInsuranceDossier(
                outputPdfPath: destinationURL.path,
                ownerDisplayName: cleanOwner,
                signerPubHex: signed.publicKeyHex,
                signatureHex: signed.signatureHex
            )

            self.lastDossierExportReport = report
            AtelierHaptics.deliveryMarked()
            presentToast("Compiled signed PDF/A dossier (\(report.itemCount) pieces in \(report.compileDurationMs) ms)")

            if FileManager.default.fileExists(atPath: destinationURL.path) {
                NSWorkspace.shared.open(destinationURL)
                NSWorkspace.shared.activateFileViewerSelecting([destinationURL])
            }
        } catch let enclaveErr as TouchIdProvenanceError {
            if case .cancelledByUser = enclaveErr {
                return
            }
            presentToast(enclaveErr.localizedDescription)
        } catch {
            presentToast("Insurance dossier export failed: \(error.localizedDescription)")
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

    /// RFC-4180 quote-aware CSV parser that preserves newlines inside double-quoted `notes` fields.
    nonisolated internal static func parseCsvRecords(_ rawCsv: String) -> [[String]] {
        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var insideQuotes = false
        let chars = Array(rawCsv)
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if ch == "\"" {
                if insideQuotes && i + 1 < chars.count && chars[i + 1] == "\"" {
                    currentField.append("\"")
                    i += 2
                    continue
                } else {
                    insideQuotes.toggle()
                }
            } else if ch == "," && !insideQuotes {
                currentRow.append(currentField.trimmingCharacters(in: .whitespaces))
                currentField = ""
            } else if (ch == "\n" || ch == "\r") && !insideQuotes {
                if ch == "\r" && i + 1 < chars.count && chars[i + 1] == "\n" {
                    i += 1
                }
                currentRow.append(currentField.trimmingCharacters(in: .whitespaces))
                currentField = ""
                if currentRow.contains(where: { !$0.isEmpty }) {
                    rows.append(currentRow)
                }
                currentRow = []
            } else {
                currentField.append(ch)
            }
            i += 1
        }

        if !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField.trimmingCharacters(in: .whitespaces))
            if currentRow.contains(where: { !$0.isEmpty }) {
                rows.append(currentRow)
            }
        }
        return rows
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
            let catStr = (dict["category_label"] as? String)
                ?? (dict["categoryLabel"] as? String)
                ?? (dict["category"] as? String)
                ?? "Shirts"
            let category = GarmentCategory.fromLooseLabel(catStr)
            let size = (dict["size_label"] as? String)
                ?? (dict["sizeLabel"] as? String)
                ?? (dict["size"] as? String)
                ?? ""

            let matDict = dict["material"] as? [String: Any]
            let oklchDict = (matDict?["oklch_primary"] as? [String: Any]) ?? (matDict?["oklchPrimary"] as? [String: Any])
            let colorName = (matDict?["color_name"] as? String)
                ?? (matDict?["colorName"] as? String)
                ?? (dict["color"] as? String)
                ?? ""
            let hex = (oklchDict?["fallback_hex"] as? String)
                ?? (oklchDict?["fallbackHex"] as? String)
                ?? (dict["swatchHex"] as? String)
                ?? Self.inferDefaultHex(colorName: colorName, category: category)

            let status = GarmentStatus.fromLooseLabel((dict["status"] as? String) ?? "Owned")
            let season = SeasonTag.fromLooseLabel((dict["season"] as? String) ?? "All-Season")

            let finDict = dict["financials"] as? [String: Any]
            let currency = CurrencyCode.fromIso(
                (finDict?["currency"] as? String) ?? (dict["currency"] as? String) ?? "USD"
            )
            let priceMinor = (finDict?["price_minor"] as? NSNumber)?.int64Value
                ?? (finDict?["priceMinor"] as? NSNumber)?.int64Value
                ?? (dict["price"] as? NSNumber).map { currency.majorToMinor($0.doubleValue) }
            let retailMinor = (finDict?["retail_price_minor"] as? NSNumber)?.int64Value
                ?? (finDict?["retailPriceMinor"] as? NSNumber)?.int64Value
                ?? (dict["retailPrice"] as? NSNumber).map { currency.majorToMinor($0.doubleValue) }
            let shipMinor = (finDict?["shipping_minor"] as? NSNumber)?.int64Value
                ?? (finDict?["shippingMinor"] as? NSNumber)?.int64Value
                ?? (dict["shippingCost"] as? NSNumber).map { currency.majorToMinor($0.doubleValue) }
            let dutyMinor = (finDict?["duty_usd_minor"] as? NSNumber)?.int64Value
                ?? (finDict?["dutyUsdMinor"] as? NSNumber)?.int64Value
                ?? (dict["dutyUsd"] as? NSNumber).map { CurrencyCode.usd.majorToMinor($0.doubleValue) }

            let rawWears = (dict["wear_count"] as? NSNumber)?.intValue
                ?? (dict["wearCount"] as? NSNumber)?.intValue
                ?? (dict["wears"] as? NSNumber)?.intValue
                ?? 0
            let wears = UInt32(max(0, rawWears))
            let notes = (dict["notes"] as? String) ?? ""

            let careDict = dict["care"] as? [String: Any]
            let careChecks = (careDict?["completed_task_ids"] as? [String])
                ?? (careDict?["completedTaskIds"] as? [String])
                ?? (dict["careChecks"] as? [String])
                ?? []

            let shipDict = dict["shipment"] as? [String: Any]
            let orderRef = (shipDict?["order_ref"] as? String) ?? (shipDict?["orderRef"] as? String) ?? (dict["orderRef"] as? String) ?? ""
            let orderDate = (shipDict?["order_date"] as? String) ?? (shipDict?["orderDate"] as? String) ?? (dict["orderDate"] as? String) ?? ""
            let carrier = (shipDict?["carrier"] as? String) ?? (dict["carrier"] as? String) ?? ""
            let tracking = (shipDict?["tracking"] as? String) ?? (dict["tracking"] as? String) ?? ""
            let trackingUrl = (shipDict?["tracking_url"] as? String) ?? (shipDict?["trackingUrl"] as? String) ?? (dict["trackingUrl"] as? String)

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
                    computedLandedMinor: (finDict?["computed_landed_minor"] as? NSNumber)?.int64Value ?? priceMinor
                ),
                shipment: ShipmentProvenance(
                    orderRef: orderRef,
                    orderDate: orderDate,
                    carrier: carrier,
                    tracking: tracking,
                    trackingUrl: trackingUrl
                ),
                care: CareStateSnapshot(
                    completedTaskIds: careChecks,
                    lastConditionedAtMs: (careDict?["last_conditioned_at_ms"] as? NSNumber)?.int64Value,
                    cedarRestUntilMs: (careDict?["cedar_rest_until_ms"] as? NSNumber)?.int64Value,
                    wearsSinceConditioning: wears,
                    rainExposuresSinceConditioning: 0,
                    needsConditioningAlert: false,
                    conditioningAlertMessage: nil
                ),
                media: [],
                wearCount: wears,
                lastWornMs: (dict["last_worn_ms"] as? NSNumber)?.int64Value ?? (wears > 0 ? nowMs : nil),
                lastWornLabel: (dict["last_worn_label"] as? String) ?? (dict["lastWorn"] as? String),
                embeddingSiglip2: nil,
                createdAtMs: (dict["created_at_ms"] as? NSNumber)?.int64Value ?? nowMs,
                updatedAtMs: (dict["updated_at_ms"] as? NSNumber)?.int64Value ?? nowMs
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
