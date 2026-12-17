import SwiftUI
import AppKit
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Waybill Ledger Filter

private enum WaybillLedgerFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All Waybills"
    case active = "Active Dispatches"
    case delivered = "Delivered"

    var id: String { rawValue }
}

// MARK: - Journeys Workspace Host (Full-Bleed 3D Marble & Gold Globe + Multi-Currency Waybill Ledger)

public struct ShipmentsLedgerView: View {
    @ObservedObject public var store: AtelierStore
    @Environment(\.atelierPalette) private var palette

    @State private var isShowingWaybillLedger: Bool = false
    @State private var ledgerFilter: WaybillLedgerFilter = .all
    @State private var focusedGlobeItemId: String? = nil

    public init(store: AtelierStore) {
        self.store = store
    }

    /// Items relevant to the Waybill & Customs Duty table:
    /// active dispatches (`.inTransit`, `.commissioned`) plus any piece with shipment provenance (`orderRef`, `tracking`, `carrier`, `shippingMinor`, or `dutyUsdMinor`).
    private var allWaybillItems: [ItemRecord] {
        let tracked = store.displayedItemsSource.filter { item in
            item.status == .inTransit
                || item.status == .commissioned
                || !item.shipment.orderRef.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !item.shipment.tracking.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !item.shipment.carrier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || (item.financials.shippingMinor ?? 0) > 0
                || (item.financials.dutyUsdMinor ?? 0) > 0
        }
        let source = tracked.isEmpty ? store.displayedItemsSource : tracked
        return source.sorted { lhs, rhs in
            let lhsActive = (lhs.status == .inTransit || lhs.status == .commissioned)
            let rhsActive = (rhs.status == .inTransit || rhs.status == .commissioned)
            if lhsActive != rhsActive {
                return lhsActive && !rhsActive
            }
            if lhs.status.sortPriority != rhs.status.sortPriority {
                return lhs.status.sortPriority < rhs.status.sortPriority
            }
            return lhs.updatedAtMs > rhs.updatedAtMs
        }
    }

    private var filteredWaybillItems: [ItemRecord] {
        switch ledgerFilter {
        case .all:
            return allWaybillItems
        case .active:
            return allWaybillItems.filter { $0.status == .inTransit || $0.status == .commissioned }
        case .delivered:
            return allWaybillItems.filter { $0.status == .owned }
        }
    }

    public var body: some View {
        ZStack(alignment: .topTrailing) {
            if isShowingWaybillLedger {
                waybillLedgerStage
                    .transition(.opacity)
            } else {
                // Full-bleed 3D Honed Stone & 24k Champagne Gold Interactive Globe (Default)
                if let focusedId = focusedGlobeItemId {
                    SpatialJourneysGlobeView(store: store, initialSelectedItemId: focusedId)
                        .transition(.opacity)
                } else {
                    SpatialJourneysGlobeView(store: store)
                        .transition(.opacity)
                }
            }

            // Crisp Top-Right Architectural Mode Toggle ("3D Globe" / "Waybill Ledger")
            floatingWorkspaceModeToggle
                .padding(.top, 76)
                .padding(.trailing, 22)
                .zIndex(8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Architectural Toggle ("3D Globe" / "Waybill Ledger")

    private var floatingWorkspaceModeToggle: some View {
        HStack(spacing: 3) {
            Button {
                guard isShowingWaybillLedger else { return }
                withAnimation(.easeInOut(duration: 0.24)) {
                    isShowingWaybillLedger = false
                }
                AtelierHaptics.drawerTransition()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "globe.europe.africa")
                        .font(.system(size: 11, weight: .medium))
                    Text("3D Globe")
                        .font(isShowingWaybillLedger ? AtelierTypography.caption : AtelierTypography.captionMedium)
                }
                .foregroundStyle(!isShowingWaybillLedger ? palette.inkPrimary : palette.inkSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(!isShowingWaybillLedger ? palette.accentGold.opacity(palette.isDark ? 0.20 : 0.13) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(
                            !isShowingWaybillLedger ? palette.accentGold.opacity(0.62) : Color.clear,
                            lineWidth: 0.75
                        )
                )
            }
            .buttonStyle(.plain)

            Button {
                guard !isShowingWaybillLedger else { return }
                withAnimation(.easeInOut(duration: 0.24)) {
                    isShowingWaybillLedger = true
                }
                AtelierHaptics.drawerTransition()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "tablecells")
                        .font(.system(size: 11, weight: .medium))
                    Text("Waybill Ledger")
                        .font(isShowingWaybillLedger ? AtelierTypography.captionMedium : AtelierTypography.caption)
                    Text("\(allWaybillItems.count)")
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(isShowingWaybillLedger ? palette.accentGold : palette.inkTertiary)
                }
                .foregroundStyle(isShowingWaybillLedger ? palette.inkPrimary : palette.inkSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(isShowingWaybillLedger ? palette.accentGold.opacity(palette.isDark ? 0.20 : 0.13) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(
                            isShowingWaybillLedger ? palette.accentGold.opacity(0.62) : Color.clear,
                            lineWidth: 0.75
                        )
                )
            }
            .buttonStyle(.plain)
        }
        .padding(3.5)
        .atelierFloatingGlassPlinth(cornerRadius: 4)
    }

    // MARK: - Rule-Separated Multi-Currency Waybill & Customs Duty Ledger

    private var waybillLedgerStage: some View {
        let items = filteredWaybillItems
        let financialSummary = store.computeVerifiedFinancialSummary(for: items)

        return ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 18) {
                // Editorial Masthead (reserves trailing clearance for the floating toggle plinth)
                HStack(alignment: .bottom, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("INTERNATIONAL WAYBILLS · FREIGHT & CUSTOMS REGISTER")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.6)
                            .foregroundStyle(palette.accentGold)

                        Text("Waybill & Customs Duty Ledger")
                            .font(AtelierTypography.heroTitle)
                            .foregroundStyle(palette.inkPrimary)
                    }

                    Spacer()
                }
                .padding(.trailing, 250)

