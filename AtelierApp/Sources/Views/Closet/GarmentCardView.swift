import SwiftUI
import AppKit
#if canImport(AtelierCore)
import AtelierCore
#endif

public struct GarmentCardView: View {
    @ObservedObject public var store: AtelierStore
    public let item: ItemRecord
    public let morphNamespace: Namespace.ID
    public let isEditorialVariableAspect: Bool
    public let folioIndex: Int?
    public let onRequestQuickPhoto: (String) -> Void

    @Environment(\.atelierPalette) private var palette
    @State private var decodedThumbnail: NSImage? = nil
    @State private var isHovered: Bool = false

    public init(
        store: AtelierStore,
        item: ItemRecord,
        morphNamespace: Namespace.ID,
        isEditorialVariableAspect: Bool,
        folioIndex: Int? = nil,
        onRequestQuickPhoto: @escaping (String) -> Void = { _ in }
    ) {
        self.store = store
        self.item = item
        self.morphNamespace = morphNamespace
        self.isEditorialVariableAspect = isEditorialVariableAspect
        self.folioIndex = folioIndex
        self.onRequestQuickPhoto = onRequestQuickPhoto
    }

    private var primarySwatchColor: Color {
        OklchColorEngine.color(from: item.material.oklchPrimary)
    }

    private var stageHeight: CGFloat {
        guard isEditorialVariableAspect else { return 236 }
        switch item.category {
        case .outerwear, .tailoring, .trousers:
            return !item.media.isEmpty ? 276 : 238
        case .footwear:
            return !item.media.isEmpty ? 222 : 204
        case .shirts, .knitwear, .accessories, .other:
            return !item.media.isEmpty ? 248 : 220
        }
    }

    private var stampedFolioLabel: String {
        if let idx = folioIndex {
            return String(format: "№ %02d", idx)
        }
        return "№ —"
    }

    private var isCedarRestActive: Bool {
        guard let untilMs = item.care.cedarRestUntilMs else { return false }
        return untilMs > AtelierStore.currentTimestampMs()
    }

    private var shouldShowTopRightStatusBadge: Bool {
        switch item.status {
        case .commissioned, .inTransit, .watchlist:
            return true
        case .owned, .archived:
            return false
        }
    }

    private var whisperSpecLabel: String {
        let wearsWord = item.wearCount == 1 ? "wear" : "wears"
        let trimmedSize = item.sizeLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedSize.isEmpty {
            return "\(item.wearCount) \(wearsWord)"
        }
        return "\(trimmedSize) · \(item.wearCount) \(wearsWord)"
    }

    private var archivalMonogram: String {
        let cleanBrand = item.brand
            .replacingOccurrences(of: "(Sample)", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let houseInitial = cleanBrand.first.map { String($0).uppercased() } ?? "A"
        let categoryCode: String
        switch item.category {
        case .shirts: categoryCode = "SH"
        case .trousers: categoryCode = "TR"
        case .footwear: categoryCode = "FW"
        case .outerwear: categoryCode = "OW"
        case .knitwear: categoryCode = "KN"
        case .tailoring: categoryCode = "TL"
        case .accessories: categoryCode = "AC"
        case .other: categoryCode = "FL"
        }
        return "\(houseInitial)·\(categoryCode)"
    }

    public var body: some View {
        let isInspected = store.inspectedItemId == item.id

        VStack(alignment: .leading, spacing: 0) {
            plinthVisualStage(isInspected: isInspected)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            restingMetadataAndWhisper
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .atelierCard(cornerRadius: 4, isHighlighted: isHovered || isInspected)
        .overlay {
            AtelierGoldRegistrationCorners(
                length: 9,
                lineWidth: 1.0,
                inset: 5,
                opacity: (isHovered || isInspected) ? 0.86 : 0.0
            )
            .animation(.easeOut(duration: 0.18), value: isHovered || isInspected)
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.18)) {
                isHovered = hovering
            }
        }
        .contextMenu {
            cardContextMenu
        }
        .task(id: "\(item.primaryMediaAsset?.blake3Hash ?? "none")-\(item.primaryMediaAsset?.cutoutHash ?? "raw")") {
            if let asset = item.primaryMediaAsset {
                decodedThumbnail = await store.loadThumbnail(for: asset, preferredWidthPx: 640)
            } else {
                decodedThumbnail = nil
            }
        }
    }

    // MARK: - Plinth Visual Stage

