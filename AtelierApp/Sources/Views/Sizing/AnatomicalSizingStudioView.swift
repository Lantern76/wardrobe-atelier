import SwiftUI
import AppKit
import UniformTypeIdentifiers
#if canImport(AtelierCore)
import AtelierCore
#endif
#if canImport(RiveRuntime)
import RiveRuntime
#endif

// MARK: - Blueprint Archetypes & JSON Specification Models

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
        case .tailoredJacket: return "briefcase.fill"
        case .dressShirt: return "tshirt.fill"
        case .pleatedTrouser: return "rectangle.split.2x1.fill"
        case .weltedShoeLast: return "shoe.2.fill"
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
        schemaVersion: "2.0.0",
        engine: "AtelierChalkParametricVectorAndRiveBridge",
        archetypes: [
            FitBlueprintArchetypeSpec(
                id: "tailored_jacket",
                title: "Tailored Jacket",
                subtitle: "Single-breasted structured lounge coat · Savile Row chalk block",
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
                subtitle: "High-rise double-pleat tailored trouser · 1.75\" turn-up cuff",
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
                subtitle: "Northampton Goodyear-welted Plan + Lateral Profile dual last study",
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

            // Double flat/half measurements into full circumference for chest, waist, and thigh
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
                // Convert full hem circumference to flat hem width
                mm *= 0.5
            }

            // Convert shirt outer crown-to-cuff (~640mm) to CB-to-cuff (~865mm) when analyzing Dress Shirt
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
            // Heuristic unit inference from value magnitude
            if rawValue >= 180 {
                return rawValue // Already in mm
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

// MARK: - Anatomical Sizing & Heritage Last Geometry Studio View

public struct AnatomicalSizingStudioView: View {
    @ObservedObject public var store: AtelierStore
    @Environment(\.atelierPalette) private var palette

    @State private var selectedArchetype: FitBlueprintArchetypeId = .tailoredJacket
    @State private var activeProfileId: String? = nil
    @State private var displayInches: Bool = false

    // Live 120fps Morphing Blueprint Inputs (in millimeters)
    @State private var dimensionValuesMm: [String: Float] = [:]
    @State private var profileLabelDraft: String = "Bespoke Tailoring Block"
    @State private var profileValueDraft: String = "40R / EU 50"
    @State private var profileNoteDraft: String = ""

    // Fiducial Flat-Lay Calibration State
    @State private var fiducialStandard: FiducialCalibrationStandard = .isoId1Card
    @State private var isFlatLayImporterPresented: Bool = false
    @State private var isFlatLayDropTargeted: Bool = false
    @State private var isMeasuringFlatLay: Bool = false
    @State private var lastFlatLayResult: FlatLayMeasurementResult? = nil
    @State private var flatLayErrorText: String? = nil

    // Cross-Brand Heritage Last Translation Graph State
    @State private var benchmarkLastId: String = "alden-barrie"
    @State private var benchmarkShoeSizeLabel: String = "US 9 D"
    @State private var targetLastId: String = "eg-82"
    @State private var includeFootScanInPrediction: Bool = true

    // Retailer Size-Chart Paste & Comparison State
    @State private var retailerChartRawText: String = ""

    public init(store: AtelierStore) {
        self.store = store
    }

    private var activeArchetypeSpec: FitBlueprintArchetypeSpec {
        FitBlueprintCatalogLoader.spec(for: selectedArchetype)
    }

    private var availableHeritageLasts: [LastGeometrySpec] {
        if !store.heritageLasts.isEmpty {
            return store.heritageLasts
        }
        return Self.fallbackHeritageLasts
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

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                studioTopHeaderBar
                savedProfilesStrip
                mainBlueprintAndControlsSplit
                fiducialFlatLayCalibrationCard

                if selectedArchetype == .weltedShoeLast {
                    heritageLastTranslationCard
                } else {
                    retailerSizeChartAnalyzerCard
                }

                // Keep both cross-brand last graph and retailer size-chart analyzer reachable in 1 click
                if selectedArchetype == .weltedShoeLast {
                    retailerSizeChartAnalyzerCard
                } else {
                    heritageLastTranslationCard
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
        }
        .onAppear {
            initializeInitialBlueprintState()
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

    // MARK: - Top Studio Header & Archetype Selector

    private var studioTopHeaderBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("BESPOKE PATTERNMAKER & HERITAGE LAST STUDIO")
                    .font(AtelierTypography.sectionEyebrow)
                    .tracking(0.7)
                    .foregroundStyle(palette.accentLeather)

                Text("Anatomical Chalk-on-Linen Fit Blueprints")
                    .font(AtelierTypography.editorialTitle)
                    .foregroundStyle(palette.inkPrimary)
            }

            Spacer()

            // Archetype Segmented Tabs
            HStack(spacing: 4) {
                ForEach(FitBlueprintArchetypeId.allCases) { arch in
                    let isSelected = selectedArchetype == arch
                    Button {
                        switchToArchetype(arch)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: arch.sfSymbol)
                                .font(.system(size: 11, weight: .semibold))
                            Text(arch.shortTabTitle)
                                .font(AtelierTypography.captionMedium)
                        }
                        .foregroundStyle(isSelected ? palette.canvas : palette.inkPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6.5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isSelected ? palette.inkPrimary : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderHairline, lineWidth: 1))

            // Millimeter / Inch Toggle
            Button {
                displayInches.toggle()
                AtelierHaptics.drawerTransition()
            } label: {
                Text(displayInches ? "INCHES (in)" : "MILLIMETERS (mm)")
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderStrong, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Saved Vault Sizing Profiles Strip

    private var savedProfilesStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Button {
                    startNewBlueprintProfile(for: selectedArchetype)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.accentLeather)
                        Text("New \(selectedArchetype.shortTabTitle) Block")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(activeProfileId == nil ? palette.accentLeather.opacity(0.14) : palette.surfaceInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(activeProfileId == nil ? palette.accentLeather : palette.borderHairline, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                ForEach(store.sizes, id: \.id) { profile in
                    let isSelected = activeProfileId == profile.id
                    Button {
                        loadSizingProfile(profile)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: FitBlueprintArchetypeId.infer(from: profile.category).sfSymbol)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(isSelected ? palette.accentLeather : palette.inkSecondary)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(profile.label)
                                    .font(AtelierTypography.captionMedium)
                                    .foregroundStyle(palette.inkPrimary)
                                Text(profile.value)
                                    .font(AtelierTypography.monoSmall)
                                    .foregroundStyle(palette.inkSecondary)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(isSelected ? palette.surfaceElevated : palette.surfaceInset)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(isSelected ? palette.accentLeather : palette.borderHairline, lineWidth: isSelected ? 1.4 : 1.0)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Split Drafting Platen & 120fps Tailor's-Tape Controls

    private var mainBlueprintAndControlsSplit: some View {
        HStack(alignment: .top, spacing: 18) {
            // Left: 120fps Chalk-on-Linen Blueprint Platen (+ RiveRuntime bridge when linked)
            VStack(alignment: .leading, spacing: 10) {
                ChalkOnLinenBlueprintPlatenView(
                    archetype: selectedArchetype,
                    spec: activeArchetypeSpec,
                    dimensionsMm: dimensionValuesMm,
                    displayInches: displayInches,
                    targetLastSpec: activeTargetLastSpec,
                    zoneAssessments: activeBlueprintZoneAssessments
                )
                .frame(minHeight: 456)

                fitZoneLegendBar
            }
            .frame(maxWidth: .infinity)

            // Right: Live Morphing Sliders, Millimeter/Inch Numeric Fields & Vault Persistence
            blueprintDimensionInspectorPanel
                .frame(width: 356)
        }
    }

    private var fitZoneLegendBar: some View {
        HStack(spacing: 14) {
            zoneLegendDot(
                label: "Tight / Restricted Ease",
                color: FitZonePalette.color(for: .tight, palette: palette)
            )
            zoneLegendDot(
                label: "Tailored Ideal",
                color: FitZonePalette.color(for: .tailoredIdeal, palette: palette)
            )
            zoneLegendDot(
                label: "Generous / Relaxed Drape",
                color: FitZonePalette.color(for: .relaxedLoose, palette: palette)
            )
            Spacer()
            Text("Engine: \(FitBlueprintCatalogLoader.sharedCatalog.engine)")
                .font(AtelierTypography.monoSmall)
                .foregroundStyle(palette.inkTertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9).fill(palette.surfaceInset))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.borderHairline, lineWidth: 1))
    }

    private func zoneLegendDot(label: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(AtelierTypography.microBadge)
                .foregroundStyle(palette.inkSecondary)
        }
    }

    // MARK: - Right-Side Tailor's-Tape Slider & Numeric Inspector

    private var blueprintDimensionInspectorPanel: some View {
        let spec = activeArchetypeSpec

        return VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 2) {
                Text(spec.title)
                    .font(AtelierTypography.cardTitle)
                    .foregroundStyle(palette.inkPrimary)
                Text(spec.subtitle)
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)
            }

            VStack(spacing: 8) {
                compactTextField(title: "Profile Label", text: $profileLabelDraft, placeholder: "e.g. Savile Lounge Coat")
                compactTextField(title: "Stamped Size / Fit", text: $profileValueDraft, placeholder: spec.defaultSizeValue)
            }

            Divider().overlay(palette.borderHairline)

            Text("TAILOR'S-TAPE DIMENSIONS (120FPS MORPH)")
                .font(AtelierTypography.sectionEyebrow)
                .tracking(0.5)
                .foregroundStyle(palette.inkSecondary)

            VStack(spacing: 11) {
                ForEach(spec.dimensions) { dim in
                    dimensionControlRow(for: dim)
                }
            }

            compactTextField(title: "Tailor & Alteration Notes", text: $profileNoteDraft, placeholder: "e.g. 1.75\" cuff, high armscye")

            Divider().overlay(palette.borderHairline)

            HStack(spacing: 8) {
                if let existingId = activeProfileId {
                    Button {
                        store.deleteSizingProfile(id: existingId)
                        startNewBlueprintProfile(for: selectedArchetype)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.dangerCrimson)
                            .frame(width: 32, height: 32)
                            .background(RoundedRectangle(cornerRadius: 8).fill(palette.dangerCrimson.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                    .help("Delete this saved sizing profile")
                }

                Button {
                    resetActiveArchetypeDefaults()
                } label: {
                    Text("Reset Block")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderHairline, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    persistCurrentSizingProfile()
                } label: {
                    Label(activeProfileId == nil ? "Save Blueprint" : "Update Blueprint", systemImage: "checkmark.seal.fill")
                        .font(AtelierTypography.bodySemibold)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.accentLeather))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .atelierCard(cornerRadius: 14)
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
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.accentNavy)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 54)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(palette.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(palette.borderHairline, lineWidth: 0.8))

                    Text(displayInches ? "in" : "mm")
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.inkTertiary)
                }
            }

            HStack(spacing: 8) {
                Slider(
                    value: sliderBinding,
                    in: Double(dim.minMm)...Double(dim.maxMm)
                )
                .tint(palette.accentLeather)

                Text(displayInches ? String(format: "%.0fmm", currentMm) : String(format: "%.1f\"", currentMm / 25.4))
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.inkTertiary)
                    .frame(width: 48, alignment: .trailing)
            }
        }
    }

    private func compactTextField(title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(AtelierTypography.microBadge)
                .foregroundStyle(palette.inkSecondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(AtelierTypography.body)
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(palette.borderHairline, lineWidth: 1))
        }
    }

    // MARK: - Fiducial Camera Flat-Lay Millimeter Measurement Panel

    private var fiducialFlatLayCalibrationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("FIDUCIAL CAMERA FLAT-LAY MEASUREMENT (±2 MM CALIBRATION)")
                        .font(AtelierTypography.sectionEyebrow)
                        .tracking(0.6)
                        .foregroundStyle(palette.accentLeather)

                    Text("Place an ISO ID-1 credit/business card (85.60 × 53.98 mm) or A4 sheet (210 × 297 mm) beside a flat-lay garment and drop the photo here.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }

                Spacer()

                Picker("Calibration Fiducial", selection: $fiducialStandard) {
                    Text("ISO ID-1 Card (85.6 × 54.0 mm)").tag(FiducialCalibrationStandard.isoId1Card)
                    Text("ISO A4 Sheet (210 × 297 mm)").tag(FiducialCalibrationStandard.isoA4Sheet)
                }
                .frame(width: 245)

                Button {
                    isFlatLayImporterPresented = true
                } label: {
                    Label(isMeasuringFlatLay ? "Calibrating…" : "Measure Flat-Lay Photo…", systemImage: "viewfinder.rectangular")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7.5)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.accentNavy))
                }
                .buttonStyle(.plain)
                .disabled(isMeasuringFlatLay)
            }

            if let result = lastFlatLayResult {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(palette.statusEmerald)

                    Text(
                        String(
                            format: "Calibrated Span: Width %.0f mm (%.1f\") × Length %.0f mm (%.1f\") · Scale %.2f px/mm · Confidence %.0f%%",
                            result.garmentWidthMm,
                            result.garmentWidthMm / 25.4,
                            result.garmentLengthMm,
                            result.garmentLengthMm / 25.4,
                            result.pixelsPerMillimeter,
                            result.fiducialConfidence * 100.0
                        )
                    )
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.inkPrimary)

                    Spacer()

                    Button {
                        applyFlatLayResultToActiveBlueprint(result)
                    } label: {
                        Label("Apply to \(selectedArchetype.shortTabTitle) Blueprint", systemImage: "arrow.up.doc.on.clipboard")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(palette.statusEmerald))
                    }
                    .buttonStyle(.plain)
                }
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 9).fill(palette.statusEmerald.opacity(0.10)))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.statusEmerald.opacity(0.32), lineWidth: 1))
            }

            if let err = flatLayErrorText {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(palette.dangerCrimson)
                    Text(err)
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkPrimary)
                    Spacer()
                    Button("Dismiss") { flatLayErrorText = nil }
                        .buttonStyle(.plain)
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkSecondary)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 9).fill(palette.dangerCrimson.opacity(0.10)))
            }
        }
        .padding(16)
        .atelierCard(cornerRadius: 14, isHighlighted: isFlatLayDropTargeted)
        .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: $isFlatLayDropTargeted) { providers in
            handleFlatLayDrop(providers)
        }
    }

    // MARK: - Cross-Brand Heritage Last Translation Graph (All 12 Benchmade Lasts)

    private var heritageLastTranslationCard: some View {
        let lasts = availableHeritageLasts
        let prediction = liveLastPrediction

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("CROSS-BRAND HERITAGE LAST TRANSLATION GRAPH (12 BENCHMADE LASTS)")
                        .font(AtelierTypography.sectionEyebrow)
                        .tracking(0.6)
                        .foregroundStyle(palette.accentLeather)

                    Text("Translate your owned benchmark last across Northampton, New England, and Pacific Northwest makers with live Plan + Profile zone geometry.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }

                Spacer()

                Toggle("Fuse Blueprint Foot Length & Ball Girth", isOn: $includeFootScanInPrediction)
                    .toggleStyle(.switch)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkSecondary)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Owned Benchmark Last")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkSecondary)
                    Picker("", selection: $benchmarkLastId) {
                        ForEach(lasts, id: \.lastId) { spec in
                            Text("\(spec.maker) · \(spec.lastName) (\(spec.toeShape))").tag(spec.lastId)
                        }
                    }
                    .labelsHidden()
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Benchmark Stamped Size")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkSecondary)
                    TextField("US 9 D or UK 8.5 E", text: $benchmarkShoeSizeLabel)
                        .textFieldStyle(.plain)
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(palette.borderHairline, lineWidth: 1))
                }
                .frame(width: 175)

                Image(systemName: "arrow.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(palette.accentLeather)
                    .padding(.top, 16)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Target Maker & Last")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkSecondary)
                    Picker("", selection: $targetLastId) {
                        ForEach(lasts, id: \.lastId) { spec in
                            Text("\(spec.maker) · \(spec.lastName) (\(spec.toeShape))").tag(spec.lastId)
                        }
                    }
                    .labelsHidden()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Interactive 12-Last Quick Selector Matrix
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(lasts, id: \.lastId) { spec in
                        let isTarget = spec.lastId == targetLastId
                        Button {
                            targetLastId = spec.lastId
                            if selectedArchetype != .weltedShoeLast {
                                switchToArchetype(.weltedShoeLast)
                            } else {
                                AtelierHaptics.drawerTransition()
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(spec.maker.uppercased())
                                    .font(AtelierTypography.monoSmall)
                                    .foregroundStyle(isTarget ? palette.accentLeather : palette.inkTertiary)
                                Text("\(spec.lastName) Last")
                                    .font(AtelierTypography.captionMedium)
                                    .foregroundStyle(palette.inkPrimary)
                                Text(spec.toeShape)
                                    .font(AtelierTypography.microBadge)
                                    .foregroundStyle(palette.inkSecondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(isTarget ? palette.accentLeather.opacity(0.14) : palette.surfaceInset)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(isTarget ? palette.accentLeather : palette.borderHairline, lineWidth: isTarget ? 1.35 : 1.0)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let pred = prediction {
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("RECOMMENDED STAMPED SIZE")
                            .font(AtelierTypography.sectionEyebrow)
                            .foregroundStyle(palette.inkSecondary)
                        Text(pred.recommendedSizeLabel)
                            .font(AtelierTypography.kpiMetric)
                            .foregroundStyle(palette.inkPrimary)
                        Text(String(format: "Translation Confidence %.0f%%", pred.confidenceScore * 100.0))
                            .font(AtelierTypography.monoSmall)
                            .foregroundStyle(palette.statusEmerald)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 11).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(palette.borderStrong, lineWidth: 1))

                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(pred.zones, id: \.zoneName) { zone in
                            fitZoneAssessmentBadgeCard(zone: zone)
                        }
                    }
                }
            }
        }
        .padding(18)
        .atelierCard(cornerRadius: 14)
    }

    // MARK: - Paste Watchlist / Retailer Size-Chart Analyzer Card

    private var retailerSizeChartAnalyzerCard: some View {
        let parsedZones = RetailerSizeChartAnalyzer.analyze(
            rawText: retailerChartRawText,
            archetype: selectedArchetype == .weltedShoeLast ? .tailoredJacket : selectedArchetype,
            benchmarkValuesMm: dimensionValuesMm
        )

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("PASTE WATCHLIST / RETAILER SIZE CHART ANALYZER")
                        .font(AtelierTypography.sectionEyebrow)
                        .tracking(0.6)
                        .foregroundStyle(palette.accentLeather)

                    Text("Paste any online menswear size row (cm, mm, or inches — flat pit-to-pit or full circumference) to highlight Tight / Ideal / Generous zones directly on the blueprint.")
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
                    Label("Paste Clipboard", systemImage: "doc.on.clipboard")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6.5)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderStrong, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    retailerChartRawText = Self.sampleRetailerRow(for: selectedArchetype)
                    if selectedArchetype == .weltedShoeLast {
                        switchToArchetype(.tailoredJacket)
                    }
                    AtelierHaptics.drawerTransition()
                } label: {
                    Text("Load Sample Spec")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.accentNavy)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6.5)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.accentNavy.opacity(0.10)))
                }
                .buttonStyle(.plain)

                if !retailerChartRawText.isEmpty {
                    Button("Clear") {
                        retailerChartRawText = ""
                    }
                    .buttonStyle(.plain)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkTertiary)
                }
            }

            TextEditor(text: $retailerChartRawText)
                .font(AtelierTypography.mono(size: 12, weight: .regular))
                .scrollContentBackground(.hidden)
                .foregroundStyle(palette.inkPrimary)
                .padding(10)
                .frame(height: 68)
                .background(RoundedRectangle(cornerRadius: 9).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.borderHairline, lineWidth: 1))

            if !parsedZones.isEmpty {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 220, maximum: 340), spacing: 10)],
                    spacing: 10
                ) {
                    ForEach(parsedZones, id: \.zoneName) { zone in
                        fitZoneAssessmentBadgeCard(zone: zone)
                    }
                }
            }
        }
        .padding(18)
        .atelierCard(cornerRadius: 14)
    }

    private func fitZoneAssessmentBadgeCard(zone: FitZoneAssessment) -> some View {
        let tint = FitZonePalette.color(for: zone.verdict, palette: palette)
        let verdictLabel = FitZonePalette.label(for: zone.verdict)

        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(zone.zoneName)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Text(String(format: "%+.1f mm · %@", zone.deltaMm, verdictLabel))
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(tint)
            }

            Text(zone.note)
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)
                .lineLimit(2)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9).fill(tint.opacity(palette.isDark ? 0.14 : 0.09)))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(tint.opacity(0.38), lineWidth: 1))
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
            benchmarkShoeSizeLabel = profile.value.replacingOccurrences(of: "(Sample)", with: "").trimmingCharacters(in: .whitespaces)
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
        LastGeometrySpec(lastId: "alden-grant", maker: "Alden", lastName: "Grant", toeShape: "Classic Tailored Almond", toeBoxAllowanceMm: 15.4, ballWidthDeltaMm: 0.4, instepHeightDeltaMm: 0.3, heelCupDeltaMm: 0.0, ukToUsOffset: 1.0),
        LastGeometrySpec(lastId: "cj-325", maker: "Crockett & Jones", lastName: "325", toeShape: "Rounded Country", toeBoxAllowanceMm: 16.2, ballWidthDeltaMm: 1.6, instepHeightDeltaMm: 1.2, heelCupDeltaMm: 0.8, ukToUsOffset: 1.0),
        LastGeometrySpec(lastId: "cj-348", maker: "Crockett & Jones", lastName: "348", toeShape: "Elongated Chiselled", toeBoxAllowanceMm: 18.4, ballWidthDeltaMm: -1.2, instepHeightDeltaMm: -0.6, heelCupDeltaMm: -0.3, ukToUsOffset: 1.0),
        LastGeometrySpec(lastId: "cj-375", maker: "Crockett & Jones", lastName: "375", toeShape: "Sculpted Heel Country Round", toeBoxAllowanceMm: 16.2, ballWidthDeltaMm: 1.5, instepHeightDeltaMm: 1.0, heelCupDeltaMm: -0.8, ukToUsOffset: 1.0),
        LastGeometrySpec(lastId: "eg-202", maker: "Edward Green", lastName: "202", toeShape: "Classic Soft English Round", toeBoxAllowanceMm: 15.2, ballWidthDeltaMm: 0.6, instepHeightDeltaMm: 0.5, heelCupDeltaMm: -0.4, ukToUsOffset: 0.5),
        LastGeometrySpec(lastId: "eg-82", maker: "Edward Green", lastName: "82", toeShape: "Refined Jermyn Almond", toeBoxAllowanceMm: 15.8, ballWidthDeltaMm: -0.8, instepHeightDeltaMm: -0.6, heelCupDeltaMm: -0.6, ukToUsOffset: 0.5),
        LastGeometrySpec(lastId: "jl-7000", maker: "John Lobb", lastName: "7000", toeShape: "Parisian Sleek Almond", toeBoxAllowanceMm: 15.6, ballWidthDeltaMm: -0.4, instepHeightDeltaMm: -0.3, heelCupDeltaMm: -0.5, ukToUsOffset: 1.0),
        LastGeometrySpec(lastId: "paraboot-marche", maker: "Paraboot", lastName: "Marche", toeShape: "Generous Norwegian Apron", toeBoxAllowanceMm: 17.0, ballWidthDeltaMm: 3.0, instepHeightDeltaMm: 2.6, heelCupDeltaMm: 1.4, ukToUsOffset: 1.0),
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

        let isUsMaker = targetSpec.maker == "Alden"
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

