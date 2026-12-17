import SwiftUI
import AppKit
import UniformTypeIdentifiers
#if canImport(AtelierCore)
import AtelierCore
#endif
#if canImport(RiveRuntime)
import RiveRuntime
#endif

// MARK: - Blueprint Archetypes & Pattern Block Specification Models

public enum FitBlueprintArchetypeId: String, CaseIterable, Identifiable, Codable, Sendable {
    case tailoredJacket = "tailored_jacket"
    case dressShirt = "dress_shirt"
    case pleatedTrouser = "pleated_trouser"
    case weltedShoeLast = "welted_shoe_last"

    public var id: String { rawValue }

    public var shortTabTitle: String {
        switch self {
        case .tailoredJacket: return "Tailored Jacket"
        case .dressShirt: return "Dress Shirt"
        case .pleatedTrouser: return "Pleated Trouser"
        case .weltedShoeLast: return "Welted Shoe Last"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .tailoredJacket: return "briefcase"
        case .dressShirt: return "tshirt"
        case .pleatedTrouser: return "rectangle.split.2x1"
        case .weltedShoeLast: return "shoe.2"
        }
    }

    public var defaultGarmentCategory: GarmentCategory {
        switch self {
        case .tailoredJacket: return .tailoring
        case .dressShirt: return .shirts
        case .pleatedTrouser: return .trousers
        case .weltedShoeLast: return .footwear
        }
    }

    public static func infer(from category: GarmentCategory) -> FitBlueprintArchetypeId {
        switch category {
        case .tailoring, .outerwear: return .tailoredJacket
        case .shirts, .knitwear: return .dressShirt
        case .trousers: return .pleatedTrouser
        case .footwear: return .weltedShoeLast
        case .accessories, .other: return .tailoredJacket
        }
    }
}

public struct FitBlueprintDimensionSpec: Codable, Equatable, Identifiable, Sendable {
    public let key: String
    public let label: String
    public let shortCode: String
    public let riveInputName: String
    public let minMm: Float
    public let maxMm: Float
    public let defaultMm: Float
    public let stepMm: Float
    public let idealDeltaMinMm: Float
    public let idealDeltaMaxMm: Float

    public var id: String { key }
}

public struct FitBlueprintArchetypeSpec: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let categoryKey: String
    public let defaultSizeValue: String
    public let riveArtboardName: String
    public let riveStateMachineName: String
    public let dimensions: [FitBlueprintDimensionSpec]
}

public struct FitBlueprintCatalogDocument: Codable, Equatable, Sendable {
    public let schemaVersion: String
    public let engine: String
    public let archetypes: [FitBlueprintArchetypeSpec]
}

public enum FitBlueprintCatalogLoader {
    public static let sharedCatalog: FitBlueprintCatalogDocument = {
        let candidateURLs: [URL?] = [
            Bundle.main.url(forResource: "atelier_fit_blueprints", withExtension: "json", subdirectory: "Blueprints"),
            Bundle.main.url(forResource: "atelier_fit_blueprints", withExtension: "json")
        ]
        for case let url? in candidateURLs {
            if let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode(FitBlueprintCatalogDocument.self, from: data),
               !decoded.archetypes.isEmpty {
                return decoded
            }
        }
        return builtinFallbackCatalog
    }()

    public static func spec(for archetype: FitBlueprintArchetypeId) -> FitBlueprintArchetypeSpec {
        sharedCatalog.archetypes.first(where: { $0.id == archetype.rawValue })
            ?? builtinFallbackCatalog.archetypes[0]
    }

    private static let builtinFallbackCatalog = FitBlueprintCatalogDocument(
        schemaVersion: "3.0.0",
        engine: "SavilePatternDrafting",
        archetypes: [
            FitBlueprintArchetypeSpec(
                id: "tailored_jacket",
                title: "Tailored Jacket",
                subtitle: "Single-breasted structured lounge coat · Savile Row cutting block",
                categoryKey: "tailoring",
                defaultSizeValue: "40R / EU 50",
                riveArtboardName: "TailoredJacketBlueprint",
                riveStateMachineName: "JacketFitStateMachine",
                dimensions: [
                    FitBlueprintDimensionSpec(key: "chestMm", label: "Chest Circumference", shortCode: "CHEST", riveInputName: "chest_mm", minMm: 880, maxMm: 1360, defaultMm: 1080, stepMm: 5, idealDeltaMinMm: -16, idealDeltaMaxMm: 24),
                    FitBlueprintDimensionSpec(key: "shoulderMm", label: "Point-to-Point Shoulder", shortCode: "SHOULDER", riveInputName: "shoulder_mm", minMm: 400, maxMm: 545, defaultMm: 462, stepMm: 2, idealDeltaMinMm: -7, idealDeltaMaxMm: 9),
                    FitBlueprintDimensionSpec(key: "waistMm", label: "Buttoning Waist Suppression", shortCode: "WAIST", riveInputName: "waist_mm", minMm: 780, maxMm: 1260, defaultMm: 975, stepMm: 5, idealDeltaMinMm: -15, idealDeltaMaxMm: 25),
                    FitBlueprintDimensionSpec(key: "sleeveMm", label: "Crown-to-Cuff Sleeve", shortCode: "SLEEVE", riveInputName: "sleeve_mm", minMm: 560, maxMm: 710, defaultMm: 635, stepMm: 3, idealDeltaMinMm: -8, idealDeltaMaxMm: 10),
                    FitBlueprintDimensionSpec(key: "lengthMm", label: "BOC Back Length", shortCode: "LENGTH", riveInputName: "length_mm", minMm: 680, maxMm: 850, defaultMm: 762, stepMm: 3, idealDeltaMinMm: -12, idealDeltaMaxMm: 15)
                ]
            ),
            FitBlueprintArchetypeSpec(
                id: "dress_shirt",
                title: "Dress Shirt",
                subtitle: "Jermyn Street split-yoke long-sleeve shirt · Barrel cuff block",
                categoryKey: "shirts",
                defaultSizeValue: "15.5 / 34",
                riveArtboardName: "DressShirtBlueprint",
                riveStateMachineName: "ShirtFitStateMachine",
                dimensions: [
                    FitBlueprintDimensionSpec(key: "chestMm", label: "Chest Circumference", shortCode: "CHEST", riveInputName: "chest_mm", minMm: 880, maxMm: 1360, defaultMm: 1080, stepMm: 5, idealDeltaMinMm: -15, idealDeltaMaxMm: 25),
                    FitBlueprintDimensionSpec(key: "shoulderMm", label: "Split-Yoke Shoulder", shortCode: "SHOULDER", riveInputName: "shoulder_mm", minMm: 400, maxMm: 545, defaultMm: 465, stepMm: 2, idealDeltaMinMm: -8, idealDeltaMaxMm: 10),
                    FitBlueprintDimensionSpec(key: "sleeveMm", label: "Center-Back to Cuff Sleeve", shortCode: "CB SLEEVE", riveInputName: "sleeve_mm", minMm: 760, maxMm: 950, defaultMm: 865, stepMm: 3, idealDeltaMinMm: -8, idealDeltaMaxMm: 12),
                    FitBlueprintDimensionSpec(key: "lengthMm", label: "Collar-Seam to Tail Length", shortCode: "LENGTH", riveInputName: "length_mm", minMm: 700, maxMm: 870, defaultMm: 775, stepMm: 3, idealDeltaMinMm: -14, idealDeltaMaxMm: 18)
                ]
            ),
            FitBlueprintArchetypeSpec(
                id: "pleated_trouser",
                title: "Pleated Trouser",
                subtitle: "High-rise double-pleat tailored trouser · 1.75 in turn-up cuff",
                categoryKey: "trousers",
                defaultSizeValue: "34W × 31L",
                riveArtboardName: "PleatedTrouserBlueprint",
                riveStateMachineName: "TrouserFitStateMachine",
                dimensions: [
                    FitBlueprintDimensionSpec(key: "waistMm", label: "Waistband Circumference", shortCode: "WAIST", riveInputName: "waist_mm", minMm: 680, maxMm: 1160, defaultMm: 865, stepMm: 5, idealDeltaMinMm: -10, idealDeltaMaxMm: 15),
                    FitBlueprintDimensionSpec(key: "riseMm", label: "Front Rise (Crotch to Top)", shortCode: "RISE", riveInputName: "rise_mm", minMm: 230, maxMm: 360, defaultMm: 295, stepMm: 2, idealDeltaMinMm: -10, idealDeltaMaxMm: 14),
                    FitBlueprintDimensionSpec(key: "thighMm", label: "Full Thigh Circumference", shortCode: "THIGH", riveInputName: "thigh_mm", minMm: 500, maxMm: 760, defaultMm: 630, stepMm: 4, idealDeltaMinMm: -14, idealDeltaMaxMm: 22),
                    FitBlueprintDimensionSpec(key: "inseamMm", label: "Inseam (Fork to Cuff)", shortCode: "INSEAM", riveInputName: "inseam_mm", minMm: 660, maxMm: 910, defaultMm: 787, stepMm: 3, idealDeltaMinMm: -8, idealDeltaMaxMm: 12),
                    FitBlueprintDimensionSpec(key: "hemMm", label: "Flat Hem / Leg Opening", shortCode: "HEM", riveInputName: "hem_mm", minMm: 160, maxMm: 260, defaultMm: 205, stepMm: 2, idealDeltaMinMm: -8, idealDeltaMaxMm: 12)
                ]
            ),
            FitBlueprintArchetypeSpec(
                id: "welted_shoe_last",
                title: "Welted Shoe Last",
                subtitle: "Northampton Goodyear-welted orthographic plan & lateral profile",
                categoryKey: "footwear",
                defaultSizeValue: "UK 8.5 E / US 9.5 D",
                riveArtboardName: "WeltedShoeLastDualBlueprint",
                riveStateMachineName: "ShoeLastStateMachine",
                dimensions: [
                    FitBlueprintDimensionSpec(key: "footLengthMm", label: "Anatomical Foot Length", shortCode: "FOOT LEN", riveInputName: "foot_length_mm", minMm: 230, maxMm: 318, defaultMm: 273, stepMm: 1, idealDeltaMinMm: -2, idealDeltaMaxMm: 4),
                    FitBlueprintDimensionSpec(key: "ballGirthMm", label: "Forefoot / Metatarsal Ball Girth", shortCode: "BALL GIRTH", riveInputName: "ball_girth_mm", minMm: 212, maxMm: 288, defaultMm: 248, stepMm: 1, idealDeltaMinMm: -3, idealDeltaMaxMm: 5),
                    FitBlueprintDimensionSpec(key: "instepGirthMm", label: "Instep / Vamp Cone Girth", shortCode: "INSTEP", riveInputName: "instep_girth_mm", minMm: 216, maxMm: 294, defaultMm: 252, stepMm: 1, idealDeltaMinMm: -3, idealDeltaMaxMm: 5),
                    FitBlueprintDimensionSpec(key: "heelWidthMm", label: "Calcaneal Heel Seat Width", shortCode: "HEEL SEAT", riveInputName: "heel_width_mm", minMm: 54, maxMm: 82, defaultMm: 66, stepMm: 1, idealDeltaMinMm: -2, idealDeltaMaxMm: 3)
                ]
            )
        ]
    )
}

// MARK: - Retailer Size-Chart Text Parser & Zone Comparator

public enum RetailerSizeChartAnalyzer {
    public static func analyze(
        rawText: String,
        archetype: FitBlueprintArchetypeId,
        benchmarkValuesMm: [String: Float]
    ) -> [FitZoneAssessment] {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let spec = FitBlueprintCatalogLoader.spec(for: archetype)
        let parsedMm = extractDimensionsMm(from: trimmed, archetype: archetype)
        guard !parsedMm.isEmpty else { return [] }

        var assessments: [FitZoneAssessment] = []
        for dim in spec.dimensions {
            guard let candidateVal = parsedMm[dim.key] else { continue }
            let benchVal = benchmarkValuesMm[dim.key] ?? dim.defaultMm
            let delta = candidateVal - benchVal

            let verdict: FitZoneVerdict
            let note: String
            if delta < dim.idealDeltaMinMm {
                verdict = .tight
                note = String(
                    format: "Candidate %.0f mm is %.0f mm trimmer than your %.0f mm benchmark (restricted ease).",
                    candidateVal, abs(delta), benchVal
                )
            } else if delta > dim.idealDeltaMaxMm {
                verdict = .relaxedLoose
                note = String(
                    format: "Candidate %.0f mm offers +%.0f mm generous drape over your %.0f mm benchmark.",
                    candidateVal, delta, benchVal
                )
            } else {
                verdict = .tailoredIdeal
                note = String(
                    format: "Candidate %.0f mm aligns within tailored tolerance (%+.0f mm vs benchmark).",
                    candidateVal, delta
                )
            }

            assessments.append(
                FitZoneAssessment(
                    zoneName: zoneDisplayName(forDimensionKey: dim.key),
                    deltaMm: delta,
                    verdict: verdict,
                    note: note
                )
            )
        }
        return assessments
    }

    public static func zoneDisplayName(forDimensionKey key: String) -> String {
        switch key {
        case "chestMm": return "Chest"
        case "shoulderMm": return "Shoulder"
        case "waistMm": return "Waist"
        case "sleeveMm": return "Sleeve"
        case "lengthMm": return "Length"
        case "riseMm": return "Rise"
        case "thighMm": return "Thigh"
        case "inseamMm": return "Inseam"
        case "hemMm": return "Hem"
        case "footLengthMm": return "Toe Box"
        case "ballGirthMm": return "Forefoot / Ball"
        case "instepGirthMm": return "Instep / Vamp"
        case "heelWidthMm": return "Heel Cup"
        default: return key
        }
    }