    private func plinthVisualStage(isInspected: Bool) -> some View {
        ZStack(alignment: .top) {
            // Subtle gallery stage wash calibrated to honed stone
            Rectangle()
                .fill(palette.surfaceInset.opacity(palette.isDark ? 0.42 : 0.50))
                .frame(height: stageHeight)

            // Garment Silhouette or Engraved Archival Cloth Plate
            Group {
                if let nsImage = decodedThumbnail {
                    Image(nsImage: nsImage)
                        .resizable()
                        .scaledToFit()
                        .padding(.horizontal, 22)
                        .padding(.top, 36)
                        .padding(.bottom, 18)
                        // Tight contact shadow + soft studio ambient shadow
                        .shadow(
                            color: Color.black.opacity(palette.isDark ? 0.36 : 0.13),
                            radius: 3,
                            x: 0,
                            y: 2
                        )
                        .shadow(
                            color: Color.black.opacity(palette.isDark ? 0.44 : 0.09),
                            radius: 16,
                            x: 0,
                            y: 9
                        )
                        .scaleEffect(isHovered ? 1.015 : 1.0)
                        .animation(.easeOut(duration: 0.22), value: isHovered)
                } else {
                    engravedArchivalSwatchPlate
                        .padding(.horizontal, 26)
                        .padding(.top, 38)
                        .padding(.bottom, 22)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: stageHeight)
            .matchedGeometryEffect(
                id: "garment-hero-\(item.id)",
                in: morphNamespace,
                isSource: !isInspected
            )
            .contentShape(Rectangle())
            .onTapGesture {
                store.openInspectionDrawer(for: item.id)
            }

            // Stamped Top-Left Folio Index & Top-Right Quiet Status / Cedar Rest
            HStack(alignment: .center, spacing: 8) {
                Text(stampedFolioLabel)
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkTertiary)

                Spacer(minLength: 6)

                if isCedarRestActive {
                    CedarRestHaloBadge(
                        cedarRestUntilMs: item.care.cedarRestUntilMs,
                        compact: true
                    )
                } else if shouldShowTopRightStatusBadge {
                    GarmentStatusBadge(status: item.status)
                }
            }
            .padding(.horizontal, 13)
            .padding(.top, 11)
            .allowsHitTesting(false)
        }
    }

    // MARK: - Engraved Champagne-Gold & PBR Fabric-Shader Archival Plate

