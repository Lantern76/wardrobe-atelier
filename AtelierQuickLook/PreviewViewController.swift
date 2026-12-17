import Cocoa
import SwiftUI
import Quartz
#if canImport(QuickLookUI)
import QuickLookUI
#endif

// MARK: - Standalone macOS QuickLook Preview Extension (`.atelier` / `.json`)
// Zero dependency on `AtelierCore` so the `.appex` binary stays < 200 KB.

@objc(PreviewViewController)
public final class PreviewViewController: NSViewController, QLPreviewingController {

    override public func loadView() {
        let rootView = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 580))
        rootView.wantsLayer = true
        self.view = rootView
        self.preferredContentSize = NSSize(width: 800, height: 580)
    }

    public func preparePreviewOfFile(
        at url: URL,
        completionHandler handler: @escaping (Error?) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let rawData = try Data(contentsOf: url, options: [.mappedIfSafe])
                let snapshot = try QuickLookVaultParser.parse(data: rawData, fileName: url.lastPathComponent)

                DispatchQueue.main.async { [weak self] in
                    guard let self else {
                        handler(nil)
                        return
                    }
                    self.installPreviewContent(snapshot: snapshot)
                    handler(nil)
                }
            } catch {
                DispatchQueue.main.async {
                    handler(error)
                }
            }
        }
    }

    @MainActor
    private func installPreviewContent(snapshot: QuickLookVaultSnapshot) {
        for subview in view.subviews {
            subview.removeFromSuperview()
        }

        let hostingView = NSHostingView(rootView: AtelierQuickLookCoverView(snapshot: snapshot))
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hostingView)

        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: view.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }
}

// MARK: - Pure Foundation JSONSerialization Parser (v1.0 & v2.0 `.atelier` Backups)

private struct QuickLookGarmentSummary: Identifiable {
    let id: String
    let name: String
    let brand: String
    let category: String
    let sizeLabel: String
    let status: String
    let colorName: String
    let fabricLabel: String
    let oklch: (l: Double, c: Double, h: Double)?
    let fallbackHex: String
    let formattedPrice: String
    let wearCount: Int
    let approxUsdSortValue: Double
}

private struct QuickLookVaultSnapshot {
    let fileName: String
    let schemaVersion: String
    let exportedDateLabel: String?
    let totalPieces: Int
    let ownedCount: Int
    let inTransitCount: Int
    let commissionedCount: Int
    let watchlistCount: Int
    let archivedCount: Int
    let totalWears: Int
    let sizesCount: Int
    let outfitsCount: Int
    let eventsCount: Int
    let housesCount: Int
    let millsCount: Int
    let dossiersCount: Int
    let formattedValuation: String
    let categoryBreakdown: [(String, Int)]
    let topPieces: [QuickLookGarmentSummary]
}

private enum QuickLookVaultParserError: LocalizedError {
    case unrecognizedBackupFormat

    var errorDescription: String? {
        "File is not a valid Wardrobe Atelier (.atelier / .json) backup archive."
    }
}

private enum QuickLookVaultParser {
    private static let currencyOrder = ["USD", "GBP", "EUR", "JPY", "CAD", "CHF", "AUD"]