    private static func extractDimensionsMm(
        from text: String,
        archetype: FitBlueprintArchetypeId
    ) -> [String: Float] {
        let lower = text
            .replacingOccurrences(of: "½", with: ".5")
            .replacingOccurrences(of: "¼", with: ".25")
            .replacingOccurrences(of: "¾", with: ".75")
            .lowercased()

        let patterns: [(key: String, regex: String, isCircumferenceOrDoubledWhenFlat: Bool)] = [
            ("chestMm", #"(?:pit[\s\-]*to[\s\-]*pit|p2p|half[\s\-]*chest|chest|bust)[^0-9\n]{0,18}([0-9]+(?:\.[0-9]+)?)\s*(mm|cm|in|inch|inches|\")?"#, true),
            ("shoulderMm", #"(?:shoulder|shoulders|yoke)[^0-9\n]{0,18}([0-9]+(?:\.[0-9]+)?)\s*(mm|cm|in|inch|inches|\")?"#, false),
            ("waistMm", #"(?:waist|waistband)[^0-9\n]{0,18}([0-9]+(?:\.[0-9]+)?)\s*(mm|cm|in|inch|inches|\")?"#, true),
            ("sleeveMm", #"(?:cb[\s\-]*sleeve|sleeve[\s\-]*length|sleeve)[^0-9\n]{0,18}([0-9]+(?:\.[0-9]+)?)\s*(mm|cm|in|inch|inches|\")?"#, false),
            ("lengthMm", #"(?:back[\s\-]*length|body[\s\-]*length|center[\s\-]*back|boc|length)[^0-9\n]{0,18}([0-9]+(?:\.[0-9]+)?)\s*(mm|cm|in|inch|inches|\")?"#, false),
            ("riseMm", #"(?:front[\s\-]*rise|rise)[^0-9\n]{0,18}([0-9]+(?:\.[0-9]+)?)\s*(mm|cm|in|inch|inches|\")?"#, false),
            ("thighMm", #"(?:thigh|upper[\s\-]*thigh)[^0-9\n]{0,18}([0-9]+(?:\.[0-9]+)?)\s*(mm|cm|in|inch|inches|\")?"#, true),
            ("inseamMm", #"(?:inseam|inside[\s\-]*leg)[^0-9\n]{0,18}([0-9]+(?:\.[0-9]+)?)\s*(mm|cm|in|inch|inches|\")?"#, false),
            ("hemMm", #"(?:leg[\s\-]*opening|hem|cuff[\s\-]*width|bottom)[^0-9\n]{0,18}([0-9]+(?:\.[0-9]+)?)\s*(mm|cm|in|inch|inches|\")?"#, false),
            ("footLengthMm", #"(?:foot[\s\-]*length|insole|outsole|mondo|jp)[^0-9\n]{0,18}([0-9]+(?:\.[0-9]+)?)\s*(mm|cm|in|inch|inches|\")?"#, false),
            ("ballGirthMm", #"(?:ball[\s\-]*girth|forefoot|ball[\s\-]*width)[^0-9\n]{0,18}([0-9]+(?:\.[0-9]+)?)\s*(mm|cm|in|inch|inches|\")?"#, false)
        ]

        let allowedKeys = Set(FitBlueprintCatalogLoader.spec(for: archetype).dimensions.map(\.key))
        var results: [String: Float] = [:]

        for entry in patterns where allowedKeys.contains(entry.key) {
            guard let regex = try? NSRegularExpression(pattern: entry.regex, options: []) else { continue }
            let nsRange = NSRange(lower.startIndex..<lower.endIndex, in: lower)
            guard let match = regex.firstMatch(in: lower, options: [], range: nsRange),
                  match.numberOfRanges >= 2,
                  let valRange = Range(match.range(at: 1), in: lower),
                  let rawNumber = Float(lower[valRange]) else {
                continue
            }

            let matchedSubstring: String = {
                if let fullRange = Range(match.range(at: 0), in: lower) {
                    return String(lower[fullRange])
                }
                return ""
            }()

            let explicitUnit: String = {
                if match.numberOfRanges >= 3,
                   match.range(at: 2).location != NSNotFound,
                   let uRange = Range(match.range(at: 2), in: lower) {
                    return String(lower[uRange])
                }
                if lower.contains("cm") && !lower.contains("in") { return "cm" }
                if lower.contains("mm") && !lower.contains("cm") { return "mm" }
                return ""
            }()

            var mm = convertToMillimeters(rawValue: rawNumber, unitToken: explicitUnit, key: entry.key)

            let explicitlyHalf = matchedSubstring.contains("pit") || matchedSubstring.contains("p2p") || matchedSubstring.contains("half")
            if entry.isCircumferenceOrDoubledWhenFlat {
                if entry.key == "chestMm" && (explicitlyHalf || mm < 720) {
                    mm *= 2.0
                } else if entry.key == "waistMm" && (explicitlyHalf || mm < 580) {
                    mm *= 2.0
                } else if entry.key == "thighMm" && (explicitlyHalf || mm < 420) {
                    mm *= 2.0
                }
            } else if entry.key == "hemMm" && mm > 310 {
                mm *= 0.5
            }

            if archetype == .dressShirt && entry.key == "sleeveMm" && mm < 725 {
                mm += 225.0
            }

            results[entry.key] = mm
        }

        return results
    }

    private static func convertToMillimeters(rawValue: Float, unitToken: String, key: String) -> Float {
        switch unitToken {
        case "mm":
            return rawValue
        case "cm":
            return rawValue * 10.0
        case "in", "inch", "inches", "\"":
            return rawValue * 25.4
        default:
            if rawValue >= 180 {
                return rawValue
            }
            if key == "hemMm" {
                return rawValue <= 13.0 ? rawValue * 25.4 : rawValue * 10.0
            }
            if key == "riseMm" {
                return rawValue <= 18.0 ? rawValue * 25.4 : rawValue * 10.0
            }
            if key == "shoulderMm" {
                return rawValue <= 25.0 ? rawValue * 25.4 : rawValue * 10.0
            }
            if rawValue <= 48.0 {
                return rawValue * 25.4
            }
            return rawValue * 10.0
        }
    }
}

// MARK: - Savile Row & Northampton Fit & Tailor Studio View

public struct AnatomicalSizingStudioView: View {
    @ObservedObject public var store: AtelierStore
    @Environment(\.atelierPalette) private var palette

    @State private var selectedArchetype: FitBlueprintArchetypeId = .tailoredJacket
    @State private var activeProfileId: String? = nil
    @State private var displayInches: Bool = false

    // Tailor's Block Dimensions (millimeters)
    @State private var dimensionValuesMm: [String: Float] = [:]
    @State private var profileLabelDraft: String = "Savile Lounge Coat"
    @State private var profileValueDraft: String = "40R / EU 50"
    @State private var profileNoteDraft: String = ""

    // Fiducial Flat-Lay Calibration State
    @State private var fiducialStandard: FiducialCalibrationStandard = .isoId1Card
    @State private var isFlatLayImporterPresented: Bool = false
    @State private var isFlatLayDropTargeted: Bool = false
    @State private var isMeasuringFlatLay: Bool = false
    @State private var lastFlatLayResult: FlatLayMeasurementResult? = nil
    @State private var flatLayErrorText: String? = nil

    // 36+ Heritage Footwear Last Comparator State
    @State private var benchmarkLastId: String = "alden-barrie"
    @State private var benchmarkShoeSizeLabel: String = "US 9 D"
    @State private var targetLastId: String = "cj-325"
    @State private var selectedMakerFilter: String? = nil
    @State private var includeFootScanInPrediction: Bool = true
    @State private var isCustomLastSheetPresented: Bool = false

    // Retailer Size-Chart Paste & Comparison State
    @State private var retailerChartRawText: String = ""

    public init(store: AtelierStore) {
        self.store = store
    }

    private var activeArchetypeSpec: FitBlueprintArchetypeSpec {
        FitBlueprintCatalogLoader.spec(for: selectedArchetype)
    }

    private var availableHeritageLasts: [LastGeometrySpec] {
        let fetched = store.listHeritageLasts()
        if !fetched.isEmpty {
            return fetched
        }
        return Self.fallbackHeritageLasts
    }

    private var groupedLastsByMaker: [(maker: String, lasts: [LastGeometrySpec])] {
        let grouped = Dictionary(grouping: availableHeritageLasts, by: \.maker)
        return grouped.keys
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .map { makerName in
                let sortedLasts = (grouped[makerName] ?? []).sorted {
                    $0.lastName.localizedCaseInsensitiveCompare($1.lastName) == .orderedAscending
                }
                return (maker: makerName, lasts: sortedLasts)
            }
    }

    private var activeBenchmarkLastSpec: LastGeometrySpec? {
        availableHeritageLasts.first(where: { $0.lastId == benchmarkLastId }) ?? availableHeritageLasts.first
    }

    private var activeTargetLastSpec: LastGeometrySpec? {
        availableHeritageLasts.first(where: { $0.lastId == targetLastId }) ?? availableHeritageLasts.first
    }

    private var liveLastPrediction: LastFitPrediction? {
        let footLen = includeFootScanInPrediction ? dimensionValuesMm["footLengthMm"] : nil
        let ballGirth = includeFootScanInPrediction ? dimensionValuesMm["ballGirthMm"] : nil
        if let enginePred = store.predictHeritageLastFit(
            benchmarkLastId: benchmarkLastId,
            benchmarkSizeLabel: benchmarkShoeSizeLabel,
            targetLastId: targetLastId,
            footLengthMm: footLen,
            ballGirthMm: ballGirth
        ) {
            return enginePred
        }
        guard let targetSpec = activeTargetLastSpec else { return nil }
        return Self.fallbackLastPrediction(
            benchmarkLastId: benchmarkLastId,
            benchmarkSizeLabel: benchmarkShoeSizeLabel,
            targetSpec: targetSpec
        )
    }

    private var activeBlueprintZoneAssessments: [FitZoneAssessment] {
        if selectedArchetype == .weltedShoeLast {
            return liveLastPrediction?.zones ?? []
        }
        return RetailerSizeChartAnalyzer.analyze(
            rawText: retailerChartRawText,
            archetype: selectedArchetype,
            benchmarkValuesMm: dimensionValuesMm
        )
    }

    private struct CaliperScaleRowModel: Identifiable {
        let id: String
        let label: String
        let deltaMm: Float
        let verdict: FitZoneVerdict
        let note: String
        let idealMinMm: Float
        let idealMaxMm: Float
    }

    private func resolvedCaliperScales(from prediction: LastFitPrediction) -> [CaliperScaleRowModel] {
        let canonicalSpecs: [(label: String, aliases: [String], idealMin: Float, idealMax: Float)] = [
            ("Toe Box", ["Toe Box", "Toe"], -1.2, 2.4),
            ("Ball Width", ["Forefoot / Ball", "Ball Width", "Ball"], -1.2, 2.5),
            ("Instep", ["Instep / Vamp", "Instep"], -1.1, 2.2),
            ("Heel Cup", ["Heel Cup", "Heel"], -1.1, 1.8)
        ]

        return canonicalSpecs.enumerated().map { index, spec in
            let matched = prediction.zones.first { zone in
                spec.aliases.contains { zone.zoneName.caseInsensitiveCompare($0) == .orderedSame }
            } ?? (index < prediction.zones.count ? prediction.zones[index] : nil)

            return CaliperScaleRowModel(
                id: spec.label,
                label: spec.label,
                deltaMm: matched?.deltaMm ?? 0.0,
                verdict: matched?.verdict ?? .tailoredIdeal,
                note: matched?.note ?? "Calibrated cordwainer tolerance.",
                idealMinMm: spec.idealMin,
                idealMaxMm: spec.idealMax
            )
        }
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                studioMastheadHeader
                anatomicalTailoringLedgerPlinth
                patternDraftingAndTapePlinth
                heritageLastComparatorPlinth
                garmentSizeChartComparatorPlinth
                fiducialFlatLayCalibrationPlinth
            }
            .padding(.top, 76)
            .padding(.horizontal, 28)
            .padding(.bottom, 44)
        }
        .onAppear {
            initializeInitialBlueprintState()
        }
        .sheet(isPresented: $isCustomLastSheetPresented) {
            CustomHeritageLastEditorSheet(store: store) { savedSpec in
                targetLastId = savedSpec.lastId
                selectedMakerFilter = savedSpec.maker
            }
            .environment(\.atelierPalette, palette)
        }
        .fileImporter(
            isPresented: $isFlatLayImporterPresented,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { @MainActor in
                    await runFlatLayFiducialMeasurement(from: url)
                }
            }
        }
    }

    // MARK: - 1. Savile Row & Northampton Masthead

    private var studioMastheadHeader: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .lastTextBaseline, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("SAVILE ROW & NORTHAMPTON · FIT & TAILOR")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.8)
                        .foregroundStyle(palette.accentGold)

                    Text("Anatomical & Last Ledger")
                        .font(AtelierTypography.folioDisplayTitle)
                        .foregroundStyle(palette.inkPrimary)
                }

                Spacer()

                HStack(spacing: 10) {
                    // Metric / Imperial Scale Switch
                    Button {
                        displayInches.toggle()
                        AtelierHaptics.drawerTransition()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "ruler")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.accentGold)
                            Text(displayInches ? "IMPERIAL (IN)" : "METRIC (MM)")
                                .font(AtelierTypography.folioIndex)
                                .tracking(0.8)
                                .foregroundStyle(palette.inkPrimary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceElevated))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderStrong, lineWidth: 0.85))
                    }
                    .buttonStyle(.plain)

                    // Pop-Out Tailor's Quick-Card (`NSPanel`)
                    Button {
                        TearOffPanelController.shared.toggleSizingQuickCard(store: store)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "pip.exit")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.accentGold)
                            Text("Tailor Quick-Card")
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(palette.inkPrimary)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceElevated))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.accentGold.opacity(0.55), lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                    .help("Float always-on-top Tailor's Sizing Quick-Card beside your browser")
                }
            }

            // Crisp Typographic Baseline Archetype Toggle
            VStack(spacing: 0) {
                HStack(spacing: 26) {
                    ForEach(Array(FitBlueprintArchetypeId.allCases.enumerated()), id: \.element.id) { index, arch in
                        let isSelected = selectedArchetype == arch
                        Button {
                            switchToArchetype(arch)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 7) {
                                    Text(String(format: "0%d", index + 1))
                                        .font(AtelierTypography.folioIndex)
                                        .foregroundStyle(isSelected ? palette.accentGold : palette.inkTertiary)

                                    Text(arch.shortTabTitle)
                                        .font(AtelierTypography.serif(size: 15.5, weight: isSelected ? .medium : .regular))
                                        .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                                }

                                Rectangle()
                                    .fill(isSelected ? palette.accentGold : Color.clear)
                                    .frame(height: 1.5)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()
                }

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 0.75)
            }
        }
    }

    // MARK: - 2. Rule-Separated Anatomical & Tailoring Profile (`store.sizes`) Ledger

    private var anatomicalTailoringLedgerPlinth: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Plinth Header
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("ANATOMICAL & TAILORING PROFILES")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.5)
                        .foregroundStyle(palette.accentGold)

                    Text("Recorded body & garment benchmarks across tailoring, shirting, trousers, and footwear.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }

                Spacer()

                Text("\(store.sizes.count) RECORDED")
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkTertiary)

                Button {
                    startNewBlueprintProfile(for: selectedArchetype)
                    AtelierHaptics.drawerTransition()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("New \(selectedArchetype.shortTabTitle) Block")
                            .font(AtelierTypography.captionMedium)
                    }
                    .foregroundStyle(activeProfileId == nil ? palette.canvas : palette.inkPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6.5)
                    .background(
                        RoundedRectangle(cornerRadius: 3)
                            .fill(activeProfileId == nil ? palette.inkPrimary : palette.surfaceInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3)
                            .strokeBorder(activeProfileId == nil ? palette.inkPrimary : palette.borderStrong, lineWidth: 0.85)
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            if store.sizes.isEmpty {
                HStack(spacing: 12) {
                    Text("No tailoring profiles recorded yet. Adjust the cutting block below and save your first benchmark.")
                        .font(AtelierTypography.serifItalic(size: 14.5))
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 18)
            } else {
                // Column Headers
                HStack(spacing: 0) {
                    Text("FOLIO")
                        .frame(width: 58, alignment: .leading)
                    verticalRule(height: 14)
                    Text("PROFILE & CATEGORY")
                        .padding(.leading, 12)
                        .frame(width: 220, alignment: .leading)
                    verticalRule(height: 14)
                    Text("STAMPED SIZE")
                        .padding(.leading, 12)
                        .frame(width: 165, alignment: .leading)
                    verticalRule(height: 14)
                    Text("KEY MEASUREMENTS")
                        .padding(.leading, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    verticalRule(height: 14)
                    Text("TAILOR NOTES")
                        .padding(.leading, 12)
                        .frame(width: 210, alignment: .leading)
                    verticalRule(height: 14)
                    Text("ACTIONS")
                        .frame(width: 96, alignment: .trailing)
                }
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(1.1)
                .foregroundStyle(palette.inkTertiary)
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .background(palette.surfaceInset.opacity(0.65))

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 0.75)

                ForEach(Array(store.sizes.enumerated()), id: \.element.id) { index, profile in
                    let isSelected = activeProfileId == profile.id
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            Text(String(format: "№ %02d", index + 1))
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(isSelected ? palette.accentGold : palette.inkTertiary)
                                .frame(width: 58, alignment: .leading)

                            verticalRule(height: 28)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(profile.label)
                                    .font(AtelierTypography.cardTitle)
                                    .foregroundStyle(palette.inkPrimary)
                                    .lineLimit(1)
                                Text(profile.category.displayLabel.uppercased())
                                    .font(AtelierTypography.architecturalEyebrow)
                                    .tracking(0.9)
                                    .foregroundStyle(palette.inkTertiary)
                            }
                            .padding(.leading, 12)
                            .frame(width: 220, alignment: .leading)

                            verticalRule(height: 28)

                            Text(profile.value)
                                .font(AtelierTypography.ledgerNumber)
                                .foregroundStyle(palette.inkPrimary)
                                .lineLimit(1)
                                .padding(.leading, 12)
                                .frame(width: 165, alignment: .leading)

                            verticalRule(height: 28)

                            Text(formattedProfileDimensionsSummary(profile))
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(palette.inkSecondary)
                                .lineLimit(1)
                                .padding(.leading, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            verticalRule(height: 28)

                            Text(profile.note.isEmpty ? "—" : profile.note)
                                .font(AtelierTypography.caption)
                                .foregroundStyle(palette.inkSecondary)
                                .lineLimit(1)
                                .padding(.leading, 12)
                                .frame(width: 210, alignment: .leading)

                            verticalRule(height: 28)

                            HStack(spacing: 8) {
                                Button {
                                    loadSizingProfile(profile)
                                    AtelierHaptics.drawerTransition()
                                } label: {
                                    Text(isSelected ? "Editing" : "Edit")
                                        .font(AtelierTypography.architecturalEyebrow)
                                        .tracking(0.8)
                                        .foregroundStyle(isSelected ? palette.accentGold : palette.inkPrimary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(
                                            RoundedRectangle(cornerRadius: 2.5)
                                                .fill(isSelected ? palette.accentGold.opacity(0.14) : palette.surfaceInset)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 2.5)
                                                .strokeBorder(isSelected ? palette.accentGold.opacity(0.6) : palette.borderHairline, lineWidth: 0.75)
                                        )
                                }
                                .buttonStyle(.plain)

                                Button {
                                    let deletingActive = (activeProfileId == profile.id)
                                    store.deleteSizingProfile(id: profile.id)
                                    if deletingActive {
                                        startNewBlueprintProfile(for: selectedArchetype)
                                    }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.dangerCrimson.opacity(0.85))
                                        .frame(width: 24, height: 24)
                                }
                                .buttonStyle(.plain)
                                .help("Remove sizing profile")
                            }
                            .frame(width: 96, alignment: .trailing)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(isSelected ? palette.accentGold.opacity(palette.isDark ? 0.08 : 0.05) : Color.clear)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            loadSizingProfile(profile)
                            AtelierHaptics.drawerTransition()
                        }

                        if index < store.sizes.count - 1 {
                            Rectangle()
                                .fill(palette.borderHairline)
                                .frame(height: 0.75)
                        }
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .atelierCard(cornerRadius: 4)
    }

    private func formattedProfileDimensionsSummary(_ profile: SizingProfile) -> String {
        func fmt(_ label: String, _ val: Float?) -> String? {
            guard let mm = val else { return nil }
            if displayInches {
                return String(format: "%@ %.1f\"", label, mm / 25.4)
            }
            return String(format: "%@ %.0f mm", label, mm)
        }
        let parts = [
            fmt("Chest", profile.chestMm),
            fmt("Shld", profile.shoulderMm),
            fmt("Slv", profile.sleeveMm),
            fmt("Waist", profile.waistMm),
            fmt("Rise", profile.riseMm),
            fmt("Inseam", profile.inseamMm),
            fmt("Foot", profile.footLengthMm),
            fmt("Ball", profile.ballGirthMm)
        ].compactMap { $0 }

        return parts.isEmpty ? "Standard block defaults" : parts.prefix(4).joined(separator: " · ")
    }

    // MARK: - 3. Unified Split Plinth: Honed Stone & Gold Blueprint + Tailor's Tape Controls

    private var patternDraftingAndTapePlinth: some View {
        let spec = activeArchetypeSpec

        return HStack(alignment: .top, spacing: 0) {
            // Left Column: Honed Stone & Brushed Champagne Gold Blueprint Platen
            VStack(alignment: .leading, spacing: 0) {
                HonedStoneBlueprintPlatenView(
                    archetype: selectedArchetype,
                    spec: spec,
                    dimensionsMm: dimensionValuesMm,
                    displayInches: displayInches,
                    targetLastSpec: activeTargetLastSpec,
                    zoneAssessments: activeBlueprintZoneAssessments
                )
                .frame(minHeight: 468)

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 0.75)

                fitToleranceLegendStrip
            }
            .frame(maxWidth: .infinity)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: 0.75)

            // Right Column: Inline Tailor's Block Editor
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(activeProfileId == nil ? "NEW CUTTING BLOCK" : "ACTIVE CUTTING BLOCK")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.4)
                            .foregroundStyle(palette.accentGold)

                        Text(spec.title)
                            .font(AtelierTypography.monographTitle)
                            .foregroundStyle(palette.inkPrimary)
                    }

                    Spacer()

                    if activeProfileId != nil {
                        Text("RECORDED")
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.statusVerdigris)
                    }
                }

                Text(spec.subtitle)
                    .font(AtelierTypography.serifItalic(size: 13.5))
                    .foregroundStyle(palette.inkSecondary)

                VStack(spacing: 9) {
                    architecturalTextField(
                        title: "PROFILE LABEL",
                        text: $profileLabelDraft,
                        placeholder: "e.g. Savile Lounge Coat"
                    )
                    architecturalTextField(
                        title: "STAMPED SIZE / FITTING",
                        text: $profileValueDraft,
                        placeholder: spec.defaultSizeValue
                    )
                }

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 0.75)

                Text("TAILOR'S-TAPE DIMENSIONS")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.4)
                    .foregroundStyle(palette.inkSecondary)

                VStack(spacing: 12) {
                    ForEach(spec.dimensions) { dim in
                        dimensionControlRow(for: dim)
                    }
                }

                architecturalTextField(
                    title: "ALTERATION & BENCH NOTES",
                    text: $profileNoteDraft,
                    placeholder: "e.g. 1.75 in turn-up cuff, high armscye"
                )

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 0.75)

                HStack(spacing: 8) {
                    if let existingId = activeProfileId {
                        Button {
                            store.deleteSizingProfile(id: existingId)
                            startNewBlueprintProfile(for: selectedArchetype)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.dangerCrimson)
                                .frame(width: 32, height: 32)
                                .background(RoundedRectangle(cornerRadius: 3).fill(palette.dangerCrimson.opacity(0.08)))
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.dangerCrimson.opacity(0.32), lineWidth: 0.75))
                        }
                        .buttonStyle(.plain)
                        .help("Delete this tailoring profile")
                    }

                    Button {
                        resetActiveArchetypeDefaults()
                    } label: {
                        Text("Reset Defaults")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7.5)
                            .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        persistCurrentSizingProfile()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10.5, weight: .bold))
                            Text(activeProfileId == nil ? "Save Profile" : "Update Profile")
                                .font(AtelierTypography.bodyMedium)
                        }
                        .foregroundStyle(palette.canvas)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7.5)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.inkPrimary))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(18)
            .frame(width: 368)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .atelierCard(cornerRadius: 4, isHighlighted: activeProfileId != nil)
        .overlay {
            AtelierGoldRegistrationCorners(length: 9, lineWidth: 1.0, inset: 5, opacity: 0.75)
        }
    }

    private var fitToleranceLegendStrip: some View {
        HStack(spacing: 18) {
            zoneLegendDot(
                label: "Tight / Restricted Ease",
                color: FitZonePalette.color(for: .tight, palette: palette)
            )
            zoneLegendDot(
                label: "Tailored Tolerance",
                color: FitZonePalette.color(for: .tailoredIdeal, palette: palette)
            )
            zoneLegendDot(
                label: "Generous Drape",
                color: FitZonePalette.color(for: .relaxedLoose, palette: palette)
            )
            Spacer()
            Text(displayInches ? "CALIBRATED SCALE · INCHES" : "CALIBRATED SCALE · MILLIMETERS")
                .font(AtelierTypography.folioIndex)
                .foregroundStyle(palette.inkTertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(palette.surfaceElevated)
    }

    private func zoneLegendDot(label: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Text("◆")
                .font(.system(size: 8))
                .foregroundStyle(color)
            Text(label)
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)
        }
    }

    private func dimensionControlRow(for dim: FitBlueprintDimensionSpec) -> some View {
        let currentMm = dimensionValuesMm[dim.key] ?? dim.defaultMm
        let sliderBinding = Binding<Double>(
            get: { Double(dimensionValuesMm[dim.key] ?? dim.defaultMm) },
            set: { newVal in
                let clamped = min(max(Float(newVal), dim.minMm), dim.maxMm)
                dimensionValuesMm[dim.key] = clamped
            }
        )

        let numericBinding = Binding<String>(
            get: {
                let mm = dimensionValuesMm[dim.key] ?? dim.defaultMm
                if displayInches {
                    return String(format: "%.2f", mm / 25.4)
                }
                return String(format: "%.0f", mm)
            },
            set: { typed in
                guard let parsed = Float(typed.trimmingCharacters(in: .whitespaces)) else { return }
                let mmVal = displayInches ? (parsed * 25.4) : parsed
                dimensionValuesMm[dim.key] = min(max(mmVal, dim.minMm), dim.maxMm)
            }
        )

        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(dim.label)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)

                Spacer()

                HStack(spacing: 4) {
                    TextField("", text: numericBinding)
                        .textFieldStyle(.plain)
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkPrimary)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 54)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))

                    Text(displayInches ? "in" : "mm")
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkTertiary)
                }
            }

            HStack(spacing: 8) {
                Slider(
                    value: sliderBinding,
                    in: Double(dim.minMm)...Double(dim.maxMm)
                )
                .tint(palette.accentGold)

                Text(displayInches ? String(format: "%.0f mm", currentMm) : String(format: "%.1f in", currentMm / 25.4))
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkTertiary)
                    .frame(width: 52, alignment: .trailing)
            }
        }
    }

    private func architecturalTextField(title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(1.1)
                .foregroundStyle(palette.inkTertiary)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(AtelierTypography.body)
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.8))
        }
    }

    // MARK: - 4. 36+ Heritage Footwear Last Comparator & Vernier Caliper Tolerance Scales

    private var heritageLastComparatorPlinth: some View {
        let lasts = availableHeritageLasts
        let makerGroups = groupedLastsByMaker
        let prediction = liveLastPrediction

        return VStack(alignment: .leading, spacing: 0) {
            // Section Masthead
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("NORTHAMPTON, MALLORCA & NEW ENGLAND · \(lasts.count) CORDWAINER LASTS")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.6)
                        .foregroundStyle(palette.accentGold)

                    Text("Heritage Footwear Last Comparator")
                        .font(AtelierTypography.monographTitle)
                        .foregroundStyle(palette.inkPrimary)
                }

                Spacer()

                Toggle("Fuse Recorded Foot Dimensions", isOn: $includeFootScanInPrediction)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)

                Button {
                    isCustomLastSheetPresented = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(palette.accentGold)
                        Text("+ Add Custom Last")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.accentGold.opacity(0.55), lineWidth: 0.85))
                }
                .buttonStyle(.plain)
            }
            .padding(18)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            // Benchmark -> Target Selector Strip
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("BENCHMARK CORDWAINER LAST")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.1)
                        .foregroundStyle(palette.inkTertiary)

                    Picker("Benchmark Last", selection: $benchmarkLastId) {
                        ForEach(makerGroups, id: \.maker) { group in
                            Section(header: Text(group.maker)) {
                                ForEach(group.lasts, id: \.lastId) { spec in
                                    Text("\(spec.maker) · \(spec.lastName) (\(spec.toeShape))")
                                        .tag(spec.lastId)
                                }
                            }
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(width: 0.75)

                VStack(alignment: .leading, spacing: 5) {
                    Text("YOUR STAMPED SIZE")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.1)
                        .foregroundStyle(palette.inkTertiary)

                    TextField("US 9 D or UK 8.5 E", text: $benchmarkShoeSizeLabel)
                        .textFieldStyle(.plain)
                        .font(AtelierTypography.ledgerNumber)
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.8))
                }
                .padding(16)
                .frame(width: 195, alignment: .leading)

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(width: 0.75)

                VStack(alignment: .leading, spacing: 5) {
                    Text("TARGET HOUSE & LAST")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.1)
                        .foregroundStyle(palette.accentGold)

                    Picker("Target Last", selection: $targetLastId) {
                        ForEach(makerGroups, id: \.maker) { group in
                            Section(header: Text(group.maker)) {
                                ForEach(group.lasts, id: \.lastId) { spec in
                                    Text("\(spec.maker) · \(spec.lastName) (\(spec.toeShape))")
                                        .tag(spec.lastId)
                                }
                            }
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(palette.surfaceInset.opacity(0.45))

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            // Translation Monograph + Precision Vernier Caliper Tolerance Scales
            if let pred = prediction {
                let targetSpec = activeTargetLastSpec
                let benchSpec = activeBenchmarkLastSpec
                let scales = resolvedCaliperScales(from: pred)

                HStack(alignment: .top, spacing: 0) {
                    // Left Column: Recommended Size Translation in Newsreader Serif
                    VStack(alignment: .leading, spacing: 14) {
                        Text("RECOMMENDED SIZE TRANSLATION")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.4)
                            .foregroundStyle(palette.accentGold)

                        Text(pred.recommendedSizeLabel)
                            .font(AtelierTypography.serif(size: 36, weight: .regular, relativeTo: .largeTitle))
                            .foregroundStyle(palette.inkPrimary)

                        if let targetSpec {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(targetSpec.maker) · \(targetSpec.lastName) Last")
                                    .font(AtelierTypography.cardTitle)
                                    .foregroundStyle(palette.inkPrimary)
                                Text(targetSpec.toeShape)
                                    .font(AtelierTypography.serifItalic(size: 14))
                                    .foregroundStyle(palette.inkSecondary)
                            }
                        }

                        Rectangle()
                            .fill(palette.goldHairline)
                            .frame(height: 0.75)

                        VStack(alignment: .leading, spacing: 5) {
                            if let benchSpec {
                                HStack {
                                    Text("BENCHMARK")
                                        .font(AtelierTypography.architecturalEyebrow)
                                        .tracking(1.0)
                                        .foregroundStyle(palette.inkTertiary)
                                    Spacer()
                                    Text("\(benchSpec.maker) \(benchSpec.lastName) · \(benchmarkShoeSizeLabel)")
                                        .font(AtelierTypography.folioIndex)
                                        .foregroundStyle(palette.inkSecondary)
                                }
                            }

                            HStack {
                                Text("CONFIDENCE")
                                    .font(AtelierTypography.architecturalEyebrow)
                                    .tracking(1.0)
                                    .foregroundStyle(palette.inkTertiary)
                                Spacer()
                                Text(String(format: "%.0f%% CALIBRATED", pred.confidenceScore * 100.0))
                                    .font(AtelierTypography.folioIndex)
                                    .foregroundStyle(palette.statusVerdigris)
                            }

                            if let targetSpec {
                                HStack {
                                    Text("TOE ALLOWANCE")
                                        .font(AtelierTypography.architecturalEyebrow)
                                        .tracking(1.0)
                                        .foregroundStyle(palette.inkTertiary)
                                    Spacer()
                                    Text(String(format: "%.1f mm", targetSpec.toeBoxAllowanceMm))
                                        .font(AtelierTypography.folioIndex)
                                        .foregroundStyle(palette.inkSecondary)
                                }
                            }
                        }

                        Button {
                            if selectedArchetype != .weltedShoeLast {
                                switchToArchetype(.weltedShoeLast)
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "viewfinder")
                                    .font(.system(size: 10.5))
                                Text("Inspect Last on Orthographic Platen")
                                    .font(AtelierTypography.captionMedium)
                            }
                            .foregroundStyle(palette.accentGold)
                            .padding(.top, 4)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(20)
                    .frame(width: 292, alignment: .leading)

                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(width: 0.75)

                    // Right Column: 4 Precision Vernier Caliper Tolerance Scales
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text("VERNIER CALIPER TOLERANCE SCALES")
                                .font(AtelierTypography.architecturalEyebrow)
                                .tracking(1.4)
                                .foregroundStyle(palette.inkSecondary)
                            Spacer()
                            Text("−5.0 mm   ·   0.0 BENCHMARK   ·   +5.0 mm")
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(palette.inkTertiary)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 11)
                        .background(palette.surfaceInset.opacity(0.35))

                        Rectangle()
                            .fill(palette.borderHairline)
                            .frame(height: 0.75)

                        ForEach(Array(scales.enumerated()), id: \.element.id) { idx, scale in
                            vernierCaliperScaleRow(scale: scale)
                            if idx < scales.count - 1 {
                                Rectangle()
                                    .fill(palette.borderHairline)
                                    .frame(height: 0.75)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 0.75)
            }

            // Directory of All 36+ Heritage Lasts Grouped by Maker
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("CORDWAINER DIRECTORY BY HOUSE")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.4)
                        .foregroundStyle(palette.inkSecondary)

                    Spacer()

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            makerFilterTabButton(maker: nil, title: "All Houses (\(makerGroups.count))")
                            ForEach(makerGroups, id: \.maker) { group in
                                makerFilterTabButton(maker: group.maker, title: "\(group.maker) (\(group.lasts.count))")
                            }
                        }
                    }
                }

                let displayedGroups = makerGroups.filter { selectedMakerFilter == nil || $0.maker == selectedMakerFilter }

                VStack(spacing: 0) {
                    ForEach(Array(displayedGroups.enumerated()), id: \.element.maker) { gIdx, group in
                        HStack(alignment: .top, spacing: 14) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.maker)
                                    .font(AtelierTypography.cardTitle)
                                    .foregroundStyle(palette.inkPrimary)
                                Text("\(group.lasts.count) \(group.lasts.count == 1 ? "last" : "lasts")")
                                    .font(AtelierTypography.folioIndex)
                                    .foregroundStyle(palette.inkTertiary)
                            }
                            .frame(width: 168, alignment: .leading)
                            .padding(.top, 4)

                            Rectangle()
                                .fill(palette.borderHairline)
                                .frame(width: 0.75)

                            FlowingLastTagsGrid(
                                lasts: group.lasts,
                                targetLastId: targetLastId,
                                benchmarkLastId: benchmarkLastId,
                                palette: palette
                            ) { chosen in
                                targetLastId = chosen.lastId
                                AtelierHaptics.drawerTransition()
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 10)

                        if gIdx < displayedGroups.count - 1 {
                            Rectangle()
                                .fill(palette.borderHairline)
                                .frame(height: 0.75)
                        }
                    }
                }
            }
            .padding(18)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .atelierCard(cornerRadius: 4)
        .overlay {
            AtelierGoldRegistrationCorners(length: 9, lineWidth: 1.0, inset: 5, opacity: 0.72)
        }
    }

    private func makerFilterTabButton(maker: String?, title: String) -> some View {
        let isSelected = selectedMakerFilter == maker
        return Button {
            selectedMakerFilter = maker
        } label: {
            Text(title)
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(isSelected ? palette.accentGold : palette.inkSecondary)
                .padding(.bottom, 2)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(isSelected ? palette.accentGold : Color.clear)
                        .frame(height: 1.2)
                }
        }
        .buttonStyle(.plain)
    }

    private func vernierCaliperScaleRow(scale: CaliperScaleRowModel) -> some View {
        let verdictTint = FitZonePalette.color(for: scale.verdict, palette: palette)
        let verdictText = FitZonePalette.label(for: scale.verdict).uppercased()
        let spanMm: Float = 5.0 // -5.0 mm ... +5.0 mm Vernier caliper window
        let clampedDelta = min(max(scale.deltaMm, -spanMm), spanMm)
        let normalizedPos = CGFloat((clampedDelta + spanMm) / (spanMm * 2.0)) // 0.0 ... 1.0
        let idealStartNorm = CGFloat((min(max(scale.idealMinMm, -spanMm), spanMm) + spanMm) / (spanMm * 2.0))
        let idealEndNorm = CGFloat((min(max(scale.idealMaxMm, -spanMm), spanMm) + spanMm) / (spanMm * 2.0))

        return HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(scale.label)
                    .font(AtelierTypography.cardTitle)
                    .foregroundStyle(palette.inkPrimary)
                Text(scale.note)
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(1)
            }
            .frame(width: 215, alignment: .leading)

            // Precision Vernier Caliper Ruler Track with Brushed-Gold Diamond (`◆`)
            GeometryReader { geo in
                let width = max(40, geo.size.width)
                let centerY = geo.size.height * 0.5
                let diamondX = width * normalizedPos
                let idealX = width * idealStartNorm
                let idealW = max(4, width * (idealEndNorm - idealStartNorm))

                ZStack(alignment: .leading) {
                    // Calibrated Tolerance Band + Millimeter Vernier Graduations
                    Canvas { ctx, size in
                        let midY = size.height * 0.5

                        // Tailored tolerance band
                        let bandRect = CGRect(x: idealX, y: midY - 6, width: idealW, height: 12)
                        ctx.fill(Path(bandRect), with: .color(palette.accentGold.opacity(palette.isDark ? 0.13 : 0.10)))
                        ctx.stroke(Path(bandRect), with: .color(palette.goldHairline), lineWidth: 0.6)

                        // Baseline caliper axis
                        var axis = Path()
                        axis.move(to: CGPoint(x: 0, y: midY))
                        axis.addLine(to: CGPoint(x: size.width, y: midY))
                        ctx.stroke(axis, with: .color(palette.borderStrong), lineWidth: 0.85)

                        // Vernier ticks every 0.5 mm (-5.0 to +5.0 -> 20 intervals)
                        let totalSteps = 20
                        for step in 0...totalSteps {
                            let frac = CGFloat(step) / CGFloat(totalSteps)
                            let x = size.width * frac
                            let isZero = (step == 10)
                            let isWholeMm = (step % 2 == 0)
                            let tickHalf: CGFloat = isZero ? 9.0 : (isWholeMm ? 5.5 : 3.0)

                            var tick = Path()
                            tick.move(to: CGPoint(x: x, y: midY - tickHalf))
                            tick.addLine(to: CGPoint(x: x, y: midY + tickHalf))
                            ctx.stroke(
                                tick,
                                with: .color(isZero ? palette.inkPrimary : palette.borderStrong.opacity(isWholeMm ? 0.9 : 0.55)),
                                lineWidth: isZero ? 1.1 : 0.7
                            )
                        }
                    }

                    // Brushed Champagne Gold Diamond Indicator (`◆`)
                    Text("◆")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.accentGold)
                        .shadow(color: palette.cardShadow, radius: 2, x: 0, y: 1)
                        .position(x: diamondX, y: centerY)
                }
            }
            .frame(height: 28)

            // Exact Millimeter Delta & Verdict Tag
            HStack(spacing: 8) {
                Text(String(format: "%+.1f mm", scale.deltaMm))
                    .font(AtelierTypography.ledgerNumber)
                    .foregroundStyle(palette.inkPrimary)
                    .frame(width: 68, alignment: .trailing)

                Text(verdictText)
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(0.9)
                    .foregroundStyle(verdictTint)
                    .frame(width: 72, alignment: .trailing)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - 5. Garment Size-Chart Comparator Plinth

    private var garmentSizeChartComparatorPlinth: some View {
        let targetArch = selectedArchetype == .weltedShoeLast ? .tailoredJacket : selectedArchetype
        let parsedZones = RetailerSizeChartAnalyzer.analyze(
            rawText: retailerChartRawText,
            archetype: targetArch,
            benchmarkValuesMm: dimensionValuesMm
        )

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("GARMENT MEASUREMENT & SIZE-CHART COMPARATOR")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.5)
                        .foregroundStyle(palette.accentGold)

                    Text("Paste any clothier or haberdasher measurement row (mm, cm, or inches) to evaluate ease against your cutting block.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }

                Spacer()

                Button {
                    if let clip = NSPasteboard.general.string(forType: .string), !clip.isEmpty {
                        retailerChartRawText = clip
                        if selectedArchetype == .weltedShoeLast {
                            switchToArchetype(.tailoredJacket)
                        }
                        AtelierHaptics.drawerTransition()
                    }
                } label: {
                    Label("Paste Spec", systemImage: "doc.on.clipboard")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderStrong, lineWidth: 0.85))
                }
                .buttonStyle(.plain)

                Button {
                    retailerChartRawText = Self.sampleRetailerRow(for: selectedArchetype)
                    if selectedArchetype == .weltedShoeLast {
                        switchToArchetype(.tailoredJacket)
                    }
                    AtelierHaptics.drawerTransition()
                } label: {
                    Text("Sample Spec")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.accentGold)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.accentGold.opacity(0.10)))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.accentGold.opacity(0.45), lineWidth: 0.8))
                }
                .buttonStyle(.plain)

                if !retailerChartRawText.isEmpty {
                    Button("Clear") {
                        retailerChartRawText = ""
                    }
                    .buttonStyle(.plain)
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkTertiary)
                }
            }

            TextEditor(text: $retailerChartRawText)
                .font(AtelierTypography.mono(size: 12, weight: .regular))
                .scrollContentBackground(.hidden)
                .foregroundStyle(palette.inkPrimary)
                .padding(10)
                .frame(height: 62)
                .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.8))

            if !parsedZones.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(parsedZones.enumerated()), id: \.element.zoneName) { idx, zone in
                        let tint = FitZonePalette.color(for: zone.verdict, palette: palette)
                        HStack(spacing: 14) {
                            Text("◆")
                                .font(.system(size: 9))
                                .foregroundStyle(palette.accentGold)
                            Text(zone.zoneName)
                                .font(AtelierTypography.cardTitle)
                                .foregroundStyle(palette.inkPrimary)
                                .frame(width: 110, alignment: .leading)
                            Text(zone.note)
                                .font(AtelierTypography.caption)
                                .foregroundStyle(palette.inkSecondary)
                            Spacer()
                            Text(String(format: "%+.1f mm · %@", zone.deltaMm, FitZonePalette.label(for: zone.verdict).uppercased()))
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(tint)
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)

                        if idx < parsedZones.count - 1 {
                            Rectangle()
                                .fill(palette.borderHairline)
                                .frame(height: 0.75)
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset.opacity(0.5)))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))
            }
        }
        .padding(18)
        .atelierCard(cornerRadius: 4)
    }

    // MARK: - 6. Flat-Lay Photographic Scale Calibration Plinth

    private var fiducialFlatLayCalibrationPlinth: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("FLAT-LAY CUTTING TABLE CALIBRATION (±2 MM)")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.5)
                        .foregroundStyle(palette.accentGold)

                    Text("Place an ISO ID-1 card (85.6 × 54.0 mm) or A4 sheet (210 × 297 mm) beside a flat-lay garment and drop the photograph here.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }

                Spacer()

                Picker("Reference Scale", selection: $fiducialStandard) {
                    Text("ISO ID-1 Card (85.6 × 54.0 mm)").tag(FiducialCalibrationStandard.isoId1Card)
                    Text("ISO A4 Sheet (210 × 297 mm)").tag(FiducialCalibrationStandard.isoA4Sheet)
                }
                .labelsHidden()
                .frame(width: 230)

                Button {
                    isFlatLayImporterPresented = true
                } label: {
                    Label(isMeasuringFlatLay ? "Calibrating…" : "Measure Flat-Lay Photo…", systemImage: "viewfinder")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.canvas)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.inkPrimary))
                }
                .buttonStyle(.plain)
                .disabled(isMeasuringFlatLay)
            }

            if let result = lastFlatLayResult {
                HStack(spacing: 12) {
                    Text("◆")
                        .font(.system(size: 10))
                        .foregroundStyle(palette.accentGold)

                    Text(
                        String(
                            format: "Measured Span: Width %.0f mm (%.1f in) × Length %.0f mm (%.1f in) · %.2f px/mm",
                            result.garmentWidthMm,
                            result.garmentWidthMm / 25.4,
                            result.garmentLengthMm,
                            result.garmentLengthMm / 25.4,
                            result.pixelsPerMillimeter
                        )
                    )
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkPrimary)

                    Spacer()

                    Button {
                        applyFlatLayResultToActiveBlueprint(result)
                    } label: {
                        Text("Apply to \(selectedArchetype.shortTabTitle) Block")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.accentGold)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 3).fill(palette.accentGold.opacity(0.12)))
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.accentGold.opacity(0.5), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                }
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))
            }

            if let err = flatLayErrorText {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(palette.dangerCrimson)
                    Text(err)
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkPrimary)
                    Spacer()
                    Button("Dismiss") { flatLayErrorText = nil }
                        .buttonStyle(.plain)
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 3).fill(palette.dangerCrimson.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.dangerCrimson.opacity(0.28), lineWidth: 0.75))
            }
        }
        .padding(18)
        .atelierCard(cornerRadius: 4, isHighlighted: isFlatLayDropTargeted)
        .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: $isFlatLayDropTargeted) { providers in
            handleFlatLayDrop(providers)
        }
    }

    private func verticalRule(height: CGFloat) -> some View {
        Rectangle()
            .fill(palette.borderHairline)
            .frame(width: 0.75, height: height)
    }

    // MARK: - State Management & Vault Persistence Helpers

    private func initializeInitialBlueprintState() {
        if let firstProfile = store.sizes.first {
            loadSizingProfile(firstProfile)
        } else {
            startNewBlueprintProfile(for: .tailoredJacket)
        }
        if !availableHeritageLasts.contains(where: { $0.lastId == benchmarkLastId }),
           let firstLast = availableHeritageLasts.first {
            benchmarkLastId = firstLast.lastId
        }
        if !availableHeritageLasts.contains(where: { $0.lastId == targetLastId }),
           let fallbackTarget = availableHeritageLasts.dropFirst().first ?? availableHeritageLasts.first {
            targetLastId = fallbackTarget.lastId
        }
    }

    private func switchToArchetype(_ archetype: FitBlueprintArchetypeId) {
        selectedArchetype = archetype
        if let matching = store.sizes.first(where: { FitBlueprintArchetypeId.infer(from: $0.category) == archetype }) {
            loadSizingProfile(matching)
        } else {
            startNewBlueprintProfile(for: archetype)
        }
        AtelierHaptics.drawerTransition()
    }

    private func startNewBlueprintProfile(for archetype: FitBlueprintArchetypeId) {
        selectedArchetype = archetype
        activeProfileId = nil
        let spec = FitBlueprintCatalogLoader.spec(for: archetype)
        profileLabelDraft = spec.title
        profileValueDraft = spec.defaultSizeValue
        profileNoteDraft = ""
        for dim in spec.dimensions {
            dimensionValuesMm[dim.key] = dim.defaultMm
        }
    }

    private func resetActiveArchetypeDefaults() {
        let spec = activeArchetypeSpec
        for dim in spec.dimensions {
            dimensionValuesMm[dim.key] = dim.defaultMm
        }
        AtelierHaptics.drawerTransition()
    }

    private func loadSizingProfile(_ profile: SizingProfile) {
        let arch = FitBlueprintArchetypeId.infer(from: profile.category)
        selectedArchetype = arch
        activeProfileId = profile.id
        profileLabelDraft = profile.label
        profileValueDraft = profile.value
        profileNoteDraft = profile.note

        let spec = FitBlueprintCatalogLoader.spec(for: arch)
        for dim in spec.dimensions {
            dimensionValuesMm[dim.key] = dim.defaultMm
        }

        if let v = profile.chestMm { dimensionValuesMm["chestMm"] = v }
        if let v = profile.shoulderMm { dimensionValuesMm["shoulderMm"] = v }
        if let v = profile.sleeveMm { dimensionValuesMm["sleeveMm"] = v }
        if let v = profile.lengthMm { dimensionValuesMm["lengthMm"] = v }
        if let v = profile.waistMm { dimensionValuesMm["waistMm"] = v }
        if let v = profile.riseMm { dimensionValuesMm["riseMm"] = v }
        if let v = profile.thighMm { dimensionValuesMm["thighMm"] = v }
        if let v = profile.inseamMm { dimensionValuesMm["inseamMm"] = v }
        if let v = profile.hemMm { dimensionValuesMm["hemMm"] = v }
        if let v = profile.footLengthMm { dimensionValuesMm["footLengthMm"] = v }
        if let v = profile.ballGirthMm { dimensionValuesMm["ballGirthMm"] = v }
        if let v = profile.instepGirthMm { dimensionValuesMm["instepGirthMm"] = v }
        if let v = profile.heelWidthMm { dimensionValuesMm["heelWidthMm"] = v }
        if let benchId = profile.benchmarkLastId, !benchId.isEmpty {
            benchmarkLastId = benchId
        }
        if arch == .weltedShoeLast && !profile.value.isEmpty {
            let cleaned = profile.value
                .replacingOccurrences(of: "(Sample)", with: "")
                .components(separatedBy: "/")
                .first?
                .trimmingCharacters(in: .whitespaces) ?? ""
            if !cleaned.isEmpty {
                benchmarkShoeSizeLabel = cleaned
            }
        }
    }

    private func persistCurrentSizingProfile() {
        let spec = activeArchetypeSpec
        let activeKeys = Set(spec.dimensions.map(\.key))
        let idToSave = activeProfileId ?? "sz-\(AtelierStore.currentTimestampMs())"
        let cleanLabel = profileLabelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanValue = profileValueDraft.trimmingCharacters(in: .whitespacesAndNewlines)

        let record = SizingProfile(
            id: idToSave,
            label: cleanLabel.isEmpty ? spec.title : cleanLabel,
            value: cleanValue.isEmpty ? spec.defaultSizeValue : cleanValue,
            note: profileNoteDraft.trimmingCharacters(in: .whitespacesAndNewlines),
            category: selectedArchetype.defaultGarmentCategory,
            chestMm: activeKeys.contains("chestMm") ? dimensionValuesMm["chestMm"] : nil,
            shoulderMm: activeKeys.contains("shoulderMm") ? dimensionValuesMm["shoulderMm"] : nil,
            sleeveMm: activeKeys.contains("sleeveMm") ? dimensionValuesMm["sleeveMm"] : nil,
            lengthMm: activeKeys.contains("lengthMm") ? dimensionValuesMm["lengthMm"] : nil,
            waistMm: activeKeys.contains("waistMm") ? dimensionValuesMm["waistMm"] : nil,
            riseMm: activeKeys.contains("riseMm") ? dimensionValuesMm["riseMm"] : nil,
            thighMm: activeKeys.contains("thighMm") ? dimensionValuesMm["thighMm"] : nil,
            inseamMm: activeKeys.contains("inseamMm") ? dimensionValuesMm["inseamMm"] : nil,
            hemMm: activeKeys.contains("hemMm") ? dimensionValuesMm["hemMm"] : nil,
            footLengthMm: activeKeys.contains("footLengthMm") ? dimensionValuesMm["footLengthMm"] : nil,
            ballGirthMm: activeKeys.contains("ballGirthMm") ? dimensionValuesMm["ballGirthMm"] : nil,
            instepGirthMm: activeKeys.contains("instepGirthMm") ? dimensionValuesMm["instepGirthMm"] : nil,
            heelWidthMm: activeKeys.contains("heelWidthMm") ? dimensionValuesMm["heelWidthMm"] : nil,
            benchmarkLastId: selectedArchetype == .weltedShoeLast ? benchmarkLastId : nil
        )

        store.saveSizingProfile(record)
        activeProfileId = idToSave
        AtelierHaptics.careTaskCompleted()
    }

    // MARK: - Fiducial Flat-Lay Drop & Calibration Execution

    private func handleFlatLayDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { rawItem, _ in
                let fileURL: URL?
                if let data = rawItem as? Data {
                    fileURL = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = rawItem as? URL {
                    fileURL = url
                } else if let nsurl = rawItem as? NSURL {
                    fileURL = nsurl as URL
                } else {
                    fileURL = nil
                }
                if let url = fileURL {
                    Task { @MainActor in
                        await runFlatLayFiducialMeasurement(from: url)
                    }
                }
            }
            return true
        }
        return false
    }

    private func runFlatLayFiducialMeasurement(from url: URL) async {
        let didScope = url.startAccessingSecurityScopedResource()
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("atelier-flatlay-\(UUID().uuidString).\(url.pathExtension.isEmpty ? "png" : url.pathExtension)")
        do {
            try FileManager.default.copyItem(at: url, to: tempURL)
        } catch {
            if didScope { url.stopAccessingSecurityScopedResource() }
            flatLayErrorText = "Could not stage flat-lay photo: \(error.localizedDescription)"
            return
        }
        if didScope { url.stopAccessingSecurityScopedResource() }
        defer { try? FileManager.default.removeItem(at: tempURL) }

        isMeasuringFlatLay = true
        flatLayErrorText = nil
        do {
            let result = try await Tier0VisionPipeline.measureFlatLayGarment(
                from: tempURL,
                standard: fiducialStandard
            )
            lastFlatLayResult = result
            AtelierHaptics.careTaskCompleted()
        } catch {
            flatLayErrorText = error.localizedDescription
        }
        isMeasuringFlatLay = false
    }

    private func applyFlatLayResultToActiveBlueprint(_ result: FlatLayMeasurementResult) {
        let spec = activeArchetypeSpec
        func clampKey(_ key: String, _ rawMm: Float) {
            guard let dim = spec.dimensions.first(where: { $0.key == key }) else { return }
            dimensionValuesMm[key] = min(max(rawMm, dim.minMm), dim.maxMm)
        }

        switch selectedArchetype {
        case .tailoredJacket:
            clampKey("chestMm", result.garmentWidthMm * 2.0)
            clampKey("waistMm", result.garmentWidthMm * 1.82)
            clampKey("shoulderMm", result.garmentWidthMm * 0.85)
            clampKey("lengthMm", result.garmentLengthMm)
        case .dressShirt:
            clampKey("chestMm", result.garmentWidthMm * 2.0)
            clampKey("shoulderMm", result.garmentWidthMm * 0.86)
            clampKey("lengthMm", result.garmentLengthMm)
        case .pleatedTrouser:
            clampKey("waistMm", result.garmentWidthMm * 2.0)
            clampKey("inseamMm", result.garmentLengthMm * 0.74)
            clampKey("riseMm", result.garmentLengthMm * 0.26)
        case .weltedShoeLast:
            clampKey("footLengthMm", max(result.garmentWidthMm, result.garmentLengthMm))
            clampKey("ballGirthMm", min(result.garmentWidthMm, result.garmentLengthMm) * 2.45)
        }

        AtelierHaptics.careTaskCompleted()
        store.presentToast("Applied calibrated flat-lay dimensions to \(spec.title)")
    }

    private static func sampleRetailerRow(for archetype: FitBlueprintArchetypeId) -> String {
        switch archetype {
        case .tailoredJacket, .weltedShoeLast:
            return "Size 50 / 40R — Pit-to-Pit 53.0 cm, Shoulder 45.2 cm, Waist 96.0 cm, Sleeve 64.0 cm, Length 76.5 cm"
        case .dressShirt:
            return "Size 15.5 / 34 — Chest 109 cm, Shoulder 46.8 cm, CB Sleeve 87.0 cm, Length 78.0 cm"
        case .pleatedTrouser:
            return "Size 34 — Waist 33.5 in, Front Rise 12.0 in, Thigh 25.2 in, Inseam 31.5 in, Hem 8.25 in"
        }
    }

    private static let fallbackHeritageLasts: [LastGeometrySpec] = [
        LastGeometrySpec(lastId: "alden-barrie", maker: "Alden", lastName: "Barrie", toeShape: "Rounded Heritage", toeBoxAllowanceMm: 19.2, ballWidthDeltaMm: 2.4, instepHeightDeltaMm: 1.5, heelCupDeltaMm: 1.2, ukToUsOffset: 0.5),
        LastGeometrySpec(lastId: "alden-trubalance", maker: "Alden", lastName: "Trubalance", toeShape: "Generous Moc / Work", toeBoxAllowanceMm: 19.6, ballWidthDeltaMm: 4.2, instepHeightDeltaMm: 2.2, heelCupDeltaMm: 1.5, ukToUsOffset: 0.5),
        LastGeometrySpec(lastId: "alden-aberdeen", maker: "Alden", lastName: "Aberdeen", toeShape: "Tapered Dress Almond", toeBoxAllowanceMm: 13.8, ballWidthDeltaMm: -1.4, instepHeightDeltaMm: -0.8, heelCupDeltaMm: -0.4, ukToUsOffset: 1.0),
        LastGeometrySpec(lastId: "alden-van", maker: "Alden", lastName: "Van", toeShape: "Full-Strap LHS Moc Loafer", toeBoxAllowanceMm: 18.4, ballWidthDeltaMm: 2.0, instepHeightDeltaMm: 1.4, heelCupDeltaMm: 0.8, ukToUsOffset: 0.5),
        LastGeometrySpec(lastId: "cj-325", maker: "Crockett & Jones", lastName: "325", toeShape: "Rounded Country", toeBoxAllowanceMm: 16.2, ballWidthDeltaMm: 1.6, instepHeightDeltaMm: 1.2, heelCupDeltaMm: 0.8, ukToUsOffset: 1.0),
        LastGeometrySpec(lastId: "cj-348", maker: "Crockett & Jones", lastName: "348", toeShape: "Elongated Chiselled", toeBoxAllowanceMm: 18.4, ballWidthDeltaMm: -1.2, instepHeightDeltaMm: -0.6, heelCupDeltaMm: -0.3, ukToUsOffset: 1.0),
        LastGeometrySpec(lastId: "cj-365", maker: "Crockett & Jones", lastName: "365", toeShape: "High-Walled Country Boot", toeBoxAllowanceMm: 17.4, ballWidthDeltaMm: 2.8, instepHeightDeltaMm: 1.8, heelCupDeltaMm: 0.6, ukToUsOffset: 1.0),
        LastGeometrySpec(lastId: "carmina-rain", maker: "Carmina", lastName: "Rain", toeShape: "Mediterranean Soft Chisel", toeBoxAllowanceMm: 16.6, ballWidthDeltaMm: 0.9, instepHeightDeltaMm: 1.4, heelCupDeltaMm: -0.3, ukToUsOffset: 1.0),
        LastGeometrySpec(lastId: "eg-202", maker: "Edward Green", lastName: "202", toeShape: "Classic Soft English Round", toeBoxAllowanceMm: 15.2, ballWidthDeltaMm: 0.6, instepHeightDeltaMm: 0.5, heelCupDeltaMm: -0.4, ukToUsOffset: 0.5),
        LastGeometrySpec(lastId: "eg-82", maker: "Edward Green", lastName: "82", toeShape: "Refined Jermyn Almond", toeBoxAllowanceMm: 15.8, ballWidthDeltaMm: -0.8, instepHeightDeltaMm: -0.6, heelCupDeltaMm: -0.6, ukToUsOffset: 0.5),
        LastGeometrySpec(lastId: "trickers-4497s", maker: "Tricker's", lastName: "4497s", toeShape: "Stow Country Brogue Boot", toeBoxAllowanceMm: 16.8, ballWidthDeltaMm: 2.2, instepHeightDeltaMm: 1.8, heelCupDeltaMm: 0.8, ukToUsOffset: 1.0),
        LastGeometrySpec(lastId: "viberg-2030", maker: "Viberg", lastName: "2030", toeShape: "Almond Stitchdown Service", toeBoxAllowanceMm: 18.8, ballWidthDeltaMm: 2.2, instepHeightDeltaMm: 0.8, heelCupDeltaMm: -0.2, ukToUsOffset: 1.0)
    ]

    private static func fallbackLastPrediction(
        benchmarkLastId: String,
        benchmarkSizeLabel: String,
        targetSpec: LastGeometrySpec
    ) -> LastFitPrediction {
        func classify(_ d: Float, _ lo: Float, _ hi: Float) -> FitZoneVerdict {
            if d < lo { return .tight }
            if d > hi { return .relaxedLoose }
            return .tailoredIdeal
        }
        let toeD = targetSpec.toeBoxAllowanceMm - 15.2
        let ballD = targetSpec.ballWidthDeltaMm
        let instD = targetSpec.instepHeightDeltaMm
        let heelD = targetSpec.heelCupDeltaMm

        let isUsMaker = targetSpec.maker == "Alden" || targetSpec.maker == "Grant Stone"
        let recLabel = isUsMaker ? "US 9.5 D" : "UK 8.5 E"
        return LastFitPrediction(
            targetLastId: targetSpec.lastId,
            recommendedSizeLabel: recLabel,
            confidenceScore: 0.90,
            zones: [
                FitZoneAssessment(zoneName: "Toe Box", deltaMm: toeD, verdict: classify(toeD, -1.0, 2.4), note: "\(targetSpec.toeShape) toe geometry."),
                FitZoneAssessment(zoneName: "Forefoot / Ball", deltaMm: ballD, verdict: classify(ballD, -1.1, 2.5), note: "Metatarsal ball girth clearance."),
                FitZoneAssessment(zoneName: "Instep / Vamp", deltaMm: instD, verdict: classify(instD, -1.0, 2.2), note: "Vamp cone & facing closure."),
                FitZoneAssessment(zoneName: "Heel Cup", deltaMm: heelD, verdict: classify(heelD, -1.1, 1.8), note: "Calcaneal heel counter seat.")
            ]
        )
    }
}

