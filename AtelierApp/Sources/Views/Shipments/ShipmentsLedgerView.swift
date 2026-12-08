import SwiftUI
import AppKit
#if canImport(AtelierCore)
import AtelierCore
#endif

private struct ShipmentGroupCardModel: Identifiable {
    let id: String
    let orderRefDisplay: String
    let merchantLabel: String
    let carrierLabel: String
    let trackingNumber: String
    let trackingURL: URL?
    let orderDateLabel: String
    let isDelivered: Bool
    let inTransitCount: Int
    let progressFraction: CGFloat
    let financialSummaryLine: String
    let items: [ItemRecord]
}

public struct ShipmentsLedgerView: View {
    @ObservedObject public var store: AtelierStore
    @Environment(\.atelierPalette) private var palette

    public init(store: AtelierStore) {
        self.store = store
    }

    private var groupedShipments: [ShipmentGroupCardModel] {
        let relevant = store.items.filter {
            !$0.shipment.orderRef.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || $0.status == .inTransit
        }
        guard !relevant.isEmpty else { return [] }

        var groups: [String: [ItemRecord]] = [:]
        var keyOrder: [String] = []

        for item in relevant {
            let trimmedRef = item.shipment.orderRef.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = trimmedRef.isEmpty ? "__UNGROUPED_INCOMING__" : trimmedRef
            if groups[key] == nil {
                keyOrder.append(key)
                groups[key] = []
            }
            groups[key]?.append(item)
        }

        let models: [ShipmentGroupCardModel] = keyOrder.compactMap { key in
            guard let groupItems = groups[key], !groupItems.isEmpty else { return nil }
            let isUngrouped = (key == "__UNGROUPED_INCOMING__")
            let orderRefDisplay = isUngrouped ? "Incoming Parcel" : key

            let uniqueBrands = Array(Set(groupItems.map(\.brand).filter { !$0.isEmpty })).sorted()
            let merchantLabel = uniqueBrands.isEmpty ? "Wardrobe Order" : uniqueBrands.joined(separator: ", ")

            let carrier = groupItems.map(\.shipment.carrier).first(where: { !$0.isEmpty }) ?? "Courier"
            let tracking = groupItems.map(\.shipment.tracking).first(where: { !$0.isEmpty }) ?? "—"
            let trackingURL = groupItems.compactMap(\.resolvedTrackingURL).first
            let orderDate = groupItems.map(\.shipment.orderDate).first(where: { !$0.isEmpty }) ?? "—"

            let inTransitCount = groupItems.filter { $0.status == .inTransit }.count
            let isDelivered = groupItems.allSatisfy { $0.status == .owned }
            let progress: CGFloat = isDelivered ? 1.0 : (tracking != "—" ? 0.72 : 0.48)

            let fin = store.computeVerifiedFinancialSummary(for: groupItems)
            var parts: [String] = []
            if !fin.spendByCurrency.isEmpty {
                parts.append("Landed total: \(fin.formattedVerifiedSpend)")
            }
            if !fin.formattedRetailSavings.isEmpty {
                parts.append("Saved \(fin.formattedRetailSavings) off retail")
            }
            if !fin.dutiesAndShippingByCurrency.isEmpty {
                parts.append("Includes \(fin.formattedDutiesAndShipping) shipping/duties")
            }

            return ShipmentGroupCardModel(
                id: key,
                orderRefDisplay: orderRefDisplay,
                merchantLabel: merchantLabel,
                carrierLabel: carrier,
                trackingNumber: tracking,
                trackingURL: trackingURL,
                orderDateLabel: orderDate,
                isDelivered: isDelivered,
                inTransitCount: inTransitCount,
                progressFraction: progress,
                financialSummaryLine: parts.isEmpty ? "Tracked in your local wardrobe ledger" : parts.joined(separator: " · "),
                items: groupItems
            )
        }

        return models.sorted { lhs, rhs in
            if lhs.isDelivered != rhs.isDelivered {
                return !lhs.isDelivered && rhs.isDelivered
            }
            return lhs.orderRefDisplay < rhs.orderRefDisplay
        }
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                let groups = groupedShipments
                if groups.isEmpty {
                    emptyShipmentsCard
                } else {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 380, maximum: 580), spacing: 16, alignment: .top)],
                        spacing: 16
                    ) {
                        ForEach(groups) { shipment in
                            shipmentCard(shipment)
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 36)
        }
    }

    // MARK: - Empty State

    private var emptyShipmentsCard: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(palette.accentLeather.opacity(0.14))
                    .frame(width: 52, height: 52)
                Image(systemName: "shippingbox")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(palette.accentLeather)
            }

            VStack(spacing: 5) {
                Text("No incoming shipments or tracked orders yet")
                    .font(AtelierTypography.editorialTitle)
                    .foregroundStyle(palette.inkPrimary)
                Text("Add a piece with status In Transit or attach an Order Reference & Carrier Tracking number to track international customs, landed costs, and parcel arrival.")
                    .font(AtelierTypography.body)
                    .foregroundStyle(palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 480)
            }

            Button {
                store.activeEditorMode = .create(presetStatus: .inTransit)
            } label: {
                Label("Add Incoming Order", systemImage: "plus")
                    .font(AtelierTypography.bodySemibold)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 9).fill(palette.accentLeather))
            }
            .buttonStyle(.plain)
        }
        .padding(42)
        .frame(maxWidth: .infinity)
        .atelierCard(cornerRadius: 16)
    }

    // MARK: - Shipment Provenance & Landed-Cost Card

    private func shipmentCard(_ s: ShipmentGroupCardModel) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(s.carrierLabel.uppercased()) · \(s.orderRefDisplay.uppercased())")
                        .font(AtelierTypography.sectionEyebrow)
                        .tracking(0.6)
                        .foregroundStyle(palette.accentLeather)

                    Text(s.merchantLabel)
                        .font(AtelierTypography.cardTitle)
                        .foregroundStyle(palette.inkPrimary)
                }

                Spacer()

                Text(s.isDelivered ? "Delivered" : "In Transit")
                    .font(AtelierTypography.microBadge)
                    .foregroundStyle(s.isDelivered ? palette.statusEmerald : palette.accentLeather)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill((s.isDelivered ? palette.statusEmerald : palette.accentLeather).opacity(0.14))
                    )
            }

            // Tracking & Order Metadata Box
            VStack(spacing: 7) {
                HStack {
                    Text("Tracking #")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                    if let url = s.trackingURL {
                        Button {
                            NSWorkspace.shared.open(url)
                        } label: {
                            HStack(spacing: 4) {
                                Text(s.trackingNumber)
                                    .font(AtelierTypography.ledgerNumber)
                                Image(systemName: "arrow.up.right.square")
                                    .font(.system(size: 11))
                            }
                            .foregroundStyle(palette.accentNavy)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(s.trackingNumber)
                            .font(AtelierTypography.ledgerNumber)
                            .foregroundStyle(palette.inkPrimary)
                    }
                }

                HStack {
                    Text("Order Date")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                    Text(s.orderDateLabel)
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                }

                HStack {
                    Text("Status")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                    Text(s.isDelivered ? "Delivered to Closet" : "\(s.inTransitCount) piece\(s.inTransitCount == 1 ? "" : "s") In Transit")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderHairline, lineWidth: 1))

            // 4-Stage Parcel Progress Rail
            VStack(spacing: 5) {
                HStack {
                    Text("Ordered")
                    Spacer()
                    Text("Shipped")
                    Spacer()
                    Text("Customs / Hub")
                    Spacer()
                    Text("Delivered")
                }
                .font(AtelierTypography.microBadge)
                .foregroundStyle(palette.inkTertiary)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.surfaceInset)
                            .frame(height: 7)
                        Capsule()
                            .fill(s.isDelivered ? palette.statusEmerald : palette.accentLeather)
                            .frame(width: max(12, geo.size.width * s.progressFraction), height: 7)
                    }
                }
                .frame(height: 7)
            }

            // Itemized Parcel Pieces
            VStack(alignment: .leading, spacing: 6) {
                Text("PARCEL CONTENTS (\(s.items.count))")
                    .font(AtelierTypography.sectionEyebrow)
                    .foregroundStyle(palette.inkSecondary)

                ForEach(s.items, id: \.id) { item in
                    Button {
                        store.openInspectionDrawer(for: item.id)
                    } label: {
                        HStack(spacing: 9) {
                            Circle()
                                .fill(OklchColorEngine.color(from: item.material.oklchPrimary))
                                .frame(width: 10, height: 10)
                            Text(item.name)
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(palette.inkPrimary)
                                .lineLimit(1)
                            if !item.sizeLabel.isEmpty {
                                Text("· \(item.sizeLabel)")
                                    .font(AtelierTypography.caption)
                                    .foregroundStyle(palette.inkSecondary)
                            }
                            Spacer()
                            Text(item.financials.currency.formatMinor(item.financials.priceMinor))
                                .font(AtelierTypography.ledgerNumber)
                                .foregroundStyle(palette.inkPrimary)
                        }
                        .padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(s.financialSummaryLine)
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)

            Divider().overlay(palette.borderHairline)

            // Footer Actions
            HStack(spacing: 8) {
                if s.trackingNumber != "—" {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(s.trackingNumber, forType: .string)
                        store.presentToast("Tracking number copied")
                    } label: {
                        Label("Copy Tracking", systemImage: "doc.on.doc")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceInset))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(palette.borderStrong, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                if let url = s.trackingURL {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("Track Carrier", systemImage: "arrow.up.right.square")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.accentNavy)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceInset))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(palette.borderStrong, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                if !s.isDelivered {
                    Button {
                        store.markItemsDelivered(s.items.map(\.id))
                    } label: {
                        Label("Mark Delivered", systemImage: "checkmark.circle.fill")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8).fill(palette.statusEmerald))
                    }
                    .buttonStyle(.plain)
                } else {
                    HStack(spacing: 8) {
                        Label("In Closet", systemImage: "checkmark")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.statusEmerald)

                        if s.id != "__UNGROUPED_INCOMING__" {
                            Button("Revert") {
                                store.revertShipmentToInTransit(s.items.map(\.id), orderRef: s.orderRefDisplay)
                            }
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(18)
        .atelierCard(cornerRadius: 14)
    }
}