    static func parse(data: Data, fileName: String) throws -> QuickLookVaultSnapshot {
        let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])

        let itemDicts: [[String: Any]]
        var schemaVersion = "3.0.0"
        var exportedAtMs: Int64? = nil
        var sizesCount = 0
        var outfitsCount = 0
        var eventsCount = 0
        var housesCount = 0
        var millsCount = 0
        var dossiersCount = 0

        if let root = jsonObject as? [String: Any] {
            if let arr = root["items"] as? [[String: Any]] {
                itemDicts = arr
            } else if root["name"] != nil {
                itemDicts = [root]
            } else {
                throw QuickLookVaultParserError.unrecognizedBackupFormat
            }
            if let sv = (root["schema_version"] as? String) ?? (root["version"] as? String) {
                schemaVersion = sv
            } else if let verNum = root["version"] as? NSNumber {
                schemaVersion = "\(verNum.intValue).0"
            }
            exportedAtMs = (root["exported_at_ms"] as? NSNumber)?.int64Value
                ?? (root["exportedAtMs"] as? NSNumber)?.int64Value
            sizesCount = (root["sizes"] as? [Any])?.count ?? 0
            outfitsCount = (root["outfits"] as? [Any])?.count ?? 0
            eventsCount = (root["events"] as? [Any])?.count ?? 0
            housesCount = (root["makers"] as? [Any])?.count ?? 0
            millsCount = (root["mills"] as? [Any])?.count ?? 0
            dossiersCount = (root["dossiers"] as? [Any])?.count ?? 0
        } else if let rootArray = jsonObject as? [[String: Any]] {
            itemDicts = rootArray
            schemaVersion = "1.0"
        } else {
            throw QuickLookVaultParserError.unrecognizedBackupFormat
        }

        var ownedCount = 0
        var inTransitCount = 0
        var commissionedCount = 0
        var watchlistCount = 0
        var archivedCount = 0
        var totalWears = 0
        var spendMinorByIso: [String: Int64] = [:]
        var categoryCounts: [String: Int] = [:]
        var parsedPieces: [QuickLookGarmentSummary] = []

        for (index, dict) in itemDicts.enumerated() {
            let name = ((dict["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }

            let id = (dict["id"] as? String) ?? "item-\(index)"
            let brand = ((dict["brand"] as? String) ?? "Unbranded").trimmingCharacters(in: .whitespacesAndNewlines)
            let rawCategory = (dict["category_label"] as? String)
                ?? (dict["categoryLabel"] as? String)
                ?? (dict["category"] as? String)
                ?? "Other"
            let category = normalizeCategory(rawCategory)
            categoryCounts[category, default: 0] += 1

            let sizeLabel = (dict["size_label"] as? String)
                ?? (dict["sizeLabel"] as? String)
                ?? (dict["size"] as? String)
                ?? ""

            let rawStatus = (dict["status"] as? String) ?? "Owned"
            let status = normalizeStatus(rawStatus)
            switch status {
            case "Commissioned": commissionedCount += 1
            case "In Transit": inTransitCount += 1
            case "Watchlist": watchlistCount += 1
            case "Archived": archivedCount += 1
            default: ownedCount += 1
            }

            let wears = (dict["wear_count"] as? NSNumber)?.intValue
                ?? (dict["wearCount"] as? NSNumber)?.intValue
                ?? (dict["wears"] as? NSNumber)?.intValue
                ?? 0
            totalWears += max(0, wears)

            // Material & Perceptual OKLCH Extraction
            let materialDict = dict["material"] as? [String: Any]
            let colorName = (materialDict?["color_name"] as? String)
                ?? (materialDict?["colorName"] as? String)
                ?? (dict["color"] as? String)
                ?? category
            let rawFabric = (materialDict?["fabric_type"] as? String)
                ?? (materialDict?["fabricType"] as? String)
                ?? ""
            let fabricLabel = humanizeFabric(rawFabric)

            var oklchTuple: (l: Double, c: Double, h: Double)? = nil
            var fallbackHex = (dict["swatchHex"] as? String) ?? inferFallbackHex(colorName: colorName, category: category)

            if let okDict = (materialDict?["oklch_primary"] as? [String: Any]) ?? (materialDict?["oklchPrimary"] as? [String: Any]) {
                if let l = (okDict["l"] as? NSNumber)?.doubleValue,
                   let c = (okDict["c"] as? NSNumber)?.doubleValue,
                   let h = (okDict["h"] as? NSNumber)?.doubleValue {
                    oklchTuple = (l, c, h)
                }
                if let hex = (okDict["fallback_hex"] as? String) ?? (okDict["fallbackHex"] as? String), !hex.isEmpty {
                    fallbackHex = hex
                }
            }

            // Multi-Currency Financials Extraction (v2/v3 nested minor units + v1 major floats)
            let finDict = dict["financials"] as? [String: Any]
            let isoCurrency = normalizeCurrencyIso(
                (finDict?["currency"] as? String) ?? (dict["currency"] as? String) ?? "USD"
            )
            let minorScale: Double = isoCurrency == "JPY" ? 1.0 : 100.0

            var itemLandedMinor: Int64? = nil
            var dutyUsdMinor: Int64 = 0

            if let finDict {
                let priceMinor = (finDict["price_minor"] as? NSNumber)?.int64Value
                    ?? (finDict["priceMinor"] as? NSNumber)?.int64Value
                let shipMinor = (finDict["shipping_minor"] as? NSNumber)?.int64Value
                    ?? (finDict["shippingMinor"] as? NSNumber)?.int64Value
                    ?? 0
                dutyUsdMinor = (finDict["duty_usd_minor"] as? NSNumber)?.int64Value
                    ?? (finDict["dutyUsdMinor"] as? NSNumber)?.int64Value
                    ?? 0
                if let computed = (finDict["computed_landed_minor"] as? NSNumber)?.int64Value
                    ?? (finDict["computedLandedMinor"] as? NSNumber)?.int64Value {
                    itemLandedMinor = computed
                } else if let base = priceMinor {
                    itemLandedMinor = base + shipMinor
                }

                if status != "Watchlist" {
                    if let base = priceMinor, base > 0 {
                        spendMinorByIso[isoCurrency, default: 0] += (base + max(0, shipMinor))
                    }
                    if dutyUsdMinor > 0 {
                        spendMinorByIso["USD", default: 0] += dutyUsdMinor
                    }
                }
            } else {
                let priceMajor = (dict["price"] as? NSNumber)?.doubleValue
                let shipMajor = (dict["shippingCost"] as? NSNumber)?.doubleValue ?? 0.0
                let dutyMajor = (dict["dutyUsd"] as? NSNumber)?.doubleValue ?? 0.0
                if let p = priceMajor {
                    let baseMinor = Int64(((p + max(0, shipMajor)) * minorScale).rounded())
                    itemLandedMinor = baseMinor
                    if status != "Watchlist" && baseMinor > 0 {
                        spendMinorByIso[isoCurrency, default: 0] += baseMinor
                    }
                }
                if status != "Watchlist" && dutyMajor > 0 {
                    spendMinorByIso["USD", default: 0] += Int64((dutyMajor * 100.0).rounded())
                }
            }

            let formattedPrice = itemLandedMinor.map { formatCurrencyMinor($0, iso: isoCurrency) } ?? "—"
            let approxUsd = itemLandedMinor.map {
                (Double($0) / minorScale) * approxUsdRate(for: isoCurrency)
            } ?? 0.0

            parsedPieces.append(
                QuickLookGarmentSummary(
                    id: id,
                    name: name,
                    brand: brand.isEmpty ? "Atelier" : brand,
                    category: category,
                    sizeLabel: sizeLabel,
                    status: status,
                    colorName: colorName,
                    fabricLabel: fabricLabel,
                    oklch: oklchTuple,
                    fallbackHex: fallbackHex,
                    formattedPrice: formattedPrice,
                    wearCount: wears,
                    approxUsdSortValue: approxUsd
                )
            )
        }

        let orderedValuationParts: [String] = currencyOrder.compactMap { iso in
            guard let minor = spendMinorByIso[iso], minor > 0 else { return nil }
            return formatCurrencyMinor(minor, iso: iso)
        }
        let formattedValuation = orderedValuationParts.isEmpty ? "$0.00" : orderedValuationParts.joined(separator: " + ")

        let sortedCategories = categoryCounts
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }

        let topPieces = parsedPieces
            .sorted { lhs, rhs in
                if lhs.status != rhs.status {
                    if lhs.status == "Owned" { return true }
                    if rhs.status == "Owned" { return false }
                }
                if lhs.approxUsdSortValue != rhs.approxUsdSortValue {
                    return lhs.approxUsdSortValue > rhs.approxUsdSortValue
                }
                return lhs.wearCount > rhs.wearCount
            }
            .prefix(12)

        let exportedDateLabel: String? = exportedAtMs.map { ms in
            let date = Date(timeIntervalSince1970: TimeInterval(ms) / 1000.0)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US")
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            return formatter.string(from: date)
        }

        if housesCount == 0 {
            housesCount = Set(parsedPieces.map { $0.brand.lowercased() }).count
        }

        return QuickLookVaultSnapshot(
            fileName: fileName,
            schemaVersion: schemaVersion,
            exportedDateLabel: exportedDateLabel,
            totalPieces: parsedPieces.count,
            ownedCount: ownedCount,
            inTransitCount: inTransitCount,
            commissionedCount: commissionedCount,
            watchlistCount: watchlistCount,
            archivedCount: archivedCount,
            totalWears: totalWears,
            sizesCount: sizesCount,
            outfitsCount: outfitsCount,
            eventsCount: eventsCount,
            housesCount: housesCount,
            millsCount: millsCount,
            dossiersCount: dossiersCount,
            formattedValuation: formattedValuation,
            categoryBreakdown: sortedCategories,
            topPieces: Array(topPieces)
        )
    }

    private static func normalizeStatus(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower == "commissioned" || lower == "mto" || lower == "bespoke" {
            return "Commissioned"
        } else if lower == "intransit" || lower == "in transit" || lower == "shipping" {
            return "In Transit"
        } else if lower == "watchlist" || lower == "wishlist" {
            return "Watchlist"
        } else if lower == "archived" || lower == "retired" {
            return "Archived"
        }
        return "Owned"
    }

    private static func normalizeCategory(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "shirts", "shirt": return "Shirts"
        case "trousers", "pants", "chinos": return "Trousers"
        case "footwear", "shoes", "boots": return "Footwear"
        case "outerwear", "coats", "jackets": return "Outerwear"
        case "knitwear", "knits": return "Knitwear"
        case "tailoring", "suits", "blazers": return "Tailoring"
        case "accessories": return "Accessories"
        default: return raw.isEmpty ? "Other" : raw
        }
    }

    private static func humanizeFabric(_ raw: String) -> String {
        switch raw {
        case "PebbleGrainCalf": return "Pebble Grain Calf"
        case "BoxCalf": return "Box Calfskin"
        case "Suede": return "Reverse Calf Suede"
        case "ShellCordovan": return "Shell Cordovan"
        case "WaxedCotton": return "Waxed Cotton"
        case "WorstedWool": return "Worsted Wool"
        case "WoolFlannel": return "Wool Flannel"
        case "SelvedgeOxford": return "Selvedge Oxford"
        case "TwillChino": return "Twill / Gabardine"
        case "Linen": return "Linen"
        case "Silk": return "Woven Silk"
        case "CashmereKnit": return "Cashmere / Merino"
        case "Denim": return "Selvedge Denim"
        default: return ""
        }
    }

    private static func normalizeCurrencyIso(_ raw: String) -> String {
        let upper = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if currencyOrder.contains(upper) {
            return upper
        }
        return "USD"
    }

    private static func currencySymbol(for iso: String) -> String {
        switch iso {
        case "GBP": return "£"
        case "EUR": return "€"
        case "JPY": return "¥"
        case "CAD": return "CA$"
        case "CHF": return "CHF "
        case "AUD": return "A$"
        default: return "$"
        }
    }

    private static func approxUsdRate(for iso: String) -> Double {
        switch iso {
        case "GBP": return 1.27
        case "EUR": return 1.08
        case "JPY": return 0.0067
        case "CAD": return 0.73
        case "CHF": return 1.13
        case "AUD": return 0.65
        default: return 1.0
        }
    }

    private static func formatCurrencyMinor(_ minor: Int64, iso: String) -> String {
        let isJpy = iso == "JPY"
        let major = Double(minor) / (isJpy ? 1.0 : 100.0)
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US")
        formatter.minimumFractionDigits = isJpy ? 0 : 2
        formatter.maximumFractionDigits = isJpy ? 0 : 2
        let digits = formatter.string(from: NSNumber(value: major)) ?? String(format: isJpy ? "%.0f" : "%.2f", major)
        return "\(currencySymbol(for: iso))\(digits)"
    }

    private static func inferFallbackHex(colorName: String, category: String) -> String {
        let c = colorName.lowercased()
        if c.contains("navy") || c.contains("blue") { return "#1F3352" }
        if c.contains("charcoal") || c.contains("black") { return "#34363A" }
        if c.contains("olive") || c.contains("green") { return "#3E523F" }
        if c.contains("burgundy") || c.contains("cordovan") { return "#5E232B" }
        if c.contains("chestnut") || c.contains("tan") || c.contains("brown") { return "#5C3822" }
        if c.contains("cream") || c.contains("ecru") || c.contains("white") { return "#EAE5D9" }
        return category == "Footwear" ? "#523A28" : "#2C3E50"
    }
}