// MARK: - Grouped Maker Last Selector Strip

private struct FlowingLastTagsGrid: View {
    let lasts: [LastGeometrySpec]
    let targetLastId: String
    let benchmarkLastId: String
    let palette: AtelierPalette
    let onSelectTarget: (LastGeometrySpec) -> Void

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 158, maximum: 220), spacing: 8)],
            alignment: .leading,
            spacing: 8
        ) {
            ForEach(lasts, id: \.lastId) { spec in
                let isTarget = spec.lastId == targetLastId
                let isBench = spec.lastId == benchmarkLastId

                Button {
                    onSelectTarget(spec)
                } label: {
                    HStack(spacing: 7) {
                        VStack(alignment: .leading, spacing: 1.5) {
                            HStack(spacing: 5) {
                                Text(spec.lastName)
                                    .font(AtelierTypography.bodyMedium)
                                    .foregroundStyle(palette.inkPrimary)
                                if isBench {
                                    Text("BENCH")
                                        .font(AtelierTypography.architecturalEyebrow)
                                        .foregroundStyle(palette.inkTertiary)
                                }
                            }
                            Text(spec.toeShape)
                                .font(AtelierTypography.caption)
                                .foregroundStyle(palette.inkSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if isTarget {
                            Text("◆")
                                .font(.system(size: 9))
                                .foregroundStyle(palette.accentGold)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 3)
                            .fill(isTarget ? palette.accentGold.opacity(palette.isDark ? 0.16 : 0.10) : palette.surfaceInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3)
                            .strokeBorder(isTarget ? palette.accentGold : palette.borderHairline, lineWidth: isTarget ? 1.0 : 0.75)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - "+ Add Custom Last" Sheet (`store.saveCustomHeritageLast`)

private struct CustomHeritageLastEditorSheet: View {
    @ObservedObject var store: AtelierStore
    let onSaved: (LastGeometrySpec) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.atelierPalette) private var palette

    @State private var maker: String = ""
    @State private var lastName: String = ""
    @State private var toeShape: String = "Soft Chiselled Almond"
    @State private var toeBoxAllowanceMm: Double = 16.2
    @State private var ballWidthDeltaMm: Double = 0.5
    @State private var instepHeightDeltaMm: Double = 0.4
    @State private var heelCupDeltaMm: Double = 0.0
    @State private var ukToUsOffset: Double = 1.0

    private var canSave: Bool {
        !maker.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !lastName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("CORDWAINER LAST ARCHIVE")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.5)
                        .foregroundStyle(palette.accentGold)
                    Text("Record Custom Footwear Last")
                        .font(AtelierTypography.monographTitle)
                        .foregroundStyle(palette.inkPrimary)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.plain)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkSecondary)
            }
            .padding(22)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    sheetField("CORDWAINER / HOUSE", text: $maker, placeholder: "e.g. St. Crispin's")
                    sheetField("LAST DESIGNATION", text: $lastName, placeholder: "e.g. Classic / Sailor")
                }

                sheetField("TOE SILHOUETTE", text: $toeShape, placeholder: "e.g. Viennese Soft Chisel")

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 0.75)

                caliperSlider("Toe Box Allowance", value: $toeBoxAllowanceMm, range: 11.0...23.0, unit: "mm")
                caliperSlider("Ball Width Delta", value: $ballWidthDeltaMm, range: -4.0...5.0, unit: "mm")
                caliperSlider("Instep Cone Delta", value: $instepHeightDeltaMm, range: -4.0...5.0, unit: "mm")
                caliperSlider("Heel Seat Delta", value: $heelCupDeltaMm, range: -3.5...3.5, unit: "mm")

                HStack {
                    Text("UK → US SCALE OFFSET")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.1)
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                    Picker("Offset", selection: $ukToUsOffset) {
                        Text("+0.5 (US Barries / EG)").tag(0.5)
                        Text("+1.0 (Standard Northampton UK)").tag(1.0)
                    }
                    .labelsHidden()
                    .frame(width: 240)
                }
            }
            .padding(22)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            HStack {
                Spacer()
                Button {
                    saveCustomLast()
                } label: {
                    Text("Record Last in Matrix")
                        .font(AtelierTypography.bodyMedium)
                        .foregroundStyle(palette.canvas)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8.5)
                        .background(RoundedRectangle(cornerRadius: 3).fill(canSave ? palette.inkPrimary : palette.inkTertiary))
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
            }
            .padding(18)
        }
        .frame(width: 490)
        .background(palette.surfaceElevated)
    }

    private func sheetField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(1.1)
                .foregroundStyle(palette.inkTertiary)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(AtelierTypography.body)
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.8))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func caliperSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(palette.inkPrimary)
                .frame(width: 140, alignment: .leading)
            Slider(value: value, in: range, step: 0.1)
                .tint(palette.accentGold)
            Text(String(format: "%+.1f %@", value.wrappedValue, unit))
                .font(AtelierTypography.folioIndex)
                .foregroundStyle(palette.inkSecondary)
                .frame(width: 72, alignment: .trailing)
        }
    }

    private func saveCustomLast() {
        let cleanMaker = maker.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLast = lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanMaker.isEmpty, !cleanLast.isEmpty else { return }

        let slug = "\(cleanMaker)-\(cleanLast)"
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "&", with: "and")

        let spec = LastGeometrySpec(
            lastId: slug,
            maker: cleanMaker,
            lastName: cleanLast,
            toeShape: toeShape.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Tailored Almond" : toeShape,
            toeBoxAllowanceMm: Float(toeBoxAllowanceMm),
            ballWidthDeltaMm: Float(ballWidthDeltaMm),
            instepHeightDeltaMm: Float(instepHeightDeltaMm),
            heelCupDeltaMm: Float(heelCupDeltaMm),
            ukToUsOffset: Float(ukToUsOffset)
        )
        store.saveCustomHeritageLast(spec)
        onSaved(spec)
        dismiss()
    }
}