// MARK: - Fit Zone Verdict Color & Label Mapping

private enum FitZonePalette {
    static func color(for verdict: FitZoneVerdict, palette: AtelierPalette) -> Color {
        switch verdict {
        case .tight:
            // Terracotta Warning
            return OklchColorEngine.displayP3Color(l: palette.isDark ? 0.67 : 0.56, c: 0.160, hDegrees: 30)
        case .tailoredIdeal:
            // Tailored Emerald / Brass
            return palette.statusEmerald
        case .relaxedLoose:
            // Savile Navy
            return palette.accentNavy
        }
    }

    static func label(for verdict: FitZoneVerdict) -> String {
        switch verdict {
        case .tight: return "Tight"
        case .tailoredIdeal: return "Ideal"
        case .relaxedLoose: return "Generous"
        }
    }
}

// MARK: - 120fps Chalk-on-Linen Parametric Vector Blueprint Platen (+ Optional RiveRuntime Hook)

private struct ChalkOnLinenBlueprintPlatenView: View {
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
            return String(format: "%.1f\"", mm / 25.4)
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
        let boardBg = palette.isDark
            ? OklchColorEngine.displayP3Color(l: 0.185, c: 0.022, hDegrees: 252)
            : OklchColorEngine.displayP3Color(l: 0.945, c: 0.015, hDegrees: 84)
        let chalkPrimary = palette.isDark
            ? Color(.displayP3, red: 0.95, green: 0.94, blue: 0.90)
            : OklchColorEngine.displayP3Color(l: 0.25, c: 0.045, hDegrees: 252)
        let chalkSecondary = chalkPrimary.opacity(0.42)
        let brassTape = OklchColorEngine.displayP3Color(l: palette.isDark ? 0.78 : 0.54, c: 0.130, hDegrees: 72)

