import SwiftUI
import AppKit
#if canImport(AtelierCore)
import AtelierCore
#endif

public struct RootAtelierSplitView: View {
    @ObservedObject public var store: AtelierStore
    @Environment(\.colorScheme) private var systemColorScheme
    @Namespace private var garmentMorphNamespace

    public init(store: AtelierStore) {
        self.store = store
    }

    private var resolvedPalette: AtelierPalette {
        AtelierPalette.resolve(for: systemColorScheme, mode: store.appearanceMode)
    }

    public var body: some View {
        let palette = resolvedPalette

        ZStack(alignment: .bottom) {
            AmbientGarmentBackdropView(harmonizedOklch: store.inspectedItem?.material.oklchPrimary)

            ContinuityCameraHostView { payload in
                store.handleGlobalContinuityPayload(payload)
            }
            .frame(width: 1, height: 1)
            .opacity(0.01)
            .allowsHitTesting(false)

            HStack(spacing: 0) {
                sidebarRail(palette: palette)
                    .frame(width: 244)

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(width: 1)
                    .ignoresSafeArea()

                ZStack(alignment: .trailing) {
                    VStack(spacing: 0) {
                        topWindowHeaderBar(palette: palette)

                        if let startupErr = store.startupErrorMessage {
                            vaultErrorBanner(message: startupErr, palette: palette)
                        }

                        workspaceBody(palette: palette)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    if let inspected = store.inspectedItem {
                        Color.black.opacity(palette.isDark ? 0.28 : 0.12)
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture {
                                store.closeInspectionDrawer()
                            }
                            .transition(.opacity)

                        GarmentInspectionDrawer(
                            store: store,
                            item: inspected,
                            morphNamespace: garmentMorphNamespace
                        )
                        .frame(width: 430)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                        .zIndex(10)
                    }
                }
            }

            if let toast = store.activeToast {
                undoToastOverlay(toast: toast, palette: palette)
                    .padding(.bottom, 22)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(25)
            }
        }
        .environment(\.atelierPalette, palette)
        .onAppear {
            TearOffPanelController.shared.installKeyboardMonitor(store: store)
        }
        .onChange(of: store.inspectedItemId) { _, _ in
            TearOffPanelController.shared.syncInspectedItemIfVisible(store: store)
        }
        .sheet(item: $store.activeEditorMode) { mode in
            GarmentEditorSheet(store: store, mode: mode)
                .environment(\.atelierPalette, palette)
        }
        .sheet(isPresented: $store.isVaultSheetPresented) {
            VaultManagementSheet(store: store)
                .environment(\.atelierPalette, palette)
        }
    }

    // MARK: - Translucent Full-Bleed Sidebar Rail

    private func sidebarRail(palette: AtelierPalette) -> some View {
        ZStack {
            VisualEffectVibrancyView(
                material: .sidebar,
                blendingMode: .behindWindow,
                state: .active
            )
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 18) {
                // Leave top clearance for native macOS traffic-light window controls
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(palette.inkPrimary)
                                .frame(width: 34, height: 34)
                            Image(systemName: "tshirt.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(palette.canvas)
                        }

                        VStack(alignment: .leading, spacing: 1) {
                            Text("Wardrobe Atelier")
                                .font(AtelierTypography.serif(size: 17, weight: .semibold))
                                .foregroundStyle(palette.inkPrimary)
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(palette.statusEmerald)
                                    .frame(width: 6, height: 6)
                                Text("Local Offline Vault")
                                    .font(AtelierTypography.microBadge)
                                    .foregroundStyle(palette.inkSecondary)
                            }
                        }
                    }
                }
                .padding(.top, 38)
                .padding(.horizontal, 16)