// MARK: - Fit Zone Verdict Color & Label Mapping

private enum FitZonePalette {
    static func color(for verdict: FitZoneVerdict, palette: AtelierPalette) -> Color {
        switch verdict {
        case .tight:
            return palette.dangerCrimson
        case .tailoredIdeal:
            return palette.statusVerdigris
        case .relaxedLoose:
            return palette.accentNavy
        }
    }

    static func label(for verdict: FitZoneVerdict) -> String {
        switch verdict {
        case .tight: return "Tight"
        case .tailoredIdeal: return "Tailored"
        case .relaxedLoose: return "Generous"
        }
    }
}

// MARK: - Honed Stone & Brushed Champagne Gold Orthographic Vector Blueprint Platen

private struct HonedStoneBlueprintPlatenView: View {
    let archetype: FitBlueprintArchetypeId
    let spec: FitBlueprintArchetypeSpec
    let dimensionsMm: [String: Float]
    let displayInches: Bool
    let targetLastSpec: LastGeometrySpec?
    let zoneAssessments: [FitZoneAssessment]

    @Environment(\.atelierPalette) private var palette

    private func valueMm(_ key: String, fallback: Float) -> Float {
        dimensionsMm[key] ?? fallback
    }

    private func normalized(_ key: String) -> CGFloat {
        guard let dim = spec.dimensions.first(where: { $0.key == key }) else { return 0.5 }
        let v = dimensionsMm[key] ?? dim.defaultMm
        let span = max(dim.maxMm - dim.minMm, 1.0)
        return CGFloat(min(max((v - dim.minMm) / span, 0.0), 1.0))
    }