    private var engravedArchivalSwatchPlate: some View {
        let isLightCloth = item.material.oklchPrimary.l > 0.70
        let plateInk = isLightCloth
            ? Color.black.opacity(0.76)
            : Color.white.opacity(0.90)
        let plateRule = isLightCloth
            ? Color.black.opacity(0.20)
            : Color.white.opacity(0.24)

        return VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(primarySwatchColor)
                    .atelierMaterialSwatch(
                        fabricType: item.material.fabricType,
                        sheen: item.material.sheen,
                        roughness: item.material.roughness,
                        lightOffset: isHovered ? CGSize(width: 26, height: -20) : .zero
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(palette.goldHairline, lineWidth: 0.85)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .inset(by: 5)
                            .strokeBorder(plateRule, lineWidth: 0.65)
                    )
                    .shadow(
                        color: Color.black.opacity(palette.isDark ? 0.34 : 0.11),
                        radius: 8,
                        x: 0,
                        y: 4
                    )

                VStack(spacing: 5) {
                    Text(archivalMonogram)
                        .font(AtelierTypography.serif(size: 19, weight: .regular))
                        .tracking(1.6)
                        .foregroundStyle(plateInk)

                    Rectangle()
                        .fill(plateRule)
                        .frame(width: 26, height: 0.75)

                    Text(item.material.fabricType.displayLabel.uppercased())
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.1)
                        .foregroundStyle(plateInk.opacity(0.86))
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                }
            }
            .frame(maxWidth: 168, maxHeight: 118)

            if !item.material.colorName.isEmpty {
                Text(item.material.colorName.uppercased())
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.1)
                    .foregroundStyle(palette.inkTertiary)
                    .lineLimit(1)
            }
        }
    }

    // MARK: - Calm Resting Metadata + Hover Whisper Strip

    private var restingMetadataAndWhisper: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                store.openInspectionDrawer(for: item.id)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.brand.uppercased())
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.2)
                        .foregroundStyle(palette.accentGold)
                        .lineLimit(1)

                    Text(item.name)
                        .font(AtelierTypography.cardTitle)
                        .foregroundStyle(palette.inkPrimary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 14)
                .padding(.top, 13)
                .padding(.bottom, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Fixed-height whisper baseline so hovering at 120fps never shifts gallery rows
            ZStack {
                if isHovered {
                    VStack(spacing: 0) {
                        Rectangle()
                            .fill(palette.goldHairline)
                            .frame(height: 0.75)

                        HStack(spacing: 8) {
                            Text(whisperSpecLabel)
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(palette.inkSecondary)
                                .lineLimit(1)

                            Spacer(minLength: 6)

                            whisperPrimaryAction
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                    }
                    .transition(.opacity)
                }
            }
            .frame(height: 31)
        }
    }

    @ViewBuilder
    private var whisperPrimaryAction: some View {
        switch item.status {
        case .owned:
            Button {
                store.logWear(for: item.id)
            } label: {
                Text("+1 Wear")
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(palette.surfaceInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(palette.goldHairline, lineWidth: 0.85)
                    )
            }
            .buttonStyle(.plain)

        case .commissioned, .inTransit:
            Button {
                store.markItemsDelivered([item.id])
            } label: {
                Text("Mark Delivered")
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.accentGold)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(palette.accentGold.opacity(palette.isDark ? 0.14 : 0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(palette.goldHairline, lineWidth: 0.85)
                    )
            }
            .buttonStyle(.plain)

        case .watchlist:
            Button {
                store.markItemsDelivered([item.id])
            } label: {
                Text("Acquire")
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(palette.borderStrong, lineWidth: 0.75)
                    )
            }
            .buttonStyle(.plain)

        case .archived:
            Text("ARCHIVED")
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(1.0)
                .foregroundStyle(palette.inkTertiary)
        }
    }

    // MARK: - Sartorial Context Menu

    @ViewBuilder
    private var cardContextMenu: some View {
        Button {
            store.openInspectionDrawer(for: item.id, chapter: .folio)
        } label: {
            Label("Inspect Folio", systemImage: "book.closed")
        }

        Button {
            store.openInspectionDrawer(for: item.id, chapter: .craftAndFit)
        } label: {
            Label("Inspect Craft & Fit", systemImage: "ruler")
        }

        Button {
            store.openInspectionDrawer(for: item.id, chapter: .houseAndCloth)
        } label: {
            Label("Inspect House & Cloth", systemImage: "building.columns")
        }

        Divider()

        switch item.status {
        case .owned:
            Button {
                store.logWear(for: item.id, weather: .clear)
            } label: {
                Label("Log Wear (+1 · Clear)", systemImage: "sun.max")
            }

            Button {
                store.logWear(for: item.id, weather: .rain)
            } label: {
                Label("Log Wear (Rain / Wet Pavement)", systemImage: "cloud.rain")
            }

            if item.wearCount > 0 {
                Button {
                    store.decrementWear(for: item.id)
                } label: {
                    Label("Adjust Wear Count (−1)", systemImage: "minus.circle")
                }
            }

        case .commissioned, .inTransit:
            Button {
                store.markItemsDelivered([item.id])
            } label: {
                Label("Mark Delivered to Wardrobe", systemImage: "shippingbox.and.arrow.backward")
            }

        case .watchlist:
            Button {
                store.markItemsDelivered([item.id])
            } label: {
                Label("Move from Watchlist to Wardrobe", systemImage: "archivebox")
            }

        case .archived:
            Button {
                store.logWear(for: item.id, weather: .clear)
            } label: {
                Label("Log Wear (+1)", systemImage: "plus.circle")
            }
        }

        Divider()

        Button {
            onRequestQuickPhoto(item.id)
        } label: {
            Label("Attach Photograph from Mac…", systemImage: "photo.badge.plus")
        }

        Button {
            ContinuityCameraCoordinator.shared.presentCaptureMenu(
                title: "Capture Photograph or Receipt — \(item.name)"
            ) { payload in
                switch payload {
                case .capturedPhoto(let url):
                    Task { @MainActor in
                        await store.attachPhotoWithVisionCutout(to: item.id, fileURL: url)
                    }
                case .scannedDocument(let url):
                    Task { @MainActor in
                        await store.scanAndApplyReceiptOrCareTag(to: item.id, from: url)
                    }
                }
            }
        } label: {
            Label("Capture via iPhone Continuity…", systemImage: "iphone.rear.camera")
        }

        Divider()

        Button {
            store.activeEditorMode = .edit(item)
        } label: {
            Label("Edit Piece", systemImage: "pencil")
        }

        Button {
            store.toggleFavorite(for: item.id)
        } label: {
            Label(
                item.favorite ? "Remove Favorite Mark" : "Favorite",
                systemImage: item.favorite ? "bookmark.slash" : "bookmark"
            )
        }

        Divider()

        Button(role: .destructive) {
            store.deleteItem(id: item.id)
        } label: {
            Label("Remove", systemImage: "trash")
        }
    }
}
