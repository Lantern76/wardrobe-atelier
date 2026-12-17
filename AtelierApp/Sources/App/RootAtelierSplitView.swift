import SwiftUI
import AppKit
import UniformTypeIdentifiers
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Root Full-Stage Spatial Shell + Top-Center Floating Liquid Glass Command Chrome

public struct RootAtelierSplitView: View {
    @ObservedObject public var store: AtelierStore
    @Environment(\.colorScheme) private var systemColorScheme
    @Namespace private var garmentMorphNamespace
    @Namespace private var commandChromeNamespace

    public init(store: AtelierStore) {
        self.store = store
    }

    private var resolvedPalette: AtelierPalette {
        AtelierPalette.resolve(for: systemColorScheme, mode: store.appearanceMode)
    }

    public var body: some View {
        let palette = resolvedPalette

        ZStack(alignment: .top) {
            AmbientGarmentBackdropView(
                paletteOklch: store.inspectedItem?.material.oklchPalette ?? [],
                intensity: store.inspectedItem == nil ? 0.42 : 0.78
            )

            ContinuityCameraHostView { payload in
                store.handleGlobalContinuityPayload(payload)
            }
            .frame(width: 1, height: 1)
            .opacity(0.01)
            .allowsHitTesting(false)

            // Primary Full-Bleed Studio Canvas
            VStack(spacing: 0) {
                if let startupErr = store.startupErrorMessage {
                    vaultErrorBanner(message: startupErr, palette: palette)
                        .padding(.top, 68)
                }

                workspaceBody(palette: palette)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Floating Top-Center Liquid Glass Command Chrome (Hidden when full-stage Spatial Dossier owns top bar)
            if store.inspectedItem == nil {
                floatingTopCommandBar(palette: palette)
                    .zIndex(15)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            // Full-Stage 3-Chapter Z-Axis Spatial Garment Dossier
            if let inspected = store.inspectedItem {
                GarmentInspectionDrawer(
                    store: store,
                    item: inspected,
                    morphNamespace: garmentMorphNamespace
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.canvas.ignoresSafeArea())
                .transition(
                    .asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.985)),
                        removal: .opacity
                    )
                )
                .zIndex(20)
            }

            // Unified ⌘K / ⌘F Wardrobe, House, Mill & Visual Search Spotlight Overlay
            if store.isUnifiedSearchPresented {
                Color.black.opacity(palette.isDark ? 0.46 : 0.18)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.18)) {
                            store.isUnifiedSearchPresented = false
                        }
                    }
                    .zIndex(28)

                AtelierUnifiedSearchOverlay(store: store)
                    .padding(.top, 74)
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                    .zIndex(30)
            }

            // Bottom Floating Undo Toast
            if let toast = store.activeToast {
                VStack {
                    Spacer()
                    undoToastOverlay(toast: toast, palette: palette)
                        .padding(.bottom, 22)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(40)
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

    // MARK: - Top-Center Floating Liquid Glass Command Chrome

    private func floatingTopCommandBar(palette: AtelierPalette) -> some View {
        HStack(alignment: .center, spacing: 12) {
            // Left Architectural Wordmark (clears native macOS window traffic lights)
            HStack(spacing: 8) {
                Rectangle()
                    .fill(palette.accentGold)
                    .frame(width: 2, height: 14)

                Text("WARDROBE ATELIER")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(2.0)
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)

                if store.isTimeScrubbing {
                    HStack(spacing: 5) {
                        Text(AtelierStore.formattedTodayLabel(from: store.scrubTimestampMs).uppercased())
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.accentGold)
                        Button("LIVE") {
                            store.setTimeScrubber(enabled: false)
                        }
                        .buttonStyle(.plain)
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.0)
                        .foregroundStyle(palette.canvas)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 2.5).fill(palette.accentGold))
                    }
                }
            }
            .padding(.leading, 78)

            Spacer(minLength: 8)

            // Center Floating Liquid Glass Studio Pill: Wardrobe · Journeys · Fit & Tailor · Archive
            AtelierLiquidGlassContainer(spacing: 10) {
                HStack(spacing: 4) {
                    ForEach(AtelierSection.commandPillSections) { section in
                        commandPillTabButton(section: section, palette: palette)
                    }

                    if store.activeSection == .lookbook {
                        Divider()
                            .frame(height: 14)
                            .overlay(palette.goldHairline)
                            .padding(.horizontal, 2)

                        Button {
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                                store.wardrobeSubMode = .ensembles
                                store.activeSection = .closet
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text("Cutting Table")
                                    .font(AtelierTypography.bodyMedium)
                                    .foregroundStyle(palette.inkPrimary)
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(palette.accentGold)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6.5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(palette.accentGold.opacity(palette.isDark ? 0.20 : 0.13))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .atelierFloatingGlassCapsule(goldRimOpacity: 0.44)
            }

            Spacer(minLength: 8)

            // Right Floating Utility & Catalogue Controls
            HStack(spacing: 7) {
                HStack(spacing: 2) {
                    // ⌘K Unified Search
                    Button {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.88)) {
                            store.isUnifiedSearchPresented.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11.5, weight: .medium))
                            Text("⌘K")
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(palette.inkTertiary)
                        }
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6.5)
                    }
                    .buttonStyle(.plain)
                    .help("Search Wardrobe, Houses, Mills & Visual Inspiration (⌘K)")

                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(width: 1, height: 14)

                    // Discreet Mode ($ Valuation Masking)
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            store.isDiscreetMode.toggle()
                        }
                    } label: {
                        Image(systemName: store.isDiscreetMode ? "eye.slash" : "eye")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(store.isDiscreetMode ? palette.accentGold : palette.inkSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6.5)
                    }
                    .buttonStyle(.plain)
                    .help(store.isDiscreetMode ? "Discreet Mode Active — Click to Reveal Valuations (⌘⇧D)" : "Enable Discreet Mode — Mask Prices & Valuations (⌘⇧D)")

                    // Appearance Cycler (Match macOS -> Honed Carrara -> Pietra Grey)
                    Menu {
                        ForEach(AtelierAppearanceMode.allCases) { mode in
                            Button {
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    store.appearanceMode = mode
                                }
                            } label: {
                                HStack {
                                    Label(mode.displayName, systemImage: mode.sfSymbol)
                                    if store.appearanceMode == mode {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        Image(systemName: store.appearanceMode.sfSymbol)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6.5)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Appearance: \(store.appearanceMode.displayName)")

                    // Vault & Settings (⌘I)
                    Button {
                        store.isVaultSheetPresented = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6.5)
                    }
                    .buttonStyle(.plain)
                    .help("Archive Vault, Backups & Sync (⌘I)")
                }
                .padding(.horizontal, 3)
                .atelierFloatingGlassCapsule(goldRimOpacity: 0.30)

                // Primary "+ Catalogue" Architectural Action
                Button {
                    let preset: GarmentStatus? = store.activeSection == .shipments ? .inTransit : nil
                    store.activeEditorMode = .create(presetStatus: preset)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(palette.accentGold)
                        Text(store.activeSection == .shipments ? "Dispatch" : "Catalogue")
                            .font(AtelierTypography.captionMedium)
                            .tracking(0.3)
                            .foregroundStyle(palette.inkPrimary)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .atelierFloatingGlassCapsule(goldRimOpacity: 0.62)
                }
                .buttonStyle(.plain)
                .help("Catalogue New Garment, Commission or Waybill (⌘N)")
            }
            .padding(.trailing, 20)
        }
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private func commandPillTabButton(section: AtelierSection, palette: AtelierPalette) -> some View {
        let isSelected = store.activeSection == section
        let dispatches = store.activeDispatchesCount

        return Button {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                store.activeSection = section
            }
        } label: {
            HStack(spacing: 6) {
                Text(section.pillTitle)
                    .font(isSelected ? AtelierTypography.bodyMedium : AtelierTypography.body)
                    .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)

                if section == .shipments && dispatches > 0 {
                    AtelierTransitBeaconView(count: dispatches, palette: palette)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6.5)
            .background {
                if isSelected {
                    Capsule(style: .continuous)
                        .fill(palette.isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.055))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(palette.accentGold.opacity(0.48), lineWidth: 0.75)
                        )
                        .matchedGeometryEffect(id: "activeCommandTab", in: commandChromeNamespace)
                }
            }
        }
        .buttonStyle(.plain)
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
                .padding(.top, 62)
        case .sizing:
            AnatomicalSizingStudioView(store: store)
        }
    }

    private func vaultErrorBanner(message: String, palette: AtelierPalette) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(palette.dangerCrimson)
            Text("Archive storage notice: \(message)")
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(palette.inkPrimary)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 3)
                .fill(palette.dangerCrimson.opacity(0.10))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.dangerCrimson.opacity(0.30), lineWidth: 0.75))
        )
        .padding(.horizontal, 24)
    }

    // MARK: - Floating Bottom Undo Toast

    private func undoToastOverlay(toast: AtelierToast, palette: AtelierPalette) -> some View {
        HStack(spacing: 12) {
            Rectangle()
                .fill(palette.accentGold)
                .frame(width: 2, height: 14)

            Text(toast.message)
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(palette.inkPrimary)

            if let undoTitle = toast.undoTitle, let undoAction = toast.undoAction {
                Button {
                    undoAction()
                    store.dismissActiveToast()
                } label: {
                    Text(undoTitle.uppercased())
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.0)
                        .foregroundStyle(palette.accentGold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(
                            RoundedRectangle(cornerRadius: 2.5)
                                .strokeBorder(palette.accentGold.opacity(0.55), lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)
            }

            Button {
                store.dismissActiveToast()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.inkTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .atelierFloatingGlassPlinth(cornerRadius: 4, isHighlighted: true)
    }
}

// MARK: - Event-Driven Rive / Vector Champagne Gold Transit Beacon (0 FPS When Settled)

private struct AtelierTransitBeaconView: View {
    let count: Int
    let palette: AtelierPalette
    @State private var pulseScale: CGFloat = 1.0
    @State private var pulseOpacity: Double = 0.0

    var body: some View {
        HStack(spacing: 4) {
            ZStack {
                Circle()
                    .stroke(palette.accentGold.opacity(pulseOpacity), lineWidth: 1.0)
                    .frame(width: 11, height: 11)
                    .scaleEffect(pulseScale)

                Circle()
                    .fill(palette.accentGold)
                    .frame(width: 5.5, height: 5.5)
            }

            Text(String(format: "%02d", count))
                .font(AtelierTypography.folioIndex)
                .foregroundStyle(palette.accentGold)
        }
        .onAppear {
            triggerSingleArrivalPulse()
        }
        .onChange(of: count) { _, _ in
            triggerSingleArrivalPulse()
        }
    }

    /// Fires a single event-driven pulse when active dispatches change, then settles to 0-fps idle.
    private func triggerSingleArrivalPulse() {
        pulseScale = 0.75
        pulseOpacity = 0.75
        withAnimation(.easeOut(duration: 1.1)) {
            pulseScale = 1.75
            pulseOpacity = 0.0
        }
    }
}

// MARK: - Unified ⌘K Search & Editorial Photo-Match Spotlight Modal

private struct AtelierUnifiedSearchOverlay: View {
    @ObservedObject var store: AtelierStore
    @Environment(\.atelierPalette) private var palette
    @FocusState private var isSearchFieldFocused: Bool

    @State private var queryText: String = ""
    @State private var isPhotoPickerPresented: Bool = false
    @State private var reverseMatchResult: ReverseEditorialMatchResult? = nil
    @State private var isMatchingPhoto: Bool = false

    private var matchingHouses: [MakerRecord] {
        let q = queryText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        return Array(store.makers.filter {
            $0.name.lowercased().contains(q)
                || $0.workshopCity.lowercased().contains(q)
                || $0.country.lowercased().contains(q)
        }.prefix(3))
    }

    private var matchingMills: [MaterialMillRecord] {
        let q = queryText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        return Array(store.materialMills.filter {
            $0.name.lowercased().contains(q)
                || $0.region.lowercased().contains(q)
                || $0.materialSpecialty.lowercased().contains(q)
        }.prefix(3))
    }

    private var matchedPieces: [ItemRecord] {
        store.unifiedSearchMatches(query: queryText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Search Input Bar
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(palette.accentGold)

                TextField("Search pieces, Northampton houses, cloth mills, lasts, or autumn textures…", text: $queryText)
                    .textFieldStyle(.plain)
                    .font(AtelierTypography.serif(size: 16, weight: .regular))
                    .foregroundStyle(palette.inkPrimary)
                    .focused($isSearchFieldFocused)
                    .onSubmit {
                        if let first = matchedPieces.first {
                            store.isUnifiedSearchPresented = false
                            store.openInspectionDrawer(for: first.id)
                        }
                    }

                if !queryText.isEmpty {
                    Button {
                        queryText = ""
                        store.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(palette.inkTertiary)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    isPhotoPickerPresented = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "photo")
                            .font(.system(size: 11, weight: .medium))
                        Text("Match Look Photo")
                            .font(AtelierTypography.captionMedium)
                    }
                    .foregroundStyle(palette.accentGold)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 3)
                            .strokeBorder(palette.goldHairline, lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            Rectangle()
                .fill(palette.goldHairline)
                .frame(height: 0.75)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Editorial Look Photo Match Banner (if user selected/dropped a look photo)
                    if let photoMatch = reverseMatchResult {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("EDITORIAL PHOTOGRAPH PAIRING")
                                    .font(AtelierTypography.architecturalEyebrow)
                                    .tracking(1.3)
                                    .foregroundStyle(palette.accentGold)
                                Spacer()
                                Button("Compose Ensemble →") {
                                    store.isUnifiedSearchPresented = false
                                    store.openEnsembleInSpatialLookbook(
                                        matchedItems: photoMatch.matchedItems,
                                        title: "Photograph Pairing"
                                    )
                                }
                                .buttonStyle(.plain)
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(palette.accentGold)
                            }

                            Text(photoMatch.harmonySummary)
                                .font(AtelierTypography.caption)
                                .foregroundStyle(palette.inkSecondary)

                            ForEach(photoMatch.matchedItems, id: \.id) { item in
                                searchItemRow(item)
                            }
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset.opacity(0.65)))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.goldHairline, lineWidth: 0.75))
                    }

                    // Matching Houses & Mills
                    if !matchingHouses.isEmpty || !matchingMills.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("HOUSES & MATERIAL MILLS")
                                .font(AtelierTypography.architecturalEyebrow)
                                .tracking(1.3)
                                .foregroundStyle(palette.inkTertiary)

                            ForEach(matchingHouses, id: \.id) { house in
                                Button {
                                    store.searchQuery = house.name
                                    store.activeSection = .closet
                                    store.isUnifiedSearchPresented = false
                                } label: {
                                    HStack {
                                        Text(house.name)
                                            .font(AtelierTypography.cardTitle)
                                            .foregroundStyle(palette.inkPrimary)
                                        Text("· \(house.workshopCity), \(house.country)")
                                            .font(AtelierTypography.caption)
                                            .foregroundStyle(palette.inkSecondary)
                                        Spacer()
                                        if let yr = house.foundedYear {
                                            Text("EST. \(yr)")
                                                .font(AtelierTypography.folioIndex)
                                                .foregroundStyle(palette.accentGold)
                                        }
                                    }
                                    .padding(.vertical, 5)
                                }
                                .buttonStyle(.plain)
                            }

                            ForEach(matchingMills, id: \.id) { mill in
                                Button {
                                    store.activeSection = .analytics
                                    store.isUnifiedSearchPresented = false
                                } label: {
                                    HStack {
                                        Text(mill.name)
                                            .font(AtelierTypography.cardTitle)
                                            .foregroundStyle(palette.inkPrimary)
                                        Text("· \(mill.region), \(mill.country)")
                                            .font(AtelierTypography.caption)
                                            .foregroundStyle(palette.inkSecondary)
                                        Spacer()
                                        Text("MILL")
                                            .font(AtelierTypography.folioIndex)
                                            .foregroundStyle(palette.accentGold)
                                    }
                                    .padding(.vertical, 5)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Matching Wardrobe Folios
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "RECENT WARDROBE FOLIOS" : "MATCHING FOLIOS")
                                .font(AtelierTypography.architecturalEyebrow)
                                .tracking(1.3)
                                .foregroundStyle(palette.inkTertiary)
                            Spacer()
                            if !queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Button("Filter Gallery by \"\(queryText)\"") {
                                    store.searchQuery = queryText
                                    store.isSemanticSearchMode = false
                                    store.activeSection = .closet
                                    store.wardrobeSubMode = .pieces
                                    store.isUnifiedSearchPresented = false
                                }
                                .buttonStyle(.plain)
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(palette.accentGold)
                            }
                        }

                        if matchedPieces.isEmpty {
                            Text("No wardrobe folios match \"\(queryText)\".")
                                .font(AtelierTypography.caption)
                                .foregroundStyle(palette.inkSecondary)
                                .padding(.vertical, 12)
                        } else {
                            ForEach(matchedPieces, id: \.id) { item in
                                searchItemRow(item)
                            }
                        }
                    }
                }
                .padding(18)
            }
            .frame(maxHeight: 420)
        }
        .frame(width: 640)
        .atelierFloatingGlassPlinth(cornerRadius: 4, isHighlighted: true)
        .overlay(AtelierGoldRegistrationCorners(length: 9, lineWidth: 1.0, inset: 4, opacity: 0.7))
        .onAppear {
            queryText = store.searchQuery
            isSearchFieldFocused = true
        }
        .onChange(of: queryText) { _, newValue in
            Task { @MainActor in
                await store.executeSemanticVibeSearch(query: newValue)
            }
        }
        .fileImporter(
            isPresented: $isPhotoPickerPresented,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                runEditorialPhotoLookup(url: url)
            }
        }
    }

    private func searchItemRow(_ item: ItemRecord) -> some View {
        Button {
            store.isUnifiedSearchPresented = false
            store.openInspectionDrawer(for: item.id)
        } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(OklchColorEngine.color(from: item.material.oklchPrimary))
                    .frame(width: 22, height: 28)
                    .overlay(
                        RoundedRectangle(cornerRadius: 2)
                            .strokeBorder(palette.borderHairline, lineWidth: 0.75)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.brand.uppercased())
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.1)
                        .foregroundStyle(palette.accentGold)
                    Text(item.name)
                        .font(AtelierTypography.cardTitle)
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                }

                Spacer()

                Text([item.material.colorName, item.sizeLabel].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(1)

                GarmentStatusBadge(status: item.status)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset.opacity(0.45)))
        }
        .buttonStyle(.plain)
    }

    private func runEditorialPhotoLookup(url: URL) {
        isMatchingPhoto = true
        Task { @MainActor in
            defer { isMatchingPhoto = false }
            let didScope = url.startAccessingSecurityScopedResource()
            defer { if didScope { url.stopAccessingSecurityScopedResource() } }

            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("look-match-\(UUID().uuidString).\(url.pathExtension.isEmpty ? "jpg" : url.pathExtension)")
            try? FileManager.default.copyItem(at: url, to: tempURL)
            defer { try? FileManager.default.removeItem(at: tempURL) }

            if let match = try? await SemanticIntelligenceEngine.reverseEditorialLookup(
                referenceImageURL: tempURL,
                allItems: store.items
            ) {
                withAnimation(.easeInOut(duration: 0.22)) {
                    reverseMatchResult = match
                }
            } else {
                store.presentToast("Could not analyze selected photograph")
            }
        }
    }
}