    private func formattedTape(_ key: String, fallback: Float) -> String {
        let mm = valueMm(key, fallback: fallback)
        if displayInches {
            return String(format: "%.1f in", mm / 25.4)
        }
        return String(format: "%.0f mm", mm)
    }

    private func zoneVerdict(matching names: [String]) -> FitZoneVerdict? {
        for cand in names {
            if let hit = zoneAssessments.first(where: { $0.zoneName.caseInsensitiveCompare(cand) == .orderedSame }) {
                return hit.verdict
            }
        }
        return nil
    }

    var body: some View {
        let stoneSurface = palette.surfaceInset
        let stoneInk = palette.inkPrimary
        let seamHairline = palette.inkSecondary.opacity(palette.isDark ? 0.48 : 0.44)
        let champagneGold = palette.accentGold

        ZStack(alignment: .topLeading) {
            stoneSurface

            #if canImport(RiveRuntime)
            if Bundle.main.url(forResource: "atelier_fit_blueprints", withExtension: "riv") != nil {
                RiveBlueprintRuntimeBridgeView(
                    artboardName: spec.riveArtboardName,
                    stateMachineName: spec.riveStateMachineName,
                    dimensions: spec.dimensions,
                    valuesMm: dimensionsMm
                )
            }
            #endif

            Canvas { context, size in
                drawArchitecturalStoneGrid(context: &context, size: size)

                switch archetype {
                case .tailoredJacket:
                    drawTailoredJacketBlueprint(
                        context: &context,
                        size: size,
                        stoneInk: stoneInk,
                        seamHairline: seamHairline,
                        goldLine: champagneGold
                    )
                case .dressShirt:
                    drawDressShirtBlueprint(
                        context: &context,
                        size: size,
                        stoneInk: stoneInk,
                        seamHairline: seamHairline,
                        goldLine: champagneGold
                    )
                case .pleatedTrouser:
                    drawPleatedTrouserBlueprint(
                        context: &context,
                        size: size,
                        stoneInk: stoneInk,
                        seamHairline: seamHairline,
                        goldLine: champagneGold
                    )
                case .weltedShoeLast:
                    drawWeltedShoeLastDualBlueprint(
                        context: &context,
                        size: size,
                        stoneInk: stoneInk,
                        seamHairline: seamHairline,
                        goldLine: champagneGold
                    )
                }
            }

            // Corner Bespoke Cutting Room Folio Title
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("PATTERN BLOCK · \(spec.title.uppercased())")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.5)
                        .foregroundStyle(champagneGold)

                    Text(
                        archetype == .weltedShoeLast
                            ? "ORTHOGRAPHIC TOP PLAN & LATERAL PROFILE\(targetLastSpec.map { " · \($0.maker.uppercased()) \($0.lastName.uppercased())" } ?? "")"
                            : "SAVILE ROW CUTTING DRAFT & ALLOWANCE CONTOUR"
                    )
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkSecondary)
                }

                Spacer()

                Text(displayInches ? "UNIT · IN" : "UNIT · MM")
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(champagneGold)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(RoundedRectangle(cornerRadius: 2.5).fill(palette.surfaceElevated))
                    .overlay(RoundedRectangle(cornerRadius: 2.5).strokeBorder(palette.goldHairline, lineWidth: 0.75))
            }
            .padding(18)
            .allowsHitTesting(false)
        }
    }

    // MARK: - Honed Stone Architectural Grid & Champagne Gold Witness Callouts

    private func drawArchitecturalStoneGrid(context: inout GraphicsContext, size: CGSize) {
        let minorStep: CGFloat = 24
        let majorStep: CGFloat = 96

        var minorPath = Path()
        var x: CGFloat = 0
        while x <= size.width {
            minorPath.move(to: CGPoint(x: x, y: 0))
            minorPath.addLine(to: CGPoint(x: x, y: size.height))
            x += minorStep
        }
        var y: CGFloat = 0
        while y <= size.height {
            minorPath.move(to: CGPoint(x: 0, y: y))
            minorPath.addLine(to: CGPoint(x: size.width, y: y))
            y += minorStep
        }
        context.stroke(minorPath, with: .color(palette.borderHairline.opacity(0.42)), lineWidth: 0.5)

        var majorPath = Path()
        x = 0
        while x <= size.width {
            majorPath.move(to: CGPoint(x: x, y: 0))
            majorPath.addLine(to: CGPoint(x: x, y: size.height))
            x += majorStep
        }
        y = 0
        while y <= size.height {
            majorPath.move(to: CGPoint(x: 0, y: y))
            majorPath.addLine(to: CGPoint(x: size.width, y: y))
            y += majorStep
        }
        context.stroke(majorPath, with: .color(palette.borderStrong.opacity(0.45)), lineWidth: 0.75)
    }

    private func drawZoneGlow(
        context: inout GraphicsContext,
        rect: CGRect,
        verdict: FitZoneVerdict?
    ) {
        guard let verdict = verdict else { return }
        let color = FitZonePalette.color(for: verdict, palette: palette)
        let ellipse = Path(ellipseIn: rect)
        context.fill(ellipse, with: .color(color.opacity(0.16)))
        context.stroke(
            ellipse,
            with: .color(color.opacity(0.65)),
            style: StrokeStyle(lineWidth: 1.0, dash: [4, 3])
        )
    }

    private func drawTapeCallout(
        context: inout GraphicsContext,
        from p1: CGPoint,
        to p2: CGPoint,
        label: String,
        color: Color
    ) {
        var line = Path()
        line.move(to: p1)
        line.addLine(to: p2)
        context.stroke(line, with: .color(color.opacity(0.88)), lineWidth: 1.05)

        let angle = atan2(p2.y - p1.y, p2.x - p1.x)
        let headLen: CGFloat = 5.5
        let headSpread: CGFloat = 0.44

        var heads = Path()
        heads.move(to: p1)
        heads.addLine(to: CGPoint(x: p1.x + headLen * cos(angle + headSpread), y: p1.y + headLen * sin(angle + headSpread)))
        heads.move(to: p1)
        heads.addLine(to: CGPoint(x: p1.x + headLen * cos(angle - headSpread), y: p1.y + headLen * sin(angle - headSpread)))

        heads.move(to: p2)
        heads.addLine(to: CGPoint(x: p2.x - headLen * cos(angle + headSpread), y: p2.y - headLen * sin(angle + headSpread)))
        heads.move(to: p2)
        heads.addLine(to: CGPoint(x: p2.x - headLen * cos(angle - headSpread), y: p2.y - headLen * sin(angle - headSpread)))

        let nx = -sin(angle) * 4.5
        let ny = cos(angle) * 4.5
        heads.move(to: CGPoint(x: p1.x - nx, y: p1.y - ny))
        heads.addLine(to: CGPoint(x: p1.x + nx, y: p1.y + ny))
        heads.move(to: CGPoint(x: p2.x - nx, y: p2.y - ny))
        heads.addLine(to: CGPoint(x: p2.x + nx, y: p2.y + ny))
        context.stroke(heads, with: .color(color), lineWidth: 1.0)

        let mid = CGPoint(x: (p1.x + p2.x) * 0.5, y: (p1.y + p2.y) * 0.5)
        let pillW = CGFloat(max(62, label.count * 7 + 12))
        let pillRect = CGRect(x: mid.x - pillW * 0.5, y: mid.y - 9.0, width: pillW, height: 18)
        context.fill(Path(roundedRect: pillRect, cornerRadius: 2.5), with: .color(palette.surfaceElevated.opacity(0.96)))
        context.stroke(Path(roundedRect: pillRect, cornerRadius: 2.5), with: .color(color.opacity(0.65)), lineWidth: 0.8)

        let resolvedText = context.resolve(
            Text(label)
                .font(AtelierTypography.folioIndex)
                .foregroundStyle(palette.inkPrimary)
        )
        context.draw(resolvedText, at: mid, anchor: .center)
    }

    // MARK: - 1. Tailored Jacket Blueprint

    private func drawTailoredJacketBlueprint(
        context: inout GraphicsContext,
        size: CGSize,
        stoneInk: Color,
        seamHairline: Color,
        goldLine: Color
    ) {
        let cx = size.width * 0.50
        let topY = max(82, size.height * 0.18)

        let shoulderHalf = 66 + normalized("shoulderMm") * 42
        let chestHalf = 62 + normalized("chestMm") * 44
        let waistHalf = 52 + normalized("waistMm") * 44
        let bodyLen = 198 + normalized("lengthMm") * 78
        let sleeveLen = 155 + normalized("sleeveMm") * 68

        let neckHalf: CGFloat = 24
        let shoulderY = topY + 20
        let scyeY = shoulderY + 56
        let waistY = topY + bodyLen * 0.54
        let hemY = topY + bodyLen
        let sleeveSpread: CGFloat = 34
        let cuffW: CGFloat = 25

        drawZoneGlow(context: &context, rect: CGRect(x: cx - shoulderHalf - 10, y: topY + 2, width: (shoulderHalf + 10) * 2, height: 36), verdict: zoneVerdict(matching: ["Shoulder"]))
        drawZoneGlow(context: &context, rect: CGRect(x: cx - chestHalf - 8, y: scyeY - 14, width: (chestHalf + 8) * 2, height: 48), verdict: zoneVerdict(matching: ["Chest"]))
        drawZoneGlow(context: &context, rect: CGRect(x: cx - waistHalf - 8, y: waistY - 18, width: (waistHalf + 8) * 2, height: 42), verdict: zoneVerdict(matching: ["Waist"]))
        drawZoneGlow(context: &context, rect: CGRect(x: cx + shoulderHalf - 4, y: shoulderY + 12, width: sleeveSpread + 24, height: sleeveLen), verdict: zoneVerdict(matching: ["Sleeve"]))

        let buildJacketPath: (CGFloat) -> Path = { ease in
            var p = Path()
            let sh = shoulderHalf + ease
            let ch = chestHalf + ease
            let wh = waistHalf + ease * 0.9
            let hipH = max(ch * 0.97, wh + 10)
            let cuffEndLeft = CGPoint(x: cx - sh - sleeveSpread, y: shoulderY + sleeveLen)
            let cuffEndRight = CGPoint(x: cx + sh + sleeveSpread, y: shoulderY + sleeveLen)

            p.move(to: CGPoint(x: cx - neckHalf, y: topY))
            p.addQuadCurve(to: CGPoint(x: cx + neckHalf, y: topY), control: CGPoint(x: cx, y: topY - 9))
            p.addLine(to: CGPoint(x: cx + sh, y: shoulderY))
            p.addQuadCurve(to: cuffEndRight, control: CGPoint(x: cx + sh + sleeveSpread * 0.72, y: shoulderY + sleeveLen * 0.45))
            p.addLine(to: CGPoint(x: cuffEndRight.x - cuffW, y: cuffEndRight.y - 5))
            p.addLine(to: CGPoint(x: cx + ch, y: scyeY))
            p.addCurve(
                to: CGPoint(x: cx + hipH, y: hemY - 10),
                control1: CGPoint(x: cx + wh, y: waistY),
                control2: CGPoint(x: cx + hipH, y: waistY + 46)
            )
            p.addQuadCurve(to: CGPoint(x: cx + 6, y: hemY), control: CGPoint(x: cx + hipH * 0.58, y: hemY + 4))
            p.addLine(to: CGPoint(x: cx, y: waistY + 26))
            p.addLine(to: CGPoint(x: cx - 6, y: hemY))
            p.addQuadCurve(to: CGPoint(x: cx - hipH, y: hemY - 10), control: CGPoint(x: cx - hipH * 0.58, y: hemY + 4))
            p.addCurve(
                to: CGPoint(x: cx - ch, y: scyeY),
                control1: CGPoint(x: cx - hipH, y: waistY + 46),
                control2: CGPoint(x: cx - wh, y: waistY)
            )
            p.addLine(to: CGPoint(x: cuffEndLeft.x + cuffW, y: cuffEndLeft.y - 5))
            p.addLine(to: cuffEndLeft)
            p.addQuadCurve(to: CGPoint(x: cx - sh, y: shoulderY), control: CGPoint(x: cx - sh - sleeveSpread * 0.72, y: shoulderY + sleeveLen * 0.45))
            p.closeSubpath()
            return p
        }

        // Brushed Champagne Gold Ease Contour
        let easePath = buildJacketPath(9)
        context.fill(easePath, with: .color(goldLine.opacity(0.06)))
        context.stroke(easePath, with: .color(goldLine.opacity(0.45)), style: StrokeStyle(lineWidth: 0.95, dash: [4, 3]))

        // Honed Stone Coat Draft
        let mainPath = buildJacketPath(0)
        context.fill(mainPath, with: .color(palette.surfaceElevated.opacity(palette.isDark ? 0.55 : 0.75)))
        context.stroke(mainPath, with: .color(stoneInk), lineWidth: 1.65)

        var details = Path()
        details.move(to: CGPoint(x: cx, y: topY - 14))
        details.addLine(to: CGPoint(x: cx, y: hemY + 12))
        details.move(to: CGPoint(x: cx - neckHalf, y: topY))
        details.addLine(to: CGPoint(x: cx - neckHalf - 16, y: topY + 34))
        details.addLine(to: CGPoint(x: cx - neckHalf - 8, y: topY + 38))
        details.addLine(to: CGPoint(x: cx, y: waistY - 6))
        details.move(to: CGPoint(x: cx + neckHalf, y: topY))
        details.addLine(to: CGPoint(x: cx + neckHalf + 16, y: topY + 34))
        details.addLine(to: CGPoint(x: cx + neckHalf + 8, y: topY + 38))
        details.addLine(to: CGPoint(x: cx, y: waistY - 6))
        details.move(to: CGPoint(x: cx - shoulderHalf, y: shoulderY))
        details.addQuadCurve(to: CGPoint(x: cx - chestHalf, y: scyeY), control: CGPoint(x: cx - chestHalf + 10, y: shoulderY + 32))
        details.move(to: CGPoint(x: cx + shoulderHalf, y: shoulderY))
        details.addQuadCurve(to: CGPoint(x: cx + chestHalf, y: scyeY), control: CGPoint(x: cx + chestHalf - 10, y: shoulderY + 32))
        details.addRect(CGRect(x: cx + 18, y: scyeY - 12, width: 26, height: 5))
        details.addRoundedRect(in: CGRect(x: cx - waistHalf * 0.78, y: waistY + 32, width: 36, height: 13), cornerSize: CGSize(width: 2, height: 2))
        details.addRoundedRect(in: CGRect(x: cx + waistHalf * 0.78 - 36, y: waistY + 32, width: 36, height: 13), cornerSize: CGSize(width: 2, height: 2))

        context.stroke(details, with: .color(seamHairline), style: StrokeStyle(lineWidth: 0.95, dash: [4, 3]))

        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - shoulderHalf, y: topY - 22),
            to: CGPoint(x: cx + shoulderHalf, y: topY - 22),
            label: "SHLD \(formattedTape("shoulderMm", fallback: 462))",
            color: goldLine
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - chestHalf, y: scyeY + 8),
            to: CGPoint(x: cx + chestHalf, y: scyeY + 8),
            label: "CHEST \(formattedTape("chestMm", fallback: 1080))",
            color: goldLine
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - waistHalf, y: waistY + 6),
            to: CGPoint(x: cx + waistHalf, y: waistY + 6),
            label: "WAIST \(formattedTape("waistMm", fallback: 975))",
            color: goldLine
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx + shoulderHalf + 14, y: shoulderY),
            to: CGPoint(x: cx + shoulderHalf + sleeveSpread + 14, y: shoulderY + sleeveLen),
            label: "SLV \(formattedTape("sleeveMm", fallback: 635))",
            color: goldLine
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - shoulderHalf - sleeveSpread - 24, y: topY),
            to: CGPoint(x: cx - shoulderHalf - sleeveSpread - 24, y: hemY),
            label: "LEN \(formattedTape("lengthMm", fallback: 762))",
            color: goldLine
        )
    }

    // MARK: - 2. Dress Shirt Blueprint

    private func drawDressShirtBlueprint(
        context: inout GraphicsContext,
        size: CGSize,
        stoneInk: Color,
        seamHairline: Color,
        goldLine: Color
    ) {
        let cx = size.width * 0.50
        let topY = max(82, size.height * 0.18)

        let shoulderHalf = 64 + normalized("shoulderMm") * 40
        let chestHalf = 60 + normalized("chestMm") * 44
        let bodyLen = 196 + normalized("lengthMm") * 76
        let sleeveLen = 160 + normalized("sleeveMm") * 68

        let neckHalf: CGFloat = 23
        let shoulderY = topY + 18
        let scyeY = shoulderY + 50
        let hemY = topY + bodyLen
        let sleeveOut: CGFloat = 44

        drawZoneGlow(context: &context, rect: CGRect(x: cx - shoulderHalf - 8, y: topY, width: (shoulderHalf + 8) * 2, height: 34), verdict: zoneVerdict(matching: ["Shoulder"]))
        drawZoneGlow(context: &context, rect: CGRect(x: cx - chestHalf - 8, y: scyeY - 10, width: (chestHalf + 8) * 2, height: 50), verdict: zoneVerdict(matching: ["Chest"]))
        drawZoneGlow(context: &context, rect: CGRect(x: cx + shoulderHalf, y: shoulderY + 10, width: sleeveOut + 22, height: sleeveLen), verdict: zoneVerdict(matching: ["Sleeve"]))

        let buildShirtPath: (CGFloat) -> Path = { ease in
            var p = Path()
            let sh = shoulderHalf + ease
            let ch = chestHalf + ease
            let waistH = ch * 0.92
            let cuffR = CGPoint(x: cx + sh + sleeveOut, y: shoulderY + sleeveLen)
            let cuffL = CGPoint(x: cx - sh - sleeveOut, y: shoulderY + sleeveLen)

            p.move(to: CGPoint(x: cx - neckHalf, y: topY))
            p.addLine(to: CGPoint(x: cx + neckHalf, y: topY))
            p.addLine(to: CGPoint(x: cx + sh, y: shoulderY))
            p.addLine(to: cuffR)
            p.addLine(to: CGPoint(x: cuffR.x - 22, y: cuffR.y + 4))
            p.addLine(to: CGPoint(x: cx + ch, y: scyeY))
            p.addQuadCurve(to: CGPoint(x: cx + ch * 0.96, y: hemY - 18), control: CGPoint(x: cx + waistH, y: topY + bodyLen * 0.56))
            p.addQuadCurve(to: CGPoint(x: cx, y: hemY), control: CGPoint(x: cx + ch * 0.55, y: hemY + 6))
            p.addQuadCurve(to: CGPoint(x: cx - ch * 0.96, y: hemY - 18), control: CGPoint(x: cx - ch * 0.55, y: hemY + 6))
            p.addQuadCurve(to: CGPoint(x: cx - ch, y: scyeY), control: CGPoint(x: cx - waistH, y: topY + bodyLen * 0.56))
            p.addLine(to: CGPoint(x: cuffL.x + 22, y: cuffL.y + 4))
            p.addLine(to: cuffL)
            p.addLine(to: CGPoint(x: cx - sh, y: shoulderY))
            p.closeSubpath()
            return p
        }

        let ease = buildShirtPath(8)
        context.fill(ease, with: .color(goldLine.opacity(0.06)))
        context.stroke(ease, with: .color(goldLine.opacity(0.45)), style: StrokeStyle(lineWidth: 0.95, dash: [4, 3]))

        let shirt = buildShirtPath(0)
        context.fill(shirt, with: .color(palette.surfaceElevated.opacity(palette.isDark ? 0.55 : 0.75)))
        context.stroke(shirt, with: .color(stoneInk), lineWidth: 1.65)

        var details = Path()
        details.move(to: CGPoint(x: cx - neckHalf, y: topY))
        details.addLine(to: CGPoint(x: cx - neckHalf - 10, y: topY + 22))
        details.addLine(to: CGPoint(x: cx, y: topY + 12))
        details.addLine(to: CGPoint(x: cx + neckHalf + 10, y: topY + 22))
        details.addLine(to: CGPoint(x: cx + neckHalf, y: topY))
        details.move(to: CGPoint(x: cx - shoulderHalf * 0.92, y: shoulderY + 14))
        details.addLine(to: CGPoint(x: cx + shoulderHalf * 0.92, y: shoulderY + 14))
        details.addRect(CGRect(x: cx - 5, y: topY + 12, width: 10, height: bodyLen - 16))
        let rCuff = CGPoint(x: cx + shoulderHalf + sleeveOut, y: shoulderY + sleeveLen)
        let lCuff = CGPoint(x: cx - shoulderHalf - sleeveOut, y: shoulderY + sleeveLen)
        details.move(to: CGPoint(x: rCuff.x - 4, y: rCuff.y - 20))
        details.addLine(to: CGPoint(x: rCuff.x - 25, y: rCuff.y - 15))
        details.move(to: CGPoint(x: lCuff.x + 4, y: lCuff.y - 20))
        details.addLine(to: CGPoint(x: lCuff.x + 25, y: lCuff.y - 15))

        context.stroke(details, with: .color(seamHairline), style: StrokeStyle(lineWidth: 0.95, dash: [4, 3]))

        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - shoulderHalf, y: topY - 22),
            to: CGPoint(x: cx + shoulderHalf, y: topY - 22),
            label: "YOKE \(formattedTape("shoulderMm", fallback: 465))",
            color: goldLine
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - chestHalf, y: scyeY + 16),
            to: CGPoint(x: cx + chestHalf, y: scyeY + 16),
            label: "CHEST \(formattedTape("chestMm", fallback: 1080))",
            color: goldLine
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx, y: topY - 6),
            to: CGPoint(x: cx + shoulderHalf + sleeveOut + 10, y: shoulderY + sleeveLen),
            label: "CB SLV \(formattedTape("sleeveMm", fallback: 865))",
            color: goldLine
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - shoulderHalf - sleeveOut - 20, y: topY),
            to: CGPoint(x: cx - shoulderHalf - sleeveOut - 20, y: hemY),
            label: "LEN \(formattedTape("lengthMm", fallback: 775))",
            color: goldLine
        )
    }

    // MARK: - 3. High-Rise Pleated Trouser Blueprint

    private func drawPleatedTrouserBlueprint(
        context: inout GraphicsContext,
        size: CGSize,
        stoneInk: Color,
        seamHairline: Color,
        goldLine: Color
    ) {
        let cx = size.width * 0.50
        let topY = max(78, size.height * 0.16)

        let waistHalf = 52 + normalized("waistMm") * 44
        let riseH = 66 + normalized("riseMm") * 38
        let thighW = 40 + normalized("thighMm") * 26
        let inseamH = 175 + normalized("inseamMm") * 74
        let hemW = 24 + normalized("hemMm") * 20

        let forkY = topY + riseH
        let hemY = forkY + inseamH
        let legSpread: CGFloat = 18

        drawZoneGlow(context: &context, rect: CGRect(x: cx - waistHalf - 8, y: topY - 4, width: (waistHalf + 8) * 2, height: 28), verdict: zoneVerdict(matching: ["Waist"]))
        drawZoneGlow(context: &context, rect: CGRect(x: cx - waistHalf * 0.6, y: topY + 18, width: waistHalf * 1.2, height: riseH - 12), verdict: zoneVerdict(matching: ["Rise"]))
        drawZoneGlow(context: &context, rect: CGRect(x: cx - waistHalf - 10, y: forkY - 8, width: thighW + 18, height: 48), verdict: zoneVerdict(matching: ["Thigh"]))
        drawZoneGlow(context: &context, rect: CGRect(x: cx + legSpread - 4, y: hemY - 26, width: hemW + 14, height: 32), verdict: zoneVerdict(matching: ["Hem"]))

        let buildTrouserPath: (CGFloat) -> Path = { ease in
            var p = Path()
            let wh = waistHalf + ease
            let tw = thighW + ease * 0.8
            let hw = hemW + ease * 0.6
            let hipOut = max(wh + 8, tw * 2.05)

            let leftOutHem = CGPoint(x: cx - legSpread - hw, y: hemY)
            let leftInHem = CGPoint(x: cx - legSpread, y: hemY)
            let rightInHem = CGPoint(x: cx + legSpread, y: hemY)
            let rightOutHem = CGPoint(x: cx + legSpread + hw, y: hemY)

            p.move(to: CGPoint(x: cx - wh, y: topY))
            p.addLine(to: CGPoint(x: cx + wh, y: topY))
            p.addQuadCurve(to: CGPoint(x: cx + legSpread + tw, y: forkY + 10), control: CGPoint(x: cx + hipOut, y: topY + riseH * 0.65))
            p.addLine(to: rightOutHem)
            p.addLine(to: rightInHem)
            p.addLine(to: CGPoint(x: cx, y: forkY))
            p.addLine(to: leftInHem)
            p.addLine(to: leftOutHem)
            p.addLine(to: CGPoint(x: cx - legSpread - tw, y: forkY + 10))
            p.addQuadCurve(to: CGPoint(x: cx - wh, y: topY), control: CGPoint(x: cx - hipOut, y: topY + riseH * 0.65))
            p.closeSubpath()
            return p
        }

        let ease = buildTrouserPath(7)
        context.fill(ease, with: .color(goldLine.opacity(0.06)))
        context.stroke(ease, with: .color(goldLine.opacity(0.45)), style: StrokeStyle(lineWidth: 0.95, dash: [4, 3]))

        let trouser = buildTrouserPath(0)
        context.fill(trouser, with: .color(palette.surfaceElevated.opacity(palette.isDark ? 0.55 : 0.75)))
        context.stroke(trouser, with: .color(stoneInk), lineWidth: 1.65)

        var details = Path()
        let bandY = topY + 18
        details.move(to: CGPoint(x: cx - waistHalf - 1, y: bandY))
        details.addLine(to: CGPoint(x: cx + waistHalf + 1, y: bandY))
        details.move(to: CGPoint(x: cx, y: topY))
        details.addLine(to: CGPoint(x: cx, y: forkY))
        details.move(to: CGPoint(x: cx + 10, y: bandY))
        details.addLine(to: CGPoint(x: cx + 10, y: forkY - 20))
        details.addQuadCurve(to: CGPoint(x: cx, y: forkY - 10), control: CGPoint(x: cx + 10, y: forkY - 10))

        let leftCreaseTop = CGPoint(x: cx - waistHalf * 0.48, y: bandY)
        let leftCreaseBot = CGPoint(x: cx - legSpread - hemW * 0.5, y: hemY)
        let rightCreaseTop = CGPoint(x: cx + waistHalf * 0.48, y: bandY)
        let rightCreaseBot = CGPoint(x: cx + legSpread + hemW * 0.5, y: hemY)
        details.move(to: leftCreaseTop)
        details.addLine(to: leftCreaseBot)
        details.move(to: CGPoint(x: leftCreaseTop.x - 10, y: bandY))
        details.addLine(to: CGPoint(x: leftCreaseTop.x - 7, y: bandY + 34))
        details.move(to: rightCreaseTop)
        details.addLine(to: rightCreaseBot)
        details.move(to: CGPoint(x: rightCreaseTop.x + 10, y: bandY))
        details.addLine(to: CGPoint(x: rightCreaseTop.x + 7, y: bandY + 34))
        details.move(to: CGPoint(x: cx - legSpread - hemW - 2, y: hemY - 14))
        details.addLine(to: CGPoint(x: cx - legSpread + 1, y: hemY - 14))
        details.move(to: CGPoint(x: cx + legSpread - 1, y: hemY - 14))
        details.addLine(to: CGPoint(x: cx + legSpread + hemW + 2, y: hemY - 14))

        context.stroke(details, with: .color(seamHairline), style: StrokeStyle(lineWidth: 0.95, dash: [4, 3]))

        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - waistHalf, y: topY - 18),
            to: CGPoint(x: cx + waistHalf, y: topY - 18),
            label: "WAIST \(formattedTape("waistMm", fallback: 865))",
            color: goldLine
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx + waistHalf + 26, y: topY),
            to: CGPoint(x: cx + waistHalf + 26, y: forkY),
            label: "RISE \(formattedTape("riseMm", fallback: 295))",
            color: goldLine
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - legSpread - thighW, y: forkY + 18),
            to: CGPoint(x: cx - 2, y: forkY + 18),
            label: "THIGH \(formattedTape("thighMm", fallback: 630))",
            color: goldLine
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - waistHalf - 34, y: forkY),
            to: CGPoint(x: cx - waistHalf - 34, y: hemY),
            label: "INSEAM \(formattedTape("inseamMm", fallback: 787))",
            color: goldLine
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx + legSpread, y: hemY + 18),
            to: CGPoint(x: cx + legSpread + hemW, y: hemY + 18),
            label: "HEM \(formattedTape("hemMm", fallback: 205))",
            color: goldLine
        )
    }

    // MARK: - 4. Welted Shoe Last — Plan + Lateral Profile Dual Blueprint

    private func drawWeltedShoeLastDualBlueprint(
        context: inout GraphicsContext,
        size: CGSize,
        stoneInk: Color,
        seamHairline: Color,
        goldLine: Color
    ) {
        let toeShapeLower = (targetLastSpec?.toeShape ?? "almond").lowercased()
        let chiselFactor: CGFloat = toeShapeLower.contains("chisel") || toeShapeLower.contains("square") ? 1.0 : (toeShapeLower.contains("almond") || toeShapeLower.contains("sleek") ? 0.55 : 0.15)
        let lastBallBonus = CGFloat((targetLastSpec?.ballWidthDeltaMm ?? 0.0) * 1.4)
        let lastInstepBonus = CGFloat((targetLastSpec?.instepHeightDeltaMm ?? 0.0) * 2.0)

        let planCx = size.width * 0.25
        let planTopY = max(86, size.height * 0.18)
        let planLen = 228 + normalized("footLengthMm") * 68
        let ballHalf = 36 + normalized("ballGirthMm") * 17 + lastBallBonus
        let heelHalf = 24 + normalized("heelWidthMm") * 11
        let planHeelY = planTopY + planLen
        let ballY = planTopY + planLen * 0.34
        let waistArchY = planTopY + planLen * 0.64

        let toeVerdict = zoneVerdict(matching: ["Toe Box"])
        let ballVerdict = zoneVerdict(matching: ["Forefoot / Ball", "Ball Width"])
        let instepVerdict = zoneVerdict(matching: ["Instep / Vamp", "Instep"])
        let heelVerdict = zoneVerdict(matching: ["Heel Cup"])

        drawZoneGlow(context: &context, rect: CGRect(x: planCx - ballHalf * 0.72, y: planTopY + 2, width: ballHalf * 1.44, height: planLen * 0.24), verdict: toeVerdict)
        drawZoneGlow(context: &context, rect: CGRect(x: planCx - ballHalf - 6, y: ballY - 22, width: (ballHalf + 6) * 2, height: 48), verdict: ballVerdict)
        drawZoneGlow(context: &context, rect: CGRect(x: planCx - ballHalf * 0.75, y: ballY + 26, width: ballHalf * 1.5, height: 46), verdict: instepVerdict)
        drawZoneGlow(context: &context, rect: CGRect(x: planCx - heelHalf - 6, y: planHeelY - 52, width: (heelHalf + 6) * 2, height: 50), verdict: heelVerdict)

        let buildPlanLast: (CGFloat) -> Path = { weltOutset in
            var p = Path()
            let bH = ballHalf + weltOutset
            let hH = heelHalf + weltOutset
            let tipHalf = mixCG(16, 8, chiselFactor) + weltOutset * 0.6

            p.move(to: CGPoint(x: planCx - tipHalf, y: planTopY + 6 - weltOutset))
            p.addQuadCurve(
                to: CGPoint(x: planCx + tipHalf, y: planTopY + 6 - weltOutset),
                control: CGPoint(x: planCx, y: planTopY - (1.0 - chiselFactor) * 9 - weltOutset)
            )
            p.addCurve(
                to: CGPoint(x: planCx + bH * 1.04, y: ballY + 8),
                control1: CGPoint(x: planCx + bH * 0.88, y: planTopY + 28),
                control2: CGPoint(x: planCx + bH * 1.06, y: ballY - 24)
            )
            p.addCurve(
                to: CGPoint(x: planCx + hH, y: planHeelY - 28),
                control1: CGPoint(x: planCx + bH * 0.92, y: waistArchY - 18),
                control2: CGPoint(x: planCx + hH * 1.05, y: waistArchY + 28)
            )
            p.addQuadCurve(
                to: CGPoint(x: planCx - hH, y: planHeelY - 28),
                control: CGPoint(x: planCx, y: planHeelY + 12 + weltOutset)
            )
            p.addCurve(
                to: CGPoint(x: planCx - bH * 0.96, y: ballY),
                control1: CGPoint(x: planCx - hH * 0.85, y: waistArchY + 24),
                control2: CGPoint(x: planCx - hH * 0.58, y: waistArchY - 20)
            )
            p.addCurve(
                to: CGPoint(x: planCx - tipHalf, y: planTopY + 6 - weltOutset),
                control1: CGPoint(x: planCx - bH * 0.98, y: ballY - 34),
                control2: CGPoint(x: planCx - tipHalf - 8, y: planTopY + 24)
            )
            p.closeSubpath()
            return p
        }

        // 360° Goodyear Welt Track in Brushed Champagne Gold
        let weltPath = buildPlanLast(6.5)
        context.stroke(weltPath, with: .color(goldLine.opacity(0.60)), style: StrokeStyle(lineWidth: 1.05, dash: [3, 3]))

        let planFeatherline = buildPlanLast(0)
        context.fill(planFeatherline, with: .color(palette.surfaceElevated.opacity(palette.isDark ? 0.55 : 0.75)))
        context.stroke(planFeatherline, with: .color(stoneInk), lineWidth: 1.65)

        var planDetails = Path()
        planDetails.move(to: CGPoint(x: planCx, y: planTopY - 12))
        planDetails.addLine(to: CGPoint(x: planCx, y: planHeelY + 14))
        planDetails.move(to: CGPoint(x: planCx - ballHalf * 0.84, y: planTopY + planLen * 0.22))
        planDetails.addQuadCurve(
            to: CGPoint(x: planCx + ballHalf * 0.88, y: planTopY + planLen * 0.23),
            control: CGPoint(x: planCx, y: planTopY + planLen * 0.20)
        )
        context.stroke(planDetails, with: .color(seamHairline), style: StrokeStyle(lineWidth: 0.95, dash: [4, 3]))

        let planTitle = context.resolve(
            Text("TOP PLAN · FEATHERLINE & 360° WELT")
                .font(AtelierTypography.folioIndex)
                .foregroundStyle(palette.inkTertiary)
        )
        context.draw(planTitle, at: CGPoint(x: planCx, y: size.height - 20), anchor: .center)

        drawTapeCallout(
            context: &context,
            from: CGPoint(x: planCx - ballHalf - 26, y: planTopY),
            to: CGPoint(x: planCx - ballHalf - 26, y: planHeelY),
            label: "LEN \(formattedTape("footLengthMm", fallback: 273))",
            color: goldLine
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: planCx - ballHalf, y: ballY),
            to: CGPoint(x: planCx + ballHalf, y: ballY),
            label: "BALL \(formattedTape("ballGirthMm", fallback: 248))",
            color: goldLine
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: planCx - heelHalf, y: planHeelY - 28),
            to: CGPoint(x: planCx + heelHalf, y: planHeelY - 28),
            label: "HEEL \(formattedTape("heelWidthMm", fallback: 66))",
            color: goldLine
        )

        // Lateral Profile View
        let profLeftX = size.width * 0.53
        let profLen = 215 + normalized("footLengthMm") * 64
        let profRightX = profLeftX + profLen
        let groundY = planHeelY - 12
        let instepConeH = 68 + normalized("instepGirthMm") * 26 + lastInstepBonus
        let toeBoxH = mixCG(27, 21, chiselFactor)
        let collarTopY = groundY - instepConeH - 42

        drawZoneGlow(context: &context, rect: CGRect(x: profLeftX - 4, y: groundY - toeBoxH - 14, width: profLen * 0.25, height: toeBoxH + 16), verdict: toeVerdict)
        drawZoneGlow(context: &context, rect: CGRect(x: profLeftX + profLen * 0.20, y: groundY - 38, width: profLen * 0.24, height: 38), verdict: ballVerdict)
        drawZoneGlow(context: &context, rect: CGRect(x: profLeftX + profLen * 0.32, y: groundY - instepConeH - 8, width: profLen * 0.28, height: 48), verdict: instepVerdict)
        drawZoneGlow(context: &context, rect: CGRect(x: profRightX - 54, y: groundY - 76, width: 56, height: 54), verdict: heelVerdict)

        var profilePath = Path()
        let toeTip = CGPoint(x: profLeftX, y: groundY - 11)
        profilePath.move(to: toeTip)
        profilePath.addQuadCurve(
            to: CGPoint(x: profLeftX + profLen * 0.34, y: groundY),
            control: CGPoint(x: profLeftX + profLen * 0.16, y: groundY + 1)
        )
        let heelBreastX = profRightX - 54
        profilePath.addCurve(
            to: CGPoint(x: heelBreastX, y: groundY - 18),
            control1: CGPoint(x: profLeftX + profLen * 0.52, y: groundY),
            control2: CGPoint(x: profLeftX + profLen * 0.64, y: groundY - 16)
        )
        profilePath.addLine(to: CGPoint(x: heelBreastX, y: groundY))
        profilePath.addLine(to: CGPoint(x: profRightX - 4, y: groundY))
        profilePath.addLine(to: CGPoint(x: profRightX - 2, y: groundY - 22))
        profilePath.addCurve(
            to: CGPoint(x: profRightX - 14, y: collarTopY + 12),
            control1: CGPoint(x: profRightX + 4, y: groundY - 48),
            control2: CGPoint(x: profRightX - 4, y: collarTopY + 34)
        )
        profilePath.addLine(to: CGPoint(x: profLeftX + profLen * 0.58, y: collarTopY))
        profilePath.addCurve(
            to: CGPoint(x: profLeftX + 16, y: groundY - toeBoxH),
            control1: CGPoint(x: profLeftX + profLen * 0.46, y: groundY - instepConeH),
            control2: CGPoint(x: profLeftX + profLen * 0.26, y: groundY - toeBoxH - 12)
        )
        profilePath.addQuadCurve(to: toeTip, control: CGPoint(x: profLeftX - 2, y: groundY - toeBoxH * 0.72))
        profilePath.closeSubpath()

        context.fill(profilePath, with: .color(palette.surfaceElevated.opacity(palette.isDark ? 0.55 : 0.75)))
        context.stroke(profilePath, with: .color(stoneInk), lineWidth: 1.65)

        var profDetails = Path()
        profDetails.move(to: CGPoint(x: profLeftX + 2, y: groundY - 15))
        profDetails.addQuadCurve(
            to: CGPoint(x: profRightX - 3, y: groundY - 23),
            control: CGPoint(x: profLeftX + profLen * 0.45, y: groundY - 5)
        )
        profDetails.move(to: CGPoint(x: profLeftX + profLen * 0.56, y: collarTopY + 16))
        profDetails.addQuadCurve(
            to: CGPoint(x: profLeftX + profLen * 0.44, y: groundY - 12),
            control: CGPoint(x: profLeftX + profLen * 0.42, y: groundY - instepConeH * 0.6)
        )
        context.stroke(profDetails, with: .color(seamHairline), style: StrokeStyle(lineWidth: 0.95, dash: [4, 3]))

        let profTitle = context.resolve(
            Text("LATERAL PROFILE · VAMP CONE & HEEL COUNTER")
                .font(AtelierTypography.folioIndex)
                .foregroundStyle(palette.inkTertiary)
        )
        context.draw(profTitle, at: CGPoint(x: profLeftX + profLen * 0.5, y: size.height - 20), anchor: .center)

        drawTapeCallout(
            context: &context,
            from: CGPoint(x: profLeftX + profLen * 0.43, y: groundY - 4),
            to: CGPoint(x: profLeftX + profLen * 0.43, y: groundY - instepConeH + 2),
            label: "INSTEP \(formattedTape("instepGirthMm", fallback: 252))",
            color: goldLine
        )
    }

    private func mixCG(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * min(max(t, 0), 1)
    }
}

#if canImport(RiveRuntime)
private struct RiveBlueprintRuntimeBridgeView: View {
    let artboardName: String
    let stateMachineName: String
    let dimensions: [FitBlueprintDimensionSpec]
    let valuesMm: [String: Float]

    var body: some View {
        let vm = RiveViewModel(
            fileName: "atelier_fit_blueprints",
            stateMachineName: stateMachineName,
            artboardName: artboardName
        )
        vm.view()
            .onAppear {
                pushInputs(to: vm)
            }
            .onChange(of: valuesMm) { _, _ in
                pushInputs(to: vm)
            }
    }

    private func pushInputs(to vm: RiveViewModel) {
        for dim in dimensions {
            let val = Double(valuesMm[dim.key] ?? dim.defaultMm)
            vm.setInput(dim.riveInputName, value: val)
        }
    }
}
#endif
