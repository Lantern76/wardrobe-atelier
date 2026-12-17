import SwiftUI
import AppKit
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Archive Editorial Sub-Chapters & Monograph Selection

public enum AtelierArchiveChapter: String, CaseIterable, Identifiable, Sendable {
    case housesAndMills = "Houses & Mills"
    case valuationAndProvenance = "Valuation, Rotation & Provenance Ledger"

    public var id: String { rawValue }

    public var romanNumeral: String {
        switch self {
        case .housesAndMills: return "I"
        case .valuationAndProvenance: return "II"
        }
    }
}

private enum ArchiveMonographFilter: String, CaseIterable, Identifiable {
    case all = "All Directory"
    case houses = "Heritage Houses"
    case mills = "Mills & Tanneries"

    var id: String { rawValue }
}

private enum ArchiveMonographSelection: Equatable, Hashable {
    case house(String)
    case mill(String)
}

// MARK: - AtelierArchiveView (Houses & Mills Monograph + Valuation, Rotation & Provenance Ledger)

public struct AtelierArchiveView: View {
    @ObservedObject public var store: AtelierStore
    @Environment(\.atelierPalette) private var palette

    @State private var activeChapter: AtelierArchiveChapter = .housesAndMills
    @State private var directoryFilter: ArchiveMonographFilter = .all
    @State private var directorySearchQuery: String = ""
    @State private var selectedEntity: ArchiveMonographSelection? = nil
    @State private var isRecordEntitySheetPresented: Bool = false

    public init(store: AtelierStore) {
        self.store = store
    }

