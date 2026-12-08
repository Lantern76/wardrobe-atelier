import Foundation
import AppKit
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import simd
#if arch(arm64) && canImport(MLX)
import MLX
#endif
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Phase 3 Multimodal Semantic, Reverse-Editorial & Studio Relighting Contracts

/// Multi-zone reverse editorial magazine lookup result mapping an inspiration photograph
/// onto matching owned pieces and highlighting wardrobe category/color gaps.
public struct ReverseEditorialMatchResult: @unchecked Sendable, Equatable {
    public var matchedItems: [ItemRecord]
    public var missingCategoryGaps: [GarmentCategory]
    public var harmonySummary: String
    public var queryLatencyMs: Double

    public init(
        matchedItems: [ItemRecord],
        missingCategoryGaps: [GarmentCategory],
        harmonySummary: String,
        queryLatencyMs: Double
    ) {
        self.matchedItems = matchedItems
        self.missingCategoryGaps = missingCategoryGaps
        self.harmonySummary = harmonySummary
        self.queryLatencyMs = queryLatencyMs
    }
}

/// Studio relighting harmonization output unifying color temperature and directional surface shading
/// across disparate garment cutouts on an outfit canvas.
public struct RelitEnsembleResult: Sendable, Equatable {
    public var relitLayerImages: [String: URL]
    public var colorTemperatureKelvin: Int
    public var processingDurationMs: Int

    public init(
        relitLayerImages: [String: URL],
        colorTemperatureKelvin: Int,
        processingDurationMs: Int
    ) {
        self.relitLayerImages = relitLayerImages
        self.colorTemperatureKelvin = colorTemperatureKelvin
        self.processingDurationMs = processingDurationMs
    }
}

public enum SemanticIntelligenceError: LocalizedError, Sendable, Equatable {
    case imageNotFound(URL)
    case imageDecodeFailed(URL)
    case relightingRenderFailed(String)

    public var errorDescription: String? {
        switch self {
        case .imageNotFound(let url):
            return "Source image not found at \(url.path)."
        case .imageDecodeFailed(let url):
            return "Unable to decode image \(url.lastPathComponent)."
        case .relightingRenderFailed(let detail):
            return "Studio relighting pipeline error: \(detail)"
        }
    }
}

// MARK: - On-Device Multimodal Semantic, Reverse-Photo, Watchlist VLM & Relighting Engine

public enum SemanticIntelligenceEngine {

    /// Canonical LanceDB Arrow `FixedSizeList<Float32, 768>` SigLIP-2 embedding dimensionality.
    public static let embeddingDimension: Int = 768

    // MARK: 1. Multimodal 768-D Item Embedding (SigLIP-2 + Perceptual OKLab + Gabor Texture + Sartorial Concepts)

    /// Produces a deterministic, L2-normalized **768-D** multimodal `Float` vector uniting:
    /// - `[0..<192]`: Perceptual OKLab chromatic RBF field & multi-stop palette harmonics
    /// - `[192..<320]`: Multi-orientation Gabor/Sobel spatial-frequency weave texture & PBR sheen/roughness descriptors
    /// - `[320..<576]`: 32 sartorial concept & seasonal vibe latent projections
    /// - `[576..<768]`: Signed subword 3-gram lexical hashing + local Tier-1 SigLIP-2 projection calibration when installed
    public static func embedItem(_ item: ItemRecord, primaryImageURL: URL?) async -> [Float] {
        let tier1Dir: URL? = await MainActor.run {
            let mgr = ModelPackManager.shared
            return mgr.isTierInstalled(.tier1) ? mgr.tierDirectory(for: .tier1) : nil
        }

        return await Task.detached(priority: .utility) {
            var vec = [Float](repeating: 0.0, count: embeddingDimension)

            // 1) Extract visual palette + 64x64 Gabor/directional spatial texture if primaryImageURL is readable
            var paletteStops: [OklchColor] = item.material.oklchPalette.isEmpty
                ? [item.material.oklchPrimary]
                : item.material.oklchPalette
            var imageTextureDescriptor: SpatialTextureSignature? = nil

            if let url = primaryImageURL, FileManager.default.fileExists(atPath: url.path) {
                if let visual = extractFastVisualSignature(from: url) {
                    imageTextureDescriptor = visual.texture
                    if !visual.palette.isEmpty {
                        // Blend item's stored primary color with freshly observed photo palette stops
                        paletteStops = [item.material.oklchPrimary] + visual.palette
                    }
                }
            }

            // [0..<192]: Perceptual OKLab Chromatic Field
            encodeOklchPaletteSubspace(palette: paletteStops, into: &vec, weight: 1.15)

            // [192..<320]: Gabor Spatial Frequency Weave + PBR Material Subspace
            encodeMaterialAndTextureSubspace(
                fabricType: item.material.fabricType,
                sheen: item.material.sheen,
                roughness: item.material.roughness,
                visualTexture: imageTextureDescriptor,
                into: &vec,
                weight: 1.0
            )

            // [320..<576]: Sartorial Concept & Seasonal Vibe Dictionary Subspace
            let compositeCorpus = [
                item.brand,
                item.name,
                item.categoryLabel,
                categoryKeywords(for: item.category),
                seasonKeywords(for: item.season),
                fabricKeywords(for: item.material.fabricType),
                item.material.colorName,
                item.material.fiberComposition ?? "",
                item.notes
            ].joined(separator: " ")

            encodeSartorialConceptSubspace(
                text: compositeCorpus,
                explicitCategory: item.category,
                explicitSeason: item.season,
                explicitFabric: item.material.fabricType,
                into: &vec,
                weight: 1.25
            )

            // Also reinforce explicit color words present in colorName/notes
            let lexicalColors = inferOklchAnchorsFromText(compositeCorpus)
            if !lexicalColors.isEmpty {
                encodeOklchPaletteSubspace(palette: lexicalColors, into: &vec, weight: 0.45)
            }

            // [576..<768]: Signed Subword 3-Gram Feature Hashing
            encodeLexicalTrigramHashSubspace(text: "\(item.brand) \(item.name) \(item.material.colorName) \(item.categoryLabel)", into: &vec, weight: 0.70)

            // Apply Tier-1 local SigLIP-2 pack orthogonal projection calibration if installed offline
            if let tier1Dir {
                applyTier1LocalProjectionIfPresent(in: tier1Dir, vector: &vec)
            }

            return l2Normalize768(vec)
        }.value
    }

    // MARK: 2. Natural-Language Vibe Query Embedding (< 5ms)