                // Primary Add Action
                Button {
                    store.activeEditorMode = .create(presetStatus: nil)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                        Text("Add New Piece")
                            .font(AtelierTypography.bodySemibold)
                        Spacer()
                        Text("⌘N")
                            .font(AtelierTypography.monoSmall)
                            .opacity(0.82)
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(palette.accentLeather)
                    )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14)

                // Primary Workspace Navigation
                VStack(alignment: .leading, spacing: 4) {
                    Text("ATELIER WORKSPACE")
                        .font(AtelierTypography.sectionEyebrow)
                        .tracking(0.8)
                        .foregroundStyle(palette.inkTertiary)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 2)

                    ForEach(AtelierSection.allCases) { section in
                        sidebarNavButton(section: section, palette: palette)
                    }
                }

                Spacer()

                // Bottom Vault & Appearance Controls
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        ForEach(AtelierAppearanceMode.allCases) { mode in
                            let isSelected = store.appearanceMode == mode
                            Button {
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    store.appearanceMode = mode
                                }
                            } label: {
                                Image(systemName: mode.sfSymbol)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(isSelected ? palette.surfaceElevated : Color.clear)
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(mode.displayName)
                        }
                    }
                    .padding(3)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(palette.surfaceInset.opacity(0.85))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(palette.borderHairline, lineWidth: 1)
                    )

                    Button {
                        store.isVaultSheetPresented = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "externaldrive.badge.checkmark")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(palette.accentLeather)
                            Text("Vault & Backups")
                                .font(AtelierTypography.bodyMedium)
                                .foregroundStyle(palette.inkPrimary)
                            Spacer()
                            Text("⌘I")
                                .font(AtelierTypography.monoSmall)
                                .foregroundStyle(palette.inkTertiary)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(palette.surfaceElevated.opacity(0.75))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(palette.borderHairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 16)
            }
        }
    }

    private func sidebarNavButton(section: AtelierSection, palette: AtelierPalette) -> some View {
        let isSelected = store.activeSection == section
        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                store.activeSection = section
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: section.sfSymbol)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? palette.accentLeather : palette.inkSecondary)
                    .frame(width: 18)

                Text(section.title)
                    .font(isSelected ? AtelierTypography.bodySemibold : AtelierTypography.bodyMedium)
                    .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                    .lineLimit(1)

                Spacer()

                if section == .shipments && store.inTransitItemsCount > 0 {
                    Text("\(store.inTransitItemsCount)")
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.accentLeather)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(palette.accentLeather.opacity(0.16))
                        )
                } else {
                    Text(section.shortcutHint)
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.inkTertiary.opacity(0.85))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? palette.surfaceElevated.opacity(palette.isDark ? 0.9 : 0.95) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isSelected ? palette.borderHairline : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
    }

    // MARK: - Top Header & KPI Strip

    private func topWindowHeaderBar(palette: AtelierPalette) -> some View {
        let financials = store.computeVerifiedFinancialSummary()
        let activeCarriers = Array(Set(
            store.items
                .filter { $0.status == .inTransit && !$0.shipment.carrier.isEmpty }
                .map(\.shipment.carrier)
        )).sorted()

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.activeSection.title)
                        .font(AtelierTypography.heroTitle)
                        .foregroundStyle(palette.inkPrimary)
                    Text("Personal Clothing, Heritage Footwear, Care & Provenance Ledger")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }

                Spacer()

                if store.isTimeScrubbing {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Time Scrubber: \(AtelierStore.formattedTodayLabel(from: store.scrubTimestampMs))")
                            .font(AtelierTypography.captionMedium)
                        Button("Live") {
                            store.setTimeScrubber(enabled: false)
                        }
                        .font(AtelierTypography.microBadge)
                        .buttonStyle(.plain)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(palette.accentLeather))
                        .foregroundStyle(Color.white)
                    }
                    .foregroundStyle(palette.accentLeather)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(palette.accentLeather.opacity(0.12))
                    )
                }

                HStack(spacing: 8) {
                    Button {
                        TearOffPanelController.shared.toggleSizingQuickCard(store: store)
                    } label: {
                        Label("Sizing Card", systemImage: "ruler")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(palette.surfaceElevated)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(palette.borderStrong, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Pop Out Always-On-Top Tailor's Sizing Quick-Card (⌘⇧S)")

                    Button {
                        store.triggerGlobalContinuityCamera()
                    } label: {
                        Label("iPhone Capture", systemImage: "iphone.rear.camera")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(palette.surfaceElevated)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(palette.borderStrong, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Capture Photo or Scan Receipt with iPhone Continuity Camera (⌘⇧C)")

                    Button {
                        store.isVaultSheetPresented = true
                    } label: {
                        Label("Vault & AI", systemImage: "cpu")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(palette.surfaceElevated)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(palette.borderStrong, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Local Vault, Backups & On-Device Intelligence (⌘I)")

                    Button {
                        store.activeEditorMode = .create(presetStatus: store.activeSection == .shipments ? .inTransit : nil)
                    } label: {
                        Label(store.activeSection == .shipments ? "Add Incoming" : "Add Piece", systemImage: "plus")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(palette.accentLeather)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            // 4-Column Editorial KPI Row (100% v1.0 Parity)
            HStack(spacing: 12) {
                kpiCard(
                    eyebrow: "TRACKED PIECES",
                    metric: "\(store.displayedItemsSource.count)",
                    subtitle: "\(store.ownedItemsCount) owned · \(store.inTransitItemsCount) incoming · \(store.watchlistItemsCount) watch",
                    icon: "square.3.layers.3d",
                    tint: palette.accentNavy,
                    palette: palette
                )

                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                        store.activeSection = .shipments
                    }
                } label: {
                    kpiCard(
                        eyebrow: "IN TRANSIT",
                        metric: "\(store.inTransitItemsCount)",
                        subtitle: store.inTransitItemsCount > 0
                            ? (activeCarriers.isEmpty ? "\(store.inTransitItemsCount) incoming parcel\(store.inTransitItemsCount == 1 ? "" : "s")" : activeCarriers.joined(separator: " · "))
                            : (store.items.isEmpty ? "No active shipments" : "All orders delivered"),
                        icon: "box.truck",
                        tint: palette.accentLeather,
                        metricColor: palette.accentLeather,
                        palette: palette
                    )
                }
                .buttonStyle(.plain)

                kpiCard(
                    eyebrow: "IN CLOSET",
                    metric: "\(store.ownedItemsCount)",
                    subtitle: "Ready to wear · \(store.totalLoggedWearsCount) wear\(store.totalLoggedWearsCount == 1 ? "" : "s")",
                    icon: "checkmark.seal",
                    tint: palette.statusEmerald,
                    palette: palette
                )

                kpiCard(
                    eyebrow: "VERIFIED SPEND",
                    metric: financials.formattedVerifiedSpend,
                    subtitle: financials.formattedRetailSavings.isEmpty
                        ? "Includes shipping & customs duties"
                        : "\(financials.formattedRetailSavings) saved off retail",
                    icon: "receipt",
                    tint: palette.inkPrimary,
                    isCompactMetric: financials.spendByCurrency.count > 1,
                    palette: palette
                )
            }
        }
        .padding(.top, 18)
        .padding(.horizontal, 24)
        .padding(.bottom, 14)
    }

    private func kpiCard(
        eyebrow: String,
        metric: String,
        subtitle: String,
        icon: String,
        tint: Color,
        metricColor: Color? = nil,
        isCompactMetric: Bool = false,
        palette: AtelierPalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(eyebrow)
                    .font(AtelierTypography.sectionEyebrow)
                    .tracking(0.6)
                    .foregroundStyle(palette.inkSecondary)
                Spacer()
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(tint.opacity(0.13))
                        .frame(width: 26, height: 26)
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(tint)
                }
            }

            Text(metric)
                .font(isCompactMetric ? AtelierTypography.serif(size: 19, weight: .bold).monospacedDigit() : AtelierTypography.kpiMetric)
                .foregroundStyle(metricColor ?? palette.inkPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(subtitle)
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)
                .lineLimit(1)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .atelierCard(cornerRadius: 13)
    }

    // MARK: - Workspace Router

    @ViewBuilder
    private func workspaceBody(palette: AtelierPalette) -> some View {
        switch store.activeSection {
        case .closet:
            ClosetWorkspaceView(store: store, morphNamespace: garmentMorphNamespace)
        case .shipments:
            ShipmentsLedgerView(store: store)
        case .analytics:
            AnalyticsDashboardView(store: store)
        case .lookbook:
            SpatialLookbookStudioView(store: store)
        case .sizing:
            AnatomicalSizingStudioView(store: store)
        }
    }

    private func vaultErrorBanner(message: String, palette: AtelierPalette) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(palette.dangerCrimson)
            Text("Local vault warning: \(message)")
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(palette.inkPrimary)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(palette.dangerCrimson.opacity(0.12))
        .padding(.horizontal, 24)
    }

    // MARK: - Floating Bottom Undo Toast

    private func undoToastOverlay(toast: AtelierToast, palette: AtelierPalette) -> some View {
        HStack(spacing: 12) {
            Text(toast.message)
                .font(AtelierTypography.bodyMedium)
                .foregroundStyle(Color.white)

            if let undoTitle = toast.undoTitle, let undoAction = toast.undoAction {
                Button {
                    undoAction()
                    store.dismissActiveToast()
                } label: {
                    Text(undoTitle)
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(palette.accentLeather)
                        )
                }
                .buttonStyle(.plain)
            }

            Button {
                store.dismissActiveToast()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.65))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            ZStack {
                VisualEffectVibrancyView(material: .hudWindow, blendingMode: .withinWindow)
                Color.black.opacity(0.72)
            }
            .clipShape(Capsule(style: .continuous))
        )
        .shadow(color: Color.black.opacity(0.28), radius: 14, x: 0, y: 6)
    }
}