    private var filteredHouses: [MakerRecord] {
        guard directoryFilter != .mills else { return [] }
        let q = directorySearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return store.makers }
        return store.makers.filter { maker in
            "\(maker.name) \(maker.workshopCity) \(maker.country) \(maker.specialty) \(maker.heritageStory)"
                .lowercased()
                .contains(q)
        }
    }

    private var filteredMills: [MaterialMillRecord] {
        guard directoryFilter != .houses else { return [] }
        let q = directorySearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return store.materialMills }
        return store.materialMills.filter { mill in
            "\(mill.name) \(mill.region) \(mill.country) \(mill.materialSpecialty) \(mill.heritageNote) \(mill.weightSpec ?? "")"
                .lowercased()
                .contains(q)
        }
    }

    private var resolvedSelection: ArchiveMonographSelection? {
        if let current = selectedEntity {
            switch current {
            case .house(let id) where filteredHouses.contains(where: { $0.id == id }):
                return current
            case .mill(let id) where filteredMills.contains(where: { $0.id == id }):
                return current
            default:
                break
            }
        }
        if let firstHouse = filteredHouses.first {
            return .house(firstHouse.id)
        }
        if let firstMill = filteredMills.first {
            return .mill(firstMill.id)
        }
        return nil
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                archiveMastheadAndChapterToggle

                switch activeChapter {
                case .housesAndMills:
                    housesAndMillsMonographChapter
                case .valuationAndProvenance:
                    valuationRotationAndProvenanceChapter
                }
            }
            .padding(.top, 76)
            .padding(.horizontal, 28)
            .padding(.bottom, 44)
        }
        .onAppear {
            ensureValidMonographSelection()
        }
        .onChange(of: store.makers.count) { _, _ in
            ensureValidMonographSelection()
        }
        .onChange(of: store.materialMills.count) { _, _ in
            ensureValidMonographSelection()
        }
        .sheet(isPresented: $isRecordEntitySheetPresented) {
            RecordHouseOrMillSheet(store: store) { newlyCreatedSelection in
                selectedEntity = newlyCreatedSelection
            }
            .environment(\.atelierPalette, palette)
        }
    }

    private func ensureValidMonographSelection() {
        if selectedEntity == nil {
            selectedEntity = resolvedSelection
        }
    }

    // MARK: - Editorial Masthead & Crisp Typographic Baseline Toggle

    private var archiveMastheadAndChapterToggle: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .lastTextBaseline, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("PATRIMONY, LINEAGE & PROVENANCE · ARCHIVE")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.8)
                        .foregroundStyle(palette.accentGold)

                    Text("Houses, Mills & Collection Ledger")
                        .font(AtelierTypography.folioDisplayTitle)
                        .foregroundStyle(palette.inkPrimary)
                }

                Spacer()

                HStack(spacing: 10) {
                    // Quick Discreet Mode Toggle
                    Button {
                        store.isDiscreetMode.toggle()
                        AtelierHaptics.drawerTransition()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: store.isDiscreetMode ? "eye.slash" : "eye")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(store.isDiscreetMode ? palette.accentGold : palette.inkSecondary)
                            Text(store.isDiscreetMode ? "Discreet On" : "Values Visible")
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(palette.inkPrimary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceElevated))
                        .overlay(
                            RoundedRectangle(cornerRadius: 3)
                                .strokeBorder(store.isDiscreetMode ? palette.accentGold.opacity(0.6) : palette.borderStrong, lineWidth: 0.85)
                        )
                    }
                    .buttonStyle(.plain)

                    if activeChapter == .housesAndMills {
                        Button {
                            isRecordEntitySheetPresented = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "plus")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(palette.accentGold)
                                Text("+ Record House or Mill")
                                    .font(AtelierTypography.captionMedium)
                                    .foregroundStyle(palette.inkPrimary)
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceElevated))
                            .overlay(
                                RoundedRectangle(cornerRadius: 3)
                                    .strokeBorder(palette.accentGold.opacity(0.55), lineWidth: 0.9)
                            )
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            store.isVaultSheetPresented = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "archivebox")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(palette.accentGold)
                                Text("Archive Settings & Backups")
                                    .font(AtelierTypography.captionMedium)
                                    .foregroundStyle(palette.inkPrimary)
                                Text("⌘I")
                                    .font(AtelierTypography.folioIndex)
                                    .foregroundStyle(palette.inkTertiary)
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceElevated))
                            .overlay(
                                RoundedRectangle(cornerRadius: 3)
                                    .strokeBorder(palette.borderStrong, lineWidth: 0.85)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Crisp Typographic Baseline Sub-Chapter Toggle
            VStack(spacing: 0) {
                HStack(spacing: 30) {
                    ForEach(AtelierArchiveChapter.allCases) { chapter in
                        let isSelected = activeChapter == chapter
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                activeChapter = chapter
                            }
                            AtelierHaptics.drawerTransition()
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    Text(chapter.romanNumeral)
                                        .font(AtelierTypography.folioIndex)
                                        .foregroundStyle(isSelected ? palette.accentGold : palette.inkTertiary)

                                    Text(chapter.rawValue)
                                        .font(AtelierTypography.serif(size: 16, weight: isSelected ? .medium : .regular))
                                        .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                                }

                                Rectangle()
                                    .fill(isSelected ? palette.accentGold : Color.clear)
                                    .frame(height: 1.5)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()
                }

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 0.75)
            }
        }
    }

    // =========================================================================
    // MARK: - Sub-Chapter I: `Houses & Mills` Monograph Directory
    // =========================================================================

    private var housesAndMillsMonographChapter: some View {
        let activeSel = resolvedSelection

        return VStack(alignment: .leading, spacing: 16) {
            // Directory Filter & Search Strip
            HStack(spacing: 14) {
                HStack(spacing: 16) {
                    ForEach(ArchiveMonographFilter.allCases) { filter in
                        let isActive = directoryFilter == filter
                        let countLabel: String = {
                            switch filter {
                            case .all: return "\(store.makers.count + store.materialMills.count)"
                            case .houses: return "\(store.makers.count)"
                            case .mills: return "\(store.materialMills.count)"
                            }
                        }()

                        Button {
                            directoryFilter = filter
                            selectedEntity = nil
                        } label: {
                            HStack(spacing: 5) {
                                Text(filter.rawValue)
                                    .font(AtelierTypography.captionMedium)
                                    .foregroundStyle(isActive ? palette.inkPrimary : palette.inkSecondary)
                                Text(countLabel)
                                    .font(AtelierTypography.folioIndex)
                                    .foregroundStyle(isActive ? palette.accentGold : palette.inkTertiary)
                            }
                            .padding(.vertical, 4)
                            .overlay(alignment: .bottom) {
                                Rectangle()
                                    .fill(isActive ? palette.accentGold : Color.clear)
                                    .frame(height: 1.2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer()

                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.inkTertiary)
                    TextField("Filter houses, regions, cloths, or cities…", text: $directorySearchQuery)
                        .textFieldStyle(.plain)
                        .font(AtelierTypography.body)
                        .foregroundStyle(palette.inkPrimary)
                        .frame(width: 250)
                    if !directorySearchQuery.isEmpty {
                        Button {
                            directorySearchQuery = ""
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(palette.inkTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceElevated))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.8))
            }

            // Unified Split Monograph Folio Plinth (Left Index + Right Monograph Folio)
            HStack(alignment: .top, spacing: 0) {
                // Left Directory Index
                VStack(alignment: .leading, spacing: 0) {
                    if !filteredHouses.isEmpty {
                        directoryGroupHeader(title: "HERITAGE HOUSES", count: filteredHouses.count)

                        ForEach(Array(filteredHouses.enumerated()), id: \.element.id) { idx, house in
                            let isSelected = activeSel == .house(house.id)
                            let pieceCount = pieces(forHouse: house).count

                            directoryIndexRow(
                                indexNumeral: String(format: "%02d", idx + 1),
                                title: house.name,
                                subtitle: "\(house.workshopCity), \(house.country)",
                                estLabel: house.foundedYear.map { "EST. \($0)" },
                                pieceCount: pieceCount,
                                isSelected: isSelected
                            ) {
                                selectedEntity = .house(house.id)
                                AtelierHaptics.drawerTransition()
                            }

                            Rectangle()
                                .fill(palette.borderHairline)
                                .frame(height: 0.75)
                        }
                    }

                    if !filteredMills.isEmpty {
                        directoryGroupHeader(title: "MATERIAL MILLS & TANNERIES", count: filteredMills.count)

                        ForEach(Array(filteredMills.enumerated()), id: \.element.id) { idx, mill in
                            let isSelected = activeSel == .mill(mill.id)
                            let pieceCount = pieces(forMill: mill).count

                            directoryIndexRow(
                                indexNumeral: String(format: "%02d", idx + 1),
                                title: mill.name,
                                subtitle: "\(mill.region), \(mill.country)",
                                estLabel: mill.foundedYear.map { "EST. \($0)" },
                                pieceCount: pieceCount,
                                isSelected: isSelected
                            ) {
                                selectedEntity = .mill(mill.id)
                                AtelierHaptics.drawerTransition()
                            }

                            if idx < filteredMills.count - 1 {
                                Rectangle()
                                    .fill(palette.borderHairline)
                                    .frame(height: 0.75)
                            }
                        }
                    }

                    if filteredHouses.isEmpty && filteredMills.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("No matching houses or mills.")
                                .font(AtelierTypography.serifItalic(size: 14.5))
                                .foregroundStyle(palette.inkSecondary)
                            Button("Record House or Mill") {
                                isRecordEntitySheetPresented = true
                            }
                            .buttonStyle(.plain)
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.accentGold)
                        }
                        .padding(18)
                    }
                }
                .frame(width: 304, alignment: .topLeading)

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(width: 0.75)

                // Right Monograph Folio
                Group {
                    switch activeSel {
                    case .house(let houseId):
                        if let house = store.makers.first(where: { $0.id == houseId }) {
                            houseMonographFolio(house: house)
                        } else {
                            emptyMonographPlaceholder
                        }
                    case .mill(let millId):
                        if let mill = store.materialMills.first(where: { $0.id == millId }) {
                            millMonographFolio(mill: mill)
                        } else {
                            emptyMonographPlaceholder
                        }
                    case nil:
                        emptyMonographPlaceholder
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .atelierCard(cornerRadius: 4)
            .overlay {
                AtelierGoldRegistrationCorners(length: 10, lineWidth: 1.0, inset: 5, opacity: 0.78)
            }
        }
    }

    private func directoryGroupHeader(title: String, count: Int) -> some View {
        HStack {
            Text(title)
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(1.4)
                .foregroundStyle(palette.accentGold)
            Spacer()
            Text("\(count)")
                .font(AtelierTypography.folioIndex)
                .foregroundStyle(palette.inkTertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(palette.surfaceInset.opacity(0.65))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)
        }
    }

    private func directoryIndexRow(
        indexNumeral: String,
        title: String,
        subtitle: String,
        estLabel: String?,
        pieceCount: Int,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Rectangle()
                    .fill(isSelected ? palette.accentGold : Color.clear)
                    .frame(width: 2)
                    .padding(.vertical, 2)

                Text(indexNumeral)
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(isSelected ? palette.accentGold : palette.inkTertiary)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(title)
                            .font(AtelierTypography.cardTitle)
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        if let estLabel {
                            Text(estLabel)
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(isSelected ? palette.accentGold : palette.inkTertiary)
                        }
                    }

                    HStack {
                        Text(subtitle)
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        if pieceCount > 0 {
                            Text("\(pieceCount) \(pieceCount == 1 ? "pc" : "pcs")")
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(palette.accentGold)
                        }
                    }
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? palette.accentGold.opacity(palette.isDark ? 0.11 : 0.06) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Right Folio: Heritage House Monograph

    private func houseMonographFolio(house: MakerRecord) -> some View {
        let matchedPieces = pieces(forHouse: house)
        let resolvedLasts = resolveSignatureLasts(ids: house.signatureLasts)

        return VStack(alignment: .leading, spacing: 22) {
            // Folio Registration Bar
            HStack(alignment: .firstTextBaseline) {
                Text("HERITAGE HOUSE MONOGRAPH")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.6)
                    .foregroundStyle(palette.accentGold)

                Spacer()

                if let yr = house.foundedYear {
                    Text("EST. \(yr)")
                        .font(AtelierTypography.folioIndex)
                        .tracking(1.0)
                        .foregroundStyle(palette.accentGold)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(RoundedRectangle(cornerRadius: 2.5).fill(palette.accentGold.opacity(0.10)))
                        .overlay(RoundedRectangle(cornerRadius: 2.5).strokeBorder(palette.goldHairline, lineWidth: 0.75))
                }

                if house.id.hasPrefix("custom-") {
                    Button {
                        store.deleteMaker(id: house.id)
                        selectedEntity = nil
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.dangerCrimson)
                    }
                    .buttonStyle(.plain)
                    .help("Remove custom house record")
                }
            }

            // Title & Specialty in Newsreader Regular + Italic
            VStack(alignment: .leading, spacing: 6) {
                Text(house.name)
                    .font(AtelierTypography.folioDisplayTitle)
                    .foregroundStyle(palette.inkPrimary)

                Text(house.specialty)
                    .font(AtelierTypography.serifItalic(size: 16.5, weight: .regular))
                    .foregroundStyle(palette.inkSecondary)
            }

            // Rule-Separated Geographic & Provenance Metadata Strip
            monographMetadataStrip(
                columns: [
                    ("WORKSHOP", "\(house.workshopCity), \(house.country)"),
                    ("COORDINATES", formatCoordinates(house.coord)),
                    ("ESTABLISHED", house.foundedYear.map { "EST. \($0)" } ?? "HERITAGE BENCH"),
                    ("WARDROBE HOLDINGS", "\(matchedPieces.count) \(matchedPieces.count == 1 ? "Piece" : "Pieces")")
                ]
            )

            // Editorial Heritage Story
            VStack(alignment: .leading, spacing: 8) {
                Text("HOUSE LINEAGE & BENCHCRAFT")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.4)
                    .foregroundStyle(palette.inkTertiary)

                Text(house.heritageStory)
                    .font(AtelierTypography.serif(size: 15.5, weight: .regular, relativeTo: .body))
                    .foregroundStyle(palette.inkPrimary)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Signature Footwear Lasts (when applicable)
            if !house.signatureLasts.isEmpty {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 0.75)

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("SIGNATURE CORDWAINER LASTS")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.4)
                            .foregroundStyle(palette.accentGold)

                        Spacer()

                        Button {
                            store.activeSection = .sizing
                            AtelierHaptics.drawerTransition()
                        } label: {
                            Text("Open in Fit & Tailor →")
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(palette.accentGold)
                        }
                        .buttonStyle(.plain)
                    }

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 185, maximum: 260), spacing: 8)],
                        alignment: .leading,
                        spacing: 8
                    ) {
                        ForEach(resolvedLasts, id: \.id) { entry in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title)
                                    .font(AtelierTypography.cardTitle)
                                    .foregroundStyle(palette.inkPrimary)
                                Text(entry.subtitle)
                                    .font(AtelierTypography.serifItalic(size: 12.5))
                                    .foregroundStyle(palette.inkSecondary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))
                        }
                    }
                }
            }

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            // Clickable Pieces in Your Wardrobe
            wardrobeHoldingsSection(
                pieces: matchedPieces,
                emptyMessage: "No pieces in your wardrobe are currently linked to \(house.name)."
            )
        }
        .padding(26)
    }

    // MARK: - Right Folio: Material Mill & Tannery Monograph

    private func millMonographFolio(mill: MaterialMillRecord) -> some View {
        let matchedPieces = pieces(forMill: mill)

        return VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .firstTextBaseline) {
                Text("MATERIAL MILL & TANNERY MONOGRAPH")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.6)
                    .foregroundStyle(palette.accentGold)

                Spacer()

                if let yr = mill.foundedYear {
                    Text("EST. \(yr)")
                        .font(AtelierTypography.folioIndex)
                        .tracking(1.0)
                        .foregroundStyle(palette.accentGold)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(RoundedRectangle(cornerRadius: 2.5).fill(palette.accentGold.opacity(0.10)))
                        .overlay(RoundedRectangle(cornerRadius: 2.5).strokeBorder(palette.goldHairline, lineWidth: 0.75))
                }

                if mill.id.hasPrefix("custom-") {
                    Button {
                        store.deleteMaterialMill(id: mill.id)
                        selectedEntity = nil
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.dangerCrimson)
                    }
                    .buttonStyle(.plain)
                    .help("Remove custom mill record")
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(mill.name)
                    .font(AtelierTypography.folioDisplayTitle)
                    .foregroundStyle(palette.inkPrimary)

                Text(mill.materialSpecialty)
                    .font(AtelierTypography.serifItalic(size: 16.5, weight: .regular))
                    .foregroundStyle(palette.inkSecondary)
            }

            monographMetadataStrip(
                columns: [
                    ("REGION & COUNTRY", "\(mill.region), \(mill.country)"),
                    ("COORDINATES", formatCoordinates(mill.coord)),
                    ("CLOTH / HIDE WEIGHT", mill.weightSpec ?? (mill.foundedYear.map { "EST. \($0)" } ?? "HERITAGE GRADE")),
                    ("WARDROBE HOLDINGS", "\(matchedPieces.count) \(matchedPieces.count == 1 ? "Piece" : "Pieces")")
                ]
            )

            VStack(alignment: .leading, spacing: 8) {
                Text("MILL & TANNERY PROVENANCE")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.4)
                    .foregroundStyle(palette.inkTertiary)

                Text(mill.heritageNote)
                    .font(AtelierTypography.serif(size: 15.5, weight: .regular, relativeTo: .body))
                    .foregroundStyle(palette.inkPrimary)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            wardrobeHoldingsSection(
                pieces: matchedPieces,
                emptyMessage: "No pieces in your wardrobe currently cite cloth or leather from \(mill.name)."
            )
        }
        .padding(26)
    }

    private var emptyMonographPlaceholder: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Select a Heritage House or Material Mill from the directory index to read its monograph.")
                .font(AtelierTypography.serifItalic(size: 15))
                .foregroundStyle(palette.inkSecondary)
        }
        .padding(32)
    }

    private func monographMetadataStrip(columns: [(label: String, value: String)]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(columns.enumerated()), id: \.offset) { idx, col in
                VStack(alignment: .leading, spacing: 4) {
                    Text(col.label)
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.1)
                        .foregroundStyle(palette.inkTertiary)

                    Text(col.value)
                        .font(col.label == "COORDINATES" || col.label == "ESTABLISHED" ? AtelierTypography.folioIndex : AtelierTypography.bodyMedium)
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity, alignment: .leading)

                if idx < columns.count - 1 {
                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(width: 0.75)
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset.opacity(0.65)))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))
    }

    private func wardrobeHoldingsSection(pieces: [ItemRecord], emptyMessage: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("PIECES IN YOUR WARDROBE")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.4)
                    .foregroundStyle(palette.accentGold)

                Spacer()

                Text("\(pieces.count) RECORDED")
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkTertiary)
            }

            if pieces.isEmpty {
                Text(emptyMessage)
                    .font(AtelierTypography.serifItalic(size: 14))
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(pieces.enumerated()), id: \.element.id) { idx, piece in
                        Button {
                            store.openInspectionDrawer(for: piece.id, chapter: .houseAndCloth)
                        } label: {
                            HStack(spacing: 12) {
                                ArchivePieceSwatchThumb(store: store, item: piece)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(piece.name)
                                        .font(AtelierTypography.cardTitle)
                                        .foregroundStyle(palette.inkPrimary)
                                        .lineLimit(1)

                                    Text("\(piece.material.colorName) · \(piece.material.fabricType.displayLabel)\(piece.sizeLabel.isEmpty ? "" : " · \(piece.sizeLabel)")")
                                        .font(AtelierTypography.caption)
                                        .foregroundStyle(palette.inkSecondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                GarmentStatusBadge(status: piece.status)

                                Text("\(piece.wearCount) \(piece.wearCount == 1 ? "wear" : "wears")")
                                    .font(AtelierTypography.folioIndex)
                                    .foregroundStyle(palette.inkSecondary)
                                    .frame(width: 66, alignment: .trailing)

                                Text(store.formatMoney(piece.effectiveLandedMinor ?? piece.financials.priceMinor, currency: piece.financials.currency))
                                    .font(AtelierTypography.ledgerNumber)
                                    .foregroundStyle(palette.inkPrimary)
                                    .frame(width: 88, alignment: .trailing)

                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(palette.accentGold)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < pieces.count - 1 {
                            Rectangle()
                                .fill(palette.borderHairline)
                                .frame(height: 0.75)
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset.opacity(0.45)))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))
            }
        }
    }

    private func pieces(forHouse house: MakerRecord) -> [ItemRecord] {
        store.displayedItemsSource.filter { store.maker(for: $0)?.id == house.id }
    }

    private func pieces(forMill mill: MaterialMillRecord) -> [ItemRecord] {
        store.displayedItemsSource.filter { store.mill(for: $0)?.id == mill.id }
    }

    private func resolveSignatureLasts(ids: [String]) -> [(id: String, title: String, subtitle: String)] {
        let allLasts = store.listHeritageLasts()
        return ids.map { rawId in
            if let spec = allLasts.first(where: { $0.lastId.caseInsensitiveCompare(rawId) == .orderedSame }) {
                return (id: rawId, title: "\(spec.lastName) Last", subtitle: spec.toeShape)
            }
            return (id: rawId, title: rawId.uppercased(), subtitle: "House benchmade last")
        }
    }

    private func formatCoordinates(_ coord: GeoCoordinate) -> String {
        let latDir = coord.lat >= 0 ? "N" : "S"
        let lonDir = coord.lon >= 0 ? "E" : "W"
        return String(format: "%.4f° %@, %.4f° %@", abs(coord.lat), latDir, abs(coord.lon), lonDir)
    }

    // =========================================================================
    // MARK: - Sub-Chapter II: `Valuation, Rotation & Provenance Ledger`
    // =========================================================================

    private var valuationRotationAndProvenanceChapter: some View {
        let financials = store.computeVerifiedFinancialSummary()

        return VStack(alignment: .leading, spacing: 22) {
            multiCurrencyValuationStrip(financials: financials)
            archiveTimeScrubberPlinth
            cpwLeadersAndCareAlertsSplit
            fullValuationAndRotationLedgerPlinth
            wardrobeColorAndTextureMapSection
            archivalDossierAndVaultActionPlinth
        }
    }

    // MARK: - 1. Discreet-Mode-Aware Rule-Separated Multi-Currency Valuation Strip

    private func multiCurrencyValuationStrip(financials: AtelierStore.VerifiedFinancialSummary) -> some View {
        let verifiedSpendDisplay = store.maskMoneyString(financials.formattedVerifiedSpend)
        let retailSavingsDisplay = financials.formattedRetailSavings.isEmpty
            ? store.formatMoney(0, currency: .usd)
            : store.maskMoneyString(financials.formattedRetailSavings)
        let dutiesDisplay = store.maskMoneyString(financials.formattedDutiesAndShipping)
        let currencyLedgerLine: String = {
            if financials.spendByCurrency.isEmpty {
                return "No settled acquisitions recorded"
            }
            return financials.spendByCurrency
                .map { code, minor in "\(code.isoCode) \(store.formatMoney(minor, currency: code))" }
                .joined(separator: "  ·  ")
        }()

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                valuationColumn(
                    eyebrow: "VERIFIED COLLECTION VALUE",
                    metric: verifiedSpendDisplay,
                    footnote: currencyLedgerLine,
                    accent: palette.inkPrimary
                )

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(width: 0.75)

                valuationColumn(
                    eyebrow: "RETAIL SAVINGS VS. MSRP",
                    metric: retailSavingsDisplay,
                    footnote: "Verified acquisition savings",
                    accent: palette.statusVerdigris
                )

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(width: 0.75)

                valuationColumn(
                    eyebrow: "SHIPPING & CUSTOMS DUTIES",
                    metric: dutiesDisplay,
                    footnote: "International courier & tariff ledger",
                    accent: palette.inkPrimary
                )

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(width: 0.75)

                valuationColumn(
                    eyebrow: "RECORDED ROTATION",
                    metric: "\(store.totalLoggedWearsCount)",
                    footnote: "\(store.ownedItemsCount) owned · \(store.commissionedItemsCount) commissioned · \(store.inTransitItemsCount) in transit",
                    accent: palette.accentGold
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .atelierCard(cornerRadius: 4)
        .overlay {
            AtelierGoldRegistrationCorners(length: 9, lineWidth: 1.0, inset: 5, opacity: 0.72)
        }
    }

    private func valuationColumn(eyebrow: String, metric: String, footnote: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(eyebrow)
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(1.3)
                .foregroundStyle(palette.inkTertiary)
                .lineLimit(1)

            Text(metric)
                .font(AtelierTypography.kpiMetric)
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.68)

            Text(footnote)
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)
                .lineLimit(1)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 2. Archive Time Scrubber Control (`store.setTimeScrubber`)

    private var archiveTimeScrubberPlinth: some View {
        let nowMs = AtelierStore.currentTimestampMs()
        let minMs = min(store.earliestTimelineTimestampMs, nowMs - 86_400_000)
        let activeMs = min(max(store.scrubTimestampMs, minMs), nowMs)

        let sliderBinding = Binding<Double>(
            get: { Double(store.isTimeScrubbing ? activeMs : nowMs) },
            set: { newVal in
                store.setTimeScrubber(enabled: true, timestampMs: Int64(newVal))
            }
        )

        return HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text("ARCHIVE TIME SCRUBBER")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.4)
                    .foregroundStyle(palette.accentGold)

                Text(
                    store.isTimeScrubbing
                        ? "Viewing wardrobe state as of \(AtelierStore.formattedTodayLabel(from: store.scrubTimestampMs))"
                        : "Live wardrobe ledger (\(store.displayedItemsSource.count) active records)"
                )
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)
            }
            .frame(width: 280, alignment: .leading)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: 0.75, height: 34)

            HStack(spacing: 12) {
                Text(AtelierStore.formattedTodayLabel(from: minMs).uppercased())
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkTertiary)

                Slider(
                    value: sliderBinding,
                    in: Double(minMs)...Double(nowMs)
                )
                .tint(palette.accentGold)

                Text(store.isTimeScrubbing ? AtelierStore.formattedTodayLabel(from: activeMs).uppercased() : "LIVE")
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(store.isTimeScrubbing ? palette.accentGold : palette.inkPrimary)
                    .frame(width: 96, alignment: .trailing)
            }

            HStack(spacing: 6) {
                timePresetButton(title: "90d Ago", targetMs: max(minMs, nowMs - 90 * 86_400_000))
                timePresetButton(title: "30d Ago", targetMs: max(minMs, nowMs - 30 * 86_400_000))

                if store.isTimeScrubbing {
                    Button {
                        store.setTimeScrubber(enabled: false)
                        AtelierHaptics.drawerTransition()
                    } label: {
                        Text("Return to Live")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.canvas)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 3).fill(palette.accentGold))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .atelierCard(cornerRadius: 4, isHighlighted: store.isTimeScrubbing)
    }

    private func timePresetButton(title: String, targetMs: Int64) -> some View {
        Button {
            store.setTimeScrubber(enabled: true, timestampMs: targetMs)
            AtelierHaptics.drawerTransition()
        } label: {
            Text(title)
                .font(AtelierTypography.folioIndex)
                .foregroundStyle(palette.inkSecondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. Cost-Per-Wear Rotation Leaders & Care / Conditioning Alerts Split

    private var cpwLeadersAndCareAlertsSplit: some View {
        let cpwLeaders = store.displayedItemsSource
            .filter { $0.costPerWearMinor != nil && $0.wearCount > 0 }
            .sorted { lhs, rhs in
                let lUsd = (lhs.costPerWearMinor.map { lhs.financials.currency.minorToMajor($0) * lhs.financials.currency.approxUsdRate }) ?? .greatestFiniteMagnitude
                let rUsd = (rhs.costPerWearMinor.map { rhs.financials.currency.minorToMajor($0) * rhs.financials.currency.approxUsdRate }) ?? .greatestFiniteMagnitude
                if lUsd != rUsd { return lUsd < rUsd }
                return lhs.wearCount > rhs.wearCount
            }
            .prefix(5)

        let nowMs = AtelierStore.currentTimestampMs()
        let careItems = store.displayedItemsSource.filter { item in
            let cedarActive = (item.care.cedarRestUntilMs ?? 0) > nowMs
            let allTasks = CareChecklistCatalog.tasks(for: item.category)
            let hasPending = item.wearCount > 0 && item.care.completedTaskIds.count < allTasks.count
            return item.care.needsConditioningAlert || cedarActive || hasPending
        }

        return HStack(alignment: .top, spacing: 0) {
            // Left Column: Cost-Per-Wear Rotation Leaders
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("COST-PER-WEAR ROTATION LEADERS")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.4)
                            .foregroundStyle(palette.accentGold)
                        Text("Most thoroughly amortized pieces by landed acquisition cost.")
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)
                    }
                    Spacer()
                }
                .padding(18)

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 0.75)

                if cpwLeaders.isEmpty {
                    Text("Log wears on owned pieces with recorded acquisition prices to rank cost-per-wear leaders.")
                        .font(AtelierTypography.serifItalic(size: 14))
                        .foregroundStyle(palette.inkSecondary)
                        .padding(18)
                } else {
                    ForEach(Array(cpwLeaders.enumerated()), id: \.element.id) { idx, item in
                        Button {
                            store.openInspectionDrawer(for: item.id)
                        } label: {
                            HStack(spacing: 12) {
                                Text(String(format: "0%d", idx + 1))
                                    .font(AtelierTypography.folioIndex)
                                    .foregroundStyle(idx == 0 ? palette.accentGold : palette.inkTertiary)
                                    .frame(width: 24, alignment: .leading)

                                ArchivePieceSwatchThumb(store: store, item: item)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(AtelierTypography.cardTitle)
                                        .foregroundStyle(palette.inkPrimary)
                                        .lineLimit(1)
                                    Text("\(item.brand) · \(item.wearCount) wears")
                                        .font(AtelierTypography.caption)
                                        .foregroundStyle(palette.inkSecondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("\(store.formatMoney(item.costPerWearMinor, currency: item.financials.currency)) / wear")
                                        .font(AtelierTypography.ledgerNumber)
                                        .foregroundStyle(palette.statusVerdigris)
                                    Text("Landed \(store.formatMoney(item.effectiveLandedMinor ?? item.financials.priceMinor, currency: item.financials.currency))")
                                        .font(AtelierTypography.folioIndex)
                                        .foregroundStyle(palette.inkTertiary)
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < cpwLeaders.count - 1 {
                            Rectangle()
                                .fill(palette.borderHairline)
                                .frame(height: 0.75)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: 0.75)

            // Right Column: Care, Cedar Rest & Conditioning Alerts
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("CARE, CEDAR REST & CONDITIONING ALERTS")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.4)
                            .foregroundStyle(palette.accentGold)
                        Text("Valet maintenance schedule, calfskin conditioning, and 24-hour cedar rest.")
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)
                    }
                    Spacer()
                    if store.cedarRestActiveCount > 0 {
                        Text("\(store.cedarRestActiveCount) IN CEDAR REST")
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.accentGold)
                    }
                }
                .padding(18)

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 0.75)

                if careItems.isEmpty {
                    HStack(spacing: 10) {
                        Text("◆")
                            .font(.system(size: 10))
                            .foregroundStyle(palette.statusVerdigris)
                        Text("All worn garments and footwear have up-to-date care & conditioning logs.")
                            .font(AtelierTypography.serifItalic(size: 14))
                            .foregroundStyle(palette.inkSecondary)
                    }
                    .padding(18)
                } else {
                    ForEach(Array(careItems.prefix(5).enumerated()), id: \.element.id) { idx, item in
                        let cedarActive = (item.care.cedarRestUntilMs ?? 0) > nowMs
                        let nextTask = CareChecklistCatalog.tasks(for: item.category)
                            .first { !item.care.completedTaskIds.contains($0.id) }

                        HStack(spacing: 12) {
                            Button {
                                store.openInspectionDrawer(for: item.id)
                            } label: {
                                HStack(spacing: 10) {
                                    ArchivePieceSwatchThumb(store: store, item: item)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(item.name)
                                                .font(AtelierTypography.cardTitle)
                                                .foregroundStyle(palette.inkPrimary)
                                                .lineLimit(1)

                                            if item.care.needsConditioningAlert {
                                                Text("CONDITIONING DUE")
                                                    .font(AtelierTypography.architecturalEyebrow)
                                                    .foregroundStyle(palette.dangerCrimson)
                                            } else if cedarActive {
                                                Text("CEDAR REST")
                                                    .font(AtelierTypography.architecturalEyebrow)
                                                    .foregroundStyle(palette.accentGold)
                                            }
                                        }

                                        Text(
                                            item.care.conditioningAlertMessage
                                                ?? nextTask?.label
                                                ?? "Resting on cedar trees following recent wear."
                                        )
                                        .font(AtelierTypography.caption)
                                        .foregroundStyle(palette.inkSecondary)
                                        .lineLimit(1)
                                    }
                                }
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            if let task = nextTask {
                                Button {
                                    store.toggleCareTask(for: item.id, task: task)
                                } label: {
                                    Text("Log Care")
                                        .font(AtelierTypography.architecturalEyebrow)
                                        .tracking(0.8)
                                        .foregroundStyle(palette.inkPrimary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(RoundedRectangle(cornerRadius: 2.5).fill(palette.surfaceInset))
                                        .overlay(RoundedRectangle(cornerRadius: 2.5).strokeBorder(palette.borderStrong, lineWidth: 0.75))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)

                        if idx < min(careItems.count, 5) - 1 {
                            Rectangle()
                                .fill(palette.borderHairline)
                                .frame(height: 0.75)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .atelierCard(cornerRadius: 4)
    }

    // MARK: - 4. Full Discreet-Mode-Aware Landed Cost & Rotation Ledger

    private var fullValuationAndRotationLedgerPlinth: some View {
        let sortedItems = store.displayedItemsSource.sorted { lhs, rhs in
            if lhs.approxUsdValue != rhs.approxUsdValue {
                return lhs.approxUsdValue > rhs.approxUsdValue
            }
            return lhs.wearCount > rhs.wearCount
        }

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("ACQUISITION, LANDED COST & ROTATION LEDGER")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.5)
                        .foregroundStyle(palette.accentGold)

                    Text("Click any piece to open its Spatial Dossier or adjust wear counts directly.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }

                Spacer()

                Text("\(sortedItems.count) ENTRIES")
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkTertiary)
            }
            .padding(18)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            if sortedItems.isEmpty {
                Text("No wardrobe records in the current archive view.")
                    .font(AtelierTypography.serifItalic(size: 14.5))
                    .foregroundStyle(palette.inkSecondary)
                    .padding(18)
            } else {
                HStack(spacing: 12) {
                    Text("PIECE")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("HOUSE")
                        .frame(width: 155, alignment: .leading)
                    Text("STATUS")
                        .frame(width: 104, alignment: .leading)
                    Text("ACQUISITION")
                        .frame(width: 98, alignment: .trailing)
                    Text("LANDED")
                        .frame(width: 108, alignment: .trailing)
                    Text("WEARS")
                        .frame(width: 96, alignment: .center)
                    Text("COST / WEAR")
                        .frame(width: 104, alignment: .trailing)
                }
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(1.1)
                .foregroundStyle(palette.inkTertiary)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(palette.surfaceInset.opacity(0.65))

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 0.75)

                ForEach(Array(sortedItems.enumerated()), id: \.element.id) { idx, item in
                    HStack(spacing: 12) {
                        Button {
                            store.openInspectionDrawer(for: item.id)
                        } label: {
                            HStack(spacing: 9) {
                                Rectangle()
                                    .fill(OklchColorEngine.color(from: item.material.oklchPrimary))
                                    .frame(width: 10, height: 10)
                                    .overlay(Rectangle().strokeBorder(palette.borderStrong, lineWidth: 0.5))

                                Text(item.name)
                                    .font(AtelierTypography.cardTitle)
                                    .foregroundStyle(palette.inkPrimary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)

                        Text(item.brand)
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)
                            .lineLimit(1)
                            .frame(width: 155, alignment: .leading)

                        GarmentStatusBadge(status: item.status)
                            .frame(width: 104, alignment: .leading)

                        Text(store.formatMoney(item.financials.priceMinor, currency: item.financials.currency))
                            .font(AtelierTypography.ledgerNumber)
                            .foregroundStyle(palette.inkPrimary)
                            .frame(width: 98, alignment: .trailing)

                        Text(store.formatMoney(item.effectiveLandedMinor ?? item.financials.priceMinor, currency: item.financials.currency))
                            .font(AtelierTypography.ledgerNumber)
                            .foregroundStyle(palette.inkSecondary)
                            .frame(width: 108, alignment: .trailing)

                        HStack(spacing: 5) {
                            Button {
                                store.decrementWear(for: item.id)
                            } label: {
                                Text("−")
                                    .font(AtelierTypography.folioIndex)
                                    .foregroundStyle(palette.inkSecondary)
                                    .frame(width: 20, height: 20)
                                    .background(RoundedRectangle(cornerRadius: 2.5).fill(palette.surfaceInset))
                                    .overlay(RoundedRectangle(cornerRadius: 2.5).strokeBorder(palette.borderHairline, lineWidth: 0.7))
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
                                    .foregroundStyle(palette.canvas)
                                    .frame(width: 20, height: 20)
                                    .background(RoundedRectangle(cornerRadius: 2.5).fill(palette.inkPrimary))
                            }
                            .buttonStyle(.plain)
                        }
                        .frame(width: 96, alignment: .center)

                        Text(item.costPerWearMinor.map { store.formatMoney($0, currency: item.financials.currency) } ?? "—")
                            .font(AtelierTypography.ledgerNumber)
                            .foregroundStyle(item.costPerWearMinor != nil ? palette.accentGold : palette.inkTertiary)
                            .frame(width: 104, alignment: .trailing)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)

                    if idx < sortedItems.count - 1 {
                        Rectangle()
                            .fill(palette.borderHairline)
                            .frame(height: 0.75)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .atelierCard(cornerRadius: 4)
    }

    // MARK: - 5. Embedded `StyleConstellationView` Framed as "Wardrobe Color & Texture Map"

    private var wardrobeColorAndTextureMapSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("CHROMATIC & TEXTILE TOPOGRAPHY")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.5)
                    .foregroundStyle(palette.accentGold)

                Text("Wardrobe Color & Texture Map")
                    .font(AtelierTypography.monographTitle)
                    .foregroundStyle(palette.inkPrimary)

                Text("Visual proximity of cloth weaves, calfskin finishes, and seasonal hues across your collection.")
                    .font(AtelierTypography.serifItalic(size: 14))
                    .foregroundStyle(palette.inkSecondary)
            }

            StyleConstellationView(store: store)
        }
    }

    // MARK: - 6. Signed Insurance Dossier (PDF/A) & Archive Settings Plinth

    private var archivalDossierAndVaultActionPlinth: some View {
        HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text("ARCHIVAL INSURANCE DOSSIER & VAULT STEWARDSHIP")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.5)
                    .foregroundStyle(palette.accentGold)

                Text("Compile a Touch ID signed PDF/A collection appraisal dossier or manage local backups, imports, and peer synchronization.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)

                if let report = store.lastDossierExportReport {
                    Text("Last compiled dossier: \(report.itemCount) pieces · \(URL(fileURLWithPath: report.outputPdfPath).lastPathComponent)")
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.statusVerdigris)
                        .padding(.top, 2)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: 0.75, height: 64)

            HStack(spacing: 10) {
                Button {
                    store.isVaultSheetPresented = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "archivebox")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.accentGold)
                        Text("Archive Settings & Backups")
                            .font(AtelierTypography.bodyMedium)
                            .foregroundStyle(palette.inkPrimary)
                        Text("⌘I")
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.inkTertiary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderStrong, lineWidth: 0.85))
                }
                .buttonStyle(.plain)

                Button {
                    Task {
                        await store.exportTouchIdSignedInsuranceDossier(ownerDisplayName: "")
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "signature")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(store.isExportingDossier ? "Compiling Dossier…" : "Export Signed Insurance Dossier (PDF/A)")
                            .font(AtelierTypography.bodyMedium)
                    }
                    .foregroundStyle(palette.canvas)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 3).fill(palette.inkPrimary))
                }
                .buttonStyle(.plain)
                .disabled(store.isExportingDossier)
            }
            .padding(20)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .atelierCard(cornerRadius: 4)
        .overlay {
            AtelierGoldRegistrationCorners(length: 9, lineWidth: 1.0, inset: 5, opacity: 0.75)
        }
    }
}

