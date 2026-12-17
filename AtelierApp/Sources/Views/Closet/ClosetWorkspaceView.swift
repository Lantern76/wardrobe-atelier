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
    @State private var quickPhotoTargetItemId: String? = nil
    @State private var isQuickPhotoImporterPresented: Bool = false
    @State private var isWorkspaceDropTargeted: Bool = false

    // Embedded Savile Row Ensembles Composer State
    @State private var isEnsembleComposerExpanded: Bool = true
    @State private var draftEnsembleName: String = ""
    @State private var draftEnsemblePieceIds: Set<String> = []
    @State private var composerCategoryFilter: GarmentCategory? = nil

    public init(store: AtelierStore, morphNamespace: Namespace.ID) {
        self.store = store
        self.morphNamespace = morphNamespace
    }

    private static let orderedLayoutModes: [ClosetLayoutMode] = [
        .galleryGrid,
        .editorialMasonry,
        .compactLedger
    ]

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                swissGalleryHeader

                if store.isTimeScrubbing {
                    timeScrubberStrip
                }

                if !store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    activeSearchFilterBanner
                }

                switch store.wardrobeSubMode {
                case .pieces:
                    piecesGalleryContent
                case .ensembles:
                    savileRowEnsemblesStudio
                }
            }
            .padding(.top, 76)
            .padding(.horizontal, 28)
            .padding(.bottom, 44)
        }
        .overlay {
            if isWorkspaceDropTargeted {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(
                        palette.accentGold,
                        style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                    )
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL, .image], isTargeted: $isWorkspaceDropTargeted) { providers in
            handleWorkspaceDrop(providers)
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

    // MARK: - Swiss Architectural Gallery Header

    private var swissGalleryHeader: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .bottom, spacing: 20) {
                mastheadModeSwitcher

                Spacer(minLength: 16)

                if store.wardrobeSubMode == .pieces {
                    piecesRightControls
                } else {
                    ensemblesRightControls
                }
            }

            if store.wardrobeSubMode == .pieces {
                typographicCategoryBaseline
            } else {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 0.75)
            }
        }
    }

    private var mastheadModeSwitcher: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 22) {
                ForEach(WardrobeSubMode.allCases) { subMode in
                    let isSelected = store.wardrobeSubMode == subMode
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                            store.wardrobeSubMode = subMode
                        }
                        AtelierHaptics.drawerTransition()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(subMode.rawValue)
                                .font(AtelierTypography.folioDisplayTitle)
                                .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkTertiary)

                            Rectangle()
                                .fill(isSelected ? palette.accentGold : Color.clear)
                                .frame(height: 1.5)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 10) {
                Text(folioSubtitleText)
                    .font(AtelierTypography.folioIndex)
                    .tracking(0.9)
                    .foregroundStyle(palette.inkSecondary)

                if store.wardrobeSubMode == .pieces && store.hasActiveFilters {
                    Text("·")
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkTertiary)

                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            store.resetFilters()
                        }
                    } label: {
                        Text("RESET FILTERS")
                            .font(AtelierTypography.folioIndex)
                            .tracking(0.8)
                            .foregroundStyle(palette.accentGold)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var folioSubtitleText: String {
        let cedarCount = store.cedarRestActiveCount
        let cedarSegment = cedarCount > 0 ? String(format: " · %02d CEDAR REST", cedarCount) : ""

        switch store.wardrobeSubMode {
        case .pieces:
            let filteredCount = store.filteredClosetItems.count
            let totalCount = store.displayedItemsSource.count
            if store.hasActiveFilters && filteredCount != totalCount {
                return String(format: "%02d OF %02d FOLIOS", filteredCount, totalCount) + cedarSegment
            }
            return String(format: "%02d FOLIOS", filteredCount) + cedarSegment

        case .ensembles:
            let outfitCount = store.outfits.count
            let pieceCount = store.displayedItemsSource.count
            return String(format: "%02d ENSEMBLES · %02d FOLIOS", outfitCount, pieceCount) + cedarSegment
        }
    }

    // MARK: - Quiet Architectural Right Controls (Pieces)

    private var piecesRightControls: some View {
        HStack(spacing: 8) {
            // Status Filter (All, Owned, Commissioned, In Transit, Watchlist, Archived)
            Menu {
                Button {
                    store.selectedStatus = nil
                } label: {
                    HStack {
                        Text("All")
                        if store.selectedStatus == nil {
                            Image(systemName: "checkmark")
                        }
                    }
                }
                Divider()
                ForEach(GarmentStatus.allOrder, id: \.self) { status in
                    Button {
                        store.selectedStatus = status
                    } label: {
                        HStack {
                            Text(status.displayLabel)
                            if store.selectedStatus == status {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                architecturalMenuTrigger(
                    title: store.selectedStatus?.displayLabel ?? "Status: All",
                    isActive: store.selectedStatus != nil
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            // Season Filter
            Menu {
                Button {
                    store.selectedSeason = nil
                } label: {
                    HStack {
                        Text("All Seasons")
                        if store.selectedSeason == nil {
                            Image(systemName: "checkmark")
                        }
                    }
                }
                Divider()
                ForEach(SeasonTag.allOrder, id: \.self) { season in
                    Button {
                        store.selectedSeason = season
                    } label: {
                        HStack {
                            Text(season.displayLabel)
                            if store.selectedSeason == season {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                architecturalMenuTrigger(
                    title: store.selectedSeason?.displayLabel ?? "Season",
                    isActive: store.selectedSeason != nil
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            // Favorites Toggle
            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    store.favoritesOnly.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: store.favoritesOnly ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(store.favoritesOnly ? palette.accentGold : palette.inkSecondary)
                    Text("Favorites")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(store.favoritesOnly ? palette.inkPrimary : palette.inkSecondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(store.favoritesOnly ? palette.accentGold.opacity(palette.isDark ? 0.14 : 0.08) : palette.surfaceElevated)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(
                            store.favoritesOnly ? palette.accentGold.opacity(0.65) : palette.borderHairline,
                            lineWidth: 0.85
                        )
                )
            }
            .buttonStyle(.plain)

            // Layout Switcher (Grid / Masonry / Ledger)
            HStack(spacing: 0) {
                ForEach(Self.orderedLayoutModes) { mode in
                    let isSelected = store.layoutMode == mode
                    Button {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.88)) {
                            store.layoutMode = mode
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: mode.sfSymbol)
                                .font(.system(size: 10, weight: .medium))
                            Text(mode.label)
                                .font(AtelierTypography.captionMedium)
                        }
                        .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkTertiary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(isSelected ? palette.surfaceInset : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .strokeBorder(isSelected ? palette.goldHairline : Color.clear, lineWidth: 0.85)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(palette.surfaceElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(palette.borderHairline, lineWidth: 0.85)
            )

            // Sort Menu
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
                architecturalMenuTrigger(
                    title: store.sortOption.label,
                    isActive: store.sortOption != .status
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            // Historical Timeline Toggle
            Button {
                store.setTimeScrubber(enabled: !store.isTimeScrubbing)
                AtelierHaptics.drawerTransition()
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(store.isTimeScrubbing ? palette.accentGold : palette.inkSecondary)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(store.isTimeScrubbing ? palette.accentGold.opacity(palette.isDark ? 0.14 : 0.08) : palette.surfaceElevated)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(
                                store.isTimeScrubbing ? palette.accentGold.opacity(0.65) : palette.borderHairline,
                                lineWidth: 0.85
                            )
                    )
            }
            .buttonStyle(.plain)
            .help("Inspect historical wardrobe state by date")
        }
    }

    // MARK: - Quiet Architectural Right Controls (Ensembles)

    private var ensemblesRightControls: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    isEnsembleComposerExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isEnsembleComposerExpanded ? "chevron.up" : "plus")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.accentGold)
                    Text("Compose Ensemble")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(palette.surfaceElevated)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(isEnsembleComposerExpanded ? palette.accentGold.opacity(0.62) : palette.borderHairline, lineWidth: 0.85)
                )
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                    store.activeSection = .lookbook
                }
                AtelierHaptics.drawerTransition()
            } label: {
                Text("Open Freeform Cutting Table →")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(palette.accentGold.opacity(palette.isDark ? 0.16 : 0.10))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(palette.goldHairline, lineWidth: 0.85)
                    )
            }
            .buttonStyle(.plain)
        }
    }

    private func architecturalMenuTrigger(title: String, isActive: Bool) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(isActive ? palette.inkPrimary : palette.inkSecondary)
            Image(systemName: "chevron.down")
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(isActive ? palette.accentGold : palette.inkTertiary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(isActive ? palette.accentGold.opacity(palette.isDark ? 0.14 : 0.08) : palette.surfaceElevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(
                    isActive ? palette.accentGold.opacity(0.62) : palette.borderHairline,
                    lineWidth: 0.85
                )
        )
    }

    // MARK: - Pure Typographic Category Baseline (All + GarmentCategory.allOrder)

    private var categoryCounts: [GarmentCategory: Int] {
        var map: [GarmentCategory: Int] = [:]
        for item in store.displayedItemsSource {
            map[item.category, default: 0] += 1
        }
        return map
    }

    private var typographicCategoryBaseline: some View {
        let counts = categoryCounts
        return ZStack(alignment: .bottomLeading) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    categoryBaselineTab(
                        label: "All",
                        count: store.displayedItemsSource.count,
                        isSelected: store.selectedCategory == nil
                    ) {
                        store.selectedCategory = nil
                    }

                    ForEach(GarmentCategory.allOrder, id: \.self) { category in
                        categoryBaselineTab(
                            label: category.displayLabel,
                            count: counts[category] ?? 0,
                            isSelected: store.selectedCategory == category
                        ) {
                            store.selectedCategory = category
                        }
                    }
                }
            }
        }
    }

    private func categoryBaselineTab(
        label: String,
        count: Int,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.18)) {
                action()
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(label)
                        .font(isSelected ? AtelierTypography.bodyMedium : AtelierTypography.body)
                        .foregroundStyle(
                            isSelected
                                ? palette.inkPrimary
                                : (count > 0 ? palette.inkSecondary : palette.inkTertiary)
                        )

                    if count > 0 {
                        Text(String(format: "%02d", count))
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(isSelected ? palette.accentGold : palette.inkTertiary)
                    }
                }

                Rectangle()
                    .fill(isSelected ? palette.accentGold : Color.clear)
                    .frame(height: 1.5)
            }
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Historical Time Scrubber & Active Search Strips

    private var timeScrubberStrip: some View {
        let minMs = Double(store.earliestTimelineTimestampMs)
        let maxMs = Double(max(store.earliestTimelineTimestampMs + 86_400_000, AtelierStore.currentTimestampMs()))
        let sliderBinding = Binding<Double>(
            get: { min(max(Double(store.scrubTimestampMs), minMs), maxMs) },
            set: { store.setTimeScrubber(enabled: true, timestampMs: Int64($0)) }
        )

        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("HISTORICAL ARCHIVE STATE")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.1)
                    .foregroundStyle(palette.accentGold)
                Text(AtelierStore.formattedTodayLabel(from: store.scrubTimestampMs))
                    .font(AtelierTypography.ledgerNumber)
                    .foregroundStyle(palette.inkPrimary)
            }
            .frame(width: 184, alignment: .leading)

            Slider(value: sliderBinding, in: minMs...maxMs)
                .tint(palette.accentGold)

            Button {
                store.setTimeScrubber(enabled: false)
            } label: {
                Text("Return to Present")
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(palette.surfaceInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(palette.borderStrong, lineWidth: 0.85)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .atelierCard(cornerRadius: 4, isHighlighted: true)
    }

    private var activeSearchFilterBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.accentGold)

            Text("Query: \"\(store.searchQuery)\"")
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(palette.inkPrimary)

            Spacer()

            Button {
                store.isUnifiedSearchPresented = true
            } label: {
                Text("Refine (⌘K)")
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkSecondary)
            }
            .buttonStyle(.plain)

            Button {
                store.searchQuery = ""
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 20, height: 20)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(palette.surfaceInset)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .atelierCard(cornerRadius: 4)
    }

    // MARK: - Pieces Mode: Grid, Masonry, Ledger & Architectural Empty States

    @ViewBuilder
    private var piecesGalleryContent: some View {
        if store.items.isEmpty {
            emptyWardrobePlinth
        } else {
            let filtered = store.filteredClosetItems
            if filtered.isEmpty {
                filteredEmptyStatePlinth
            } else {
                switch store.layoutMode {
                case .galleryGrid:
                    virtualizedGalleryGrid(items: filtered)
                case .editorialMasonry:
                    editorialWaterfallMasonry(items: filtered)
                case .compactLedger:
                    compactLedgerTable(items: filtered)
                }
            }
        }
    }

    private var emptyWardrobePlinth: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("WARDROBE ARCHIVE")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.4)
                    .foregroundStyle(palette.accentGold)

                Text("Your private wardrobe gallery is currently empty.")
                    .font(AtelierTypography.monographTitle)
                    .foregroundStyle(palette.inkPrimary)

                Text("Catalogue your first garment or pair of footwear, drop an archive backup (.atelier, .json, .html, .csv) or garment photograph anywhere onto this gallery, or inspect the sample wardrobe.")
                    .font(AtelierTypography.body)
                    .foregroundStyle(palette.inkSecondary)
                    .frame(maxWidth: 620, alignment: .leading)
            }

            HStack(spacing: 10) {
                Button {
                    store.activeEditorMode = .create(presetStatus: nil)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Catalogue First Piece")
                            .font(AtelierTypography.bodyMedium)
                    }
                    .foregroundStyle(palette.canvas)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(palette.inkPrimary)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    store.isVaultSheetPresented = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 11, weight: .medium))
                        Text("Import Backup / HTML / CSV")
                            .font(AtelierTypography.bodyMedium)
                    }
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(palette.surfaceInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(palette.borderStrong, lineWidth: 0.85)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    store.loadSampleDemoCloset()
                } label: {
                    Text("Load Sample Wardrobe")
                        .font(AtelierTypography.bodyMedium)
                        .foregroundStyle(palette.inkSecondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .overlay(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(palette.borderHairline, lineWidth: 0.85)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, alignment: .leading)
        .atelierCard(cornerRadius: 4)
    }

    private var filteredEmptyStatePlinth: some View {
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 5) {
                Text("NO MATCHING FOLIOS")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.3)
                    .foregroundStyle(palette.accentGold)

                Text("No garments or footwear match the active filter criteria.")
                    .font(AtelierTypography.editorialTitle)
                    .foregroundStyle(palette.inkPrimary)

                Text("Clear your category, status, season, or query selection to return to the full wardrobe.")
                    .font(AtelierTypography.body)
                    .foregroundStyle(palette.inkSecondary)
            }

            Spacer(minLength: 16)

            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    store.resetFilters()
                }
            } label: {
                Text("Reset Filters")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.canvas)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(palette.inkPrimary)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .atelierCard(cornerRadius: 4)
    }

    // MARK: - 1. Gallery Grid

    private func virtualizedGalleryGrid(items: [ItemRecord]) -> some View {
        let indexed = Array(items.enumerated())
        let columns = [
            GridItem(.adaptive(minimum: 278, maximum: 380), spacing: 18, alignment: .top)
        ]

        return LazyVGrid(columns: columns, spacing: 18) {
            ForEach(indexed, id: \.element.id) { index, item in
                GarmentCardView(
                    store: store,
                    item: item,
                    morphNamespace: morphNamespace,
                    isEditorialVariableAspect: false,
                    folioIndex: index + 1,
                    onRequestQuickPhoto: { id in
                        quickPhotoTargetItemId = id
                        isQuickPhotoImporterPresented = true
                    }
                )
            }
        }
    }

    // MARK: - 2. Editorial Waterfall Masonry

    private func editorialWaterfallMasonry(items: [ItemRecord]) -> some View {
        let columnCount = 3
        let indexed = Array(items.enumerated())
        let columns: [[(Int, ItemRecord)]] = (0..<columnCount).map { colIndex in
            indexed.filter { $0.0 % columnCount == colIndex }
        }

        return HStack(alignment: .top, spacing: 18) {
            ForEach(0..<columnCount, id: \.self) { colIndex in
                LazyVStack(spacing: 18) {
                    ForEach(columns[colIndex], id: \.1.id) { originalIndex, item in
                        GarmentCardView(
                            store: store,
                            item: item,
                            morphNamespace: morphNamespace,
                            isEditorialVariableAspect: true,
                            folioIndex: originalIndex + 1,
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

    // MARK: - 3. Compact Architectural Ledger (Discreet Mode Compliant)

    private func compactLedgerTable(items: [ItemRecord]) -> some View {
        let indexed = Array(items.enumerated())

        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("№")
                    .frame(width: 34, alignment: .leading)
                Text("PIECE & HOUSE")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("CATEGORY")
                    .frame(width: 92, alignment: .leading)
                Text("SIZE / LAST")
                    .frame(width: 94, alignment: .leading)
                Text("SEASON")
                    .frame(width: 108, alignment: .leading)
                Text("STATUS")
                    .frame(width: 104, alignment: .leading)
                Text("LANDED")
                    .frame(width: 94, alignment: .trailing)
                Text("COST / WEAR")
                    .frame(width: 92, alignment: .trailing)
                Text("WEARS")
                    .frame(width: 90, alignment: .center)
                Text("FOLIO")
                    .frame(width: 82, alignment: .trailing)
            }
            .font(AtelierTypography.architecturalEyebrow)
            .tracking(1.0)
            .foregroundStyle(palette.inkTertiary)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(palette.surfaceInset.opacity(palette.isDark ? 0.65 : 0.75))

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            LazyVStack(spacing: 0) {
                ForEach(indexed, id: \.element.id) { index, item in
                    ledgerRow(index: index + 1, item: item)

                    if index < indexed.count - 1 {
                        Rectangle()
                            .fill(palette.borderHairline.opacity(0.65))
                            .frame(height: 0.75)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .atelierCard(cornerRadius: 4)
    }

    private func ledgerRow(index: Int, item: ItemRecord) -> some View {
        let swatchColor = OklchColorEngine.color(from: item.material.oklchPrimary)
        let landedMinor = item.effectiveLandedMinor ?? item.financials.priceMinor

        return HStack(spacing: 12) {
            Text(String(format: "%02d", index))
                .font(AtelierTypography.folioIndex)
                .foregroundStyle(palette.inkTertiary)
                .frame(width: 34, alignment: .leading)

            Button {
                store.openInspectionDrawer(for: item.id)
            } label: {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(swatchColor)
                        .frame(width: 12, height: 12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .strokeBorder(palette.borderStrong, lineWidth: 0.65)
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(AtelierTypography.cardTitle)
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)
                        Text("\(item.brand) · \(item.material.colorName)")
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Text(item.category.displayLabel)
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)
                .frame(width: 92, alignment: .leading)

            Text(item.sizeLabel.isEmpty ? "—" : item.sizeLabel)
                .font(AtelierTypography.folioIndex)
                .foregroundStyle(palette.inkPrimary)
                .lineLimit(1)
                .frame(width: 94, alignment: .leading)

            Text(item.season.displayLabel)
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)
                .lineLimit(1)
                .frame(width: 108, alignment: .leading)

            GarmentStatusBadge(status: item.status)
                .frame(width: 104, alignment: .leading)

            Text(store.formatMoney(landedMinor, currency: item.financials.currency))
                .font(AtelierTypography.ledgerNumber)
                .foregroundStyle(palette.inkPrimary)
                .frame(width: 94, alignment: .trailing)

            Text(store.formatMoney(item.costPerWearMinor, currency: item.financials.currency))
                .font(AtelierTypography.ledgerNumber)
                .foregroundStyle(palette.inkSecondary)
                .frame(width: 92, alignment: .trailing)

            HStack(spacing: 5) {
                Button {
                    store.decrementWear(for: item.id)
                } label: {
                    Text("−")
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: 21, height: 21)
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
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkPrimary)
                        .frame(width: 21, height: 21)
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
            }
            .frame(width: 90, alignment: .center)

            HStack(spacing: 5) {
                Button {
                    store.openInspectionDrawer(for: item.id)
                } label: {
                    Image(systemName: "book.closed")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.accentGold)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Open Folio Dossier")

                Button {
                    store.activeEditorMode = .edit(item)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Edit Piece")

                Button {
                    store.deleteItem(id: item.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.dangerCrimson.opacity(0.82))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Remove Piece")
            }
            .frame(width: 82, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    // MARK: - Embedded Savile Row Ensembles Studio

    private var composerCandidateItems: [ItemRecord] {
        store.displayedItemsSource.filter { item in
            if item.status == .archived { return false }
            if let cat = composerCategoryFilter, item.category != cat { return false }
            return true
        }
    }

    private var savileRowEnsemblesStudio: some View {
        VStack(alignment: .leading, spacing: 22) {
            if isEnsembleComposerExpanded || store.outfits.isEmpty {
                composeEnsemblePlinth
            }

            if store.outfits.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("SAVILE ROW ENSEMBLES")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.3)
                        .foregroundStyle(palette.accentGold)
                    Text("No saved ensembles yet.")
                        .font(AtelierTypography.editorialTitle)
                        .foregroundStyle(palette.inkPrimary)
                    Text("Select pieces in the bench composer above to save a recurring ensemble for 1-click wear logging, or open the Freeform Cutting Table for spatial flat-lay arrangement.")
                        .font(AtelierTypography.body)
                        .foregroundStyle(palette.inkSecondary)
                        .frame(maxWidth: 640, alignment: .leading)
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .atelierCard(cornerRadius: 4)
            } else {
                let columns = [
                    GridItem(.adaptive(minimum: 340, maximum: 480), spacing: 18, alignment: .top)
                ]
                let indexedOutfits = Array(store.outfits.enumerated())

                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(indexedOutfits, id: \.element.id) { index, outfit in
                        EnsembleFlatLayPlinthCard(
                            store: store,
                            outfit: outfit,
                            folioIndex: index + 1
                        )
                    }
                }
            }
        }
    }

    private var composeEnsemblePlinth: some View {
        let selectedItems = store.displayedItemsSource.filter { draftEnsemblePieceIds.contains($0.id) }
        let trimmedName = draftEnsembleName.trimmingCharacters(in: .whitespacesAndNewlines)
        let canSave = !trimmedName.isEmpty && !selectedItems.isEmpty

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("SAVILE ROW BENCH · COMPOSE ENSEMBLE")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.3)
                        .foregroundStyle(palette.accentGold)
                    Text("Assemble Pieces for Daily Rotation")
                        .font(AtelierTypography.editorialTitle)
                        .foregroundStyle(palette.inkPrimary)
                }

                Spacer()

                Button {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                        if !selectedItems.isEmpty {
                            store.pendingLookbookEnsembleItemIds = selectedItems.map(\.id)
                        }
                        store.activeSection = .lookbook
                    }
                    AtelierHaptics.drawerTransition()
                } label: {
                    Text("Open Freeform Cutting Table →")
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.accentGold)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 12) {
                TextField("Ensemble title — e.g. Wet-Pavement Flannel & Country Grain", text: $draftEnsembleName)
                    .textFieldStyle(.plain)
                    .font(AtelierTypography.body)
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(palette.surfaceInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(palette.borderHairline, lineWidth: 0.85)
                    )

                if !selectedItems.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(selectedItems.prefix(6), id: \.id) { piece in
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(OklchColorEngine.color(from: piece.material.oklchPrimary))
                                .frame(width: 14, height: 14)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .strokeBorder(palette.borderStrong, lineWidth: 0.65)
                                )
                        }
                        Text("\(selectedItems.count) SELECTED")
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.leading, 4)
                    }

                    Button {
                        draftEnsemblePieceIds.removeAll()
                    } label: {
                        Text("Clear")
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkTertiary)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    commitComposeEnsemble(title: trimmedName, pieces: selectedItems)
                } label: {
                    Text("Save Ensemble")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(canSave ? palette.canvas : palette.inkTertiary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(canSave ? palette.inkPrimary : palette.surfaceInset)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(canSave ? palette.inkPrimary : palette.borderHairline, lineWidth: 0.85)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
            }

            // Category Quick Filter Strip for Piece Multi-Selector
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    composerCategoryButton(label: "All Pieces", category: nil)
                    ForEach(GarmentCategory.allOrder, id: \.self) { cat in
                        composerCategoryButton(label: cat.displayLabel, category: cat)
                    }
                }
            }

            if composerCandidateItems.isEmpty {
                Text("No pieces available in this category.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkTertiary)
                    .padding(.vertical, 6)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(composerCandidateItems, id: \.id) { piece in
                            let isChosen = draftEnsemblePieceIds.contains(piece.id)
                            Button {
                                if isChosen {
                                    draftEnsemblePieceIds.remove(piece.id)
                                } else {
                                    draftEnsemblePieceIds.insert(piece.id)
                                }
                            } label: {
                                HStack(spacing: 9) {
                                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                        .fill(OklchColorEngine.color(from: piece.material.oklchPrimary))
                                        .frame(width: 24, height: 30)
                                        .atelierMaterialSwatch(
                                            fabricType: piece.material.fabricType,
                                            sheen: piece.material.sheen,
                                            roughness: piece.material.roughness
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                                .strokeBorder(palette.goldHairline, lineWidth: 0.75)
                                        )

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(piece.brand.uppercased())
                                            .font(AtelierTypography.architecturalEyebrow)
                                            .tracking(0.9)
                                            .foregroundStyle(isChosen ? palette.accentGold : palette.inkTertiary)
                                            .lineLimit(1)
                                        Text(piece.name)
                                            .font(AtelierTypography.captionMedium)
                                            .foregroundStyle(palette.inkPrimary)
                                            .lineLimit(1)
                                    }

                                    Image(systemName: isChosen ? "checkmark.square.fill" : "square")
                                        .font(.system(size: 12))
                                        .foregroundStyle(isChosen ? palette.accentGold : palette.inkTertiary)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 8)
                                .frame(width: 232, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(isChosen ? palette.accentGold.opacity(palette.isDark ? 0.14 : 0.08) : palette.surfaceInset)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .strokeBorder(
                                            isChosen ? palette.accentGold.opacity(0.75) : palette.borderHairline,
                                            lineWidth: isChosen ? 1.0 : 0.85
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(20)
        .atelierCard(cornerRadius: 4)
    }

    private func composerCategoryButton(label: String, category: GarmentCategory?) -> some View {
        let isSelected = composerCategoryFilter == category
        return Button {
            composerCategoryFilter = category
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                Rectangle()
                    .fill(isSelected ? palette.accentGold : Color.clear)
                    .frame(height: 1.5)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
    }

    private func commitComposeEnsemble(title: String, pieces: [ItemRecord]) {
        guard !title.isEmpty, !pieces.isEmpty else { return }
        let nowMs = AtelierStore.currentTimestampMs()
        let layers: [SpatialCanvasLayer] = pieces.enumerated().map { idx, piece in
            let slot: (Float, Float) = {
                switch piece.category {
                case .outerwear, .tailoring: return (0.28, 0.24)
                case .shirts, .knitwear: return (0.50, 0.28)
                case .trousers: return (0.48, 0.56)
                case .footwear: return (0.52, 0.82)
                case .accessories: return (0.74, 0.34)
                case .other:
                    return (
                        Float(min(0.82, 0.24 + Double(idx) * 0.14)),
                        Float(min(0.82, 0.28 + Double(idx) * 0.12))
                    )
                }
            }()
            return SpatialCanvasLayer(
                itemId: piece.id,
                zIndex: Int32(idx),
                x: slot.0,
                y: slot.1,
                scale: 1.0,
                rotationDeg: 0.0,
                relitAssetHash: nil
            )
        }

        let outfit = SpatialOutfit(
            id: "outfit-\(nowMs)-\(UUID().uuidString.prefix(4).lowercased())",
            name: title,
            layers: layers,
            createdAtMs: nowMs,
            updatedAtMs: nowMs
        )
        store.saveOutfit(outfit)
        draftEnsembleName = ""
        draftEnsemblePieceIds.removeAll()
    }

    // MARK: - Drag-and-Drop File & Photograph Import Handler

    private func handleWorkspaceDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }

        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let resolvedURL: URL?
                if let data = item as? Data {
                    resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolvedURL = url
                } else if let nsUrl = item as? NSURL {
                    resolvedURL = nsUrl as URL
                } else {
                    resolvedURL = nil
                }

                guard let fileURL = resolvedURL else { return }
                Task { @MainActor in
                    self.ingestDroppedWorkspaceFile(fileURL)
                }
            }
            return true
        }

        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data, !data.isEmpty else { return }
                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("atelier-drop-\(UUID().uuidString).png")
                do {
                    try data.write(to: tempURL, options: .atomic)
                    Task { @MainActor in
                        store.handleGlobalContinuityPayload(.capturedPhoto(tempURL))
                    }
                } catch {
                    return
                }
            }
            return true
        }

        return false
    }

    private func ingestDroppedWorkspaceFile(_ fileURL: URL) {
        let ext = fileURL.pathExtension.lowercased()
        let archiveExts: Set<String> = ["atelier", "json", "html", "htm", "csv"]
        if archiveExts.contains(ext) {
            let didScope = fileURL.startAccessingSecurityScopedResource()
            defer { if didScope { fileURL.stopAccessingSecurityScopedResource() } }
            let payload = (try? String(contentsOf: fileURL, encoding: .utf8))
                ?? (try? String(contentsOf: fileURL, encoding: .isoLatin1))
            if let payload {
                _ = store.importRawPayload(payload)
            } else {
                store.presentToast("Could not read dropped archive file")
            }
            return
        }

        if ext == "pdf" {
            store.handleGlobalContinuityPayload(.scannedDocument(fileURL))
            return
        }

        if let utType = UTType(filenameExtension: ext), utType.conforms(to: .image) {
            store.handleGlobalContinuityPayload(.capturedPhoto(fileURL))
            return
        }

        store.presentToast("Unsupported file format for gallery drop")
    }
}

