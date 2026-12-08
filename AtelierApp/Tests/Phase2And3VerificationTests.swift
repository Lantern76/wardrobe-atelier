import Foundation
import XCTest
#if canImport(AtelierCore)
import AtelierCore
#endif

final class Phase2And3VerificationTests: XCTestCase {
    private var tempWorkspaceURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let base = FileManager.default.temporaryDirectory
        tempWorkspaceURL = base.appendingPathComponent(
            "WardrobeAtelierPhase2And3Tests-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: tempWorkspaceURL,
            withIntermediateDirectories: true
        )
    }

    override func tearDownWithError() throws {
        if let tempWorkspaceURL, FileManager.default.fileExists(atPath: tempWorkspaceURL.path) {
            try? FileManager.default.removeItem(at: tempWorkspaceURL)
        }
        tempWorkspaceURL = nil
        try super.tearDownWithError()
    }

    // MARK: - 1. Tier-0 Offline Receipt & Care-Tag Heuristic Extraction (0 Network Calls)

    func testTier0ReceiptAndCareTagOfflineParsingGbpAndUsd() {
        let gbpInvoiceAndCareTag = """
        LOCKIE OF HAWICK — SCOTTISH KNITWEAR DISPATCH INVOICE
        Order Ref: #LH-2026-8842
        Garment: 4-Ply Cable Crewneck — Fiber Care Tag: 100% Scottish Cashmere
        MSRP: £495.00
        Sale Price: £395.00
        Shipping: £25.00
        Customs Duty: $34.50 USD
        Order Total: £420.00 GBP
        Dispatched via DHL Express
        Tracking Number: JD014600009876543210
        """

        let gbpExtracted = Tier0VisionPipeline.parseReceiptOrCareTagText(gbpInvoiceAndCareTag)
        XCTAssertEqual(gbpExtracted.currencyIso, "GBP")
        XCTAssertEqual(gbpExtracted.price ?? 0.0, 420.0, accuracy: 0.01)
        XCTAssertEqual(gbpExtracted.retailPrice ?? 0.0, 495.0, accuracy: 0.01)
        XCTAssertEqual(gbpExtracted.shippingCost ?? 0.0, 25.0, accuracy: 0.01)
        XCTAssertEqual(gbpExtracted.dutyUsd ?? 0.0, 34.5, accuracy: 0.01)
        XCTAssertEqual(gbpExtracted.orderRef, "Order #LH-2026-8842")
        XCTAssertEqual(gbpExtracted.carrier, "DHL")
        XCTAssertEqual(gbpExtracted.tracking, "JD014600009876543210")
        XCTAssertEqual(gbpExtracted.fiberComposition, "100% Scottish Cashmere")

        let usdInvoiceAndCareTag = """
        MERCER & SONS — BESPOKE HABERDASHERY RECEIPT
        Currency: USD
        Order Number: MS-2026-4410
        Shell: 100% Scottish Cashmere
        Retail Price: $680.00
        Shipping: $18.00
        Import Duty: $22.00
        Total Paid: $545.00
        Courier: DHL Global
        Waybill: 7748291045
        """

        let usdExtracted = Tier0VisionPipeline.parseReceiptOrCareTagText(usdInvoiceAndCareTag)
        XCTAssertEqual(usdExtracted.currencyIso, "USD")
        XCTAssertEqual(usdExtracted.price ?? 0.0, 545.0, accuracy: 0.01)
        XCTAssertEqual(usdExtracted.retailPrice ?? 0.0, 680.0, accuracy: 0.01)
        XCTAssertEqual(usdExtracted.shippingCost ?? 0.0, 18.0, accuracy: 0.01)
        XCTAssertEqual(usdExtracted.dutyUsd ?? 0.0, 22.0, accuracy: 0.01)
        XCTAssertEqual(usdExtracted.orderRef, "Order #MS-2026-4410")
        XCTAssertEqual(usdExtracted.carrier, "DHL")
        XCTAssertEqual(usdExtracted.tracking, "7748291045")
        XCTAssertEqual(usdExtracted.fiberComposition, "100% Scottish Cashmere")
    }

    // MARK: - 2. ModelPackManager Privacy Guardrails & Streaming SHA-256 Checksum Rejection

    @MainActor
    func testModelPackManagerBuiltInTier0ZeroLaunchDownloadsAndChecksumRejection() throws {
        let shared = ModelPackManager.shared

        // Tier 0 is built-in (0 MB overhead) and active immediately
        XCTAssertEqual(shared.state(for: .tier0), .builtInActive)
        XCTAssertTrue(shared.isTierInstalled(.tier0))
        XCTAssertGreaterThan(shared.physicalMemoryGiB, 0)

        // Zero unprompted downloads on launch across all tiers
        for tier in IntelligenceTierId.allCases {
            if case .downloading = shared.state(for: tier) {
                XCTFail("Expected zero active downloads on launch, but \(tier.rawValue) was downloading")
            }
        }

        // Verify offline pack folder import rejects SHA-256 mismatch and purges corrupt files
        let isolatedModelsRoot = tempWorkspaceURL.appendingPathComponent("isolated-models", isDirectory: true)
        let manager = ModelPackManager(customRootDirectory: isolatedModelsRoot)

        XCTAssertEqual(manager.state(for: .tier0), .builtInActive)
        XCTAssertEqual(manager.state(for: .tier1), .notInstalled)
        XCTAssertThrowsError(try manager.deleteInstalledPack(for: .tier0)) { error in
            XCTAssertEqual(error as? ModelPackError, .cannotModifyBuiltInTier0)
        }

        let corruptPackFolder = tempWorkspaceURL.appendingPathComponent("corrupt-tier1-pack", isDirectory: true)
        try FileManager.default.createDirectory(at: corruptPackFolder, withIntermediateDirectories: true)

        let payloadFile = corruptPackFolder.appendingPathComponent("siglip2-encoder-q4.bin")
        try Data("tampered-or-truncated-model-bytes".utf8).write(to: payloadFile, options: .atomic)

        // Declare an intentionally mismatched 64-character SHA-256 digest in manifest.json
        let mismatchedHex = String(repeating: "a", count: 64)
        let manifestObj: [String: Any] = [
            "files": [
                "siglip2-encoder-q4.bin": mismatchedHex,
            ],
        ]
        let manifestData = try JSONSerialization.data(withJSONObject: manifestObj, options: [.prettyPrinted])
        try manifestData.write(
            to: corruptPackFolder.appendingPathComponent("manifest.json"),
            options: .atomic
        )

        XCTAssertThrowsError(
            try manager.importOfflinePackFolder(from: corruptPackFolder, for: .tier1)
        ) { error in
            guard let packError = error as? ModelPackError else {
                XCTFail("Expected ModelPackError, received \(error)")
                return
            }
            if case .checksumMismatch(let file, let expected, let actual) = packError {
                XCTAssertEqual(file, "siglip2-encoder-q4.bin")
                XCTAssertEqual(expected, mismatchedHex)
                XCTAssertNotEqual(actual, expected)
            } else {
                XCTFail("Expected ModelPackError.checksumMismatch, received \(packError)")
            }
        }

        XCTAssertFalse(manager.isTierInstalled(.tier1))
        if case .failed(let reason) = manager.state(for: .tier1) {
            XCTAssertTrue(reason.localizedCaseInsensitiveContains("checksum"))
        } else {
            XCTFail("Expected .failed state after checksum mismatch, got \(manager.state(for: .tier1))")
        }

        let tier1InstallDir = manager.tierDirectory(for: .tier1)
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: tier1InstallDir.path),
            "Expected corrupt/partial files to be completely absent from \(tier1InstallDir.path)"
        )
    }

    // MARK: - 3. Heritage Last Graph, < 20ms 768-D Semantic Search & 24-Month Watchlist Simulator

    func testHeritageLastTranslationSemanticSearchAndWatchlistSimulation() throws {
        let vaultRoot = tempWorkspaceURL.appendingPathComponent("vault", isDirectory: true)
        let engine = try AtelierVaultEngine.open(vaultRootDir: vaultRoot.path)

        // 3a) Heritage Footwear Last Knowledge Graph (12 lasts + Alden Barrie US 9 D -> C&J 325 UK 8.5 E)
        let heritageLasts = engine.listHeritageLasts()
        XCTAssertEqual(heritageLasts.count, 12)

        let fitPrediction = try engine.predictLastFit(
            benchmarkLastId: "alden-barrie",
            benchmarkSizeLabel: "US 9 D",
            targetLastId: "cj-325",
            footLengthMm: nil,
            ballGirthMm: nil
        )
        XCTAssertEqual(fitPrediction.targetLastId, "cj-325")
        XCTAssertEqual(fitPrediction.recommendedSizeLabel, "UK 8.5 E")
        XCTAssertEqual(fitPrediction.zones.count, 4)
        XCTAssertGreaterThan(fitPrediction.confidenceScore, 0.80)

        // 3b) Upsert owned staples + watchlist candidate, index 768-D SigLIP-2 vectors & benchmark < 20ms search
        let nowMs: Int64 = 1_765_210_000_000
        let oxford = makeGarmentRecord(
            id: "owned-oxford-navy",
            name: "Heavyweight Selvedge Oxford OCBD",
            brand: "Drake's",
            category: .shirts,
            status: .owned,
            season: .allSeason,
            hex: "#1F3352",
            colorName: "Classic Navy",
            priceMinor: 22_500,
            wearCount: 14,
            timestampMs: nowMs
        )
        let trousers = makeGarmentRecord(
            id: "owned-flannel-charcoal",
            name: "Pleated West of England Wool Flannel Trousers",
            brand: "Rota",
            category: .trousers,
            status: .owned,
            season: .fallWinter,
            hex: "#34363A",
            colorName: "Charcoal",
            priceMinor: 39_000,
            wearCount: 11,
            timestampMs: nowMs
        )
        let cordovanBoots = makeGarmentRecord(
            id: "owned-cordovan-jumper",
            name: "Color 8 Shell Cordovan Cap-Toe Boots",
            brand: "Alden",
            category: .footwear,
            status: .owned,
            season: .fallWinter,
            hex: "#4A1C24",
            colorName: "Color 8 Burgundy",
            priceMinor: 89_500,
            wearCount: 18,
            timestampMs: nowMs
        )
        let watchlistCoat = makeGarmentRecord(
            id: "watchlist-raglan-coat",
            name: "Donegal Tweed Raglan Overcoat",
            brand: "Private White V.C.",
            category: .outerwear,
            status: .watchlist,
            season: .fallWinter,
            hex: "#3E4A3D",
            colorName: "Loden Olive",
            priceMinor: 98_000,
            wearCount: 0,
            timestampMs: nowMs
        )

        for item in [oxford, trousers, cordovanBoots, watchlistCoat] {
            _ = try engine.upsertItem(item: item)
        }

        let vecOxford = makeNormalized768dVector(dominantIndex: 0, secondaryIndex: 1)
        let vecTrousers = makeNormalized768dVector(dominantIndex: 64, secondaryIndex: 65)
        let vecCordovan = makeNormalized768dVector(dominantIndex: 128, secondaryIndex: 129)
        let vecCoat = makeNormalized768dVector(dominantIndex: 192, secondaryIndex: 193)

        try engine.updateItemEmbedding(itemId: oxford.id, embedding: vecOxford)
        try engine.updateItemEmbedding(itemId: trousers.id, embedding: vecTrousers)
        try engine.updateItemEmbedding(itemId: cordovanBoots.id, embedding: vecCordovan)
        try engine.updateItemEmbedding(itemId: watchlistCoat.id, embedding: vecCoat)

        // Warm up FFI/query path once, then measure 768-D semantic search latency (< 20ms budget)
        _ = try engine.semanticSearch(queryEmbedding: vecOxford, limit: 2)

        let queryVec = makeNormalized768dVector(dominantIndex: 128, secondaryIndex: 130)
        let startNs = DispatchTime.now().uptimeNanoseconds
        let searchResults = try engine.semanticSearch(queryEmbedding: queryVec, limit: 3)
        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - startNs) / 1_000_000.0

        XCTAssertLessThan(
            elapsedMs,
            20.0,
            "Expected < 20ms 768-D semanticSearch latency, measured \(String(format: "%.2f", elapsedMs))ms"
        )
        XCTAssertEqual(searchResults.count, 3)
        XCTAssertEqual(searchResults.first?.id, "owned-cordovan-jumper")

        // 3c) Watchlist Acquisition Simulator (24-month CPW decay curve & outfit unlock analysis)
        let simulation = try engine.simulateWatchlistAcquisition(candidateItemId: watchlistCoat.id)
        XCTAssertEqual(simulation.candidateItemId, watchlistCoat.id)
        XCTAssertEqual(simulation.cpwCurve24m.count, 24)
        XCTAssertEqual(simulation.cpwCurve24m.first?.monthOffset, 1)
        XCTAssertEqual(simulation.cpwCurve24m.last?.monthOffset, 24)
        XCTAssertGreaterThan(simulation.projectedMonthlyWears, 0.0)
        XCTAssertGreaterThanOrEqual(simulation.visualRedundancyPct, 0.0)
        XCTAssertLessThanOrEqual(simulation.visualRedundancyPct, 100.0)
        XCTAssertFalse(simulation.recommendationSummary.isEmpty)

        if let month1 = simulation.cpwCurve24m.first, let month24 = simulation.cpwCurve24m.last {
            XCTAssertLessThan(
                month24.projectedCpwMinor,
                month1.projectedCpwMinor,
                "Expected 24-month projected CPW to decay below month-1 CPW"
            )
            XCTAssertGreaterThan(month24.projectedWears, month1.projectedWears)
        }
    }

    // MARK: - Helpers

    private func makeNormalized768dVector(dominantIndex: Int, secondaryIndex: Int) -> [Float] {
        var vec = [Float](repeating: 0.001, count: 768)
        vec[dominantIndex % 768] = 0.95
        vec[secondaryIndex % 768] = 0.30
        let normSq = vec.reduce(Float(0)) { $0 + $1 * $1 }
        let invNorm = 1.0 / max(sqrt(normSq), 1e-6)
        return vec.map { $0 * invNorm }
    }

    private func makeGarmentRecord(
        id: String,
        name: String,
        brand: String,
        category: GarmentCategory,
        status: GarmentStatus,
        season: SeasonTag,
        hex: String,
        colorName: String,
        priceMinor: Int64,
        wearCount: UInt32,
        timestampMs: Int64
    ) -> ItemRecord {
        let material = inferMaterialFromDescription(
            colorName: colorName,
            hex: hex,
            description: name,
            category: category
        )
        let financials = AcquisitionFinancials(
            priceMinor: priceMinor,
            retailPriceMinor: priceMinor + 5_000,
            shippingMinor: 0,
            dutyUsdMinor: 0,
            currency: .usd,
            computedLandedMinor: priceMinor
        )
        let shipment = ShipmentProvenance(
            orderRef: "",
            orderDate: "",
            carrier: "",
            tracking: "",
            trackingUrl: nil
        )
        let care = CareStateSnapshot(
            completedTaskIds: [],
            lastConditionedAtMs: nil,
            cedarRestUntilMs: nil,
            wearsSinceConditioning: 0,
            rainExposuresSinceConditioning: 0,
            needsConditioningAlert: false,
            conditioningAlertMessage: nil
        )
        return ItemRecord(
            id: id,
            name: name,
            brand: brand,
            category: category,
            categoryLabel: String(describing: category).capitalized,
            sizeLabel: "M",
            status: status,
            season: season,
            favorite: false,
            notes: "",
            material: material,
            financials: financials,
            shipment: shipment,
            care: care,
            media: [],
            wearCount: wearCount,
            lastWornMs: wearCount > 0 ? timestampMs : nil,
            lastWornLabel: wearCount > 0 ? "Dec 8, 2026" : nil,
            embeddingSiglip2: nil,
            createdAtMs: timestampMs - 7_776_000_000,
            updatedAtMs: timestampMs
        )
    }
}
