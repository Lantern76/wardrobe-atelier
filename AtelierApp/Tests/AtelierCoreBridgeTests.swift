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