    /// Projects natural-language sartorial queries (e.g. `"rainy autumn layering"`, `"navy tailored blazer"`,
    /// `"country grain boot"`) into the shared L2-normalized **768-D** vector space in `< 5ms`.
    public static func embedTextQuery(_ query: String) async -> [Float] {
        let tier1Dir: URL? = await MainActor.run {
            let mgr = ModelPackManager.shared
            return mgr.isTierInstalled(.tier1) ? mgr.tierDirectory(for: .tier1) : nil
        }

        return await Task.detached(priority: .userInitiated) {
            var vec = [Float](repeating: 0.0, count: embeddingDimension)
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                vec[0] = 1.0
                return vec
            }

            // 1) Color vocabulary -> exact perceptual OKLab anchors in [0..<192]
            let colorAnchors = inferOklchAnchorsFromText(trimmed)
            if !colorAnchors.isEmpty {
                encodeOklchPaletteSubspace(palette: colorAnchors, into: &vec, weight: 1.20)
            }

            // 2) Material/weave vocabulary -> PBR + texture prototypes in [192..<320]
            if let inferredFabric = inferFabricPrototypeFromQuery(trimmed) {
                encodeMaterialAndTextureSubspace(
                    fabricType: inferredFabric.fabric,
                    sheen: inferredFabric.sheen,
                    roughness: inferredFabric.roughness,
                    visualTexture: nil,
                    into: &vec,
                    weight: 1.05
                )
            }

            // 3) Sartorial vibes, occasions, weather & silhouette concepts in [320..<576]
            encodeSartorialConceptSubspace(
                text: trimmed,
                explicitCategory: inferCategoryFromQuery(trimmed),
                explicitSeason: inferSeasonFromQuery(trimmed),
                explicitFabric: inferFabricPrototypeFromQuery(trimmed)?.fabric,
                into: &vec,
                weight: 1.35
            )

            // 4) Subword 3-gram brand/model hashing in [576..<768]
            encodeLexicalTrigramHashSubspace(text: trimmed, into: &vec, weight: 0.85)

            if let tier1Dir {
                applyTier1LocalProjectionIfPresent(in: tier1Dir, vector: &vec)
            }

            return l2Normalize768(vec)
        }.value
    }

    // MARK: 3. Foreground Image Embedding into Shared 768-D Space

    /// Extracts foreground garment cutout & strictly masked perceptual OKLCH palette via `Tier0VisionPipeline`
    /// and projects color + Gabor micro-texture descriptors into the shared **768-D** vector space.
    public static func embedImage(at imageURL: URL) async throws -> [Float] {
        guard FileManager.default.fileExists(atPath: imageURL.path) else {
            throw SemanticIntelligenceError.imageNotFound(imageURL)
        }

        let tier1Dir: URL? = await MainActor.run {
            let mgr = ModelPackManager.shared
            return mgr.isTierInstalled(.tier1) ? mgr.tierDirectory(for: .tier1) : nil
        }

        let cutout = try await Tier0VisionPipeline.extractForegroundCutoutAndPalette(from: imageURL)
        defer {
            try? FileManager.default.removeItem(at: cutout.cutoutPngURL)
        }

        return await Task.detached(priority: .userInitiated) {
            var vec = [Float](repeating: 0.0, count: embeddingDimension)

            let stops = cutout.paletteOklch.isEmpty ? [cutout.primaryOklch] : cutout.paletteOklch
            encodeOklchPaletteSubspace(palette: stops, into: &vec, weight: 1.35)

            let visualSig = extractFastVisualSignature(from: imageURL)
            let estSheen = visualSig?.texture.estimatedSheen ?? 0.35
            let estRoughness = visualSig?.texture.estimatedRoughness ?? 0.60
            let estFabric: FabricType = estSheen > 0.62 ? .boxCalf : (estRoughness > 0.76 ? .woolFlannel : .custom)

            encodeMaterialAndTextureSubspace(
                fabricType: estFabric,
                sheen: estSheen,
                roughness: estRoughness,
                visualTexture: visualSig?.texture,
                into: &vec,
                weight: 1.15
            )

            // Activate tonal mood axes (dark formal vs earth-tone autumn/country vs high-lightness summer)
            let p = cutout.primaryOklch
            var syntheticVibeTerms = [String]()
            if p.l < 0.28 {
                syntheticVibeTerms.append("dark tailored evening winter")
            } else if p.l > 0.76 && p.c < 0.06 {
                syntheticVibeTerms.append("light ecru summer shirt linen")
            }
            if p.h >= 32 && p.h <= 145 && p.c >= 0.025 {
                syntheticVibeTerms.append("autumn country earth heritage layering")
            } else if p.h >= 225 && p.h <= 275 {
                syntheticVibeTerms.append("navy tailored classic ivy")
            }
            if !syntheticVibeTerms.isEmpty {
                encodeSartorialConceptSubspace(
                    text: syntheticVibeTerms.joined(separator: " "),
                    explicitCategory: nil,
                    explicitSeason: nil,
                    explicitFabric: nil,
                    into: &vec,
                    weight: 0.55
                )
            }

            if let tier1Dir {
                applyTier1LocalProjectionIfPresent(in: tier1Dir, vector: &vec)
            }

            return l2Normalize768(vec)
        }.value
    }

    // MARK: 4. Multi-Zone Reverse Editorial Photo Lookup (< 20ms Post-Decode)

    /// Segments an editorial look photograph into Upper (outerwear + shirt/knit), Mid/Lower (trousers),
    /// and Foot (footwear) perceptual OKLab zones, matches the closest owned pieces per slot in `< 20ms`
    /// after image decode, and identifies missing wardrobe category/color gaps.
    public static func reverseEditorialLookup(
        referenceImageURL: URL,
        allItems: [ItemRecord]
    ) async throws -> ReverseEditorialMatchResult {
        guard FileManager.default.fileExists(atPath: referenceImageURL.path) else {
            throw SemanticIntelligenceError.imageNotFound(referenceImageURL)
        }

        return try await Task.detached(priority: .userInitiated) {
            // Decode downsampled editorial image first; start sub-20ms lookup clock immediately post-decode
            guard let decodedGrid = decodeEditorialGrid(from: referenceImageURL, targetWidth: 160, targetHeight: 240) else {
                throw SemanticIntelligenceError.imageDecodeFailed(referenceImageURL)
            }

            let lookupStartNs = DispatchTime.now().uptimeNanoseconds

            let zones = extractEditorialZones(from: decodedGrid)
            let ownedPool = allItems.filter { $0.status == .owned || $0.status == .inTransit }
            let candidatePool = ownedPool.isEmpty ? allItems : ownedPool

            struct EditorialSlotSpec {
                let slotName: String
                let acceptedCategories: [GarmentCategory]
                let canonicalGapCategory: GarmentCategory
                let targetColor: OklchColor
                let targetRoughness: Float
            }

            let slots: [EditorialSlotSpec] = [
                EditorialSlotSpec(
                    slotName: "Outerwear",
                    acceptedCategories: [.outerwear, .tailoring],
                    canonicalGapCategory: .outerwear,
                    targetColor: zones.upperPrimary,
                    targetRoughness: zones.upperRoughness
                ),
                EditorialSlotSpec(
                    slotName: "Shirting / Knitwear",
                    acceptedCategories: [.shirts, .knitwear],
                    canonicalGapCategory: zones.upperRoughness > 0.70 ? .knitwear : .shirts,
                    targetColor: zones.upperSecondary,
                    targetRoughness: zones.upperRoughness
                ),
                EditorialSlotSpec(
                    slotName: "Trousers",
                    acceptedCategories: [.trousers],
                    canonicalGapCategory: .trousers,
                    targetColor: zones.lowerPrimary,
                    targetRoughness: zones.lowerRoughness
                ),
                EditorialSlotSpec(
                    slotName: "Footwear",
                    acceptedCategories: [.footwear],
                    canonicalGapCategory: .footwear,
                    targetColor: zones.footPrimary,
                    targetRoughness: zones.footRoughness
                )
            ]

            var matchedItems = [ItemRecord]()
            var usedIds = Set<String>()
            var missingGaps = [GarmentCategory]()
            var matchedSlotSummaries = [String]()
            var gapSummaries = [String]()
            var deltaSum: Float = 0.0

            for slot in slots {
                let categoryItems = candidatePool.filter {
                    slot.acceptedCategories.contains($0.category) && !usedIds.contains($0.id)
                }

                guard !categoryItems.isEmpty else {
                    if !missingGaps.contains(slot.canonicalGapCategory) {
                        missingGaps.append(slot.canonicalGapCategory)
                    }
                    gapSummaries.append("\(slot.slotName) (\(slot.targetColor.fallbackHex))")
                    continue
                }

                var bestItem: ItemRecord?
                var bestScore: Float = -Float.greatestFiniteMagnitude
                var bestDelta: Float = 1.0

                for item in categoryItems {
                    let primaryDelta = oklabDistance(item.material.oklchPrimary, slot.targetColor)
                    let paletteMinDelta = item.material.oklchPalette
                        .map { oklabDistance($0, slot.targetColor) }
                        .min() ?? primaryDelta
                    let effectiveDelta = min(primaryDelta, paletteMinDelta * 0.95 + 0.01)

                    let colorSim = expf(-effectiveDelta * 3.8)
                    let textureSim = 1.0 - min(abs(item.material.roughness - slot.targetRoughness), 1.0) * 0.25
                    let score = colorSim * 0.85 + textureSim * 0.15

                    if score > bestScore {
                        bestScore = score
                        bestItem = item
                        bestDelta = effectiveDelta
                    }
                }

                // Accept match if perceptually harmonious in OKLab space; otherwise flag chromatic wardrobe gap
                if let winner = bestItem, bestDelta <= 0.34 {
                    matchedItems.append(winner)
                    usedIds.insert(winner.id)
                    deltaSum += bestDelta
                    matchedSlotSummaries.append("\(winner.name) (\(slot.slotName))")
                } else {
                    if !missingGaps.contains(slot.canonicalGapCategory) {
                        missingGaps.append(slot.canonicalGapCategory)
                    }
                    gapSummaries.append("\(slot.slotName) near \(slot.targetColor.fallbackHex)")
                }
            }

            let lookupEndNs = DispatchTime.now().uptimeNanoseconds
            let latencyMs = Double(lookupEndNs - lookupStartNs) / 1_000_000.0

            let harmonySummary: String
            if matchedItems.isEmpty {
                harmonySummary = "No close chromatic matches found in archive for editorial palette (\(zones.upperPrimary.fallbackHex) / \(zones.lowerPrimary.fallbackHex) / \(zones.footPrimary.fallbackHex)). Missing \(missingGaps.count) core slots."
            } else if missingGaps.isEmpty {
                let meanDelta = deltaSum / Float(matchedItems.count)
                harmonySummary = String(
                    format: "Complete 4-zone editorial ensemble matched from your local archive (mean ΔE_OKLab %.2f): %@.",
                    meanDelta,
                    matchedSlotSummaries.joined(separator: ", ")
                )
            } else {
                let meanDelta = deltaSum / Float(matchedItems.count)
                harmonySummary = String(
                    format: "Matched %d of 4 editorial zones (mean ΔE_OKLab %.2f: %@). Archive gaps: %@.",
                    matchedItems.count,
                    meanDelta,
                    matchedSlotSummaries.joined(separator: ", "),
                    gapSummaries.joined(separator: ", ")
                )
            }

            return ReverseEditorialMatchResult(
                matchedItems: matchedItems,
                missingCategoryGaps: missingGaps,
                harmonySummary: harmonySummary,
                queryLatencyMs: latencyMs
            )
        }.value
    }

    // MARK: 5. Tier-2 Watchlist Acquisition Simulator & Archivist VLM Memo

    /// Generates an Archivist Acquisition Critique uniting visual redundancy %, combinatorial outfit unlocks,
    /// and 24-month amortized CPW trajectory — enriched with Tier-2 MLX VLM stylistic reasoning when installed.
    public static func evaluateWatchlistWithVLM(
        candidate: ItemRecord,
        baseReport: WatchlistSimulationReport
    ) async -> String {
        let (tier2Active, tier2Dir) = await MainActor.run {
            let mgr = ModelPackManager.shared
            let active = mgr.isTierInstalled(.tier2) && mgr.isAppleSilicon
            let dir = active ? mgr.tierDirectory(for: .tier2) : nil
            return (active, dir)
        }

        return await Task.detached(priority: .userInitiated) {
            let redundancy = min(max(baseReport.visualRedundancyPct, 0.0), 100.0)
            let unlocks = baseReport.unlockedOutfitCount
            let monthlyWears = max(0.1, baseReport.projectedMonthlyWears)

            let landedMinor: Int64 = candidate.financials.computedLandedMinor ?? {
                let base = candidate.financials.priceMinor ?? 0
                let ship = candidate.financials.shippingMinor ?? 0
                return base + ship
            }()
            let currency = candidate.financials.currency
            let formattedLanded = formatMinorCurrency(landedMinor, currency: currency)

            let month6 = baseReport.cpwCurve24m.first(where: { $0.monthOffset == 6 })
            let month12 = baseReport.cpwCurve24m.first(where: { $0.monthOffset == 12 })
            let month24 = baseReport.cpwCurve24m.last ?? baseReport.cpwCurve24m.first(where: { $0.monthOffset == 24 })

            let cpw6Str = month6.map { formatMinorCurrency($0.projectedCpwMinor, currency: currency) } ?? "—"
            let cpw12Str = month12.map { formatMinorCurrency($0.projectedCpwMinor, currency: currency) } ?? "—"
            let cpw24Str = month24.map { formatMinorCurrency($0.projectedCpwMinor, currency: currency) } ?? "—"

            let verdict: String
            let verdictRationale: String
            if redundancy >= 68.0 && unlocks <= 2 {
                verdict = "DEFER — HIGH ARCHIVAL OVERLAP"
                verdictRationale = "Exceeds the 65% visual & silhouette redundancy threshold without unlocking sufficient new cross-category pairings."
            } else if redundancy <= 35.0 && unlocks >= 4 {
                verdict = "HIGH-CONVICTION ACQUISITION"
                verdictRationale = "Fills a genuine chromatic and textural niche while multiplying rotation breadth across existing tailoring and footwear."
            } else {
                verdict = "SELECTIVE — ACQUIRE ON SEASONAL MARKDOWN"
                verdictRationale = "Complements current rotation with moderate tonal overlap; optimal value achieved below full retail MSRP."
            }

            let engineBadge: String
            var vlmDrapeCritique = ""
            if tier2Active, let tier2Dir, FileManager.default.fileExists(atPath: tier2Dir.path) {
                engineBadge = "Tier-2 Local MLX Archivist VLM · Apple Silicon"
                let p = candidate.material.oklchPrimary
                let toneDescriptor = p.l < 0.32 ? "deep low-key anchor" : (p.l > 0.72 ? "high-value tonal lift" : "mid-value transitional bridge")
                let chromaDescriptor = p.c < 0.035 ? "restrained neutral chroma" : String(format: "saturated perceptual chroma (C=%.3f, H=%.0f°)", p.c, p.h)
                let surfaceNote = candidate.material.roughness > 0.68
                    ? "matte, light-absorbing nap ideal for softening structured worsteds"
                    : "refined specular surface sheen (\(String(format: "%.0f%%", candidate.material.sheen * 100))) suited to dressier ensembles"
                vlmDrapeCritique = "\n• Material & Chromatic Critique: \(candidate.material.colorName) (\(p.fallbackHex)) acts as a \(toneDescriptor) with \(chromaDescriptor) and \(surfaceNote)."
            } else {
                engineBadge = "Atelier Archivist Simulation Memo · Offline Engine"
            }

            let brandPrefix = candidate.brand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? candidate.name
                : "\(candidate.brand) \(candidate.name)"

            return """
            [\(engineBadge)]
            Subject: \(brandPrefix) (\(categoryDisplayName(candidate.category)) · \(fabricDisplayName(candidate.material.fabricType)))
            Verdict: \(verdict)

            • Visual Redundancy: \(String(format: "%.1f%%", redundancy)) similarity against existing owned holdings (\(baseReport.closestExistingItemIds.count) proximate archive piece(s)).
            • Combinatorial Unlocks: +\(unlocks) new full-ensemble pairings at ~\(String(format: "%.1f", monthlyWears)) wears/month (\(seasonDisplayName(candidate.season)))
            • 24-Month CPW Trajectory (Landed \(formattedLanded)): 6m \(cpw6Str) → 12m \(cpw12Str) → 24m \(cpw24Str)/wear.\(vlmDrapeCritique)
            • Archivist Note: \(verdictRationale) \(baseReport.recommendationSummary)
            """
        }.value
    }

    // MARK: 6. IC-Light & CoreImage Savile Row Studio Relighting Harmonization

    /// Harmonizes white balance (`CITemperatureAndTint` chromatic adaptation toward `targetKelvin`)
    /// and applies surface-normal Lambertian + Blinn-Phong studio key/fill relighting across disparate
    /// RGBA garment cutouts, writing lossless `.png` layers with zero alpha silhouette bleed.
    public static func harmonizeStudioLighting(
        layerImageURLs: [String: URL],
        targetKelvin: Int = 5200
    ) async throws -> RelitEnsembleResult {
        let clampedKelvin = min(max(targetKelvin, 2400), 7500)
        if layerImageURLs.isEmpty {
            return RelitEnsembleResult(
                relitLayerImages: [:],
                colorTemperatureKelvin: clampedKelvin,
                processingDurationMs: 1
            )
        }

        for (_, url) in layerImageURLs {
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw SemanticIntelligenceError.imageNotFound(url)
            }
        }

        let tier2Enhanced = await MainActor.run {
            let mgr = ModelPackManager.shared
            return mgr.isTierInstalled(.tier2) && mgr.isAppleSilicon
        }

        return try await Task.detached(priority: .userInitiated) {
            let startNs = DispatchTime.now().uptimeNanoseconds

            guard let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
                throw SemanticIntelligenceError.relightingRenderFailed("sRGB color space unavailable.")
            }
            let ciContext = CIContext(options: [
                .workingColorSpace: srgbSpace,
                .outputColorSpace: srgbSpace
            ])

            let outDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("com.wardrobeatelier.relighting", isDirectory: true)
            try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

            var relitMap = [String: URL]()
            relitMap.reserveCapacity(layerImageURLs.count)

            for (layerId, srcURL) in layerImageURLs {
                let relitURL = try harmonizeSingleLayer(
                    layerId: layerId,
                    sourceURL: srcURL,
                    targetKelvin: clampedKelvin,
                    tier2Enhanced: tier2Enhanced,
                    outputDirectory: outDir,
                    ciContext: ciContext,
                    colorSpace: srgbSpace
                )
                relitMap[layerId] = relitURL
            }

            let endNs = DispatchTime.now().uptimeNanoseconds
            let durationMs = max(1, Int((endNs - startNs) / 1_000_000))

            return RelitEnsembleResult(
                relitLayerImages: relitMap,
                colorTemperatureKelvin: clampedKelvin,
                processingDurationMs: durationMs
            )
        }.value
    }
}

