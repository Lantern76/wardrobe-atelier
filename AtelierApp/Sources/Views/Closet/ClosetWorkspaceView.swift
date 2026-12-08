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
                    Label("Import Backup JSON / CSV", systemImage: "folder")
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
                // Instant Search Bar (⌘F)
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.inkTertiary)

                    TextField("Search item, maker, color, textile, size, or order #… (⌘F)", text: $store.searchQuery)
                        .textFieldStyle(.plain)
                        .font(AtelierTypography.body)
                        .foregroundStyle(palette.inkPrimary)
                        .focused($isSearchFieldFocused)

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
                        .strokeBorder(isSearchFieldFocused ? palette.accentNavy : palette.borderHairline, lineWidth: 1)
                )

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

            // Dynamic Category Filter Pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    categoryFilterPill(category: nil, count: store.displayedItemsSource.count)

                    ForEach(presentCategoriesWithCounts, id: \.0) { category, count in
                        categoryFilterPill(category: category, count: count)
                    }
                }
            }
        }
        .padding(14)
        .atelierCard(cornerRadius: 14)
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
        HStack {
            Text("Showing \(store.filteredClosetItems.count) of \(store.displayedItemsSource.count) pieces")
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)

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