        ZStack(alignment: .topLeading) {
            boardBg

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
                drawDraftingLinenGrid(context: &context, size: size, chalk: chalkPrimary)

                switch archetype {
                case .tailoredJacket:
                    drawTailoredJacketBlueprint(
                        context: &context,
                        size: size,
                        chalk: chalkPrimary,
                        constructionChalk: chalkSecondary,
                        brassTape: brassTape
                    )
                case .dressShirt:
                    drawDressShirtBlueprint(
                        context: &context,
                        size: size,
                        chalk: chalkPrimary,
                        constructionChalk: chalkSecondary,
                        brassTape: brassTape
                    )
                case .pleatedTrouser:
                    drawPleatedTrouserBlueprint(
                        context: &context,
                        size: size,
                        chalk: chalkPrimary,
                        constructionChalk: chalkSecondary,
                        brassTape: brassTape
                    )
                case .weltedShoeLast:
                    drawWeltedShoeLastDualBlueprint(
                        context: &context,
                        size: size,
                        chalk: chalkPrimary,
                        constructionChalk: chalkSecondary,
                        brassTape: brassTape
                    )
                }
            }

            // Corner Bespoke Patternmaker Stamp
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("SAVILE ROW CHALK BLOCK · \(spec.title.uppercased())")
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(chalkPrimary.opacity(0.82))
                    Text(
                        archetype == .weltedShoeLast
                            ? "DUAL ORTHOGRAPHIC STUDY · TOP PLAN & LATERAL PROFILE\(targetLastSpec.map { " · \($0.maker.uppercased()) \($0.lastName.uppercased())" } ?? "")"
                            : "LIVE 120FPS PARAMETRIC PATTERN BLOCK · TRANSLUCENT EASE HALO"
                    )
                    .font(AtelierTypography.microBadge)
                    .foregroundStyle(chalkPrimary.opacity(0.55))
                }

                Spacer()

                Text(displayInches ? "SCALE: IMPERIAL INCH" : "SCALE: METRIC MM")
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(brassTape)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(brassTape.opacity(0.14)))
            }
            .padding(14)
            .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palette.borderStrong, lineWidth: 1.2)
        )
    }

    // MARK: - Drafting Grid & Tailor's-Tape Arrow Primitives

    private func drawDraftingLinenGrid(context: inout GraphicsContext, size: CGSize, chalk: Color) {
        let minorStep: CGFloat = 20
        let majorStep: CGFloat = 100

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
        context.stroke(minorPath, with: .color(chalk.opacity(0.055)), lineWidth: 0.6)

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
        context.stroke(majorPath, with: .color(chalk.opacity(0.11)), lineWidth: 0.85)
    }

    private func drawZoneGlow(
        context: inout GraphicsContext,
        rect: CGRect,
        verdict: FitZoneVerdict?
    ) {
        guard let verdict = verdict else { return }
        let color = FitZonePalette.color(for: verdict, palette: palette)
        let ellipse = Path(ellipseIn: rect)
        context.fill(ellipse, with: .color(color.opacity(0.24)))
        context.stroke(
            ellipse,
            with: .color(color.opacity(0.75)),
            style: StrokeStyle(lineWidth: 1.3, dash: [4, 3])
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
        context.stroke(line, with: .color(color.opacity(0.88)), lineWidth: 1.25)

        let angle = atan2(p2.y - p1.y, p2.x - p1.x)
        let headLen: CGFloat = 6.5
        let headSpread: CGFloat = 0.46

        var heads = Path()
        heads.move(to: p1)
        heads.addLine(to: CGPoint(x: p1.x + headLen * cos(angle + headSpread), y: p1.y + headLen * sin(angle + headSpread)))
        heads.move(to: p1)
        heads.addLine(to: CGPoint(x: p1.x + headLen * cos(angle - headSpread), y: p1.y + headLen * sin(angle - headSpread)))

        heads.move(to: p2)
        heads.addLine(to: CGPoint(x: p2.x - headLen * cos(angle + headSpread), y: p2.y - headLen * sin(angle + headSpread)))
        heads.move(to: p2)
        heads.addLine(to: CGPoint(x: p2.x - headLen * cos(angle - headSpread), y: p2.y - headLen * sin(angle - headSpread)))

        // End witness ticks
        let nx = -sin(angle) * 5.0
        let ny = cos(angle) * 5.0
        heads.move(to: CGPoint(x: p1.x - nx, y: p1.y - ny))
        heads.addLine(to: CGPoint(x: p1.x + nx, y: p1.y + ny))
        heads.move(to: CGPoint(x: p2.x - nx, y: p2.y - ny))
        heads.addLine(to: CGPoint(x: p2.x + nx, y: p2.y + ny))
        context.stroke(heads, with: .color(color), lineWidth: 1.2)

        let mid = CGPoint(x: (p1.x + p2.x) * 0.5, y: (p1.y + p2.y) * 0.5)
        let pillW = CGFloat(max(58, label.count * 7 + 12))
        let pillRect = CGRect(x: mid.x - pillW * 0.5, y: mid.y - 9.5, width: pillW, height: 19)
        let pillBg = palette.isDark
            ? Color(.displayP3, red: 0.13, green: 0.15, blue: 0.21).opacity(0.94)
            : Color(.displayP3, red: 0.98, green: 0.97, blue: 0.94).opacity(0.95)
        context.fill(Path(roundedRect: pillRect, cornerRadius: 5), with: .color(pillBg))
        context.stroke(Path(roundedRect: pillRect, cornerRadius: 5), with: .color(color.opacity(0.65)), lineWidth: 0.9)

        let resolvedText = context.resolve(
            Text(label)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(color)
        )
        context.draw(resolvedText, at: mid, anchor: .center)
    }

    // MARK: - 1. Tailored Jacket Blueprint

    private func drawTailoredJacketBlueprint(
        context: inout GraphicsContext,
        size: CGSize,
        chalk: Color,
        constructionChalk: Color,
        brassTape: Color
    ) {
        let cx = size.width * 0.50
        let topY = max(78, size.height * 0.17)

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

        // Fit Zone Halos (Retailer Chart Comparator)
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
            // Right shoulder + roped sleeve
            p.addLine(to: CGPoint(x: cx + sh, y: shoulderY))
            p.addQuadCurve(to: cuffEndRight, control: CGPoint(x: cx + sh + sleeveSpread * 0.72, y: shoulderY + sleeveLen * 0.45))
            p.addLine(to: CGPoint(x: cuffEndRight.x - cuffW, y: cuffEndRight.y - 5))
            p.addLine(to: CGPoint(x: cx + ch, y: scyeY))
            // Right torso suppression & skirt flare
            p.addCurve(
                to: CGPoint(x: cx + hipH, y: hemY - 10),
                control1: CGPoint(x: cx + wh, y: waistY),
                control2: CGPoint(x: cx + hipH, y: waistY + 46)
            )
            // Rounded bespoke front quarters
            p.addQuadCurve(to: CGPoint(x: cx + 6, y: hemY), control: CGPoint(x: cx + hipH * 0.58, y: hemY + 4))
            p.addLine(to: CGPoint(x: cx, y: waistY + 26))
            p.addLine(to: CGPoint(x: cx - 6, y: hemY))
            p.addQuadCurve(to: CGPoint(x: cx - hipH, y: hemY - 10), control: CGPoint(x: cx - hipH * 0.58, y: hemY + 4))
            // Left torso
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

        // Translucent Tailor's Ease Envelope
        let easePath = buildJacketPath(10)
        context.fill(easePath, with: .color(brassTape.opacity(0.08)))
        context.stroke(easePath, with: .color(brassTape.opacity(0.32)), style: StrokeStyle(lineWidth: 1.0, dash: [5, 4]))

        // Primary Chalk Coat Block
        let mainPath = buildJacketPath(0)
        context.fill(mainPath, with: .color(chalk.opacity(0.045)))
        context.stroke(mainPath, with: .color(chalk), lineWidth: 2.0)

        // Tailoring Construction Details (Notched Lapels, Armscyes, Welt & Flap Pockets, Center Plumb)
        var details = Path()
        // Center plumb line
        details.move(to: CGPoint(x: cx, y: topY - 16))
        details.addLine(to: CGPoint(x: cx, y: hemY + 14))
        // Notched lapels rolling to waist buttoning point
        details.move(to: CGPoint(x: cx - neckHalf, y: topY))
        details.addLine(to: CGPoint(x: cx - neckHalf - 16, y: topY + 34))
        details.addLine(to: CGPoint(x: cx - neckHalf - 8, y: topY + 38))
        details.addLine(to: CGPoint(x: cx, y: waistY - 6))
        details.move(to: CGPoint(x: cx + neckHalf, y: topY))
        details.addLine(to: CGPoint(x: cx + neckHalf + 16, y: topY + 34))
        details.addLine(to: CGPoint(x: cx + neckHalf + 8, y: topY + 38))
        details.addLine(to: CGPoint(x: cx, y: waistY - 6))
        // Armscye construction curves
        details.move(to: CGPoint(x: cx - shoulderHalf, y: shoulderY))
        details.addQuadCurve(to: CGPoint(x: cx - chestHalf, y: scyeY), control: CGPoint(x: cx - chestHalf + 10, y: shoulderY + 32))
        details.move(to: CGPoint(x: cx + shoulderHalf, y: shoulderY))
        details.addQuadCurve(to: CGPoint(x: cx + chestHalf, y: scyeY), control: CGPoint(x: cx + chestHalf - 10, y: shoulderY + 32))
        // Barchetta breast welt & hip flap pockets
        details.addRect(CGRect(x: cx + 18, y: scyeY - 12, width: 26, height: 5))
        details.addRoundedRect(in: CGRect(x: cx - waistHalf * 0.78, y: waistY + 32, width: 36, height: 13), cornerSize: CGSize(width: 2, height: 2))
        details.addRoundedRect(in: CGRect(x: cx + waistHalf * 0.78 - 36, y: waistY + 32, width: 36, height: 13), cornerSize: CGSize(width: 2, height: 2))

        context.stroke(details, with: .color(constructionChalk), style: StrokeStyle(lineWidth: 1.1, dash: [4, 3]))

        // Live Tailor's-Tape Callouts
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - shoulderHalf, y: topY - 22),
            to: CGPoint(x: cx + shoulderHalf, y: topY - 22),
            label: "SHLD \(formattedTape("shoulderMm", fallback: 462))",
            color: brassTape
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - chestHalf, y: scyeY + 8),
            to: CGPoint(x: cx + chestHalf, y: scyeY + 8),
            label: "CHEST \(formattedTape("chestMm", fallback: 1080))",
            color: brassTape
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - waistHalf, y: waistY + 6),
            to: CGPoint(x: cx + waistHalf, y: waistY + 6),
            label: "WAIST \(formattedTape("waistMm", fallback: 975))",
            color: brassTape
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx + shoulderHalf + 14, y: shoulderY),
            to: CGPoint(x: cx + shoulderHalf + sleeveSpread + 14, y: shoulderY + sleeveLen),
            label: "SLV \(formattedTape("sleeveMm", fallback: 635))",
            color: brassTape
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - shoulderHalf - sleeveSpread - 24, y: topY),
            to: CGPoint(x: cx - shoulderHalf - sleeveSpread - 24, y: hemY),
            label: "LEN \(formattedTape("lengthMm", fallback: 762))",
            color: brassTape
        )
    }

    // MARK: - 2. Dress Shirt Blueprint

    private func drawDressShirtBlueprint(
        context: inout GraphicsContext,
        size: CGSize,
        chalk: Color,
        constructionChalk: Color,
        brassTape: Color
    ) {
        let cx = size.width * 0.50
        let topY = max(78, size.height * 0.17)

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
            // Curved Jermyn Street shirttail hem
            p.addQuadCurve(to: CGPoint(x: cx, y: hemY), control: CGPoint(x: cx + ch * 0.55, y: hemY + 6))
            p.addQuadCurve(to: CGPoint(x: cx - ch * 0.96, y: hemY - 18), control: CGPoint(x: cx - ch * 0.55, y: hemY + 6))
            p.addQuadCurve(to: CGPoint(x: cx - ch, y: scyeY), control: CGPoint(x: cx - waistH, y: topY + bodyLen * 0.56))
            p.addLine(to: CGPoint(x: cuffL.x + 22, y: cuffL.y + 4))
            p.addLine(to: cuffL)
            p.addLine(to: CGPoint(x: cx - sh, y: shoulderY))
            p.closeSubpath()
            return p
        }

        let ease = buildShirtPath(9)
        context.fill(ease, with: .color(brassTape.opacity(0.07)))
        context.stroke(ease, with: .color(brassTape.opacity(0.30)), style: StrokeStyle(lineWidth: 1.0, dash: [5, 4]))

        let shirt = buildShirtPath(0)
        context.fill(shirt, with: .color(chalk.opacity(0.045)))
        context.stroke(shirt, with: .color(chalk), lineWidth: 1.9)

        // Spread Collar, Split Yoke, Box Placket & Barrel Cuffs
        var details = Path()
        // Spread collar points
        details.move(to: CGPoint(x: cx - neckHalf, y: topY))
        details.addLine(to: CGPoint(x: cx - neckHalf - 10, y: topY + 22))
        details.addLine(to: CGPoint(x: cx, y: topY + 12))
        details.addLine(to: CGPoint(x: cx + neckHalf + 10, y: topY + 22))
        details.addLine(to: CGPoint(x: cx + neckHalf, y: topY))
        // Split yoke line
        details.move(to: CGPoint(x: cx - shoulderHalf * 0.92, y: shoulderY + 14))
        details.addLine(to: CGPoint(x: cx + shoulderHalf * 0.92, y: shoulderY + 14))
        // Center box placket
        details.addRect(CGRect(x: cx - 5, y: topY + 12, width: 10, height: bodyLen - 16))
        // Barrel cuff seam lines
        let rCuff = CGPoint(x: cx + shoulderHalf + sleeveOut, y: shoulderY + sleeveLen)
        let lCuff = CGPoint(x: cx - shoulderHalf - sleeveOut, y: shoulderY + sleeveLen)
        details.move(to: CGPoint(x: rCuff.x - 4, y: rCuff.y - 20))
        details.addLine(to: CGPoint(x: rCuff.x - 25, y: rCuff.y - 15))
        details.move(to: CGPoint(x: lCuff.x + 4, y: lCuff.y - 20))
        details.addLine(to: CGPoint(x: lCuff.x + 25, y: lCuff.y - 15))

        context.stroke(details, with: .color(constructionChalk), style: StrokeStyle(lineWidth: 1.1, dash: [4, 3]))

        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - shoulderHalf, y: topY - 22),
            to: CGPoint(x: cx + shoulderHalf, y: topY - 22),
            label: "YOKE \(formattedTape("shoulderMm", fallback: 465))",
            color: brassTape
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - chestHalf, y: scyeY + 16),
            to: CGPoint(x: cx + chestHalf, y: scyeY + 16),
            label: "CHEST \(formattedTape("chestMm", fallback: 1080))",
            color: brassTape
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx, y: topY - 6),
            to: CGPoint(x: cx + shoulderHalf + sleeveOut + 10, y: shoulderY + sleeveLen),
            label: "CB SLV \(formattedTape("sleeveMm", fallback: 865))",
            color: brassTape
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - shoulderHalf - sleeveOut - 20, y: topY),
            to: CGPoint(x: cx - shoulderHalf - sleeveOut - 20, y: hemY),
            label: "LEN \(formattedTape("lengthMm", fallback: 775))",
            color: brassTape
        )
    }

    // MARK: - 3. High-Rise Pleated Trouser Blueprint

    private func drawPleatedTrouserBlueprint(
        context: inout GraphicsContext,
        size: CGSize,
        chalk: Color,
        constructionChalk: Color,
        brassTape: Color
    ) {
        let cx = size.width * 0.50
        let topY = max(72, size.height * 0.14)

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
        context.fill(ease, with: .color(brassTape.opacity(0.07)))
        context.stroke(ease, with: .color(brassTape.opacity(0.30)), style: StrokeStyle(lineWidth: 1.0, dash: [5, 4]))

        let trouser = buildTrouserPath(0)
        context.fill(trouser, with: .color(chalk.opacity(0.045)))
        context.stroke(trouser, with: .color(chalk), lineWidth: 1.95)

        // Waistband, Side Adjusters, Double Forward Pleats, Center Press Creases & 1.75" Turn-Up Cuffs
        var details = Path()
        let bandY = topY + 18
        details.move(to: CGPoint(x: cx - waistHalf - 1, y: bandY))
        details.addLine(to: CGPoint(x: cx + waistHalf + 1, y: bandY))
        // Extended bearer tab + fly J-stitch
        details.move(to: CGPoint(x: cx, y: topY))
        details.addLine(to: CGPoint(x: cx, y: forkY))
        details.move(to: CGPoint(x: cx + 10, y: bandY))
        details.addLine(to: CGPoint(x: cx + 10, y: forkY - 20))
        details.addQuadCurve(to: CGPoint(x: cx, y: forkY - 10), control: CGPoint(x: cx + 10, y: forkY - 10))
        // Double forward pleats & full leg press creases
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
        // 1.75" turn-up cuff lines
        details.move(to: CGPoint(x: cx - legSpread - hemW - 2, y: hemY - 14))
        details.addLine(to: CGPoint(x: cx - legSpread + 1, y: hemY - 14))
        details.move(to: CGPoint(x: cx + legSpread - 1, y: hemY - 14))
        details.addLine(to: CGPoint(x: cx + legSpread + hemW + 2, y: hemY - 14))

        context.stroke(details, with: .color(constructionChalk), style: StrokeStyle(lineWidth: 1.1, dash: [5, 3]))

        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - waistHalf, y: topY - 18),
            to: CGPoint(x: cx + waistHalf, y: topY - 18),
            label: "WAIST \(formattedTape("waistMm", fallback: 865))",
            color: brassTape
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx + waistHalf + 26, y: topY),
            to: CGPoint(x: cx + waistHalf + 26, y: forkY),
            label: "RISE \(formattedTape("riseMm", fallback: 295))",
            color: brassTape
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - legSpread - thighW, y: forkY + 18),
            to: CGPoint(x: cx - 2, y: forkY + 18),
            label: "THIGH \(formattedTape("thighMm", fallback: 630))",
            color: brassTape
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx - waistHalf - 34, y: forkY),
            to: CGPoint(x: cx - waistHalf - 34, y: hemY),
            label: "INSEAM \(formattedTape("inseamMm", fallback: 787))",
            color: brassTape
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: cx + legSpread, y: hemY + 18),
            to: CGPoint(x: cx + legSpread + hemW, y: hemY + 18),
            label: "HEM \(formattedTape("hemMm", fallback: 205))",
            color: brassTape
        )
    }

    // MARK: - 4. Welted Shoe Last — Plan + Lateral Profile Dual Blueprint

    private func drawWeltedShoeLastDualBlueprint(
        context: inout GraphicsContext,
        size: CGSize,
        chalk: Color,
        constructionChalk: Color,
        brassTape: Color
    ) {
        let toeShapeLower = (targetLastSpec?.toeShape ?? "almond").lowercased()
        let chiselFactor: CGFloat = toeShapeLower.contains("chisel") ? 1.0 : (toeShapeLower.contains("almond") || toeShapeLower.contains("sleek") ? 0.55 : 0.15)
        let lastBallBonus = CGFloat((targetLastSpec?.ballWidthDeltaMm ?? 0.0) * 1.4)
        let lastInstepBonus = CGFloat((targetLastSpec?.instepHeightDeltaMm ?? 0.0) * 2.0)

        // --- LEFT HALF: TOP PLAN VIEW ---
        let planCx = size.width * 0.25
        let planTopY = max(84, size.height * 0.17)
        let planLen = 228 + normalized("footLengthMm") * 68
        let ballHalf = 36 + normalized("ballGirthMm") * 17 + lastBallBonus
        let heelHalf = 24 + normalized("heelWidthMm") * 11
        let planHeelY = planTopY + planLen
        let ballY = planTopY + planLen * 0.34
        let waistArchY = planTopY + planLen * 0.64

        let toeVerdict = zoneVerdict(matching: ["Toe Box"])
        let ballVerdict = zoneVerdict(matching: ["Forefoot / Ball"])
        let instepVerdict = zoneVerdict(matching: ["Instep / Vamp"])
        let heelVerdict = zoneVerdict(matching: ["Heel Cup"])

        // Plan Anatomical Fit Zone Glows
        drawZoneGlow(context: &context, rect: CGRect(x: planCx - ballHalf * 0.72, y: planTopY + 2, width: ballHalf * 1.44, height: planLen * 0.24), verdict: toeVerdict)
        drawZoneGlow(context: &context, rect: CGRect(x: planCx - ballHalf - 6, y: ballY - 22, width: (ballHalf + 6) * 2, height: 48), verdict: ballVerdict)
        drawZoneGlow(context: &context, rect: CGRect(x: planCx - ballHalf * 0.75, y: ballY + 26, width: ballHalf * 1.5, height: 46), verdict: instepVerdict)
        drawZoneGlow(context: &context, rect: CGRect(x: planCx - heelHalf - 6, y: planHeelY - 52, width: (heelHalf + 6) * 2, height: 50), verdict: heelVerdict)

        let buildPlanLast: (CGFloat) -> Path = { weltOutset in
            var p = Path()
            let bH = ballHalf + weltOutset
            let hH = heelHalf + weltOutset
            let tipHalf = mixCG(16, 8, chiselFactor) + weltOutset * 0.6

            // Toe tip (chiselled flat-round vs soft country dome)
            p.move(to: CGPoint(x: planCx - tipHalf, y: planTopY + 6 - weltOutset))
            p.addQuadCurve(
                to: CGPoint(x: planCx + tipHalf, y: planTopY + 6 - weltOutset),
                control: CGPoint(x: planCx, y: planTopY - (1.0 - chiselFactor) * 9 - weltOutset)
            )
            // Lateral (outer) forepart -> ball -> sculpted waist -> heel seat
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
            // Rounded heel seat
            p.addQuadCurve(
                to: CGPoint(x: planCx - hH, y: planHeelY - 28),
                control: CGPoint(x: planCx, y: planHeelY + 12 + weltOutset)
            )
            // Medial (inner arch) sculpted fiddleback waist -> medial ball -> great-toe line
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

        // 360° Goodyear Storm-Welt Stitch Track
        let weltPath = buildPlanLast(6.5)
        context.stroke(weltPath, with: .color(brassTape.opacity(0.55)), style: StrokeStyle(lineWidth: 1.15, dash: [3, 3]))

        let planFeatherline = buildPlanLast(0)
        context.fill(planFeatherline, with: .color(chalk.opacity(0.05)))
        context.stroke(planFeatherline, with: .color(chalk), lineWidth: 2.0)

        // Plan centerline & Oxford cap-toe / facing construction lines
        var planDetails = Path()
        planDetails.move(to: CGPoint(x: planCx, y: planTopY - 12))
        planDetails.addLine(to: CGPoint(x: planCx, y: planHeelY + 14))
        planDetails.move(to: CGPoint(x: planCx - ballHalf * 0.84, y: planTopY + planLen * 0.22))
        planDetails.addQuadCurve(
            to: CGPoint(x: planCx + ballHalf * 0.88, y: planTopY + planLen * 0.23),
            control: CGPoint(x: planCx, y: planTopY + planLen * 0.20)
        )
        context.stroke(planDetails, with: .color(constructionChalk), style: StrokeStyle(lineWidth: 1.0, dash: [4, 3]))

        let planTitle = context.resolve(
            Text("TOP PLAN · FEATHERLINE & 360° WELT")
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(chalk.opacity(0.65))
        )
        context.draw(planTitle, at: CGPoint(x: planCx, y: size.height - 22), anchor: .center)

        // Plan Callouts
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: planCx - ballHalf - 26, y: planTopY),
            to: CGPoint(x: planCx - ballHalf - 26, y: planHeelY),
            label: "LEN \(formattedTape("footLengthMm", fallback: 273))",
            color: brassTape
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: planCx - ballHalf, y: ballY),
            to: CGPoint(x: planCx + ballHalf, y: ballY),
            label: "BALL \(formattedTape("ballGirthMm", fallback: 248))",
            color: brassTape
        )
        drawTapeCallout(
            context: &context,
            from: CGPoint(x: planCx - heelHalf, y: planHeelY - 28),
            to: CGPoint(x: planCx + heelHalf, y: planHeelY - 28),
            label: "HEEL \(formattedTape("heelWidthMm", fallback: 66))",
            color: brassTape
        )

        // --- RIGHT HALF: LATERAL PROFILE VIEW ---
        let profLeftX = size.width * 0.53
        let profLen = 215 + normalized("footLengthMm") * 64
        let profRightX = profLeftX + profLen
        let groundY = planHeelY - 12
        let instepConeH = 68 + normalized("instepGirthMm") * 26 + lastInstepBonus
        let toeBoxH = mixCG(27, 21, chiselFactor)
        let collarTopY = groundY - instepConeH - 42

        // Profile Anatomical Fit Zone Glows
        drawZoneGlow(context: &context, rect: CGRect(x: profLeftX - 4, y: groundY - toeBoxH - 14, width: profLen * 0.25, height: toeBoxH + 16), verdict: toeVerdict)
        drawZoneGlow(context: &context, rect: CGRect(x: profLeftX + profLen * 0.20, y: groundY - 38, width: profLen * 0.24, height: 38), verdict: ballVerdict)
        drawZoneGlow(context: &context, rect: CGRect(x: profLeftX + profLen * 0.32, y: groundY - instepConeH - 8, width: profLen * 0.28, height: 48), verdict: instepVerdict)
        drawZoneGlow(context: &context, rect: CGRect(x: profRightX - 54, y: groundY - 76, width: 56, height: 54), verdict: heelVerdict)

        var profilePath = Path()
        // Toe tip with 11mm bespoke toe spring -> forepart sole -> waist shank -> heel breast & stacked heel
        let toeTip = CGPoint(x: profLeftX, y: groundY - 11)
        profilePath.move(to: toeTip)
        profilePath.addQuadCurve(
            to: CGPoint(x: profLeftX + profLen * 0.34, y: groundY),
            control: CGPoint(x: profLeftX + profLen * 0.16, y: groundY + 1)
        )
        // Waist arch rise to heel breast
        let heelBreastX = profRightX - 54
        profilePath.addCurve(
            to: CGPoint(x: heelBreastX, y: groundY - 18),
            control1: CGPoint(x: profLeftX + profLen * 0.52, y: groundY),
            control2: CGPoint(x: profLeftX + profLen * 0.64, y: groundY - 16)
        )
        // Stacked leather heel block
        profilePath.addLine(to: CGPoint(x: heelBreastX, y: groundY))
        profilePath.addLine(to: CGPoint(x: profRightX - 4, y: groundY))
        profilePath.addLine(to: CGPoint(x: profRightX - 2, y: groundY - 22))
        // Sculpted heel counter curve up to ankle topline
        profilePath.addCurve(
            to: CGPoint(x: profRightX - 14, y: collarTopY + 12),
            control1: CGPoint(x: profRightX + 4, y: groundY - 48),
            control2: CGPoint(x: profRightX - 4, y: collarTopY + 34)
        )
        // Last cone topline & thimble
        profilePath.addLine(to: CGPoint(x: profLeftX + profLen * 0.58, y: collarTopY))
        // Instep vamp cone slope down to toe box & toe wall
        profilePath.addCurve(
            to: CGPoint(x: profLeftX + 16, y: groundY - toeBoxH),
            control1: CGPoint(x: profLeftX + profLen * 0.46, y: groundY - instepConeH),
            control2: CGPoint(x: profLeftX + profLen * 0.26, y: groundY - toeBoxH - 12)
        )
        profilePath.addQuadCurve(to: toeTip, control: CGPoint(x: profLeftX - 2, y: groundY - toeBoxH * 0.72))
        profilePath.closeSubpath()

        context.fill(profilePath, with: .color(chalk.opacity(0.05)))
        context.stroke(profilePath, with: .color(chalk), lineWidth: 2.0)

        // Goodyear Welt Line & Quarter/Facing Stitch Lines on Profile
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
        context.stroke(profDetails, with: .color(constructionChalk), style: StrokeStyle(lineWidth: 1.05, dash: [4, 3]))

        let profTitle = context.resolve(
            Text("LATERAL PROFILE · VAMP CONE & HEEL COUNTER")
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(chalk.opacity(0.65))
        )
        context.draw(profTitle, at: CGPoint(x: profLeftX + profLen * 0.5, y: size.height - 22), anchor: .center)

        drawTapeCallout(
            context: &context,
            from: CGPoint(x: profLeftX + profLen * 0.43, y: groundY - 4),
            to: CGPoint(x: profLeftX + profLen * 0.43, y: groundY - instepConeH + 2),
            label: "INSTEP \(formattedTape("instepGirthMm", fallback: 252))",
            color: brassTape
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