                // Filter Strip & "+ Log Dispatch"
                HStack(alignment: .center, spacing: 8) {
                    ForEach(WaybillLedgerFilter.allCases) { filter in
                        let isSelected = (ledgerFilter == filter)
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                ledgerFilter = filter
                            }
                            AtelierHaptics.drawerTransition()
                        } label: {
                            Text(filter.rawValue.uppercased())
                                .font(AtelierTypography.architecturalEyebrow)
                                .tracking(1.0)
                                .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(
                                            isSelected
                                                ? palette.accentGold.opacity(palette.isDark ? 0.18 : 0.11)
                                                : palette.surfaceElevated
                                        )
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .strokeBorder(
                                            isSelected ? palette.accentGold.opacity(0.65) : palette.borderHairline,
                                            lineWidth: 0.75
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    Button {
                        store.activeEditorMode = .create(presetStatus: .inTransit)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(palette.accentGold)
                            Text("Log Dispatch")
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(palette.inkPrimary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(palette.surfaceElevated)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(palette.accentGold.opacity(0.55), lineWidth: 0.85)
                        )
                    }
                    .buttonStyle(.plain)
                }

                // Multi-Currency Discreet-Aware Financial Summary Plinths
                HStack(spacing: 12) {
                    ledgerSummaryPlinth(
                        eyebrow: "ACTIVE DISPATCHES",
                        value: "\(store.inTransitItemsCount) Transit · \(store.commissionedItemsCount) MTO",
                        sublabel: "Vault destination: \(store.destinationCityLabel)"
                    )

                    ledgerSummaryPlinth(
                        eyebrow: "VERIFIED LANDED SPEND",
                        value: store.maskMoneyString(financialSummary.formattedVerifiedSpend),
                        sublabel: "Native multi-currency waybill totals"
                    )

                    ledgerSummaryPlinth(
                        eyebrow: "FREIGHT & IMPORT DUTIES",
                        value: store.maskMoneyString(financialSummary.formattedDutiesAndShipping),
                        sublabel: "Settled courier freight + US customs duty"
                    )

                    ledgerSummaryPlinth(
                        eyebrow: "RETAIL SAVINGS",
                        value: financialSummary.formattedRetailSavings.isEmpty
                            ? "—"
                            : store.maskMoneyString(financialSummary.formattedRetailSavings),
                        sublabel: "Verified below-retail acquisition delta"
                    )
                }

                // Rule-Separated Multi-Currency Waybill Table
                if items.isEmpty {
                    emptyWaybillState
                } else {
                    waybillTableContainer(items: items)
                }
            }
            .padding(.top, 78)
            .padding(.horizontal, 24)
            .padding(.bottom, 38)
        }
    }

    private func ledgerSummaryPlinth(eyebrow: String, value: String, sublabel: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(eyebrow)
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(1.1)
                .foregroundStyle(palette.accentGold)

            Text(value)
                .font(AtelierTypography.mono(size: 13.5, weight: .medium, relativeTo: .headline))
                .foregroundStyle(palette.inkPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text(sublabel)
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkTertiary)
                .lineLimit(1)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .atelierCard(cornerRadius: 4)
    }

    private var emptyWaybillState: some View {
        VStack(spacing: 12) {
            Image(systemName: "shippingbox")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(palette.accentGold)

            Text("No matching waybills in this filter")
                .font(AtelierTypography.editorialTitle)
                .foregroundStyle(palette.inkPrimary)

            Text("Log a bespoke commission or incoming courier parcel with carrier tracking, shipping freight, and US customs duty to audit landed costs across currencies.")
                .font(AtelierTypography.body)
                .foregroundStyle(palette.inkSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)

            Button {
                store.activeEditorMode = .create(presetStatus: .inTransit)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("Log Incoming Waybill")
                        .font(AtelierTypography.captionMedium)
                }
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(palette.accentGold.opacity(palette.isDark ? 0.22 : 0.14))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(palette.accentGold.opacity(0.65), lineWidth: 0.85)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(38)
        .frame(maxWidth: .infinity)
        .atelierCard(cornerRadius: 4)
    }

    // MARK: - Rule-Separated Table Layout

    private func waybillTableContainer(items: [ItemRecord]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Architectural Column Header Row
            HStack(spacing: 12) {
                tableHeaderCell("WAYBILL / DATE", width: 124, alignment: .leading)
                tableHeaderCell("HOUSE & PIECE", width: nil, alignment: .leading)
                tableHeaderCell("ORIGIN → ROUTE", width: 175, alignment: .leading)
                tableHeaderCell("CARRIER & TRACKING", width: 158, alignment: .leading)
                tableHeaderCell("GARMENT", width: 88, alignment: .trailing)
                tableHeaderCell("FREIGHT", width: 80, alignment: .trailing)
                tableHeaderCell("DUTY (USD)", width: 84, alignment: .trailing)
                tableHeaderCell("LANDED", width: 96, alignment: .trailing)
                tableHeaderCell("ACTIONS", width: 146, alignment: .trailing)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(palette.surfaceInset.opacity(palette.isDark ? 0.65 : 0.78))

            Rectangle()
                .fill(palette.goldHairline)
                .frame(height: 1)

            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                waybillTableRow(item: item)

                if idx < items.count - 1 {
                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(height: 0.75)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .atelierCard(cornerRadius: 4)
    }

    private func tableHeaderCell(_ title: String, width: CGFloat?, alignment: Alignment) -> some View {
        Group {
            if let width = width {
                Text(title)
                    .frame(width: width, alignment: alignment)
            } else {
                Text(title)
                    .frame(maxWidth: .infinity, alignment: alignment)
            }
        }
        .font(AtelierTypography.architecturalEyebrow)
        .tracking(1.1)
        .foregroundStyle(palette.inkTertiary)
        .lineLimit(1)
    }

    private func waybillTableRow(item: ItemRecord) -> some View {
        let cur = item.financials.currency
        let orderRef = item.shipment.orderRef.trimmingCharacters(in: .whitespacesAndNewlines)
        let orderDate = item.shipment.orderDate.trimmingCharacters(in: .whitespacesAndNewlines)
        let carrier = item.shipment.carrier.trimmingCharacters(in: .whitespacesAndNewlines)
        let tracking = item.shipment.tracking.trimmingCharacters(in: .whitespacesAndNewlines)

        let waypoints = store.resolveRouteWaypoints(for: item.id, supplyChainMode: false)
        let routeChain: String = {
            let codes = waypoints.enumerated().map { idx, wp -> String in
                if let code = wp.hubCode, !code.isEmpty {
                    return code.uppercased() == "DEST" ? "VAULT" : code.uppercased()
                }
                return idx == 0 ? "ORIGIN" : "VAULT"
            }
            return codes.isEmpty ? "ORIGIN → VAULT" : codes.joined(separator: " → ")
        }()
        let originCity = store.maker(for: item)?.workshopCity ?? waypoints.first?.city ?? "Atelier"
        let customsCleared = waypoints.last?.customsCleared ?? (item.status == .owned || (item.financials.dutyUsdMinor ?? 0) > 0)

        return HStack(alignment: .center, spacing: 12) {
            // 1. Waybill / Order Date
            VStack(alignment: .leading, spacing: 3) {
                Text(orderRef.isEmpty ? "DIRECT FOLIO" : orderRef)
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)

                Text(orderDate.isEmpty ? cur.isoCode : "\(orderDate) · \(cur.isoCode)")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkTertiary)
                    .lineLimit(1)
            }
            .frame(width: 124, alignment: .leading)

            // 2. House & Piece + Status
            Button {
                store.openInspectionDrawer(for: item.id)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(OklchColorEngine.color(from: item.material.oklchPrimary))
                            .frame(width: 7, height: 7)

                        Text((item.brand.isEmpty ? "PRIVATE ATELIER" : item.brand).uppercased())
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.0)
                            .foregroundStyle(palette.accentGold)
                            .lineLimit(1)

                        GarmentStatusBadge(status: item.status)
                    }

                    HStack(spacing: 5) {
                        Text(item.name)
                            .font(AtelierTypography.serif(size: 14.5, weight: .medium, relativeTo: .headline))
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)

                        if !item.sizeLabel.isEmpty {
                            Text("· \(item.sizeLabel)")
                                .font(AtelierTypography.caption)
                                .foregroundStyle(palette.inkSecondary)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // 3. Origin -> Hubs Route Chain
            VStack(alignment: .leading, spacing: 3) {
                Text(originCity)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)

                Text(routeChain)
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.accentGold)
                    .lineLimit(1)
            }
            .frame(width: 175, alignment: .leading)

            // 4. Carrier & Tracking + Customs Status
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(carrier.isEmpty ? "Atelier Dispatch" : carrier)
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)

                    if customsCleared {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(palette.statusVerdigris)
                            .help("Customs Cleared")
                    }
                }

                if let url = item.resolvedTrackingURL {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        HStack(spacing: 3) {
                            Text(tracking.isEmpty ? "Open Carrier" : tracking)
                                .font(AtelierTypography.folioIndex)
                                .lineLimit(1)
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 8.5, weight: .semibold))
                        }
                        .foregroundStyle(palette.accentNavy)
                    }
                    .buttonStyle(.plain)
                } else if !tracking.isEmpty {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(tracking, forType: .string)
                        store.presentToast("Tracking number copied")
                    } label: {
                        HStack(spacing: 3) {
                            Text(tracking)
                                .font(AtelierTypography.folioIndex)
                                .lineLimit(1)
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 8.5))
                        }
                        .foregroundStyle(palette.inkSecondary)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("—")
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkTertiary)
                }
            }
            .frame(width: 158, alignment: .leading)

            // 5. Base Garment Price (Discreet-Mode-aware)
            Text(store.formatMoney(item.financials.priceMinor, currency: cur))
                .font(AtelierTypography.ledgerNumber)
                .foregroundStyle(palette.inkPrimary)
                .frame(width: 88, alignment: .trailing)

            // 6. Shipping Freight (Discreet-Mode-aware)
            Text(store.formatMoney(item.financials.shippingMinor, currency: cur))
                .font(AtelierTypography.ledgerNumber)
                .foregroundStyle(palette.inkSecondary)
                .frame(width: 80, alignment: .trailing)

            // 7. US Customs Duty in USD (Discreet-Mode-aware)
            Text(store.formatMoney(item.financials.dutyUsdMinor, currency: .usd))
                .font(AtelierTypography.ledgerNumber)
                .foregroundStyle((item.financials.dutyUsdMinor ?? 0) > 0 ? palette.accentGold : palette.inkTertiary)
                .frame(width: 84, alignment: .trailing)

            // 8. Effective Landed Total (Discreet-Mode-aware)
            Text(store.formatMoney(item.effectiveLandedMinor ?? item.financials.priceMinor, currency: cur))
                .font(AtelierTypography.mono(size: 12, weight: .semibold, relativeTo: .callout))
                .foregroundStyle(palette.inkPrimary)
                .frame(width: 96, alignment: .trailing)

            // 9. Actions: Locate on 3D Globe + Mark Delivered / Revert
            HStack(spacing: 6) {
                Button {
                    focusedGlobeItemId = item.id
                    withAnimation(.easeInOut(duration: 0.24)) {
                        isShowingWaybillLedger = false
                    }
                    AtelierHaptics.drawerTransition()
                } label: {
                    Image(systemName: "globe.europe.africa")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.accentGold)
                        .padding(5.5)
                        .background(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(palette.surfaceInset)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(palette.goldHairline, lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)
                .help("Inspect Geodesic Route on 3D Globe")

                if item.status == .inTransit || item.status == .commissioned {
                    Button {
                        store.markItemsDelivered([item.id])
                    } label: {
                        Text("Deliver")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.statusVerdigris)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(palette.statusVerdigris.opacity(palette.isDark ? 0.16 : 0.10))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(palette.statusVerdigris.opacity(0.38), lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Mark Parcel Delivered to Wardrobe")
                } else if !orderRef.isEmpty {
                    Button {
                        store.revertShipmentToInTransit([item.id], orderRef: orderRef)
                    } label: {
                        Text("Revert")
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(palette.surfaceInset)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(palette.borderHairline, lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(width: 146, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }
}