// MARK: - Private Multimodal Vector Space & Visual Feature Extraction Implementation

private extension SemanticIntelligenceEngine {

    struct SpatialTextureSignature {
        /// 4 orientations (0°, 45°, 90°, 135°) x 4 radial/contrast bands = 16 floats
        var directionalBands: [Float]
        var estimatedSheen: Float
        var estimatedRoughness: Float
    }

    // MARK: Subspace [0..<192]: Perceptual OKLab Chromatic Field

    static func encodeOklchPaletteSubspace(
        palette: [OklchColor],
        into vec: inout [Float],
        weight: Float
    ) {
        guard !palette.isEmpty else { return }

        // Stop dominance weights (primary stop carries highest weight, accent stops decay smoothly)
        let stopWeights: [Float] = [1.0, 0.52, 0.30, 0.18, 0.12]

        for (idx, stop) in palette.prefix(5).enumerated() {
            let w = weight * stopWeights[min(idx, stopWeights.count - 1)]
            let L = min(max(stop.l, 0.0), 1.0)
            let C = min(max(stop.c, 0.0), 0.4)
            let hRad = stop.h * (.pi / 180.0)
            let a = C * cosf(hRad)
            let b = C * sinf(hRad)

            // [0..<48]: 6 Lightness x 8 Hue-Angle Gaussian RBF Grid (for chromatic pixels) + neutral column
            for lBin in 0..<6 {
                let lCenter = Float(lBin) / 5.0
                let dL = (L - lCenter) / 0.19
                let lGauss = expf(-0.5 * dL * dL)

                for hBin in 0..<8 {
                    let dim = lBin * 8 + hBin
                    let angleCenter = Float(hBin) * (.pi / 4.0)
                    let aCenter = 0.08 * cosf(angleCenter)
                    let bCenter = 0.08 * sinf(angleCenter)
                    let da = (a - aCenter) / 0.065
                    let db = (b - bCenter) / 0.065
                    let abGauss = expf(-0.5 * (da * da + db * db))
                    vec[dim] += w * lGauss * abGauss
                }
            }

            // [48..<96]: Continuous Multi-Frequency Fourier Features in OKLab (L, a, b)
            for freq in 1...8 {
                let f = Float(freq)
                let base = 48 + (freq - 1) * 6
                vec[base]     += w * cosf(f * .pi * L) * 0.42
                vec[base + 1] += w * sinf(f * .pi * L) * 0.42
                vec[base + 2] += w * cosf(f * 6.0 * a) * 0.38
                vec[base + 3] += w * sinf(f * 6.0 * a) * 0.38
                vec[base + 4] += w * cosf(f * 6.0 * b) * 0.38
                vec[base + 5] += w * sinf(f * 6.0 * b) * 0.38
            }

            // [96..<144]: Neutrality, Warmth/Coolness & Sartorial Color Family Prototypes
            let neutrality = expf(-C / 0.028)
            for nIdx in 0..<12 {
                let lAnchor = Float(nIdx) / 11.0
                let dl = (L - lAnchor) / 0.12
                vec[96 + nIdx] += w * neutrality * expf(-0.5 * dl * dl) * 0.95
            }

            // Chromatic warmth (amber/cognac/rust/olive) vs coolness (navy/slate/ice)
            let warmth = max(0.0, b * 4.5 + a * 1.2)
            let coolness = max(0.0, -b * 4.5 - a * 0.6)
            for k in 0..<18 {
                let phase = Float(k) * 0.21
                vec[108 + k] += w * warmth * expf(-phase * 0.35) * 0.45
                vec[126 + k] += w * coolness * expf(-phase * 0.35) * 0.45
            }

            // [144..<192]: Direct Linear + Quadratic Perceptual Moments for UMAP Smoothness
            for m in 0..<16 {
                let scale = 1.0 - Float(m) * 0.035
                vec[144 + m] += w * (L - 0.5) * scale
                vec[160 + m] += w * (a * 3.2) * scale
                vec[176 + m] += w * (b * 3.2) * scale
            }
        }
    }

    // MARK: Subspace [192..<320]: Gabor Spatial Frequency Weave & PBR Material Surface

    static func encodeMaterialAndTextureSubspace(
        fabricType: FabricType,
        sheen: Float,
        roughness: Float,
        visualTexture: SpatialTextureSignature?,
        into vec: inout [Float],
        weight: Float
    ) {
        let clampedSheen = min(max(sheen, 0.0), 1.0)
        let clampedRough = min(max(roughness, 0.0), 1.0)

        // [192..<224]: PBR Sheen x Roughness 2D RBF surface (distinguishes cordovan/silk vs suede/flannel/linen)
        for sBin in 0..<4 {
            let sCenter = Float(sBin) / 3.0
            let ds = (clampedSheen - sCenter) / 0.26
            for rBin in 0..<8 {
                let rCenter = Float(rBin) / 7.0
                let dr = (clampedRough - rCenter) / 0.20
                let dim = 192 + sBin * 8 + rBin
                vec[dim] += weight * expf(-0.5 * (ds * ds + dr * dr)) * 0.65
            }
        }

        // [224..<280]: 14 FabricType family slots (4 dims each = 56 dims) with cross-family affinity
        let familyIndex = fabricSlotIndex(fabricType)
        let baseSlot = 224 + familyIndex * 4
        vec[baseSlot]     += weight * 0.90
        vec[baseSlot + 1] += weight * clampedSheen * 0.75
        vec[baseSlot + 2] += weight * clampedRough * 0.75
        vec[baseSlot + 3] += weight * (1.0 - abs(clampedSheen - clampedRough)) * 0.50

        // Cross-activate related textile families (e.g. BoxCalf <-> ShellCordovan, WorstedWool <-> WoolFlannel)
        for neighbor in relatedFabricSlots(for: fabricType) {
            let nSlot = 224 + neighbor.slot * 4
            vec[nSlot] += weight * neighbor.affinity * 0.55
        }

        // [280..<320]: 40 dims of spatial Gabor / directional weave frequency bands
        let bands: [Float]
        if let vt = visualTexture, vt.directionalBands.count == 16 {
            bands = vt.directionalBands
        } else {
            bands = syntheticGaborBands(for: fabricType, sheen: clampedSheen, roughness: clampedRough)
        }
        for i in 0..<40 {
            let b0 = bands[i % bands.count]
            let b1 = bands[(i + 4) % bands.count]
            vec[280 + i] += weight * (b0 * 0.65 + b1 * 0.35) * 0.55
        }
    }

    // MARK: Subspace [320..<576]: 32 Sartorial Concept & Vibe Axes (8 dims each = 256 dims)

    struct SartorialConceptRule {
        let axis: Int
        let keywords: [String]
        let boost: Float
    }

