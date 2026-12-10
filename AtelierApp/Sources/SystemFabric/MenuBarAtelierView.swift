import SwiftUI
import AppKit
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Native macOS MenuBarExtra Window (`MenuBarExtraStyle.window`)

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

    private var inTransitItems: [ItemRecord] {
        store.items.filter { $0.status == .inTransit }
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
            p.surfaceElevated.opacity(p.isDark ? 0.88 : 0.94)

            VStack(alignment: .leading, spacing: 0) {
                headerBar(palette: p)

                Divider().overlay(p.borderHairline)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        logTodaysOutfitSection(palette: p)
                        inTransitTrackerSection(palette: p)
                        cedarRestAndConditioningSection(palette: p)
                    }
                    .padding(14)
                }
                .frame(maxHeight: 410)

                Divider().overlay(p.borderHairline)

                footerQuickActions(palette: p)
            }
        }
        .frame(width: 364)
        .environment(\.atelierPalette, p)
    }

    // MARK: - Header

    private func headerBar(palette p: AtelierPalette) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(p.inkPrimary)
                    .frame(width: 28, height: 28)
                Image(systemName: "tshirt.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(p.canvas)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("Wardrobe Atelier")
                    .font(AtelierTypography.serif(size: 15.5, weight: .semibold))
                    .foregroundStyle(p.inkPrimary)
                Text("\(store.ownedItemsCount) owned · \(store.inTransitItemsCount) in transit · \(store.totalLoggedWearsCount) wears")
                    .font(AtelierTypography.microBadge)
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
                        .font(.system(size: 11, weight: .semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
                .foregroundStyle(p.accentNavy)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Capsule().fill(p.accentNavy.opacity(0.12)))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Weather exposure for 1-click wear logging")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - 1-Click Log Today's Outfit

    private func logTodaysOutfitSection(palette p: AtelierPalette) -> some View {
        let itemsById = Dictionary(uniqueKeysWithValues: store.items.map { ($0.id, $0) })

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("LOG TODAY'S OUTFIT")
                    .font(AtelierTypography.sectionEyebrow)
                    .tracking(0.6)
                    .foregroundStyle(p.inkSecondary)
                Spacer()
                Text(selectedWeather.displayLabel)
                    .font(AtelierTypography.monoSmall)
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
                                    .font(AtelierTypography.bodySemibold)
                                    .foregroundStyle(p.inkPrimary)
                                    .lineLimit(1)
                                Text(
                                    pendingPiecesCount > 0
                                        ? "\(ownedPiecesCount) ready · \(pendingPiecesCount) incoming/watch"
                                        : "\(outfit.layers.count) piece\(outfit.layers.count == 1 ? "" : "s") ready"
                                )
                                .font(AtelierTypography.microBadge)
                                .foregroundStyle(p.inkSecondary)
                            }
                            Spacer()
                            if ownedPiecesCount > 0 {
                                Button {
                                    store.logSavedOutfitWear(outfitId: outfit.id, weather: selectedWeather)
                                } label: {
                                    Label("+1 Wear", systemImage: "checkmark")
                                        .font(AtelierTypography.microBadge)
                                        .foregroundStyle(Color.white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(RoundedRectangle(cornerRadius: 7).fill(p.accentLeather))
                                }
                                .buttonStyle(.plain)
                            } else {
                                Text("In Transit")
                                    .font(AtelierTypography.microBadge)
                                    .foregroundStyle(p.inkTertiary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6)
                                            .strokeBorder(p.borderHairline, lineWidth: 1)
                                    )
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 9).fill(p.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(p.borderHairline, lineWidth: 1))
                    }
                }
            }

            if !favoriteOwnedQuickWearItems.isEmpty {
                if !store.outfits.isEmpty {
                    Text("QUICK-WEAR OWNED PIECES")
                        .font(AtelierTypography.sectionEyebrow)
                        .tracking(0.6)
                        .foregroundStyle(p.inkSecondary)
                        .padding(.top, 4)
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(favoriteOwnedQuickWearItems, id: \.id) { piece in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(OklchColorEngine.color(from: piece.material.oklchPrimary))
                                .frame(width: 9, height: 9)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(piece.name)
                                    .font(AtelierTypography.captionMedium)
                                    .foregroundStyle(p.inkPrimary)
                                    .lineLimit(1)
                                Text("\(piece.brand) · \(piece.wearCount) wears")
                                    .font(AtelierTypography.microBadge)
                                    .foregroundStyle(p.inkSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                store.logWear(for: piece.id, weather: selectedWeather)
                            } label: {
                                Text("+1 Wear")
                                    .font(AtelierTypography.microBadge)
                                    .foregroundStyle(p.canvas)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4.5)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(p.inkPrimary))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 9).fill(p.surfaceInset))
                    }

                    if store.outfits.isEmpty {
                        Button {
                            activateMainAtelierWindow(targetSection: .lookbook)
                        } label: {
                            Label("Compose Saved Ensemble in Lookbook Studio →", systemImage: "rectangle.3.group.bubble")
                                .font(AtelierTypography.microBadge)
                                .foregroundStyle(p.accentNavy)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                    }
                }
            } else if store.outfits.isEmpty {
                Text("Add pieces or compose an ensemble in Lookbook Studio for 1-click daily outfit logging.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(p.inkSecondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 9).fill(p.surfaceInset))
            }
        }
    }

    // MARK: - Live In-Transit Parcel Tracker

    private func inTransitTrackerSection(palette p: AtelierPalette) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("IN-TRANSIT PARCEL TRACKER")
                    .font(AtelierTypography.sectionEyebrow)
                    .tracking(0.6)
                    .foregroundStyle(p.inkSecondary)
                Spacer()
                Text("\(inTransitItems.count) active")
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(inTransitItems.isEmpty ? p.inkTertiary : p.accentLeather)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(p.accentLeather.opacity(inTransitItems.isEmpty ? 0.06 : 0.15)))
            }

            if inTransitItems.isEmpty {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(p.statusEmerald)
                    Text("All wardrobe shipments delivered")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(p.inkSecondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9).fill(p.surfaceInset))
            } else {
                VStack(spacing: 6) {
                    ForEach(inTransitItems.prefix(4), id: \.id) { parcel in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(parcel.name)
                                    .font(AtelierTypography.captionMedium)
                                    .foregroundStyle(p.inkPrimary)
                                    .lineLimit(1)
                                Text(parcelSubtitle(parcel))
                                    .font(AtelierTypography.monoSmall)
                                    .foregroundStyle(p.inkSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()

                            if let trackURL = parcel.resolvedTrackingURL {
                                Button {
                                    NSWorkspace.shared.open(trackURL)
                                } label: {
                                    Image(systemName: "arrow.up.right.square")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(p.accentNavy)
                                        .padding(5)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(p.surfaceElevated))
                                }
                                .buttonStyle(.plain)
                                .help("Open carrier tracking link")
                            }

                            Button {
                                store.markItemsDelivered([parcel.id])
                            } label: {
                                Text("Delivered")
                                    .font(AtelierTypography.microBadge)
                                    .foregroundStyle(p.statusEmerald)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4.5)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(p.statusEmerald.opacity(0.14)))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 9).fill(p.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(p.borderHairline, lineWidth: 1))
                    }
                }
            }
        }
    }

    // MARK: - Active Cedar-Rest Halos & Conditioning Alerts

    private func cedarRestAndConditioningSection(palette p: AtelierPalette) -> some View {
        let alerts = activeCedarAndConditioningItems
        let nowMs = AtelierStore.currentTimestampMs()

        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("CEDAR-REST HALOS & CARE ALERTS")
                    .font(AtelierTypography.sectionEyebrow)
                    .tracking(0.6)
                    .foregroundStyle(p.inkSecondary)
                Spacer()
                Text("\(alerts.count)")
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(p.inkTertiary)
            }

            if alerts.isEmpty {
                HStack(spacing: 7) {
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(p.statusEmerald)
                    Text("No active cedar-rest timers or conditioning alerts")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(p.inkSecondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9).fill(p.surfaceInset))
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
                                Image(systemName: item.care.needsConditioningAlert ? "drop.triangle.fill" : "timer")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(item.care.needsConditioningAlert ? p.accentLeather : p.statusEmerald)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.name)
                                        .font(AtelierTypography.captionMedium)
                                        .foregroundStyle(p.inkPrimary)
                                        .lineLimit(1)
                                    if item.care.needsConditioningAlert {
                                        Text(item.care.conditioningAlertMessage ?? "Leather conditioning recommended")
                                            .font(AtelierTypography.microBadge)
                                            .foregroundStyle(p.accentLeather)
                                            .lineLimit(1)
                                    } else if let hrs = remainingHours {
                                        Text("Cedar shoe-tree rest · \(hrs)h remaining")
                                            .font(AtelierTypography.microBadge)
                                            .foregroundStyle(p.statusEmerald)
                                    }
                                }

                                Spacer()

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(p.inkTertiary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7.5)
                            .background(RoundedRectangle(cornerRadius: 9).fill(p.surfaceInset))
                            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(p.borderHairline, lineWidth: 1))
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
                Label("Pop Out Sizing Card", systemImage: "ruler")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(p.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 8).fill(p.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(p.borderStrong, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                activateMainAtelierWindow()
            } label: {
                Label("Open Wardrobe Atelier", systemImage: "macwindow")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 8).fill(p.accentLeather))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
    }

    private func parcelSubtitle(_ item: ItemRecord) -> String {
        let carrier = item.shipment.carrier.isEmpty ? "Parcel" : item.shipment.carrier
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