// MARK: - Compact Piece Thumbnail / OKLCH Swatch

private struct ArchivePieceSwatchThumb: View {
    @ObservedObject var store: AtelierStore
    let item: ItemRecord
    @Environment(\.atelierPalette) private var palette
    @State private var thumb: NSImage? = nil

    var body: some View {
        ZStack {
            if let img = thumb {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(OklchColorEngine.color(from: item.material.oklchPrimary))
                    .frame(width: 34, height: 34)
                    .overlay {
                        Image(systemName: item.category.sfSymbol)
                            .font(.system(size: 11))
                            .foregroundStyle(item.material.oklchPrimary.l > 0.72 ? Color.black.opacity(0.8) : Color.white)
                    }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(palette.borderHairline, lineWidth: 0.75)
        )
        .task(id: item.primaryMediaAsset?.blake3Hash ?? "none") {
            if let asset = item.primaryMediaAsset {
                thumb = await store.loadThumbnail(for: asset, preferredWidthPx: 160)
            }
        }
    }
}

// MARK: - "+ Record House or Mill" Sheet with Gazetteer Autocomplete

private struct RecordHouseOrMillSheet: View {
    private enum EntityKind: String, CaseIterable, Identifiable {
        case house = "Heritage House"
        case mill = "Material Mill / Tannery"
        var id: String { rawValue }
    }