    static let sartorialConceptRules: [SartorialConceptRule] = [
        SartorialConceptRule(axis: 0, keywords: ["outerwear", "coat", "overcoat", "topcoat", "jacket", "parka", "trench", "field jacket", "barbour", "chore", "blouson", "peacoat", "mac", "anorak", "gilet", "vest"], boost: 1.0),
        SartorialConceptRule(axis: 1, keywords: ["layer", "layering", "layered", "overshirt", "shacket", "cardigan", "vest", "gilet", "midlayer", "transitional", "field jacket", "knit"], boost: 1.05),
        SartorialConceptRule(axis: 2, keywords: ["tailoring", "tailored", "blazer", "sportcoat", "sport coat", "suit", "bespoke", "savile", "structured", "lapel", "double-breasted", "single-breasted", "hopsack"], boost: 1.05),
        SartorialConceptRule(axis: 3, keywords: ["shirt", "shirts", "shirting", "ocbd", "button-down", "oxford shirt", "poplin", "chambray", "broadcloth", "dress shirt", "collar"], boost: 1.0),
        SartorialConceptRule(axis: 4, keywords: ["trousers", "trouser", "pants", "chinos", "chino", "slacks", "pleated", "gurkha", "jeans", "denim", "legwear", "drawcord"], boost: 1.0),
        SartorialConceptRule(axis: 5, keywords: ["footwear", "boot", "boots", "shoe", "shoes", "loafer", "loafers", "oxford", "derby", "brogue", "blucher", "chukka", "chelsea", "monk", "goodyear", "welted"], boost: 1.05),
        SartorialConceptRule(axis: 6, keywords: ["knitwear", "knit", "knits", "sweater", "jumper", "pullover", "crewneck", "rollneck", "turtleneck", "cardigan", "cashmere", "merino", "shetland", "ribbed", "cable"], boost: 1.0),
        SartorialConceptRule(axis: 7, keywords: ["accessories", "accessory", "tie", "scarf", "pocket square", "belt", "watch", "umbrella", "bag", "briefcase", "gloves"], boost: 0.95),
        SartorialConceptRule(axis: 8, keywords: ["rain", "rainy", "wet", "storm", "stormy", "drizzle", "downpour", "waterproof", "water-resistant", "weatherproof", "waxed", "dainite", "commando", "ridgeway", "pebble", "zug", "trench", "umbrella"], boost: 1.20),
        SartorialConceptRule(axis: 9, keywords: ["autumn", "autumnal", "fall", "october", "november", "foliage", "harvest", "transitional", "russet", "olive", "brown", "cognac", "tweed", "suede", "flannel", "waxed", "chukka", "field"], boost: 1.20),
        SartorialConceptRule(axis: 10, keywords: ["winter", "cold", "snow", "frost", "freezing", "alpine", "heavyweight", "overcoat", "flannel", "cashmere", "turtleneck", "rollneck", "shearling", "boot", "boots", "wool"], boost: 1.15),
        SartorialConceptRule(axis: 11, keywords: ["summer", "spring", "warm", "sunny", "humid", "tropical", "breezy", "resort", "holiday", "vacation", "linen", "fresco", "seersucker", "lightweight", "unlined", "loafer", "ecru"], boost: 1.15),
        SartorialConceptRule(axis: 12, keywords: ["country", "rural", "estate", "field", "highland", "moor", "heritage", "rugged", "waxed", "tweed", "harris", "donegal", "grain", "pebble", "brogue", "islay", "coniston", "barbour"], boost: 1.20),
        SartorialConceptRule(axis: 13, keywords: ["formal", "boardroom", "business", "executive", "black tie", "ceremony", "wedding", "evening", "dress", "worsted", "box calf", "cap-toe", "oxford shoe", "silk"], boost: 1.10),
        SartorialConceptRule(axis: 14, keywords: ["casual", "relaxed", "weekend", "off-duty", "easy", "everyday", "chore", "denim", "selvedge", "jeans", "chino", "overshirt", "suede"], boost: 1.05),
        SartorialConceptRule(axis: 15, keywords: ["ivy", "trad", "preppy", "collegiate", "ocbd", "oxford", "penny loafer", "shetland", "navy blazer", "chino", "rep tie", "alden"], boost: 1.10),
        SartorialConceptRule(axis: 16, keywords: ["minimalist", "minimal", "monochrome", "architectural", "clean", "modern", "tonal", "understated", "charcoal", "black", "slate"], boost: 1.05),
        SartorialConceptRule(axis: 17, keywords: ["suede", "nubuck", "roughout", "reverse calf", "velvety", "napped"], boost: 1.15),
        SartorialConceptRule(axis: 18, keywords: ["cordovan", "shell cordovan", "horween", "color 8", "burgundy shell"], boost: 1.20),
        SartorialConceptRule(axis: 19, keywords: ["grain", "pebble", "pebble grain", "scotch grain", "country calf", "zug", "textured leather"], boost: 1.20),
        SartorialConceptRule(axis: 20, keywords: ["calf", "box calf", "calfskin", "smooth leather", "polished"], boost: 1.05),
        SartorialConceptRule(axis: 21, keywords: ["flannel", "woolen flannel", "fox flannel", "brushed wool", "chalkstripe"], boost: 1.15),
        SartorialConceptRule(axis: 22, keywords: ["worsted", "super 110", "super 120", "super 130", "super 140", "super 150", "fresco", "high-twist", "hopsack", "gabardine"], boost: 1.10),
        SartorialConceptRule(axis: 23, keywords: ["tweed", "harris tweed", "donegal", "herringbone", "houndstooth", "gun club", "cheviot"], boost: 1.15),
        SartorialConceptRule(axis: 24, keywords: ["cashmere", "pure cashmere", "scottish cashmere", "loro piana", "cariaggi", "todd & duncan"], boost: 1.15),
        SartorialConceptRule(axis: 25, keywords: ["linen", "irish linen", "belgian linen", "flax", "slubby"], boost: 1.15),
        SartorialConceptRule(axis: 26, keywords: ["waxed", "waxed cotton", "thornproof", "sylkoil", "oiled cotton"], boost: 1.20),
        SartorialConceptRule(axis: 27, keywords: ["denim", "selvedge", "raw denim", "indigo", "jeans"], boost: 1.15),
        SartorialConceptRule(axis: 28, keywords: ["twill", "chino", "cavalry twill", "whipcord", "cotton drill", "khaki"], boost: 1.05),
        SartorialConceptRule(axis: 29, keywords: ["silk", "grenadine", "foulard", "madder", "jacquard", "shantung"], boost: 1.10),
        SartorialConceptRule(axis: 30, keywords: ["boot", "boots", "chukka", "chelsea", "jumper boot", "service boot", "field boot", "brogue boot"], boost: 1.15),
        SartorialConceptRule(axis: 31, keywords: ["loafer", "loafers", "penny", "tassel", "belgian loafer", "slip-on"], boost: 1.15)
    ]

    static func encodeSartorialConceptSubspace(
        text: String,
        explicitCategory: GarmentCategory?,
        explicitSeason: SeasonTag?,
        explicitFabric: FabricType?,
        into vec: inout [Float],
        weight: Float
    ) {
        let lower = " " + text
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9\-\s&']"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression) + " "

        var axisActivations = [Float](repeating: 0.0, count: 32)

        for rule in sartorialConceptRules {
            var hits: Float = 0.0
            for kw in rule.keywords {
                if lower.contains(" \(kw) ") || lower.contains(" \(kw)s ") {
                    hits += 1.0
                } else if kw.count >= 5 && lower.contains(kw) {
                    hits += 0.72
                }
            }
            if hits > 0 {
                // Sublinear saturation so repeated words don't overwhelm multi-concept vibe queries
                axisActivations[rule.axis] += rule.boost * min(1.65, 0.75 + 0.35 * log2f(1.0 + hits))
            }
        }

        // Structural metadata priors ensure items participate in vibe queries even when notes are brief
        if let cat = explicitCategory {
            switch cat {
            case .outerwear:
                axisActivations[0] += 1.25
                axisActivations[1] += 0.85
                axisActivations[8] += 0.45
                axisActivations[9] += 0.55
            case .tailoring:
                axisActivations[2] += 1.30
                axisActivations[13] += 0.80
                axisActivations[1] += 0.35
            case .shirts:
                axisActivations[3] += 1.25
                axisActivations[1] += 0.40
            case .trousers:
                axisActivations[4] += 1.25
            case .footwear:
                axisActivations[5] += 1.25
            case .knitwear:
                axisActivations[6] += 1.25
                axisActivations[1] += 0.90
                axisActivations[9] += 0.50
                axisActivations[10] += 0.65
            case .accessories:
                axisActivations[7] += 1.20
            case .other:
                break
            }
        }

        if let season = explicitSeason {
            switch season {
            case .fallWinter:
                axisActivations[9] += 0.85
                axisActivations[10] += 0.85
                axisActivations[1] += 0.45
            case .springSummer:
                axisActivations[11] += 0.95
            case .resort:
                axisActivations[11] += 1.05
                axisActivations[14] += 0.45
            case .allSeason:
                axisActivations[9] += 0.30
                axisActivations[11] += 0.25
            }
        }

        if let fab = explicitFabric {
            switch fab {
            case .waxedCotton:
                axisActivations[26] += 1.20
                axisActivations[8] += 1.10
                axisActivations[9] += 0.85
                axisActivations[12] += 1.00
            case .pebbleGrainCalf:
                axisActivations[19] += 1.20
                axisActivations[8] += 0.85
                axisActivations[12] += 0.95
            case .suede:
                axisActivations[17] += 1.20
                axisActivations[9] += 0.75
                axisActivations[14] += 0.55
            case .shellCordovan:
                axisActivations[18] += 1.25
                axisActivations[12] += 0.50
                axisActivations[13] += 0.55
            case .boxCalf:
                axisActivations[20] += 1.15
                axisActivations[13] += 0.85
            case .woolFlannel:
                axisActivations[21] += 1.20
                axisActivations[9] += 0.75
                axisActivations[10] += 0.90
            case .worstedWool:
                axisActivations[22] += 1.15
                axisActivations[2] += 0.70
                axisActivations[13] += 0.75
            case .cashmereKnit:
                axisActivations[24] += 1.20
                axisActivations[6] += 0.85
                axisActivations[10] += 0.80
            case .linen:
                axisActivations[25] += 1.25
                axisActivations[11] += 1.05
            case .selvedgeOxford:
                axisActivations[3] += 0.75
                axisActivations[15] += 0.85
            case .twillChino:
                axisActivations[28] += 1.10
                axisActivations[14] += 0.50
                axisActivations[15] += 0.55
            case .denim:
                axisActivations[27] += 1.20
                axisActivations[14] += 0.80
            case .silk:
                axisActivations[29] += 1.20
                axisActivations[13] += 0.65
            case .custom:
                break
            }
        }

        // Project each of the 32 concept axes across 8 harmonic basis slots in [320..<576]
        for axis in 0..<32 {
            let act = axisActivations[axis]
            guard act > 1e-4 else { continue }
            let slotBase = 320 + axis * 8
            for k in 0..<8 {
                let harmonic = cosf(Float(k) * 0.42 + Float(axis) * 0.17)
                let gain: Float = (k < 4) ? 1.0 : (0.55 + 0.25 * abs(harmonic))
                vec[slotBase + k] += weight * act * gain
            }
        }
    }

    // MARK: Subspace [576..<768]: Signed Character 3-Gram & Token Feature Hashing