// MARK: - Editorial SwiftUI QuickLook Cover-Grid View (Honed Carrara / Pietra Grey Marble & Champagne Gold)

private struct AtelierQuickLookCoverView: View {
    let snapshot: QuickLookVaultSnapshot
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }

    private var canvasBg: Color {
        isDark
            ? Color(.displayP3, red: 0.086, green: 0.090, blue: 0.098)
            : Color(.displayP3, red: 0.961, green: 0.957, blue: 0.949)
    }

    private var cardBg: Color {
        isDark
            ? Color(.displayP3, red: 0.125, green: 0.130, blue: 0.141)
            : Color(.displayP3, red: 0.988, green: 0.986, blue: 0.980)
    }

    private var borderHairline: Color {
        isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.09)
    }

    private var goldHairline: Color {
        accentGold.opacity(isDark ? 0.36 : 0.32)
    }

    private var inkPrimary: Color {
        isDark
            ? Color(.displayP3, red: 0.933, green: 0.925, blue: 0.910)
            : Color(.displayP3, red: 0.102, green: 0.106, blue: 0.118)
    }

    private var inkSecondary: Color {
        isDark
            ? Color(.displayP3, red: 0.635, green: 0.639, blue: 0.659)
            : Color(.displayP3, red: 0.373, green: 0.380, blue: 0.404)
    }

    private var accentGold: Color {
        isDark
            ? Color(.displayP3, red: 0.831, green: 0.686, blue: 0.416)
            : Color(.displayP3, red: 0.604, green: 0.482, blue: 0.243)
    }

    private var statusVerdigris: Color {
        isDark
            ? Color(.displayP3, red: 0.420, green: 0.659, blue: 0.561)
            : Color(.displayP3, red: 0.192, green: 0.424, blue: 0.345)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Architectural Archive Masthead
            HStack(alignment: .bottom, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("WARDROBE ATELIER · ARCHIVE FOLIO")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(1.4)
                            .foregroundStyle(accentGold)

                        Text("v\(snapshot.schemaVersion)")
                            .font(.system(size: 10, weight: .regular, design: .monospaced))
                            .foregroundStyle(inkSecondary)
                    }

                    Text(snapshot.fileName)
                        .font(.system(size: 21, weight: .regular, design: .serif))
                        .foregroundStyle(inkPrimary)
                        .lineLimit(1)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 3) {
                    if let exported = snapshot.exportedDateLabel {
                        Text(exported)
                            .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                            .foregroundStyle(inkSecondary)
                    }
                    Text("\(snapshot.housesCount) houses · \(snapshot.outfitsCount) ensembles · \(snapshot.eventsCount) ledger entries")
                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(inkSecondary)
                }
            }
            .padding(.bottom, 10)
            .overlay(alignment: .bottom) {
                Rectangle().fill(goldHairline).frame(height: 0.75)
            }

            // Rule-Separated Architectural Summary Strip (zero Bento box nested cards)
            HStack(spacing: 0) {
                ledgerColumn(
                    eyebrow: "CATALOGUED FOLIOS",
                    metric: String(format: "%02d", snapshot.totalPieces),
                    subtitle: "\(snapshot.ownedCount) active · \(snapshot.watchlistCount) watchlist"
                )
                verticalRule
                ledgerColumn(
                    eyebrow: "DISPATCHES & MTO",
                    metric: String(format: "%02d", snapshot.inTransitCount + snapshot.commissionedCount),
                    subtitle: snapshot.commissionedCount > 0
                        ? "\(snapshot.inTransitCount) transit · \(snapshot.commissionedCount) commissioned"
                        : (snapshot.inTransitCount == 0 ? "All dispatches settled" : "Active courier routes")
                )
                verticalRule
                ledgerColumn(
                    eyebrow: "RECORDED ROTATION",
                    metric: "\(snapshot.totalWears)",
                    subtitle: "\(snapshot.dossiersCount) spatial dossiers · \(snapshot.millsCount) mills"
                )
                verticalRule
                ledgerColumn(
                    eyebrow: "LANDED ARCHIVE VALUE",
                    metric: snapshot.formattedValuation,
                    subtitle: "Multi-currency cost basis"
                )
            }
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(cardBg))
            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(borderHairline, lineWidth: 1))

            // Typographic Category Index
            if !snapshot.categoryBreakdown.isEmpty {
                HStack(spacing: 16) {
                    ForEach(snapshot.categoryBreakdown, id: \.0) { cat, count in
                        HStack(spacing: 5) {
                            Text(cat.uppercased())
                                .font(.system(size: 10, weight: .medium))
                                .tracking(1.1)
                                .foregroundStyle(inkPrimary)
                            Text(String(format: "%02d", count))
                                .font(.system(size: 10, weight: .regular, design: .monospaced))
                                .foregroundStyle(accentGold)
                        }
                    }
                }
            }

            // Honed Marble Gallery Plinth Grid
            ScrollView {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10)
                    ],
                    spacing: 10
                ) {
                    ForEach(Array(snapshot.topPieces.enumerated()), id: \.element.id) { idx, piece in
                        garmentCoverTile(piece, folioIndex: idx + 1)
                    }
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(canvasBg)
    }

    private var verticalRule: some View {
        Rectangle()
            .fill(borderHairline)
            .frame(width: 1, height: 42)
    }

    private func ledgerColumn(eyebrow: String, metric: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(eyebrow)
                .font(.system(size: 9.5, weight: .medium))
                .tracking(1.1)
                .foregroundStyle(inkSecondary)
            Text(metric)
                .font(.system(size: 19, weight: .regular, design: .serif).monospacedDigit())
                .foregroundStyle(inkPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.68)
            Text(subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(inkSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func garmentCoverTile(_ piece: QuickLookGarmentSummary, folioIndex: Int) -> some View {
        let swatch = resolveDisplayP3Swatch(oklch: piece.oklch, hex: piece.fallbackHex)
        let statusTint: Color = {
            switch piece.status {
            case "Owned": return statusVerdigris
            case "Commissioned", "In Transit": return accentGold
            default: return inkSecondary
            }
        }()

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 9) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(swatch)
                    .frame(width: 26, height: 32)
                    .overlay(
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.75)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(piece.brand.uppercased())
                            .font(.system(size: 9.5, weight: .medium))
                            .tracking(0.9)
                            .foregroundStyle(accentGold)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(String(format: "№ %02d", folioIndex))
                            .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                            .foregroundStyle(inkSecondary)
                    }

                    Text(piece.name)
                        .font(.system(size: 13, weight: .regular, design: .serif))
                        .foregroundStyle(inkPrimary)
                        .lineLimit(2)
                }
            }

            Text([piece.colorName, piece.fabricLabel, piece.sizeLabel].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.system(size: 10.5))
                .foregroundStyle(inkSecondary)
                .lineLimit(1)

            HStack {
                Text(piece.formattedPrice)
                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                    .foregroundStyle(inkPrimary)

                Spacer()

                Text(piece.status.uppercased())
                    .font(.system(size: 9, weight: .medium))
                    .tracking(0.8)
                    .foregroundStyle(statusTint)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(cardBg))
        .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(borderHairline, lineWidth: 1))
    }

    // MARK: - Self-Contained OKLCH / Hex -> Display-P3 Swatch Resolver

    private func resolveDisplayP3Swatch(oklch: (l: Double, c: Double, h: Double)?, hex: String) -> Color {
        if let ok = oklch {
            let L = min(max(ok.l, 0.0), 1.0)
            let C = max(ok.c, 0.0)
            let rad = ok.h * .pi / 180.0
            let a = C * cos(rad)
            let b = C * sin(rad)

            let l_ = L + 0.3963377774 * a + 0.2158037573 * b
            let m_ = L - 0.1055613458 * a - 0.0638541728 * b
            let s_ = L - 0.0894841775 * a - 1.2914855480 * b

            let lLin = l_ * l_ * l_
            let mLin = m_ * m_ * m_
            let sLin = s_ * s_ * s_

            let rSrgb = +4.0767416621 * lLin - 3.3077115913 * mLin + 0.2309699292 * sLin
            let gSrgb = -1.2684380046 * lLin + 2.6097574011 * mLin - 0.3413193965 * sLin
            let bSrgb = -0.0041960863 * lLin - 0.7034186147 * mLin + 1.7076147010 * sLin

            let rP3 = srgbGamma(0.8224621 * rSrgb + 0.1775380 * gSrgb)
            let gP3 = srgbGamma(0.0331941 * rSrgb + 0.9668058 * gSrgb)
            let bP3 = srgbGamma(0.0170827 * rSrgb + 0.0723974 * gSrgb + 0.9105199 * bSrgb)

            return Color(.displayP3, red: rP3, green: gP3, blue: bP3)
        }

        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let rgb = UInt32(cleaned, radix: 16) else {
            return Color(.displayP3, red: 0.18, green: 0.24, blue: 0.32)
        }
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        return Color(.sRGB, red: r, green: g, blue: b)
    }

    private func srgbGamma(_ linear: Double) -> Double {
        let clamped = min(max(linear, 0.0), 1.0)
        if clamped <= 0.0031308 {
            return min(max(12.92 * clamped, 0.0), 1.0)
        }
        return min(max(1.055 * pow(clamped, 1.0 / 2.4) - 0.055, 0.0), 1.0)
    }
}
