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
    public let onRequestQuickPhoto: (String) -> Void

    @Environment(\.atelierPalette) private var palette
    @State private var decodedThumbnail: NSImage? = nil
    @State private var isHovering: Bool = false

    public init(
        store: AtelierStore,
        item: ItemRecord,
        morphNamespace: Namespace.ID,
        isEditorialVariableAspect: Bool,
        onRequestQuickPhoto: @escaping (String) -> Void
    ) {
        self.store = store
        self.item = item
        self.morphNamespace = morphNamespace
        self.isEditorialVariableAspect = isEditorialVariableAspect
        self.onRequestQuickPhoto = onRequestQuickPhoto
    }

    private var primarySwatchColor: Color {
        OklchColorEngine.color(from: item.material.oklchPrimary)
    }

    private var mediaHeight: CGFloat {
        guard isEditorialVariableAspect else { return 208 }
        switch item.category {
        case .outerwear, .tailoring, .trousers:
            return !item.media.isEmpty ? 256 : 216
        case .footwear:
            return !item.media.isEmpty ? 214 : 186
        default:
            return !item.media.isEmpty ? 232 : 196
        }
    }

    public var body: some View {
        let isInspected = store.inspectedItemId == item.id

        VStack(alignment: .leading, spacing: 0) {
            mediaHeader(isInspected: isInspected)

            VStack(alignment: .leading, spacing: 10) {
                // Brand Eyebrow, Title & Status Badge
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.brand.uppercased())
                            .font(AtelierTypography.sectionEyebrow)
                            .tracking(0.6)
                            .foregroundStyle(palette.accentLeather)
                            .lineLimit(1)

                        Button {
                            store.openInspectionDrawer(for: item.id)
                        } label: {
                            Text(item.name)
                                .font(AtelierTypography.cardTitle)
                                .foregroundStyle(isHovering ? palette.accentLeather : palette.inkPrimary)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 4)

                    GarmentStatusBadge(status: item.status)
                }

                // OKLCH Material Swatch Pill, Size & Season
                FlowMetadataRow(
                    item: item,
                    swatchColor: primarySwatchColor,
                    palette: palette
                )

                // Financials & Cost-Per-Wear Telemetry
                HStack(alignment: .firstTextBaseline) {
                    Text(formattedPriceWithDuty)
                        .font(AtelierTypography.ledgerNumber)
                        .foregroundStyle(palette.inkPrimary)

                    Spacer()

                    HStack(spacing: 5) {
                        Text("\(item.wearCount) wear\(item.wearCount == 1 ? "" : "s")")
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)

                        if let cpwMinor = item.costPerWearMinor {
                            Text("· \(item.financials.currency.formatMinor(cpwMinor))/w")
                                .font(AtelierTypography.monoSmall)
                                .foregroundStyle(palette.accentNavy)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(palette.accentNavy.opacity(palette.isDark ? 0.18 : 0.10))
                                )
                        }
                    }
                }

                if let lastWorn = item.lastWornLabel, !lastWorn.isEmpty {
                    Text("Last worn: \(lastWorn)")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.statusEmerald)
                }

                if item.care.needsConditioningAlert {
                    HStack(spacing: 5) {
                        Image(systemName: "drop.triangle.fill")
                            .font(.system(size: 10))
                        Text(item.care.conditioningAlertMessage ?? "Conditioning recommended")
                            .font(AtelierTypography.microBadge)
                            .lineLimit(1)
                    }
                    .foregroundStyle(palette.accentLeather)
                }

                if !item.notes.isEmpty {
                    Text(item.notes)
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                        .lineLimit(2)
                }
            }
            .padding(14)

            Divider().overlay(palette.borderHairline)

            actionFooter
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .atelierCard(cornerRadius: 14, isHighlighted: isInspected || isHovering)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.16)) {
                isHovering = hovering
            }
        }
        .contextMenu {
            Button {
                ContinuityCameraCoordinator.shared.presentCaptureMenu(
                    title: "Take Photo / Scan Receipt — \(item.name)"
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
                Label("Take Photo / Scan Receipt with iPhone", systemImage: "iphone.rear.camera")
            }

            Button {
                onRequestQuickPhoto(item.id)
            } label: {
                Label("Attach Photo from Mac…", systemImage: "photo.badge.plus")
            }

            Divider()

            Button {
                store.logWear(for: item.id, weather: .clear)
            } label: {
                Label("Log Wear (+1 · Clear)", systemImage: "sun.max")
            }

            Button {
                store.logWear(for: item.id, weather: .rain)
            } label: {
                Label("Log Wear in Rain / Wet Pavement", systemImage: "cloud.rain")
            }

            Button {
                store.openInspectionDrawer(for: item.id)
            } label: {
                Label("Inspect Patina & Care Rituals", systemImage: "sparkles")
            }

            Button {
                store.activeEditorMode = .edit(item)
            } label: {
                Label("Edit Piece…", systemImage: "pencil")
            }

            Divider()

            Button(role: .destructive) {
                store.deleteItem(id: item.id)
            } label: {
                Label("Delete Piece", systemImage: "trash")
            }
        }
        .task(id: "\(item.primaryMediaAsset?.blake3Hash ?? "none")-\(item.primaryMediaAsset?.cutoutHash ?? "raw")") {
            if let asset = item.primaryMediaAsset {
                decodedThumbnail = await store.loadThumbnail(for: asset, preferredWidthPx: 640)
            } else {
                decodedThumbnail = nil
            }
        }
    }

    // MARK: - Media Header with matchedGeometryEffect Morph Source

    private func mediaHeader(isInspected: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            Group {
                if let nsImage = decodedThumbnail {
                    Image(nsImage: nsImage)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: mediaHeight)
                        .clipped()
                } else {
                    wovenSwatchPlaceholder
                        .frame(height: mediaHeight)
                }
            }
            .matchedGeometryEffect(
                id: "garment-hero-\(item.id)",
                in: morphNamespace,
                isSource: !isInspected
            )
            .contentShape(Rectangle())
            .onTapGesture {
                store.openInspectionDrawer(for: item.id)
            }

            // Top Overlay Badges (Category, Cedar Rest Halo & Favorite Heart)
            HStack(spacing: 6) {
                Text(item.category.displayLabel)
                    .font(AtelierTypography.microBadge)
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Capsule(style: .continuous)
                            .fill(palette.surfaceElevated.opacity(0.92))
                    )

                CedarRestHaloBadge(
                    cedarRestUntilMs: item.care.cedarRestUntilMs,
                    compact: true
                )

                Spacer()

                Button {
                    store.toggleFavorite(for: item.id)
                } label: {
                    Image(systemName: item.favorite ? "heart.fill" : "heart")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(item.favorite ? palette.accentLeather : palette.inkSecondary)
                        .frame(width: 30, height: 30)
                        .background(
                            Circle()
                                .fill(palette.surfaceElevated.opacity(0.92))
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(11)

            // Bottom Overlay Badges (Retail Savings & Quick Photo Button)
            VStack {
                Spacer()
                HStack {
                    if let savingsMinor = item.retailSavingsMinor {
                        Text("Saved \(item.financials.currency.formatMinor(savingsMinor))")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(palette.statusEmerald.opacity(0.92))
                            )
                    }

                    Spacer()

                    if decodedThumbnail == nil {
                        Button {
                            onRequestQuickPhoto(item.id)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(palette.accentLeather)
                                Text("Add Photo")
                                    .font(AtelierTypography.microBadge)
                                    .foregroundStyle(palette.inkPrimary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(palette.surfaceElevated.opacity(0.94))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(palette.borderHairline, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(11)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)
        }
    }

    private var wovenSwatchPlaceholder: some View {
        ZStack {
            LinearGradient(
                colors: [
                    palette.surfaceInset,
                    OklchColorEngine.displayP3Color(
                        l: palette.isDark ? 0.20 : 0.92,
                        c: min(Double(item.material.oklchPrimary.c) * 0.25, 0.03),
                        hDegrees: Double(item.material.oklchPrimary.h)
                    )
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(primarySwatchColor)
                        .frame(width: 58, height: 58)
                        .atelierMaterialSwatch(
                            fabricType: item.material.fabricType,
                            sheen: item.material.sheen,
                            roughness: item.material.roughness,
                            lightOffset: isHovering ? CGSize(width: 0.28, height: -0.24) : .zero
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.75), lineWidth: 1.5)
                        )
                        .shadow(color: Color.black.opacity(0.16), radius: 6, x: 0, y: 3)

                    Image(systemName: item.category.sfSymbol)
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(item.material.oklchPrimary.l > 0.72 ? Color.black.opacity(0.8) : Color.white)
                }

                VStack(spacing: 2) {
                    Text(item.material.colorName.isEmpty ? item.brand : item.material.colorName)
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                    Text("\(item.material.fabricType.displayLabel)\(item.sizeLabel.isEmpty ? "" : " · \(item.sizeLabel)")")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkSecondary)
                }
            }
            .padding(.horizontal, 12)
        }
    }

    // MARK: - Action Footer (`+1 Wear` Haptic Detent / Mark Delivered / Inspect)

    private var actionFooter: some View {
        let completedCareCount = item.care.completedTaskIds.count

        return HStack(spacing: 8) {
            switch item.status {
            case .inTransit:
                Button {
                    store.markItemsDelivered([item.id])
                } label: {
                    Label("Delivered", systemImage: "shippingbox.and.arrow.backward.fill")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(palette.statusEmerald)
                        )
                }
                .buttonStyle(.plain)

            case .watchlist:
                Button {
                    store.markItemsDelivered([item.id])
                } label: {
                    Label("Move to Closet", systemImage: "plus.circle.fill")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(palette.accentNavy)
                        )
                }
                .buttonStyle(.plain)

            case .owned, .archived:
                HStack(spacing: 5) {
                    if item.wearCount > 0 {
                        Button {
                            store.decrementWear(for: item.id)
                        } label: {
                            Text("−")
                                .font(AtelierTypography.monoSmall)
                                .foregroundStyle(palette.inkSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(palette.surfaceElevated)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(palette.borderStrong, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        store.logWear(for: item.id)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                            Text("Log Wear")
                                .font(AtelierTypography.captionMedium)
                        }
                        .foregroundStyle(palette.canvas)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(palette.inkPrimary)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()

            HStack(spacing: 4) {
                Button {
                    store.openInspectionDrawer(for: item.id)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.accentLeather)
                        if completedCareCount > 0 {
                            Text("\(completedCareCount)")
                                .font(AtelierTypography.monoSmall)
                                .foregroundStyle(palette.inkSecondary)
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceElevated.opacity(0.6)))
                }
                .buttonStyle(.plain)
                .help("Inspect garment & care checklist")

                Button {
                    store.activeEditorMode = .edit(item)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .help("Edit details")

                Button {
                    store.deleteItem(id: item.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.dangerCrimson.opacity(0.85))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .help("Delete piece")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(palette.surfaceInset.opacity(0.55))
    }

    private var formattedPriceWithDuty: String {
        guard let priceMinor = item.financials.priceMinor else {
            return "Owned piece"
        }
        let baseStr = item.financials.currency.formatMinor(priceMinor)
        if let duty = item.financials.dutyUsdMinor, duty > 0 {
            return "\(baseStr) (+\(CurrencyCode.usd.formatMinor(duty)) duty)"
        }
        return baseStr
    }
}

private struct FlowMetadataRow: View {
    let item: ItemRecord
    let swatchColor: Color
    let palette: AtelierPalette

    var body: some View {
        HStack(spacing: 6) {
            if !item.material.colorName.isEmpty {
                HStack(spacing: 5) {
                    Circle()
                        .fill(swatchColor)
                        .frame(width: 10, height: 10)
                        .atelierMaterialSwatch(
                            fabricType: item.material.fabricType,
                            sheen: item.material.sheen,
                            roughness: item.material.roughness
                        )
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.5))
                    Text(item.material.colorName)
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(RoundedRectangle(cornerRadius: 6).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.borderHairline, lineWidth: 0.8))
            }

            if !item.sizeLabel.isEmpty {
                Text(item.sizeLabel)
                    .font(AtelierTypography.microBadge)
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.borderHairline, lineWidth: 0.8))
            }

            Text(item.season.displayLabel)
                .font(AtelierTypography.microBadge)
                .foregroundStyle(palette.inkSecondary)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(RoundedRectangle(cornerRadius: 6).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.borderHairline, lineWidth: 0.8))
        }
    }
}