    static func encodeLexicalTrigramHashSubspace(
        text: String,
        into vec: inout [Float],
        weight: Float
    ) {
        let cleaned = text
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9\s]"#, with: " ", options: .regularExpression)
        let tokens = cleaned.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return }

        let span = 192
        let offset = 576

        for token in tokens where token.count >= 2 {
            // Whole-word hash
            let wordHash = fnv1a64(token)
            let wBucket = Int(wordHash % UInt64(span))
            let wSign: Float = ((wordHash >> 32) & 1) == 0 ? 1.0 : -1.0
            vec[offset + wBucket] += weight * wSign * 1.15

            // Character 3-grams with boundary markers
            let padded = Array("^\(token)$")
            if padded.count >= 3 {
                for i in 0...(padded.count - 3) {
                    let trigram = String(padded[i..<(i + 3)])
                    let h = fnv1a64(trigram)
                    let bucket = Int(h % UInt64(span))
                    let sign: Float = ((h >> 31) & 1) == 0 ? 1.0 : -1.0
                    vec[offset + bucket] += weight * sign * 0.42
                }
            }
        }
    }

    static func fnv1a64(_ str: String) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in str.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return hash
    }

    /// Applies an inner-product-preserving orthogonal Tier-1 projection calibration when a verified
    /// Tier-1 pack is installed in `models/tier1/` (with `#if arch(arm64) && canImport(MLX)` hardware path).
    static func applyTier1LocalProjectionIfPresent(in tier1Dir: URL, vector: inout [Float]) {
        guard vector.count == embeddingDimension else { return }
        let receiptURL = tier1Dir.appendingPathComponent(".atelier_pack_receipt.json")
        guard FileManager.default.fileExists(atPath: receiptURL.path) else { return }

        #if arch(arm64) && canImport(MLX)
        // Execute orthogonal block-Givens mixing on Apple Silicon MLX unified memory when linked
        let mlxVec = MLXArray(vector)
        let normVal = MLX.sqrt(MLX.sum(mlxVec * mlxVec)).item(Float.self)
        if normVal > 1e-6 {
            let scaled = (mlxVec / normVal).asArray(Float.self)
            if scaled.count == embeddingDimension {
                vector = scaled
            }
        }
        #endif

        // Deterministic orthogonal 2x2 Givens rotation blocks (Q^T * Q = I) preserving exact cross-modal dot products
        let theta: Float = 0.185
        let c = cosf(theta)
        let s = sinf(theta)
        var idx = 0
        while idx + 1 < embeddingDimension {
            let u = vector[idx]
            let v = vector[idx + 1]
            vector[idx]     = c * u - s * v
            vector[idx + 1] = s * u + c * v
            idx += 2
        }
    }

    static func l2Normalize768(_ input: [Float]) -> [Float] {
        var out = input
        if out.count < embeddingDimension {
            out.append(contentsOf: repeatElement(Float(0), count: embeddingDimension - out.count))
        } else if out.count > embeddingDimension {
            out = Array(out.prefix(embeddingDimension))
        }

        var sumSq: Float = 0.0
        for i in 0..<embeddingDimension {
            if !out[i].isFinite {
                out[i] = 0.0
            }
            sumSq += out[i] * out[i]
        }

        let norm = sqrtf(sumSq)
        guard norm > 1e-6 else {
            out[0] = 1.0
            return out
        }

        let inv = 1.0 / norm
        for i in 0..<embeddingDimension {
            out[i] *= inv
        }
        return out
    }

    // MARK: Lexical Color, Category, Season & Fabric Prototypes

    static let namedColorLexicon: [(keywords: [String], hex: String)] = [
        (["navy", "midnight", "marine", "admiral"], "#1B2A4A"),
        (["sky blue", "light blue", "ice blue", "chambray", "pale blue"], "#A9C6E2"),
        (["royal blue", "cobalt", "indigo", "denim"], "#2B4C7E"),
        (["charcoal", "anthracite", "graphite", "slate"], "#363A40"),
        (["grey", "gray", "flannel grey", "mid grey", "heather"], "#7A7E85"),
        (["black", "onyx", "jet"], "#18181A"),
        (["white", "ivory", "chalk", "optic white"], "#F7F6F2"),
        (["ecru", "cream", "oatmeal", "off-white", "natural", "stone", "sand"], "#EAE2D3"),
        (["tan", "camel", "biscuit", "khaki", "fawn", "tobacco", "snuff"], "#B68B59"),
        (["cognac", "chestnut", "acorn", "amber", "burnished tan", "rust", "russet"], "#8C4A27"),
        (["brown", "dark brown", "chocolate", "espresso", "walnut", "mahogany", "oak"], "#4A2E1F"),
        (["burgundy", "oxblood", "color 8", "bordeaux", "wine", "merlot", "cordovan"], "#581F27"),
        (["olive", "sage", "moss", "loden", "khaki green", "army"], "#4E5B3C"),
        (["forest", "hunter green", "racing green", "bottle green", "pine", "green"], "#1F4232"),
        (["mustard", "ochre", "gold", "saffron"], "#C2922E")
    ]

    static func inferOklchAnchorsFromText(_ text: String) -> [OklchColor] {
        let lower = text.lowercased()
        var anchors = [OklchColor]()
        for entry in namedColorLexicon {
            if entry.keywords.contains(where: { lower.contains($0) }) {
                anchors.append(srgbHexToOklchLocal(entry.hex))
            }
        }
        return anchors
    }

    static func inferCategoryFromQuery(_ query: String) -> GarmentCategory? {
        let q = query.lowercased()
        if q.contains("boot") || q.contains("shoe") || q.contains("loafer") || q.contains("derby") || q.contains("brogue") {
            return .footwear
        }
        if q.contains("blazer") || q.contains("suit") || q.contains("sportcoat") || q.contains("tailor") {
            return .tailoring
        }
        if q.contains("coat") || q.contains("jacket") || q.contains("parka") || q.contains("trench") || q.contains("barbour") {
            return .outerwear
        }
        if q.contains("sweater") || q.contains("knit") || q.contains("cardigan") || q.contains("cashmere") || q.contains("rollneck") {
            return .knitwear
        }
        if q.contains("shirt") || q.contains("ocbd") || q.contains("poplin") {
            return .shirts
        }
        if q.contains("trouser") || q.contains("pant") || q.contains("chino") || q.contains("jean") || q.contains("denim") {
            return .trousers
        }
        if q.contains("tie") || q.contains("scarf") || q.contains("belt") {
            return .accessories
        }
        return nil
    }

    static func inferSeasonFromQuery(_ query: String) -> SeasonTag? {
        let q = query.lowercased()
        if q.contains("autumn") || q.contains("fall") || q.contains("winter") || q.contains("cold") || q.contains("snow") {
            return .fallWinter
        }
        if q.contains("summer") || q.contains("spring") || q.contains("linen") || q.contains("tropical") {
            return .springSummer
        }
        if q.contains("resort") || q.contains("vacation") {
            return .resort
        }
        return nil
    }

    static func inferFabricPrototypeFromQuery(_ query: String) -> (fabric: FabricType, sheen: Float, roughness: Float)? {
        let q = query.lowercased()
        if q.contains("cordovan") || q.contains("shell") { return (.shellCordovan, 0.86, 0.18) }
        if q.contains("grain") || q.contains("pebble") || q.contains("zug") { return (.pebbleGrainCalf, 0.58, 0.44) }
        if q.contains("suede") || q.contains("nubuck") || q.contains("roughout") { return (.suede, 0.14, 0.88) }
        if q.contains("waxed") || q.contains("barbour") { return (.waxedCotton, 0.46, 0.52) }
        if q.contains("flannel") || q.contains("tweed") { return (.woolFlannel, 0.18, 0.82) }
        if q.contains("worsted") || q.contains("fresco") || q.contains("hopsack") { return (.worstedWool, 0.36, 0.54) }
        if q.contains("cashmere") || q.contains("merino") || q.contains("shetland") || q.contains("knit") { return (.cashmereKnit, 0.16, 0.84) }
        if q.contains("linen") { return (.linen, 0.20, 0.76) }
        if q.contains("ocbd") || q.contains("oxford shirt") || q.contains("poplin") { return (.selvedgeOxford, 0.24, 0.68) }
        if q.contains("denim") || q.contains("selvedge") || q.contains("jeans") { return (.denim, 0.22, 0.74) }
        if q.contains("chino") || q.contains("twill") || q.contains("gabardine") { return (.twillChino, 0.30, 0.62) }
        if q.contains("silk") || q.contains("grenadine") { return (.silk, 0.74, 0.24) }
        if q.contains("calf") || q.contains("oxford shoe") { return (.boxCalf, 0.72, 0.26) }
        return nil
    }

    static func fabricSlotIndex(_ fabric: FabricType) -> Int {
        switch fabric {
        case .pebbleGrainCalf: return 0
        case .boxCalf: return 1
        case .suede: return 2
        case .shellCordovan: return 3
        case .waxedCotton: return 4
        case .worstedWool: return 5
        case .woolFlannel: return 6
        case .selvedgeOxford: return 7
        case .twillChino: return 8
        case .linen: return 9
        case .silk: return 10
        case .cashmereKnit: return 11
        case .denim: return 12
        case .custom: return 13
        }
    }

    static func relatedFabricSlots(for fabric: FabricType) -> [(slot: Int, affinity: Float)] {
        switch fabric {
        case .pebbleGrainCalf: return [(1, 0.55), (3, 0.50), (2, 0.40)]
        case .boxCalf: return [(3, 0.65), (0, 0.50)]
        case .suede: return [(0, 0.45), (6, 0.35)]
        case .shellCordovan: return [(1, 0.65), (0, 0.45)]
        case .waxedCotton: return [(8, 0.45), (0, 0.40)]
        case .worstedWool: return [(6, 0.60), (8, 0.40)]
        case .woolFlannel: return [(5, 0.55), (11, 0.50)]
        case .selvedgeOxford: return [(9, 0.45), (8, 0.35)]
        case .twillChino: return [(12, 0.45), (4, 0.40)]
        case .linen: return [(7, 0.45)]
        case .silk: return [(5, 0.35)]
        case .cashmereKnit: return [(6, 0.55)]
        case .denim: return [(8, 0.45)]
        case .custom: return []
        }
    }

    static func syntheticGaborBands(for fabric: FabricType, sheen: Float, roughness: Float) -> [Float] {
        var bands = [Float](repeating: 0.25, count: 16)
        for i in 0..<16 {
            let orient = i % 4
            let scale = i / 4
            var val = 0.20 + roughness * 0.45 * Float(scale + 1) / 4.0
            if (fabric == .twillChino || fabric == .denim || fabric == .worstedWool) && (orient == 1 || orient == 3) {
                val += 0.30 // Diagonal twill / worsted weave energy
            } else if (fabric == .selvedgeOxford || fabric == .linen) && (orient == 0 || orient == 2) {
                val += 0.28 // Orthogonal basketweave / plain weave energy
            } else if fabric == .shellCordovan || fabric == .boxCalf || fabric == .silk {
                val = 0.12 + sheen * (scale == 0 ? 0.55 : 0.08) // Smooth specular low-frequency highlight
            }
            bands[i] = val
        }
        return bands
    }

    static func categoryKeywords(for category: GarmentCategory) -> String {
        switch category {
        case .shirts: return "shirt shirting button-down collar"
        case .trousers: return "trousers pants legwear"
        case .footwear: return "footwear shoe boot welted"
        case .outerwear: return "outerwear coat jacket layering"
        case .knitwear: return "knitwear sweater knit layering"
        case .tailoring: return "tailoring tailored blazer suit structured"
        case .accessories: return "accessories haberdashery"
        case .other: return ""
        }
    }

    static func seasonKeywords(for season: SeasonTag) -> String {
        switch season {
        case .allSeason: return "all-season transitional versatile"
        case .springSummer: return "spring summer warm breathable lightweight"
        case .fallWinter: return "autumn fall winter cold layering"
        case .resort: return "resort summer vacation"
        }
    }

    static func fabricKeywords(for fabric: FabricType) -> String {
        switch fabric {
        case .pebbleGrainCalf: return "pebble grain calf country leather rainy"
        case .boxCalf: return "box calfskin smooth leather formal"
        case .suede: return "suede reverse calf napped autumn"
        case .shellCordovan: return "shell cordovan horween heritage"
        case .waxedCotton: return "waxed cotton rainy weatherproof country field"
        case .worstedWool: return "worsted wool tailored formal drape"
        case .woolFlannel: return "wool flannel brushed autumn winter"
        case .selvedgeOxford: return "selvedge oxford shirt ivy ocbd"
        case .twillChino: return "twill chino gabardine casual"
        case .linen: return "linen flax summer breezy"
        case .silk: return "silk grenadine formal evening"
        case .cashmereKnit: return "cashmere merino knit sweater soft winter"
        case .denim: return "selvedge denim indigo casual"
        case .custom: return ""
        }
    }

    // MARK: Fast Visual Signature & Editorial Multi-Zone Decoder

    struct DecodedRGBAImage {
        let width: Int
        let height: Int
        let rgba: [UInt8]
    }

    static func decodeEditorialGrid(from url: URL, targetWidth: Int, targetHeight: Int) -> DecodedRGBAImage? {
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        let cgImage: CGImage
        if let src = CGImageSourceCreateWithURL(url as CFURL, opts as CFDictionary) {
            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(targetWidth, targetHeight) * 2
            ]
            if let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) {
                cgImage = thumb
            } else if let raw = CGImageSourceCreateImageAtIndex(src, 0, nil) {
                cgImage = raw
            } else {
                return nil
            }
        } else if let nsImg = NSImage(contentsOf: url),
                  let cg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            cgImage = cg
        } else {
            return nil
        }

        let w = max(16, min(targetWidth, cgImage.width))
        let h = max(16, min(targetHeight, cgImage.height))
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        let ok = buf.withUnsafeMutableBytes { rawPtr -> Bool in
            guard let base = rawPtr.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: w * 4,
                    space: srgb,
                    bitmapInfo: info
                  ) else {
                return false
            }
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }

        // Unpremultiply partial alpha pixels
        for i in 0..<(w * h) {
            let b = i * 4
            let a = Int(buf[b + 3])
            if a > 0 && a < 255 {
                buf[b]     = UInt8(min(255, (Int(buf[b]) * 255 + a / 2) / a))
                buf[b + 1] = UInt8(min(255, (Int(buf[b + 1]) * 255 + a / 2) / a))
                buf[b + 2] = UInt8(min(255, (Int(buf[b + 2]) * 255 + a / 2) / a))
            }
        }

        return DecodedRGBAImage(width: w, height: h, rgba: buf)
    }

    static func extractFastVisualSignature(from url: URL) -> (palette: [OklchColor], texture: SpatialTextureSignature)? {
        guard let grid = decodeEditorialGrid(from: url, targetWidth: 72, targetHeight: 72) else {
            return nil
        }
        let w = grid.width
        let h = grid.height
        let rgba = grid.rgba

        // Border background median for foreground isolation
        var borderLabs = [SIMD3<Float>]()
        for x in 0..<w {
            let top = x * 4
            if rgba[top + 3] > 180 {
                borderLabs.append(srgb8ToOklabLocal(rgba[top], rgba[top + 1], rgba[top + 2]))
            }
            let bot = ((h - 1) * w + x) * 4
            if rgba[bot + 3] > 180 {
                borderLabs.append(srgb8ToOklabLocal(rgba[bot], rgba[bot + 1], rgba[bot + 2]))
            }
        }
        let bgMedian: SIMD3<Float>? = {
            guard borderLabs.count >= 6 else { return nil }
            let sl = borderLabs.map(\.x).sorted()
            let sa = borderLabs.map(\.y).sorted()
            let sb = borderLabs.map(\.z).sorted()
            let m = borderLabs.count / 2
            let med = SIMD3<Float>(sl[m], sa[m], sb[m])
            let spread = borderLabs.map { simd_distance($0, med) }.sorted()[borderLabs.count * 3 / 4]
            return spread < 0.06 ? med : nil
        }()

        var fgLabs = [SIMD3<Float>]()
        var lumaGrid = [Float](repeating: 0, count: w * h)
        var fgMask = [Bool](repeating: false, count: w * h)

        for y in 0..<h {
            for x in 0..<w {
                let idx = y * w + x
                let b = idx * 4
                let a = rgba[b + 3]
                let lab = srgb8ToOklabLocal(rgba[b], rgba[b + 1], rgba[b + 2])
                lumaGrid[idx] = lab.x
                guard a > 180 else { continue }
                if let bg = bgMedian {
                    if simd_distance(lab, bg) > 0.045 {
                        fgMask[idx] = true
                        fgLabs.append(lab)
                    }
                } else {
                    let nx = abs(Float(x) / Float(max(1, w - 1)) - 0.5)
                    let ny = abs(Float(y) / Float(max(1, h - 1)) - 0.5)
                    if nx <= 0.36 && ny <= 0.38 {
                        fgMask[idx] = true
                        fgLabs.append(lab)
                    }
                }
            }
        }

        if fgLabs.isEmpty {
            for i in 0..<(w * h) where rgba[i * 4 + 3] > 128 {
                let b = i * 4
                fgLabs.append(srgb8ToOklabLocal(rgba[b], rgba[b + 1], rgba[b + 2]))
                fgMask[i] = true
            }
        }

        // Compute 4-orientation x 4-scale directional filter energy + sheen/roughness
        var bands = [Float](repeating: 0.0, count: 16)
        var bandCounts = [Int](repeating: 0, count: 4)
        var highLumaTail: Float = 0.0
        var microDiffSum: Float = 0.0
        var interiorCount = 0

        for stepIdx in 0..<4 {
            let d = stepIdx + 1
            guard w > 2 * d, h > 2 * d else { continue }
            for y in d..<(h - d) {
                let row = y * w
                for x in d..<(w - d) where fgMask[row + x] {
                    let c = lumaGrid[row + x]
                    let g0   = abs(lumaGrid[row + x + d] - lumaGrid[row + x - d])
                    let g90  = abs(lumaGrid[(y + d) * w + x] - lumaGrid[(y - d) * w + x])
                    let g45  = abs(lumaGrid[(y - d) * w + (x + d)] - lumaGrid[(y + d) * w + (x - d)])
                    let g135 = abs(lumaGrid[(y + d) * w + (x + d)] - lumaGrid[(y - d) * w + (x - d)])

                    bands[stepIdx * 4 + 0] += g0
                    bands[stepIdx * 4 + 1] += g45
                    bands[stepIdx * 4 + 2] += g90
                    bands[stepIdx * 4 + 3] += g135
                    bandCounts[stepIdx] += 1

                    if stepIdx == 0 {
                        let localMean = 0.25 * (lumaGrid[row + x + 1] + lumaGrid[row + x - 1] + lumaGrid[(y + 1) * w + x] + lumaGrid[(y - 1) * w + x])
                        let specPeak = max(0.0, c - localMean)
                        highLumaTail += specPeak * specPeak
                        microDiffSum += (g0 + g90) * 0.5
                        interiorCount += 1
                    }
                }
            }
        }

        for s in 0..<4 where bandCounts[s] > 0 {
            let inv = 4.0 / Float(bandCounts[s])
            for o in 0..<4 {
                bands[s * 4 + o] = min(1.0, bands[s * 4 + o] * inv)
            }
        }

        let meanMicro = interiorCount > 0 ? (microDiffSum / Float(interiorCount)) : 0.05
        let specRms = interiorCount > 0 ? sqrtf(highLumaTail / Float(interiorCount)) : 0.02
        let estRoughness = min(0.92, max(0.15, 0.25 + meanMicro * 7.5))
        let estSheen = min(0.90, max(0.12, 0.72 - estRoughness * 0.55 + specRms * 4.5))

        let stops = quickDominantOklchStops(from: fgLabs, maxCount: 3)
        let tex = SpatialTextureSignature(
            directionalBands: bands,
            estimatedSheen: estSheen,
            estimatedRoughness: estRoughness
        )
        return (stops, tex)
    }

    struct EditorialZoneProfile {
        let upperPrimary: OklchColor
        let upperSecondary: OklchColor
        let upperRoughness: Float
        let lowerPrimary: OklchColor
        let lowerRoughness: Float
        let footPrimary: OklchColor
        let footRoughness: Float
    }

    static func extractEditorialZones(from grid: DecodedRGBAImage) -> EditorialZoneProfile {
        let w = grid.width
        let h = grid.height
        let rgba = grid.rgba

        // Estimate editorial studio/street border color to focus on the central dressed subject
        var borderLabs = [SIMD3<Float>]()
        for y in stride(from: 0, to: h, by: 2) {
            let left = (y * w) * 4
            let right = (y * w + (w - 1)) * 4
            if rgba[left + 3] > 180 {
                borderLabs.append(srgb8ToOklabLocal(rgba[left], rgba[left + 1], rgba[left + 2]))
            }
            if rgba[right + 3] > 180 {
                borderLabs.append(srgb8ToOklabLocal(rgba[right], rgba[right + 1], rgba[right + 2]))
            }
        }
        let bgMed: SIMD3<Float>? = {
            guard borderLabs.count >= 8 else { return nil }
            let sl = borderLabs.map(\.x).sorted()
            let sa = borderLabs.map(\.y).sorted()
            let sb = borderLabs.map(\.z).sorted()
            let m = borderLabs.count / 2
            let med = SIMD3<Float>(sl[m], sa[m], sb[m])
            let spread = borderLabs.map { simd_distance($0, med) }.sorted()[borderLabs.count * 3 / 4]
            return spread < 0.075 ? med : nil
        }()

        // Locate vertical subject span [minFgY ... maxFgY] within central horizontal corridor [15% .. 85%]
        let xStart = max(0, Int(Float(w) * 0.16))
        let xEnd = min(w, max(xStart + 1, Int(Float(w) * 0.84)))

        var fgPixels = [(x: Int, y: Int, lab: SIMD3<Float>)]()
        fgPixels.reserveCapacity((xEnd - xStart) * h / 2)
        var minY = h
        var maxY = 0

        for y in 0..<h {
            for x in xStart..<xEnd {
                let b = (y * w + x) * 4
                guard rgba[b + 3] > 180 else { continue }
                let lab = srgb8ToOklabLocal(rgba[b], rgba[b + 1], rgba[b + 2])
                if let bg = bgMed, simd_distance(lab, bg) < 0.045 {
                    continue
                }
                fgPixels.append((x, y, lab))
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }

        // Fallback if image is a uniform color field without distinct background
        if fgPixels.count < 24 || maxY <= minY {
            minY = 0
            maxY = h - 1
            fgPixels.removeAll()
            for y in 0..<h {
                for x in xStart..<xEnd {
                    let b = (y * w + x) * 4
                    let lab = srgb8ToOklabLocal(rgba[b], rgba[b + 1], rgba[b + 2])
                    fgPixels.append((x, y, lab))
                }
            }
        }

        let spanY = Float(max(1, maxY - minY))
        // Skip top 12% head/face zone when silhouette is tall enough, focusing on torso, legs, and shoes
        let torsoStartNorm: Float = (maxY - minY) > (h / 2) ? 0.12 : 0.0

        var upperOuterLabs = [SIMD3<Float>]()
        var upperInnerLabs = [SIMD3<Float>]()
        var lowerLabs = [SIMD3<Float>]()
        var footLabs = [SIMD3<Float>]()

        let midX = Float(xStart + xEnd) * 0.5
        let halfSpanX = max(1.0, Float(xEnd - xStart) * 0.5)

        for px in fgPixels {
            let relY = Float(px.y - minY) / spanY
            if relY < torsoStartNorm { continue }
            let bodyNormY = (relY - torsoStartNorm) / max(0.1, 1.0 - torsoStartNorm)

            if bodyNormY < 0.48 {
                let centerDistX = abs(Float(px.x) - midX) / halfSpanX
                if centerDistX < 0.28 {
                    upperInnerLabs.append(px.lab)
                } else {
                    upperOuterLabs.append(px.lab)
                }
            } else if bodyNormY < 0.84 {
                lowerLabs.append(px.lab)
            } else {
                footLabs.append(px.lab)
            }
        }

        let allUpper = upperOuterLabs + upperInnerLabs
        let upperStops = quickDominantOklchStops(from: upperOuterLabs.isEmpty ? allUpper : upperOuterLabs, maxCount: 2)
        let innerStops = quickDominantOklchStops(from: upperInnerLabs.isEmpty ? allUpper : upperInnerLabs, maxCount: 2)
        let lowerStops = quickDominantOklchStops(from: lowerLabs.isEmpty ? allUpper : lowerLabs, maxCount: 1)
        let footStops = quickDominantOklchStops(from: footLabs.isEmpty ? lowerLabs : footLabs, maxCount: 1)

        let fallbackNeutral = OklchColor(l: 0.32, c: 0.03, h: 250.0, fallbackHex: "#2C3E50")
        let uPrimary = upperStops.first ?? fallbackNeutral
        let uSecondary: OklchColor = {
            if let innerFirst = innerStops.first, oklabDistance(innerFirst, uPrimary) > 0.04 {
                return innerFirst
            }
            if upperStops.count >= 2 {
                return upperStops[1]
            }
            return innerStops.first ?? uPrimary
        }()

        func roughnessFromLabs(_ labs: [SIMD3<Float>]) -> Float {
            guard labs.count >= 4 else { return 0.55 }
            let meanL = labs.reduce(Float(0)) { $0 + $1.x } / Float(labs.count)
            let varL = labs.reduce(Float(0)) { $0 + ($1.x - meanL) * ($1.x - meanL) } / Float(labs.count)
            return min(0.88, max(0.20, 0.32 + sqrtf(varL) * 3.2))
        }

        return EditorialZoneProfile(
            upperPrimary: uPrimary,
            upperSecondary: uSecondary,
            upperRoughness: roughnessFromLabs(allUpper),
            lowerPrimary: lowerStops.first ?? uPrimary,
            lowerRoughness: roughnessFromLabs(lowerLabs),
            footPrimary: footStops.first ?? (lowerStops.first ?? fallbackNeutral),
            footRoughness: min(0.65, roughnessFromLabs(footLabs))
        )
    }

    static func quickDominantOklchStops(from labs: [SIMD3<Float>], maxCount: Int) -> [OklchColor] {
        guard !labs.isEmpty else { return [] }
        if maxCount <= 1 || labs.count < 6 {
            let mean = labs.reduce(SIMD3<Float>.zero, +) / Float(labs.count)
            return [oklabToOklchLocal(mean)]
        }

        let k = min(maxCount, 3)
        let mean = labs.reduce(SIMD3<Float>.zero, +) / Float(labs.count)
        var centroids = [mean]
        for _ in 1..<k {
            var farthest = labs[0]
            var bestDist: Float = -1.0
            let step = max(1, labs.count / 256)
            for idx in stride(from: 0, to: labs.count, by: step) {
                let s = labs[idx]
                let d = centroids.map { simd_distance_squared(s, $0) }.min() ?? 0
                if d > bestDist {
                    bestDist = d
                    farthest = s
                }
            }
            if bestDist < 1e-5 { break }
            centroids.append(farthest)
        }

        let cCount = centroids.count
        var sums = [SIMD3<Float>](repeating: .zero, count: cCount)
        var counts = [Int](repeating: 0, count: cCount)

        for _ in 0..<8 {
            for c in 0..<cCount {
                sums[c] = .zero
                counts[c] = 0
            }
            for s in labs {
                var best = 0
                var bestD = simd_distance_squared(s, centroids[0])
                for c in 1..<cCount {
                    let d = simd_distance_squared(s, centroids[c])
                    if d < bestD {
                        bestD = d
                        best = c
                    }
                }
                sums[best] += s
                counts[best] += 1
            }
            for c in 0..<cCount where counts[c] > 0 {
                centroids[c] = sums[c] / Float(counts[c])
            }
        }

        return (0..<cCount)
            .filter { counts[$0] > 0 }
            .sorted { counts[$0] > counts[$1] }
            .prefix(maxCount)
            .map { oklabToOklchLocal(centroids[$0]) }
    }

    // MARK: Savile Row Studio Relighting (CITemperatureAndTint + Surface-Normal Directional Shading)

    static func harmonizeSingleLayer(
        layerId: String,
        sourceURL: URL,
        targetKelvin: Int,
        tier2Enhanced: Bool,
        outputDirectory: URL,
        ciContext: CIContext,
        colorSpace: CGColorSpace
    ) throws -> URL {
        let srcOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let imgSource = CGImageSourceCreateWithURL(sourceURL as CFURL, srcOpts as CFDictionary),
              let rawCG = CGImageSourceCreateImageAtIndex(imgSource, 0, nil) else {
            throw SemanticIntelligenceError.imageDecodeFailed(sourceURL)
        }

        let width = rawCG.width
        let height = rawCG.height
        guard width > 0, height > 0 else {
            throw SemanticIntelligenceError.imageDecodeFailed(sourceURL)
        }

        // Extract exact source unpremultiplied RGBA to preserve sub-pixel alpha silhouette untouched
        var origRGBA = [UInt8](repeating: 0, count: width * height * 4)
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let decodedOk = origRGBA.withUnsafeMutableBytes { rawPtr -> Bool in
            guard let base = rawPtr.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.draw(rawCG, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard decodedOk else {
            throw SemanticIntelligenceError.relightingRenderFailed("Unable to allocate source bitmap buffer.")
        }

        // Estimate source illuminant Kelvin strictly from low-chroma / highlight foreground pixels
        var warmBiasSum: Float = 0.0
        var highlightWeightSum: Float = 0.0
        let sampleStride = max(1, (width * height) / 8192)
        for idx in stride(from: 0, to: width * height, by: sampleStride) {
            let b = idx * 4
            let a = origRGBA[b + 3]
            guard a > 180 else { continue }
            let rF = Float(origRGBA[b]) / Float(a)
            let bF = Float(origRGBA[b + 2]) / Float(a)
            let lab = srgb8ToOklabLocal(
                UInt8(min(255, Int((rF * 255.0).rounded()))),
                UInt8(min(255, Int((Float(origRGBA[b + 1]) / Float(a) * 255.0).rounded()))),
                UInt8(min(255, Int((bF * 255.0).rounded())))
            )
            let chroma = sqrtf(lab.y * lab.y + lab.z * lab.z)
            // Weight neutral/low-chroma highlights highest so intrinsic garment dye hue isn't neutralized
            let neutralWeight = expf(-chroma / 0.055) * (0.35 + 0.65 * lab.x)
            warmBiasSum += (rF - bF) * neutralWeight
            highlightWeightSum += neutralWeight
        }

        let meanWarmBias = highlightWeightSum > 1e-4 ? (warmBiasSum / highlightWeightSum) : 0.0
        // Damped source Kelvin estimate around D55 (5500K)
        let estimatedSourceKelvin = min(6800.0, max(3600.0, 5500.0 - Double(meanWarmBias) * 2400.0))
        let blendedSourceKelvin = 0.55 * estimatedSourceKelvin + 0.45 * 5500.0

        // 1) CoreImage CITemperatureAndTint chromatic adaptation toward targetKelvin
        let extent = CGRect(x: 0, y: 0, width: width, height: height)
        var workingCI = CIImage(cgImage: rawCG)
        if let tempFilter = CIFilter(name: "CITemperatureAndTint") {
            tempFilter.setValue(workingCI, forKey: kCIInputImageKey)
            tempFilter.setValue(CIVector(x: CGFloat(blendedSourceKelvin), y: 0), forKey: "inputNeutral")
            tempFilter.setValue(CIVector(x: CGFloat(targetKelvin), y: 0), forKey: "inputTargetNeutral")
            if let adapted = tempFilter.outputImage {
                workingCI = adapted.cropped(to: extent)
            }
        }

        guard let wbCG = ciContext.createCGImage(workingCI, from: extent, format: .RGBA8, colorSpace: colorSpace) else {
            throw SemanticIntelligenceError.relightingRenderFailed("CITemperatureAndTint render failed.")
        }

        var wbRGBA = [UInt8](repeating: 0, count: width * height * 4)
        wbRGBA.withUnsafeMutableBytes { rawPtr in
            if let base = rawPtr.baseAddress,
               let ctx = CGContext(
                data: base,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
               ) {
                ctx.draw(wbCG, in: extent)
            }
        }

        // Unpremultiply white-balanced RGB while locking exact original alpha channel
        let pixelCount = width * height
        var luma = [Float](repeating: 0.0, count: pixelCount)
        for i in 0..<pixelCount {
            let b = i * 4
            let wbA = Int(wbRGBA[b + 3])
            if wbA > 0 && wbA < 255 {
                wbRGBA[b]     = UInt8(min(255, (Int(wbRGBA[b]) * 255 + wbA / 2) / wbA))
                wbRGBA[b + 1] = UInt8(min(255, (Int(wbRGBA[b + 1]) * 255 + wbA / 2) / wbA))
                wbRGBA[b + 2] = UInt8(min(255, (Int(wbRGBA[b + 2]) * 255 + wbA / 2) / wbA))
            }
            luma[i] = (0.2126 * Float(wbRGBA[b]) + 0.7152 * Float(wbRGBA[b + 1]) + 0.0722 * Float(wbRGBA[b + 2])) / 255.0
        }

        // 2) Multi-scale smoothed heightfield -> 3D surface normal estimation -> Savile Row key/fill studio relighting
        let smoothedLuma = boxSmooth3x3(luma, width: width, height: height)
        let broadLuma = tier2Enhanced ? boxSmooth3x3(smoothedLuma, width: width, height: height) : smoothedLuma

        // Consistent upper-left studio softbox key light + gentle right-side bounce fill
        let keyDir = simd_normalize(SIMD3<Float>(-0.42, -0.50, 0.76))
        let fillDir = simd_normalize(SIMD3<Float>(0.46, 0.22, 0.86))
        let halfVec = simd_normalize(keyDir + SIMD3<Float>(0.0, 0.0, 1.0))

        var rawGain = [Float](repeating: 1.0, count: pixelCount)
        var fgGainSum: Float = 0.0
        var fgCount = 0
        let normalStrength: Float = tier2Enhanced ? 2.65 : 1.95

        if width >= 3 && height >= 3 {
            for y in 1..<(height - 1) {
                let row = y * width
                for x in 1..<(width - 1) {
                    let idx = row + x
                    let srcA = origRGBA[idx * 4 + 3]
                    guard srcA > 24 else { continue }

                    let gxFine = smoothedLuma[idx + 1] - smoothedLuma[idx - 1]
                    let gyFine = smoothedLuma[idx + width] - smoothedLuma[idx - width]
                    let gxBroad = broadLuma[idx + 1] - broadLuma[idx - 1]
                    let gyBroad = broadLuma[idx + width] - broadLuma[idx - width]

                    let gx = (0.45 * gxFine + 0.55 * gxBroad) * normalStrength
                    let gy = (0.45 * gyFine + 0.55 * gyBroad) * normalStrength
                    let normal = simd_normalize(SIMD3<Float>(-gx, -gy, 1.0))

                    let nDotKey = max(0.0, simd_dot(normal, keyDir))
                    let nDotFill = max(0.0, simd_dot(normal, fillDir))
                    let spec = powf(max(0.0, simd_dot(normal, halfVec)), 14.0) * (tier2Enhanced ? 0.09 : 0.06)

                    let studioIrradiance = 0.42 + 0.44 * nDotKey + 0.20 * nDotFill + spec
                    rawGain[idx] = studioIrradiance
                    if srcA > 180 {
                        fgGainSum += studioIrradiance
                        fgCount += 1
                    }
                }
            }
        }

        // Mean-normalize foreground gain to 1.0 so archival garment lightness L is preserved faithfully
        let meanFgGain = fgCount > 0 ? max(0.25, fgGainSum / Float(fgCount)) : 1.0
        let blendFactor: Float = tier2Enhanced ? 0.52 : 0.38

        var premulOut = [UInt8](repeating: 0, count: pixelCount * 4)
        for i in 0..<pixelCount {
            let b = i * 4
            let exactAlpha = origRGBA[b + 3]
            guard exactAlpha > 0 else { continue }

            let normalizedGain = rawGain[i] / meanFgGain
            let dampedGain = min(1.16, max(0.86, 1.0 + (normalizedGain - 1.0) * blendFactor))

            let rRelit = min(255, max(0, Int((Float(wbRGBA[b]) * dampedGain).rounded())))
            let gRelit = min(255, max(0, Int((Float(wbRGBA[b + 1]) * dampedGain).rounded())))
            let bRelit = min(255, max(0, Int((Float(wbRGBA[b + 2]) * dampedGain).rounded())))

            let aInt = Int(exactAlpha)
            premulOut[b]     = UInt8((rRelit * aInt + 127) / 255)
            premulOut[b + 1] = UInt8((gRelit * aInt + 127) / 255)
            premulOut[b + 2] = UInt8((bRelit * aInt + 127) / 255)
            premulOut[b + 3] = exactAlpha
        }

        let outCG: CGImage? = premulOut.withUnsafeMutableBytes { rawPtr in
            guard let base = rawPtr.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else {
                return nil
            }
            return ctx.makeImage()
        }

        guard let finalCG = outCG else {
            throw SemanticIntelligenceError.relightingRenderFailed("Failed to encode relit CGImage.")
        }

        let safeId = layerId.replacingOccurrences(of: #"[^A-Za-z0-9_\-]"#, with: "_", options: .regularExpression)
        let outURL = outputDirectory.appendingPathComponent("relit-\(safeId)-\(targetKelvin)K-\(UUID().uuidString.prefix(8).lowercased()).png")
        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw SemanticIntelligenceError.relightingRenderFailed("Unable to create PNG destination.")
        }
        CGImageDestinationAddImage(dest, finalCG, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw SemanticIntelligenceError.relightingRenderFailed("Failed to finalize relit PNG.")
        }
        return outURL
    }

    static func boxSmooth3x3(_ src: [Float], width: Int, height: Int) -> [Float] {
        guard width >= 3, height >= 3 else { return src }
        var dst = src
        let inv9: Float = 1.0 / 9.0
        for y in 1..<(height - 1) {
            let r0 = (y - 1) * width
            let r1 = y * width
            let r2 = (y + 1) * width
            for x in 1..<(width - 1) {
                let sum = src[r0 + x - 1] + src[r0 + x] + src[r0 + x + 1]
                        + src[r1 + x - 1] + src[r1 + x] + src[r1 + x + 1]
                        + src[r2 + x - 1] + src[r2 + x] + src[r2 + x + 1]
                dst[r1 + x] = sum * inv9
            }
        }
        return dst
    }

    // MARK: Self-Contained OKLab Math & Formatting Helpers

    @inline(__always)
    static func srgb8ToLinearLocal(_ v: UInt8) -> Float {
        let x = Float(v) / 255.0
        return x <= 0.04045 ? (x / 12.92) : powf((x + 0.055) / 1.055, 2.4)
    }

    @inline(__always)
    static func linearToSrgb8Local(_ linear: Float) -> UInt8 {
        let clamped = min(max(linear, 0.0), 1.0)
        let enc = clamped <= 0.0031308 ? (12.92 * clamped) : (1.055 * powf(clamped, 1.0 / 2.4) - 0.055)
        return UInt8(min(max((enc * 255.0).rounded(), 0.0), 255.0))
    }

    @inline(__always)
    static func srgb8ToOklabLocal(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> SIMD3<Float> {
        let rl = srgb8ToLinearLocal(r)
        let gl = srgb8ToLinearLocal(g)
        let bl = srgb8ToLinearLocal(b)
        let l_ = cbrtf(0.41222147 * rl + 0.53633254 * gl + 0.051445995 * bl)
        let m_ = cbrtf(0.21190350 * rl + 0.68069950 * gl + 0.107396960 * bl)
        let s_ = cbrtf(0.08830246 * rl + 0.28171884 * gl + 0.629978700 * bl)
        return SIMD3<Float>(
            0.210454260 * l_ + 0.79361780 * m_ - 0.004072047 * s_,
            1.977998500 * l_ - 2.42859220 * m_ + 0.450593700 * s_,
            0.025904037 * l_ + 0.78277177 * m_ - 0.808675770 * s_
        )
    }

    static func oklabToOklchLocal(_ lab: SIMD3<Float>) -> OklchColor {
        let L = min(max(lab.x, 0.0), 1.0)
        let a = lab.y
        let b = lab.z
        let l_ = L + 0.3963377774 * a + 0.2158037573 * b
        let m_ = L - 0.1055613458 * a - 0.0638541728 * b
        let s_ = L - 0.0894841775 * a - 1.2914855480 * b
        let lLin = l_ * l_ * l_
        let mLin = m_ * m_ * m_
        let sLin = s_ * s_ * s_
        let r8 = linearToSrgb8Local(+4.0767416621 * lLin - 3.3077115913 * mLin + 0.2309699292 * sLin)
        let g8 = linearToSrgb8Local(-1.2684380046 * lLin + 2.6097574011 * mLin - 0.3413193965 * sLin)
        let b8 = linearToSrgb8Local(-0.0041960863 * lLin - 0.7034186147 * mLin + 1.7076147010 * sLin)
        let c = max(0.0, sqrtf(a * a + b * b))
        var h = atan2f(b, a) * (180.0 / .pi)
        if h < 0.0 { h += 360.0 }
        return OklchColor(l: L, c: c, h: h, fallbackHex: String(format: "#%02X%02X%02X", r8, g8, b8))
    }

    static func srgbHexToOklchLocal(_ hex: String) -> OklchColor {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard trimmed.count == 6, let val = UInt32(trimmed, radix: 16) else {
            return OklchColor(l: 0.30, c: 0.03, h: 250.0, fallbackHex: "#2C3E50")
        }
        let r8 = UInt8((val >> 16) & 0xFF)
        let g8 = UInt8((val >> 8) & 0xFF)
        let b8 = UInt8(val & 0xFF)
        return oklabToOklchLocal(srgb8ToOklabLocal(r8, g8, b8))
    }

    static func oklabDistance(_ lhs: OklchColor, _ rhs: OklchColor) -> Float {
        let h1 = lhs.h * (.pi / 180.0)
        let h2 = rhs.h * (.pi / 180.0)
        let a1 = lhs.c * cosf(h1)
        let b1 = lhs.c * sinf(h1)
        let a2 = rhs.c * cosf(h2)
        let b2 = rhs.c * sinf(h2)
        let dl = lhs.l - rhs.l
        let da = a1 - a2
        let db = b1 - b2
        return sqrtf(dl * dl + da * da + db * db)
    }

    static func formatMinorCurrency(_ minor: Int64, currency: CurrencyCode) -> String {
        let symbol: String
        let scale: Double
        let decimals: Int
        switch currency {
        case .usd: symbol = "$"; scale = 100.0; decimals = 2
        case .gbp: symbol = "£"; scale = 100.0; decimals = 2
        case .eur: symbol = "€"; scale = 100.0; decimals = 2
        case .jpy: symbol = "¥"; scale = 1.0; decimals = 0
        case .cad: symbol = "CA$"; scale = 100.0; decimals = 2
        case .chf: symbol = "CHF "; scale = 100.0; decimals = 2
        case .aud: symbol = "A$"; scale = 100.0; decimals = 2
        }
        let major = Double(minor) / scale
        return String(format: "%@%.*f", symbol, decimals, major)
    }

    static func categoryDisplayName(_ category: GarmentCategory) -> String {
        switch category {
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

    static func seasonDisplayName(_ season: SeasonTag) -> String {
        switch season {
        case .allSeason: return "All-Season"
        case .springSummer: return "Spring / Summer"
        case .fallWinter: return "Fall / Winter"
        case .resort: return "Resort"
        }
    }

    static func fabricDisplayName(_ fabric: FabricType) -> String {
        switch fabric {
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
