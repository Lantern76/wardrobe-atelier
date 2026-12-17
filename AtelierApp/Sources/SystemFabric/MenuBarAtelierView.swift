import SwiftUI
import AppKit
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Native macOS MenuBarExtra Window (Honed Marble & Champagne Gold)

public struct MenuBarAtelierView: View {
    @ObservedObject public var store: AtelierStore
    @Environment(\.colorScheme) private var systemColorScheme
    @State private var selectedWeather: WeatherExposure = .clear

    public init(store: AtelierStore) {
        self.store = store
    }

    private var palette: AtelierPalette {
        AtelierPalette.resolve(for: systemColorScheme, mode: store.appearanceMode)
    }

    private var activeDispatchItems: [ItemRecord] {
        store.items.filter { $0.status == .inTransit || $0.status == .commissioned }
    }

    private var activeCedarAndConditioningItems: [ItemRecord] {
        let nowMs = AtelierStore.currentTimestampMs()
        return store.items.filter { item in
            let inCedarRest = (item.care.cedarRestUntilMs ?? 0) > nowMs
            return inCedarRest || item.care.needsConditioningAlert
        }
    }

    private var favoriteOwnedQuickWearItems: [ItemRecord] {
        let owned = store.items.filter { $0.status == .owned }
        let favs = owned.filter(\.favorite)
        return Array((favs.isEmpty ? owned : favs).prefix(3))
    }