    @ObservedObject var store: AtelierStore
    let onSaved: (ArchiveMonographSelection) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.atelierPalette) private var palette

    @State private var kind: EntityKind = .house
    @State private var gazetteerQuery: String = ""
    @State private var name: String = ""
    @State private var locationCityOrRegion: String = ""
    @State private var country: String = ""
    @State private var foundedYearText: String = ""
    @State private var latitudeText: String = "52.2405"
    @State private var longitudeText: String = "-0.9027"
    @State private var specialty: String = ""
    @State private var weightOrLastsText: String = ""
    @State private var heritageStory: String = ""

    private var gazetteerMatches: [WorkshopGazetteerEntry] {
        let trimmed = gazetteerQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return Array(store.lookupGazetteer(query: trimmed).prefix(5))
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !locationCityOrRegion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("ARCHIVE MONOGRAPH REGISTRY")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.5)
                        .foregroundStyle(palette.accentGold)
                    Text("Record Heritage House or Material Mill")
                        .font(AtelierTypography.monographTitle)
                        .foregroundStyle(palette.inkPrimary)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.plain)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkSecondary)
            }
            .padding(22)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Entity Kind Baseline Toggle
                    HStack(spacing: 20) {
                        ForEach(EntityKind.allCases) { option in
                            let isSelected = kind == option
                            Button {
                                kind = option
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(option.rawValue)
                                        .font(AtelierTypography.serif(size: 15, weight: isSelected ? .medium : .regular))
                                        .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                                    Rectangle()
                                        .fill(isSelected ? palette.accentGold : Color.clear)
                                        .frame(height: 1.5)
                                }
                                .fixedSize(horizontal: true, vertical: false)
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }

                    // Offline Gazetteer Autocomplete Lookup (`store.lookupGazetteer(query:)`)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("WORKSHOP & MILL GAZETTEER AUTOCOMPLETE")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.1)
                            .foregroundStyle(palette.accentGold)

                        TextField("Search Northampton, Biella, Savile Row, Osaka, Leeds, Annonay…", text: $gazetteerQuery)
                            .textFieldStyle(.plain)
                            .font(AtelierTypography.body)
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.goldHairline, lineWidth: 0.8))

                        if !gazetteerMatches.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(Array(gazetteerMatches.enumerated()), id: \.element.key) { idx, entry in
                                    Button {
                                        applyGazetteerEntry(entry)
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(entry.displayName)
                                                    .font(AtelierTypography.bodyMedium)
                                                    .foregroundStyle(palette.inkPrimary)
                                                Text("\(entry.city), \(entry.country) · \(entry.role)")
                                                    .font(AtelierTypography.caption)
                                                    .foregroundStyle(palette.inkSecondary)
                                            }
                                            Spacer()
                                            Text(String(format: "%.3f, %.3f", entry.coord.lat, entry.coord.lon))
                                                .font(AtelierTypography.folioIndex)
                                                .foregroundStyle(palette.accentGold)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    if idx < gazetteerMatches.count - 1 {
                                        Rectangle()
                                            .fill(palette.borderHairline)
                                            .frame(height: 0.75)
                                    }
                                }
                            }
                            .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))
                        }
                    }

                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(height: 0.75)

                    HStack(spacing: 12) {
                        formField(kind == .house ? "HOUSE NAME" : "MILL OR TANNERY NAME", text: $name, placeholder: kind == .house ? "e.g. Gaziano & Girling" : "e.g. Fox Brothers & Co.")
                        formField("FOUNDED YEAR", text: $foundedYearText, placeholder: "e.g. 1772")
                            .frame(width: 120)
                    }

                    HStack(spacing: 12) {
                        formField(kind == .house ? "WORKSHOP CITY" : "REGION / VALLEY", text: $locationCityOrRegion, placeholder: kind == .house ? "e.g. Kettering, Northamptonshire" : "e.g. Wellington, Somerset")
                        formField("COUNTRY", text: $country, placeholder: "e.g. England")
                            .frame(width: 165)
                    }

                    HStack(spacing: 12) {
                        formField("LATITUDE", text: $latitudeText, placeholder: "52.2405")
                        formField("LONGITUDE", text: $longitudeText, placeholder: "-0.9027")
                    }

                    formField("CRAFT OR TEXTILE SPECIALTY", text: $specialty, placeholder: kind == .house ? "e.g. Bespoke-inspired Goodyear footwear" : "e.g. West of England woollen flannel")

                    formField(
                        kind == .house ? "SIGNATURE LASTS (COMMA-SEPARATED IDS)" : "CLOTH / HIDE WEIGHT SPECIFICATION",
                        text: $weightOrLastsText,
                        placeholder: kind == .house ? "e.g. gg-tg73, gg-mh71" : "e.g. 400–430 gsm Woollen Flannel"
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        Text("HERITAGE MONOGRAPH NOTE")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.1)
                            .foregroundStyle(palette.inkTertiary)

                        TextEditor(text: $heritageStory)
                            .font(AtelierTypography.serif(size: 14, weight: .regular))
                            .scrollContentBackground(.hidden)
                            .foregroundStyle(palette.inkPrimary)
                            .padding(8)
                            .frame(height: 82)
                            .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.8))
                    }
                }
                .padding(22)
            }
            .frame(maxHeight: 480)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            HStack {
                Spacer()
                Button {
                    persistEntity()
                } label: {
                    Text(kind == .house ? "Save Heritage House" : "Save Mill / Tannery")
                        .font(AtelierTypography.bodyMedium)
                        .foregroundStyle(palette.canvas)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8.5)
                        .background(RoundedRectangle(cornerRadius: 3).fill(canSave ? palette.inkPrimary : palette.inkTertiary))
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
            }
            .padding(18)
        }
        .frame(width: 560)
        .background(palette.surfaceElevated)
    }

    private func formField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(1.1)
                .foregroundStyle(palette.inkTertiary)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(AtelierTypography.body)
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.8))
        }
    }

    private func applyGazetteerEntry(_ entry: WorkshopGazetteerEntry) {
        if entry.role.lowercased().contains("mill") || entry.role.lowercased().contains("tannery") {
            kind = .mill
        } else if entry.role.lowercased().contains("workshop") {
            kind = .house
        }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            name = entry.displayName
        }
        locationCityOrRegion = entry.city
        country = entry.country
        latitudeText = String(format: "%.4f", entry.coord.lat)
        longitudeText = String(format: "%.4f", entry.coord.lon)
        gazetteerQuery = ""
    }

    private func persistEntity() {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLoc = locationCityOrRegion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanLoc.isEmpty else { return }

        let cleanCountry = country.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Heritage Origin" : country.trimmingCharacters(in: .whitespacesAndNewlines)
        let founded = UInt32(foundedYearText.trimmingCharacters(in: .whitespacesAndNewlines))
        let lat = Double(latitudeText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 51.5113
        let lon = Double(longitudeText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? -0.1405
        let nowMs = AtelierStore.currentTimestampMs()
        let slug = cleanName
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "&", with: "and")

        switch kind {
        case .house:
            let id = "custom-maker-\(slug)-\(nowMs % 100_000)"
            let lasts = weightOrLastsText
                .components(separatedBy: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let record = MakerRecord(
                id: id,
                name: cleanName,
                workshopCity: cleanLoc,
                country: cleanCountry,
                foundedYear: founded,
                coord: GeoCoordinate(lat: lat, lon: lon),
                specialty: specialty.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Bespoke & Benchmade Craft" : specialty.trimmingCharacters(in: .whitespacesAndNewlines),
                heritageStory: heritageStory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Recorded in private wardrobe archive." : heritageStory.trimmingCharacters(in: .whitespacesAndNewlines),
                signatureLasts: lasts,
                updatedAtMs: nowMs
            )
            store.saveMaker(record)
            onSaved(.house(id))

        case .mill:
            let id = "custom-mill-\(slug)-\(nowMs % 100_000)"
            let cleanWeight = weightOrLastsText.trimmingCharacters(in: .whitespacesAndNewlines)
            let record = MaterialMillRecord(
                id: id,
                name: cleanName,
                region: cleanLoc,
                country: cleanCountry,
                foundedYear: founded,
                coord: GeoCoordinate(lat: lat, lon: lon),
                materialSpecialty: specialty.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Heritage Woven Cloth & Leather" : specialty.trimmingCharacters(in: .whitespacesAndNewlines),
                weightSpec: cleanWeight.isEmpty ? nil : cleanWeight,
                heritageNote: heritageStory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Recorded in private wardrobe archive." : heritageStory.trimmingCharacters(in: .whitespacesAndNewlines),
                updatedAtMs: nowMs
            )
            store.saveMaterialMill(record)
            onSaved(.mill(id))
        }

        dismiss()
    }
}
