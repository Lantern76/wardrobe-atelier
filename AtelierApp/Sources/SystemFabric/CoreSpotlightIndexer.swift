import Foundation
import AppKit
import CoreSpotlight
import UniformTypeIdentifiers
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Native macOS CoreSpotlight Wardrobe Indexer (`⌘Space`)

/// Indexes local Wardrobe Atelier garments and incoming shipments into macOS Spotlight
/// (`CSSearchableIndex.default()`) with 256px BLAKE3 mipmap thumbnails and `wardrobe://item/<id>` deep-links.
/// Zero data ever leaves the Mac; Spotlight indexing remains strictly inside the user's local metadata store.
public final class CoreSpotlightIndexer: @unchecked Sendable {
    public static let shared = CoreSpotlightIndexer()
    public static let domainIdentifier = "com.wardrobeatelier.garments"

    private let queue = DispatchQueue(label: "com.wardrobeatelier.spotlight.indexer", qos: .utility)
    private var indexedItemTimestamps: [String: Int64] = [:]

    private init() {}

    // MARK: - Incremental Vault Synchronization

    /// Incrementally synchronizes all vault items with macOS CoreSpotlight off the main thread,
    /// indexing only newly added or modified records and pruning deleted garment identifiers.
    public func synchronizeVaultItems(
        _ items: [ItemRecord],
        vaultRootURL: URL,
        engine: AtelierVaultEngine?
    ) {
        guard CSSearchableIndex.isIndexingAvailable() else { return }

        // Pre-resolve 256px thumbnail URLs cleanly before hopping onto the background indexing queue
        let snapshots: [(item: ItemRecord, thumbnailURL: URL?)] = items.map { record in
            let thumbURL = Self.resolve256MipmapURL(for: record, vaultRootURL: vaultRootURL, engine: engine)
            return (record, thumbURL)
        }

        queue.async { [weak self] in
            guard let self else { return }

            let currentIds = Set(snapshots.map { $0.item.id })
            let removedIds = self.indexedItemTimestamps.keys.filter { !currentIds.contains($0) }

            if !removedIds.isEmpty {
                let identifiersToRemove = removedIds.flatMap { id in
                    [Self.uniqueIdentifier(for: id), id]
                }
                CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: identifiersToRemove, completionHandler: nil)
                for removed in removedIds {
                    self.indexedItemTimestamps.removeValue(forKey: removed)
                }
            }

            var searchableItemsToUpsert: [CSSearchableItem] = []
            for entry in snapshots {
                let item = entry.item
                if let lastIndexedMs = self.indexedItemTimestamps[item.id],
                   lastIndexedMs == item.updatedAtMs {
                    continue
                }
                let searchable = Self.buildSearchableItem(for: item, thumbnailURL: entry.thumbnailURL)
                searchableItemsToUpsert.append(searchable)
                self.indexedItemTimestamps[item.id] = item.updatedAtMs
            }

            guard !searchableItemsToUpsert.isEmpty else { return }
            CSSearchableIndex.default().indexSearchableItems(searchableItemsToUpsert) { _ in }
        }
    }

    /// Indexes or updates a single garment in macOS Spotlight.
    public func indexSingleItem(
        _ item: ItemRecord,
        vaultRootURL: URL,
        engine: AtelierVaultEngine?
    ) {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        let thumbURL = Self.resolve256MipmapURL(for: item, vaultRootURL: vaultRootURL, engine: engine)

        queue.async { [weak self] in
            let searchable = Self.buildSearchableItem(for: item, thumbnailURL: thumbURL)
            self?.indexedItemTimestamps[item.id] = item.updatedAtMs
            CSSearchableIndex.default().indexSearchableItems([searchable]) { _ in }
        }
    }

    /// Removes a single garment from macOS Spotlight.
    public func removeItem(id: String) {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        queue.async { [weak self] in
            self?.indexedItemTimestamps.removeValue(forKey: id)
            let identifiers = [Self.uniqueIdentifier(for: id), id]
            CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: identifiers, completionHandler: nil)
        }
    }

    /// Purges the entire Wardrobe Atelier garment domain from macOS Spotlight.
    public func removeAllItems() {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        queue.async { [weak self] in
            self?.indexedItemTimestamps.removeAll()
            CSSearchableIndex.default().deleteSearchableItems(
                withDomainIdentifiers: [Self.domainIdentifier],
                completionHandler: nil
            )
        }
    }

    // MARK: - Deep-Link & NSUserActivity Extraction

    public static func uniqueIdentifier(for itemId: String) -> String {
        "wardrobe://item/\(itemId)"
    }

    /// Extracts the garment `id` from a `CSSearchableItemActionType` Spotlight `NSUserActivity`.
    public static func extractItemId(from userActivity: NSUserActivity) -> String? {
        guard userActivity.activityType == CSSearchableItemActionType,
              let rawIdentifier = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
              !rawIdentifier.isEmpty else {
            return nil
        }
        if let url = URL(string: rawIdentifier),
           let parsed = extractItemId(from: url) {
            return parsed
        }
        return rawIdentifier
    }

    /// Extracts the garment `id` from a `wardrobe://item/<id>` deep-link URL.
    public static func extractItemId(from url: URL) -> String? {
        guard url.scheme?.lowercased() == "wardrobe" else { return nil }
        let host = url.host?.lowercased() ?? ""
        guard host == "item" else { return nil }
        let pathParts = url.pathComponents.filter { $0 != "/" }
        guard let targetId = pathParts.first, !targetId.isEmpty else { return nil }
        return targetId
    }

    // MARK: - Attribute Set & Mipmap Resolution

    private static func buildSearchableItem(for item: ItemRecord, thumbnailURL: URL?) -> CSSearchableItem {
        let attributeSet = CSSearchableItemAttributeSet(contentType: UTType.item)
        let brandTrimmed = item.brand.trimmingCharacters(in: .whitespacesAndNewlines)

        attributeSet.title = brandTrimmed.isEmpty ? item.name : "\(brandTrimmed) — \(item.name)"
        attributeSet.displayName = item.name
        attributeSet.relatedUniqueIdentifier = uniqueIdentifier(for: item.id)

        // Build rich editorial Spotlight subtitle (category, size, color/fabric, landed cost / CPW, shipment tracking)
        var summarySegments: [String] = [
            item.category.displayLabel,
            item.status.displayLabel
        ]
        if !item.sizeLabel.isEmpty {
            summarySegments.append("Size \(item.sizeLabel)")
        }
        let colorAndFabric = [item.material.colorName, item.material.fabricType.displayLabel]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        if !colorAndFabric.isEmpty {
            summarySegments.append(colorAndFabric)
        }
        if let landedMinor = item.effectiveLandedMinor ?? item.financials.priceMinor {
            let landedFormatted = item.financials.currency.formatMinor(landedMinor)
            if let cpwMinor = item.costPerWearMinor {
                let cpwFormatted = item.financials.currency.formatMinor(cpwMinor)
                summarySegments.append("\(landedFormatted) landed (\(cpwFormatted)/wear · \(item.wearCount) wears)")
            } else {
                summarySegments.append("\(landedFormatted) landed")
            }
        }
        if !item.shipment.orderRef.isEmpty {
            summarySegments.append("Order \(item.shipment.orderRef)")
        }
        if !item.shipment.tracking.isEmpty {
            let carrierPrefix = item.shipment.carrier.isEmpty ? "Tracking" : item.shipment.carrier
            summarySegments.append("\(carrierPrefix) \(item.shipment.tracking)")
        }
        if !item.notes.isEmpty {
            summarySegments.append(item.notes)
        }
        attributeSet.contentDescription = summarySegments.joined(separator: " • ")

        // Comprehensive lexical keywords for instant ⌘Space lookup
        var keywords: [String] = [
            "Wardrobe Atelier",
            item.name,
            item.brand,
            item.category.displayLabel,
            item.sizeLabel,
            item.material.colorName,
            item.material.fabricType.displayLabel,
            item.season.displayLabel,
            item.status.displayLabel,
            item.shipment.orderRef,
            item.shipment.carrier,
            item.shipment.tracking
        ]
        if let fiber = item.material.fiberComposition, !fiber.isEmpty {
            keywords.append(fiber)
        }
        attributeSet.keywords = Array(Set(keywords.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }))

        if let thumbnailURL {
            attributeSet.thumbnailURL = thumbnailURL
        }

        let searchableItem = CSSearchableItem(
            uniqueIdentifier: uniqueIdentifier(for: item.id),
            domainIdentifier: domainIdentifier,
            attributeSet: attributeSet
        )
        // Retain local Spotlight entry indefinitely unless deleted from vault
        searchableItem.expirationDate = .distantFuture
        return searchableItem
    }

    private static func resolve256MipmapURL(
        for item: ItemRecord,
        vaultRootURL: URL,
        engine: AtelierVaultEngine?
    ) -> URL? {
        guard let asset = item.primaryMediaAsset else { return nil }
        let hashToResolve = asset.cutoutHash ?? asset.blake3Hash

        if let engine,
           let resolvedPath = try? engine.resolveBlobPath(blake3Hash: hashToResolve, preferredWidthPx: 256),
           FileManager.default.fileExists(atPath: resolvedPath) {
            return URL(fileURLWithPath: resolvedPath)
        }

        if let mipmap256 = asset.mipmaps
            .sorted(by: { abs(Int($0.widthPx) - 256) < abs(Int($1.widthPx) - 256) })
            .first {
            let fullPath = resolveAgainstVault(mipmap256.relativePath, vaultRootURL: vaultRootURL)
            if FileManager.default.fileExists(atPath: fullPath) {
                return URL(fileURLWithPath: fullPath)
            }
        }

        if let cutoutPath = asset.cutoutPath, !cutoutPath.isEmpty {
            let fullPath = resolveAgainstVault(cutoutPath, vaultRootURL: vaultRootURL)
            if FileManager.default.fileExists(atPath: fullPath) {
                return URL(fileURLWithPath: fullPath)
            }
        }

        if !asset.originalPath.isEmpty {
            let fullPath = resolveAgainstVault(asset.originalPath, vaultRootURL: vaultRootURL)
            if FileManager.default.fileExists(atPath: fullPath) {
                return URL(fileURLWithPath: fullPath)
            }
        }

        return nil
    }

    private static func resolveAgainstVault(_ rawPath: String, vaultRootURL: URL) -> String {
        if rawPath.hasPrefix("/") {
            return rawPath
        }
        return vaultRootURL.appendingPathComponent(rawPath).path
    }
}
