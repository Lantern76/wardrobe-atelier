import AppKit
import Foundation
import XCTest
#if canImport(AtelierCore)
import AtelierCore
#endif

final class AtelierCoreBridgeTests: XCTestCase {
    private var tempVaultURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let base = FileManager.default.temporaryDirectory
        tempVaultURL = base.appendingPathComponent(
            "WardrobeAtelierVaultTests-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: tempVaultURL,
            withIntermediateDirectories: true
        )
    }

    override func tearDownWithError() throws {
        if let tempVaultURL, FileManager.default.fileExists(atPath: tempVaultURL.path) {
            try? FileManager.default.removeItem(at: tempVaultURL)
        }
        tempVaultURL = nil
        try super.tearDownWithError()
    }

    // MARK: - Pure Perceptual OKLCH & PBR Fabric Inference

    func testColorHexToOklchPerceptualConversion() {
        let navy = colorHexToOklch(hex: "#1F3352")
        XCTAssertEqual(navy.fallbackHex, "#1F3352")
        XCTAssertEqual(navy.l, 0.3204, accuracy: 0.015)
        XCTAssertEqual(navy.c, 0.0614, accuracy: 0.015)
        XCTAssertEqual(navy.h, 258.87, accuracy: 1.0)

        // Lowercase without leading '#' normalizes identically
        let normalized = colorHexToOklch(hex: "1f3352")
        XCTAssertEqual(normalized.fallbackHex, "#1F3352")
        XCTAssertEqual(normalized.l, navy.l, accuracy: 0.0001)
    }

    func testInferMaterialFromDescriptionPbrProperties() {
        let cordovan = inferMaterialFromDescription(
            colorName: "Color 8 Burgundy",
            hex: "#4A1C24",
            description: "Horween Shell Cordovan Goodyear-welted derby boot",
            category: .footwear
        )
        XCTAssertEqual(cordovan.fabricType, .shellCordovan)
        XCTAssertGreaterThan(cordovan.sheen, 0.80)
        XCTAssertLessThan(cordovan.roughness, 0.25)
        XCTAssertEqual(cordovan.oklchPrimary.fallbackHex, "#4A1C24")
        XCTAssertFalse(cordovan.oklchPalette.isEmpty)

        let oxford = inferMaterialFromDescription(
            colorName: "Classic Navy",
            hex: "#1F3352",
            description: "Heavyweight Selvedge Oxford Button-Down OCBD",
            category: .shirts
        )
        XCTAssertEqual(oxford.fabricType, .selvedgeOxford)
        XCTAssertEqual(oxford.colorName, "Classic Navy")

        let flannel = inferMaterialFromDescription(
            colorName: "Charcoal",
            hex: "#34363A",
            description: "High-rise pleated wool flannel trousers",
            category: .trousers
        )
        XCTAssertEqual(flannel.fabricType, .woolFlannel)
        XCTAssertGreaterThan(flannel.roughness, 0.75)
    }

    // MARK: - Lossless v1.0 Vault Migration, BLAKE3 Mipmaps, +1 Wear & Analytics

    func testLegacyV1MigrationMipmapsWearLoggingAndAnalytics() throws {
        let pngDataURI = try makeSolidImageDataURI(
            width: 96,
            height: 96,
            color: NSColor(calibratedRed: 0.12, green: 0.20, blue: 0.32, alpha: 1.0),
            fileType: .png
        )
        let jpegDataURI = try makeSolidImageDataURI(
            width: 96,
            height: 96,
            color: NSColor(calibratedRed: 0.20, green: 0.21, blue: 0.23, alpha: 1.0),
            fileType: .jpeg
        )

        let v1Fixture: [String: Any] = [
            "version": 2,
            "updatedAt": "2026-12-08T12:00:00.000Z",
            "items": [
                [
                    "id": "v1-oxford-shirt",
                    "name": "Heavyweight Selvedge Oxford Button-Down",
                    "brand": "Atelier Mercer",
                    "category": "Shirts",
                    "size": "15.5 / 34",
                    "color": "Classic Navy",
                    "swatchHex": "#1F3352",
                    "status": "Owned",
                    "season": "All-Season",
                    "price": 165.0,
                    "retailPrice": 215.0,
                    "currency": "USD",
                    "wears": 6,
                    "lastWorn": "Sample Entry",
                    "favorite": true,
                    "notes": "Collar roll pressed lightly after cold wash.",
                    "careChecks": ["collar-check", "hang-dry"],
                    "image": pngDataURI,
                ],
                [
                    "id": "v1-flannel-trousers",
                    "name": "High-Rise Pleated Wool Flannel Trousers",
                    "brand": "Cotswold Tailors",
                    "category": "Trousers",
                    "size": "34 Regular",
                    "color": "Charcoal Flannel",
                    "swatchHex": "#34363A",
                    "status": "Owned",
                    "season": "Fall / Winter",
                    "price": 280.0,
                    "retailPrice": 340.0,
                    "currency": "EUR",
                    "wears": 4,
                    "lastWorn": "Dec 8, 2026",
                    "favorite": false,
                    "notes": "1.75 inch turn-ups with side adjusters.",
                    "careChecks": ["hang-clips"],
                    "image": jpegDataURI,
                ],
                [
                    "id": "v1-grain-boots",
                    "name": "Islay Scotch Pebble Grain Boots",
                    "brand": "Benchmade Heritage",
                    "category": "Footwear",
                    "size": "UK 8.5 E",
                    "color": "Chestnut Pebble Grain",
                    "swatchHex": "#5C3822",
                    "status": "In Transit",
                    "season": "Fall / Winter",
                    "price": 540.0,
                    "shippingCost": 30.0,
                    "dutyUsd": 38.5,
                    "currency": "GBP",
                    "wears": 0,
                    "lastWorn": NSNull(),
                    "favorite": true,
                    "orderRef": "BH-2026-904",
                    "orderDate": "2026-12-01",
                    "carrier": "DHL Express",
                    "tracking": "8841992014",
                    "trackingUrl": "https://www.dhl.com/us-en/home/tracking.html?tracking-id=8841992014",
                    "notes": "Dainite rubber studded sole for wet winter pavement.",
                    "careChecks": ["shoe-trees"],
                    "image": NSNull(),
                ],
            ],
            "sizes": [
                [
                    "id": "v1-sz-shirt",
                    "label": "Dress & Casual Shirts",
                    "value": "15.5 / 34",
                    "note": "Standard tailored collar & sleeve",
                ],
                [
                    "id": "v1-sz-footwear",
                    "label": "Welted Footwear",
                    "value": "UK 8.5 E / US 9.5 D",
                    "note": "325 & 365 country boot benchmark",
                ],
            ],
            "outfits": [
                [
                    "id": "v1-outfit-winter",
                    "name": "Winter Flannel & Country Grain Pairing",
                    "topId": "v1-oxford-shirt",
                    "bottomId": "v1-flannel-trousers",
                    "shoesId": "v1-grain-boots",
                ],
            ],
        ]

        let legacyJsonData = try JSONSerialization.data(
            withJSONObject: v1Fixture,
            options: [.prettyPrinted, .sortedKeys]
        )
        let legacyJsonURL = tempVaultURL.appendingPathComponent("wardrobe.json")
        try legacyJsonData.write(to: legacyJsonURL, options: .atomic)

        // Open embedded Rust LanceDB + BLAKE3 vault engine
        let engine = try AtelierVaultEngine.open(vaultRootDir: tempVaultURL.path)
        XCTAssertEqual(engine.vaultRootDir(), tempVaultURL.path)

        // Run zero-data-loss v1.0 -> v2.0 migration
        let report = try engine.migrateLegacyV1IfPresent(legacyJsonPath: legacyJsonURL.path)
        XCTAssertTrue(report.migrated, "Expected v1.0 wardrobe.json to migrate cleanly")
        XCTAssertEqual(report.itemsMigrated, 3)
        XCTAssertEqual(report.sizesMigrated, 2)
        XCTAssertEqual(report.outfitsMigrated, 1)
        XCTAssertGreaterThanOrEqual(report.blobsExtracted, 2)

        // Verify untouched wardrobe.v1.backup.*.json exists byte-for-byte
        let dirEntries = try FileManager.default.contentsOfDirectory(
            at: tempVaultURL,
            includingPropertiesForKeys: nil
        )
        let matchingBackups = dirEntries.filter {
            $0.lastPathComponent.hasPrefix("wardrobe.v1.backup.") &&
            $0.lastPathComponent.hasSuffix(".json")
        }
        XCTAssertFalse(
            matchingBackups.isEmpty,
            "Expected untouched wardrobe.v1.backup.<timestamp>.json in vault directory"
        )
        if let reportedBackup = report.backupPath {
            XCTAssertTrue(FileManager.default.fileExists(atPath: reportedBackup))
            let backupBytes = try Data(contentsOf: URL(fileURLWithPath: reportedBackup))
            XCTAssertEqual(
                backupBytes,
                legacyJsonData,
                "Backup file must preserve original v1.0 JSON byte-for-byte"
            )
        } else if let firstBackup = matchingBackups.first {
            let backupBytes = try Data(contentsOf: firstBackup)
            XCTAssertEqual(backupBytes, legacyJsonData)
        }

        // Verify migrated items, trackingUrl, and sentinel/date lastWorn parsing
        let items = try engine.listItems()
        XCTAssertEqual(items.count, 3)

        let oxford = try engine.getItem(itemId: "v1-oxford-shirt")
        XCTAssertEqual(oxford.category, .shirts)
        XCTAssertEqual(oxford.status, .owned)
        XCTAssertEqual(oxford.wearCount, 6)
        XCTAssertTrue(oxford.care.completedTaskIds.contains("collar-check"))

        let trousers = try engine.getItem(itemId: "v1-flannel-trousers")
        XCTAssertEqual(trousers.category, .trousers)
        XCTAssertEqual(trousers.financials.currency, .eur)
        XCTAssertNotNil(
            trousers.lastWornMs,
            "Expected human-formatted 'Dec 8, 2026' lastWorn string to parse into epoch milliseconds"
        )

        let boots = try engine.getItem(itemId: "v1-grain-boots")
        XCTAssertEqual(boots.status, .inTransit)
        XCTAssertEqual(boots.financials.currency, .gbp)
        XCTAssertEqual(
            boots.shipment.trackingUrl,
            "https://www.dhl.com/us-en/home/tracking.html?tracking-id=8841992014"
        )

        // Verify BLAKE3 content-addressed blobs & mipmap tiers exist on disk
        for mediaBearingItem in [oxford, trousers] {
            XCTAssertFalse(
                mediaBearingItem.media.isEmpty,
                "Expected base64 image on \(mediaBearingItem.id) to extract into BLAKE3 media vault"
            )
            let asset = mediaBearingItem.media[0]
            XCTAssertEqual(asset.blake3Hash.count, 64, "BLAKE3 hex digest must be 64 characters")
            XCTAssertFalse(asset.mipmaps.isEmpty, "Expected mipmap pyramid tiers for \(mediaBearingItem.id)")

            for tier in asset.mipmaps {
                XCTAssertGreaterThan(tier.byteSize, 0)
                let resolvedViaEngine = try engine.resolveBlobPath(
                    blake3Hash: asset.blake3Hash,
                    preferredWidthPx: tier.widthPx
                )
                let candidatePaths = [
                    resolvedViaEngine,
                    tier.relativePath,
                    tempVaultURL.appendingPathComponent(tier.relativePath).path,
                    tempVaultURL.appendingPathComponent("v2/blobs").appendingPathComponent(tier.relativePath).path,
                ]
                XCTAssertTrue(
                    candidatePaths.contains(where: { FileManager.default.fileExists(atPath: $0) }),
                    "Expected mipmap file for width \(tier.widthPx)px to exist on disk (checked \(candidatePaths))"
                )
            }
        }

        // Verify migrated sizes & 3-slot spatial outfit
        let sizes = try engine.listSizes()
        XCTAssertEqual(sizes.count, 2)

        let outfits = try engine.listOutfits()
        XCTAssertEqual(outfits.count, 1)
        XCTAssertEqual(outfits[0].layers.count, 3)
        let layerItemIds = Set(outfits[0].layers.map(\.itemId))
        XCTAssertEqual(
            layerItemIds,
            Set(["v1-oxford-shirt", "v1-flannel-trousers", "v1-grain-boots"])
        )

        // Baseline analytics before +1 wear
        let baselineAnalytics = try engine.computeAnalytics(asOfTimestampMs: nil)
        XCTAssertEqual(baselineAnalytics.totalItems, 3)
        XCTAssertEqual(baselineAnalytics.ownedCount, 2)
        XCTAssertEqual(baselineAnalytics.inTransitCount, 1)
        XCTAssertEqual(baselineAnalytics.totalWears, 10)

        // Log +1 Wear event and verify updated item & analytics snapshot
        let wearTimestampMs: Int64 = 1_765_209_600_000
        let updatedOxford = try engine.logWear(
            itemId: "v1-oxford-shirt",
            outfitId: "v1-outfit-winter",
            weather: .clear,
            timestampMs: wearTimestampMs
        )
        XCTAssertEqual(updatedOxford.wearCount, 7)
        XCTAssertEqual(updatedOxford.lastWornMs, wearTimestampMs)

        let postWearAnalytics = try engine.computeAnalytics(asOfTimestampMs: nil)
        XCTAssertEqual(postWearAnalytics.totalWears, 11)
        XCTAssertGreaterThan(postWearAnalytics.approxTotalLandedUsdMinor, 0)
        XCTAssertFalse(postWearAnalytics.totalsByCurrency.isEmpty)
        XCTAssertFalse(postWearAnalytics.cpwLeaderboard.isEmpty)
    }

    // MARK: - Standalone Wardrobe Atelier .html Dashboard Import & Non-Atelier HTML Rejection

    func testStandaloneHtmlDashboardImportAndNonAtelierHtmlRejection() throws {
        let tinyPngDataURI = try makeSolidImageDataURI(
            width: 1,
            height: 1,
            color: NSColor(calibratedRed: 0.17, green: 0.26, blue: 0.39, alpha: 1.0),
            fileType: .png
        )

        let standaloneHtml = """
        <!DOCTYPE html>
        <html lang="en">
        <head><meta charset="utf-8"><title>Wardrobe Atelier Standalone Dashboard (Synthetic Fixture)</title></head>
        <body>
        <script>
        const DEFAULT_ITEMS = [
          {
            id: 'html-synth-shirt',
            name: 'Selvedge Chambray Workshirt (Sample)',
            brand: 'Atelier Mercer (Sample)',
            category: 'Shirts',
            size: '15.5 / 34',
            color: 'Indigo Chambray',
            swatchHex: '#2B4263',
            status: 'Owned',
            season: 'All-Season',
            price: 145.0,
            retailPrice: 185.0,
            currency: 'USD',
            wears: 3,
            lastWorn: 'Sample Entry',
            favorite: true,
            notes: 'Synthetic single-quoted JS fixture for standalone HTML import verification.',
            careChecks: ['hang-dry'],
            image: '\(tinyPngDataURI)',
          },
          {
            id: 'html-synth-trousers',
            name: 'Pleated Cavalry Twill Trousers (Sample)',
            brand: 'Cotswold Tailors (Sample)',
            category: 'Trousers',
            size: '34 Regular',
            color: 'Stone Twill',
            swatchHex: '#8C8273',
            status: 'Owned',
            season: 'Fall / Winter',
            price: 230.0,
            currency: 'GBP',
            wears: 2,
            lastWorn: null,
            favorite: false,
            notes: 'Synthetic companion trouser fixture.',
            careChecks: [],
            image: null,
          }
        ];
        const DEFAULT_SIZES = [
          {
            id: 'html-synth-size-shirt',
            label: 'Tailored Shirts (Sample)',
            value: '15.5 / 34',
            note: 'Synthetic collar and sleeve benchmark',
          }
        ];
        const DEFAULT_OUTFITS = [
          {
            id: 'html-synth-outfit-1',
            name: 'Chambray & Cavalry Twill Pairing (Sample)',
            topId: 'html-synth-shirt',
            bottomId: 'html-synth-trousers',
          }
        ];
        </script>
        </body>
        </html>
        """

        let engine = try AtelierVaultEngine.open(vaultRootDir: tempVaultURL.path)

        // 1. Verify non-Atelier HTML throws an AtelierError and imports zero garbage items
        let nonAtelierHtml = "<!DOCTYPE html><html><body>Hello</body></html>"
        XCTAssertThrowsError(try engine.importV1JsonString(jsonPayload: nonAtelierHtml)) { error in
            XCTAssertTrue(
                error is AtelierError,
                "Expected non-Atelier HTML document to throw AtelierError, got \(type(of: error)): \(error)"
            )
        }
        XCTAssertTrue(
            try engine.listItems().isEmpty,
            "Non-Atelier HTML document must never import garbage items into the vault"
        )

        // 2. Verify standalone Wardrobe Atelier .html dashboard imports items, sizes, outfits & BLAKE3 media
        let report = try engine.importV1JsonString(jsonPayload: standaloneHtml)
        XCTAssertTrue(report.migrated)
        XCTAssertEqual(report.itemsMigrated, 2)
        XCTAssertEqual(report.sizesMigrated, 1)
        XCTAssertEqual(report.outfitsMigrated, 1)
        XCTAssertEqual(report.blobsExtracted, 1)

        let items = try engine.listItems()
        XCTAssertEqual(items.count, 2)

        let shirt = try engine.getItem(itemId: "html-synth-shirt")
        XCTAssertEqual(shirt.name, "Selvedge Chambray Workshirt (Sample)")
        XCTAssertEqual(shirt.brand, "Atelier Mercer (Sample)")
        XCTAssertEqual(shirt.category, .shirts)
        XCTAssertEqual(shirt.status, .owned)
        XCTAssertEqual(shirt.wearCount, 3)
        XCTAssertTrue(shirt.favorite)
        XCTAssertTrue(shirt.care.completedTaskIds.contains("hang-dry"))
        XCTAssertEqual(shirt.media.count, 1)

        let asset = shirt.media[0]
        XCTAssertEqual(asset.blake3Hash.count, 64)
        let resolvedBlobPath = try engine.resolveBlobPath(
            blake3Hash: asset.blake3Hash,
            preferredWidthPx: 256
        )
        let candidatePaths = [
            resolvedBlobPath,
            asset.originalPath,
            tempVaultURL.appendingPathComponent(resolvedBlobPath).path,
        ]
        XCTAssertTrue(
            candidatePaths.contains(where: { FileManager.default.fileExists(atPath: $0) }),
            "Expected extracted BLAKE3 media blob from standalone HTML dashboard to exist on disk"
        )

        let trousers = try engine.getItem(itemId: "html-synth-trousers")
        XCTAssertEqual(trousers.category, .trousers)
        XCTAssertEqual(trousers.financials.currency, .gbp)
        XCTAssertTrue(trousers.media.isEmpty)

        let sizes = try engine.listSizes()
        XCTAssertEqual(sizes.count, 1)
        XCTAssertEqual(sizes[0].id, "html-synth-size-shirt")
        XCTAssertEqual(sizes[0].value, "15.5 / 34")

        let outfits = try engine.listOutfits()
        XCTAssertEqual(outfits.count, 1)
        XCTAssertEqual(outfits[0].id, "html-synth-outfit-1")
        XCTAssertEqual(
            Set(outfits[0].layers.map(\.itemId)),
            Set(["html-synth-shirt", "html-synth-trousers"])
        )
    }

    func testV2AtelierArchiveExportAndCrossVaultImportPreservesFieldsAndBlobs() throws {
        let vaultA = tempVaultURL.appendingPathComponent("vault-a", isDirectory: true)
        let vaultB = tempVaultURL.appendingPathComponent("vault-b", isDirectory: true)
        try FileManager.default.createDirectory(at: vaultA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: vaultB, withIntermediateDirectories: true)

        let engineA = try AtelierVaultEngine.open(vaultRootDir: vaultA.path)
        let photoDataURI = try makeSolidImageDataURI(
            width: 32,
            height: 32,
            color: NSColor(srgbRed: 0.36, green: 0.22, blue: 0.14, alpha: 1.0),
            fileType: .png
        )

        let seedPayload = """
        {
          "version": 2,
          "items": [
            {
              "id": "v2-rt-boot",
              "name": "Coniston Tan Scotch Grain",
              "brand": "Crockett & Jones",
              "category": "Footwear",
              "size": "UK 8.5 E (325 Last)",
              "color": "Tan Scotch Grain",
              "swatchHex": "#5C3822",
              "status": "Owned",
              "season": "Fall / Winter",
              "price": 560.0,
              "retailPrice": 650.0,
              "shippingCost": 25.0,
              "dutyUsd": 32.5,
              "currency": "GBP",
              "wears": 5,
              "favorite": true,
              "orderRef": "CJ-7788",
              "carrier": "DHL Express",
              "notes": "325 last benchmark.",
              "careChecks": ["shoe-trees"],
              "image": "\(photoDataURI)"
            },
            {
              "id": "v2-rt-transit",
              "name": "Incoming Flannel Trousers",
              "brand": "Rota",
              "category": "Trousers",
              "size": "50 EU",
              "status": "In Transit",
              "price": 410.0,
              "currency": "EUR",
              "wears": 0
            }
          ],
          "sizes": [
            {
              "id": "v2-rt-sz",
              "label": "C&J 325",
              "value": "UK 8.5 E",
              "note": "Ideal instep volume"
            }
          ],
          "outfits": [
            {
              "id": "v2-rt-outfit",
              "name": "Autumn Arrival Pairing",
              "bottomId": "v2-rt-transit",
              "shoesId": "v2-rt-boot"
            }
          ]
        }
        """

        _ = try engineA.importV1JsonString(jsonPayload: seedPayload)

        // Logging outfit wear must only increment the Owned boot, never the In Transit trousers.
        let wornPieces = try engineA.logOutfitWear(
            outfitId: "v2-rt-outfit",
            weather: .clear,
            timestampMs: 1_796_731_200_000
        )
        XCTAssertEqual(wornPieces.count, 1)
        XCTAssertEqual(wornPieces[0].id, "v2-rt-boot")
        XCTAssertEqual(wornPieces[0].wearCount, 6)
        XCTAssertEqual(try engineA.getItem(itemId: "v2-rt-transit").wearCount, 0)

        let archiveURL = tempVaultURL.appendingPathComponent("roundtrip_v2.atelier")
        _ = try engineA.exportVaultJsonBackup(targetPath: archiveURL.path)
        let exportedArchive = try String(contentsOf: archiveURL, encoding: .utf8)

        // Delete Vault A completely to prove media blobs are self-contained inside the .atelier archive.
        try FileManager.default.removeItem(at: vaultA)

        let engineB = try AtelierVaultEngine.open(vaultRootDir: vaultB.path)
        let importReport = try engineB.importV1JsonString(jsonPayload: exportedArchive)
        XCTAssertTrue(importReport.migrated)
        XCTAssertEqual(importReport.itemsMigrated, 2)
        XCTAssertEqual(importReport.sizesMigrated, 1)
        XCTAssertEqual(importReport.outfitsMigrated, 1)
        XCTAssertEqual(importReport.blobsExtracted, 1)

        let restoredBoot = try engineB.getItem(itemId: "v2-rt-boot")
        XCTAssertEqual(restoredBoot.sizeLabel, "UK 8.5 E (325 Last)")
        XCTAssertEqual(restoredBoot.wearCount, 6)
        XCTAssertEqual(restoredBoot.financials.currency, .gbp)
        XCTAssertEqual(restoredBoot.financials.priceMinor, 56_000)
        XCTAssertEqual(restoredBoot.financials.dutyUsdMinor, 3_250)
        XCTAssertEqual(restoredBoot.media.count, 1)

        let resolvedThumb = try engineB.resolveBlobPath(
            blake3Hash: restoredBoot.media[0].blake3Hash,
            preferredWidthPx: 256
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: resolvedThumb))
        XCTAssertEqual(try engineB.listOutfits()[0].layers.count, 2)
    }

    // MARK: - Bundled Offline Variable Editorial Fonts

    func testBundledOfflineEditorialFontsPresentInAppResources() {
        let expectedFonts = [
            "Newsreader-Variable",
            "PlusJakartaSans-Variable",
            "JetBrainsMono-Variable",
        ]
        let testBundle = Bundle(for: AtelierCoreBridgeTests.self)
        let candidateBundles = [testBundle, Bundle.main]
        for fontName in expectedFonts {
            let resolvedURL = candidateBundles.lazy.compactMap { bundle in
                bundle.url(forResource: fontName, withExtension: "ttf", subdirectory: "Fonts")
                    ?? bundle.url(forResource: fontName, withExtension: "ttf")
            }.first
            XCTAssertNotNil(
                resolvedURL,
                "Expected offline SIL OFL variable font \(fontName).ttf to be bundled in Contents/Resources/Fonts"
            )
        }
    }

    // MARK: - Helpers

    private func makeSolidImageDataURI(
        width: Int,
        height: Int,
        color: NSColor,
        fileType: NSBitmapImageRep.FileType
    ) throws -> String {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw NSError(
                domain: "AtelierCoreBridgeTests",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Failed to allocate NSBitmapImageRep"]
            )
        }

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            color.setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        let props: [NSBitmapImageRep.PropertyKey: Any] =
            fileType == .jpeg ? [.compressionFactor: 0.92] : [:]
        guard let encoded = rep.representation(using: fileType, properties: props) else {
            throw NSError(
                domain: "AtelierCoreBridgeTests",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Failed to encode test image"]
            )
        }
        let mime = fileType == .jpeg ? "image/jpeg" : "image/png"
        return "data:\(mime);base64,\(encoded.base64EncodedString())"
    }
}