    public var body: some View {
        let p = palette

        ZStack {
            VisualEffectVibrancyView(material: .popover, blendingMode: .behindWindow, state: .active)
            p.surfaceElevated.opacity(p.isDark ? 0.90 : 0.95)

            VStack(alignment: .leading, spacing: 0) {
                headerBar(palette: p)

                Rectangle().fill(p.goldHairline).frame(height: 0.75)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        logTodaysOutfitSection(palette: p)
                        inTransitTrackerSection(palette: p)
                        cedarRestAndConditioningSection(palette: p)
                    }
                    .padding(14)
                }
                .frame(maxHeight: 410)

                Rectangle().fill(p.borderHairline).frame(height: 1)

                footerQuickActions(palette: p)
            }
        }
        .frame(width: 368)
        .environment(\.atelierPalette, p)
    }

    // MARK: - Header

    private func headerBar(palette p: AtelierPalette) -> some View {
        HStack(spacing: 10) {
            Rectangle()
                .fill(p.accentGold)
                .frame(width: 2, height: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text("WARDROBE ATELIER")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.6)
                    .foregroundStyle(p.accentGold)
                Text("\(store.ownedItemsCount) active · \(activeDispatchItems.count) dispatches · \(store.totalLoggedWearsCount) wears")
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(p.inkSecondary)
            }

            Spacer()

            Menu {
                ForEach(WeatherExposure.allOrder, id: \.self) { weather in
                    Button {
                        selectedWeather = weather
                    } label: {
                        HStack {
                            Label(weather.displayLabel, systemImage: weather.sfSymbol)
                            if selectedWeather == weather {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: selectedWeather.sfSymbol)
                        .font(.system(size: 11, weight: .medium))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                }
                .foregroundStyle(p.inkPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 3).fill(p.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(p.borderHairline, lineWidth: 0.75))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Weather conditions for today's rotation log")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - 1-Click Log Today's Ensemble

    private func logTodaysOutfitSection(palette p: AtelierPalette) -> some View {
        let itemsById = Dictionary(uniqueKeysWithValues: store.items.map { ($0.id, $0) })

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("TODAY'S ROTATION")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.2)
                    .foregroundStyle(p.inkSecondary)
                Spacer()
                Text(selectedWeather.displayLabel)
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(p.inkTertiary)
            }

            if !store.outfits.isEmpty {
                VStack(spacing: 6) {
                    ForEach(store.outfits.prefix(4), id: \.id) { outfit in
                        let resolvedPieces = outfit.layers.compactMap { itemsById[$0.itemId] }
                        let ownedPiecesCount = resolvedPieces.filter { $0.status == .owned }.count
                        let pendingPiecesCount = max(0, resolvedPieces.count - ownedPiecesCount)

                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(outfit.name)
                                    .font(AtelierTypography.cardTitle)
                                    .foregroundStyle(p.inkPrimary)
                                    .lineLimit(1)
                                Text(
                                    pendingPiecesCount > 0
                                        ? "\(ownedPiecesCount) ready · \(pendingPiecesCount) pending"
                                        : "\(outfit.layers.count) piece\(outfit.layers.count == 1 ? "" : "s") ready"
                                )
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(p.inkSecondary)
                            }
                            Spacer()
                            if ownedPiecesCount > 0 {
                                Button {
                                    store.logSavedOutfitWear(outfitId: outfit.id, weather: selectedWeather)
                                } label: {
                                    Text("WEAR TODAY")
                                        .font(AtelierTypography.architecturalEyebrow)
                                        .tracking(0.9)
                                        .foregroundStyle(p.accentGold)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(
                                            RoundedRectangle(cornerRadius: 3)
                                                .strokeBorder(p.accentGold.opacity(0.55), lineWidth: 0.75)
                                        )
                                }
                                .buttonStyle(.plain)
                            } else {
                                Text("PENDING")
                                    .font(AtelierTypography.architecturalEyebrow)
                                    .tracking(0.9)
                                    .foregroundStyle(p.inkTertiary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 3)
                                            .strokeBorder(p.borderHairline, lineWidth: 0.75)
                                    )
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 3).fill(p.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(p.borderHairline, lineWidth: 0.75))
                    }
                }
            }

            if !favoriteOwnedQuickWearItems.isEmpty {
                if !store.outfits.isEmpty {
                    Text("QUICK-WEAR OWNED PIECES")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.1)
                        .foregroundStyle(p.inkSecondary)
                        .padding(.top, 4)
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(favoriteOwnedQuickWearItems, id: \.id) { piece in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(OklchColorEngine.color(from: piece.material.oklchPrimary))
                                .frame(width: 8, height: 14)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(piece.name)
                                    .font(AtelierTypography.captionMedium)
                                    .foregroundStyle(p.inkPrimary)
                                    .lineLimit(1)
                                Text("\(piece.brand) · \(piece.wearCount) wears")
                                    .font(AtelierTypography.folioIndex)
                                    .foregroundStyle(p.inkSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                store.logWear(for: piece.id, weather: selectedWeather)
                            } label: {
                                Text("+1 WEAR")
                                    .font(AtelierTypography.architecturalEyebrow)
                                    .tracking(0.8)
                                    .foregroundStyle(p.accentGold)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 2.5)
                                            .strokeBorder(p.accentGold.opacity(0.5), lineWidth: 0.75)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 3).fill(p.surfaceInset))
                    }

                    if store.outfits.isEmpty {
                        Button {
                            store.wardrobeSubMode = .ensembles
                            activateMainAtelierWindow(targetSection: .closet)
                        } label: {
                            Text("Compose Ensemble in Wardrobe →")
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(p.accentGold)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                    }
                }
            } else if store.outfits.isEmpty {
                Text("Catalogue pieces or compose an ensemble in Wardrobe for 1-click rotation logging.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(p.inkSecondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 3).fill(p.surfaceInset))
            }
        }
    }

    // MARK: - Active Dispatches & Commissions

    private func inTransitTrackerSection(palette p: AtelierPalette) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("DISPATCHES & COMMISSIONS")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.2)
                    .foregroundStyle(p.inkSecondary)
                Spacer()
                Text(String(format: "%02d", activeDispatchItems.count))
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(activeDispatchItems.isEmpty ? p.inkTertiary : p.accentGold)
            }

            if activeDispatchItems.isEmpty {
                Text("All wardrobe dispatches settled.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(p.inkSecondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 3).fill(p.surfaceInset))
            } else {
                VStack(spacing: 6) {
                    ForEach(activeDispatchItems.prefix(4), id: \.id) { parcel in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(parcel.name)
                                    .font(AtelierTypography.captionMedium)
                                    .foregroundStyle(p.inkPrimary)
                                    .lineLimit(1)
                                Text(parcelSubtitle(parcel))
                                    .font(AtelierTypography.folioIndex)
                                    .foregroundStyle(p.inkSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()

                            if let trackURL = parcel.resolvedTrackingURL {
                                Button {
                                    NSWorkspace.shared.open(trackURL)
                                } label: {
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(p.accentGold)
                                        .padding(5)
                                        .background(RoundedRectangle(cornerRadius: 3).fill(p.surfaceElevated))
                                }
                                .buttonStyle(.plain)
                                .help("Open courier waybill")
                            }

                            Button {
                                store.markItemsDelivered([parcel.id])
                            } label: {
                                Text("RECEIVED")
                                    .font(AtelierTypography.architecturalEyebrow)
                                    .tracking(0.8)
                                    .foregroundStyle(p.statusVerdigris)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 4)
                                    .background(RoundedRectangle(cornerRadius: 2.5).fill(p.statusVerdigris.opacity(0.12)))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 3).fill(p.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(p.borderHairline, lineWidth: 0.75))
                    }
                }
            }
        }
    }

    // MARK: - Active Cedar-Rest & Care

    private func cedarRestAndConditioningSection(palette p: AtelierPalette) -> some View {
        let alerts = activeCedarAndConditioningItems
        let nowMs = AtelierStore.currentTimestampMs()

        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("CEDAR RECOVERY & CARE")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.2)
                    .foregroundStyle(p.inkSecondary)
                Spacer()
                Text(String(format: "%02d", alerts.count))
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(p.inkTertiary)
            }

            if alerts.isEmpty {
                Text("No active cedar-rest intervals or conditioning notes.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(p.inkSecondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 3).fill(p.surfaceInset))
            } else {
                VStack(spacing: 6) {
                    ForEach(alerts.prefix(4), id: \.id) { item in
                        let remainingHours: Int? = {
                            guard let until = item.care.cedarRestUntilMs, until > nowMs else { return nil }
                            return max(1, Int(ceil(Double(until - nowMs) / 3_600_000.0)))
                        }()

                        Button {
                            activateMainAtelierWindow(inspectItemId: item.id)
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.name)
                                        .font(AtelierTypography.captionMedium)
                                        .foregroundStyle(p.inkPrimary)
                                        .lineLimit(1)
                                    if item.care.needsConditioningAlert {
                                        Text(item.care.conditioningAlertMessage ?? "Conditioning due")
                                            .font(AtelierTypography.folioIndex)
                                            .foregroundStyle(p.accentGold)
                                            .lineLimit(1)
                                    } else if let hrs = remainingHours {
                                        Text("Cedar shoe-tree recovery · \(hrs)h remaining")
                                            .font(AtelierTypography.folioIndex)
                                            .foregroundStyle(p.statusVerdigris)
                                    }
                                }

                                Spacer()

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(p.inkTertiary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7.5)
                            .background(RoundedRectangle(cornerRadius: 3).fill(p.surfaceInset))
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(p.borderHairline, lineWidth: 0.75))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Footer Quick Triggers

    private func footerQuickActions(palette p: AtelierPalette) -> some View {
        HStack(spacing: 8) {
            Button {
                TearOffPanelController.shared.showSizingQuickCard(store: store)
            } label: {
                Text("Sizing Card")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(p.inkPrimary)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 3).fill(p.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(p.borderStrong, lineWidth: 0.75))
            }
            .buttonStyle(.plain)

            Button {
                activateMainAtelierWindow()
            } label: {
                Text("Open Atelier")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(p.canvas)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 3).fill(p.inkPrimary))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
    }

    private func parcelSubtitle(_ item: ItemRecord) -> String {
        if item.status == .commissioned {
            return "\(item.brand) · Commissioned"
        }
        let carrier = item.shipment.carrier.isEmpty ? "Dispatch" : item.shipment.carrier
        let track = item.shipment.tracking.isEmpty ? item.shipment.orderRef : item.shipment.tracking
        return track.isEmpty ? carrier : "\(carrier) · \(track)"
    }

    private func activateMainAtelierWindow(targetSection: AtelierSection? = nil, inspectItemId: String? = nil) {
        if let section = targetSection {
            store.activeSection = section
        }
        if let itemId = inspectItemId {
            store.activeSection = .closet
            store.openInspectionDrawer(for: itemId)
        }
        NSApp.activate()
        for window in NSApp.windows where !(window is NSPanel) {
            window.makeKeyAndOrderFront(nil)
        }
    }
}