// MARK: - Savile Row Ensemble Flat-Lay Honed Marble Plinth Card

private struct EnsembleFlatLayPlinthCard: View {
    @ObservedObject var store: AtelierStore
    let outfit: SpatialOutfit
    let folioIndex: Int

    @Environment(\.atelierPalette) private var palette
    @State private var isHovered: Bool = false
    @State private var thumbnailsByItemId: [String: NSImage] = [:]

    private var resolvedPieces: [ItemRecord] {
        var seen = Set<String>()
        var list: [ItemRecord] = []
        let sortedLayers = outfit.layers.sorted { $0.zIndex < $1.zIndex }
        for layer in sortedLayers where !seen.contains(layer.itemId) {
            if let item = store.items.first(where: { $0.id == layer.itemId }) {
                seen.insert(item.id)
                list.append(item)
            }
        }
        return list
    }

    private var pieceIdsSignature: String {
        resolvedPieces.map { "\($0.id):\($0.primaryMediaAsset?.blake3Hash ?? "swatch")" }.joined(separator: "|")
    }

    var body: some View {
        let pieces = resolvedPieces

        VStack(alignment: .leading, spacing: 0) {
            flatLayStage(pieces: pieces)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(String(format: "ENSEMBLE № %02d · %d PIECES", folioIndex, pieces.count))
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.accentGold)

                        Text(outfit.name)
                            .font(AtelierTypography.editorialTitle)
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Menu {
                        Button {
                            store.pendingLookbookEnsembleItemIds = pieces.map(\.id)
                            store.activeSection = .lookbook
                        } label: {
                            Label("Arrange on Freeform Cutting Table", systemImage: "rectangle.3.group")
                        }

                        Divider()

                        Button(role: .destructive) {
                            store.deleteOutfit(id: outfit.id)
                        } label: {
                            Label("Remove Ensemble", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.inkSecondary)
                            .frame(width: 26, height: 24)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                // Ensemble Piece List
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(pieces, id: \.id) { piece in
                        Button {
                            store.openInspectionDrawer(for: piece.id)
                        } label: {
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .fill(OklchColorEngine.color(from: piece.material.oklchPrimary))
                                    .frame(width: 10, height: 10)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                                            .strokeBorder(palette.borderStrong, lineWidth: 0.65)
                                    )

                                Text(piece.brand.uppercased())
                                    .font(AtelierTypography.architecturalEyebrow)
                                    .tracking(0.8)
                                    .foregroundStyle(palette.inkTertiary)
                                    .lineLimit(1)

                                Text(piece.name)
                                    .font(AtelierTypography.captionMedium)
                                    .foregroundStyle(palette.inkPrimary)
                                    .lineLimit(1)

                                Spacer(minLength: 6)

                                Text("\(piece.wearCount)w")
                                    .font(AtelierTypography.folioIndex)
                                    .foregroundStyle(palette.inkTertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Rectangle()
                    .fill(palette.goldHairline)
                    .frame(height: 0.75)

                HStack(spacing: 10) {
                    Button {
                        store.logSavedOutfitWear(outfitId: outfit.id)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.accentGold)
                            Text("Wear Today")
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(palette.inkPrimary)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6.5)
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
                    .disabled(pieces.isEmpty)

                    Spacer()

                    Button {
                        store.pendingLookbookEnsembleItemIds = pieces.map(\.id)
                        store.activeSection = .lookbook
                    } label: {
                        Text("Cutting Table →")
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.inkSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .atelierCard(cornerRadius: 4, isHighlighted: isHovered)
        .overlay {
            AtelierGoldRegistrationCorners(
                length: 9,
                lineWidth: 1.0,
                inset: 5,
                opacity: isHovered ? 0.84 : 0.0
            )
            .animation(.easeOut(duration: 0.18), value: isHovered)
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.18)) {
                isHovered = hovering
            }
        }
        .task(id: pieceIdsSignature) {
            var loaded: [String: NSImage] = [:]
            for piece in resolvedPieces {
                if let asset = piece.primaryMediaAsset,
                   let img = await store.loadThumbnail(for: asset, preferredWidthPx: 320) {
                    loaded[piece.id] = img
                }
            }
            thumbnailsByItemId = loaded
        }
    }

    private func flatLayStage(pieces: [ItemRecord]) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(palette.surfaceInset.opacity(palette.isDark ? 0.45 : 0.55))
                .frame(height: 158)

            HStack(spacing: 12) {
                ForEach(pieces.prefix(4), id: \.id) { piece in
                    Button {
                        store.openInspectionDrawer(for: piece.id)
                    } label: {
                        if let thumb = thumbnailsByItemId[piece.id] {
                            Image(nsImage: thumb)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: 112)
                                .shadow(
                                    color: Color.black.opacity(palette.isDark ? 0.38 : 0.12),
                                    radius: 6,
                                    x: 0,
                                    y: 4
                                )
                        } else {
                            let isLight = piece.material.oklchPrimary.l > 0.70
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(OklchColorEngine.color(from: piece.material.oklchPrimary))
                                .atelierMaterialSwatch(
                                    fabricType: piece.material.fabricType,
                                    sheen: piece.material.sheen,
                                    roughness: piece.material.roughness
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .strokeBorder(palette.goldHairline, lineWidth: 0.85)
                                )
                                .overlay {
                                    Text(piece.category.displayLabel.prefix(2).uppercased())
                                        .font(AtelierTypography.folioIndex)
                                        .foregroundStyle(isLight ? Color.black.opacity(0.75) : Color.white.opacity(0.88))
                                }
                                .frame(maxWidth: 86, maxHeight: 96)
                                .shadow(
                                    color: Color.black.opacity(palette.isDark ? 0.30 : 0.10),
                                    radius: 5,
                                    x: 0,
                                    y: 3
                                )
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 26)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, maxHeight: 158)

            HStack {
                Text(String(format: "№ %02d", folioIndex))
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkTertiary)
                Spacer()
                if pieces.count > 4 {
                    Text("+\(pieces.count - 4) MORE")
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkTertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .allowsHitTesting(false)
        }
    }
}
