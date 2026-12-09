import SwiftUI
import AppKit
import UniformTypeIdentifiers
#if canImport(AtelierCore)
import AtelierCore
#endif

public struct ClosetWorkspaceView: View {
    @ObservedObject public var store: AtelierStore
    public let morphNamespace: Namespace.ID

    @Environment(\.atelierPalette) private var palette
    @FocusState private var isSearchFieldFocused: Bool
    @State private var quickPhotoTargetItemId: String? = nil
    @State private var isQuickPhotoImporterPresented: Bool = false
    @State private var semanticDebounceTask: Task<Void, Never>? = nil

    // Phase 3 Reverse Editorial Look Match State
    @State private var isReverseLookZoneVisible: Bool = false
    @State private var isReverseDropTargeted: Bool = false
    @State private var isAnalyzingReverseLook: Bool = false
    @State private var reverseReferencePreview: NSImage? = nil
    @State private var reverseMatchResult: ReverseEditorialMatchResult? = nil
    @State private var reverseMatchErrorMessage: String? = nil

    public init(store: AtelierStore, morphNamespace: Namespace.ID) {
        self.store = store
        self.morphNamespace = morphNamespace
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if store.items.isEmpty {
                    firstRunOnboardingCard
                } else {
                    filterAndSearchToolbar

                    if isReverseLookZoneVisible || reverseMatchResult != nil || isAnalyzingReverseLook {
                        reverseEditorialLookMatchCard
                    }

                    if store.isTimeScrubbing {
                        timeScrubberBar
                    }

                    resultsMetaBar

                    let filtered = store.filteredClosetItems
                    if filtered.isEmpty {
                        filteredEmptyStateCard
                    } else {
                        switch store.layoutMode {
                        case .editorialMasonry:
                            editorialWaterfallMasonry(items: filtered)
                        case .galleryGrid:
                            virtualizedGalleryGrid(items: filtered)
                        case .compactLedger:
                            compactLedgerTable(items: filtered)
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 36)
        }
        .onChange(of: store.searchFocusToken) { _, _ in
            isSearchFieldFocused = true
        }
        .onChange(of: store.isSemanticSearchMode) { _, enabled in
            semanticDebounceTask?.cancel()
            if enabled {
                let q = store.searchQuery
                semanticDebounceTask = Task { @MainActor in
                    await store.executeSemanticVibeSearch(query: q)
                }
            }
        }
        .onChange(of: store.searchQuery) { _, newQuery in
            guard store.isSemanticSearchMode else { return }
            semanticDebounceTask?.cancel()
            semanticDebounceTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 75_000_000)
                guard !Task.isCancelled else { return }
                await store.executeSemanticVibeSearch(query: newQuery)
            }
        }
        .fileImporter(
            isPresented: $isQuickPhotoImporterPresented,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result,
               let url = urls.first,
               let targetId = quickPhotoTargetItemId {
                store.attachPhoto(to: targetId, fileURL: url)
            }
            quickPhotoTargetItemId = nil
        }
    }

    // MARK: - First-Run Empty Wardrobe Onboarding (100% v1.0 Parity)

    private var firstRunOnboardingCard: some View {
        VStack(spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(palette.inkPrimary)
                    .frame(width: 56, height: 56)
                Image(systemName: "tshirt.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(palette.canvas)
            }

            VStack(spacing: 6) {
                Text("Welcome to Wardrobe Atelier")
                    .font(AtelierTypography.editorialTitle)
                    .foregroundStyle(palette.inkPrimary)

                Text("Your wardrobe ledger and content-addressed BLAKE3 garment photographs stay 100% private on your Mac. Begin by cataloguing your first piece, restoring a backup, or exploring the sample closet.")
                    .font(AtelierTypography.body)
                    .foregroundStyle(palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 560)
            }

            HStack(spacing: 12) {
                Button {
                    store.activeEditorMode = .create(presetStatus: nil)
                } label: {
                    Label("Add First Piece", systemImage: "plus")
                        .font(AtelierTypography.bodySemibold)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(palette.accentLeather)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    store.isVaultSheetPresented = true
                } label: {
                    Label("Import Backup / HTML / CSV", systemImage: "folder")
                        .font(AtelierTypography.bodySemibold)
                        .foregroundStyle(palette.canvas)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(palette.inkPrimary)
                        )
                }
                .buttonStyle(.plain)
                .help("Import a .atelier archive, standalone Wardrobe Atelier .html dashboard (preserving embedded photos), .json backup, or .csv spreadsheet.")

                Button {
                    store.loadSampleDemoCloset()
                } label: {
                    Label("Load Sample Demo Closet", systemImage: "sparkles")
                        .font(AtelierTypography.bodyMedium)
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(palette.surfaceElevated)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(palette.borderStrong, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 44)
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity)
        .atelierCard(cornerRadius: 16)
    }

    // MARK: - Search, Filter & Layout Mode Toolbar

    private var filterAndSearchToolbar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                // Instant Lexical / 768-D Semantic Vibe Search Bar (⌘F)
                HStack(spacing: 8) {
                    Image(systemName: store.isSemanticSearchMode ? "sparkles" : "magnifyingglass")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(store.isSemanticSearchMode ? palette.accentNavy : palette.inkTertiary)

                    TextField(
                        store.isSemanticSearchMode
                            ? "Vibe Search: e.g. 'rainy autumn layering', 'navy tailored blazer'… (⌘F)"
                            : "Search item, maker, color, textile, size, or order #… (⌘F)",
                        text: $store.searchQuery
                    )
                    .textFieldStyle(.plain)
                    .font(AtelierTypography.body)
                    .foregroundStyle(palette.inkPrimary)
                    .focused($isSearchFieldFocused)
                    .onSubmit {
                        if store.isSemanticSearchMode {
                            semanticDebounceTask?.cancel()
                            Task { @MainActor in
                                await store.executeSemanticVibeSearch(query: store.searchQuery)
                            }
                        }
                    }

                    if store.isSemanticSearchMode {
                        if store.isIndexingEmbeddings {
                            Text("768-D indexing…")
                                .font(AtelierTypography.monoSmall)
                                .foregroundStyle(palette.accentNavy)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(palette.accentNavy.opacity(0.12)))
                        } else if let latency = store.semanticSearchLatencyMs,
                                  !store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            let isSub20 = latency < 20.0
                            Text(String(format: "%.1f ms · 768-D", latency))
                                .font(AtelierTypography.monoSmall)
                                .foregroundStyle(isSub20 ? palette.statusEmerald : palette.accentNavy)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule().fill((isSub20 ? palette.statusEmerald : palette.accentNavy).opacity(0.14))
                                )
                                .help("LanceDB 768-D multimodal cosine similarity query latency")
                        }
                    }

                    if !store.searchQuery.isEmpty {
                        Button {
                            store.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(palette.inkTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(palette.surfaceInset)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            store.isSemanticSearchMode
                                ? palette.accentNavy
                                : (isSearchFieldFocused ? palette.accentNavy : palette.borderHairline),
                            lineWidth: store.isSemanticSearchMode ? 1.25 : 1
                        )
                )

                // Semantic Vibe Search Toggle Pill
                Button {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                        store.isSemanticSearchMode.toggle()
                    }
                    AtelierHaptics.drawerTransition()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("Vibe Search")
                            .font(AtelierTypography.captionMedium)
                    }
                    .foregroundStyle(store.isSemanticSearchMode ? Color.white : palette.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(store.isSemanticSearchMode ? palette.accentNavy : palette.surfaceInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(store.isSemanticSearchMode ? palette.accentNavy : palette.borderHairline, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help("Toggle 768-D Multimodal Semantic Vibe Search (e.g. 'rainy autumn layering')")

                // Reverse Editorial Look Match Button & Drop Target
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        if !isReverseLookZoneVisible {
                            isReverseLookZoneVisible = true
                        } else if reverseMatchResult == nil {
                            pickEditorialReferenceImage()
                        } else {
                            isReverseLookZoneVisible.toggle()
                        }
                    }
                    AtelierHaptics.drawerTransition()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("Reverse Look Match…")
                            .font(AtelierTypography.captionMedium)
                    }
                    .foregroundStyle(isReverseLookZoneVisible ? Color.white : palette.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isReverseLookZoneVisible ? palette.accentLeather : palette.surfaceInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(isReverseLookZoneVisible ? palette.accentLeather : palette.borderHairline, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .onDrop(of: [.fileURL, .image], isTargeted: $isReverseDropTargeted) { providers in
                    isReverseLookZoneVisible = true
                    return handleDroppedEditorialProviders(providers)
                }
                .help("Drop or choose an editorial magazine look photo to match owned closet pieces & detect gaps")

                // Status Filter Picker
                Menu {
                    Button("All Statuses") { store.selectedStatus = nil }
                    Divider()
                    ForEach(GarmentStatus.allOrder, id: \.self) { status in
                        Button(status.displayLabel) { store.selectedStatus = status }
                    }
                } label: {
                    toolbarMenuLabel(
                        text: store.selectedStatus?.displayLabel ?? "All Statuses",
                        isActive: store.selectedStatus != nil
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                // Season Filter Picker
                Menu {
                    Button("All Seasons") { store.selectedSeason = nil }
                    Divider()
                    ForEach(SeasonTag.allOrder, id: \.self) { season in
                        Button(season.displayLabel) { store.selectedSeason = season }
                    }
                } label: {
                    toolbarMenuLabel(
                        text: store.selectedSeason?.displayLabel ?? "All Seasons",
                        isActive: store.selectedSeason != nil
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                // Sort Picker
                Menu {
                    ForEach(ClosetSortOption.allCases) { option in
                        Button {
                            store.sortOption = option
                        } label: {
                            HStack {
                                Text(option.label)
                                if store.sortOption == option {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    toolbarMenuLabel(text: store.sortOption.label, isActive: false)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                // Favorites Pill
                Button {
                    store.favoritesOnly.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: store.favoritesOnly ? "heart.fill" : "heart")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Favorites")
                            .font(AtelierTypography.captionMedium)
                    }
                    .foregroundStyle(store.favoritesOnly ? Color.white : palette.inkSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(store.favoritesOnly ? palette.accentLeather : palette.surfaceInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(store.favoritesOnly ? palette.accentLeather : palette.borderHairline, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                // Time Scrubber Toggle
                Button {
                    store.setTimeScrubber(enabled: !store.isTimeScrubbing)
                    AtelierHaptics.drawerTransition()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Scrub")
                            .font(AtelierTypography.captionMedium)
                    }
                    .foregroundStyle(store.isTimeScrubbing ? Color.white : palette.inkSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(store.isTimeScrubbing ? palette.accentNavy : palette.surfaceInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(store.isTimeScrubbing ? palette.accentNavy : palette.borderHairline, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help("Replay historical closet state via event-sourced Time Scrubber")

                // Layout Switcher (Editorial Masonry / Grid / Compact Ledger)
                HStack(spacing: 2) {
                    ForEach(ClosetLayoutMode.allCases) { mode in
                        let active = store.layoutMode == mode
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                store.layoutMode = mode
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: mode.sfSymbol)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(mode.label)
                                    .font(AtelierTypography.microBadge)
                            }
                            .foregroundStyle(active ? palette.canvas : palette.inkSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(active ? palette.inkPrimary : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(palette.surfaceInset)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(palette.borderHairline, lineWidth: 1)
                )
            }

            // Dynamic Category Filter Pills + Optional Vibe Query Prompt Chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    categoryFilterPill(category: nil, count: store.displayedItemsSource.count)

                    ForEach(presentCategoriesWithCounts, id: \.0) { category, count in
                        categoryFilterPill(category: category, count: count)
                    }

                    if store.isSemanticSearchMode {
                        Divider()
                            .frame(height: 16)
                            .padding(.horizontal, 4)

                        ForEach(
                            [
                                "rainy autumn layering",
                                "navy tailored blazer",
                                "country pebble grain boot",
                                "summer linen shirting"
                            ],
                            id: \.self
                        ) { sampleVibe in
                            Button {
                                store.searchQuery = sampleVibe
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 9.5))
                                    Text(sampleVibe)
                                        .font(AtelierTypography.microBadge)
                                }
                                .foregroundStyle(palette.accentNavy)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(palette.accentNavy.opacity(0.10)))
                                .overlay(Capsule().strokeBorder(palette.accentNavy.opacity(0.25), lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(14)
        .atelierCard(cornerRadius: 14)
    }

    // MARK: - Phase 3: Reverse Editorial Look Match Drop Zone & Ensemble Handoff

    private var reverseEditorialLookMatchCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 7) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.accentLeather)
                    Text("REVERSE EDITORIAL LOOK MATCH (4-ZONE OKLAB)")
                        .font(AtelierTypography.sectionEyebrow)
                        .tracking(0.6)
                        .foregroundStyle(palette.accentLeather)
                }

                if let result = reverseMatchResult {
                    let isSub20 = result.queryLatencyMs < 20.0
                    Text(String(format: "%.1f ms lookup", result.queryLatencyMs))
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(isSub20 ? palette.statusEmerald : palette.accentNavy)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill((isSub20 ? palette.statusEmerald : palette.accentNavy).opacity(0.14)))
                }

                Spacer()

                Button {
                    pickEditorialReferenceImage()
                } label: {
                    Label(reverseMatchResult == nil ? "Choose Editorial Photo…" : "Try Another Look…", systemImage: "photo.on.rectangle.angled")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.accentNavy)
                }
                .buttonStyle(.plain)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isReverseLookZoneVisible = false
                        reverseMatchResult = nil
                        reverseReferencePreview = nil
                        reverseMatchErrorMessage = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(palette.inkSecondary)
                        .padding(5)
                        .background(Circle().fill(palette.surfaceInset))
                }
                .buttonStyle(.plain)
            }

            if isAnalyzingReverseLook {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Segmenting upper, shirting, trouser, and footwear OKLab chromatic zones…")
                        .font(AtelierTypography.bodyMedium)
                        .foregroundStyle(palette.inkSecondary)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 11).fill(palette.surfaceInset))
            } else if let result = reverseMatchResult {
                HStack(alignment: .top, spacing: 16) {
                    if let preview = reverseReferencePreview {
                        Image(nsImage: preview)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 118, height: 158)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(palette.borderStrong, lineWidth: 1)
                            )
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(result.harmonySummary)
                            .font(AtelierTypography.body)
                            .foregroundStyle(palette.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)

                        if !result.matchedItems.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("MATCHED OWNED PIECES (\(result.matchedItems.count))")
                                    .font(AtelierTypography.sectionEyebrow)
                                    .foregroundStyle(palette.inkSecondary)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(result.matchedItems, id: \.id) { piece in
                                            Button {
                                                store.openInspectionDrawer(for: piece.id)
                                            } label: {
                                                HStack(spacing: 7) {
                                                    Circle()
                                                        .fill(OklchColorEngine.color(from: piece.material.oklchPrimary))
                                                        .frame(width: 11, height: 11)
                                                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.8))

                                                    VStack(alignment: .leading, spacing: 1) {
                                                        Text(piece.name)
                                                            .font(AtelierTypography.captionMedium)
                                                            .foregroundStyle(palette.inkPrimary)
                                                            .lineLimit(1)
                                                        Text("\(piece.brand) · \(piece.category.displayLabel)")
                                                            .font(AtelierTypography.microBadge)
                                                            .foregroundStyle(palette.inkSecondary)
                                                            .lineLimit(1)
                                                    }
                                                }
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 7)
                                                .background(RoundedRectangle(cornerRadius: 9).fill(palette.surfaceInset))
                                                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.borderStrong, lineWidth: 1))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }

                        if !result.missingCategoryGaps.isEmpty {
                            HStack(spacing: 6) {
                                Text("Wardrobe Gaps:")
                                    .font(AtelierTypography.microBadge)
                                    .foregroundStyle(palette.inkSecondary)

                                ForEach(result.missingCategoryGaps, id: \.self) { gapCat in
                                    HStack(spacing: 4) {
                                        Image(systemName: gapCat.sfSymbol)
                                            .font(.system(size: 10))
                                        Text(gapCat.displayLabel)
                                            .font(AtelierTypography.microBadge)
                                    }
                                    .foregroundStyle(palette.accentLeather)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .background(Capsule().fill(palette.accentLeather.opacity(0.14)))
                                }
                            }
                        }

                        HStack(spacing: 10) {
                            Button {
                                store.openEnsembleInSpatialLookbook(
                                    matchedItems: result.matchedItems,
                                    title: "Reverse Editorial Match"
                                )
                            } label: {
                                Label("Open Ensemble in Spatial Lookbook", systemImage: "rectangle.3.group.bubble")
                                    .font(AtelierTypography.bodySemibold)
                                    .foregroundStyle(Color.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(palette.accentLeather)
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(result.matchedItems.isEmpty)
                            .opacity(result.matchedItems.isEmpty ? 0.45 : 1.0)

                            if !result.missingCategoryGaps.isEmpty {
                                Button {
                                    store.activeEditorMode = .create(presetStatus: .watchlist)
                                } label: {
                                    Label("Add Gap to Watchlist…", systemImage: "bookmark.fill")
                                        .font(AtelierTypography.captionMedium)
                                        .foregroundStyle(palette.inkPrimary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(RoundedRectangle(cornerRadius: 9).fill(palette.surfaceInset))
                                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.borderStrong, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            } else {
                // Interactive Drag-and-Drop Zone
                Button {
                    pickEditorialReferenceImage()
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.badge.magnifyingglass")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(isReverseDropTargeted ? palette.accentLeather : palette.inkSecondary)

                        Text("Drop an editorial magazine or lookbook photograph here, or click to browse")
                            .font(AtelierTypography.bodySemibold)
                            .foregroundStyle(palette.inkPrimary)

                        Text("Matches Upper, Shirting/Knit, Trouser, and Footwear zones against your local closet in < 20ms and highlights missing category gaps.")
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.vertical, 22)
                    .padding(.horizontal, 18)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(isReverseDropTargeted ? palette.accentLeather.opacity(0.10) : palette.surfaceInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(
                                isReverseDropTargeted ? palette.accentLeather : palette.borderStrong,
                                style: StrokeStyle(lineWidth: isReverseDropTargeted ? 1.5 : 1, dash: [6, 4])
                            )
                    )
                }
                .buttonStyle(.plain)
            }

            if let err = reverseMatchErrorMessage {
                Text(err)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.dangerCrimson)
            }
        }
        .padding(14)
        .atelierCard(cornerRadius: 14, isHighlighted: true)
        .onDrop(of: [.fileURL, .image], isTargeted: $isReverseDropTargeted) { providers in
            handleDroppedEditorialProviders(providers)
        }
    }

    private func pickEditorialReferenceImage() {
        let panel = NSOpenPanel()
        panel.title = "Select Editorial Magazine or Lookbook Reference Photograph"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let selectedURL = panel.url {
            runReverseLookMatch(from: selectedURL)
        }
    }

    private func handleDroppedEditorialProviders(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }

        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                guard let data,
                      let fileURL = URL(dataRepresentation: data, relativeTo: nil) else {
                    return
                }
                Task { @MainActor in
                    self.runReverseLookMatch(from: fileURL)
                }
            }
            return true
        }

        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data, !data.isEmpty else { return }
                let tmpURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("atelier-editorial-drop-\(UUID().uuidString).png")
                do {
                    try data.write(to: tmpURL, options: .atomic)
                    Task { @MainActor in
                        self.runReverseLookMatch(from: tmpURL, deleteWhenFinished: true)
                    }
                } catch {
                    return
                }
            }
            return true
        }

        return false
    }

    private func runReverseLookMatch(from sourceURL: URL, deleteWhenFinished: Bool = false) {
        isReverseLookZoneVisible = true
        isAnalyzingReverseLook = true
        reverseMatchErrorMessage = nil

        let itemsSnapshot = store.items
        Task { @MainActor in
            let didScope = sourceURL.startAccessingSecurityScopedResource()
            let stagedURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("atelier-editorial-staged-\(UUID().uuidString).\(sourceURL.pathExtension.isEmpty ? "png" : sourceURL.pathExtension)")
            do {
                try FileManager.default.copyItem(at: sourceURL, to: stagedURL)
            } catch {
                if didScope { sourceURL.stopAccessingSecurityScopedResource() }
                isAnalyzingReverseLook = false
                reverseMatchErrorMessage = "Unable to read reference image: \(error.localizedDescription)"
                return
            }
            if didScope { sourceURL.stopAccessingSecurityScopedResource() }
            if deleteWhenFinished {
                try? FileManager.default.removeItem(at: sourceURL)
            }
            defer {
                try? FileManager.default.removeItem(at: stagedURL)
            }

            self.reverseReferencePreview = NSImage(contentsOf: stagedURL)

            do {
                let match = try await SemanticIntelligenceEngine.reverseEditorialLookup(
                    referenceImageURL: stagedURL,
                    allItems: itemsSnapshot
                )
                self.reverseMatchResult = match
                self.isAnalyzingReverseLook = false
                AtelierHaptics.careTaskCompleted()
            } catch {
                self.isAnalyzingReverseLook = false
                self.reverseMatchErrorMessage = error.localizedDescription
            }
        }
    }

    private var presentCategoriesWithCounts: [(GarmentCategory, Int)] {
        var counts: [GarmentCategory: Int] = [:]
        for item in store.displayedItemsSource {
            counts[item.category, default: 0] += 1
        }
        return GarmentCategory.allOrder.compactMap { cat in
            guard let c = counts[cat], c > 0 else { return nil }
            return (cat, c)
        }
    }

    private func categoryFilterPill(category: GarmentCategory?, count: Int) -> some View {
        let isActive = store.selectedCategory == category
        let label = category?.displayLabel ?? "All"
        return Button {
            store.selectedCategory = category
        } label: {
            HStack(spacing: 5) {
                if let cat = category {
                    Image(systemName: cat.sfSymbol)
                        .font(.system(size: 10.5, weight: .medium))
                }
                Text(label)
                    .font(AtelierTypography.captionMedium)
                Text("(\(count))")
                    .font(AtelierTypography.monoSmall)
                    .opacity(0.75)
            }
            .foregroundStyle(isActive ? Color.white : palette.inkSecondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .background(
                Capsule(style: .continuous)
                    .fill(isActive ? palette.accentNavy : palette.surfaceInset)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(isActive ? palette.accentNavy : palette.borderHairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func toolbarMenuLabel(text: String, isActive: Bool) -> some View {
        HStack(spacing: 5) {
            Text(text)
                .font(AtelierTypography.captionMedium)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .bold))
        }
        .foregroundStyle(isActive ? palette.accentNavy : palette.inkPrimary)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(palette.surfaceInset)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isActive ? palette.accentNavy.opacity(0.6) : palette.borderHairline, lineWidth: 1)
        )
    }

    // MARK: - Interactive Event-Sourced Closet Time Scrubber

    private var timeScrubberBar: some View {
        let minMs = Double(store.earliestTimelineTimestampMs)
        let maxMs = Double(max(store.earliestTimelineTimestampMs + 86_400_000, AtelierStore.currentTimestampMs()))
        let binding = Binding<Double>(
            get: { min(max(Double(store.scrubTimestampMs), minMs), maxMs) },
            set: { newVal in
                store.setTimeScrubber(enabled: true, timestampMs: Int64(newVal))
            }
        )

        return HStack(spacing: 14) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.accentNavy)

            VStack(alignment: .leading, spacing: 2) {
                Text("CLOSET TIME SCRUBBER")
                    .font(AtelierTypography.sectionEyebrow)
                    .foregroundStyle(palette.accentNavy)
                Text("As of \(AtelierStore.formattedTodayLabel(from: store.scrubTimestampMs))")
                    .font(AtelierTypography.ledgerNumber)
                    .foregroundStyle(palette.inkPrimary)
            }
            .frame(width: 195, alignment: .leading)

            Slider(value: binding, in: minMs...maxMs)
                .tint(palette.accentNavy)

            Button {
                store.setTimeScrubber(enabled: false)
            } label: {
                Text("Return to Present")
                    .font(AtelierTypography.microBadge)
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(palette.surfaceInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(palette.borderStrong, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .atelierCard(cornerRadius: 12, isHighlighted: true)
    }

    // MARK: - Results Count Bar

    private var resultsMetaBar: some View {
        HStack(spacing: 10) {
            Text("Showing \(store.filteredClosetItems.count) of \(store.displayedItemsSource.count) pieces")
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)

            if store.isSemanticSearchMode,
               !store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10))
                    Text("Ranked by 768-D SigLIP-2 + OKLab Vector Similarity")
                        .font(AtelierTypography.microBadge)
                    if let ms = store.semanticSearchLatencyMs {
                        Text(String(format: "(%.1f ms)", ms))
                            .font(AtelierTypography.monoSmall)
                    }
                }
                .foregroundStyle(palette.accentNavy)
            }

            Spacer()

            if store.hasActiveFilters {
                Button("Clear filters") {
                    store.resetFilters()
                }
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(palette.accentLeather)
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 2)
    }

    // MARK: - 1. Virtualized Multi-Column Editorial Waterfall Masonry

    private func editorialWaterfallMasonry(items: [ItemRecord]) -> some View {
        let columnCount = 3
        let columns: [[ItemRecord]] = (0..<columnCount).map { colIndex in
            items.enumerated().compactMap { idx, item in
                idx % columnCount == colIndex ? item : nil
            }
        }

        return HStack(alignment: .top, spacing: 16) {
            ForEach(0..<columnCount, id: \.self) { colIndex in
                LazyVStack(spacing: 16) {
                    ForEach(columns[colIndex], id: \.id) { item in
                        GarmentCardView(
                            store: store,
                            item: item,
                            morphNamespace: morphNamespace,
                            isEditorialVariableAspect: true,
                            onRequestQuickPhoto: { id in
                                quickPhotoTargetItemId = id
                                isQuickPhotoImporterPresented = true
                            }
                        )
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - 2. Virtualized 120Hz Gallery Grid

    private func virtualizedGalleryGrid(items: [ItemRecord]) -> some View {
        let columns = [
            GridItem(.adaptive(minimum: 278, maximum: 380), spacing: 16, alignment: .top)
        ]
        return LazyVGrid(columns: columns, spacing: 16) {
            ForEach(items, id: \.id) { item in
                GarmentCardView(
                    store: store,
                    item: item,
                    morphNamespace: morphNamespace,
                    isEditorialVariableAspect: false,
                    onRequestQuickPhoto: { id in
                        quickPhotoTargetItemId = id
                        isQuickPhotoImporterPresented = true
                    }
                )
            }
        }
    }

    // MARK: - 3. Virtualized Compact Ledger Table

    private func compactLedgerTable(items: [ItemRecord]) -> some View {
        VStack(spacing: 0) {
            // Table Header
            HStack(spacing: 12) {
                Text("PIECE & MAKER")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("CATEGORY")
                    .frame(width: 96, alignment: .leading)
                Text("SIZE")
                    .frame(width: 82, alignment: .leading)
                Text("SEASON")
                    .frame(width: 112, alignment: .leading)
                Text("STATUS")
                    .frame(width: 92, alignment: .leading)
                Text("LANDED")
                    .frame(width: 94, alignment: .trailing)
                Text("CPW")
                    .frame(width: 86, alignment: .trailing)
                Text("WEARS")
                    .frame(width: 92, alignment: .center)
                Text("ACTIONS")
                    .frame(width: 86, alignment: .trailing)
            }
            .font(AtelierTypography.sectionEyebrow)
            .foregroundStyle(palette.inkSecondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(palette.surfaceInset)

            Divider().overlay(palette.borderHairline)

            LazyVStack(spacing: 0) {
                ForEach(items, id: \.id) { item in
                    ledgerRow(item: item)
                    Divider().overlay(palette.borderHairline.opacity(0.6))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .atelierCard(cornerRadius: 14)
    }

    private func ledgerRow(item: ItemRecord) -> some View {
        let swatchColor = OklchColorEngine.color(from: item.material.oklchPrimary)

        return HStack(spacing: 12) {
            Button {
                store.openInspectionDrawer(for: item.id)
            } label: {
                HStack(spacing: 10) {
                    Circle()
                        .fill(swatchColor)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.75))

                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.name)
                            .font(AtelierTypography.bodySemibold)
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)
                        Text("\(item.brand) · \(item.material.colorName)")
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            Text(item.category.displayLabel)
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)
                .frame(width: 96, alignment: .leading)

            Text(item.sizeLabel.isEmpty ? "—" : item.sizeLabel)
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(palette.inkPrimary)
                .lineLimit(1)
                .frame(width: 82, alignment: .leading)

            Text(item.season.displayLabel)
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)
                .lineLimit(1)
                .frame(width: 112, alignment: .leading)

            GarmentStatusBadge(status: item.status)
                .frame(width: 92, alignment: .leading)

            Text(item.financials.currency.formatMinor(item.effectiveLandedMinor ?? item.financials.priceMinor))
                .font(AtelierTypography.ledgerNumber)
                .foregroundStyle(palette.inkPrimary)
                .frame(width: 94, alignment: .trailing)

            Text(item.costPerWearMinor.map { item.financials.currency.formatMinor($0) } ?? "—")
                .font(AtelierTypography.ledgerNumber)
                .foregroundStyle(palette.accentNavy)
                .frame(width: 86, alignment: .trailing)

            HStack(spacing: 6) {
                Button {
                    store.decrementWear(for: item.id)
                } label: {
                    Text("−")
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 5).fill(palette.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(palette.borderStrong, lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .disabled(item.wearCount == 0)
                .opacity(item.wearCount == 0 ? 0.35 : 1.0)

                Text("\(item.wearCount)")
                    .font(AtelierTypography.ledgerNumber)
                    .foregroundStyle(palette.inkPrimary)
                    .frame(minWidth: 22)

                Button {
                    store.logWear(for: item.id)
                } label: {
                    Text("+")
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.canvas)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 5).fill(palette.inkPrimary))
                }
                .buttonStyle(.plain)
            }
            .frame(width: 92, alignment: .center)

            HStack(spacing: 6) {
                Button {
                    store.openInspectionDrawer(for: item.id)
                } label: {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.accentLeather)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Inspect piece & care checklist")

                Button {
                    store.activeEditorMode = .edit(item)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Edit details")

                Button {
                    store.deleteItem(id: item.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.dangerCrimson.opacity(0.85))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Delete piece")
            }
            .frame(width: 86, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    // MARK: - Filtered Empty State

    private var filteredEmptyStateCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(palette.inkTertiary)
                .frame(width: 48, height: 48)
                .background(Circle().fill(palette.surfaceInset))

            Text("No clothing or footwear matches your active filters")
                .font(AtelierTypography.cardTitle)
                .foregroundStyle(palette.inkPrimary)

            Text("Try clearing a filter pill or broadening your search query.")
                .font(AtelierTypography.body)
                .foregroundStyle(palette.inkSecondary)

            Button {
                store.resetFilters()
            } label: {
                Text("Reset Filters")
                    .font(AtelierTypography.bodySemibold)
                    .foregroundStyle(palette.canvas)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.inkPrimary)
                    )
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .padding(36)
        .frame(maxWidth: .infinity)
        .atelierCard(cornerRadius: 14)
    }
}
